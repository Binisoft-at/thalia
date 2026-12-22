import Foundation
import Testing
@testable import ThaliaCore

/// v18 (WP21): the widgets' details file (`today-details-v1.json`), the day strip Mo–So and the Smart Stack relevance.
private enum WidgetDetailsFixture {
    static let week = WeekKey(year: 2026, week: 51)
    /// Thursday, 17 December 2026.
    static let thursday = week.monday.adding(days: 3)

    /// Mo closed 7.5, Di sick, Mi open (3 blank), Do today 40 %, Fr–So to come.
    static var details: TodayDetails {
        var details = TodayDetails()
        details.version = TodayDetails.currentVersion
        details.dayKey = thursday.string
        let days: [DayKey] = week.days
        details.days = [
            TodayDetails.DayLine(day: days[0].string, fill: 1, score: 7.5, isClosed: true, isExcused: false, open: nil),
            TodayDetails.DayLine(day: days[1].string, fill: nil, score: nil, isClosed: false, isExcused: true, open: nil),
            TodayDetails.DayLine(day: days[2].string, fill: 0.6, score: nil, isClosed: false, isExcused: false, open: 3),
            TodayDetails.DayLine(day: days[3].string, fill: 0.4, score: nil, isClosed: false, isExcused: false, open: 6),
            TodayDetails.DayLine(day: days[4].string, isClosed: false, isExcused: false),
            TodayDetails.DayLine(day: days[5].string, isClosed: false, isExcused: false),
            TodayDetails.DayLine(day: days[6].string, isClosed: false, isExcused: false),
        ]
        details.categories = [
            TodayDetails.CategoryLine(key: "2.1", title: "Morgenroutine", open: 2, total: 4, goalKey: "2"),
            TodayDetails.CategoryLine(key: "5.1", title: "Bewegung", open: 0, total: 1, goalKey: "5"),
        ]
        details.measures = [TodayDetails.MeasureDetail(code: "M-01", title: "Wasser", amount: 1.5, unit: "l", step: 0.25)]
        details.workCombos = [TodayDetails.WorkComboLine(categoryKey: "3.2", task: "Website", powerHours: 1)]
        details.lastAction = "2.1 Atemübung ✓"
        details.nextWeekHasPlan = false
        details.reminderMinutes = 21 * 60 + 45
        return details
    }

    static func decode(_ json: String) throws -> TodayDetails {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TodayDetails.self, from: Data(json.utf8))
    }

    /// Encoded like `SnapshotFile` writes it.
    static func encode(_ details: TodayDetails) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(details)
    }
}

@Suite("Widget details file (v18 WP21)")
struct WidgetDetailsFileTests {
    @Test func emptyFileDecodesToNothing() throws {
        let details = try WidgetDetailsFixture.decode("{}")
        #expect(details.version == nil)
        #expect(details.dayKey == nil)
        #expect(details.days == nil)
        #expect(details.categories == nil)
        #expect(details.measures == nil)
        #expect(details.workCombos == nil)
        #expect(details.lastAction == nil)
        #expect(details.nextWeekHasPlan == nil)
        #expect(details.reminderMinutes == nil)
        #expect(details == TodayDetails())
    }

    @Test func roundTripKeepsEverything() throws {
        let original: TodayDetails = WidgetDetailsFixture.details
        let data: Data = try WidgetDetailsFixture.encode(original)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let back: TodayDetails = try decoder.decode(TodayDetails.self, from: data)
        #expect(back == original)
        #expect(back.days?.count == 7)
        #expect(back.categories?.first?.title == "Morgenroutine")
        #expect(back.measures?.first?.step == 0.25)
        #expect(back.workCombos?.first?.task == "Website")
    }

    @Test func unknownKeysAndPartialLinesStillRead() throws {
        let json = """
        {"version": 2, "future": [1, 2], "days": [{"day": "2026-12-14", "later": true}], "reminderMinutes": 1305}
        """
        let details = try WidgetDetailsFixture.decode(json)
        #expect(details.version == 2)
        #expect(details.days?.first?.day == "2026-12-14")
        #expect(details.days?.first?.isClosed == nil)
        #expect(details.reminderMinutes == 1305)
    }

    @Test func fileNameIsItsOwn() {
        #expect(TodayDetails.fileName == "today-details-v1.json")
        #expect(TodayDetails.fileName != TodaySummary.fileName)
    }
}

@Suite("Widget day strip (v18 WP21)")
struct WidgetDetailsStripTests {
    @Test func stripShowsEachDayAsItStands() {
        let details: TodayDetails = WidgetDetailsFixture.details
        let strip: [TodayDetails.StripDay] = details.strip(today: WidgetDetailsFixture.thursday)
        #expect(strip.count == 7)
        #expect(strip.map(\.label) == ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"])
        #expect(strip.map(\.state) == [.closed, .excused, .missed, .today, .upcoming, .upcoming, .upcoming])
        #expect(strip.filter(\.isToday).map(\.label) == ["Do"])
        #expect(abs(strip[0].fraction - 0.75) < 1e-9)
        #expect(abs(strip[3].fraction - 0.4) < 1e-9)
        #expect(strip[2].open == 3)
        #expect(strip[0].spoken == "Montag, abgeschlossen, Wertung 7,5")
        #expect(strip[1].spoken == "Dienstag, zählt nicht")
        #expect(strip[2].spoken == "Mittwoch, noch 3 offen")
        #expect(strip[3].spoken == "Donnerstag, heute, 40 Prozent erfasst")
        #expect(strip[4].spoken == "Freitag, kommt noch")
    }

    @Test func pastDayWithNothingOpenIsFilled() {
        var details: TodayDetails = WidgetDetailsFixture.details
        details.days?[2].open = 0
        let day: TodayDetails.StripDay = details.stripDay(WidgetDetailsFixture.week.monday.adding(days: 2),
                                                          today: WidgetDetailsFixture.thursday)
        #expect(day.state == .filled)
        #expect(day.fraction == 1)
    }

    @Test func otherWeekIsUnknown() {
        let details: TodayDetails = WidgetDetailsFixture.details
        let nextMonday: DayKey = WidgetDetailsFixture.week.adding(weeks: 1).monday
        #expect(details.hasDays(in: WidgetDetailsFixture.week))
        #expect(!details.hasDays(in: nextMonday.week))
        #expect(!TodayDetails().hasDays(in: WidgetDetailsFixture.week))
        let strip: [TodayDetails.StripDay] = details.strip(today: nextMonday)
        #expect(strip.allSatisfy { $0.state == .unknown })
        #expect(strip.first?.isToday == true)
        #expect(strip.first?.spoken == "Montag, heute")
    }

    @Test func catchUpCountsPastOpenDays() {
        let details: TodayDetails = WidgetDetailsFixture.details
        #expect(details.catchUpCount(today: WidgetDetailsFixture.thursday) == 1)
        #expect(details.catchUpText(today: WidgetDetailsFixture.thursday) == "1 Tag nachtragen")
        // On Sunday, Thursday (6 open) is past too.
        let sunday: DayKey = WidgetDetailsFixture.week.sunday
        #expect(details.catchUpCount(today: sunday) == 2)
        #expect(details.catchUpText(today: sunday) == "2 Tage nachtragen")
        // Monday: nothing before it.
        #expect(details.catchUpText(today: WidgetDetailsFixture.week.monday) == nil)
    }

    @Test func closedTodayShowsItsRing() {
        var details: TodayDetails = WidgetDetailsFixture.details
        details.days?[3].isClosed = true
        details.days?[3].score = 8
        let today: TodayDetails.StripDay = details.stripDay(WidgetDetailsFixture.thursday, today: WidgetDetailsFixture.thursday)
        #expect(today.state == .closed)
        #expect(today.isToday)
        #expect(abs(today.fraction - 0.8) < 1e-9)
    }

    @Test func sampleCoversTheWholeWeek() {
        let today: DayKey = WidgetDetailsFixture.thursday
        let sample: TodayDetails = TodayDetails.sample(today: today)
        #expect(sample.days?.count == 7)
        #expect(sample.dayKey == today.string)
        let strip: [TodayDetails.StripDay] = sample.strip(today: today)
        #expect(strip.map(\.state) == [.closed, .closed, .missed, .today, .upcoming, .upcoming, .upcoming])
        #expect(sample.catchUpText(today: today) == "1 Tag nachtragen")
    }
}

@Suite("Smart Stack relevance (v18 WP21)")
struct WidgetDetailsRelevanceTests {
    @Test func eveningWithOpenPointsComesFirst() {
        // Reminder 21:45: the evening begins at 20:15.
        #expect(SmartStackRelevance.eveningStart(eveningMinutes: 21 * 60 + 45) == 20 * 60 + 15)
        #expect(SmartStackRelevance.score(minutesNow: 20 * 60 + 15, isClosed: false, openCount: 4, eveningMinutes: 1305) == 1.0)
        #expect(SmartStackRelevance.score(minutesNow: 20 * 60, isClosed: false, openCount: 4, eveningMinutes: 1305) == 0.2)
        // Everything filled in, not closed yet.
        #expect(SmartStackRelevance.score(minutesNow: 21 * 60, isClosed: false, openCount: 0, eveningMinutes: 1305) == 0.8)
    }

    @Test func withoutReminderTheEveningStartsAtEight() {
        #expect(SmartStackRelevance.eveningStart(eveningMinutes: nil) == 20 * 60)
        #expect(SmartStackRelevance.score(minutesNow: 20 * 60, isClosed: false, openCount: 1, eveningMinutes: nil) == 1.0)
        #expect(SmartStackRelevance.score(minutesNow: 19 * 60 + 59, isClosed: false, openCount: 1, eveningMinutes: nil) == 0.2)
        // A reminder that is no evening reminder (00:30, 08:00) falls back to 20:00.
        #expect(SmartStackRelevance.eveningStart(eveningMinutes: 30) == 20 * 60)
        #expect(SmartStackRelevance.eveningStart(eveningMinutes: 8 * 60) == 20 * 60)
        #expect(SmartStackRelevance.eveningStart(eveningMinutes: 24 * 60) == 20 * 60)
    }

    @Test func dayTimes() {
        #expect(SmartStackRelevance.score(minutesNow: 6 * 60, isClosed: false, openCount: 5, eveningMinutes: nil) == 0.6)
        #expect(SmartStackRelevance.score(minutesNow: 9 * 60 + 59, isClosed: false, openCount: 5, eveningMinutes: nil) == 0.6)
        #expect(SmartStackRelevance.score(minutesNow: 10 * 60, isClosed: false, openCount: 5, eveningMinutes: nil) == 0.4)
        #expect(SmartStackRelevance.score(minutesNow: 13 * 60 + 59, isClosed: false, openCount: 5, eveningMinutes: nil) == 0.4)
        #expect(SmartStackRelevance.score(minutesNow: 15 * 60, isClosed: false, openCount: 5, eveningMinutes: nil) == 0.2)
        #expect(SmartStackRelevance.score(minutesNow: 3 * 60, isClosed: false, openCount: 5, eveningMinutes: nil) == 0.2)
    }

    @Test func closedDayStaysBack() {
        for minutes in [7 * 60, 12 * 60, 16 * 60, 22 * 60] {
            #expect(SmartStackRelevance.score(minutesNow: minutes, isClosed: true, openCount: 3, eveningMinutes: 1305) == 0.05)
        }
    }

    @Test func changeMinutesAreSortedAndUnique() {
        #expect(SmartStackRelevance.changeMinutes(eveningMinutes: 1305) == [360, 600, 840, 1215])
        #expect(SmartStackRelevance.changeMinutes(eveningMinutes: nil) == [360, 600, 840, 1200])
        // A reminder at 15:30 begins the evening at 14:00 – the same minute as the end of midday.
        #expect(SmartStackRelevance.changeMinutes(eveningMinutes: 15 * 60 + 30) == [360, 600, 840])
    }
}
