import Foundation
import Testing
import BinisoftKitCore
@testable import ThaliaCore

/// v15 (TASKS-v15): "Tage nachtragen" in "Woche abschließen" and the collapsible day hints.
private enum V15 {
    static let week = WeekKey(year: 2026, week: 50)
    static let monday = week.monday

    static func overall(due: Int, blank: Int, excused: Bool = false) -> DayOverall {
        DayOverall(score: nil, goalsScored: 0, goalsDue: due == 0 ? 0 : 1, due: due, blank: blank, isExcused: excused)
    }
}

@Suite("v15 catch-up days")
struct V15CatchUpTests {
    @Test func daysRunUpToToday() {
        let wednesday = V15.monday.adding(days: 2)
        #expect(CatchUp.days(of: V15.week, today: wednesday) == [V15.monday, V15.monday.adding(days: 1), wednesday])
        // A past week: all seven; a week that hasn't begun: none.
        #expect(CatchUp.days(of: V15.week, today: V15.week.sunday.adding(days: 3)).count == 7)
        #expect(CatchUp.days(of: V15.week.adding(weeks: 1), today: wednesday).isEmpty)
    }

    @Test func statusAndLabels() {
        #expect(CatchUp.status(V15.overall(due: 8, blank: 6)) == .open(6))
        #expect(CatchUp.status(V15.overall(due: 8, blank: 0)) == .complete)
        #expect(CatchUp.status(V15.overall(due: 0, blank: 0, excused: true)) == .excused)
        #expect(CatchUp.status(V15.overall(due: 0, blank: 0)) == .nothingDue)
        #expect(CatchUp.status(nil) == .nothingDue)
        #expect(CatchUp.Status.open(6).label == "6 offen" && CatchUp.Status.complete.label == "Alles erfasst")
        #expect(CatchUp.Status.excused.label == "Zählt nicht" && CatchUp.Status.nothingDue.label == "Nichts fällig")
        #expect(CatchUp.Status.open(1).opens && CatchUp.Status.complete.opens)
        #expect(!CatchUp.Status.excused.opens && !CatchUp.Status.nothingDue.opens)
        #expect(CatchUp.summary(openDays: 1) == "1 Tag mit offenen Punkten" && CatchUp.summary(openDays: 3) == "3 Tage mit offenen Punkten")
    }

    @Test func nextSkipsCompleteAndExcusedDays() {
        let days: [DayKey] = V15.week.days
        let overall: [DayKey: DayOverall] = [
            days[0]: V15.overall(due: 5, blank: 2),
            days[1]: V15.overall(due: 5, blank: 0),
            days[2]: V15.overall(due: 0, blank: 0, excused: true),
            days[3]: V15.overall(due: 5, blank: 5),
            days[4]: V15.overall(due: 0, blank: 0),
            days[5]: V15.overall(due: 4, blank: 1),
        ]
        #expect(CatchUp.openDays(days, overall: overall) == [days[0], days[3], days[5]])
        #expect(CatchUp.next(after: days[0], days: days, overall: overall) == days[3])
        #expect(CatchUp.next(after: days[3], days: days, overall: overall) == days[5])
        // From a complete day, too; after the last open one: back to the closing.
        #expect(CatchUp.next(after: days[1], days: days, overall: overall) == days[3])
        #expect(CatchUp.next(after: days[5], days: days, overall: overall) == nil)
    }
}

@Suite("v15 tour")
struct V15TourTests {
    @Test func tourFifteen() throws {
        #expect(ThaliaTour.version >= 15)
        for catalog in [ThaliaTour.catalog(healthShare: false), ThaliaTour.catalog(healthShare: true)] {
            #expect(catalog.problems().isEmpty)
            #expect(catalog.steps(newerThan: 14).filter { $0.since <= 16 }.map(\.id) == ["whats-new", "day-hints", "today-head", "reminder-counts", "catch-up", "finish"])
        }
        #expect(ThaliaTour.catalog.allSteps.filter { $0.since == 15 }.map(\.id) == ["day-hints", "catch-up"])
        let steps = Dictionary(uniqueKeysWithValues: ThaliaTour.catalog.allSteps.map { ($0.id, $0) })
        let hints = try #require(steps["day-hints"])
        let catchUp = try #require(steps["catch-up"])
        #expect(hints.title == "Hinweise zuklappen" && catchUp.title == "Tage nachtragen")
        for text in [hints.body, hints.macBody] {
            #expect(text.contains("„Besonderheit“") && text.contains("„Arbeitsfreier Tag“") && text.contains("alle Kategorien"))
        }
        for text in [catchUp.body, catchUp.macBody] {
            #expect(text.contains("„Woche abschließen“") && text.contains("„Tage nachtragen“") && text.contains("„Weiter“"))
        }
        for step in [hints, catchUp] {
            for text in [step.body, step.macBody] { #expect(!text.contains(" du ") && !text.contains("deine") && !text.contains("Du "), "\(step.id)") }
        }
        let ids = ThaliaTour.catalog.allSteps.map(\.id)
        #expect(ids.firstIndex(of: "day-hints") == (ids.firstIndex(of: "day") ?? 0) + 1)
        #expect(ids.firstIndex(of: "catch-up") == (ids.firstIndex(of: "feedback") ?? 0) + 1)
    }
}
