import Foundation
import Testing
import BinisoftKitCore
@testable import ThaliaCore

// TASKS-v12 §2 Q1 and §3: the plan basis (records, log, section B by target week), the period null rule (status from
// all days, gaps, period score), the planning prompt in sections A–F, setting keys, tour 12, F2 and F11, and the
// import replacing a week. Neutral labels and values only – the owner's own content never belongs in the repo.

/// Week 2 of 2027: Monday 11 – Sunday 17 Jan.
enum V12 {
    static let week = WeekKey(year: 2027, week: 2)
    static func day(_ month: Int, _ day: Int, _ year: Int = 2027) -> DayKey { DayKey(year: year, month: month, day: day) }
    static var utc: TimeZone { TimeZone(identifier: "UTC") ?? .current }
    static let stamp = Date(timeIntervalSince1970: 1_798_000_000)

    static func entry(_ title: String, _ kind: PlanBasisEntry.Kind = .rule, from: DayKey? = nil, to: DayKey? = nil, order: Int = 0,
                      text: String = "", deleted: Bool = false) -> PlanBasisEntry {
        PlanBasisEntry(id: "e-" + title, title: title, text: text, kind: kind, from: from, to: to, order: order, createdAt: stamp,
                       deletedAt: deleted ? stamp : nil)
    }

    /// The sections around KW2: one ending Thu 14.01., one starting Fri 15.01., one without dates, a progression, an
    /// appointment in the week, two upcoming, one too far ahead, one over, one in the trash, one of an unknown kind.
    static var entries: [PlanBasisEntry] {
        var unknown = entry("Neu", .note, text: "Von einem neueren Build.")
        unknown.kindText = "zukunft"
        return [
            entry("Vorbereitung", to: day(1, 14), order: 1, text: "Text eins."),
            entry("Neue Phase", from: day(1, 15), order: 2, text: "Text zwei."),
            entry("Immer", .note, text: "Gilt ohne Datum."),
            entry("Aufbau", .progression, from: day(1, 4), to: day(4, 4), order: 3, text: "Jede Woche etwas mehr."),
            entry("Prüfung", .appointment, from: day(1, 13), order: 4),
            entry("Abgabe", .appointment, from: day(1, 22), order: 5),
            entry("Später", from: day(2, 1), order: 6),
            entry("Viel später", from: day(3, 15), order: 7),
            entry("Vorbei", to: day(1, 10), order: 8),
            entry("Gelöscht", order: 9, deleted: true),
            unknown,
        ]
    }

    /// A rule over a quarter-like range: Mon 04.01. – Wed 31.03.2027, category 1.3, a measure "m1" (> 0).
    static let rule = PeriodRule(id: "r1", title: "Regel A", categoryKey: "1.3", from: day(1, 4), to: day(3, 31), measureCode: "m1",
                                 note: "Beschreibung", createdAt: stamp)

    /// "m1" planned Mo–Fr in KW1–KW3.
    static var measures: [MeasureRecord] {
        (1...3).map { MeasureRecord(week: WeekKey(year: 2027, week: $0), code: "m1", categoryKey: "1.3", title: "Menge", unit: "Stück",
                                    days: .workdays) }
    }

    static func value(_ day: DayKey, _ value: Double) -> EntryRecord { EntryRecord(code: "m1", day: day, value: value) }
}

/// §1.1: the plan basis's records and the log.
@Suite("v12 plan basis records")
struct V12PlanBasisRecordTests {
    @Test func entryRoundTripsAndKeepsUnknownFields() throws {
        let json = """
        {"createdAt":"2026-12-01T10:00:00.000Z","future":"x","from":"2027-01-15","id":"p1","kind":"zukunft","modifiedAt":"2026-12-02T10:00:00.000Z","order":"3","text":"T","title":"A","v":2}
        """
        let entry = try #require(PlanBasisEntry(settingValue: json, key: "plan.basis.p1"))
        #expect(entry.kind == .note && entry.kindText == "zukunft" && entry.order == 3 && entry.from == V12.day(1, 15) && entry.to == nil)
        #expect(entry.settingKey == "plan.basis.p1")
        let written = try #require(JSONText.object(entry.settingValue))
        #expect(written["future"] == .string("x") && written["kind"] == .string("zukunft") && written["v"] == .number(2))
        // Wrong types and missing fields read as defaults; the id comes from the key.
        let odd = try #require(PlanBasisEntry(settingValue: #"{"title":5,"from":"gestern","order":"viel"}"#, key: "plan.basis.p2"))
        #expect(odd.id == "p2" && odd.title == "5" && odd.from == nil && odd.order == 0 && odd.kind == .note)
        // A fresh one writes its kind; a range typed backwards still counts.
        let backwards = PlanBasisEntry(title: "B", kind: .rule, from: V12.day(1, 20), to: V12.day(1, 10))
        #expect(backwards.start == V12.day(1, 10) && backwards.end == V12.day(1, 20) && backwards.touches(V12.week))
        #expect(PlanBasisEntry(settingValue: backwards.settingValue)?.kind == .rule)
        // An appointment is a single day.
        let date = PlanBasisEntry(title: "C", kind: .appointment, from: V12.day(1, 13))
        #expect(date.end == V12.day(1, 13) && !date.touches(V12.week.adding(weeks: 1)) && date.rangeText == "13.01.2027")
    }

    @Test func decodingSkipsTheLogUnderTheSamePrefix() {
        let log = PlanBasisLog().appending(.init(at: V12.stamp, device: "iPhone", action: .added, title: "A"))
        let entry = V12.entry("A")
        let settings = [StoredSetting(key: SettingKeys.planBasisLog, value: log.value), StoredSetting(key: entry.settingKey, value: entry.settingValue)]
        let decoded = SettingRecords.decode(PlanBasisEntry.self, from: settings)
        #expect(decoded.map(\.id) == ["e-A"])
        #expect(SettingKeys.planBasisLog.hasPrefix(SettingKeys.planBasis), "the log rides along with the prefix (backup)")
    }

    @Test func logKeepsTheLastHundredAndSaysWhereItStands() throws {
        let start = ExchangeDate.parse("2026-11-01T10:00:00Z") ?? V12.stamp
        var log = PlanBasisLog()
        #expect(log.headline(timeZone: V12.utc) == "Noch keine Änderungen")
        for index in 0..<12 {
            log = log.appending(.init(at: start.addingTimeInterval(Double(index) * 86_400 * 2.5), device: "Mac", action: .changed,
                                      title: "Abschnitt \(index)"))
        }
        // The 12th change on 28.11.; one more on 01.12.
        log = log.appending(.init(at: try #require(ExchangeDate.parse("2026-12-01T09:00:00Z")), device: "iPhone", action: .added, title: "Neu"))
        #expect(log.entries.count == 13)
        #expect(log.headline(timeZone: V12.utc) == "Stand 01.12.2026 · 13 Änderungen")
        #expect(log.entries.last?.line(timeZone: V12.utc) == "01.12.2026 · iPhone · neu: Neu")
        for index in 0..<200 {
            log = log.appending(.init(at: start.addingTimeInterval(Double(100 + index) * 86_400), device: "iPad", action: .removed,
                                      title: "X\(index)"))
        }
        #expect(log.entries.count == PlanBasisLog.limit && log.entries.last?.title == "X199" && log.entries.first?.title == "X100")
        // Written and read back, unknown fields kept; an unreadable value is an empty log.
        var object = try #require(JSONText.object(log.value))
        object["future"] = .string("y")
        let again = PlanBasisLog(value: JSONText.string(object))
        #expect(again.entries == log.entries && again.unknown["future"] == .string("y"))
        #expect(JSONText.object(again.value)?["future"] == .string("y"))
        #expect(PlanBasisLog(value: "kaputt").entries.isEmpty && PlanBasisLog(value: nil).entries.isEmpty)
        #expect(PlanBasisLog(entries: [.init(at: V12.stamp, device: "Mac", action: .added, title: "A")]).headline(timeZone: V12.utc)
            .hasSuffix("· 1 Änderung"))
    }

    @Test func twoCopiesMergeAndActionsFollowTheChange() {
        let a = PlanBasisLog.Entry(at: V12.stamp, device: "iPhone", action: .added, title: "A")
        let b = PlanBasisLog.Entry(at: V12.stamp.addingTimeInterval(60), device: "Mac", action: .changed, title: "A")
        let c = PlanBasisLog.Entry(at: V12.stamp.addingTimeInterval(30), device: "iPad", action: .changed, title: "B")
        let merged = PlanBasisLog(entries: [a, b]).merged(with: PlanBasisLog(entries: [a, c]))
        #expect(merged.entries == [a, c, b])
        let old = V12.entry("A")
        var changed = old
        #expect(PlanBasisLog.action(old: nil, new: old) == .added)
        #expect(PlanBasisLog.action(old: old, new: old.touched(now: V12.stamp)) == nil)
        changed.text = "neu"
        #expect(PlanBasisLog.action(old: old, new: changed) == .changed)
        #expect(PlanBasisLog.action(old: old, new: old.trashed(now: V12.stamp)) == .removed)
    }
}

/// §1.1.3: section B by target week – the acceptance case 11.–17.01.2027 with the change on 15.01.
@Suite("v12 plan basis section B")
struct V12PlanBasisSectionTests {
    @Test func bothSidesOfTheChangeWithTheirLimits() throws {
        let text = try #require(PlanBasis.section(for: V12.week, entries: V12.entries, today: V12.day(1, 10)))
        #expect(text.hasPrefix("Gilt in KW2 (11.–17. Jän. 2027)."))
        #expect(text.contains("### Vorbereitung (Regel · gilt bis Do 14.01.)\nText eins."))
        #expect(text.contains("### Neue Phase (Regel · gilt ab Fr 15.01.)\nText zwei."))
        #expect(text.contains("### Immer (Hinweis)\nGilt ohne Datum."))
        #expect(text.contains("### Aufbau (Progression · Woche 2 von 13 dieses Zeitraums)"))
        #expect(text.contains("### Prüfung (Termin · Mi 13.01.)") && !text.contains("vorbei"))
        #expect(text.contains("### Neu (Hinweis)"), "an unknown kind reads as a note")
        // Over, in the trash, or beyond 6 weeks: not there.
        #expect(!text.contains("Vorbei") && !text.contains("Gelöscht") && !text.contains("Viel später"))
        // Demnächst: appointments and sections starting within the 6 weeks after the target week.
        #expect(text.contains("### Demnächst (gilt in KW2 noch nicht)\n- Fr 22.01.: Abgabe (Termin)\n- ab Mo 01.02.: Später (Regel)"))
        // By order, then title.
        let order = ["### Immer (", "### Neu (", "### Vorbereitung (", "### Neue Phase (", "### Aufbau (", "### Prüfung (", "### Demnächst ("]
        let positions = order.compactMap { text.range(of: $0)?.lowerBound }
        #expect(positions.count == order.count && positions == positions.sorted())
        // The export date never chooses: a later today only marks the appointment as over.
        let later = try #require(PlanBasis.section(for: V12.week, entries: V12.entries, today: V12.day(2, 20)))
        #expect(later.contains("### Prüfung (Termin · Mi 13.01. · vorbei)"))
        #expect(later.replacingOccurrences(of: " · vorbei", with: "") == text)
    }

    @Test func selectionFollowsTheTargetWeek() {
        let entries = V12.entries
        #expect(PlanBasis.applicable(for: V12.week, entries: entries).map(\.title) == ["Immer", "Neu", "Vorbereitung", "Neue Phase", "Aufbau", "Prüfung"])
        // The week before: "Vorbei" (to 10.01.) and "Vorbereitung" apply, "Neue Phase" is upcoming.
        let before = PlanBasis.applicable(for: V12.week.adding(weeks: -1), entries: entries).map(\.title)
        #expect(before.contains("Vorbei") && before.contains("Vorbereitung") && !before.contains("Neue Phase"))
        #expect(PlanBasis.upcoming(after: V12.week.adding(weeks: -1), entries: entries).map(\.title).prefix(3) == ["Prüfung", "Neue Phase", "Abgabe"])
        // KW3: "Vorbereitung" is over; the progression counts on.
        let next = PlanBasis.section(for: V12.week.adding(weeks: 1), entries: entries, today: V12.day(1, 10)) ?? ""
        #expect(!next.contains("Vorbereitung") && next.contains("### Neue Phase (Regel)") && next.contains("Woche 3 von 13 dieses Zeitraums"))
        // An open-ended progression counts its weeks since the start.
        let open = V12.entry("Offen", .progression, from: V12.day(1, 4))
        #expect(open.progressionText(V12.week) == "Woche 2 seit Mo 04.01.")
    }

    @Test func withoutSectionsNilElseASentence() {
        #expect(PlanBasis.section(for: V12.week, entries: [], today: V12.day(1, 10)) == nil)
        #expect(PlanBasis.section(for: V12.week, entries: [V12.entry("Weg", deleted: true)], today: V12.day(1, 10)) == nil)
        let farAway = [V12.entry("Sommer", from: V12.day(7, 1))]
        #expect(PlanBasis.section(for: V12.week, entries: farAway, today: V12.day(1, 10)) == "Für KW2 gilt kein Abschnitt der Planbasis.")
    }
}

/// §1.4: the period null rule – computed from all days of the range, never stored.
@Suite("v12 period rule")
struct V12PeriodRuleTests {
    @Test func anEventInAnOlderWeekStaysTriggered() throws {
        let entries = [V12.value(V12.day(1, 6), 2), V12.value(V12.day(1, 12), 0), V12.value(V12.day(2, 3), 0)]
        for today in [V12.day(1, 6), V12.day(1, 20), V12.day(3, 1), V12.day(5, 1)] {
            let status = PeriodRuleStatus(rule: V12.rule, today: today, measures: V12.measures, entries: entries)
            #expect(status.isTriggered && status.firstEvent?.day == V12.day(1, 6), "\(today)")
            #expect(status.firstEvent?.source == .measure(code: "m1", value: 2))
        }
        let status = PeriodRuleStatus(rule: V12.rule, today: V12.day(1, 20), measures: V12.measures, entries: entries)
        #expect(status.badge == "Regel ausgelöst" && status.firstEvent?.text == "„Menge“ 2 Stk.")
        #expect(status.summary.hasPrefix("Ausgelöst am Mi 06.01.2027: „Menge“ 2 Stk. · "))
        let line = status.promptLine(rule: V12.rule, categoryTitle: "Thema")
        #expect(line.hasPrefix("„Regel A“ · Kategorie 1.3 Thema · 04.01.–31.03.2027 · Auslöser: Messwert „m1“ > 0 · ausgelöst: ja – erstes bestätigtes Ereignis Mi 06.01.2027 („Menge“ 2 Stk.) · Tage ohne Angabe: "))
        #expect(line.hasSuffix(" · Beschreibung: Beschreibung"))
        #expect(status.reportLine(rule: V12.rule).hasPrefix("Zeitraum-Regel „Regel A“ (04.01.–31.03.2027): Ausgelöst am Mi 06.01.2027"))
    }

    @Test func missingDataNeverTriggers() {
        let status = PeriodRuleStatus(rule: V12.rule, today: V12.day(1, 20), measures: V12.measures, entries: [])
        #expect(!status.isTriggered && status.firstEvent == nil)
        // Mo–Fr of KW1 and KW2, Mo–Mi of KW3: 13 planned days, none recorded.
        #expect(status.plannedDays == 13 && status.gapDays.count == 13 && status.checkedThrough == V12.day(1, 20))
        #expect(status.badge == "läuft · ohne Verstoß")
        #expect(status.summary == "Kein bestätigter Verstoß bis Mi 20.01.2027 · 13 Tage ohne Angabe")
        #expect(status.promptLine(rule: V12.rule).contains("ausgelöst: nein (geprüft bis Mi 20.01.2027) · Tage ohne Angabe: 13 (Mo 04.01., Di 05.01., Mi 06.01., Do 07.01., Fr 08.01., …)"))
        // An empty or cleared item is no event either.
        var itemRule = V12.rule
        itemRule.measureCode = nil
        itemRule.itemCode = "1.3-02"
        let marks = [MarkRecord(week: V12.week, itemCode: "1.3-02", day: V12.day(1, 12), mark: nil)]
        #expect(!PeriodRuleStatus(rule: itemRule, today: V12.day(1, 20), marks: marks).isTriggered)
    }

    @Test func aCorrectionLiftsTheStatus() {
        let wrong = PeriodRuleStatus(rule: V12.rule, today: V12.day(1, 20), measures: V12.measures, entries: [V12.value(V12.day(1, 6), 1)])
        let corrected = PeriodRuleStatus(rule: V12.rule, today: V12.day(1, 20), measures: V12.measures, entries: [V12.value(V12.day(1, 6), 0)])
        #expect(wrong.isTriggered && !corrected.isTriggered)
        var itemRule = V12.rule
        itemRule.measureCode = nil
        itemRule.itemCode = "1.3-02"
        let missed = MarkRecord(week: V12.week, itemCode: "1.3-02", day: V12.day(1, 12), mark: .missed)
        let marked = PeriodRuleStatus(rule: itemRule, today: V12.day(1, 20), marks: [missed])
        #expect(marked.isTriggered && marked.firstEvent?.source == .item(code: "1.3-02") && marked.firstEvent?.text == "„1.3-02“ ✗")
        var removed = missed
        removed.mark = nil
        #expect(!PeriodRuleStatus(rule: itemRule, today: V12.day(1, 20), marks: [removed]).isTriggered)
        #expect(!PeriodRuleStatus(rule: itemRule, today: V12.day(1, 20), marks: []).isTriggered)
    }

    @Test func daysBeforeTheStartOrAfterTheEndNeverCount() {
        let entries = [V12.value(V12.day(1, 3), 5), V12.value(V12.day(4, 1), 5)]
        let status = PeriodRuleStatus(rule: V12.rule, today: V12.day(4, 10), measures: V12.measures, entries: entries)
        #expect(!status.isTriggered && status.isOver && status.badge == "beendet · ohne Verstoß")
        // Before the range begins: nothing checked yet.
        let early = PeriodRuleStatus(rule: V12.rule, today: V12.day(1, 3), measures: V12.measures, entries: entries)
        #expect(!early.hasStarted && !early.isTriggered && early.gapDays.isEmpty && early.gapText == nil)
        #expect(early.badge == "beginnt am 04.01.2027" && early.summary == "Beginnt am 04.01.2027")
        #expect(early.promptLine(rule: V12.rule).contains(" · beginnt am 04.01.2027"))
    }

    @Test func gapsOnlyOnPlannedDays() {
        // Mo–Mi of KW1 recorded (0 is a value), Do and Fr not; Sa and So are not planned.
        let entries = [V12.value(V12.day(1, 4), 0), V12.value(V12.day(1, 5), 0), V12.value(V12.day(1, 6), 0)]
        let status = PeriodRuleStatus(rule: V12.rule, today: V12.day(1, 10), measures: V12.measures, entries: entries)
        #expect(status.gapDays == [V12.day(1, 7), V12.day(1, 8)] && status.plannedDays == 5 && !status.isTriggered)
        #expect(status.gapText == "2 Tage ohne Angabe")
        // Weeks without the measure in their plan have no gaps.
        let later = PeriodRuleStatus(rule: V12.rule, today: V12.day(2, 28), measures: V12.measures, entries: entries)
        #expect(later.gapDays.allSatisfy { $0 <= V12.day(1, 22) } && later.plannedDays == 15)
        // An item: only its fixed days count; ✓ and – are answers.
        var itemRule = V12.rule
        itemRule.measureCode = nil
        itemRule.itemCode = "1.3-02"
        let week1 = WeekKey(year: 2027, week: 1)
        let item = ItemRecord(week: week1, code: "1.3-02", categoryKey: "1.3", title: "Punkt X", days: DayMask.parse("Mo,Mi,Fr") ?? .everyDay)
        let marks = [MarkRecord(week: week1, itemCode: "1.3-02", day: V12.day(1, 4), mark: .done),
                     MarkRecord(week: week1, itemCode: "1.3-02", day: V12.day(1, 8), mark: .notApplicable)]
        let itemStatus = PeriodRuleStatus(rule: itemRule, today: V12.day(1, 10), items: [item], marks: marks)
        #expect(itemStatus.gapDays == [V12.day(1, 6)] && itemStatus.plannedDays == 3)
        // A weekly quota is never "due" on a day: no gaps.
        var quota = item
        quota.schedule = .weekly(2)
        let quotaStatus = PeriodRuleStatus(rule: itemRule, today: V12.day(1, 10), items: [quota])
        #expect(quotaStatus.gapDays.isEmpty && quotaStatus.plannedDays == 0 && quotaStatus.gapText == "an keinem Tag geplant")
        // All planned days recorded.
        let full = (4...8).map { V12.value(V12.day(1, $0), 0) }
        #expect(PeriodRuleStatus(rule: V12.rule, today: V12.day(1, 10), measures: V12.measures, entries: full).gapText == "alle geplanten Tage belegt")
    }

    @Test func periodScoreWithoutDivisionByZero() {
        // Weeks whose Thursday lies in the range: KW1–KW12 (KW13's Thursday is 01.04.; KW53 2026's is 31.12.).
        let weeks = V12.rule.weeks
        #expect(weeks.count == 12 && weeks.first == WeekKey(year: 2027, week: 1) && weeks.last == WeekKey(year: 2027, week: 12))
        let scores = [
            GoalTrack.Week(week: WeekKey(year: 2026, week: 53), scores: ["1.3": 1]),
            GoalTrack.Week(week: WeekKey(year: 2027, week: 1), scores: ["1.3": 8, "1.1": 2]),
            GoalTrack.Week(week: WeekKey(year: 2027, week: 2), scores: ["1.3": 9]),
            GoalTrack.Week(week: WeekKey(year: 2027, week: 3), scores: ["1.3": 2], isExcused: true),
        ]
        let open = PeriodRuleScore(rule: V12.rule, status: nil, weeks: scores)
        #expect(open.average == 8.5 && open.weeks == 2 && open.score == 8.5 && open.text == "Ø 8,5")
        let triggered = PeriodRuleStatus(rule: V12.rule, today: V12.day(1, 20), measures: V12.measures, entries: [V12.value(V12.day(1, 6), 2)])
        let zero = PeriodRuleScore(rule: V12.rule, status: triggered, weeks: scores)
        #expect(zero.score == 0 && zero.average == 8.5 && zero.text == "Ø 8,5 → 0 (Regel ausgelöst am 06.01.)")
        // No scored week: nil, "–" – and 0 once triggered, never a division by zero.
        let none = PeriodRuleScore(rule: V12.rule, status: nil, weeks: [])
        #expect(none.average == nil && none.score == nil && none.weeks == 0 && none.text == "–")
        let noneTriggered = PeriodRuleScore(rule: V12.rule, status: triggered, weeks: [])
        #expect(noneTriggered.score == 0 && noneTriggered.text == "0 (Regel ausgelöst am 06.01.)")
    }

    @Test func recordIsTolerantAndKeepsUnknownFields() throws {
        let json = #"{"category":"1.3","from":"2027-01-04","id":"r9","item":"","measure":"m1","future":{"a":1},"title":"T","v":3}"#
        let rule = try #require(PeriodRule(settingValue: json, key: "plan.rule.r9"))
        #expect(rule.to == rule.from && rule.threshold == "> 0" && rule.target == Target(.above, 0) && rule.itemCode == nil)
        #expect(rule.measureCode == "m1" && rule.hasTrigger && rule.triggerText == "Messwert „m1“ > 0")
        let written = try #require(JSONText.object(rule.settingValue))
        #expect(written["future"] == .object(["a": .number(1)]) && written["v"] == .number(3) && written["threshold"] == .string("> 0"))
        #expect(PeriodRule(settingValue: rule.settingValue)?.from == V12.day(1, 4))
        // An unreadable threshold counts as "> 0"; another one is used as written.
        var strict = V12.rule
        strict.threshold = ">= 3"
        let status = PeriodRuleStatus(rule: strict, today: V12.day(1, 20), entries: [V12.value(V12.day(1, 6), 2), V12.value(V12.day(1, 7), 3)])
        #expect(status.firstEvent?.day == V12.day(1, 7))
        strict.threshold = "irgendwas"
        #expect(strict.target == Target(.above, 0))
        // Several entries of a day add up.
        let parts = [V12.value(V12.day(1, 6), 1), V12.value(V12.day(1, 6), 2)]
        var three = V12.rule
        three.threshold = ">= 3"
        #expect(PeriodRuleStatus(rule: three, today: V12.day(1, 20), entries: parts).isTriggered)
        // The rules for a week: not in the trash, touching it.
        let gone = V12.rule.trashed(now: V12.stamp)
        let later = PeriodRule(id: "r2", title: "B", categoryKey: "2", from: V12.day(6, 1), to: V12.day(6, 30), itemCode: "2-01")
        #expect(PeriodRule.touching(V12.week, rules: [later, gone, V12.rule]).map(\.id) == ["r1"])
    }
}

/// §1.2 and §1.3: the planning prompt in sections A–F, general principles only.
@Suite("v12 prompt A–F")
struct V12PromptTests {
    let goals = [GoalRecord(key: "1", title: "Gesundheit"), GoalRecord(key: "2", title: "Projekt A")]
    let categories = [CategoryRecord(key: "1.1", goalKey: "1", title: "Bewegung"), CategoryRecord(key: "2.1", goalKey: "2", title: "Umsetzung")]
    let measures = [MeasureRecord(week: WeekKey(year: 2027, week: 1), code: "seiten", categoryKey: "1.1", title: "Lesen", unit: "Seiten",
                                  target: Target.parse(">=100"), period: .week)]

    @Test func sectionsInOrderWithBasisAndRules() throws {
        let basis = try #require(PlanBasis.section(for: V12.week, entries: V12.entries, today: V12.day(1, 10)))
        let status = PeriodRuleStatus(rule: V12.rule, today: V12.day(1, 10), measures: V12.measures, entries: [])
        let report = "# Wochenbericht KW1 2027 (4.–10. Jän.)\n**Wochenwertung: 7/10**\n\n## Tage\n- Mo: gut"
        let text = PlanPrompt.text(for: V12.week, goals: goals, categories: categories, measures: measures, lastWeekReport: report,
                                   currentPlan: "type,id\nweek,2027-W01", currentPlanWeek: WeekKey(year: 2027, week: 1),
                                   trend: ["KW1: Wertung 7"], setDays: [DayRecord(day: V12.day(1, 15), dayType: "Urlaub")],
                                   basis: basis, ruleLines: [status.promptLine(rule: V12.rule, categoryTitle: "Thema")])
        // Exactly the six headings, in order; the report's own headings sit one level down.
        let headings = text.components(separatedBy: "\n").filter { $0.hasPrefix("## ") }
        #expect(headings == PlanPrompt.headings(for: V12.week))
        #expect(headings == ["## A. CSV-Anweisungen", "## B. Planbasis für KW2", "## C. Struktur, ids und Verknüpfungen", "## D. Vorwoche",
                             "## E. Zeitraum-Regeln", "## F. Meine Angaben für KW2"])
        #expect(text.contains("### Wochenbericht KW1 2027") && text.contains("#### Tage"))
        // B carries the whole section text.
        #expect(text.contains("## B. Planbasis für KW2\n" + basis + "\n"))
        // D: report, trend, then the starting plan.
        let d = try #require(text.range(of: "## D. Vorwoche")?.upperBound)
        let order = ["### Wochenbericht", "### Tendenz der letzten 4 Wochen", "### Plan von KW1 (Ausgangspunkt)", "## E. Zeitraum-Regeln"]
        let positions = order.compactMap { text.range(of: $0, range: d..<text.endIndex)?.lowerBound }
        #expect(positions.count == 4 && positions == positions.sorted())
        // E: one line per rule.
        #expect(text.contains("\n- „Regel A“ · Kategorie 1.3 Thema · 04.01.–31.03.2027 · Auslöser: Messwert „m1“ > 0 · ausgelöst: nein"))
        // F: the set days, the hint, the heading for the owner's text at the very end.
        #expect(text.contains("## F. Meine Angaben für KW2\nSchon eingetragen für KW2: Fr 15.01. Urlaub – so übernehmen.\nDarunter folgen meine Angaben für KW2 (Termine, Budgets, Ausnahmen). Was ich nicht nenne, läuft nach Planbasis und Ausgangsplan weiter."))
        #expect(text.hasSuffix("\n### Mein Rückblick und Plan für KW2:\n"))
        // C: the structure with ids and the measure's source line.
        #expect(text.contains("- 1 Gesundheit: 1.1 Bewegung") && text.contains("- seiten: Lesen (Seiten, >=100 pro Woche)"))
    }

    @Test func precedenceAndGeneralPrinciplesOnly() {
        let text = PlanPrompt.text(for: V12.week, goals: goals, categories: categories, measures: measures, lastWeekReport: nil)
        for phrase in ["### Vorrang\n1. Meine ausdrücklichen Angaben für KW2 (Abschnitt F).\n2. Die gültige Planbasis (Abschnitt B).\n3. Der Ausgangsplan und die Vorwoche (Abschnitt D).",
                       "Beispiele erklären nur das Format", "Nichts unaufgefordert steigern",
                       "„0“ ist eine ausdrückliche Menge", "„fehlt: …“", "sie bleiben Rückblick", "nicht doppelt als Kapazität zählen",
                       "Arbeitsbudgets (Power-Hours je Bereich) setzen meine Angaben für die Woche; ohne Angabe gilt der Ausgangsplan.",
                       "Dauerregeln der Planbasis, die ich nicht nenne, laufen weiter.", "keine neuen Ziele ohne meine ausdrückliche Bitte",
                       "bestehende ids nie für sachfremde Inhalte", "Eine Woche in der Datei ist der vollständige Wochenplan: Was fehlt, entfällt für diese Woche."] {
            #expect(text.contains(phrase), "\(phrase)")
        }
        // Nothing personal or outdated – also not in the example.
        for word in ["Essfenster", "Fasten", "stammloop", "HAEB", "TEREA", "Nachhilfe", "Aufschläge", "aufschlaege", "Fundamentjahr", "Protein"] {
            #expect(!text.contains(word), "\(word)")
        }
        #expect(text.contains("Projekt A") && text.contains("Sport / Verein") && text.contains("Lesen"))
        // Without a basis: one sentence; without rules: no section E; without a week before: one sentence.
        #expect(text.contains("## B. Planbasis für KW2\n" + PlanPrompt.noBasis + "\n"))
        #expect(PlanPrompt.noBasis == "Noch keine Planbasis hinterlegt – Einstellungen → Jahresziele → Planbasis.")
        #expect(!text.contains("## E.") && text.contains("## D. Vorwoche\nKeine Vorwoche in der App"))
        #expect(PlanPrompt.text(for: V12.week, goals: goals, categories: categories, measures: measures, lastWeekReport: nil, basis: "  \n",
                                ruleLines: ["", " "]) == text)
        let empty = PlanPrompt.text(for: V12.week, goals: [], categories: [], measures: [], lastWeekReport: nil)
        #expect(empty.contains("## C. Struktur, ids und Verknüpfungen\nNoch keine Struktur in der App"))
    }

    @Test func csvHeaderAndExampleUnchangedInForm() {
        #expect(PlanCSV.header == "type,id,parent,title,description,days,schedule,unit,target,period,link,flags,date,value,note")
        #expect(PlanCSV.columns.count == 15)
        let text = PlanPrompt.text(for: V12.week, goals: goals, categories: categories, measures: measures, lastWeekReport: nil)
        #expect(text.contains("\n" + PlanCSV.header + "\n"))
        for type in ["| week |", "| day |", "| measure |", "| item |", "| goal |", "| category |"] { #expect(text.contains(type), "\(type)") }
        let example = PlanCSV.parse(PlanPrompt.exampleCSV(V12.week), knownCategories: ["1.1": "a", "1.2": "b", "2.2": "c", "3.2": "d", "4": "e"])
        #expect(example.skipped.isEmpty && example.warnings.isEmpty, "\(example.skipped) \(example.warnings)")
        #expect(example.measures.map(\.code) == ["projekt_a_ph", "seiten"] && example.items.contains { $0.knockout })
    }
}

/// Keys, the week report line, tour 12, F2 and F11.
@Suite("v12 keys, report, tour, texts")
struct V12KeysAndTextsTests {
    @Test func newKeysAreBackedUpButNoWeeks() throws {
        #expect(SettingKeys.planBasis == "plan.basis." && SettingKeys.planBasisLog == "plan.basis.log" && SettingKeys.periodRule == "plan.rule.")
        for prefix in [SettingKeys.planBasis, SettingKeys.periodRule] {
            #expect(SettingKeys.all.contains(prefix) && SettingKeys.records.contains(prefix), "\(prefix)")
        }
        let entry = V12.entry("A", from: V12.day(1, 15))
        let log = PlanBasisLog(entries: [.init(at: V12.stamp, device: "Mac", action: .added, title: "A")])
        for key in [entry.settingKey, SettingKeys.planBasisLog, V12.rule.settingKey] {
            #expect(SettingKeys.isV10(key) && PlanCSV.isBackupSetting(key), "\(key)")
            #expect(SettingKeys.week(of: key) == nil && SettingKeys.day(of: key) == nil, "\(key)")
        }
        // A backup carries them as `record` rows and reads them back.
        var doc = PlanCSV.Document()
        doc.records = [SettingRow(key: entry.settingKey, value: entry.settingValue), SettingRow(key: SettingKeys.planBasisLog, value: log.value),
                       SettingRow(key: V12.rule.settingKey, value: V12.rule.settingValue)]
        let parsed = PlanCSV.parse(PlanCSV.export(doc))
        #expect(parsed.skipped.isEmpty, "\(parsed.skipped)")
        #expect(parsed.records.map(\.key).sorted() == doc.records.map(\.key).sorted())
        let restored = parsed.records.map { StoredSetting(key: $0.key, value: $0.value) }
        #expect(SettingRecords.decode(PlanBasisEntry.self, from: restored) == [entry])
        #expect(SettingRecords.decode(PeriodRule.self, from: restored) == [V12.rule])
        #expect(PlanBasisLog(value: restored.first { $0.key == SettingKeys.planBasisLog }?.value).entries == log.entries)
        // The older rule (trash) – still decoded with `includeDeleted`.
        let gone = StoredSetting(key: V12.rule.settingKey, value: V12.rule.trashed(now: V12.stamp).settingValue)
        #expect(SettingRecords.decode(PeriodRule.self, from: [gone]).isEmpty && SettingRecords.decode(PeriodRule.self, from: [gone], includeDeleted: true).count == 1)
    }

    @Test func weekReportCarriesTheRuleLineOnlyWhenGiven() {
        let week = V12.week
        let input = WeekReportInput(week: WeekRecord(week: week), goals: [GoalRecord(key: "1", title: "A")],
                                    categories: [CategoryRecord(key: "1.3", goalKey: "1", title: "B")], items: [], measures: [], marks: [],
                                    today: V12.day(1, 20))
        let plain = WeekReport.markdown(input)
        #expect(!plain.contains("Zeitraum-Regel"))
        let status = PeriodRuleStatus(rule: V12.rule, today: V12.day(1, 20), measures: V12.measures, entries: [V12.value(V12.day(1, 6), 2)])
        var withRule = input
        withRule.ruleLines = [status.reportLine(rule: V12.rule)]
        let text = WeekReport.markdown(withRule)
        #expect(text.contains("\nZeitraum-Regel „Regel A“ (04.01.–31.03.2027): Ausgelöst am Mi 06.01.2027: „Menge“ 2 Stk."))
        #expect(text.replacingOccurrences(of: status.reportLine(rule: V12.rule) + "\n", with: "") == plain)
        let viaInit = WeekReportInput(week: WeekRecord(week: week), goals: input.goals, categories: input.categories, items: [], measures: [],
                                      marks: [], today: V12.day(1, 20), ruleLines: ["  ", status.reportLine(rule: V12.rule)])
        #expect(viaInit.ruleLines == [status.reportLine(rule: V12.rule)])
    }

    @Test func tourTwelve() throws {
        // v13 adds two cards after it (V13Tests).
        #expect(ThaliaTour.version >= 13)
        for catalog in [ThaliaTour.catalog(healthShare: false), ThaliaTour.catalog(healthShare: true)] {
            #expect(catalog.problems().isEmpty)
            #expect(catalog.steps(newerThan: 11).filter { $0.since <= 16 }.map(\.id) == ["whats-new", "day-hints", "today-head", "reminder-counts", "plan-basis", "feedback", "catch-up", "app-values", "app-day", "finish"])
        }
        #expect(ThaliaTour.catalog.allSteps.map(\.id) == ThaliaTour.catalog(healthShare: false).allSteps.map(\.id))
        #expect(ThaliaTour.catalog(healthShare: true).allSteps.last?.id == "finish")
        let step = try #require(ThaliaTour.catalog.allSteps.first { $0.id == "plan-basis" })
        #expect(step.since == 12 && step.title == "Planbasis" && step.symbol == "doc.text")
        for text in [step.body, step.macBody] {
            #expect(text.contains("Jahresziele → „Planbasis“") && text.contains("„Prompt kopieren“") && text.contains("Zeitraum-Regeln"))
            #expect(!text.contains(" du ") && !text.contains("dein") && !text.contains("Du "), "\(text)")
        }
        #expect(step.macBody.contains("(⌘,)"))
        // The step comes right after the planning card.
        let ids = ThaliaTour.catalog.allSteps.map(\.id)
        let index = try #require(ids.firstIndex(of: "plan-basis"))
        #expect(ids[index - 1] == "week")
    }

    @Test func abEightAndJaenner() throws {
        // F2: "ab 8" – the rule stays ≥ 8,00.
        #expect(GoalTrack.badge == "✓ ab 8" && GoalTrack.isGood(7.996) && !GoalTrack.isGood(7.994))
        #expect(GoalTrack.line([GoalTrack.Tally(key: "1.1", good: 3, scored: 4)]) == "Wochen ab 8: 1.1 3/4")
        let results = try #require(ThaliaTour.catalog.allSteps.first { $0.id == "goal-results" })
        #expect(results.title == "Ergebnisse und Wochen ab 8" && !results.body.contains("über 8") && !results.macBody.contains("über 8"))
        // F11: "Jänner" everywhere.
        #expect(V12.day(1, 4).longLabel == "Montag, 4. Jänner 2027" && V12.day(1, 4).shortLabel == "Mo, 4. Jän.")
        #expect(V12.week.rangeLabel == "11.–17. Jän." && DayKey.monthNames.first == "Jänner" && DayKey.monthShort.first == "Jän.")
        #expect(!DayKey.monthNames.contains("Januar") && !DayKey.monthShort.contains("Jan."))
    }
}

/// §0.1 and §3: a week in the file is the whole plan – an item it leaves out goes, earlier weeks keep theirs, and the
/// week never holds the old and the new item side by side.
@Suite("v12 import replaces the week")
struct V12ImportTests {
    @Test func anItemTheFileLeavesOutIsRemovedForThatWeekOnly() {
        let week = V12.week
        let previous = week.adding(weeks: -1)
        var state = ExistingState()
        state.categories["1.1"] = CategoryRecord(key: "1.1", goalKey: "1", title: "Bewegung")
        state.weeks[week.string] = WeekRecord(week: week, title: "Alt")
        let old = [ItemRecord(week: week, code: "1.1-01", categoryKey: "1.1", position: 1, title: "Spaziergang gemacht"),
                   ItemRecord(week: week, code: "1.1-02", categoryKey: "1.1", position: 2, title: "Alter Punkt"),
                   ItemRecord(week: previous, code: "1.1-02", categoryKey: "1.1", position: 2, title: "Alter Punkt")]
        for item in old { state.items[item.key] = item }
        state.marks["m"] = MarkRecord(week: previous, itemCode: "1.1-02", day: previous.monday, mark: .done)

        var file = PlanCSV.Document()
        file.weeks = [WeekRecord(week: week, title: "Neu")]
        file.items = [ItemRecord(week: week, code: "1.1-01", categoryKey: "1.1", position: 1, title: "Spaziergang gemacht"),
                      ItemRecord(week: week, code: "1.1-03", categoryKey: "1.1", position: 2, title: "Neuer Punkt")]
        let preview = ImportPreview(text: PlanCSV.export(file), existing: state)
        #expect(preview.document.skipped.isEmpty, "\(preview.document.skipped)")
        #expect(preview.removedItems == ["2027-W02|1.1-02"], "only this week's old item goes")
        #expect(preview.replacedWeeks == [week] && preview.items.creates == 1 && preview.items.unchanged == 1)
        #expect(preview.lines.contains { $0.hasPrefix("KW2 wird ersetzt – ") }, "\(preview.lines)")
        // What is active afterwards: the week holds exactly the file's items, each once; the week before keeps its item.
        let active = Set(state.items.keys).subtracting(preview.removedItems).union(preview.items.entries.map(\.key))
        #expect(active.filter { $0.hasPrefix(week.string) }.sorted() == ["2027-W02|1.1-01", "2027-W02|1.1-03"])
        #expect(active.contains("2027-W01|1.1-02"))
        let codes = preview.items.entries.map(\.record).filter { $0.week == week }.map(\.code)
        #expect(codes.count == Set(codes).count)
    }
}
