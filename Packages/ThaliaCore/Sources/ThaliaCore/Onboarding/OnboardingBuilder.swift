import Foundation

// Kv12 wave 2 – from the onboarding's draft to what Thalia stores (spec "Core" 4):
//   - `document(draft, firstWeek:)`: a plan file in the import format (goal, category, week, day, measure and item rows of the
//     first week; the goal results as `record` rows) – applied through the existing import (preview, apply, Undo), so it
//     reads without skipped rows or warnings
//   - `records(draft)`: the profile (`profile.main`), the weekly rules as plan basis sections (kind "regel") and the goal year
//     (`goal.start`, `goal.end`, `goal.review`, `goal.motto`) – saved with the store's own calls
// Keys like the app numbers them (`GoalStructureTexts`): goals "1"…"n" in the draft's order, categories "n.1", "n.2" …,
// items "n.m-01" …, measures by their name ("seiten", "bettzeit"; "_2" when taken).

/// The keys the draft's goals and categories get (by their draft ids).
public struct OnboardingKeys: Equatable, Sendable {
    /// `Goal.id` → "1"
    public var goals: [String: String]
    /// `Category.id` → "1.1" (a goal without a category gets one with its own title, id "<goal id>#")
    public var categories: [String: String]
}

/// The records "Thalia einrichten" saves besides the plan file.
public struct OnboardingRecords: Equatable, Sendable {
    /// `profile.main`, origin "onboarding".
    public var profile: ThaliaProfile
    /// The weekly rules (and the work days) as plan basis sections of kind "regel".
    public var planBasis: [PlanBasisEntry]
    /// The goal year (`TrackerStore.setGoalPeriod`).
    public var goalPeriod: GoalPeriod
    /// The same goal year as plain settings: `goal.start`, `goal.end`, `goal.review`, `goal.motto`.
    public var settings: [SettingRow]
    /// The goal results (`goal.result.<id>`). The plan file carries them as `record` rows already, so importing the
    /// file saves them (with its Undo); save these only where the file is not imported.
    public var results: [GoalResult]
}

/// What the summary step lists before anything is created.
public struct OnboardingSummary: Equatable, Sendable {
    public var week: WeekKey
    public var goals: Int
    public var categories: Int
    /// Chosen trackers.
    public var trackers: Int
    public var items: Int
    public var measures: Int
    public var results: Int
    /// Plan basis sections (weekly rules, work days).
    public var rules: Int
    /// "3 Jahresziele · 5 Kategorien", "9 Tracker: 8 Punkte, 4 Messwerte", "2 Jahresergebnisse", "2 Regeln in der Planbasis",
    /// "Erste Woche: KW52 (21.–27. Dez.)".
    public var lines: [String]
}

public enum OnboardingBuilder {
    /// The first week's row.
    static let weekTitle = "Erste Woche mit Thalia"
    static let weekDetails = "Aus „Thalia einrichten“. Die nächsten Wochen entstehen beim Planen."

    // MARK: Keys

    /// One goal of the draft as it is built: its key, its categories (with keys) and their chosen trackers.
    struct BuiltGoal {
        var goal: OnboardingDraft.Goal
        var key: String
        var categories: [(category: OnboardingDraft.Category, key: String)]
    }

    /// The goals that are built (with a title, at most 12) and their keys; a goal without a category (with a title) gets
    /// one named like the goal.
    static func layout(_ draft: OnboardingDraft) -> [BuiltGoal] {
        draft.liveGoals.enumerated().map { index, goal in
            let key = String(index + 1)
            var categories = goal.categories.filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            if categories.isEmpty {
                categories = [OnboardingDraft.Category(id: goal.id + "#", title: goal.title,
                                                       trackers: goal.categories.flatMap(\.trackers))]
            }
            return BuiltGoal(goal: goal, key: key, categories: categories.enumerated().map { (category: $0.element, key: "\(key).\($0.offset + 1)") })
        }
    }

    /// The keys of the draft's goals and categories.
    public static func keys(_ draft: OnboardingDraft) -> OnboardingKeys {
        var goals: [String: String] = [:]
        var categories: [String: String] = [:]
        for built in layout(draft) {
            goals[built.goal.id] = built.key
            for entry in built.categories { categories[entry.category.id] = entry.key }
        }
        return OnboardingKeys(goals: goals, categories: categories)
    }

    // MARK: The plan file

    /// The plan file as text – what the import's preview reads.
    public static func document(_ draft: OnboardingDraft, firstWeek: WeekKey, now: Date = Date()) -> String {
        PlanCSV.export(plan(draft, firstWeek: firstWeek, now: now))
    }

    /// The plan file before it is written: goals, categories, the first week (its row, the day types from the work days, the
    /// measures and items of the chosen trackers), the results as `record` rows.
    public static func plan(_ draft: OnboardingDraft, firstWeek: WeekKey, now: Date = Date()) -> PlanCSV.Document {
        let built = layout(draft)
        var doc = PlanCSV.Document()
        doc.goals = built.map { GoalRecord(key: $0.key, title: clean($0.goal.title), details: clean($0.goal.intent)) }
        doc.categories = built.flatMap { goal in
            goal.categories.map { CategoryRecord(key: $0.key, goalKey: goal.key, title: clean($0.category.title)) }
        }
        doc.weeks = [WeekRecord(week: firstWeek, title: weekTitle, details: weekDetails)]
        if !draft.workDays.isEmpty {
            doc.days = firstWeek.days.map { DayRecord(day: $0, dayType: draft.workDays.contains($0.weekday) ? "Arbeitstag" : "Frei") }
        }

        var codes: Set<String> = []
        func measureCode(_ title: String) -> String {
            var base = PlanCSV.slug(title)
            if base.isEmpty { base = "wert" }
            var code = base
            var number = 2
            while codes.contains(code) {
                code = "\(base)_\(number)"
                number += 1
            }
            codes.insert(code)
            return code
        }
        func addMeasure(_ measure: MeasureRecord) {
            var copy = measure
            copy.position = doc.measures.count + 1
            doc.measures.append(copy)
        }

        for goal in built {
            for (category, categoryKey) in goal.categories {
                let rule: DayRule = category.isWork ? .workOnly : .auto
                var itemNumber = 0
                func addItem(title: String, details: String, days: DayMask, schedule: ItemSchedule, target: Target? = nil, measure: String = "") {
                    itemNumber += 1
                    doc.items.append(ItemRecord(week: firstWeek, code: "\(categoryKey)-" + String(format: "%02d", itemNumber), categoryKey: categoryKey,
                                                position: itemNumber, title: title, details: details, days: days.isEmpty ? .everyDay : days,
                                                schedule: schedule, target: target, measure: measure, dayRule: rule))
                }
                // Power-hours of a work category: the weekly target from the work blocks with its progress item.
                if draft.usesPowerHours, category.isWork, let hours = category.powerHoursPerWeek, hours.isFinite, hours > 0, hours < 1000 {
                    let title = clean(category.title)
                    let code = measureCode("\(title) ph")
                    addMeasure(MeasureRecord(week: firstWeek, code: code, categoryKey: categoryKey, title: title, details: "Power-Hours aus den Arbeitsblöcken.",
                                             unit: "PH", target: Target(.atLeast, hours), period: .week, source: .work(category: categoryKey),
                                             dayRule: rule))
                    addItem(title: "An \(title) gearbeitet", details: "Zählt gegen das Wochenziel in Power-Hours.",
                            days: draft.workDays.isEmpty ? .everyDay : draft.workDays, schedule: .progress, measure: code)
                }
                for tracker in category.chosenTrackers {
                    let title = clean(tracker.title)
                    let details = clean(tracker.details)
                    var code = ""
                    if tracker.createsMeasure {
                        code = measureCode(tracker.measureTitle.isEmpty ? title : tracker.measureTitle)
                        addMeasure(MeasureRecord(week: firstWeek, code: code, categoryKey: categoryKey,
                                                 title: clean(tracker.measureTitle.isEmpty ? title : tracker.measureTitle),
                                                 unit: tracker.measureUnit, target: tracker.measureTarget, period: tracker.period,
                                                 source: source(tracker), days: tracker.period == .week ? .everyDay : tracker.effectiveDays,
                                                 dayRule: rule))
                    }
                    guard tracker.createsItem else { continue }
                    switch tracker.kind {
                    case .abhaken:
                        addItem(title: title, details: details, days: tracker.effectiveDays, schedule: .fixed)
                    case .proWoche:
                        addItem(title: title, details: details, days: tracker.effectiveDays, schedule: .weekly(tracker.effectiveTimesPerWeek))
                    case .optional:
                        addItem(title: title, details: details, days: tracker.effectiveDays, schedule: .optional)
                    case .menge where tracker.period == .week:
                        // A weekly target: the progress item follows the measure (prompt principle "tagesübergreifendes Ziel").
                        addItem(title: title, details: details, days: tracker.effectiveDays, schedule: .progress, measure: code)
                    default:
                        // A daily amount, limit, time or Health value: the item follows the measure (✓ or ✗ suggested).
                        addItem(title: title, details: details, days: tracker.effectiveDays, schedule: .fixed, target: tracker.measureTarget,
                                measure: code)
                    }
                }
            }
        }

        // Spending: one "Ausgaben" measure in the spending goal's first category – unless a tracker already counts in €.
        if let goalID = draft.spendingGoalID, let goal = built.first(where: { $0.goal.id == goalID }), let first = goal.categories.first,
           !doc.measures.contains(where: { Units.normalized($0.unit) == "€" }) {
            addMeasure(MeasureRecord(week: firstWeek, code: measureCode("Ausgaben"), categoryKey: first.key, title: "Ausgaben", unit: "€",
                                     period: .day, dayRule: first.category.isWork ? .workOnly : .auto))
        }

        if !doc.items.isEmpty { doc.plannedWeeks = [firstWeek] }
        if !doc.measures.isEmpty { doc.measuredWeeks = [firstWeek] }
        doc.records = results(draft, now: now).map { SettingRow(key: $0.settingKey, value: $0.settingValue) }
        return doc
    }

    /// A tracker's measure source: Apple Health, the list ("list:buch"), else typed in.
    static func source(_ tracker: TrackerDraft) -> MeasureSource {
        switch tracker.kind {
        case .appleHealth: return .health(tracker.health)
        case .liste:
            let kind = ListItem.kindKey(tracker.listKind)
            return .list(kind: kind.isEmpty ? ListItem.kindKey(ListItem.defaultKind) : kind)
        default: return .manual
        }
    }

    /// Text for a cell: one line, trimmed (a line break would only make the file harder to read).
    static func clean(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    // MARK: Results

    /// The goal results of the chosen `liste` and `jahresergebnis` trackers, in the goal year of the draft: a list counts its
    /// finished entries ("list:buch"), a result is checked, counted or reaches a value.
    public static func results(_ draft: OnboardingDraft, now: Date = Date()) -> [GoalResult] {
        var results: [GoalResult] = []
        var ids: Set<String> = []
        let period = draft.goalPeriod
        for goal in layout(draft) {
            var position = 0.0
            for (category, _) in goal.categories {
                for tracker in category.chosenTrackers where tracker.createsResult {
                    position += 1
                    let base = resultID(tracker, draft: draft)
                    var id = base
                    var number = 2
                    while ids.contains(id) {
                        id = "\(base)-\(number)"
                        number += 1
                    }
                    ids.insert(id)
                    let ownTitle = clean(tracker.resultTitle)
                    let kind = tracker.resultKindValue
                    var source = ""
                    if tracker.kind == .liste {
                        let listKind = ListItem.kindKey(tracker.listKind)
                        source = "list:" + (listKind.isEmpty ? ListItem.kindKey(ListItem.defaultKind) : listKind)
                    }
                    let start = kind == .value ? tracker.resultStart.flatMap { $0.isFinite && abs($0) < 1e12 ? $0 : nil } : nil
                    results.append(GoalResult(id: id, periodStart: period.start, goalKey: goal.key, title: ownTitle.isEmpty ? clean(tracker.title) : ownTitle,
                                              kind: kind, target: tracker.resultTargetValue?.raw ?? "", start: start,
                                              unit: kind == .check ? "" : tracker.effectiveResultUnit, source: source, position: position,
                                              note: clean(tracker.details), createdAt: now, modifiedAt: now))
                }
            }
        }
        return results
    }

    /// A result's id: the tracker's id when it is a UUID (the app's drafts), else derived from the draft's id – letters,
    /// digits and "-" only (a "." would break the record's key).
    static func resultID(_ tracker: TrackerDraft, draft: OnboardingDraft) -> String {
        if UUID(uuidString: tracker.id) != nil { return tracker.id }
        return safeID("\(draft.id)-\(tracker.id)")
    }

    static func safeID(_ text: String) -> String {
        let allowed = text.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) && scalar.isASCII ? Character(scalar) : "-"
        }
        let id = String(allowed).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return id.isEmpty ? UUID().uuidString : id
    }

    // MARK: Records

    /// The profile, the plan basis sections, the goal year and the goal results.
    public static func records(_ draft: OnboardingDraft, now: Date = Date()) -> OnboardingRecords {
        let built = layout(draft)
        var workKeys: [String] = []
        for goal in built {
            for (category, key) in goal.categories where category.isWork { workKeys.append(key) }
        }
        let spendingKey = draft.spendingGoalID.flatMap { id in built.first { $0.goal.id == id }?.key }
        let name = clean(draft.name)
        let minutes = ThaliaProfile.powerHourMinuteRange.contains(draft.powerHourMinutes) ? draft.powerHourMinutes : PowerHour.minutes
        let isOther = draft.chatTarget == .other
        let profile = ThaliaProfile(name: name.isEmpty ? nil : name, origin: .onboarding, workCategoryKeys: workKeys, usesPowerHours: draft.usesPowerHours,
                                    powerHourMinutes: minutes, spendingGoalKey: spendingKey, planningMethod: draft.planningMethod,
                                    chatTarget: draft.chatTarget, chatName: isOther ? clean(draft.chatName) : "",
                                    chatURL: isOther ? ChatApp.safeURL(draft.chatURL)?.absoluteString ?? "" : "", createdAt: now)

        var sections: [PlanBasisEntry] = []
        if !draft.workDays.isEmpty {
            let free = DayMask(rawValue: DayMask.everyDay.rawValue & ~draft.workDays.rawValue)
            let text = free.isEmpty ? "Jeder Tag ist ein Arbeitstag." : "\(free.label) \(free.count == 1 ? "ist" : "sind") frei."
            sections.append(PlanBasisEntry(id: safeID("\(draft.id)-arbeitstage"), title: "Arbeitstage: \(draft.workDays.label)", text: text,
                                           kind: .rule, order: 0, createdAt: now))
        }
        for (index, rule) in draft.liveRules.enumerated() {
            let line = clean(rule)
            let title = line.count > 80 ? String(line.prefix(77)) + "…" : line
            sections.append(PlanBasisEntry(id: safeID("\(draft.id)-regel-\(index + 1)"), title: title, text: line.count > 80 ? line : "",
                                           kind: .rule, order: (index + 1) * 10, createdAt: now))
        }

        let period = draft.goalPeriod
        let settings = [SettingRow(key: "goal.start", value: period.start.string), SettingRow(key: "goal.end", value: period.end.string),
                        SettingRow(key: "goal.review", value: period.reviewWeek.string), SettingRow(key: "goal.motto", value: period.motto)]
        return OnboardingRecords(profile: profile, planBasis: sections, goalPeriod: period, settings: settings, results: results(draft, now: now))
    }

    // MARK: Summary

    /// What will be created, counted, with the lines of the summary step.
    public static func summary(_ draft: OnboardingDraft, firstWeek: WeekKey) -> OnboardingSummary {
        let doc = plan(draft, firstWeek: firstWeek, now: Date(timeIntervalSince1970: 0))
        let records = records(draft, now: Date(timeIntervalSince1970: 0))
        let trackers = draft.chosenTrackerCount
        var lines = ["\(Format.count(doc.goals.count, "Jahresziel", "Jahresziele")) · \(Format.count(doc.categories.count, "Kategorie", "Kategorien"))"]
        if trackers > 0 {
            var parts: [String] = []
            if !doc.items.isEmpty { parts.append(Format.count(doc.items.count, "Punkt", "Punkte")) }
            if !doc.measures.isEmpty { parts.append(Format.count(doc.measures.count, "Messwert", "Messwerte")) }
            let detail = parts.isEmpty ? "" : ": " + parts.joined(separator: ", ")
            lines.append(Format.count(trackers, "Tracker", "Tracker") + detail)
        }
        if !doc.records.isEmpty { lines.append(Format.count(doc.records.count, "Jahresergebnis", "Jahresergebnisse")) }
        if !records.planBasis.isEmpty { lines.append(Format.count(records.planBasis.count, "Regel", "Regeln") + " in der Planbasis") }
        lines.append("Erste Woche: \(firstWeek.label) (\(firstWeek.rangeLabel))")
        return OnboardingSummary(week: firstWeek, goals: doc.goals.count, categories: doc.categories.count, trackers: trackers, items: doc.items.count,
                                 measures: doc.measures.count, results: doc.records.count, rules: records.planBasis.count, lines: lines)
    }
}
