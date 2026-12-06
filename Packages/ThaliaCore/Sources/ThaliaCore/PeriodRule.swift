import Foundation

// The period null rule (TASKS-v12 §1.4): a rule over a range of days (a quarter …) for one category. It is
// triggered by a confirmed event on any day of the range – a measure above its threshold ("> 0") or an item
// marked ✗. Missing values, an empty item or a left-out item are no event. The status is never stored: it is
// computed from all days of the range on every read, so a correction (value 0, ✗ removed) lifts it at once.
// It changes only the category's period score (the average of its week scores in the range → 0); day and week
// scores stay as they are, tracking goes on. The day null rule (`ko` on an item) is separate and unchanged.
// Titles, categories and triggers are the owner's data; the texts here stay neutral.

/// A period rule (`plan.rule.<id>`).
public struct PeriodRule: SettingRecord, Equatable {
    public static let prefix = SettingKeys.periodRule
    public static let fieldNames: Set<String> = ["id", "title", "category", "from", "to", "measure", "threshold", "item", "note",
                                                 "createdAt", "modifiedAt", "deletedAt"]
    /// A measure triggers when its day value is above 0 ("bestätigter Konsum").
    public static let defaultThreshold = "> 0"

    public var id: String
    public var title: String
    /// The category whose period score the rule sets to 0 ("1.3").
    public var categoryKey: String
    public var from: DayKey
    public var to: DayKey
    /// A measure's code: its day value (the sum of the day's entries) beyond `threshold` is an event.
    public var measureCode: String?
    /// A `Target` text (default "> 0").
    public var threshold: String
    /// An item's code: ✗ on a day is an event.
    public var itemCode: String?
    /// The owner's description.
    public var note: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var deletedAt: Date?
    public var unknown: [String: JSONValue]

    public init(id: String = PeriodRule.newID(), title: String, categoryKey: String, from: DayKey, to: DayKey, measureCode: String? = nil,
                threshold: String = PeriodRule.defaultThreshold, itemCode: String? = nil, note: String = "", createdAt: Date = Date(),
                modifiedAt: Date? = nil, deletedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.categoryKey = categoryKey
        self.from = from
        self.to = to
        self.measureCode = measureCode.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        self.threshold = threshold
        self.itemCode = itemCode.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        self.note = note
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
        self.deletedAt = deletedAt
        unknown = [:]
    }

    public init(fields object: [String: JSONValue]) {
        let f = RecordFields(object)
        id = f.text("id")
        title = f.text("title")
        categoryKey = f.text("category")
        from = f.day("from") ?? f.day("to") ?? DayKey(ordinal: 0)
        to = f.day("to") ?? from
        measureCode = f.optional("measure")
        threshold = f.optional("threshold") ?? PeriodRule.defaultThreshold
        itemCode = f.optional("item")
        note = f.text("note")
        createdAt = f.date("createdAt") ?? f.date("modifiedAt") ?? Date(timeIntervalSince1970: 0)
        modifiedAt = f.date("modifiedAt") ?? createdAt
        deletedAt = f.date("deletedAt")
        unknown = PeriodRule.unknownFields(in: object)
    }

    public var fields: [String: JSONValue] {
        var w = FieldWriter()
        w.set("id", id)
        w.set("title", title)
        w.set("category", categoryKey)
        w.set("from", from)
        w.set("to", to)
        w.set("measure", measureCode)
        w.set("threshold", threshold)
        w.set("item", itemCode)
        w.set("note", note)
        w.set("createdAt", createdAt)
        w.set("modifiedAt", modifiedAt)
        w.set("deletedAt", deletedAt)
        return w.object
    }

    public init(from decoder: Decoder) throws { try self.init(settingFrom: decoder) }
    public func encode(to encoder: Encoder) throws { try encodeSetting(to: encoder) }

    /// The threshold that counts (an unreadable one counts as "> 0"). Audit v12: a bare number means "more than"
    /// ("0" → "> 0") – `Target.parse` reads it as "≥ 0", and a correction to 0 must lift the rule.
    public var target: Target {
        let trimmed: String = threshold.trimmingCharacters(in: .whitespaces)
        if let first = trimmed.first, first.isNumber, let parsed = Target.parse("> " + trimmed) { return parsed }
        return Target.parse(trimmed) ?? Target(.above, 0)
    }

    /// The first and last day (a range typed backwards still counts).
    public var start: DayKey { min(from, to) }
    public var end: DayKey { max(from, to) }

    /// Has a measure or an item to watch.
    public var hasTrigger: Bool { measureCode != nil || itemCode != nil }

    public func contains(_ day: DayKey) -> Bool { day >= start && day <= end }

    /// Its range touches `week`.
    public func touches(_ week: WeekKey) -> Bool { start <= week.sunday && end >= week.monday }

    /// "01.01.–31.03.2027"
    public var rangeText: String { PlanBasis.rangeLabel(start, end) }

    /// The weeks of its period score: those whose Thursday lies in the range (the ISO rule), so two back-to-back
    /// ranges never share a week.
    public var weeks: [WeekKey] {
        var result: [WeekKey] = []
        var week = start.week
        while week.monday <= end, result.count < 600 {
            let thursday = week.day(.thursday)
            if contains(thursday) { result.append(week) }
            week = week.adding(weeks: 1)
        }
        return result
    }

    /// "Messwert „konsum“ > 0 oder Punkt „1.3-02“ mit ✗"; "kein Auslöser" without one.
    public var triggerText: String {
        var parts: [String] = []
        if let measureCode { parts.append("Messwert \u{201E}\(measureCode)\u{201C} \(target.label)") }
        if let itemCode { parts.append("Punkt \u{201E}\(itemCode)\u{201C} mit ✗") }
        return parts.isEmpty ? "kein Auslöser" : parts.joined(separator: " oder ")
    }

    /// The rules for `week` (prompt section E, the week report): not in the trash, range touching the week, by start.
    public static func touching(_ week: WeekKey, rules: [PeriodRule]) -> [PeriodRule] {
        rules.filter { $0.deletedAt == nil && $0.touches(week) }
            .sorted { ($0.start, $0.title.lowercased(), $0.id) < ($1.start, $1.title.lowercased(), $1.id) }
    }

    /// "Di 12.01.2027"
    static func longDay(_ day: DayKey) -> String { "\(day.weekday.short) \(PlanBasis.dateLabel(day))" }

    /// "„Titel“", with `showID` "„Titel“ (id r-thema-q1)".
    static func promptTitle(_ rule: PeriodRule, showID: Bool) -> String {
        "\u{201E}\(PeriodRuleStatus.title(rule))\u{201C}" + (showID && !rule.id.isEmpty ? " (id \(rule.id))" : "")
    }

    /// v13 §1.2.3, prompt section E: every rule not in the trash with its id – first those touching `week`, with their
    /// status (`status`, up to the day the prompt is copied), then the others by start ("… · betrifft KW2 nicht"), so a
    /// rule of the plan basis that is already there is never created twice. Empty without rules (no section E).
    public static func promptLines(for week: WeekKey, rules: [PeriodRule], categoryTitles: [String: String] = [:],
                                   status: (PeriodRule) -> PeriodRuleStatus) -> [String] {
        let touching = PeriodRule.touching(week, rules: rules)
        let touchingIDs = Set(touching.map(\.id))
        let others = rules.filter { $0.deletedAt == nil && !touchingIDs.contains($0.id) }
            .sorted { ($0.start, $0.title.lowercased(), $0.id) < ($1.start, $1.title.lowercased(), $1.id) }
        var lines = touching.map { rule in
            status(rule).promptLine(rule: rule, categoryTitle: categoryTitles[rule.categoryKey], showID: true)
        }
        for rule in others {
            var parts = [promptTitle(rule, showID: true)]
            let category = [rule.categoryKey, categoryTitles[rule.categoryKey] ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            if !category.isEmpty { parts.append("Kategorie \(category)") }
            parts.append(rule.rangeText)
            parts.append("Auslöser: \(rule.triggerText)")
            parts.append("betrifft \(week.label) nicht")
            lines.append(parts.joined(separator: " · "))
        }
        return lines
    }

    /// "12.01."
    static func shortDate(_ day: DayKey) -> String { "\(Format.pad(day.day, 2)).\(Format.pad(day.month, 2))." }
}

/// A confirmed event of a period rule: a measure beyond its threshold or an item marked ✗ on a day.
public struct PeriodRuleEvent: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        /// The measure's day value (sum of the day's entries).
        case measure(code: String, value: Double)
        /// The item was marked ✗.
        case item(code: String)
    }

    public var day: DayKey
    public var source: Source
    /// The measure's or item's title in that week (its code when the plan doesn't have it).
    public var title: String
    public var unit: String

    public init(day: DayKey, source: Source, title: String, unit: String = "") {
        self.day = day
        self.source = source
        self.title = title
        self.unit = unit
    }

    /// "„Titel“ 2 Stk." / "„Titel“ ✗"
    public var text: String {
        switch source {
        case .measure(_, let value): return "\u{201E}\(title)\u{201C} \(Format.measure(value, unit: unit))"
        case .item: return "\u{201E}\(title)\u{201C} ✗"
        }
    }
}

/// A period rule's status, computed from every day of its range up to today – never stored.
public struct PeriodRuleStatus: Equatable, Sendable {
    public var ruleID: String
    public var from: DayKey
    public var to: DayKey
    /// The last day checked: min(end, today); nil before the range begins.
    public var checkedThrough: DayKey?
    /// Every confirmed event, by day (a measure before an item on the same day).
    public var events: [PeriodRuleEvent]
    /// Days checked on which a planned trigger has no value or no mark ("Tage ohne Angabe").
    public var gapDays: [DayKey]
    /// Days checked on which the measure or the item was planned.
    public var plannedDays: Int
    /// Today is after the range.
    public var isOver: Bool

    public init(ruleID: String, from: DayKey, to: DayKey, checkedThrough: DayKey? = nil, events: [PeriodRuleEvent] = [],
                gapDays: [DayKey] = [], plannedDays: Int = 0, isOver: Bool = false) {
        self.ruleID = ruleID
        self.from = from
        self.to = to
        self.checkedThrough = checkedThrough
        self.events = events
        self.gapDays = gapDays
        self.plannedDays = plannedDays
        self.isOver = isOver
    }

    /// The status of `rule` on `today`, from all days of its range up to today (§1.4.2–3). Days before `from` never
    /// count; missing data is never an event.
    /// - Parameters:
    ///   - items: the plans' items of the weeks in the range (any weeks; others are ignored) – an item is planned on a
    ///     day when its week holds it with schedule `fix` and its days include the day (`ItemRecord.applies`).
    ///   - measures: the plans' measures – planned on a day when the day's week holds the code and its days include it.
    ///   - entries: recorded values; a day's value is the sum of its entries' values (counts).
    ///   - marks: the marks; ✗ (`.missed`) is an event, any other mark is an answer, a cleared one (nil) none.
    public init(rule: PeriodRule, today: DayKey, items: [ItemRecord] = [], measures: [MeasureRecord] = [], entries: [EntryRecord] = [],
                marks: [MarkRecord] = []) {
        let last = min(rule.end, today)
        self.init(ruleID: rule.id, from: rule.start, to: rule.end, checkedThrough: last >= rule.start ? last : nil,
                  isOver: today > rule.end)
        guard last >= rule.start, rule.hasTrigger else { return }
        let range = rule.start...last
        let measureCode = rule.measureCode
        let itemCode = rule.itemCode
        var values: [DayKey: Double] = [:]
        if let measureCode {
            for entry in entries where entry.code == measureCode && range.contains(entry.day) {
                guard let value = entry.value, value.isFinite else { continue }
                values[entry.day, default: 0] += value
            }
        }
        var missed: Set<DayKey> = []
        var answered: Set<DayKey> = []
        if let itemCode {
            for mark in marks where mark.itemCode == itemCode && range.contains(mark.day) {
                guard let value = mark.mark else { continue }
                answered.insert(mark.day)
                if value == .missed { missed.insert(mark.day) }
            }
        }
        let measuresByWeek = Dictionary(grouping: measures.filter { $0.code == measureCode }, by: \.week)
        let itemsByWeek = Dictionary(grouping: items.filter { $0.code == itemCode }, by: \.week)
        let target = rule.target
        var events: [PeriodRuleEvent] = []
        var gaps: [DayKey] = []
        var planned = 0
        var day = rule.start
        while day <= last {
            let week = day.week
            let measure = measuresByWeek[week]?.first
            let item = itemsByWeek[week]?.first
            let measurePlanned = measureCode != nil && (measuresByWeek[week]?.contains { $0.days.contains(day.weekday) } ?? false)
            let itemPlanned = itemCode != nil && (itemsByWeek[week]?.contains { $0.schedule == .fixed && $0.applies(on: day) } ?? false)
            if measurePlanned || itemPlanned { planned += 1 }
            if let measureCode, let value = values[day], target.isMet(value) {
                let known = measure ?? PeriodRuleStatus.latest(measures, code: measureCode, before: week)
                events.append(PeriodRuleEvent(day: day, source: .measure(code: measureCode, value: value), title: known?.title ?? measureCode,
                                              unit: known?.unit ?? ""))
            }
            if let itemCode, missed.contains(day) {
                let title = item?.title ?? items.filter { $0.code == itemCode && $0.week <= week }.max { $0.week < $1.week }?.title ?? itemCode
                events.append(PeriodRuleEvent(day: day, source: .item(code: itemCode), title: title))
            }
            if (measurePlanned && values[day] == nil) || (itemPlanned && !answered.contains(day)) { gaps.append(day) }
            day = day.adding(days: 1)
        }
        self.events = events
        gapDays = gaps
        plannedDays = planned
    }

    static func latest(_ measures: [MeasureRecord], code: String, before week: WeekKey) -> MeasureRecord? {
        let own = measures.filter { $0.code == code }
        return own.filter { $0.week <= week }.max { $0.week < $1.week } ?? own.max { $0.week < $1.week }
    }

    public var isTriggered: Bool { !events.isEmpty }
    /// The first confirmed event – the day the rule was triggered.
    public var firstEvent: PeriodRuleEvent? { events.first }
    public var hasStarted: Bool { checkedThrough != nil }
    /// Days checked so far.
    public var checkedDays: Int { checkedThrough.map { $0.ordinal - from.ordinal + 1 } ?? 0 }

    /// The badge (§1.4.5): "Regel ausgelöst" (red), "läuft · ohne Verstoß", "beendet · ohne Verstoß", "beginnt am 01.01.2027".
    public var badge: String {
        if isTriggered { return "Regel ausgelöst" }
        if !hasStarted { return "beginnt am \(PlanBasis.dateLabel(from))" }
        return isOver ? "beendet · ohne Verstoß" : "läuft · ohne Verstoß"
    }

    /// "3 Tage ohne Angabe", "alle geplanten Tage belegt", "an keinem Tag geplant"; nil before the range begins.
    /// "Kein bestätigter Verstoß" is not "fully recorded" – both are said (§1.4.3).
    public var gapText: String? {
        guard hasStarted else { return nil }
        if !gapDays.isEmpty { return "\(Format.count(gapDays.count, "Tag", "Tage")) ohne Angabe" }
        return plannedDays > 0 ? "alle geplanten Tage belegt" : "an keinem Tag geplant"
    }

    /// For the app: "Ausgelöst am Di 12.01.2027: „Titel“ 2 Stk. · 3 Tage ohne Angabe", "Kein bestätigter Verstoß bis
    /// So 10.01.2027 · alle geplanten Tage belegt", "Beginnt am 01.01.2027".
    public var summary: String {
        guard let checked = checkedThrough else { return "Beginnt am \(PlanBasis.dateLabel(from))" }
        let head: String
        if let first = firstEvent {
            head = "Ausgelöst am \(PeriodRule.longDay(first.day)): \(first.text)"
        } else {
            head = "Kein bestätigter Verstoß bis \(PeriodRule.longDay(checked))"
        }
        return [head, gapText].compactMap { $0 }.joined(separator: " · ")
    }

    /// The week report's line: "Zeitraum-Regel „Titel“ (01.01.–31.03.2027): Ausgelöst am …".
    public func reportLine(rule: PeriodRule) -> String {
        "Zeitraum-Regel \u{201E}\(PeriodRuleStatus.title(rule))\u{201C} (\(rule.rangeText)): \(summary)"
    }

    /// The line of prompt section E (without "- "): "„Titel“ · Kategorie 1.3 Name · 01.01.–31.03.2027 · Auslöser: … ·
    /// ausgelöst: ja – erstes bestätigtes Ereignis Di 12.01.2027 („Titel“ 2 Stk.) · Tage ohne Angabe: 3 (Mi 06.01., …)".
    /// v13: `showID` names the rule's id after the title – "„Titel“ (id r-thema-q1) · …" – for `regel` rows.
    public func promptLine(rule: PeriodRule, categoryTitle: String? = nil, showID: Bool = false) -> String {
        var parts = [PeriodRule.promptTitle(rule, showID: showID)]
        let category = [rule.categoryKey, categoryTitle ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        if !category.isEmpty { parts.append("Kategorie \(category)") }
        parts.append(rule.rangeText)
        parts.append("Auslöser: \(rule.triggerText)")
        if let checked = checkedThrough {
            if let first = firstEvent {
                parts.append("ausgelöst: ja – erstes bestätigtes Ereignis \(PeriodRule.longDay(first.day)) (\(first.text))")
            } else {
                parts.append("ausgelöst: nein (geprüft bis \(PeriodRule.longDay(checked)))")
            }
            var gaps = "Tage ohne Angabe: \(gapDays.count)"
            if !gapDays.isEmpty {
                let shown = gapDays.prefix(5).map(PlanBasis.dayLabel).joined(separator: ", ")
                gaps += " (\(shown)\(gapDays.count > 5 ? ", …" : ""))"
            }
            parts.append(gaps)
        } else {
            parts.append("beginnt am \(PlanBasis.dateLabel(from))")
        }
        let note = rule.note.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        if !note.isEmpty { parts.append("Beschreibung: \(note)") }
        return parts.joined(separator: " · ")
    }

    static func title(_ rule: PeriodRule) -> String {
        let title = rule.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? "Zeitraum-Regel" : title
    }
}

/// A category's period score under a period rule (§1.4.4): the average of its week scores in the range – 0 once the
/// rule is triggered. Day and week scores stay as they are.
public struct PeriodRuleScore: Equatable, Sendable {
    /// The average of the category's week scores in the range; nil when none is scored (no division by 0).
    public var average: Double?
    /// The weeks it averages.
    public var weeks: Int
    /// The day of the first confirmed event; nil while the rule isn't triggered.
    public var triggeredOn: DayKey?

    public init(average: Double?, weeks: Int, triggeredOn: DayKey? = nil) {
        self.average = average
        self.weeks = weeks
        self.triggeredOn = triggeredOn
    }

    /// From the stored category week scores (`GoalTrack.Week`, e.g. `score.<week>`): weeks of the rule's period
    /// (`PeriodRule.weeks`), excused weeks and weeks without a score of the category left out.
    public init(rule: PeriodRule, status: PeriodRuleStatus?, weeks: [GoalTrack.Week]) {
        let counted = Set(rule.weeks)
        let values = weeks.filter { !$0.isExcused && counted.contains($0.week) }.compactMap { $0.scores[rule.categoryKey] }.filter(\.isFinite)
        self.init(average: values.isEmpty ? nil : values.reduce(0, +) / Double(values.count), weeks: values.count,
                  triggeredOn: status?.firstEvent?.day)
    }

    public var isTriggered: Bool { triggeredOn != nil }

    /// The score that counts: 0 once triggered, else the average (nil: nothing scored).
    public var score: Double? { isTriggered ? 0 : average }

    /// "Ø 8,4 → 0 (Regel ausgelöst am 12.12.)", "Ø 8,4", "0 (Regel ausgelöst am 12.12.)" without a scored week,
    /// "–" without anything.
    public var text: String {
        let shown = average.map { "Ø \(Format.score($0))" }
        guard let day = triggeredOn else { return shown ?? "–" }
        let rule = "0 (Regel ausgelöst am \(PeriodRule.shortDate(day)))"
        return shown.map { "\($0) → \(rule)" } ?? rule
    }
}
