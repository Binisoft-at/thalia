import Foundation
import Testing
@testable import ThaliaCore

/// Kv11: the daily reading rows name the books being read – several at once.
@Suite("v18 Kv11 books of a day")
struct BookDayTests {
    private static func day(_ d: Int) -> DayKey { DayKey(year: 2026, month: 12, day: d) }

    private let books: [ListItem] = [
        ListItem(id: "a", title: "Klarer Kopf", total: 320, position: 1),
        ListItem(id: "b", title: "Lange Wege", total: 200, position: 2),
        ListItem(id: "c", title: "Stille Räume", total: 150, startAt: 40, position: 3),
        ListItem(id: "d", title: "Alte Karten", total: 100, finishedOn: BookDayTests.day(3), position: 4),
        ListItem(id: "e", title: "Halbe Sachen", abandoned: true, position: 5),
        ListItem(id: "f", title: "Später einmal", total: 300, position: 6),
        ListItem(id: "g", kind: "podcast", title: "Kurze Gespräche", position: 7),
    ]

    private let readings: [ListProgress] = [
        ListProgress(id: "p1", day: BookDayTests.day(1), itemID: "a", reached: 100),
        ListProgress(id: "p2", day: BookDayTests.day(10), itemID: "a", reached: 120),
        ListProgress(id: "p3", day: BookDayTests.day(5), itemID: "b", reached: 30),
        ListProgress(id: "p4", day: BookDayTests.day(10), itemID: "b", reached: 60),
        ListProgress(id: "p5", day: BookDayTests.day(2), itemID: "d", reached: 90),
        ListProgress(id: "p6", day: BookDayTests.day(4), itemID: "e", reached: 10),
        ListProgress(id: "p7", day: BookDayTests.day(10), itemID: "g", reached: 30),
    ]

    @Test func severalBooksReadTheSameDayMostFirst() {
        let rows = ListMath.dayBooks(items: books, progress: readings, kind: "buch", day: Self.day(10), limit: 0)
        #expect(rows.map(\.id) == ["b", "a", "c"])
        #expect(rows[0].amountText == "+30")
        #expect(rows[1].amountText == "+20")
        #expect(rows[1].progressText == "S. 120 von 320 · 38 %")
        // "Schon gelesen bis Seite 40": running without a reading, nothing read that day.
        #expect(rows[2].amountText == nil)
        #expect(rows[2].progressText == "S. 40 von 150 · 27 %")
    }

    @Test func runningBooksShowOnDaysWithoutReading() {
        let rows = ListMath.dayBooks(items: books, progress: readings, kind: "buch", day: Self.day(7), limit: 0)
        // b was read last (5th), then a (1st), then c with only a start page; d finished on the 3rd, e abandoned,
        // f never started.
        #expect(rows.map(\.id) == ["b", "a", "c"])
        #expect(rows.allSatisfy { $0.amount == 0 })
        #expect(rows[1].reached == 100)
    }

    @Test func finishedThatDayAndEarlierDays() {
        let third = ListMath.dayBooks(items: books, progress: readings, kind: "buch", day: Self.day(3), limit: 0)
        #expect(third.first { $0.id == "d" }?.progressText == "100 Seiten · fertig")
        // Before "b" was started (5th) it isn't there; "e" read on the 4th shows that day despite being abandoned.
        #expect(!third.contains { $0.id == "b" })
        let fourth = ListMath.dayBooks(items: books, progress: readings, kind: "buch", day: Self.day(4), limit: 0)
        #expect(fourth.first?.id == "e")
        #expect(!fourth.contains { $0.id == "d" })
    }

    @Test func kindLimitAndSpokenText() {
        let all = ListMath.dayBooks(items: books, progress: readings, day: Self.day(10), limit: 0)
        #expect(all.contains { $0.id == "g" })
        #expect(all.first { $0.id == "g" }?.progressText == "30 Minuten")
        let two = ListMath.dayBooks(items: books, progress: readings, kind: "buch", day: Self.day(10), limit: 2)
        #expect(two.map(\.id) == ["b", "a"])
        #expect(two[1].spoken(isToday: true) == "Klarer Kopf, Seite 120 von 320 · 38 %, heute 20 Seiten gelesen")
    }
}

@Suite("v18 Kv11 reading items")
struct ReadingRowKindTests {
    @Test func linkedAndTitled() {
        #expect(ListMath.readingRowKind(title: "Täglich 20 Minuten", linkedKind: "buch") == "buch")
        #expect(ListMath.readingRowKind(title: "Lesen 30 Min", linkedKind: nil) == "")
        #expect(ListMath.readingRowKind(title: "Ein Buch weiterlesen", linkedKind: nil) == "")
        #expect(ListMath.readingRowKind(title: "Hörbuch beim Gehen", linkedKind: nil) == "")
        #expect(ListMath.readingRowKind(title: "Buchhaltung ablegen", linkedKind: nil) == nil)
        #expect(ListMath.readingRowKind(title: "Vorlesen üben", linkedKind: nil) == nil)
        #expect(ListMath.readingRowKind(title: "Laufen", linkedKind: "") == nil)
    }
}
