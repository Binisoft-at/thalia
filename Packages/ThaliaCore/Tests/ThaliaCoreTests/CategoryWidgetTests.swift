import Foundation
import Testing
@testable import ThaliaCore

/// v18 (WP31): the „Bereich“ widget – a category's items in the details file, the 8-item cap, the card it shows and the
/// optimistic ✓.
private enum CategoryWidgetFixture {
    static let week = WeekKey(year: 2026, week: 51)
    /// Thursday, 17 December 2026.
    static let thursday = week.monday.adding(days: 3)

    static func item(_ number: Int, open: Bool, secondary: Bool = false) -> TodayDetails.ItemLine {
        let code: String = number < 10 ? "2.1-0\(number)" : "2.1-\(number)"
        return TodayDetails.ItemLine(id: week.string + "|" + code, title: "Punkt \(number)", isOpen: open,
                                     isSecondary: secondary ? true : nil)
    }

    /// Thursday, open: „Morgenroutine“ 2 of 4 done with a „Nebensache“ open, „Bewegung“ all done.
    static var details: TodayDetails {
        var details = TodayDetails()
        details.version = TodayDetails.currentVersion
        details.dayKey = thursday.string
        details.days = week.days.map { day in
            TodayDetails.DayLine(day: day.string, isClosed: false, isExcused: false)
        }
        details.categories = [
            TodayDetails.CategoryLine(key: "2.1", title: "Morgenroutine", open: 2, total: 4, goalKey: "2", items: [
                item(1, open: false),
                item(2, open: true, secondary: true),
                item(3, open: true),
                item(4, open: false),
                item(5, open: true),
            ]),
            TodayDetails.CategoryLine(key: "5.1", title: "Bewegung", open: 0, total: 1, goalKey: "5", items: [
                TodayDetails.ItemLine(id: week.string + "|5.1-01", title: "Spaziergang", isOpen: false),
            ]),
        ]
        return details
    }

    static func decode(_ json: String) throws -> TodayDetails {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TodayDetails.self, from: Data(json.utf8))
    }

    /// Encoded like `SnapshotFile` writes it.
    static func roundTrip(_ details: TodayDetails) throws -> TodayDetails {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data: Data = try encoder.encode(details)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TodayDetails.self, from: data)
    }
}

@Suite("Bereich widget: details file (v18 WP31)")
struct CategoryWidgetFileTests {
    @Test func olderFileWithoutItemsStillReads() throws {
        let json = """
        {"version": 1, "dayKey": "2026-12-17",
         "categories": [{"key": "2.1", "title": "Morgenroutine", "open": 2, "total": 4, "goalKey": "2"}]}
        """
        let details: TodayDetails = try CategoryWidgetFixture.decode(json)
        let line: TodayDetails.CategoryLine? = details.categories?.first
        #expect(line?.key == "2.1")
        #expect(line?.open == 2)
        #expect(line?.items == nil)
        #expect(line?.openItems.isEmpty == true)
        #expect(line?.doneCount == 2)
    }

    @Test func roundTripKeepsTheItems() throws {
        let original: TodayDetails = CategoryWidgetFixture.details
        let back: TodayDetails = try CategoryWidgetFixture.roundTrip(original)
        #expect(back == original)
        let items: [TodayDetails.ItemLine] = back.categories?.first?.items ?? []
        #expect(items.count == 5)
        #expect(items[1].isSecondary == true)
        #expect(items[2].isSecondary == nil)
        #expect(items[2].id == "2026-W51|2.1-03")
    }

    @Test func itemWithoutSecondaryFlagReads() throws {
        let json = """
        {"dayKey": "2026-12-17", "categories": [{"key": "2.1",
         "items": [{"id": "2026-W51|2.1-01", "title": "Atemübung", "isOpen": true, "later": 1}]}]}
        """
        let details: TodayDetails = try CategoryWidgetFixture.decode(json)
        let item: TodayDetails.ItemLine? = details.categories?.first?.items?.first
        #expect(item?.title == "Atemübung")
        #expect(item?.isOpen == true)
        #expect(item?.isSecondary == nil)
        #expect(item?.isRequired == true)
    }

    @Test func currentVersionStaysOne() {
        // A new optional field: older widgets still read the file, so the version stays.
        #expect(TodayDetails.currentVersion == 1)
        #expect(TodayDetails.fileName == "today-details-v1.json")
    }
}

@Suite("Bereich widget: at most 8 items (v18 WP31)")
struct CategoryWidgetCapTests {
    @Test func shortListStaysAsItIs() {
        let items: [TodayDetails.ItemLine] = (1...5).map { CategoryWidgetFixture.item($0, open: $0 % 2 == 0) }
        #expect(TodayDetails.CategoryLine.cappedItems(items) == items)
        #expect(TodayDetails.CategoryLine.itemLimit == 8)
    }

    @Test func openItemsAreKeptInPlanOrder() {
        // 12 items: 1–6 done, 7–10 open, 11 an open „Nebensache“, 12 done.
        var items: [TodayDetails.ItemLine] = []
        for number in 1...12 {
            let open: Bool = number >= 7 && number <= 11
            items.append(CategoryWidgetFixture.item(number, open: open, secondary: number == 11))
        }
        let capped: [TodayDetails.ItemLine] = TodayDetails.CategoryLine.cappedItems(items)
        #expect(capped.count == 8)
        // The five open ones stay, the first three done ones fill up – all in plan order.
        #expect(capped.map(\.title) == ["Punkt 1", "Punkt 2", "Punkt 3", "Punkt 7", "Punkt 8", "Punkt 9", "Punkt 10", "Punkt 11"])
    }

    @Test func requiredOpenItemsComeBeforeSecondaryOnes() {
        var items: [TodayDetails.ItemLine] = []
        for number in 1...4 {
            items.append(CategoryWidgetFixture.item(number, open: true, secondary: true))
        }
        for number in 5...7 {
            items.append(CategoryWidgetFixture.item(number, open: true))
        }
        let capped: [TodayDetails.ItemLine] = TodayDetails.CategoryLine.cappedItems(items, limit: 5)
        #expect(capped.map(\.title) == ["Punkt 1", "Punkt 2", "Punkt 5", "Punkt 6", "Punkt 7"])
        #expect(TodayDetails.CategoryLine.cappedItems(items, limit: 0).isEmpty)
    }
}

@Suite("Bereich widget: the card (v18 WP31)")
struct CategoryWidgetCardTests {
    @Test func openItemsRequiredFirst() {
        let line: TodayDetails.CategoryLine? = CategoryWidgetFixture.details.categories?.first
        #expect(line?.openItems.map(\.title) == ["Punkt 3", "Punkt 5", "Punkt 2"])
        #expect(line?.label == "2.1 Morgenroutine")
    }

    @Test func chosenCategory() {
        let card: TodayDetails.CategoryCard = CategoryWidgetFixture.details.categoryCard(key: "2.1",
                                                                                            today: CategoryWidgetFixture.thursday)
        #expect(card.state == .open)
        #expect(card.key == "2.1")
        #expect(card.goalKey == "2")
        #expect(card.done == 2)
        #expect(card.total == 4)
        #expect(card.ringText == "2/4")
        #expect(abs(card.fraction - 0.5) < 1e-9)
        // Like the ring: the two required items still open; the open „Nebensache“ is a row, not a count.
        #expect(card.openCount == 2)
        #expect(card.statusText == "Noch 2 offen")
        #expect(card.items.count == 3)
        #expect(card.items.last?.isRequired == false)
        #expect(card.canTick)
        #expect(card.dayKey == "2026-12-17")
        #expect(card.spoken == "2.1 Morgenroutine, 2 von 4 erledigt, Noch 2 offen")
    }

    @Test func onlyASecondaryItemOpenIsAllDone() {
        var details: TodayDetails = CategoryWidgetFixture.details
        details.categories?[0].items = [
            CategoryWidgetFixture.item(1, open: false),
            CategoryWidgetFixture.item(2, open: true, secondary: true),
        ]
        details.categories?[0].open = 0
        let card: TodayDetails.CategoryCard = details.categoryCard(key: "2.1", today: CategoryWidgetFixture.thursday)
        #expect(card.state == .allDone)
        #expect(card.fraction == 1)
        #expect(card.items.isEmpty)
        // Without a choice it goes on to a category with a required item open.
        details.categories?.append(TodayDetails.CategoryLine(key: "6.1", title: "Lesen", open: 1, total: 1, goalKey: "6"))
        #expect(details.categoryCard(key: nil, today: CategoryWidgetFixture.thursday).key == "6.1")
    }

    @Test func withoutChoiceTheFirstWithSomethingOpen() {
        var details: TodayDetails = CategoryWidgetFixture.details
        details.categories?.reverse()
        let card: TodayDetails.CategoryCard = details.categoryCard(key: nil, today: CategoryWidgetFixture.thursday)
        #expect(card.key == "2.1")
        let blank: TodayDetails.CategoryCard = details.categoryCard(key: "  ", today: CategoryWidgetFixture.thursday)
        #expect(blank.key == "2.1")
    }

    @Test func allDoneFillsTheRing() {
        let card: TodayDetails.CategoryCard = CategoryWidgetFixture.details.categoryCard(key: "5.1",
                                                                                            today: CategoryWidgetFixture.thursday)
        #expect(card.state == .allDone)
        #expect(card.statusText == "Alles erledigt")
        #expect(card.fraction == 1)
        #expect(card.items.isEmpty)
        #expect(!card.canTick)
    }

    @Test func otherStates() {
        let today: DayKey = CategoryWidgetFixture.thursday
        let details: TodayDetails = CategoryWidgetFixture.details
        // Chosen, but nothing due today: the title the configuration remembers.
        let notDue: TodayDetails.CategoryCard = details.categoryCard(key: "9.1", fallbackTitle: "Lesen", today: today)
        #expect(notDue.state == .notDue)
        #expect(notDue.label == "9.1 Lesen")
        #expect(notDue.statusText == "Heute nichts fällig")
        // A file of yesterday: a new day, nothing to tick.
        let newDay: TodayDetails.CategoryCard = details.categoryCard(key: "2.1", today: today.adding(days: 1))
        #expect(newDay.state == .newDay)
        #expect(!newDay.canTick)
        #expect(TodayDetails().categoryCard(key: nil, today: today).state == .newDay)
        // Closed today: the counts stay, no ✓.
        var closed: TodayDetails = details
        closed.days?[3].isClosed = true
        let closedCard: TodayDetails.CategoryCard = closed.categoryCard(key: "2.1", today: today)
        #expect(closedCard.state == .closed)
        #expect(!closedCard.canTick)
        #expect(closedCard.items.isEmpty)
        // Sick or holiday: nothing is due.
        var excused: TodayDetails = details
        excused.days?[3].isExcused = true
        excused.categories = []
        #expect(excused.categoryCard(key: "2.1", today: today).state == .excused)
        // No plan this week.
        var empty = TodayDetails()
        empty.dayKey = today.string
        #expect(empty.categoryCard(key: nil, today: today).state == .noPlan)
    }
}

@Suite("Bereich widget: ✓ shows at once (v18 WP31)")
struct CategoryWidgetTickTests {
    @Test func tickedItemLeavesTheOpenList() {
        let details: TodayDetails = CategoryWidgetFixture.details
        let mark = WidgetMarkAction(itemKey: "2026-W51|2.1-03", dayKey: "2026-12-17")
        let ticked: TodayDetails = details.markingDone([mark])
        let line: TodayDetails.CategoryLine? = ticked.categories?.first
        #expect(line?.open == 1)
        #expect(line?.openItems.map(\.title) == ["Punkt 5", "Punkt 2"])
        #expect(line?.doneCount == 3)
    }

    @Test func secondaryTickKeepsTheCount() {
        let details: TodayDetails = CategoryWidgetFixture.details
        let mark = WidgetMarkAction(itemKey: "2026-W51|2.1-02", dayKey: "2026-12-17")
        let line: TodayDetails.CategoryLine? = details.markingDone([mark]).categories?.first
        #expect(line?.open == 2)
        #expect(line?.openItems.map(\.title) == ["Punkt 3", "Punkt 5"])
    }

    @Test func otherDaysAndUnknownKeysChangeNothing() {
        let details: TodayDetails = CategoryWidgetFixture.details
        let yesterday = WidgetMarkAction(itemKey: "2026-W51|2.1-03", dayKey: "2026-12-16")
        let unknown = WidgetMarkAction(itemKey: "2026-W51|7.7-01", dayKey: "2026-12-17")
        let done = WidgetMarkAction(itemKey: "2026-W51|2.1-01", dayKey: "2026-12-17")
        #expect(details.markingDone([yesterday, unknown, done]) == details)
        #expect(details.markingDone([]) == details)
    }

    @Test func lastOpenItemMakesItAllDone() {
        var details: TodayDetails = CategoryWidgetFixture.details
        details.categories?[0].items = [CategoryWidgetFixture.item(1, open: false), CategoryWidgetFixture.item(3, open: true)]
        details.categories?[0].open = 1
        let mark = WidgetMarkAction(itemKey: "2026-W51|2.1-03", dayKey: "2026-12-17")
        let card: TodayDetails.CategoryCard = details.markingDone([mark]).categoryCard(key: "2.1",
                                                                                        today: CategoryWidgetFixture.thursday)
        #expect(card.state == .allDone)
        #expect(card.done == 4)
    }

    @Test func sampleHasOpenAndDoneCategories() {
        let today: DayKey = CategoryWidgetFixture.thursday
        let sample: TodayDetails = TodayDetails.categorySample(today: today)
        let open: TodayDetails.CategoryCard = sample.categoryCard(key: nil, today: today)
        #expect(open.state == .open)
        #expect(open.key == "2.1")
        #expect(open.items.count == 5)
        #expect(sample.categoryCard(key: "5.1", today: today).state == .allDone)
    }
}
