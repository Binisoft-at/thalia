import Foundation
import Testing
import BinisoftKitCore
@testable import ThaliaCore

/// v16 (TASKS-v16 §5): the reminders say how much is still open.
private enum V16 {
    static let monday = WeekKey(year: 2026, week: 51).monday
}

@Suite("v16 reminder texts")
struct V16ReminderTests {
    @Test func eveningSaysWhatIsOpen() {
        let open = ReminderText.evening(ReminderDayCount(due: 9, open: 6))
        #expect(open.title == "Tagesabschluss · noch 6 offen")
        #expect(open.body == "Fehlendes ergänzen, Belege prüfen, kurz reflektieren.")
        let done = ReminderText.evening(ReminderDayCount(due: 9, open: 0))
        #expect(done.title == "Tagesabschluss · alles erfasst" && done.body == "Nur noch abschließen und kurz reflektieren.")
        // Unknown or nothing due: the old sentence.
        for count in [nil, ReminderDayCount(due: 0, open: 0)] {
            let text = ReminderText.evening(count)
            #expect(text.title == "Tagesabschluss" && text.body == "Belege prüfen, Fehlendes ergänzen, kurz reflektieren.")
        }
    }

    @Test func morningSaysTodayAndYesterday() {
        let both = ReminderText.morning(today: ReminderDayCount(due: 12, open: 12), yesterday: ReminderDayCount(due: 9, open: 3))
        #expect(both.title == "Guten Morgen · heute 12 Punkte")
        #expect(both.body == "Von gestern sind noch 3 offen – kurz nachtragen, dann in den Tag.")
        let one = ReminderText.morning(today: ReminderDayCount(due: 1, open: 1), yesterday: ReminderDayCount(due: 9, open: 1))
        #expect(one.title == "Guten Morgen · heute 1 Punkt" && one.body.hasPrefix("Von gestern ist noch 1 offen"))
        let clean = ReminderText.morning(today: ReminderDayCount(due: 5, open: 5), yesterday: ReminderDayCount(due: 9, open: 0))
        #expect(clean.body == "Gestern ist alles erfasst – kurz schauen, was heute ansteht.")
        // No plan today, something left yesterday; nothing known at all.
        #expect(ReminderText.morning(today: nil, yesterday: ReminderDayCount(due: 4, open: 2)).body.hasPrefix("Von gestern sind noch 2 offen"))
        let unknown = ReminderText.morning(today: nil, yesterday: nil)
        #expect(unknown.title == "Guten Morgen" && unknown.body.contains("ob gestern noch offen ist"))
    }

    @Test func weeklyCountsTheDaysUpToTheReminder() {
        let days = [ReminderDayCount(due: 9, open: 0), ReminderDayCount(due: 9, open: 4), ReminderDayCount(due: 0, open: 0),
                    ReminderDayCount(due: 8, open: 10)]
        let text = ReminderText.weekly(days)
        #expect(text.title == "Wochenabschluss · noch 14 offen")
        #expect(text.body == "An 2 Tagen fehlt noch etwas – unter „Tage nachtragen“ ergänzen, dann abschließen.")
        #expect(ReminderText.weekly([ReminderDayCount(due: 3, open: 2)]).body.hasPrefix("An 1 Tag fehlt"))
        #expect(ReminderText.weekly([ReminderDayCount(due: 9, open: 0)]).title == "Wochenabschluss · alles erfasst")
        #expect(ReminderText.weekly([]).title == "Wochenabschluss")
    }

    @Test func requestsUseTheCounts() {
        var settings = ReminderSettings()
        settings.morningDays = DayMask.everyDay.rawValue
        settings.weeklyDay = Weekday.sunday.rawValue
        let monday = V16.monday
        var counts: [DayKey: ReminderDayCount] = [:]
        for (index, day) in monday.week.days.enumerated() { counts[day] = ReminderDayCount(due: 10, open: index) }
        counts[monday.adding(days: -1)] = ReminderDayCount(due: 8, open: 2)
        let evenings = settings.eveningRequests(from: monday, isClosed: { _ in false }, counts: counts)
        #expect(evenings.first?.title == "Tagesabschluss · alles erfasst")
        #expect(evenings.dropFirst().first?.title == "Tagesabschluss · noch 1 offen")
        let mornings = settings.morningRequests(from: monday, isSkipped: { _ in false }, counts: counts)
        #expect(mornings.first?.title == "Guten Morgen · heute 10 Punkte")
        #expect(mornings.first?.body == "Von gestern sind noch 2 offen – kurz nachtragen, dann in den Tag.")
        // Sunday's review of this week: 0 + 1 + … + 6 = 21 open on six days.
        let weekly = settings.weeklyRequests(from: monday, isClosed: { _ in false }, hasPlan: { _ in true }, counts: counts)
        #expect(weekly.first?.title == "Wochenabschluss · noch 21 offen")
        #expect(weekly.first?.body.hasPrefix("An 6 Tagen fehlt noch etwas") == true)
        // Without counts: the sentences of before.
        #expect(settings.eveningRequests(from: monday, isClosed: { _ in false }).first?.title == "Tagesabschluss")
    }
}

@Suite("v16 tour")
struct V16TourTests {
    @Test func tourSixteen() throws {
        #expect(ThaliaTour.version >= 16)
        for catalog in [ThaliaTour.catalog(healthShare: false), ThaliaTour.catalog(healthShare: true)] {
            #expect(catalog.problems().isEmpty)
            // Took the tour with 1.14 → "Neu in Thalia" with the two v16 cards.
            #expect(catalog.steps(newerThan: 15).filter { $0.since <= 16 }.map(\.id) == ["whats-new", "today-head", "reminder-counts", "finish"])
        }
        #expect(ThaliaTour.catalog.allSteps.filter { $0.since == 16 }.map(\.id) == ["today-head", "reminder-counts"])
        let steps = Dictionary(uniqueKeysWithValues: ThaliaTour.catalog.allSteps.map { ($0.id, $0) })
        let head = try #require(steps["today-head"])
        let reminders = try #require(steps["reminder-counts"])
        for text in [head.body, head.macBody] {
            #expect(text.contains("⋯") && text.contains("„Alle offenen …“"))
        }
        // iPhone and iPad: ⋯ turns into an arrow; the Mac's wide page spells out „Weiter“.
        #expect(head.body.contains("Pfeil →") && head.macBody.contains("„Weiter“"))
        // Only the iPhone and iPad have the button top left; the Mac lists the categories.
        #expect(head.body.contains("oben links") && !head.macBody.contains("oben links"))
        #expect(reminders.body.contains("„Tagesabschluss · noch 3 offen“") && reminders.body.contains("„alles erfasst“"))
        // The tour's example is what the evening reminder really says.
        #expect(reminders.body.contains("„\(ReminderText.evening(ReminderDayCount(due: 9, open: 3)).title)“"))
        for step in [head, reminders] {
            for text in [step.body, step.macBody] { #expect(!text.contains(" du ") && !text.contains("deine") && !text.contains("Du "), "\(step.id)") }
        }
        let ids = ThaliaTour.catalog.allSteps.map(\.id)
        #expect(ids.firstIndex(of: "today-head") == (ids.firstIndex(of: "mark") ?? 0) + 1)
        #expect(ids.firstIndex(of: "reminder-counts") == (ids.firstIndex(of: "close") ?? 0) + 1)
    }
}
