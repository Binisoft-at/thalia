import Foundation
import AppIntents
import SwiftData
import BinisoftKit
import ThaliaCore
#if os(iOS)
import SwiftUI
import WidgetKit
#endif

// Shortcuts, Siri and the Action button: capture without opening the app.

/// The store every intent and entity query reads (v18 WP26: also the Spotlight entities in `SpotlightEntities.swift`).
@MainActor
func intentStore() -> TrackerStore {
    TrackerStore(context: Persistence.shared.container.mainContext)
}

/// A work area for Siri and Shortcuts (R89): id = category key, shown as "3.2 Titel". Siri asks for it
/// and offers the business areas first.
struct WorkAreaEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Bereich"
    static let defaultQuery = WorkAreaQuery()

    /// The category key ("3.2").
    let id: String
    let title: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id) \(title)")
    }
}

/// The areas from the live categories: business areas (goal 3 without the morning routine) first,
/// then all others, each in plan order.
struct WorkAreaQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [WorkAreaEntity] {
        let all = WorkAreaQuery.areas()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    @MainActor
    func suggestedEntities() async throws -> [WorkAreaEntity] {
        WorkAreaQuery.areas()
    }

    @MainActor
    func entities(matching string: String) async throws -> [WorkAreaEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let all = WorkAreaQuery.areas()
        guard !needle.isEmpty else { return all }
        return all.filter { $0.id == needle || $0.title.lowercased().contains(needle) }
    }

    @MainActor
    static func areas() -> [WorkAreaEntity] {
        let store = intentStore()
        // Kv12 wave 2: the work categories of the tracking profile first (legacy: goal 3 without 3.1, as before).
        let rules: TrackingRules = store.trackingRules
        // v11 P3.16 (3): one copy per key, the most recently changed one (copies made on two devices offline).
        let categories = Array(store.liveCategories().latest(by: \.key, modified: \.modifiedAt).values)
            .sorted { CategoryRecord.sortKey($0.key).lexicographicallyPrecedes(CategoryRecord.sortKey($1.key)) }
        let business = categories.filter { isBusiness($0, rules: rules) }
        let others = categories.filter { !isBusiness($0, rules: rules) }
        return (business + others).map { WorkAreaEntity(id: $0.key, title: $0.title) }
    }

    /// A work category of the tracking profile (`TrackingRules.isWork`; legacy goal 3 without 3.1).
    static func isBusiness(_ category: TrackCategory, rules: TrackingRules = .legacy) -> Bool {
        rules.isWork(category.record)
    }
}

/// "Power-Hour in Thalia erfassen" – power-hours (50 minutes each) for an area, always with what they
/// were for (K1). Siri asks for the area (R89).
struct LogPowerHourIntent: AppIntent {
    static let title: LocalizedStringResource = "Power-Hour erfassen"
    static let description: IntentDescription? = IntentDescription("Erfasst Power-Hours (je 50 Fokusminuten) für einen Bereich in Thalia – mit Wofür.")

    /// No default (R89): Siri asks and lists the areas.
    @Parameter(title: "Bereich")
    var area: WorkAreaEntity

    /// No default (R89): Siri asks for the amount, too.
    @Parameter(title: "Menge")
    var count: Double

    /// Required (K1): power-hours always say what they were for.
    @Parameter(title: "Wofür")
    var task: String

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$count) Power-Hour für \(\.$area): \(\.$task)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = intentStore()
        // v18: power-hours that come from Theo are entered there – a block from Siri would count twice. A dialog, never
        // an error, so a Shortcut doesn't fail loudly.
        let now: DayKey = DayKey.today()
        let week: WeekContext = store.weekContext(for: now.week, today: now, goalYear: false)
        if week.workFromApps {
            let shown: String = week.workTotals(on: now).shortText
            return .result(dialog: "Power-Hours kommen aus Theo – trag sie dort ein. Heute: \(shown).")
        }
        // Kv12 wave 2: power-hours switched off in „Mein Tracking“ – nothing to enter.
        if !week.tracking.usesPowerHours {
            return .result(dialog: "Power-Hours sind in Thalia aus. Einschalten unter Einstellungen → Mein Tracking.")
        }
        let what = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !what.isEmpty else {
            return .result(dialog: "Woran hast du gearbeitet? Ohne Beschreibung trage ich keine Power-Hours ein.")
        }
        // Audit v12: 0 or less (or no number) was entered as a quarter hour – now Siri asks again.
        guard count.isFinite, count > 0 else {
            throw $count.needsValueError("Wie viele Power-Hours? Eine Zahl über 0, z. B. 1 oder 0,5.")
        }
        guard let category = store.liveCategories().latest(by: \.key, modified: \.modifiedAt)[area.id] else {
            return .result(dialog: "Den Bereich „\(area.id) \(area.title)“ gibt es nicht mehr.")
        }
        let powerHours = max(0.25, min(12, (count * 4).rounded() / 4))
        let today = DayKey.today()
        // v11 P4.14: a little background time until iCloud has the save (the dialog doesn't wait).
        let saveDate = Date()
        store.addWork(day: today, categoryKey: category.key, task: what, powerHours: powerHours)
        BackgroundGrace.holdForExport(after: saveDate)
        store.publishWidget(today: today)
        let total = store.weekContext(for: today.week, today: today).workTotals(on: today)
        return .result(dialog: "\(Format.powerHours(powerHours)) für \(category.title) (\(what)) erfasst. Heute: \(total.shortText).")
    }
}

/// "Messwert in Thalia eintragen" – water, pages, steps … Power-hours, spending and times have their
/// own ways (R3).
struct LogMeasureIntent: AppIntent {
    static let title: LocalizedStringResource = "Messwert eintragen"
    static let description: IntentDescription? = IntentDescription("Trägt einen Wert für einen Messwert der aktuellen Woche ein, z. B. Wasser 0,5 oder Seiten 10.")
    /// v18: `LogMeasureValueIntent` (the measure as a choice Siri can name) took its place and its phrases – this one stays
    /// for Shortcuts saved with it, out of the action list.
    static let isDiscoverable: Bool = false

    /// No default (R3): Siri asks which measurement. v11 P8.17: the week's measurements as choices (a text, so
    /// saved Shortcuts keep working).
    @Parameter(title: "Messwert", requestValueDialog: IntentDialog("Welcher Messwert?"), optionsProvider: MeasureOptions())
    var measure: String

    /// v11 P8.17: no default – Siri asks ("Welcher Wert für „Gewicht“ (kg)?"); only a plain counter takes 1.
    /// Optional, so Shortcuts saved with a value stay valid.
    @Parameter(title: "Wert", requestValueDialog: IntentDialog("Welcher Wert?"))
    var value: Double?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$value) bei \(\.$measure) eintragen")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = intentStore()
        let today = DayKey.today()
        let needle = measure.trimmingCharacters(in: .whitespaces).lowercased()
        let measures = store.measures(today.week)
        guard let definition = measures.first(where: { $0.code == needle || $0.title.lowercased() == needle })
                ?? measures.first(where: { $0.title.lowercased().contains(needle) }) else {
            return .result(dialog: "Den Messwert „\(measure)“ gibt es diese Woche nicht.")
        }
        if let refusal = LogMeasureIntent.refusal(for: definition.record) {
            return .result(dialog: "\(refusal)")
        }
        guard let amount = value ?? (LogMeasureIntent.isPlainCounter(definition.record) ? 1 : nil) else {
            throw $value.needsValueError(LogMeasureIntent.valueQuestion(title: definition.title, unit: definition.unit))
        }
        // v11 P4.14: a little background time until iCloud has the save (the dialog doesn't wait).
        let saveDate = Date()
        store.addEntry(code: definition.code, day: today, value: amount)
        BackgroundGrace.holdForExport(after: saveDate)
        store.publishWidget(today: today)
        let context = store.weekContext(for: today.week, today: today)
        let total = context.dayValue(definition, on: today).map { Format.measure($0, unit: definition.unit) } ?? "–"
        return .result(dialog: "\(definition.title): \(Format.measure(amount, unit: definition.unit)) eingetragen, heute \(total).")
    }

    /// v11 P8.17 (KR3-17): only a plain counter – no unit or "Stück", adding up – takes 1 without asking. Every other
    /// unit asks (`Units.step` gives 1 for any unknown unit: "km" or "%" would get 1 silently).
    static func isPlainCounter(_ record: MeasureRecord?) -> Bool {
        guard let record else { return false }
        return ["", "stück"].contains(Units.normalized(record.unit)) && record.aggregation == .sum
    }

    /// v11 P8.17 (KR2-15): "Welcher Wert für „Gewicht“ (kg)?" – without a unit "Welcher Wert für „Gewicht“?".
    static func valueQuestion(title: String, unit: String) -> IntentDialog {
        let shown = Units.display(unit)
        guard !shown.isEmpty else { return "Welcher Wert für „\(title)“?" }
        return "Welcher Wert für „\(title)“ (\(shown))?"
    }

    /// Power-hours need an area and "Wofür" (K1), spending a "Wofür" (K2), times the clock in the app.
    static func refusal(for record: MeasureRecord?) -> String? {
        guard let record else { return nil }
        if record.isWork { return "Power-Hours erfasst du mit „Power-Hour erfassen“ – mit Bereich und Wofür." }
        if record.isExpense { return "Ausgaben gehen mit „Ausgabe in Thalia“ – mit Betrag und Wofür." }
        if record.isTime { return "Uhrzeiten trägst du in der App ein." }
        // v10 (§1.3.3): pages of the reading list are entered once, with "Lesen" (an own value would hide them).
        if record.isList { return "Seiten aus der Leseliste kommen über „Lesen“ in der App – so zählen sie nur einmal." }
        return nil
    }
}

/// v11 P8.17: the choices for "Messwert" – this week's measurements Siri can enter (not power-hours, spending,
/// times or pages from the reading list), by title, one per title.
struct MeasureOptions: DynamicOptionsProvider {
    @MainActor
    func results() async throws -> [String] {
        let today = DayKey.today()
        var seen = Set<String>()
        return intentStore().measures(today.week)
            .filter { LogMeasureIntent.refusal(for: $0.record) == nil }
            .map(\.title)
            .filter { seen.insert($0.lowercased()).inserted }
    }
}

/// v18: a measurement of the current week for Siri and Shortcuts – id = its code ("wasser"), so a Shortcut keeps it
/// from week to week. Only those Siri can enter (`LogMeasureIntent.refusal` is nil).
struct MeasureEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Messwert"
    static let defaultQuery = MeasureEntityQuery()

    /// The measurement's code.
    let id: String
    let title: String
    let unit: String

    var code: String { id }

    var displayRepresentation: DisplayRepresentation {
        let shown: String = Units.display(unit)
        guard !shown.isEmpty else { return DisplayRepresentation(title: "\(title)") }
        return DisplayRepresentation(title: "\(title)", subtitle: "\(shown)")
    }
}

/// v18: this week's measurements Siri can enter, one per code, in plan order.
struct MeasureEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [MeasureEntity] {
        let all: [MeasureEntity] = MeasureEntityQuery.measures()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    @MainActor
    func suggestedEntities() async throws -> [MeasureEntity] {
        MeasureEntityQuery.measures()
    }

    @MainActor
    func entities(matching string: String) async throws -> [MeasureEntity] {
        let needle: String = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let all: [MeasureEntity] = MeasureEntityQuery.measures()
        guard !needle.isEmpty else { return all }
        return all.filter { $0.id == needle || $0.title.lowercased().contains(needle) }
    }

    @MainActor
    static func measures() -> [MeasureEntity] {
        let today: DayKey = DayKey.today()
        var seen = Set<String>()
        let definitions: [MeasureDefinition] = intentStore().measures(today.week)
            .filter { LogMeasureIntent.refusal(for: $0.record) == nil }
            .sorted { a, b in
                if a.categoryKey != b.categoryKey {
                    return CategoryRecord.sortKey(a.categoryKey).lexicographicallyPrecedes(CategoryRecord.sortKey(b.categoryKey))
                }
                return a.position < b.position
            }
        return definitions
            .filter { seen.insert($0.code).inserted }
            .map { MeasureEntity(id: $0.code, title: $0.title, unit: $0.unit) }
    }
}

/// v18: "Messwert in Thalia eintragen" – Siri asks which measurement (named as in the plan) and the value. A counting
/// measurement (water, pages: they add up) gets one more entry, like the + on its tile; the others (weight, sleep …) take
/// the value as today's value, like typing it into the tile (`AppModel.setValue`).
struct LogMeasureValueIntent: AppIntent {
    static let title: LocalizedStringResource = "Messwert eintragen"
    static let description: IntentDescription? = IntentDescription("Trägt einen Wert für einen Messwert der aktuellen Woche ein, z. B. Gewicht 82,4 oder Wasser 0,5. Was sich über den Tag addiert, zählt dazu; sonst gilt der Wert für heute.")

    /// No default: Siri asks and lists this week's measurements.
    @Parameter(title: "Messwert")
    var measure: MeasureEntity

    /// Siri asks ("Welcher Wert für „Gewicht“ (kg)?"); only a plain counter takes 1 (`LogMeasureIntent.isPlainCounter`).
    @Parameter(title: "Wert", requestValueDialog: IntentDialog("Welcher Wert?"))
    var value: Double?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$value) bei \(\.$measure) eintragen")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = intentStore()
        let today: DayKey = DayKey.today()
        guard let definition = store.measures(today.week).first(where: { $0.code == measure.id }) else {
            return .result(dialog: "Den Messwert „\(measure.title)“ gibt es diese Woche nicht.")
        }
        if let refusal = LogMeasureIntent.refusal(for: definition.record) {
            return .result(dialog: "\(refusal)")
        }
        guard let amount = value ?? (LogMeasureIntent.isPlainCounter(definition.record) ? 1 : nil) else {
            throw $value.needsValueError(LogMeasureIntent.valueQuestion(title: definition.title, unit: definition.unit))
        }
        guard amount.isFinite else {
            throw $value.needsValueError(LogMeasureIntent.valueQuestion(title: definition.title, unit: definition.unit))
        }
        let aggregation = definition.record?.aggregation ?? .sum
        let adds: Bool = aggregation == .sum
        // v11 P4.14: a little background time until iCloud has the save (the dialog doesn't wait).
        let saveDate = Date()
        if adds {
            _ = store.addEntry(code: definition.code, day: today, value: amount)
        } else {
            store.setDayValue(code: definition.code, day: today, value: amount)
        }
        BackgroundGrace.holdForExport(after: saveDate)
        store.publishWidget(today: today)
        let shown: String = Format.measure(amount, unit: definition.unit)
        guard adds else {
            return .result(dialog: "\(definition.title): \(shown) eingetragen.")
        }
        let context: WeekContext = store.weekContext(for: today.week, today: today, goalYear: false)
        let total: String = context.dayValue(definition, on: today).map { Format.measure($0, unit: definition.unit) } ?? "–"
        return .result(dialog: "\(definition.title): \(shown) eingetragen, heute \(total).")
    }
}

/// "Wie steht mein Tag in Thalia?" – how much is filled in, what is open and what comes next (R89).
struct TodayStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Stand des Tages"
    static let description: IntentDescription? = IntentDescription("Sagt dir, wie viel heute erfasst ist, wie viel noch offen ist und was als Nächstes kommt (nach dem Abschluss die Tageswertung) – und die Power-Hours von heute. Ergebnis: nach dem Abschluss die Tageswertung (0–10), sonst der erfasste Anteil in %.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let store = intentStore()
        let today = DayKey.today()
        let context = store.weekContext(for: today.week, today: today)
        let summary = context.todaySummary()
        let sentence = TodayStatusIntent.sentence(context: context, summary: summary)
        return .result(value: summary.dayScore ?? summary.fill * 100, dialog: "\(sentence)")
    }

    /// "Heute: 73 % erfasst, 11 offen – als Nächstes 1.1 …, 2.1 …. 4 PH."
    static func sentence(context: WeekContext, summary: TodaySummary) -> String {
        let today = context.today
        let powerHours = Format.powerHours(context.workTotals(on: today).powerHours)
        // v11 P6.5: a sick or holiday day isn't "100 % erfasst" – it doesn't count.
        if summary.isExcusedDay {
            return "Heute: \(summary.excusedName) – der Tag zählt nicht. \(powerHours)."
        }
        if let score = summary.dayScore {
            return "Heute: Tag abgeschlossen mit \(Format.score(score)). \(powerHours)."
        }
        guard context.hasPlan else { return "Heute: Kein Plan für diese Woche. \(powerHours)." }
        let count = context.openCount(on: today)
        // v11 P6.5: nothing due today (a free day without items) – not "100 % erfasst".
        if count == 0, (context.score.days[today]?.due ?? 0) == 0 {
            return "Heute ist nichts fällig. \(powerHours)."
        }
        guard count > 0 else { return "Heute: \(summary.fillText) erfasst, nichts offen. \(powerHours)." }
        let next = context.openToDo(on: today).prefix(2).map { "\($0.categoryKey) \($0.title)" }.joined(separator: ", ")
        return "Heute: \(summary.fillText) erfasst, \(count) offen – als Nächstes \(next). \(powerHours)."
    }
}

/// v18: "Wie läuft Thalia heute?" – the sentence of „Stand des Tages“; on the iPhone with the medium Today widget as a
/// view in Siri, Spotlight and Shortcuts (the widget's own view, `TodayWidgetContent`; its buttons do nothing there).
/// The Mac answers with the sentence only. The description names no device: App Store Connect refuses an intent
/// text with "iPhone" in it (ITMS-90626, builds 67 and 68), `IntentWordingTests` guards it.
struct TodaySnippetIntent: AppIntent {
    static let title: LocalizedStringResource = "Wie läuft heute?"
    static let description: IntentDescription? = IntentDescription("Zeigt, wie viel heute erfasst ist, was noch offen ist und was als Nächstes kommt – als Karte wie das mittlere Widget.")

    #if os(iOS)
    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let store = intentStore()
        let today: DayKey = DayKey.today()
        let context: WeekContext = store.weekContext(for: today.week, today: today, goalYear: false)
        let summary: TodaySummary = store.widgetSummary(today: today)
        let sentence: String = TodayStatusIntent.sentence(context: context, summary: summary)
        return .result(dialog: "\(sentence)", view: TodaySnippetView(summary: summary))
    }
    #else
    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = intentStore()
        let today: DayKey = DayKey.today()
        let context: WeekContext = store.weekContext(for: today.week, today: today, goalYear: false)
        let sentence: String = TodayStatusIntent.sentence(context: context, summary: context.todaySummary())
        return .result(dialog: "\(sentence)")
    }
    #endif
}

#if os(iOS)
/// v18: the medium Today widget in a Siri answer – its size on a 402-point iPhone, inert (no ✓ from inside the answer).
private struct TodaySnippetView: View {
    let summary: TodaySummary

    var body: some View {
        TodayWidgetContent(summary: summary, family: WidgetFamily.systemMedium)
            .padding(16)
            .frame(maxWidth: 364)
            .frame(height: 170)
            .buttonStyle(.plain)
            .allowsHitTesting(false)
    }
}
#endif

/// "Ausgabe in Thalia" (R89, R97): amount and what it was for (K2), booked without opening the app –
/// also from the Shortcuts automation "Transaktion" (Betrag = Betrag, Wofür = Händler). Creates the
/// week's spending measurement when it is missing.
struct AddExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Ausgabe in Thalia"
    static let description: IntentDescription? = IntentDescription("Bucht eine Ausgabe mit Betrag und Wofür, ohne Thalia zu öffnen. Mit der Kurzbefehle-Automation „Transaktion“ landet jede Kartenzahlung von selbst in Thalia.")

    @Parameter(title: "Betrag")
    var amount: Double

    /// Required (K2): every spending says what it was for.
    @Parameter(title: "Wofür", optionsProvider: ExpensePurposeOptions())
    var what: String

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$amount) € für \(\.$what)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        // v18: spending recorded in Finn reaches Thalia from there – a booking here (also the Wallet automation
        // "Transaktion") would count the payment twice. A dialog, never an error.
        let store = intentStore()
        let now: DayKey = DayKey.today()
        let week: WeekContext = store.weekContext(for: now.week, today: now, goalYear: false)
        if week.spendingInFinn {
            let shown: String = Format.euro(week.finnSpending(on: now))
            return .result(dialog: "Ausgaben kommen aus Finn – Thalia übernimmt sie von dort. Heute: \(shown).")
        }
        let purpose = what.trimmingCharacters(in: .whitespacesAndNewlines)
        let cents = (amount * 100).rounded() / 100
        guard !purpose.isEmpty, cents > 0 else {
            return .result(dialog: "Wofür war die Ausgabe? Ohne Zweck trage ich nichts ein.")
        }
        let today = DayKey.today()
        // v11 P4.14: a little background time until iCloud has the save (the dialog doesn't wait).
        let saveDate = Date()
        guard let entry = store.addExpense(cents, what: purpose, day: today) else {
            return .result(dialog: "Wofür war die Ausgabe? Ohne Zweck trage ich nichts ein.")
        }
        BackgroundGrace.holdForExport(after: saveDate)
        store.publishWidget(today: today)
        let total = store.entries(code: entry.code, day: today).compactMap(\.value).reduce(0, +)
        return .result(dialog: "\(Format.euro(cents)) für \(purpose) erfasst. Heute: \(Format.euro(total)).")
    }
}

/// "Wofür" suggestions: what recent spendings were for (R32), this week's measurement or last week's.
struct ExpensePurposeOptions: DynamicOptionsProvider {
    @MainActor
    func results() async throws -> [String] {
        let store = intentStore()
        let today = DayKey.today()
        let measure = store.expenseMeasure(week: today.week, create: false)
            ?? store.expenseMeasure(week: today.week.adding(weeks: -1), create: false)
        guard let measure else { return [] }
        return store.expenseSuggestions(code: measure.code, through: today)
    }
}

/// Opens Thalia at the evening review.
struct CloseDayIntent: AppIntent {
    static let title: LocalizedStringResource = "Tag abschließen"
    static let description: IntentDescription? = IntentDescription("Öffnet den Tagesabschluss in Thalia.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingRoute.open("close-day")
        return .result()
    }
}

/// v18: a point of today for Siri and Shortcuts – id "2026-W51|1.1-03|2026-12-14" (week, item code, day). Marking
/// always goes to today's point with that code, so a Shortcut saved with it keeps working in later weeks.
struct TodayItemEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Punkt"
    static let defaultQuery = TodayItemQuery()

    let id: String
    let title: String
    let categoryTitle: String

    var displayRepresentation: DisplayRepresentation {
        guard !categoryTitle.isEmpty else { return DisplayRepresentation(title: "\(title)") }
        return DisplayRepresentation(title: "\(title)", subtitle: "\(categoryTitle)")
    }

    static func makeID(weekKey: String, code: String, day: DayKey) -> String {
        "\(weekKey)|\(code)|\(day.string)"
    }

    /// "1.1-03" from "2026-W51|1.1-03|2026-12-14".
    static func itemCode(of id: String) -> String? {
        let parts: [String] = id.components(separatedBy: "|")
        guard parts.count >= 2, !parts[1].isEmpty else { return nil }
        return parts[1]
    }

    static func make(_ item: PlanItem, day: DayKey, context: WeekContext) -> TodayItemEntity {
        let category: String = context.category(item.categoryKey)?.title ?? ""
        return TodayItemEntity(id: makeID(weekKey: item.weekKey, code: item.code, day: day), title: item.title,
                               categoryTitle: category)
    }
}

/// v18: Siri offers today's open points (required ones, then n×-per-week ones still short of their target); a saved
/// id finds this week's point with the same code.
struct TodayItemQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [TodayItemEntity] {
        let today: DayKey = DayKey.today()
        let context: WeekContext = intentStore().weekContext(for: today.week, today: today, goalYear: false)
        return identifiers.compactMap { (id: String) -> TodayItemEntity? in
            guard let code = TodayItemEntity.itemCode(of: id),
                  let item = context.items.first(where: { $0.code == code }) else { return nil }
            let found: TodayItemEntity = TodayItemEntity.make(item, day: today, context: context)
            return TodayItemEntity(id: id, title: found.title, categoryTitle: found.categoryTitle)
        }
    }

    @MainActor
    func suggestedEntities() async throws -> [TodayItemEntity] {
        let today: DayKey = DayKey.today()
        let context: WeekContext = intentStore().weekContext(for: today.week, today: today, goalYear: false)
        guard !context.isClosed(today) else { return [] }
        var seen = Set<String>()
        let open: [PlanItem] = context.openToDo(on: today) + context.openWeeklyToDo(on: today)
        return open
            .filter { seen.insert($0.code).inserted }
            .map { TodayItemEntity.make($0, day: today, context: context) }
    }
}

/// v18: ✓ ½ ✗ Entfällt for Siri and Shortcuts.
enum MarkChoice: String, AppEnum {
    case erledigt
    case teilweise
    case nichtErledigt
    case entfaellt

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Markierung"
    static let caseDisplayRepresentations: [MarkChoice: DisplayRepresentation] = [
        .erledigt: "Erledigt",
        .teilweise: "Teilweise",
        .nichtErledigt: "Nicht erledigt",
        .entfaellt: "Entfällt",
    ]

    init(mark: Mark) {
        switch mark {
        case .done: self = .erledigt
        case .partial: self = .teilweise
        case .missed: self = .nichtErledigt
        case .notApplicable: self = .entfaellt
        }
    }

    var mark: Mark {
        switch self {
        case .erledigt: return .done
        case .teilweise: return .partial
        case .nichtErledigt: return .missed
        case .entfaellt: return .notApplicable
        }
    }

    /// "ist erledigt." … after the point's title.
    var sentenceEnd: String {
        switch self {
        case .erledigt: return "ist erledigt."
        case .teilweise: return "ist teilweise erledigt."
        case .nichtErledigt: return "ist als nicht erledigt eingetragen."
        case .entfaellt: return "entfällt heute."
        }
    }
}

/// v18: "In Thalia abhaken" – Siri asks which of today's open points and takes ✓ unless told otherwise (½, ✗, Entfällt).
/// Also for the Action button and Shortcuts automations (e.g. leaving the gym → „Training“ ✓). Never on a closed day.
struct MarkItemIntent: AppIntent {
    static let title: LocalizedStringResource = "Punkt abhaken"
    static let description: IntentDescription? = IntentDescription("Markiert einen Punkt von heute als erledigt, teilweise, nicht erledigt oder entfällt – ohne Thalia zu öffnen.")

    /// No default: Siri asks and lists today's open points.
    @Parameter(title: "Punkt")
    var item: TodayItemEntity

    @Parameter(title: "Wie", default: .erledigt)
    var choice: MarkChoice

    init() {}

    init(item: TodayItemEntity, choice: MarkChoice) {
        self.item = item
        self.choice = choice
    }

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$item) als \(\.$choice) markieren")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = intentStore()
        let today: DayKey = DayKey.today()
        let context: WeekContext = store.weekContext(for: today.week, today: today, goalYear: false)
        guard let code = TodayItemEntity.itemCode(of: item.id),
              let planItem = context.items.first(where: { $0.code == code }) else {
            return .result(dialog: "„\(item.title)“ steht diese Woche nicht im Plan.")
        }
        let itemTitle: String = planItem.title
        if context.isClosed(today) {
            return .result(dialog: "Heute ist schon abgeschlossen – öffne den Tag in Thalia wieder, um „\(itemTitle)“ zu ändern.")
        }
        guard context.applies(planItem, on: today) else {
            return .result(dialog: "„\(itemTitle)“ ist heute nicht dran.")
        }
        let mark: Mark = choice.mark
        // v11 P4.14: a little background time until iCloud has the save (the dialog doesn't wait).
        let saveDate = Date()
        store.setMark(mark, item: planItem, day: today)
        BackgroundGrace.holdForExport(after: saveDate)
        store.publishWidget(today: today)
        let after: WeekContext = store.weekContext(for: today.week, today: today, goalYear: false)
        let open: Int = after.openCount(on: today)
        let rest: String = open == 0 ? "Heute ist nichts mehr offen." : "Heute noch \(open) offen."
        return .result(dialog: "„\(itemTitle)“ \(choice.sentenceEnd) \(rest)")
    }

    /// v18: a mark set in the app, told to Siri (`AppModel.setMark`) – Siri Suggestions and Spotlight learn when which
    /// point gets marked. A failed donation changes nothing.
    @MainActor
    static func donateMark(item: TodayItemEntity, mark: Mark) async {
        let intent: MarkItemIntent = MarkItemIntent(item: item, choice: MarkChoice(mark: mark))
        _ = try? await IntentDonationManager.shared.donate(intent: intent)
    }
}

/// At most 10 shortcuts (7 now). v18: no parameter in a phrase – Siri asks for the point, the measurement and the value.
struct ThaliaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // v18: the most frequent action first.
        AppShortcut(intent: MarkItemIntent(),
                    phrases: ["In \(.applicationName) abhaken", "\(.applicationName): Punkt erledigt"],
                    shortTitle: "Punkt abhaken", systemImageName: "checkmark.circle")
        AppShortcut(intent: LogPowerHourIntent(),
                    phrases: ["Power-Hour in \(.applicationName) erfassen", "\(.applicationName) Power-Hour"],
                    shortTitle: "Power-Hour", systemImageName: "bolt.fill")
        // v18: the phrases of „Messwert eintragen“ now open the version that lists the measurements (`LogMeasureIntent`
        // stays for saved Shortcuts).
        AppShortcut(intent: LogMeasureValueIntent(),
                    phrases: ["Messwert in \(.applicationName) eintragen", "\(.applicationName) Messwert"],
                    shortTitle: "Messwert", systemImageName: "ruler")
        AppShortcut(intent: TodayStatusIntent(),
                    phrases: ["Wie steht mein Tag in \(.applicationName)", "\(.applicationName) Stand"],
                    shortTitle: "Stand des Tages", systemImageName: "chart.bar")
        // v18: on the iPhone with the medium widget as the answer.
        AppShortcut(intent: TodaySnippetIntent(),
                    phrases: ["Wie läuft \(.applicationName) heute?"],
                    shortTitle: "Wie läuft heute?", systemImageName: "chart.pie")
        // The open-the-app intents (power-hours, spending) stay for Control Center only (R89).
        AppShortcut(intent: AddExpenseIntent(),
                    phrases: ["Ausgabe in \(.applicationName)", "\(.applicationName) Ausgabe"],
                    shortTitle: "Ausgabe", systemImageName: "eurosign.circle")
        AppShortcut(intent: CloseDayIntent(),
                    phrases: ["Tag in \(.applicationName) abschließen", "\(.applicationName) Tagesabschluss"],
                    shortTitle: "Tag abschließen", systemImageName: "moon.stars")
    }
}
