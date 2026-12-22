#if os(iOS)
import SwiftUI
import WidgetKit
import AppIntents
import ThaliaCore

// v18: the widget views, moved here from the widget extension unchanged, so the iPhone app can show them too
// (Einstellungen → „Widgets und Kontrollzentrum“). Compiled into the iOS app and the iOS widget extension (project.yml);
// the Mac and watch apps compile an empty file. Everything used here lives in ThaliaCore or in the Shared files the
// widget lists (WidgetBridge, GoalPalette, WidgetActions).
// v18 (WP13): the v13 look – the ring with a one-colour gradient, key pills in the goal colours, „Heute“ and the date as
// the head, tiles like „Heute im Blick“; the small widget shows the next open item with ✓; the Week widget draws its
// bars in the goal colours and a goal without a score as a dashed „–“. Tinted, clear and StandBy-at-night widgets get
// no gradients and no colour surfaces.

/// Both bundles have an "AccentColor" asset (ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME).
private let widgetAccent = Color("AccentColor")

/// Texts and states shared by every widget size (R4, R5, R17, R83, R90).
enum WidgetText {
    static func isNewDay(_ summary: TodaySummary) -> Bool { summary.isNewDay == true }
    static func hasNoPlan(_ summary: TodaySummary) -> Bool { summary.hasPlan == false }

    /// Ring fill: the score once closed, else how much is filled in; empty for a new day or without plan.
    static func progress(_ summary: TodaySummary) -> Double {
        if isNewDay(summary) || hasNoPlan(summary) || summary.isExcusedDay { return 0 }
        if let score = summary.dayScore { return score / 10 }
        return summary.fill
    }

    static func isComplete(_ summary: TodaySummary) -> Bool {
        guard !isNewDay(summary), !hasNoPlan(summary), !summary.isExcusedDay, summary.dayScore == nil else { return false }
        return summary.fill >= 1
    }

    /// "62 %", "7,5" or "–" (also on a sick or holiday day, v8).
    static func ringLabel(_ summary: TodaySummary) -> String {
        if isNewDay(summary) || hasNoPlan(summary) || summary.isExcusedDay { return "–" }
        if let score = summary.dayScore { return Format.score(score) }
        return summary.fillText
    }

    /// The circular gauge's short value: "62", "7,5" or "–".
    static func gaugeLabel(_ summary: TodaySummary) -> String {
        if isNewDay(summary) || hasNoPlan(summary) || summary.isExcusedDay { return "–" }
        if let score = summary.dayScore { return Format.score(score) }
        return "\(Int((summary.fill * 100).rounded()))"
    }

    /// R5: "offen" = the empty required items (`openCount`). v8: "Krank – zählt nicht".
    static func status(_ summary: TodaySummary) -> String {
        if isNewDay(summary) { return "Neuer Tag" }
        if hasNoPlan(summary) { return "Kein Plan" }
        if summary.isExcusedDay { return summary.excusedText }
        if summary.isClosed { return "Abgeschlossen" }
        return summary.openCount == 0 ? "Alles erfasst" : "\(summary.openCount) offen"
    }

    /// v18: the medium widget's state under the ring, in a word or two ("5 offen", "Abgeschlossen", "Krank").
    static func shortStatus(_ summary: TodaySummary) -> String {
        if !isNewDay(summary), !hasNoPlan(summary), summary.isExcusedDay { return summary.excusedName }
        return status(summary)
    }

    /// v18: the medium widget's line under the state – the day type ("Arbeitstag"), „zählt nicht“ on a sick or
    /// holiday day; nil for a new day, without a plan or without a day type.
    static func sideDetail(_ summary: TodaySummary) -> String? {
        if isNewDay(summary) || hasNoPlan(summary) { return nil }
        if summary.isExcusedDay { return "zählt nicht" }
        let type: String = (summary.dayType ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return type.isEmpty ? nil : type
    }

    /// Medium widget: the heading over the open rows. v11 P8.11: without a plan "Kein Plan – tippen" (the widget
    /// opens "Heute im Blick" with the import).
    static func openHeading(_ summary: TodaySummary) -> String {
        if isNewDay(summary) { return newDayText }
        if hasNoPlan(summary) { return "Kein Plan – tippen" }
        if summary.isExcusedDay { return "\(summary.excusedName) – nichts fällig" }
        if summary.isClosed { return "Tag abgeschlossen" }
        if let weekly = weeklyStillOpenText(summary) { return weekly }
        return summary.openCount == 0 ? "Alles Wichtige erfasst" : "Noch zu tun · \(summary.openCount)"
    }

    /// Large widget: the line under the date.
    static func largeStatus(_ summary: TodaySummary) -> String {
        if isNewDay(summary) { return newDayText }
        if hasNoPlan(summary) { return "Kein Plan" }
        if summary.isExcusedDay { return summary.excusedText }
        if summary.isClosed { return "Abgeschlossen" }
        if let weekly = weeklyStillOpenText(summary) { return weekly }
        return "\(summary.fillText) erfasst · \(summary.openCount) offen"
    }

    /// v18: the large widget's line under „Heute“ – the day type first ("Arbeitstag · 58 % erfasst · 5 offen", R90).
    static func largeStatusLine(_ summary: TodaySummary) -> String {
        let shown: String = largeStatus(summary)
        if isNewDay(summary) || summary.isExcusedDay { return shown }
        let type: String = (summary.dayType ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return type.isEmpty ? shown : "\(type) · \(shown)"
    }

    /// v11 P8.12: nothing required is open today, but n×-per-week items still are – "Alles Wichtige erfasst · diese
    /// Woche noch 2"; nil otherwise.
    static func weeklyStillOpenText(_ summary: TodaySummary) -> String? {
        let weekly: Int = summary.weeklyOpenCount ?? 0
        guard summary.openCount == 0, weekly > 0 else { return nil }
        return "Alles Wichtige erfasst · diese Woche noch \(weekly)"
    }

    static let newDayText = "Neuer Tag – Thalia öffnen"

    /// R90: "Mo, 16. Nov. · Arbeitstag".
    static func dateLine(_ summary: TodaySummary) -> String {
        let type = (summary.dayType ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return type.isEmpty ? summary.day : "\(summary.day) · \(type)"
    }

    /// R90: the plan's note for the day ("Besonderheit"), nil when empty.
    static func note(_ summary: TodaySummary) -> String? {
        let text = (summary.dayNote ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// R17: amounts to the cent.
    static func money(_ value: Double) -> String { Format.euro(value) }

    /// v18: the plan has a € measurement – today's or the week's spending is in the snapshot.
    static func hasExpenses(_ summary: TodaySummary) -> Bool {
        summary.expensesToday != nil || summary.expensesWeek != nil
    }

    /// v18: the large widget's „Erfasst“ tile: "58 %", "–" for a new day, without a plan or on a sick or holiday day.
    static func fillValue(_ summary: TodaySummary) -> String {
        if isNewDay(summary) || hasNoPlan(summary) || summary.isExcusedDay { return "–" }
        return summary.fillText
    }

    /// A weekly target's "value / target": "12,50 € / 50 €" for euros (R17), else "6 / 8 PH". v11 P1.7: rounded as
    /// the app shows them – the value by the unit's decimals, the (scaled) target in the direction of "at least"
    /// ("150 / 86 Stk.", never "85,71"); the snapshot carries only the number, so it counts as a "≥" target.
    static func targetAmount(_ line: TodaySummary.GoalLine) -> String {
        if Units.normalized(line.unit) == "€" {
            return "\(Format.euro(line.value)) / \(Format.euro(line.target))"
        }
        let value: String = Format.amount(line.value, unit: line.unit)
        let target: String = Format.amount(target: Target(.atLeast, line.target), unit: line.unit)
        let unit: String = Units.display(line.unit)
        return unit.isEmpty ? "\(value) / \(target)" : "\(value) / \(target) \(unit)"
    }

    /// v11 P2.15: the large widget's weekly targets with an id per row (category + place) – two targets may have
    /// the same title.
    static func weeklyRows(_ summary: TodaySummary, limit: Int) -> [WidgetWeeklyRow] {
        summary.weekly.prefix(limit).enumerated().map { index, line in
            WidgetWeeklyRow(index: index, line: line)
        }
    }

    /// v11 P8.12: the large widget's measure chips – up to three of the day's measures with a target (the
    /// snapshot lists counters without Apple Health first); none for a new day, without a plan or once closed.
    static func measureChips(_ summary: TodaySummary) -> [WidgetMeasureChip] {
        guard !isNewDay(summary), !hasNoPlan(summary), !summary.isClosed else { return [] }
        return summary.measures.prefix(3).enumerated().map { index, line in
            WidgetMeasureChip(index: index, line: line)
        }
    }

    /// Large widget: four open rows, three when the measure chips take a line (v11 P8.12).
    static func largeRowLimit(_ summary: TodaySummary) -> Int {
        measureChips(summary).isEmpty ? 4 : 3
    }

    /// v18 (WP28): the counter behind a measure chip – a plain daily counter of the shown day in the details file (the
    /// rule the watch's − / + follows: adds up per day, no Apple Health, power-hours, spending, list, time or text, no
    /// "Nebensache"), with a step. nil without details of that day.
    static func counter(for line: TodaySummary.MeasureLine, summary: TodaySummary, details: TodayDetails?) -> WidgetCounter? {
        guard let details, let day = summary.dayKey, details.dayKey == day, let measures = details.measures else { return nil }
        guard let detail = measures.first(where: { ($0.title ?? "") == line.title }) else { return nil }
        guard let step = detail.step, step.isFinite, step > 0, !detail.code.isEmpty else { return nil }
        return WidgetCounter(code: detail.code, dayKey: day, step: step, title: line.title, unit: detail.unit ?? "")
    }

    /// v18 (WP28): the measure chips, the first counter among them with its „+“.
    static func measureChips(_ summary: TodaySummary, details: TodayDetails?) -> [WidgetMeasureChip] {
        var chips: [WidgetMeasureChip] = measureChips(summary)
        for index in chips.indices {
            if let found = counter(for: chips[index].line, summary: summary, details: details) {
                chips[index].counter = found
                break
            }
        }
        return chips
    }

    /// v18 (WP28): the medium widget's counter chip with „+“ – only with room to spare: no note or „Rückgängig“ line and at
    /// most one open row (two rows and a chip line don't fit the 116-point medium widget of the smallest iPhone).
    static func mediumCounterChip(_ summary: TodaySummary, details: TodayDetails?, hasExtraLine: Bool) -> WidgetMeasureChip? {
        guard !hasExtraLine, note(summary) == nil, summary.open.count < 2 else { return nil }
        return measureChips(summary, details: details).first { $0.counter != nil }
    }

    /// v18 (WP28): the widget's last action while „Rückgängig“ is offered – about the shown day, not closed, younger than
    /// 10 minutes at `date`; nil otherwise.
    static func undoAction(_ last: WidgetLastAction?, summary: TodaySummary, date: Date) -> WidgetLastAction? {
        guard let last, !isNewDay(summary), !summary.isClosed, summary.dayKey == last.dayKey, last.isShown(at: date) else {
            return nil
        }
        return last
    }

    /// v18 (WP28): the medium widget's rows while „Rückgängig“ takes the note's line – one, as with a note.
    static func mediumRowLimit(_ summary: TodaySummary, hasUndo: Bool) -> Int {
        guard hasUndo else { return mediumRowLimit(summary) }
        return summary.isClosed ? 0 : 1
    }

    /// R83: "14/28 Woche" next to the power-hour bar.
    static func focusWeekText(_ summary: TodaySummary) -> String? {
        guard let target = summary.powerHoursTarget, target > 0 else { return nil }
        return "\(Format.number(summary.powerHoursWeek))/\(Format.number(target)) Woche"
    }

    static func focusFraction(_ summary: TodaySummary) -> Double {
        guard let target = summary.powerHoursTarget, target > 0 else { return 0 }
        return min(1, summary.powerHoursWeek / target)
    }

    /// v18: the Week widget's power-hours: "9 von 20 PH" with a weekly target, else "9 PH".
    static func weekFocusText(_ summary: TodaySummary) -> String {
        guard let target = summary.powerHoursTarget, target > 0 else { return Format.powerHours(summary.powerHoursWeek) }
        return "\(Format.number(summary.powerHoursWeek)) von \(Format.powerHours(target))"
    }

    /// R87: the open rows with their item keys (nil keys: a snapshot of an older app version, or the
    /// day is closed – then the rows only show).
    static func openRows(_ summary: TodaySummary, limit: Int) -> [WidgetOpenRow] {
        guard !isNewDay(summary) else { return [] }
        let keys: [String] = summary.openKeys ?? []
        let canTick = !summary.isClosed && keys.count == summary.open.count
        return summary.open.prefix(limit).enumerated().map { index, text in
            WidgetOpenRow(index: index, text: text, key: canTick ? keys[index] : nil)
        }
    }

    /// Medium widget: two rows, one when the day's note or „Tag abgeschlossen“ takes a line, none when both do
    /// (v18: the head and the tiles need the room – every line is one line high, 116 pt on the smallest iPhone).
    static func mediumRowLimit(_ summary: TodaySummary) -> Int {
        let hasNote: Bool = note(summary) != nil
        if summary.isClosed { return hasNote ? 0 : 1 }
        return hasNote ? 1 : 2
    }

    /// v18: the small widget's next item to tick – none once the day is closed.
    static func smallRow(_ summary: TodaySummary) -> WidgetOpenRow? {
        guard !summary.isClosed else { return nil }
        return openRows(summary, limit: 1).first
    }

    /// v18: the words next to the small widget's key pill – the category's title ("Morgenroutine") when
    /// `nextCategory` is the item's category, else „Als Nächstes“.
    static func nextEyebrowTitle(_ summary: TodaySummary, row: WidgetOpenRow) -> String {
        guard let key = row.keyLabel, let next = summary.nextCategory, next.hasPrefix(key + " ") else { return "Als Nächstes" }
        let title: String = String(next.dropFirst(key.count + 1)).trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? "Als Nächstes" : title
    }

    /// v18: the small widget without an open item – „Alles erfasst“ with a check, closed, a new day, no plan, sick or
    /// holiday.
    static func dayState(_ summary: TodaySummary) -> WidgetDayState {
        if isNewDay(summary) { return WidgetDayState(text: newDayText, symbol: nil, isDone: false, detail: nil) }
        if hasNoPlan(summary) { return WidgetDayState(text: "Kein Plan – tippen", symbol: nil, isDone: false, detail: nil) }
        if summary.isExcusedDay { return WidgetDayState(text: summary.excusedText, symbol: nil, isDone: false, detail: nil) }
        if summary.isClosed {
            return WidgetDayState(text: "Tag abgeschlossen", symbol: "checkmark.seal", isDone: false, detail: nil)
        }
        if summary.openCount == 0 {
            let weekly: Int = summary.weeklyOpenCount ?? 0
            let detail: String? = weekly > 0 ? "Diese Woche noch \(weekly)" : nil
            return WidgetDayState(text: "Alles erfasst", symbol: "checkmark.circle", isDone: true, detail: detail)
        }
        return WidgetDayState(text: status(summary), symbol: nil, isDone: false, detail: nil)
    }

    /// v18: the Week widget's goals 1–10 with title and score (nil = not complete yet).
    static func weekGoals(_ summary: TodaySummary) -> [WidgetWeekGoal] {
        var goals: [WidgetWeekGoal] = []
        for (index, score) in summary.goalScores.enumerated() {
            let title: String = index < summary.goalTitles.count ? summary.goalTitles[index] : ""
            goals.append(WidgetWeekGoal(index: index, title: title, score: score))
        }
        return goals
    }

    /// v18: what VoiceOver says for a goal's bar: "Ziel 3: 6,5" or "Ziel 3: noch keine Wertung".
    static func goalSpoken(_ goal: WidgetWeekGoal) -> String {
        guard let score = goal.score else { return "Ziel \(goal.key): noch keine Wertung" }
        return "Ziel \(goal.key): \(Format.score(score))"
    }
}

/// One open item on the widget (R87).
struct WidgetOpenRow: Identifiable {
    let index: Int
    let text: String
    let key: String?
    var id: String { key ?? "\(index)|\(text)" }

    /// "1.1 Protein" → "1.1" (for the goal colour).
    var categoryKey: String { String(text.split(separator: " ").first ?? "") }

    /// v18: "2.1" when the text starts with a category key (digits and dots) – shown as the key pill; else nil.
    var keyLabel: String? {
        let first: String = categoryKey
        guard let lead = first.first, lead.isNumber else { return nil }
        guard first.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        return first
    }

    /// v18: the title without its key ("2.1 Atemübung" → "Atemübung"); the whole text without a key.
    var title: String {
        guard keyLabel != nil else { return text }
        let space: Character = " "
        let parts = text.split(separator: space, maxSplits: 1, omittingEmptySubsequences: true)
        guard parts.count == 2 else { return text }
        return String(parts[1])
    }
}

/// v18: the small widget's state without an open item.
struct WidgetDayState {
    let text: String
    /// An SF Symbol before the text ("checkmark.circle"), nil for text alone.
    let symbol: String?
    /// „Alles erfasst“: the text in the readable status green.
    let isDone: Bool
    /// A second line ("Diese Woche noch 2").
    let detail: String?
}

/// v18: one annual goal on the Week widget – its place ("1"…"10"), title and this week's score (nil = not complete).
struct WidgetWeekGoal: Identifiable {
    let index: Int
    let title: String
    let score: Double?
    var id: Int { index }
    var key: String { "\(index + 1)" }
}

/// A weekly target on the large widget, identified by category and place (v11 P2.15).
struct WidgetWeeklyRow: Identifiable {
    let index: Int
    let line: TodaySummary.GoalLine
    var id: String { "\(line.categoryKey)|\(index)" }
}

/// A day measure as a chip on the large widget (v11 P8.12): "Zähler 3 / ≤ 6".
struct WidgetMeasureChip: Identifiable {
    let index: Int
    let line: TodaySummary.MeasureLine
    /// v18 (WP28): a plain counter – the chip gets a „+“.
    var counter: WidgetCounter? = nil
    var id: String { "\(index)|\(line.title)" }

    /// "Wasser 1,5 l / ≥ 2"; without a target just "Wasser 1,5 l".
    var text: String {
        line.target.isEmpty ? "\(line.title) \(line.value)" : "\(line.title) \(line.value) / \(line.target)"
    }

    /// A limit ("≤ 6", "< 50"): only a missed limit turns red.
    var isLimit: Bool { line.target.hasPrefix("≤") || line.target.hasPrefix("<") }

    /// Green when met, red only for a missed limit, else neutral (no value or a target not reached yet). v18: the
    /// readable status colours – system green and red reach only 2.2–3.6:1 on white.
    var tint: Color {
        if line.met == true { return GoalPalette.statusGreenText }
        if line.met == false && isLimit { return GoalPalette.statusRedText }
        return Color.secondary
    }
}

/// v18 (WP28): a counter the widget can add a step to – its code, the day, the step, title and unit.
struct WidgetCounter: Equatable {
    let code: String
    let dayKey: String
    let step: Double
    let title: String
    let unit: String

    /// "0,25 l"
    var stepText: String { Format.measure(step, unit: unit) }

    /// What VoiceOver says for the „+“: "Wasser plus 0,25 l".
    var spoken: String { "\(title) plus \(stepText)" }
}

/// v18 (DESIGN-v13 „Ring“): the widgets' ring – a soft track in the tint and the arc with round caps. In full colour
/// the arc is a one-colour gradient (lighter → full) like the app's `ProgressRing`; tinted, clear and StandBy-at-night
/// widgets get a plain stroke that takes the accent.
private struct WidgetRingArc: View {
    let progress: Double
    let tint: Color
    let lineWidth: CGFloat

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var clamped: Double { min(1, max(0, progress.isFinite ? progress : 0)) }

    private var isFullColor: Bool { renderingMode == .fullColor }

    private var track: Color {
        isFullColor ? tint.opacity(0.16) : Color.secondary.opacity(0.3)
    }

    /// Lighter at the start, full at the end of the arc – the gradient spans only the filled part.
    private var gradient: AngularGradient {
        let start: Color = tint.mix(with: .white, by: 0.28)
        return AngularGradient(colors: [start, tint], center: .center,
                               startAngle: .degrees(0), endAngle: .degrees(max(1, 360 * clamped)))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(track, lineWidth: lineWidth)
            arc
        }
    }

    @ViewBuilder
    private var arc: some View {
        if isFullColor {
            Circle()
                .trim(from: 0, to: CGFloat(clamped))
                .stroke(gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        } else {
            Circle()
                .trim(from: 0, to: CGFloat(clamped))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
    }
}

/// How much of today is filled in; once the day is closed, its score. Empty for a new day (R4).
struct WidgetRing: View {
    let summary: TodaySummary
    var lineWidth: CGFloat = 6

    var body: some View {
        let tint: Color = WidgetText.isComplete(summary) ? GoalPalette.statusGreenText : widgetAccent
        ZStack {
            WidgetRingArc(progress: WidgetText.progress(summary), tint: tint, lineWidth: lineWidth)
            // v12 (X1, X2): tabular digits; the number takes the accent in tinted and clear modes.
            Text(WidgetText.ringLabel(summary))
                .font(.system(.callout, design: .rounded).weight(.bold))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(lineWidth)
                .widgetAccentable()
        }
    }
}

/// Week score as a ring (goal bars live next to it).
struct WeekRing: View {
    let score: Double?
    var lineWidth: CGFloat = 5

    var body: some View {
        ZStack {
            WidgetRingArc(progress: (score ?? 0) / 10, tint: widgetAccent, lineWidth: lineWidth)
            Text(Format.score(score, outOf: false))
                .font(.system(.title3, design: .rounded).weight(.bold))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .padding(lineWidth)
                .widgetAccentable()
        }
    }
}

/// A soft tint behind the home-screen widgets (the system draws its own on the Lock Screen). v12 (X2): only in full
/// colour – tinted and clear widgets get no gradient.
struct WidgetBackground: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if renderingMode == .fullColor {
            LinearGradient(colors: [widgetAccent.opacity(0.16), widgetAccent.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            Color.clear
        }
    }
}

// MARK: Today

/// The Today widget in every size. The widget passes its environment's family; the app's gallery (Einstellungen →
/// „Widgets und Kontrollzentrum“) passes each size by hand – `\.widgetFamily` can only be set by WidgetKit.
struct TodayWidgetContent: View {
    let summary: TodaySummary
    let family: WidgetFamily
    /// The timeline entry's date.
    var date: Date = .now
    /// v18 (WP28): `today-details-v1.json` – the counters behind the „+“ on a measure chip; nil draws the chips without.
    var details: TodayDetails? = nil
    /// v18 (WP28): the widget's last action – „Rückgängig“ for 10 minutes; nil draws no such line.
    var lastAction: WidgetLastAction? = nil

    /// The last action while „Rückgängig“ is offered for the shown day.
    private var shownUndo: WidgetLastAction? {
        WidgetText.undoAction(lastAction, summary: summary, date: date)
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: WidgetText.progress(summary), in: 0...1) {
                Image(systemName: summary.isClosed ? "checkmark.seal" : "checklist")
            } currentValueLabel: {
                Text(WidgetText.gaugeLabel(summary))
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryInline:
            Text(inlineText)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(rectangularTitle)
                    .font(.headline)
                    .lineLimit(1)
                // v12 F8: the first open item's title is hidden on the locked screen (counts and PH stay).
                Text(rectangularLine)
                    .font(.caption)
                    .lineLimit(1)
                    .privacySensitive()
                Text(moneyAndFocus)
                    .font(.caption)
                    .lineLimit(1)
            }
        case .systemSmall:
            small
        case .systemMedium:
            medium
        default:
            large
        }
    }

    private var inlineText: String {
        let powerHours = Format.powerHours(summary.powerHours)
        if WidgetText.isNewDay(summary) { return WidgetText.newDayText }
        if WidgetText.hasNoPlan(summary) { return "Kein Plan · \(powerHours)" }
        if summary.isExcusedDay { return "\(summary.excusedText) · \(powerHours)" }
        if summary.isClosed { return "Tag \(Format.score(summary.dayScore, outOf: false)) · \(powerHours)" }
        return "\(summary.fillText) · \(summary.openCount) offen · \(powerHours)"
    }

    private var rectangularTitle: String {
        if WidgetText.isNewDay(summary) { return "Neuer Tag" }
        if WidgetText.hasNoPlan(summary) { return "Kein Plan" }
        if summary.isExcusedDay { return "Heute \(summary.excusedName)" }
        if summary.isClosed { return "Tag \(Format.score(summary.dayScore, outOf: true))" }
        return "Heute \(summary.fillText) · \(summary.openCount) offen"
    }

    private var rectangularLine: String {
        if WidgetText.isNewDay(summary) || WidgetText.hasNoPlan(summary) { return "Thalia öffnen" }
        if summary.isExcusedDay { return "Zählt nicht in die Wochenwertung" }
        return summary.open.first ?? "Alles Wichtige erfasst"
    }

    private var moneyAndFocus: String {
        var parts: [String] = [Format.powerHours(summary.powerHours)]
        if let expenses = summary.expensesToday { parts.append(WidgetText.money(expenses)) }
        return parts.joined(separator: " · ")
    }

    // MARK: Small

    /// v18: the ring with „Heute“ and the date on top, then the next open item with ✓ – or the day's state.
    private var small: some View {
        let row: WidgetOpenRow? = WidgetText.smallRow(summary)
        let undo: WidgetLastAction? = shownUndo
        return VStack(alignment: .leading, spacing: 6) {
            WidgetSmallHead(summary: summary, showsCount: row != nil)
            Spacer(minLength: 0)
            if let row {
                WidgetNextItem(row: row, summary: summary, undo: undo)
            } else {
                WidgetSmallState(summary: summary, undo: undo)
            }
        }
    }

    // MARK: Medium

    private var medium: some View {
        // v18 (WP28): „Rückgängig“ takes the note's line for 10 minutes; a counter chip with „+“ only with room to spare.
        let undo: WidgetLastAction? = shownUndo
        let note: String? = undo == nil ? WidgetText.note(summary) : nil
        let chip: WidgetMeasureChip? = WidgetText.mediumCounterChip(summary, details: details, hasExtraLine: undo != nil)
        let limit: Int = WidgetText.mediumRowLimit(summary, hasUndo: undo != nil)
        let rows: [WidgetOpenRow] = WidgetText.openRows(summary, limit: limit)
        let showsHeading: Bool = rows.isEmpty || summary.isClosed
        let headingLines: Int = chip == nil ? 2 : 1
        return HStack(alignment: .top, spacing: 12) {
            WidgetMediumSide(summary: summary)
            VStack(alignment: .leading, spacing: 4) {
                WidgetTodayHeader(day: summary.day)
                if showsHeading {
                    // v11 P8.12: "Alles Wichtige erfasst · diese Woche noch 2" needs a second line.
                    Text(WidgetText.openHeading(summary))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(headingLines)
                        .minimumScaleFactor(0.8)
                }
                if let undo {
                    WidgetUndoLine(action: undo)
                }
                if let note {
                    NoteLine(text: note)
                }
                ForEach(rows) { row in
                    OpenRowButton(row: row, dayKey: summary.dayKey ?? "")
                }
                if let chip {
                    MeasureChipView(chip: chip)
                }
                Spacer(minLength: 0)
                WidgetMediumTiles(summary: summary)
            }
        }
    }

    // MARK: Large

    private var large: some View {
        // v18 (WP28): the first counter chip with „+“; „Rückgängig“ in the head in place of the note.
        let chips: [WidgetMeasureChip] = WidgetText.measureChips(summary, details: details)
        let rows: [WidgetOpenRow] = WidgetText.openRows(summary, limit: WidgetText.largeRowLimit(summary))
        // v18: with counters, two weekly targets – the worst case stays inside a 6.1" iPhone's large widget.
        let weekly: [WidgetWeeklyRow] = WidgetText.weeklyRows(summary, limit: chips.isEmpty ? 3 : 2)
        let undo: WidgetLastAction? = shownUndo
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                WidgetLargeHead(summary: summary, undo: undo)
                if !rows.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(rows) { row in
                            OpenRowButton(row: row, dayKey: summary.dayKey ?? "")
                        }
                    }
                }
                if !chips.isEmpty {
                    // v11 P8.12: the day's counters at a glance ("Zähler 3 / ≤ 6").
                    HStack(spacing: 6) {
                        ForEach(chips) { chip in
                            MeasureChipView(chip: chip)
                        }
                    }
                }
                if !weekly.isEmpty {
                    WidgetWeeklyBlock(rows: weekly, weekLabel: summary.weekLabel)
                }
            }
            Spacer(minLength: 8)
            WidgetLargeTiles(summary: summary)
        }
    }
}

/// v18: „Heute“ and the date as the head of the medium and large widget; the title takes the accent in tinted and
/// clear modes.
private struct WidgetTodayHeader: View {
    let day: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("Heute")
                .widgetAccentable()
            Text(day)
                .foregroundStyle(.secondary)
        }
        .font(.headline)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// v18: the small widget's top – the ring, „Heute“, the date and, with an item to tick, how many are open.
private struct WidgetSmallHead: View {
    let summary: TodaySummary
    let showsCount: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            WidgetRing(summary: summary, lineWidth: 6)
                .frame(width: 52, height: 52)
                .invalidatableContent()
            VStack(alignment: .leading, spacing: 1) {
                Text("Heute")
                    .font(.headline)
                    .lineLimit(1)
                    .widgetAccentable()
                Text(summary.day)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if showsCount {
                    Text(WidgetText.status(summary))
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .invalidatableContent()
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// v18: the small widget's next open item – the key pill and its category as the eyebrow, the title on two lines
/// and the ✓ that ticks it (R87; without an item key it only shows).
private struct WidgetNextItem: View {
    let row: WidgetOpenRow
    let summary: TodaySummary
    /// v18 (WP28): „Rückgängig“ in place of the eyebrow for 10 minutes after a widget action.
    var undo: WidgetLastAction? = nil

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var checkTint: Color {
        guard renderingMode == .fullColor, let key = row.keyLabel else { return Color.primary }
        return GoalPalette.ink(goal: key)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let undo {
                WidgetUndoLine(action: undo)
            } else {
                eyebrow
            }
            HStack(alignment: .center, spacing: 6) {
                // v12 F8: item titles are hidden while the device is locked.
                Text(row.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .privacySensitive()
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let key = row.key {
                    Button(intent: MarkDoneFromWidgetIntent(itemKey: key, dayKey: summary.dayKey ?? "")) {
                        Image(systemName: "checkmark.circle")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(checkTint)
                            .frame(width: 34, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(row.text), als erledigt markieren")
                }
            }
            .invalidatableContent()
        }
    }

    /// The key pill and the category's title.
    private var eyebrow: some View {
        HStack(spacing: 4) {
            if let key = row.keyLabel {
                WidgetKeyPill(key: key)
            }
            Text(WidgetText.nextEyebrowTitle(summary, row: row))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .privacySensitive()
        }
    }
}

/// v18: the small widget without an item to tick – „Alles erfasst“ with a check, closed, a new day, no plan, sick or
/// holiday – and today's power-hours.
private struct WidgetSmallState: View {
    let summary: TodaySummary
    /// v18 (WP28): „Rückgängig“ in place of the detail line for 10 minutes after a widget action.
    var undo: WidgetLastAction? = nil

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let state: WidgetDayState = WidgetText.dayState(summary)
        VStack(alignment: .leading, spacing: 3) {
            WidgetStateLine(state: state, tint: tint(for: state))
            if let undo {
                WidgetUndoLine(action: undo)
            } else if let detail = state.detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Label(Format.powerHours(summary.powerHours), systemImage: "bolt.fill")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func tint(for state: WidgetDayState) -> Color {
        guard state.isDone, renderingMode == .fullColor else { return Color.primary }
        return GoalPalette.statusGreenText
    }
}

/// The state's words, with its symbol when it has one.
private struct WidgetStateLine: View {
    let state: WidgetDayState
    let tint: Color

    var body: some View {
        if let symbol = state.symbol {
            Label(state.text, systemImage: symbol)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint)
                .lineLimit(2)
        } else {
            Text(state.text)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint)
                .lineLimit(2)
        }
    }
}

/// v18: the medium widget's left column – the ring, the state under it and the day type.
private struct WidgetMediumSide: View {
    let summary: TodaySummary

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            WidgetRing(summary: summary, lineWidth: 7)
                .frame(width: 64, height: 64)
            Text(WidgetText.shortStatus(summary))
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let detail = WidgetText.sideDetail(summary) {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(width: 76, alignment: .leading)
    }
}

/// v18: the large widget's head – the ring, „Heute“ and the date, the state, the day's note and the next category.
private struct WidgetLargeHead: View {
    let summary: TodaySummary
    /// v18 (WP28): „Rückgängig“ in place of the note for 10 minutes after a widget action.
    var undo: WidgetLastAction? = nil

    var body: some View {
        let note: String? = undo == nil ? WidgetText.note(summary) : nil
        let showsNext: Bool = !summary.isClosed && !WidgetText.isNewDay(summary)
        HStack(alignment: .center, spacing: 12) {
            WidgetRing(summary: summary, lineWidth: 7)
                .frame(width: 60, height: 60)
            VStack(alignment: .leading, spacing: 2) {
                WidgetTodayHeader(day: summary.day)
                Text(WidgetText.largeStatusLine(summary))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let undo {
                    WidgetUndoLine(action: undo)
                }
                if let note {
                    NoteLine(text: note)
                }
                if let next = summary.nextCategory, showsNext {
                    Text("Weiter: \(next)")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// v18: the medium widget's tiles – today's power-hours and, with a € measurement, today's spending.
private struct WidgetMediumTiles: View {
    let summary: TodaySummary

    var body: some View {
        HStack(spacing: 6) {
            Link(destination: URL(string: "thalia://focus")!) {
                WidgetGlanceTile(symbol: "bolt.fill", title: "Fokus", value: Format.powerHours(summary.powerHours),
                                 isCompact: true)
            }
            if WidgetText.hasExpenses(summary) {
                Link(destination: URL(string: "thalia://expense")!) {
                    WidgetGlanceTile(symbol: "eurosign.circle.fill", title: "Ausgaben",
                                     value: WidgetText.money(summary.expensesToday ?? 0), isCompact: true)
                }
            }
        }
        // The tiles side by side share one height.
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// v18: the large widget's tiles like „Heute im Blick“ – how much is filled in, power-hours (with the week's bar) and,
/// with a € measurement, spending.
private struct WidgetLargeTiles: View {
    let summary: TodaySummary

    var body: some View {
        HStack(spacing: 8) {
            WidgetGlanceTile(symbol: "checklist", title: "Erfasst", value: WidgetText.fillValue(summary),
                             detail: WidgetText.status(summary))
            Link(destination: URL(string: "thalia://focus")!) {
                WidgetGlanceTile(symbol: "bolt.fill", title: "Fokus", value: Format.powerHours(summary.powerHours),
                                 detail: focusDetail, fraction: focusBar)
            }
            if WidgetText.hasExpenses(summary) {
                Link(destination: URL(string: "thalia://expense")!) {
                    WidgetGlanceTile(symbol: "eurosign.circle.fill", title: "Ausgaben",
                                     value: WidgetText.money(summary.expensesToday ?? 0), detail: expensesWeekText)
                }
            }
        }
        // The tiles side by side share one height.
        .fixedSize(horizontal: false, vertical: true)
    }

    private var expensesWeekText: String {
        guard let week = summary.expensesWeek else { return "heute" }
        return "Woche \(WidgetText.money(week))"
    }

    /// R83: "14/28 Woche" under today's power-hours, else "heute".
    private var focusDetail: String {
        WidgetText.focusWeekText(summary) ?? "heute"
    }

    /// The week's power-hour bar, only with a weekly target.
    private var focusBar: Double? {
        guard WidgetText.focusWeekText(summary) != nil else { return nil }
        return WidgetText.focusFraction(summary)
    }
}

/// v18: a tile like the app's „Heute im Blick“ tiles – the symbol in the accent and an eyebrow above a big rounded
/// number, a short detail below (large only), on a neutral surface; tinted and clear widgets get no surface.
private struct WidgetGlanceTile: View {
    let symbol: String
    let title: String
    let value: String
    var detail: String? = nil
    /// A bar before the detail (power-hours of the week, R83).
    var fraction: Double? = nil
    /// Medium: a smaller number and no detail.
    var isCompact: Bool = false

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var surface: Color {
        renderingMode == .fullColor ? Color.primary.opacity(0.06) : Color.clear
    }

    private var valueFont: Font {
        isCompact ? Font.system(.subheadline, design: .rounded).weight(.bold) : Font.system(.title3, design: .rounded).weight(.bold)
    }

    private var verticalPadding: CGFloat { isCompact ? 5 : 6 }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .imageScale(.small)
                    .foregroundStyle(widgetAccent)
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.secondary)
            }
            .font(.caption2.weight(.semibold))
            Text(value)
                .font(valueFont)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .widgetAccentable()
            if let detail, !isCompact {
                WidgetTileDetail(detail: detail, fraction: fraction)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, verticalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(surface, in: .rect(cornerRadius: 12, style: .continuous))
    }
}

/// The detail line of a tile, with the week's bar before it when there is one.
private struct WidgetTileDetail: View {
    let detail: String
    let fraction: Double?

    var body: some View {
        HStack(spacing: 4) {
            if let fraction {
                WidgetBar(fraction: fraction, tint: widgetAccent)
                    .frame(width: 22, height: 4)
            }
            Text(detail)
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

/// R87: an open row is a button that ticks the item (✓ only – ½, ✗ and "Entfällt" stay in the app);
/// without an item key it only shows.
struct OpenRowButton: View {
    let row: WidgetOpenRow
    let dayKey: String

    var body: some View {
        if let key = row.key {
            Button(intent: MarkDoneFromWidgetIntent(itemKey: key, dayKey: dayKey)) {
                OpenLine(row: row, isButton: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(row.text), als erledigt markieren")
            .invalidatableContent()
        } else {
            OpenLine(row: row, isButton: false)
        }
    }
}

/// v18: an open item as the app shows it – the key as a pill in its goal's colour, the title, and a trailing circle
/// as the tap target when the row ticks.
private struct OpenLine: View {
    let row: WidgetOpenRow
    let isButton: Bool

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var symbolTint: Color {
        guard renderingMode == .fullColor, let key = row.keyLabel else { return Color.secondary }
        return GoalPalette.ink(goal: key)
    }

    var body: some View {
        HStack(spacing: 6) {
            if let key = row.keyLabel {
                WidgetKeyPill(key: key)
            }
            // v12 F8: item titles are hidden while the device is locked.
            Text(row.title)
                .font(.caption)
                .lineLimit(1)
                .privacySensitive()
            Spacer(minLength: 4)
            if isButton {
                Image(systemName: "circle")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(symbolTint)
            }
        }
        .contentShape(Rectangle())
    }
}

/// v18: a category key as a small pill in its goal's colour ("2.1") – readable ink on the goal's soft surface; in
/// tinted and clear modes plain and accentable.
private struct WidgetKeyPill: View {
    let key: String

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var ink: Color {
        renderingMode == .fullColor ? GoalPalette.ink(goal: key) : Color.primary
    }

    private var fill: Color {
        renderingMode == .fullColor ? GoalPalette.soft(goal: key) : Color.primary.opacity(0.15)
    }

    var body: some View {
        Text(key)
            .font(.caption2.weight(.bold))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .foregroundStyle(ink)
            .background(fill, in: Capsule())
            .widgetAccentable()
    }
}

/// v18 (WP28): „✓ 2.1 Atemübung · Rückgängig“ – one slim line for 10 minutes after ✓ or „+“ in the widget; a tap takes
/// the action back (`UndoWidgetActionIntent`).
private struct WidgetUndoLine: View {
    let action: WidgetLastAction

    var body: some View {
        Button(intent: UndoWidgetActionIntent(id: action.id)) {
            HStack(spacing: 4) {
                // v12 F8: an item's or measure's title is hidden while the device is locked.
                Text(action.label)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .privacySensitive()
                Text("· Rückgängig")
                    .fontWeight(.semibold)
                    .foregroundStyle(widgetAccent)
                    .lineLimit(1)
                    .fixedSize()
                    .widgetAccentable()
            }
            .font(.caption2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(action.spoken) – rückgängig machen")
        .invalidatableContent()
    }
}

/// R90: the plan's note for the day ("Besonderheit").
private struct NoteLine: View {
    let text: String

    var body: some View {
        // v12 F8: the day's note is hidden while the device is locked.
        Label(text, systemImage: "info.circle")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .privacySensitive()
    }
}

/// v18: the large widget's weekly targets under „Wochenziele · KW51“.
private struct WidgetWeeklyBlock: View {
    let rows: [WidgetWeeklyRow]
    let weekLabel: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Wochenziele · \(weekLabel)")
                .font(.caption.weight(.bold))
                .lineLimit(1)
            ForEach(rows) { row in
                WeeklyLine(line: row.line)
            }
        }
    }
}

private struct WeeklyLine: View {
    let line: TodaySummary.GoalLine

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                // v12 F8: titles hidden while locked; the amount and the bar stay.
                Text(line.title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .privacySensitive()
                Spacer()
                Text(WidgetText.targetAmount(line))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            WidgetBar(fraction: line.fraction, tint: GoalPalette.color(category: line.categoryKey))
                .frame(height: 5)
        }
    }
}

/// v11 P8.12: one day measure on the large widget – green when met, red only for a missed limit, else neutral.
/// v18 (WP28): a plain counter's chip carries a small „+“ in the measure's tint that adds one step.
private struct MeasureChipView: View {
    let chip: WidgetMeasureChip

    var body: some View {
        let tint: Color = chip.tint
        HStack(spacing: 4) {
            // v12 F8: a chip names its measure – hidden while the device is locked like the titles.
            Text(chip.text)
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .privacySensitive()
            if let counter = chip.counter {
                MeasurePlusButton(counter: counter, tint: tint)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .foregroundStyle(tint)
        .background(tint.opacity(0.12), in: Capsule())
    }
}

/// v18 (WP28): „+“ on a counter chip – one step more for the day (`AddToCounterFromWidgetIntent`).
private struct MeasurePlusButton: View {
    let counter: WidgetCounter
    let tint: Color

    var body: some View {
        Button(intent: AddToCounterFromWidgetIntent(code: counter.code, day: counter.dayKey, step: counter.step)) {
            Image(systemName: "plus.circle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(counter.spoken)
        .invalidatableContent()
    }
}

/// A thin bar in a colour (power-hours of the week, R83; weekly targets in their goal's colour).
private struct WidgetBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(tint.opacity(0.18))
                Capsule().fill(tint).frame(width: max(4, geometry.size.width * CGFloat(fraction)))
            }
        }
    }
}

// MARK: Week

/// The Week widget (medium and large); the family comes in as a parameter like `TodayWidgetContent`. v18: the bars in
/// the goal colours, a goal without a score as a dashed „–“, the week's power-hours in the head, no filler line.
/// v18 (WP21): with the details file the head carries the days Mo–So; on the Lock Screen „Woche 6,8“ with the seven days
/// (rectangular) and the week's ring (circular).
struct WeekWidgetContent: View {
    let summary: TodaySummary
    let family: WidgetFamily
    /// The timeline entry's date.
    var date: Date = .now
    /// v18 (WP21): `today-details-v1.json` – nil (or a file of another week) draws the week without its days.
    var details: TodayDetails? = nil

    /// The day the snapshot is about (it is resolved for the entry's day), else the entry's day.
    private var shownDay: DayKey {
        if let key = summary.dayKey, let day = DayKey(key) { return day }
        return DayKey(date: date)
    }

    /// The seven days – empty without details for this week.
    private var strip: [TodayDetails.StripDay] {
        let day: DayKey = shownDay
        guard let details, details.hasDays(in: day.week) else { return [] }
        return details.strip(today: day)
    }

    private var catchUpText: String? {
        let day: DayKey = shownDay
        guard let details, details.hasDays(in: day.week) else { return nil }
        return details.catchUpText(today: day)
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            WidgetWeekCircular(summary: summary)
        case .accessoryRectangular:
            WidgetWeekRectangular(summary: summary, strip: strip, catchUp: catchUpText)
        default:
            system
        }
    }

    private var system: some View {
        let isLarge: Bool = family == .systemLarge
        let goals: [WidgetWeekGoal] = WidgetText.weekGoals(summary)
        let spacing: CGFloat = isLarge ? 12 : 8
        let ringSize: CGFloat = isLarge ? 60 : 52
        let barHeight: CGFloat = isLarge ? 96 : 36
        let days: [TodayDetails.StripDay] = strip
        return VStack(alignment: .leading, spacing: spacing) {
            WeekWidgetHead(summary: summary, ringSize: ringSize, strip: days)
            WeekGoalBars(goals: goals, barHeight: barHeight)
            if isLarge {
                WeekGoalList(goals: goals)
                Spacer(minLength: 0)
            }
        }
    }
}

/// v18: the Week widget's head – the score ring, „Woche KW51“ and the week's power-hours.
/// v18 (WP21): with the days, the title and the power-hours share a line and the strip Mo–So sits under them – as high
/// as the ring, so the widget keeps its height (116 pt on the smallest iPhone).
private struct WeekWidgetHead: View {
    let summary: TodaySummary
    let ringSize: CGFloat
    var strip: [TodayDetails.StripDay] = []

    var body: some View {
        HStack(spacing: 12) {
            WeekRing(score: summary.weekScore, lineWidth: 5)
                .frame(width: ringSize, height: ringSize)
            if strip.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetWeekTitle(summary: summary)
                    WeekFocusLine(summary: summary)
                }
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        WidgetWeekTitle(summary: summary)
                        Spacer(minLength: 4)
                        WidgetWeekFocusCompact(summary: summary)
                    }
                    WidgetWeekDayStrip(days: strip)
                }
            }
        }
    }
}

/// „Woche KW51“ – the accent in tinted and clear modes.
private struct WidgetWeekTitle: View {
    let summary: TodaySummary

    var body: some View {
        Text("Woche \(summary.weekLabel)")
            .font(.headline)
            .lineLimit(1)
            .widgetAccentable()
    }
}

/// v18 (WP21): the week's power-hours in one short line ("9 von 20 PH") next to the title.
private struct WidgetWeekFocusCompact: View {
    let summary: TodaySummary

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "bolt.fill")
                .imageScale(.small)
                .foregroundStyle(widgetAccent)
            Text(WidgetText.weekFocusText(summary))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .font(.caption.weight(.semibold))
    }
}

/// v18 (WP21, DESIGN-v13 W3): the days Mo–So – today on an accent capsule, a closed day as a small ring filled by its
/// score, a sick or holiday day „–“, a past day with points still open an orange dot, days to come only their name.
private struct WidgetWeekDayStrip: View {
    let days: [TodayDetails.StripDay]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(days) { day in
                WidgetWeekDayCell(day: day)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct WidgetWeekDayCell: View {
    let day: TodayDetails.StripDay

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var isFullColor: Bool { renderingMode == .fullColor }

    /// White on the accent capsule today; days to come and unknown days quieter.
    private var labelColor: Color {
        if day.isToday { return isFullColor ? Color.white : Color.primary }
        if day.state == .upcoming || day.state == .unknown { return Color.secondary }
        return Color.primary
    }

    var body: some View {
        VStack(spacing: 2) {
            Text(day.label)
                .font(.system(.caption2, design: .rounded).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(labelColor)
                .padding(.horizontal, 4)
                .background { capsule }
            WidgetWeekDayMark(day: day)
                .frame(width: 10, height: 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.spoken))
    }

    @ViewBuilder
    private var capsule: some View {
        if day.isToday && isFullColor {
            Capsule().fill(widgetAccent)
        } else if day.isToday {
            Capsule().strokeBorder(Color.primary, lineWidth: 1)
        } else {
            Color.clear
        }
    }
}

/// The mark under a day's name.
private struct WidgetWeekDayMark: View {
    let day: TodayDetails.StripDay

    var body: some View {
        switch day.state {
        case .closed, .today:
            WidgetRingArc(progress: day.fraction, tint: widgetAccent, lineWidth: 2)
        case .filled:
            WidgetRingArc(progress: 1, tint: Color.secondary, lineWidth: 2)
        case .missed:
            Circle()
                .fill(Color.orange)
                .frame(width: 6, height: 6)
        case .excused:
            Text("–")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        case .upcoming, .unknown:
            Color.clear
        }
    }
}

// MARK: Week on the Lock Screen (v18, WP21)

/// „Woche 6,8“, the seven days as dots and „2 Tage nachtragen“ (else the week's power-hours).
private struct WidgetWeekRectangular: View {
    let summary: TodaySummary
    let strip: [TodayDetails.StripDay]
    let catchUp: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Woche \(Format.score(summary.weekScore, outOf: false))")
                .font(.headline)
                .lineLimit(1)
                .widgetAccentable()
            if strip.isEmpty {
                Text(summary.weekLabel)
                    .font(.caption)
                    .lineLimit(1)
            } else {
                WidgetWeekLockDots(days: strip)
            }
            Text(catchUp ?? WidgetText.weekFocusText(summary))
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The days as small marks for the Lock Screen's one-colour look: closed filled, today a ring, a day still to fill in an
/// outline, sick or holiday a dash, days to come a point.
private struct WidgetWeekLockDots: View {
    let days: [TodayDetails.StripDay]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                VStack(spacing: 1) {
                    Text(day.label)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    WidgetWeekLockDot(day: day)
                        .frame(width: 7, height: 7)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(day.spoken))
            }
        }
    }
}

private struct WidgetWeekLockDot: View {
    let day: TodayDetails.StripDay

    var body: some View {
        switch day.state {
        case .closed:
            Circle()
                .fill(Color.primary)
                .widgetAccentable()
        case .today:
            Circle()
                .strokeBorder(Color.primary, lineWidth: 1.5)
                .widgetAccentable()
        case .missed:
            Circle()
                .strokeBorder(Color.primary, lineWidth: 1)
        case .filled:
            Circle()
                .strokeBorder(Color.secondary, lineWidth: 1)
        case .excused:
            Capsule()
                .fill(Color.secondary)
                .frame(height: 1.5)
        case .upcoming, .unknown:
            Circle()
                .fill(Color.secondary)
                .frame(width: 3, height: 3)
        }
    }
}

/// The week's score as a ring with „KW51“.
private struct WidgetWeekCircular: View {
    let summary: TodaySummary

    private var fraction: Double {
        let score: Double = summary.weekScore ?? 0
        guard score.isFinite else { return 0 }
        return min(1, max(0, score / 10))
    }

    var body: some View {
        Gauge(value: fraction, in: 0...1) {
            Text(summary.weekLabel)
        } currentValueLabel: {
            Text(Format.score(summary.weekScore, outOf: false))
        }
        .gaugeStyle(.accessoryCircular)
    }
}

/// v18: the week's power-hours ("9 von 20 PH") with the bar when the plan has a weekly target.
private struct WeekFocusLine: View {
    let summary: TodaySummary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "bolt.fill")
                    .imageScale(.small)
                    .foregroundStyle(widgetAccent)
                Text(WidgetText.weekFocusText(summary))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(.caption.weight(.semibold))
            if WidgetText.focusWeekText(summary) != nil {
                WidgetBar(fraction: WidgetText.focusFraction(summary), tint: widgetAccent)
                    .frame(width: 96, height: 4)
            }
        }
    }
}

/// v18: one bar per annual goal, side by side.
private struct WeekGoalBars: View {
    let goals: [WidgetWeekGoal]
    let barHeight: CGFloat

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(goals) { goal in
                WeekGoalBar(goal: goal, height: barHeight)
            }
        }
    }
}

/// v18: one annual goal's bar in its goal's colour; a goal without a score yet is a dashed outline with „–“ – never
/// an empty bar that reads as 0.
private struct WeekGoalBar: View {
    let goal: WidgetWeekGoal
    let height: CGFloat

    var body: some View {
        VStack(spacing: 2) {
            bar
                .frame(height: height)
            Text(goal.key)
                .font(.system(.caption2, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(WidgetText.goalSpoken(goal)))
    }

    @ViewBuilder
    private var bar: some View {
        if let score = goal.score {
            WeekGoalFill(key: goal.key, fraction: score / 10, height: height)
        } else {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                Text("–")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)
            }
        }
    }
}

/// A scored goal's bar: a soft track and the fill in the goal's colour (accentable in tinted and clear modes).
private struct WeekGoalFill: View {
    let key: String
    let fraction: Double
    let height: CGFloat

    private var clamped: Double { min(1, max(0, fraction.isFinite ? fraction : 0)) }

    var body: some View {
        let tint: Color = GoalPalette.color(goal: key)
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 3)
                .fill(tint.opacity(0.16))
            RoundedRectangle(cornerRadius: 3)
                .fill(tint)
                .frame(height: max(3, height * CGFloat(clamped)))
                .widgetAccentable()
        }
    }
}

/// v18: the large Week widget's goals in two columns – key, title (hidden while locked) and score.
private struct WeekGoalList: View {
    let goals: [WidgetWeekGoal]

    var body: some View {
        let half: Int = (goals.count + 1) / 2
        let left: [WidgetWeekGoal] = Array(goals.prefix(half))
        let right: [WidgetWeekGoal] = Array(goals.dropFirst(half))
        HStack(alignment: .top, spacing: 12) {
            WeekGoalColumn(goals: left)
            WeekGoalColumn(goals: right)
        }
    }
}

private struct WeekGoalColumn: View {
    let goals: [WidgetWeekGoal]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(goals) { goal in
                WeekGoalRow(goal: goal)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WeekGoalRow: View {
    let goal: WidgetWeekGoal

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var keyTint: Color {
        renderingMode == .fullColor ? GoalPalette.ink(goal: goal.key) : Color.primary
    }

    private var scoreTint: Color {
        goal.score == nil ? Color.secondary : Color.primary
    }

    var body: some View {
        HStack(spacing: 5) {
            Text(goal.key)
                .font(.caption2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(keyTint)
                .frame(minWidth: 14, alignment: .leading)
            // v18: goal titles are hidden while the device is locked, like the item titles (v12 F8).
            Text(goal.title)
                .font(.caption2)
                .lineLimit(1)
                .privacySensitive()
            Spacer(minLength: 2)
            Text(Format.score(goal.score, outOf: false))
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(scoreTint)
        }
    }
}

// MARK: Bereich (v18, WP31)

/// v18 (WP31): the „Bereich“ widget – one category of today as a checklist: its key in the goal's colour and its title,
/// the ring (done / due), then the open items with ✓ (small three, medium five); „Alles erledigt“ with the ring full
/// once no required item is open (an open „Nebensache“ is a grey row, never a count). The widget passes its
/// environment's family; the app's gallery passes each size by hand.
struct CategoryWidgetContent: View {
    let card: TodayDetails.CategoryCard
    let family: WidgetFamily

    private var rowLimit: Int {
        family == .systemMedium ? 5 : 3
    }

    private var rows: [TodayDetails.ItemLine] {
        Array(card.items.prefix(rowLimit))
    }

    var body: some View {
        if family == .systemMedium {
            medium
        } else {
            small
        }
    }

    /// The ring with the key and the title on top, the rows or the state below.
    private var small: some View {
        VStack(alignment: .leading, spacing: 8) {
            CategoryWidgetSmallHead(card: card)
            CategoryWidgetBody(card: card, rows: rows, spacing: 4)
            Spacer(minLength: 0)
        }
    }

    /// The ring, the key and the title on the left; how many are open and the rows on the right.
    private var medium: some View {
        HStack(alignment: .top, spacing: 12) {
            CategoryWidgetSide(card: card)
            // Five rows and the count fit 116 points – the medium widget's height on the smallest iPhone.
            VStack(alignment: .leading, spacing: 3) {
                // „Noch 4 offen“ above the rows (without rows the state below says it).
                if card.state == .open && !rows.isEmpty {
                    Text(card.statusText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .invalidatableContent()
                }
                CategoryWidgetBody(card: card, rows: rows, spacing: 3)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// v18 (WP31): the ring of the „Bereich“ widget – done / due in the goal's colour, "2/5" inside; full and green with a
/// check once everything is done.
private struct CategoryWidgetRing: View {
    let card: TodayDetails.CategoryCard
    let lineWidth: CGFloat

    private var tint: Color {
        if card.state == .allDone { return GoalPalette.statusGreenText }
        if card.key.isEmpty { return widgetAccent }
        return GoalPalette.color(goal: card.key)
    }

    var body: some View {
        ZStack {
            WidgetRingArc(progress: card.fraction, tint: tint, lineWidth: lineWidth)
            if card.state == .allDone {
                Image(systemName: "checkmark")
                    .font(.system(.callout, design: .rounded).weight(.bold))
                    .foregroundStyle(tint)
                    .widgetAccentable()
            } else {
                Text(card.ringText)
                    .font(.system(.caption, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .padding(lineWidth)
                    .widgetAccentable()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.spoken)
    }
}

/// v18 (WP31): the category's key as a pill in its goal's colour and its title; „Bereich“ without a category.
private struct CategoryWidgetName: View {
    let card: TodayDetails.CategoryCard
    /// The title's lines: one on the small widget, two in the medium widget's narrow column.
    let titleLines: Int

    private var shownTitle: String {
        if !card.title.isEmpty { return card.title }
        return card.key.isEmpty ? "Bereich" : ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !card.key.isEmpty {
                WidgetKeyPill(key: card.key)
            }
            if !shownTitle.isEmpty {
                // v12 F8: titles are hidden while the device is locked.
                Text(shownTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(titleLines)
                    .minimumScaleFactor(0.75)
                    .privacySensitive()
                    .widgetAccentable()
            }
        }
    }
}

/// v18 (WP31): the small widget's top – the ring, the key and the title.
private struct CategoryWidgetSmallHead: View {
    let card: TodayDetails.CategoryCard

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            CategoryWidgetRing(card: card, lineWidth: 5)
                .frame(width: 44, height: 44)
                .invalidatableContent()
            CategoryWidgetName(card: card, titleLines: 1)
            Spacer(minLength: 0)
        }
    }
}

/// v18 (WP31): the medium widget's left column – the ring, the key and the title.
private struct CategoryWidgetSide: View {
    let card: TodayDetails.CategoryCard

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CategoryWidgetRing(card: card, lineWidth: 6)
                .frame(width: 52, height: 52)
                .invalidatableContent()
            CategoryWidgetName(card: card, titleLines: 2)
        }
        .frame(width: 96, alignment: .leading)
    }
}

/// v18 (WP31): the open items as rows with ✓ – or, with nothing to tick, the state: „Alles erledigt“, „Tag
/// abgeschlossen“, „Heute nichts fällig“ …
private struct CategoryWidgetBody: View {
    let card: TodayDetails.CategoryCard
    let rows: [TodayDetails.ItemLine]
    let spacing: CGFloat

    var body: some View {
        if card.state == .open && !rows.isEmpty {
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(rows) { item in
                    CategoryItemButton(item: item, card: card)
                }
            }
        } else {
            CategoryWidgetState(card: card)
        }
    }
}

/// v18 (WP31): one open item – a button that ticks it (✓ only, like the Today widget's rows; ½, ✗ and „Entfällt“ stay in
/// the app). Without a day to tick on it only shows.
private struct CategoryItemButton: View {
    let item: TodayDetails.ItemLine
    let card: TodayDetails.CategoryCard

    private var spoken: String {
        item.isRequired ? "\(item.title), als erledigt markieren" : "\(item.title), Nebensache, als erledigt markieren"
    }

    var body: some View {
        if card.canTick {
            Button(intent: MarkDoneFromWidgetIntent(itemKey: item.id, dayKey: card.dayKey)) {
                CategoryItemLine(item: item, goalKey: card.key, isButton: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spoken)
            .invalidatableContent()
        } else {
            CategoryItemLine(item: item, goalKey: card.key, isButton: false)
        }
    }
}

/// v18 (WP31): an open item as a checklist row – the circle in the goal's colour, then the title; a „Nebensache“ in the
/// secondary colour.
private struct CategoryItemLine: View {
    let item: TodayDetails.ItemLine
    let goalKey: String
    let isButton: Bool

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var symbolTint: Color {
        guard renderingMode == .fullColor, !goalKey.isEmpty else { return Color.secondary }
        return GoalPalette.ink(goal: goalKey)
    }

    private var titleTint: Color {
        item.isRequired ? Color.primary : Color.secondary
    }

    var body: some View {
        HStack(spacing: 6) {
            if isButton {
                Image(systemName: "circle")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(symbolTint)
            }
            // v12 F8: item titles are hidden while the device is locked.
            Text(item.title)
                .font(.caption)
                .foregroundStyle(titleTint)
                .lineLimit(1)
                .privacySensitive()
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// v18 (WP31): the state with nothing to tick – „Alles erledigt“ with a check in the status green, or the state's words
/// („Tag abgeschlossen“, „Heute nichts fällig“, „Neuer Tag – tippen“ …). Open items of a file without the item list
/// (an older app version) show as their count.
private struct CategoryWidgetState: View {
    let card: TodayDetails.CategoryCard

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var doneTint: Color {
        renderingMode == .fullColor ? GoalPalette.statusGreenText : Color.primary
    }

    private var detail: String? {
        switch card.state {
        case .allDone, .closed:
            guard card.total > 0 else { return nil }
            return "\(card.done) von \(card.total) erledigt"
        case .open:
            return "In Thalia abhaken"
        default:
            return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if card.state == .allDone {
                Label(card.statusText, systemImage: "checkmark.circle")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(doneTint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Text(card.statusText)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            if let detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .invalidatableContent()
    }
}
#endif
