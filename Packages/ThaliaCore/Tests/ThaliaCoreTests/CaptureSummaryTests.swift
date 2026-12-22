import Foundation
import Testing
@testable import ThaliaCore

// v18 (perf): a week computes its capture decisions once (`CaptureDecision.summary`) and the apps' days once
// (`AppDayDigest.days`) – both must answer exactly as the functions they replace. Made-up groups and values only.

@Suite("v18 capture summary")
struct CaptureSummaryTests {
    /// Thursday 14 Jan. 2027.
    let today = DayKey(year: 2027, month: 1, day: 14)

    func captureSummaryFact(_ id: String, _ kind: ExchangeKind, ref: String = "", value: Double? = nil, metric: String? = nil,
                            origin: ExchangeOrigin = .app) -> ExchangeFact {
        ExchangeFact(id: id, kind: kind.rawValue, ref: ref, value: value, metric: metric,
                     currency: kind == .spending ? "EUR" : nil, origin: origin)
    }

    func captureSummaryFile(_ source: String, _ day: DayKey, _ facts: [ExchangeFact], hour: Int = 20) -> ExchangeDayFile {
        let hourText: String = hour < 10 ? "0\(hour)" : "\(hour)"
        return ExchangeDayFile(source: source, day: day.string, generatedAt: day.string + "T" + hourText + ":00:00+01:00", facts: facts)
    }

    /// Every inbox the tests compare with, each a different case of the decisions.
    func captureSummaryInboxes() -> [(name: String, inbox: [ExchangeDayFile])] {
        let ph = captureSummaryFact("ph-1", .powerHours, ref: "grp-1", value: 1.5)
        let spending = captureSummaryFact("s-1", .spending, ref: "grp-a", value: 12)
        let logged = captureSummaryFact("l-1", .habitDone, ref: "logged")
        let kcal = captureSummaryFact("k-1", .value, ref: "kcal", value: 1800, metric: "kcal")
        // An older copy of Finn's day with "eingetragen" and spending, the newer one without them: the newer one counts.
        let older = captureSummaryFile("finn", today.adding(days: -2), [logged, spending], hour: 8)
        let newer = captureSummaryFile("finn", today.adding(days: -2), [captureSummaryFact("h-1", .habitDone, ref: "wasser")])
        // The same fact id twice: the last row counts (a spending replaced by a habit).
        let replaced = captureSummaryFile("finn", today, [captureSummaryFact("x-1", .spending, ref: "grp-a", value: 4),
                                                          captureSummaryFact("x-1", .habitDone, ref: "logged")])
        // A day written the German way: counts for "auto", never as the day of "heute eingetragen".
        let german = ExchangeDayFile(source: "finn", day: "13.01.2027", generatedAt: "2027-01-13T20:00:00+01:00",
                                     facts: [logged, spending])
        return [
            ("empty", []),
            ("theo today", [captureSummaryFile("theo", today, [ph])]),
            ("theo 29 days ago", [captureSummaryFile("theo", today.adding(days: -29), [ph])]),
            ("theo 30 days ago", [captureSummaryFile("theo", today.adding(days: -30), [ph])]),
            ("theo tomorrow", [captureSummaryFile("theo", today.adding(days: 1), [ph])]),
            ("theo from Health", [captureSummaryFile("theo", today, [captureSummaryFact("ph-h", .powerHours, ref: "grp-1", value: 1, origin: .health)])]),
            ("theo tasks only", [captureSummaryFile("theo", today, [captureSummaryFact("t-1", .taskDone, ref: "grp-1")])]),
            ("finn spending", [captureSummaryFile("finn", today.adding(days: -5), [spending])]),
            ("finn spending old", [captureSummaryFile("finn", today.adding(days: -31), [spending])]),
            ("finn logged only", [captureSummaryFile("Finn", today, [logged])]),
            ("finn logged old", [captureSummaryFile("finn", today.adding(days: -40), [logged]),
                                 captureSummaryFile("finn", today.adding(days: -3), [kcal])]),
            ("finn logged from Health", [captureSummaryFile("finn", today, [captureSummaryFact("l-h", .habitDone, ref: "logged", origin: .health)])]),
            ("finn logged family", [captureSummaryFile("finn", today.adding(days: -1), [captureSummaryFact("l-2", .habitDone, ref: "logged-abend")])]),
            ("finn copies", [older, newer]),
            ("finn copies reversed", [newer, older]),
            ("finn replaced fact", [replaced]),
            ("finn german day", [german]),
            ("other spending", [captureSummaryFile("bank", today, [spending]), captureSummaryFile("nina", today, [kcal])]),
            ("mixed", [captureSummaryFile("theo", today.adding(days: -4), [ph]), captureSummaryFile("finn", today, [spending, logged]),
                       captureSummaryFile("finn", today.adding(days: -6), [logged]), captureSummaryFile("nina", today, [kcal])]),
            ("demo", Demo.content(today: today).records.inbox),
        ]
    }

    /// The summary of `inbox` at `day` against the functions it replaces; nil when equal, else what differs.
    func captureSummaryMismatch(work: CaptureMode, spending: CaptureMode, inbox: [ExchangeDayFile], day: DayKey) -> String? {
        let summary = CaptureDecision.summary(work: work, spending: spending, inbox: inbox, today: day)
        if summary.workFromApps != CaptureDecision.workFromApps(mode: work, inbox: inbox, today: day) { return "workFromApps" }
        if summary.spendingInFinn != CaptureDecision.spendingInFinn(mode: spending, inbox: inbox, today: day) { return "spendingInFinn" }
        if summary.finnDeliversSpending != SpendingFeed.finnDelivers(inbox: inbox, today: day) { return "finnDeliversSpending" }
        for offset in -45...5 {
            let asked = day.adding(days: offset)
            if summary.finnLogged(on: asked) != CaptureDecision.finnLogged(on: asked, inbox: inbox) { return "finnLogged \(asked.string)" }
        }
        return nil
    }

    @Test func summaryAnswersAsEachDecision() {
        let days: [DayKey] = [today, today.adding(days: -1), today.adding(days: 3), today.adding(days: -35)]
        for (name, inbox) in captureSummaryInboxes() {
            for work in CaptureMode.allCases {
                for spending in CaptureMode.allCases {
                    for day in days {
                        let mismatch = captureSummaryMismatch(work: work, spending: spending, inbox: inbox, day: day)
                        #expect(mismatch == nil, "\(name), \(work.rawValue)/\(spending.rawValue), \(day.string)")
                    }
                }
            }
        }
    }

    @Test func summaryReadsTheSwitches() {
        let inbox = [captureSummaryFile("theo", today, [captureSummaryFact("ph-1", .powerHours, ref: "grp-1", value: 1)])]
        let auto = CaptureDecision.summary(work: .auto, spending: .auto, inbox: inbox, today: today)
        #expect(auto.workFromApps && !auto.spendingInFinn && !auto.finnDeliversSpending)
        #expect(auto.finnLogged(on: today) == nil && auto.finnLoggedDays.isEmpty)
        let switched = CaptureDecision.summary(work: .off, spending: .on, inbox: inbox, today: today)
        #expect(!switched.workFromApps && switched.spendingInFinn)
        #expect(CaptureDecision.summary(work: .auto, spending: .auto, inbox: [], today: today) == CaptureSummary())
    }

    @Test func summaryKnowsFinnsLoggedDays() {
        let logged = captureSummaryFact("l-1", .habitDone, ref: "logged")
        let spending = captureSummaryFact("s-1", .spending, ref: "grp-a", value: 9)
        let inbox = [captureSummaryFile("finn", today, [logged, spending]), captureSummaryFile("finn", today.adding(days: -2), [logged])]
        let summary = CaptureDecision.summary(work: .auto, spending: .auto, inbox: inbox, today: today)
        #expect(summary.spendingInFinn && summary.finnDeliversSpending && summary.finnSendsLogged)
        #expect(summary.finnLoggedDays == [today, today.adding(days: -2)])
        #expect(summary.finnLogged(on: today) == true && summary.finnLogged(on: today.adding(days: -1)) == false)
    }

    @Test func appDaysAnswerAsEachDay() {
        let week = WeekKey(year: 2027, week: 2)
        let names: [String: String] = ["theo": "Theo Notes"]
        let asked: [DayKey] = week.days + [today.adding(days: 10), today.adding(days: -20)]
        for (name, inbox) in captureSummaryInboxes() {
            let byDay = AppDayDigest.days(asked, inbox: inbox, sourceNames: names)
            #expect(byDay.count == asked.count, "\(name)")
            for day in asked {
                #expect(byDay[day] == AppDayDigest.day(day, inbox: inbox, sourceNames: names), "\(name), \(day.string)")
            }
        }
        let demo: [ExchangeDayFile] = Demo.content(today: today).records.inbox
        let none: [DayKey: [AppDayDigest]] = AppDayDigest.days([], inbox: demo)
        #expect(none.isEmpty)
    }
}
