import Foundation

// Kv13: „Bisher“ in step 4 of „Woche mit Thalia planen“ („Kommende Woche“). Per annual goal it shows what the latest
// planned week before the target had – the goal's categories with their items and measures – and what the section's
// „Jede Woche neu“ fields and its note said the last time. The person compares and only types what changes, instead of
// holding the old notes next to the form. Reads only; nothing here writes.

/// What a goal's section of the planning form had before the planned week.
public struct PlanBaseline: Equatable, Sendable {
    /// An item or a measure of the plan: "Krafttraining" – "Mo, Mi, Fr".
    public struct Line: Equatable, Sendable, Identifiable {
        /// The item's or measure's code.
        public var id: String
        public var title: String
        /// "Mo, Di, Do", "3× pro Woche (Mo–Fr)", "≥ 150 g pro Tag".
        public var detail: String
        public var isMeasure: Bool

        public init(id: String, title: String, detail: String, isMeasure: Bool = false) {
            self.id = id
            self.title = title
            self.detail = detail
            self.isMeasure = isMeasure
        }

        /// "Krafttraining (Mo, Mi, Fr): " – the start of a change line for „Änderungen für diese Woche“.
        public var changeStart: String {
            detail.isEmpty ? "\(title): " : "\(title) (\(detail)): "
        }
    }

    /// A category with its lines, in sheet order.
    public struct Group: Equatable, Sendable, Identifiable {
        /// The category key ("1.2").
        public var id: String
        public var title: String
        public var lines: [Line]

        public init(id: String, title: String, lines: [Line]) {
            self.id = id
            self.title = title
            self.lines = lines
        }
    }

    /// A „Jede Woche neu“ field or the note, as it was last filled in before the planned week.
    public struct Earlier: Equatable, Sendable, Identifiable {
        /// The field id, or `noteID` for the note.
        public var id: String
        public var label: String
        public var value: String
        public var week: WeekKey

        public init(id: String, label: String, value: String, week: WeekKey) {
            self.id = id
            self.label = label
            self.value = value
            self.week = week
        }
    }

    public static let noteID = "notiz"
    /// Older entries than this many weeks before the planned week are left out – they no longer say what applies.
    public static let earlierWeeks = 8

    /// The week the groups come from (the latest planned week before the target); nil without one.
    public var week: WeekKey?
    public var groups: [Group]
    public var earlier: [Earlier]

    public init(week: WeekKey?, groups: [Group] = [], earlier: [Earlier] = []) {
        self.week = week
        self.groups = groups
        self.earlier = earlier
    }

    public var isEmpty: Bool { groups.isEmpty && earlier.isEmpty }

    /// Items and measures together.
    public var lineCount: Int { groups.reduce(0) { $0 + $1.lines.count } }

    /// "KW52 · 3 Kategorien · 14 Punkte", "KW52 · 1 Kategorie · 1 Punkt", "Zuletzt eingetragen" without a plan.
    public var summary: String {
        guard let week, !groups.isEmpty else { return earlier.isEmpty ? "" : "Zuletzt eingetragen" }
        let categories: String = groups.count == 1 ? "1 Kategorie" : "\(groups.count) Kategorien"
        let lines: String = lineCount == 1 ? "1 Punkt" : "\(lineCount) Punkte"
        return "\(week.label) · \(categories) · \(lines)"
    }

    // MARK: Building

    /// The baseline of `section` for the planned week `target`: the goal's groups from `plan` (the export of the latest
    /// planned week before `target`, `planWeek`) and the section's earlier entries from `answers`. A section without a
    /// goal has only earlier entries.
    public static func build(section: PlanFormSection, target: WeekKey, plan: PlanCSV.Document?, planWeek: WeekKey?,
                             answers: [PlanFormAnswers]) -> PlanBaseline {
        var groups: [Group] = []
        if let goalKey = section.goalKey, let plan, let planWeek {
            groups = Self.groups(goalKey: goalKey, week: planWeek, categories: plan.categories, items: plan.items,
                                 measures: plan.measures)
        }
        return PlanBaseline(week: groups.isEmpty ? nil : planWeek, groups: groups,
                            earlier: earlier(section: section, before: target, answers: answers))
    }

    /// The goal's categories of `week` with their items and measures, in sheet order; categories without either are
    /// left out.
    public static func groups(goalKey: String, week: WeekKey, categories: [CategoryRecord], items: [ItemRecord],
                              measures: [MeasureRecord]) -> [Group] {
        let mine: [CategoryRecord] = categories.filter { $0.goalKey == goalKey }
            .sorted { CategoryRecord.sortKey($0.key).lexicographicallyPrecedes(CategoryRecord.sortKey($1.key)) }
        var seen: Set<String> = []
        return mine.compactMap { category -> Group? in
            guard seen.insert(category.key).inserted else { return nil }
            let itemLines: [Line] = items.filter { $0.week == week && $0.categoryKey == category.key }
                .sorted { ($0.position, $0.code) < ($1.position, $1.code) }
                .map { Line(id: $0.code, title: $0.title, detail: itemDetail($0)) }
            let measureLines: [Line] = measures.filter { $0.week == week && $0.categoryKey == category.key }
                .sorted { ($0.position, $0.code) < ($1.position, $1.code) }
                .map { Line(id: "m-" + $0.code, title: $0.title, detail: measureDetail($0), isMeasure: true) }
            let lines: [Line] = itemLines + measureLines
            return lines.isEmpty ? nil : Group(id: category.key, title: category.title, lines: lines)
        }
    }

    /// The section's „Jede Woche neu“ fields and its note, each as last filled in within `earlierWeeks` weeks before
    /// `week` (fields that carry over already show their value in the form).
    public static func earlier(section: PlanFormSection, before week: WeekKey, answers: [PlanFormAnswers]) -> [Earlier] {
        let oldest: WeekKey = week.adding(weeks: -earlierWeeks)
        let entries: [PlanFormAnswers] = answers
            .filter { $0.sectionID == section.id && $0.deletedAt == nil && $0.week < week && $0.week >= oldest }
            .sorted { ($0.week, $0.modifiedAt) > ($1.week, $1.modifiedAt) }
        var result: [Earlier] = []
        for field in section.formFields where field.carry == .fresh {
            for entry in entries {
                guard let stored = entry.values[field.id], stored.state == .value, !PlanForm.isBlank(stored.value) else { continue }
                result.append(Earlier(id: field.id, label: field.label, value: stored.value, week: entry.week))
                break
            }
        }
        if let entry = entries.first(where: { !PlanForm.isBlank($0.note) }) {
            result.append(Earlier(id: noteID, label: "Notiz", value: entry.note, week: entry.week))
        }
        return result
    }

    // MARK: Texts

    /// "Mo, Mi, Fr", "täglich", "3× pro Woche", "3× pro Woche (Mo–Fr)", "bedingt", "optional · Sa, So",
    /// "Wochenfortschritt", with the threshold ("≥ 150") and „Nebensache“ when set.
    public static func itemDetail(_ item: ItemRecord) -> String {
        var parts: [String] = []
        let days: String? = item.days == .everyDay ? nil : item.days.label
        switch item.schedule {
        case .fixed:
            parts.append(item.days.label)
        case .weekly(let count):
            parts.append(days.map { "\(count)× pro Woche (\($0))" } ?? "\(count)× pro Woche")
        case .conditional, .optional, .progress:
            parts.append(item.schedule.label)
            if let days { parts.append(days) }
        }
        if let target = item.target { parts.append(target.label) }
        if item.secondary { parts.append("Nebensache") }
        return parts.joined(separator: " · ")
    }

    /// "≥ 150 g pro Tag", "≤ 23:00 pro Tag · Mo–Fr", "in kg, ohne Ziel", with „Nebensache“ when set.
    public static func measureDetail(_ measure: MeasureRecord) -> String {
        var parts: [String] = []
        let unit: String = measure.unit.trimmingCharacters(in: .whitespaces)
        if let target = measure.target {
            parts.append([target.label, target.isTime ? "" : unit, measure.period.label].filter { !$0.isEmpty }.joined(separator: " "))
        } else {
            parts.append(unit.isEmpty ? "ohne Ziel" : "in \(unit), ohne Ziel")
        }
        if measure.days != .everyDay { parts.append(measure.days.label) }
        if measure.secondary { parts.append("Nebensache") }
        return parts.joined(separator: " · ")
    }
}
