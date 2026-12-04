import Foundation
import Testing
@testable import ThaliaCore

// Audit v12 (Dec 2026): scoring and report findings – an untouched "Nebensache" quota is no shortfall, a work-only
// quota in a week of work-free days isn't scored, a missing weekly value never meets a limit, a bare-number rule
// threshold means "more than", open weeks count only due blanks, German grouping, widget snapshot comparison.
@Suite("Audit v12 logic")
struct AuditV12LogicTests {
    let week = WeekKey(year: 2026, week: 45)
    let goals = [GoalRecord(key: "2", title: "Mind"), GoalRecord(key: "3", title: "Arbeit")]
    let categories = [CategoryRecord(key: "2.1", goalKey: "2", title: "Routinen"), CategoryRecord(key: "3.2", goalKey: "3", title: "Projekt")]

    private func allDone(_ code: String) -> [String: Mark] {
        Dictionary(uniqueKeysWithValues: week.days.map { (WeekData.markKey(code, $0), Mark.done) })
    }

    @Test func anUntouchedSecondaryQuotaIsNoShortfall() {
        let main = ItemRecord(week: week, code: "a", categoryKey: "2.1", title: "Fix")
        let side = ItemRecord(week: week, code: "j", categoryKey: "2.1", title: "Neben", schedule: .weekly(2), secondary: true)
        var data = WeekData(week: week, goals: goals, categories: categories, items: [main, side], marks: allDone("a"), isComplete: true)
        #expect(Scorer.score(data).category("2.1", on: week.sunday).score == 10)
        #expect(Scorer.excusedUnits(side, data: data) == 0)
        let input = WeekReportInput(week: WeekRecord(week: week), goals: goals, categories: categories, items: [main, side], measures: [],
                                    marks: [], isClosed: true, today: week.sunday.adding(days: 1))
        #expect(!WeekReport.missedCommitments(input, data: data).contains { $0.contains("Neben") })
        // Filled in once, the quota counts: one of two is missing.
        data.marks[WeekData.markKey("j", week.monday)] = .done
        #expect((Scorer.score(data).category("2.1", on: week.sunday).score ?? 10) < 10)
    }

    @Test func aWorkOnlyQuotaInAWeekOfWorkFreeDaysIsNotScored() {
        let item = ItemRecord(week: week, code: "w", categoryKey: "3.2", title: "Deep Work", days: .workdays, schedule: .weekly(2),
                              dayRule: .workOnly)
        let free = Set(week.days.filter { DayMask.workdays.contains($0.weekday) })
        let data = WeekData(week: week, goals: goals, categories: categories, items: [item], isComplete: true, workFreeDays: free)
        #expect(Scorer.score(data).category("3.2", on: week.sunday).applicable == 0)
        let input = WeekReportInput(week: WeekRecord(week: week), goals: goals, categories: categories, items: [item], measures: [],
                                    marks: [], days: free.map { DayRecord(day: $0, dayType: "Frei") }, isClosed: true,
                                    today: week.sunday.adding(days: 1))
        #expect(!WeekReport.missedCommitments(input, data: data).contains { $0.contains("Deep Work") })
        // A work measurement in such a week isn't scored either (share 0, like a week of sick days).
        #expect(Measures.targetShare(days: .workdays, week: week, notPlanned: free, excused: []) == 0)
        #expect(Measures.targetShare(days: DayMask([]), week: week, notPlanned: [], excused: []) == 1)
    }

    @Test func aMissingWeeklyValueNeverMeetsALimit() {
        let measure = MeasureRecord(week: week, code: "eur", categoryKey: "2.1", title: "Ausgaben", unit: "€", target: Target.parse("<=50"),
                                    period: .week)
        let input = WeekReportInput(week: WeekRecord(week: week), goals: goals, categories: categories, items: [], measures: [measure],
                                    marks: [], isClosed: true, today: week.sunday.adding(days: 1))
        let line = WeekLine(input)
        #expect(line.weeklyTargetsCount == 1 && line.weeklyTargetsMet == 0)
        let spent = WeekReportInput(week: WeekRecord(week: week), goals: goals, categories: categories, items: [], measures: [measure],
                                    marks: [], entries: [EntryRecord(code: "eur", day: week.monday, value: 20)], isClosed: true,
                                    today: week.sunday.adding(days: 1))
        #expect(WeekLine(spent).weeklyTargetsMet == 1)
    }

    @Test func aBareNumberThresholdMeansMoreThan() {
        let from = DayKey(year: 2027, month: 1, day: 4)
        let to = DayKey(year: 2027, month: 3, day: 31)
        let zero = PeriodRule(title: "R", categoryKey: "2.1", from: from, to: to, measureCode: "m", threshold: "0")
        #expect(!zero.target.isMet(0) && zero.target.isMet(1))
        let two = PeriodRule(title: "R", categoryKey: "2.1", from: from, to: to, measureCode: "m", threshold: "2")
        #expect(!two.target.isMet(2) && two.target.isMet(3))
        let explicit = PeriodRule(title: "R", categoryKey: "2.1", from: from, to: to, measureCode: "m", threshold: ">= 2")
        #expect(explicit.target.isMet(2))
        let odd = PeriodRule(title: "R", categoryKey: "2.1", from: from, to: to, measureCode: "m", threshold: "viel")
        #expect(!odd.target.isMet(0) && odd.target.isMet(0.5))
    }

    @Test func anOpenWeekCountsOnlyDueBlanks() {
        let item = ItemRecord(week: week, code: "a", categoryKey: "2.1", title: "Fix")
        let wednesday = week.day(.wednesday)
        let marks = [week.monday, week.day(.tuesday), wednesday].map { MarkRecord(week: week, itemCode: "a", day: $0, mark: .done) }
        let input = WeekReportInput(week: WeekRecord(week: week), goals: goals, categories: categories, items: [item], measures: [],
                                    marks: marks, today: wednesday)
        let text = WeekReport.markdown(input)
        #expect(!text.contains("Nicht ausgefüllt"), "\(text)")
        let thursday = WeekReportInput(week: WeekRecord(week: week), goals: goals, categories: categories, items: [item], measures: [],
                                       marks: marks, today: week.day(.thursday))
        #expect(WeekReport.markdown(thursday).contains("Nicht ausgefüllt: 1 fälliger Punkt"))
    }

    @Test func germanGrouping() {
        #expect(Format.parse("1.200.000") == 1_200_000)
        #expect(Format.parse("1.200") == 1200)
        #expect(Format.parse("-12.500") == -12_500)
        #expect(Format.parse("0.500") == 0.5)
        #expect(Format.parse("-0.500") == -0.5)
        #expect(Format.parse("+0.500") == 0.5)
        #expect(Format.parse(".500") == 0.5)
        #expect(Format.parse("1.5") == 1.5)
        #expect(Format.parse("1.2.3") == nil)
        #expect(Format.parse("8.000,5") == 8000.5)
    }

    @Test func anEmptyReviewHasNoWeeks() {
        #expect(PeriodReport(weeks: [], goalScores: [:], ideas: []).weekCount == 0)
    }

    @Test func snapshotsWithOnlyNewTimesAreTheSame() {
        var a = TodaySummary.placeholder
        var next = TodaySummary.placeholder
        next.updatedAt = Date(timeIntervalSince1970: 10)
        a.nextDay = [next]
        var b = a
        b.updatedAt = Date(timeIntervalSince1970: 99)
        next.updatedAt = Date(timeIntervalSince1970: 500)
        b.nextDay = [next]
        #expect(a.hasSameContent(as: b))
        next.powerHours += 1
        b.nextDay = [next]
        #expect(!a.hasSameContent(as: b))
    }
}
