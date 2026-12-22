import Foundation
import Testing
@testable import ThaliaCore

/// v18 (WP22): the watch complications' words, their Smart Stack relevance and their links.
private enum ComplicationFixture {
    /// An ordinary open day: 62 % filled in, 7 open, 3,5 PH.
    static let open = ComplicationDay(fill: 0.62, openCount: 7, weeklyOpenCount: 2, powerHours: 3.5, nextItem: "2.1 Atemübung")
    static let closed = ComplicationDay(isClosed: true, dayScore: 7.5, fill: 1, powerHours: 4)
    static let newDay = ComplicationDay(isNewDay: true)
    static let noPlan = ComplicationDay(hasPlan: false, powerHours: 2)
    static let sick = ComplicationDay(excusedName: "Krank", powerHours: 0)
    static let done = ComplicationDay(fill: 1, openCount: 0, weeklyOpenCount: 0, powerHours: 4)

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        return calendar
    }

    /// 2026-12-21 (a Monday) at `hour`:`minute`, UTC.
    static func monday(_ hour: Int, _ minute: Int = 0) -> Date {
        let parts = DateComponents(year: 2026, month: 12, day: 21, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }
}

@Suite("Complication words")
struct ComplicationWordsTests {
    @Test func plainValues() {
        #expect(ComplicationWords.open(3) == "3 offen")
        #expect(ComplicationWords.open(-1) == "0 offen")
        #expect(ComplicationWords.fill(0.62) == "62 %")
        #expect(ComplicationWords.fill(1.4) == "100 %")
        #expect(ComplicationWords.powerHours(2.5) == "2,5 PH")
        #expect(ComplicationWords.powerHours(0.25) == "0,25 PH")
        #expect(ComplicationWords.week(6.8) == "Woche 6,8")
        #expect(ComplicationWords.week(7) == "Woche 7,0")
        #expect(ComplicationWords.week(nil) == "Woche –")
        #expect(ComplicationWords.closedDay(nil) == "Tag ✓")
        #expect(ComplicationWords.closedDay(7.5) == "Tag 7,5")
        #expect(ComplicationWords.closedDay(7.5, outOf: true) == "Tag 7,5/10")
        #expect(abs(ComplicationWords.weekProgress(7.1) - 0.71) < 0.000001)
        #expect(ComplicationWords.weekProgress(nil) == 0)
        #expect(ComplicationWords.weekProgress(.nan) == 0)
    }

    @Test func ringFollowsTheDay() {
        #expect(ComplicationWords.progress(ComplicationFixture.open) == 0.62)
        #expect(ComplicationWords.progress(ComplicationFixture.closed) == 0.75)
        #expect(ComplicationWords.progress(ComplicationFixture.newDay) == 0)
        #expect(ComplicationWords.progress(ComplicationFixture.sick) == 0)
        #expect(ComplicationWords.ringLabel(ComplicationFixture.open) == "62")
        #expect(ComplicationWords.ringLabel(ComplicationFixture.closed) == "7,5")
        #expect(ComplicationWords.ringLabel(ComplicationFixture.noPlan) == "–")
        #expect(ComplicationWords.ringLabel(ComplicationFixture.sick) == "–")
        #expect(ComplicationWords.isComplete(ComplicationFixture.done))
        #expect(!ComplicationWords.isComplete(ComplicationFixture.open))
        #expect(!ComplicationWords.isComplete(ComplicationFixture.closed))
    }

    @Test func titleAndLines() {
        #expect(ComplicationWords.title(ComplicationFixture.open) == "Heute 62 %")
        #expect(ComplicationWords.title(ComplicationFixture.closed) == "Tag 7,5/10")
        #expect(ComplicationWords.title(ComplicationFixture.newDay) == "Neuer Tag")
        #expect(ComplicationWords.title(ComplicationFixture.noPlan) == "Kein Plan")
        #expect(ComplicationWords.title(ComplicationFixture.sick) == "Heute Krank")
        #expect(ComplicationWords.line(ComplicationFixture.open) == "7 offen · 3,5 PH")
        #expect(ComplicationWords.line(ComplicationFixture.done) == "Alles erfasst · 4 PH")
        #expect(ComplicationWords.line(ComplicationFixture.sick) == "zählt nicht · 0 PH")
        #expect(ComplicationWords.line(ComplicationFixture.closed) == "Abgeschlossen · 4 PH")
        #expect(ComplicationWords.line(ComplicationFixture.newDay) == "Thalia öffnen")
    }

    @Test func nextLineNamesTheNextItem() {
        #expect(ComplicationWords.nextLine(ComplicationFixture.open) == "7 offen · Atemübung")
        var withoutItem = ComplicationFixture.open
        withoutItem.nextItem = nil
        #expect(ComplicationWords.nextLine(withoutItem) == "7 offen")
        #expect(ComplicationWords.nextLine(ComplicationFixture.done) == "Alles erfasst")
        var weekly = ComplicationFixture.done
        weekly.weeklyOpenCount = 2
        #expect(ComplicationWords.nextLine(weekly) == "Diese Woche noch 2")
        #expect(ComplicationWords.nextLine(ComplicationFixture.closed) == "Abgeschlossen")
        #expect(ComplicationWords.nextLine(ComplicationFixture.newDay) == "Thalia öffnen")
        #expect(ComplicationWords.nextLine(ComplicationFixture.noPlan) == "Plan am iPhone importieren")
        #expect(ComplicationWords.nextLine(ComplicationFixture.sick) == "zählt nicht")
    }

    @Test func inlineAndCorner() {
        #expect(ComplicationWords.inline(ComplicationFixture.open) == "62 % · 7 offen · 3,5 PH")
        #expect(ComplicationWords.inline(ComplicationFixture.closed) == "Tag 7,5 · 4 PH")
        #expect(ComplicationWords.inline(ComplicationFixture.newDay) == "Neuer Tag – Thalia öffnen")
        #expect(ComplicationWords.inline(ComplicationFixture.noPlan) == "Kein Plan · 2 PH")
        #expect(ComplicationWords.inline(ComplicationFixture.sick) == "Krank – zählt nicht · 0 PH")
        #expect(ComplicationWords.inline(ComplicationFixture.done) == "100 % · Alles erfasst · 4 PH")
        #expect(ComplicationWords.corner(ComplicationFixture.open) == "7 offen · 3,5 PH")
        #expect(ComplicationWords.corner(ComplicationFixture.closed) == "Tag 7,5")
        #expect(ComplicationWords.corner(ComplicationFixture.sick) == "Krank")
        #expect(ComplicationWords.corner(ComplicationFixture.newDay) == "Neuer Tag")
        var closedNoScore = ComplicationFixture.closed
        closedNoScore.dayScore = nil
        #expect(ComplicationWords.corner(closedNoScore) == "Tag ✓")
    }

    @Test func accessibilityReadsTheState() {
        #expect(ComplicationWords.accessibility(ComplicationFixture.open) == "Thalia, 62 % erfasst, 7 offen, 3,5 PH")
        #expect(ComplicationWords.accessibility(ComplicationFixture.closed) == "Thalia, Tag abgeschlossen, Wertung 7,5")
        #expect(ComplicationWords.accessibility(ComplicationFixture.newDay) == "Thalia, neuer Tag")
        #expect(ComplicationWords.accessibility(ComplicationFixture.sick) == "Thalia, Krank, der Tag zählt nicht, 0 PH")
    }

    @Test func nextItemsSplitTheirKey() {
        let split = ComplicationWords.splitItem("2.1 Atemübung")
        #expect(split.key == "2.1" && split.title == "Atemübung")
        let single = ComplicationWords.splitItem("4 Bildschirm aus um 22:30")
        #expect(single.key == "4" && single.title == "Bildschirm aus um 22:30")
        let plain = ComplicationWords.splitItem("Lebensmittel einkaufen")
        #expect(plain.key == nil && plain.title == "Lebensmittel einkaufen")
        let alone = ComplicationWords.splitItem("2.1")
        #expect(alone.key == nil && alone.title == "2.1")
        #expect(ComplicationWords.nextInline(ComplicationFixture.open) == "Atemübung · 7 offen")
        #expect(ComplicationWords.emptyNext(ComplicationFixture.closed) == "Tag abgeschlossen")
        #expect(ComplicationWords.emptyNext(ComplicationFixture.sick) == "Krank – zählt nicht")
        #expect(ComplicationWords.emptyNext(ComplicationFixture.newDay) == "Neuer Tag – Thalia öffnen")
        #expect(ComplicationWords.emptyNext(ComplicationFixture.noPlan) == "Kein Plan")
        #expect(ComplicationWords.nextAccessibility(ComplicationFixture.open, items: ["2.1 Atemübung"])
            == "Als Nächstes: 2.1 Atemübung, 7 offen")
        #expect(ComplicationWords.nextAccessibility(ComplicationFixture.done, items: []) == "Als Nächstes: Alles erfasst")
    }

    @Test func powerHoursAgainstTheTarget() {
        #expect(ComplicationWords.powerHoursProgress(week: 14.5, target: 29) == 0.5)
        #expect(ComplicationWords.powerHoursProgress(week: 40, target: 28) == 1)
        #expect(ComplicationWords.powerHoursProgress(week: 4, target: nil) == 0)
        #expect(ComplicationWords.powerHoursProgress(week: 4, target: 0) == 0)
        #expect(ComplicationWords.powerHoursCenter(today: 3.5, week: 14.5, target: 28) == "14,5")
        #expect(ComplicationWords.powerHoursCenter(today: 3.5, week: 14.5, target: nil) == "3,5")
        #expect(ComplicationWords.powerHoursShort(today: 3.5, week: 14.5, target: 28) == "14,5/28 PH")
        #expect(ComplicationWords.powerHoursShort(today: 4, week: 14.5, target: nil) == "4 PH heute")
        #expect(ComplicationWords.powerHoursLine(today: 3.5, week: 14.5, target: 28) == "14,5 von 28 PH · heute 3,5")
        #expect(ComplicationWords.powerHoursLine(today: 3.5, week: 14.5, target: nil) == "heute 3,5 PH · Woche 14,5")
        #expect(ComplicationWords.powerHoursInline(today: 3.5, week: 14.5, target: 28) == "14,5/28 PH · heute 3,5")
        #expect(ComplicationWords.powerHoursInline(today: 2.5, week: 9, target: nil) == "2,5 PH heute")
        #expect(ComplicationWords.powerHoursMet(week: 28, target: 28))
        #expect(!ComplicationWords.powerHoursMet(week: 14.5, target: 28))
        #expect(!ComplicationWords.powerHoursMet(week: 14.5, target: nil))
        #expect(ComplicationWords.powerHoursAccessibility(today: 3.5, week: 14.5, target: 28)
            == "Power-Hours: 14,5 von 28 diese Woche, heute 3,5")
    }

    @Test func weekWordsAndBars() {
        #expect(ComplicationWords.weekScore(7.14) == "7,1")
        #expect(ComplicationWords.weekScore(nil) == "–")
        #expect(ComplicationWords.weekInline(score: 7.1, weekLabel: "KW51") == "Woche 7,1 · KW51")
        #expect(ComplicationWords.weekInline(score: nil, weekLabel: "") == "Woche –")
        #expect(ComplicationWords.goalBarShare(8) == 0.8)
        #expect(ComplicationWords.goalBarShare(nil) == 0.08)
        #expect(ComplicationWords.goalBarShare(0) == 0.08)
        #expect(ComplicationWords.goalBarShare(12) == 1)
        #expect(ComplicationWords.weekAccessibility(score: 7.1, weekLabel: "KW51") == "Woche KW51, Wertung 7,1")
        #expect(ComplicationWords.weekAccessibility(score: nil, weekLabel: "KW51") == "Woche KW51, noch keine Wertung")
    }
}

@Suite("Complication relevance")
struct ComplicationRelevanceTests {
    @Test func todayByTimeOfDay() {
        let open = ComplicationFixture.open
        #expect(ComplicationRelevance.today(hour: 7, day: open) == 0.6)
        #expect(ComplicationRelevance.today(hour: 12, day: open) == 0.4)
        #expect(ComplicationRelevance.today(hour: 20, day: open) == 1.0)
        #expect(ComplicationRelevance.today(hour: 23, day: open) == 1.0)
        #expect(ComplicationRelevance.today(hour: 3, day: open) == 0.2)
        // A new day counts as open: in the morning it asks for Thalia.
        #expect(ComplicationRelevance.today(hour: 8, day: ComplicationFixture.newDay) == 0.6)
        // Nothing open: the base score at every hour.
        #expect(ComplicationRelevance.today(hour: 21, day: ComplicationFixture.done) == 0.2)
        #expect(ComplicationRelevance.today(hour: 8, day: ComplicationFixture.done) == 0.2)
    }

    @Test func closedExcusedOrNoPlanHardlyCount() {
        #expect(ComplicationRelevance.today(hour: 21, day: ComplicationFixture.closed) == 0.05)
        #expect(ComplicationRelevance.today(hour: 21, day: ComplicationFixture.sick) == 0.05)
        #expect(ComplicationRelevance.today(hour: 8, day: ComplicationFixture.noPlan) == 0.05)
        #expect(ComplicationRelevance.today(hour: 20, isNewDay: false, hasPlan: true, isClosed: true, isExcused: false,
                                            openCount: 4) == 0.05)
    }

    @Test func powerHoursInWorkHours() {
        // Monday (2) at 10:00 below the target; Saturday (7) and the evening the base; the target met.
        #expect(ComplicationRelevance.powerHours(hour: 10, weekday: 2, week: 10, target: 28) == 0.6)
        #expect(ComplicationRelevance.powerHours(hour: 16, weekday: 6, week: 10, target: 28) == 0.6)
        #expect(ComplicationRelevance.powerHours(hour: 17, weekday: 2, week: 10, target: 28) == 0.2)
        #expect(ComplicationRelevance.powerHours(hour: 10, weekday: 7, week: 10, target: 28) == 0.2)
        #expect(ComplicationRelevance.powerHours(hour: 10, weekday: 1, week: 10, target: 28) == 0.2)
        #expect(ComplicationRelevance.powerHours(hour: 10, weekday: 3, week: 28, target: 28) == 0.1)
        #expect(ComplicationRelevance.powerHours(hour: 10, weekday: 3, week: 4, target: nil) == 0.2)
    }

    @Test func weekOnSundayEvening() {
        #expect(ComplicationRelevance.week(hour: 18, weekday: 1) == 0.6)
        #expect(ComplicationRelevance.week(hour: 10, weekday: 1) == 0.1)
        #expect(ComplicationRelevance.week(hour: 18, weekday: 4) == 0.1)
    }

    @Test func entryTimesAheadAndMidnight() {
        let calendar = ComplicationFixture.calendar
        let early = ComplicationRelevance.entryTimes(from: ComplicationFixture.monday(5), calendar: calendar)
        let midnight: Date = ComplicationFixture.monday(0).addingTimeInterval(24 * 3600)
        #expect(early == [ComplicationFixture.monday(7), ComplicationFixture.monday(12), ComplicationFixture.monday(20), midnight])
        let late = ComplicationRelevance.entryTimes(from: ComplicationFixture.monday(10, 30), calendar: calendar)
        #expect(late == [ComplicationFixture.monday(12), ComplicationFixture.monday(20), midnight])
        // Exactly at 12:00 the next entry is 20:00.
        let noon = ComplicationRelevance.entryTimes(from: ComplicationFixture.monday(12), calendar: calendar)
        #expect(noon == [ComplicationFixture.monday(20), midnight])
        let night = ComplicationRelevance.entryTimes(from: ComplicationFixture.monday(21), calendar: calendar)
        #expect(night == [midnight])
        let work = ComplicationRelevance.entryTimes(from: ComplicationFixture.monday(6), calendar: calendar,
                                                    hours: ComplicationRelevance.powerHoursEntryHours)
        #expect(work == [ComplicationFixture.monday(8), ComplicationFixture.monday(17), midnight])
        // „Woche“: an entry at 17:00, where Sunday's review begins.
        let week = ComplicationRelevance.entryTimes(from: ComplicationFixture.monday(10), calendar: calendar,
                                                    hours: ComplicationRelevance.weekEntryHours)
        #expect(week == [ComplicationFixture.monday(17), midnight])
    }
}

@Suite("Complication links")
struct ComplicationLinkTests {
    @Test func linksRoundTrip() {
        #expect(ComplicationLink.today.string == "thalia://watch/today")
        #expect(ComplicationLink.powerHours.string == "thalia://watch/power-hours")
        for link in ComplicationLink.allCases {
            let url = link.url
            #expect(url != nil)
            if let url {
                #expect(ComplicationLink(url: url) == link)
            }
        }
    }

    @Test func otherURLsAreNotComplicationLinks() {
        let hero = URL(string: "thalia://watch")
        #expect(hero.flatMap { ComplicationLink(url: $0) } == .today)
        let week = URL(string: "THALIA://Watch/Week")
        #expect(week.flatMap { ComplicationLink(url: $0) } == .week)
        for text in ["thalia://week", "thalia://watch/goals", "https://watch/today", "thalia://today"] {
            let url = URL(string: text)
            #expect(url.flatMap { ComplicationLink(url: $0) } == nil)
        }
    }
}
