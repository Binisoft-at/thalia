import Foundation
import SwiftData
import BinisoftKit
import ThaliaCore

// v12 (TASKS-v12 §1.1, §1.4): the plan basis and the period rules – JSON records in `AppSetting`s under their own
// prefixes (no CloudKit schema change): sections `plan.basis.<id>` (`PlanBasisEntry`), the change log
// `plan.basis.log` (`PlanBasisLog`, under the same prefix but never read as a section) and period rules
// `plan.rule.<id>` (`PeriodRule`). Writing goes through `write`/`commit` like every v10 record: one copy per key,
// unknown fields kept, deleting sets `deletedAt` ("Zuletzt gelöscht"), and every change returns what it replaced,
// so "Widerrufen" puts the record and the log back exactly. Their contents are the owner's data: they live in the
// app (iCloud, backup) only. Nothing here changes a plan, a week or a stored score (§1.1.5, §1.4.4) – no week is
// scored again (`SettingKeys.week(of:)` is nil for these keys).

/// A period rule with its status and its period score on one day – computed on every read, never stored (§1.4.2).
struct PeriodRuleLine: Identifiable, Equatable {
    let rule: PeriodRule
    let status: PeriodRuleStatus
    let score: PeriodRuleScore
    var id: String { rule.id }
    var isTriggered: Bool { status.isTriggered }
}

/// What a period rule's status reads (§1.4.2): the plans' items and measures of the weeks in its range up to today,
/// the own entries of its measure and the own marks of its item. Only values recorded in Thalia count – an entry
/// (`MeasureEntry`); adopted Apple Health values, power-hours and values from connected apps are no confirmed event.
struct PeriodRuleData {
    var items: [ItemRecord] = []
    var measures: [MeasureRecord] = []
    var entries: [EntryRecord] = []
    var marks: [MarkRecord] = []
}

/// A new section from pasted text or a file (§1.1.4): a draft the owner checks before it is saved.
enum PlanBasisDraft {
    /// Longest title taken from the text's first line.
    static let titleLimit = 60

    /// A draft from `text` (nil when it is empty): the first line as title (shortened), the whole text as text.
    static func entry(from text: String, order: Int, kind: PlanBasisEntry.Kind = .note, title: String? = nil) -> PlanBasisEntry? {
        let cleaned: String = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let first: String = cleaned.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        let given: String = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let shownTitle: String = given.isEmpty ? shortTitle(first) : given
        return PlanBasisEntry(title: shownTitle, text: cleaned, kind: kind, order: order)
    }

    /// "# Regeln für den Sport" → "Regeln für den Sport"; longer than 60 characters: cut at a word with "…".
    static func shortTitle(_ line: String) -> String {
        var title: String = line.trimmingCharacters(in: .whitespaces)
        while let first = title.first, first == "#" || first == "-" || first == "*" || first == ">" {
            title = String(title.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        guard title.count > titleLimit else { return title }
        let cut: Substring = title.prefix(titleLimit)
        let words: Substring = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return words.trimmingCharacters(in: .whitespaces) + " …"
    }
}

extension TrackerStore {
    // MARK: Plan basis – reading (§1.1)

    /// The sections (not those in the trash unless `includeDeleted`), by order, then title – the log is never one.
    func planBasisEntries(includeDeleted: Bool = false) -> [PlanBasisEntry] {
        let all: [PlanBasisEntry] = records(PlanBasisEntry.self, includeDeleted: includeDeleted)
        return all.sorted { a, b in (a.order, a.title.lowercased(), a.id) < (b.order, b.title.lowercased(), b.id) }
    }

    /// The change log, every copy joined (two devices may each have written one before they synced).
    func planBasisLog() -> PlanBasisLog {
        TrackerStore.planBasisLog(settings(keys: [SettingKeys.planBasisLog]).map(\.value))
    }

    /// The log of several copies of `plan.basis.log`, joined.
    nonisolated static func planBasisLog(_ values: [String]) -> PlanBasisLog {
        values.map { PlanBasisLog(value: $0) }.reduce(PlanBasisLog()) { $0.merged(with: $1) }
    }

    /// A new section after the others (not saved).
    func newPlanBasisEntry(title: String = "", text: String = "", kind: PlanBasisEntry.Kind = .rule) -> PlanBasisEntry {
        PlanBasisEntry(title: title, text: text, kind: kind, order: nextPlanBasisOrder())
    }

    /// The order after every section (those in the trash too, so a restored one keeps its place).
    func nextPlanBasisOrder() -> Int {
        (planBasisEntries(includeDeleted: true).map(\.order).max() ?? 0) + 1
    }

    /// Section B of the planning prompt for `week` (the target week, §1.1.3); nil without any section.
    func planBasisSection(for week: WeekKey, today: DayKey) -> String? {
        PlanBasis.section(for: week, entries: planBasisEntries(), today: today)
    }

    // MARK: Plan basis – writing

    /// Saves a section (new or changed; title trimmed) and notes it in the log ("neu", "geändert", "entfernt").
    /// Nothing the owner sees changed (`PlanBasisLog.action` nil): nothing is written.
    @discardableResult
    func savePlanBasisEntry(_ entry: PlanBasisEntry) -> RecordChange {
        var copy = entry
        copy.title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let stored: PlanBasisEntry? = record(PlanBasisEntry.self, key: copy.settingKey)
        guard let action: PlanBasisLog.Action = PlanBasisLog.action(old: stored, new: copy) else { return RecordChange() }
        let now = Date()
        var change = RecordChange()
        write(copy, now: now, change: &change)
        notePlanBasisChange(action, title: TrackerStore.logTitle(copy.title), now: now, change: &change)
        AppLog.info("Plan basis: section \(TrackerStore.logWord(action))", category: "store")
        return commit(change)
    }

    /// Sends a section to "Zuletzt gelöscht" (Undo: `undo(_:)`).
    @discardableResult
    func trash(_ entry: PlanBasisEntry) -> RecordChange {
        let stored: PlanBasisEntry = record(PlanBasisEntry.self, key: entry.settingKey) ?? entry
        guard !stored.isInTrash else { return RecordChange() }
        return savePlanBasisEntry(stored.trashed())
    }

    /// Brings a section back from "Zuletzt gelöscht".
    @discardableResult
    func restore(_ entry: PlanBasisEntry) -> RecordChange {
        let stored: PlanBasisEntry = record(PlanBasisEntry.self, key: entry.settingKey) ?? entry
        guard stored.isInTrash else { return RecordChange() }
        return savePlanBasisEntry(stored.restored())
    }

    /// Appends a change to the log: every stored copy joined first, so no device's changes get lost (`writeSetting`
    /// keeps one copy). The log is never decoded as a section (`PlanBasisEntry.reservedKeys`).
    private func notePlanBasisChange(_ action: PlanBasisLog.Action, title: String, now: Date, change: inout RecordChange) {
        let entry = PlanBasisLog.Entry(at: now, device: SyncDeviceKind.current, action: action, title: title)
        writeSetting(SettingKeys.planBasisLog, planBasisLog().appending(entry).value, now: now, change: &change)
    }

    /// v13: a period rule's change in the plan basis's log ("Zeitraum-Regel „…“") – also for one an import wrote.
    func notePeriodRuleChange(_ action: PlanBasisLog.Action, rule: PeriodRule, now: Date, change: inout RecordChange) {
        let title: String = "Zeitraum-Regel \u{201E}\(TrackerStore.logTitle(rule.title))\u{201C}"
        notePlanBasisChange(action, title: title, now: now, change: &change)
    }

    /// The app log's word for a change (English, without the title – the app log holds no contents).
    nonisolated static func logWord(_ action: PlanBasisLog.Action) -> String {
        switch action {
        case .added: return "added"
        case .changed: return "changed"
        case .removed: return "removed"
        }
    }

    /// The title in the log; "Ohne Titel" when empty.
    nonisolated static func logTitle(_ title: String) -> String {
        let trimmed: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Ohne Titel" : trimmed
    }

    // MARK: Period rules – reading and writing (§1.4)

    /// The period rules (not those in the trash unless `includeDeleted`), by start, then title.
    func periodRules(includeDeleted: Bool = false) -> [PeriodRule] {
        let all: [PeriodRule] = records(PeriodRule.self, includeDeleted: includeDeleted)
        return all.sorted { a, b in (a.start, a.title.lowercased(), a.id) < (b.start, b.title.lowercased(), b.id) }
    }

    /// Saves a rule (new or changed; title trimmed) and notes it in the plan basis's log ("Zeitraum-Regel „…“").
    @discardableResult
    func savePeriodRule(_ rule: PeriodRule) -> RecordChange {
        var copy = rule
        copy.title = rule.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let stored: PeriodRule? = record(PeriodRule.self, key: copy.settingKey)
        guard let action: PlanBasisLog.Action = TrackerStore.ruleAction(old: stored, new: copy) else { return RecordChange() }
        let now = Date()
        var change = RecordChange()
        write(copy, now: now, change: &change)
        let title: String = "Zeitraum-Regel \u{201E}\(TrackerStore.logTitle(copy.title))\u{201C}"
        notePlanBasisChange(action, title: title, now: now, change: &change)
        AppLog.info("Period rule \(TrackerStore.logWord(action))", category: "store")
        return commit(change)
    }

    /// Sends a rule to "Zuletzt gelöscht" (Undo: `undo(_:)`).
    @discardableResult
    func trash(_ rule: PeriodRule) -> RecordChange {
        let stored: PeriodRule = record(PeriodRule.self, key: rule.settingKey) ?? rule
        guard !stored.isInTrash else { return RecordChange() }
        return savePeriodRule(stored.trashed())
    }

    /// Brings a rule back from "Zuletzt gelöscht".
    @discardableResult
    func restore(_ rule: PeriodRule) -> RecordChange {
        let stored: PeriodRule = record(PeriodRule.self, key: rule.settingKey) ?? rule
        guard stored.isInTrash else { return RecordChange() }
        return savePeriodRule(stored.restored())
    }

    /// The log's word for a rule's save – the rule of `PlanBasisLog.action(old:new:)`: "neu" without a stored copy or
    /// back from the trash, "entfernt" into it, "geändert" when something the owner sees changed; nil otherwise.
    nonisolated static func ruleAction(old: PeriodRule?, new: PeriodRule) -> PlanBasisLog.Action? {
        guard let old else { return .added }
        if old.deletedAt == nil, new.deletedAt != nil { return .removed }
        if old.deletedAt != nil, new.deletedAt == nil { return .added }
        let same: Bool = old.title == new.title && old.categoryKey == new.categoryKey && old.from == new.from && old.to == new.to
            && old.measureCode == new.measureCode && old.threshold == new.threshold && old.itemCode == new.itemCode
            && old.note == new.note && old.deletedAt == new.deletedAt
        return same ? nil : .changed
    }

    // MARK: Period rules – status (§1.4.2–4)

    /// v11 P2.8: days per IN query (62).
    static let ruleChunkDays = 62

    /// What `rule` reads on `today`: the weeks of its range up to today (IN queries on the week keys and the
    /// trigger's code), the own entries of its measure (IN queries on the days, 62 at a time). Empty before the range
    /// begins or without a trigger.
    func periodRuleData(_ rule: PeriodRule, today: DayKey) -> PeriodRuleData {
        let last: DayKey = min(rule.end, today)
        guard rule.hasTrigger, last >= rule.start else { return PeriodRuleData() }
        var weekKeys: [String] = []
        var week: WeekKey = rule.start.week
        while week <= last.week, weekKeys.count < 600 {
            weekKeys.append(week.string)
            week = week.adding(weeks: 1)
        }
        var data = PeriodRuleData()
        if let itemCode = rule.itemCode {
            data.items = ruleItems(code: itemCode, weekKeys: weekKeys)
            data.marks = ruleMarks(itemCode: itemCode, weekKeys: weekKeys)
        }
        if let measureCode = rule.measureCode {
            data.measures = ruleMeasures(code: measureCode, weekKeys: weekKeys)
            data.entries = ruleEntries(code: measureCode, from: rule.start, through: last)
        }
        return data
    }

    /// The item `code` in each of the weeks (the newest copy per week).
    private func ruleItems(code: String, weekKeys: [String]) -> [ItemRecord] {
        let items: [PlanItem] = fetch(FetchDescriptor<PlanItem>(predicate: #Predicate<PlanItem> {
            weekKeys.contains($0.weekKey) && $0.code == code && $0.deletedAt == nil
        }))
        return items.latest(by: \.key, modified: \.modifiedAt).values.compactMap(\.record)
    }

    /// The own marks of item `itemCode` in the weeks (the newest copy per item and day).
    private func ruleMarks(itemCode: String, weekKeys: [String]) -> [MarkRecord] {
        let marks: [ItemMark] = fetch(FetchDescriptor<ItemMark>(predicate: #Predicate<ItemMark> {
            weekKeys.contains($0.weekKey) && $0.itemCode == itemCode
        }))
        return marks.latest(by: \.key, modified: \.modifiedAt).values.compactMap(\.record)
    }

    /// The measure `code` in each of the weeks (the newest copy per week).
    private func ruleMeasures(code: String, weekKeys: [String]) -> [MeasureRecord] {
        let measures: [MeasureDefinition] = fetch(FetchDescriptor<MeasureDefinition>(predicate: #Predicate<MeasureDefinition> {
            weekKeys.contains($0.weekKey) && $0.code == code && $0.deletedAt == nil
        }))
        return measures.latest(by: \.weekKey, modified: \.modifiedAt).values.compactMap(\.record)
    }

    /// The own entries of measure `code` from `start` through `end` (IN queries on the days, 62 at a time).
    private func ruleEntries(code: String, from start: DayKey, through end: DayKey) -> [EntryRecord] {
        var result: [EntryRecord] = []
        var first: DayKey = start
        while first <= end {
            let last: DayKey = min(end, first.adding(days: Self.ruleChunkDays - 1))
            let dayKeys: [String] = (0...(last.ordinal - first.ordinal)).map { first.adding(days: $0).string }
            let entries: [MeasureEntry] = fetch(FetchDescriptor<MeasureEntry>(predicate: #Predicate<MeasureEntry> {
                dayKeys.contains($0.dayKey) && $0.code == code && $0.deletedAt == nil
            }))
            result += entries.compactMap(\.record)
            first = last.adding(days: 1)
        }
        return result
    }

    /// The status of `rule` on `today`, from every day of its range up to today – never stored.
    func periodRuleStatus(_ rule: PeriodRule, today: DayKey) -> PeriodRuleStatus {
        let data: PeriodRuleData = periodRuleData(rule, today: today)
        return PeriodRuleStatus(rule: rule, today: today, items: data.items, measures: data.measures, entries: data.entries,
                                marks: data.marks)
    }

    /// Each rule with its status on `today` and its period score from the stored category week scores (`score.<week>`;
    /// read here when not given).
    func periodRuleLines(_ rules: [PeriodRule], today: DayKey, categoryWeeks: [GoalTrack.Week]? = nil) -> [PeriodRuleLine] {
        guard !rules.isEmpty else { return [] }
        let weeks: [GoalTrack.Week] = categoryWeeks ?? storedCategoryWeeks()
        return rules.map { rule in
            let status: PeriodRuleStatus = periodRuleStatus(rule, today: today)
            return PeriodRuleLine(rule: rule, status: status, score: PeriodRuleScore(rule: rule, status: status, weeks: weeks))
        }
    }

    /// The rules whose range touches a week of `weeks` (the goal review's span), with status and period score.
    func periodRuleLines(touching weeks: ClosedRange<WeekKey>, today: DayKey) -> [PeriodRuleLine] {
        let rules: [PeriodRule] = periodRules().filter { $0.start <= weeks.upperBound.sunday && $0.end >= weeks.lowerBound.monday }
        return periodRuleLines(rules, today: today)
    }

    /// Prompt section E (§1.2): one line per rule touching the target week, status up to `today` (the day the prompt
    /// is copied); empty without a rule (no section E). v13: every rule with its id, the others after them
    /// (`PeriodRule.promptLines`) – a `regel` row with that id replaces it.
    func periodRulePromptLines(for week: WeekKey, today: DayKey) -> [String] {
        let rules: [PeriodRule] = periodRules()
        guard !rules.isEmpty else { return [] }
        let titles: [String: String] = categoryTitles()
        return PeriodRule.promptLines(for: week, rules: rules, categoryTitles: titles) { rule in
            self.periodRuleStatus(rule, today: today)
        }
    }

    /// The week report's lines (§1.4.5): one per rule touching `week`, its status up to the week's Sunday (today while
    /// the week runs) – the report describes that week.
    func periodRuleReportLines(for week: WeekKey, today: DayKey) -> [String] {
        let rules: [PeriodRule] = PeriodRule.touching(week, rules: periodRules())
        guard !rules.isEmpty else { return [] }
        let through: DayKey = min(today, week.sunday)
        return rules.map { periodRuleStatus($0, today: through).reportLine(rule: $0) }
    }

    /// The rule editor's item choices (§1.4.6): the items of the latest week up to `week` that has any (one look per
    /// planned week, newest first), by category and position.
    func latestItemRecords(through week: WeekKey) -> [ItemRecord] {
        let weeks: [WeekKey] = Set(allPlans().filter { $0.deletedAt == nil }.compactMap(\.week)).filter { $0 <= week }.sorted(by: >)
        for candidate in weeks {
            let found: [ItemRecord] = items(candidate).latest(by: \.code, modified: \.modifiedAt).values.compactMap(\.record)
            if !found.isEmpty {
                return found.sorted { a, b in
                    let left = CategoryRecord.sortKey(a.categoryKey)
                    let right = CategoryRecord.sortKey(b.categoryKey)
                    return left != right ? left.lexicographicallyPrecedes(right) : (a.position, a.code) < (b.position, b.code)
                }
            }
        }
        return []
    }

    /// Category key → title (the newest copy of each live category).
    func categoryTitles() -> [String: String] {
        var titles: [String: String] = [:]
        for (key, category) in liveCategories().latest(by: \.key, modified: \.modifiedAt) { titles[key] = category.title }
        return titles
    }
}
