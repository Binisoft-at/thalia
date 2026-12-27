import Foundation
import SwiftData
import BinisoftKit
import ThaliaCore

// Kv13: what „Thalia fragen“ and „Thalia-Analyse“ read from the store – reads only, nothing here writes. The texts and
// rules live in ThaliaCore (`ThaliaChat`, `ThaliaAnalysis`), tested there. Apple Health values only with the AI Health
// switch (`includeHealth`), the values another device shares never (HEALTHSHARE §1.4.7); photos never. Logs carry
// counts only.

extension TrackerStore {
    /// How many weeks of scores the chat's state lists.
    static let aiChatScoreWeeks = 6

    /// The chat's state block (`ThaliaChat.contextText`): the document check's structure (`aiStructureText`), the
    /// reports of this week and of the last planned week before it, and the scores of the last weeks.
    func aiChatContext(today: DayKey, includeHealth: Bool) -> String {
        let current: WeekKey = today.week
        let last: WeekKey? = latestPlannedWeek(before: current)
        let currentReport: String? = items(current).isEmpty ? nil : aiWeekReport(current, today: today, includeHealth: includeHealth)
        let lastReport: String? = last.map { aiWeekReport($0, today: today, includeHealth: includeHealth) }
        var scores: [String] = []
        for offset in (1...Self.aiChatScoreWeeks).reversed() {
            let week: WeekKey = current.adding(weeks: -offset)
            guard !items(week).isEmpty || plan(week)?.historyScore != nil else { continue }
            scores.append(trendLine(week, today: today))
        }
        let context = ThaliaChat.Context(structure: aiStructureText(today: today), currentWeek: current,
                                         currentReport: currentReport, lastWeek: last, lastReport: lastReport, scores: scores,
                                         includesHealth: includeHealth)
        AppLog.info("AI chat state built (\(scores.count) weeks of scores, \(last == nil ? "no" : "with") last week)", category: "ai")
        return ThaliaChat.contextText(context)
    }

    /// A week's report for the AI (`WeekReport.markdown`): with its period rules, without the values another device
    /// shares, and – unless `includeHealth` – the Health measures as „aus Apple Health – nicht mitgesendet“.
    func aiWeekReport(_ week: WeekKey, today: DayKey, includeHealth: Bool) -> String {
        let rules: [String] = periodRuleReportLines(for: week, today: today)
        var input: WeekReportInput = weekContext(for: week, today: today).reportInput(sharedHealth: false, ruleLines: rules)
        input.withoutHealth = !includeHealth
        return WeekReport.markdown(input)
    }

    /// The analysis' question (`ThaliaAnalysis.question`) and the last closed week it looks at: the goal review of the
    /// goal year – of the current segment when the year has several, as „Zielüberprüfung“ opens – without its request,
    /// and the last closed week's report.
    func aiAnalysisQuestion(today: DayKey, includeHealth: Bool) -> (question: String, week: WeekKey?) {
        let period: GoalPeriod = goalPeriod
        let spans = segments()
        let segment: SegmentSpan? = spans.hasSeveral ? spans.current(today: today) : nil
        let report: PeriodReport = periodReport(period: period, through: today.week, from: segment?.startWeek, sharedHealth: false)
        let hidden: Set<String> = includeHealth ? [] : aiHealthCodes(from: report.start, through: report.end)
        let review: String = ThaliaAnalysis.reviewText(report, period: period, segment: segment, results: resultLines(today: today),
                                                       hiddenHealthCodes: hidden)
        let closed: [WeekKey] = allPlans().filter { $0.deletedAt == nil && $0.isClosed }.compactMap(\.week)
        let last: WeekKey? = ThaliaAnalysis.lastClosedWeek(closed, upTo: today.week)
        let lastReport: String? = last.map { aiWeekReport($0, today: today, includeHealth: includeHealth) }
        AppLog.info("AI analysis input built (\(report.weekCount) weeks, \(hidden.count) Health measures left out)", category: "ai")
        return (ThaliaAnalysis.question(review: review, lastWeek: last, lastWeekReport: lastReport), last)
    }

    /// The codes of the Apple Health measures planned in the weeks from `start` through `end`.
    private func aiHealthCodes(from start: WeekKey, through end: WeekKey) -> Set<String> {
        guard start <= end else { return [] }
        var codes: Set<String> = []
        var week: WeekKey = start
        while week <= end {
            for record in measures(week).compactMap(\.record) where record.isHealth {
                codes.insert(record.code)
            }
            week = week.adding(weeks: 1)
        }
        return codes
    }
}
