import Testing
@testable import ThaliaCore

/// v18 (perf): `EntryIndex` groups once and answers like the scans it replaces – same buckets, same order, empty for a
/// missing key – and the indexed `Measures.dayValue` / `weekValue` give the same values as the plain ones.
struct EntryIndexTests {
    private let week = WeekKey(year: 2026, week: 45)

    private func entryIndexEntry(_ code: String, _ day: DayKey, _ value: Double?, order: Double) -> EntryRecord {
        EntryRecord(code: code, day: day, value: value, order: order)
    }

    private func entryIndexBlock(_ id: String, _ day: DayKey, _ category: String, _ hours: Double) -> WorkRecord {
        WorkRecord(id: id, day: day, categoryKey: category, task: "Beispiel", powerHours: hours)
    }

    @Test func groupsIntoBuckets() {
        let words: [String] = ["Apfel", "Birne", "Avocado", "Banane", "Kirsche"]
        let index = EntryIndex(words) { String($0.prefix(1)) }
        #expect(index["A"] == ["Apfel", "Avocado"])
        #expect(index["B"] == ["Birne", "Banane"])
        #expect(index["K"] == ["Kirsche"])
        #expect(index.count == 5)
        #expect(index.keys == ["A", "B", "K"])
        #expect(!index.isEmpty)
    }

    @Test func keepsInputOrderInEachBucket() {
        let numbers: [Int] = [9, 2, 7, 4, 5, 6, 3, 8, 1]
        let index = EntryIndex(numbers) { $0 % 3 }
        for key in 0..<3 {
            #expect(index[key] == numbers.filter { $0 % 3 == key })
        }
        #expect(index.first(1) == 7)
        #expect(index.first(2) == 2)
        #expect(index.first(0) == numbers.first { $0 % 3 == 0 })
    }

    @Test func missingKeyIsEmpty() {
        let index = EntryIndex(["eins", "zwei"]) { $0.count }
        #expect(index[7].isEmpty)
        #expect(index.first(7) == nil)
        #expect(!index.contains(7))
        #expect(index.contains(4))
        let empty = EntryIndex([String]()) { $0 }
        #expect(empty.isEmpty)
        #expect(empty["x"].isEmpty)
        #expect(empty.keys.isEmpty)
    }

    @Test func indexedDayAndWeekValuesMatch() {
        let days: [DayKey] = week.days
        let entries: [EntryRecord] = [
            entryIndexEntry("wasser", days[0], 500, order: 3),
            entryIndexEntry("wasser", days[0], 250, order: 1),
            entryIndexEntry("gewicht", days[0], 80.4, order: 2),
            entryIndexEntry("gewicht", days[0], 80.1, order: 5),
            entryIndexEntry("wasser", days[2], 750, order: 4),
            entryIndexEntry("gewicht", days[3], 79.9, order: 1),
            entryIndexEntry("lernen", days[1], 0.5, order: 1),
            entryIndexEntry("wasser", days[6], nil, order: 9),
        ]
        let work: [WorkRecord] = [
            entryIndexBlock("a", days[1], "3.2", 1),
            entryIndexBlock("b", days[1], "3.3", 2),
            entryIndexBlock("c", days[4], "3.2", 0.5),
            entryIndexBlock("d", days[1], "3.2", 0.25),
        ]
        let measures: [MeasureRecord] = [
            MeasureRecord(week: week, code: "wasser", title: "Wasser", unit: "ml", aggregation: .sum),
            MeasureRecord(week: week, code: "gewicht", title: "Gewicht", unit: "kg", aggregation: .last),
            MeasureRecord(week: week, code: "lernen", title: "Lernen", unit: "PH", source: .work(category: "3.2"), aggregation: .sum),
            MeasureRecord(week: week, code: "fehlt", title: "Ohne Werte", unit: "Stk.", aggregation: .sum),
        ]
        let byCodeAndDay = EntryIndex(entries) { CodeDay(code: $0.code, day: $0.day) }
        let byCode = EntryIndex(entries) { $0.code }
        let byDay = EntryIndex(work) { $0.day }
        for measure in measures {
            for day in days {
                let plain: Double? = Measures.dayValue(measure, on: day, entries: entries, work: work)
                let indexed: Double? = Measures.dayValue(measure, on: day, entries: byCodeAndDay, work: byDay)
                #expect(plain == indexed, "\(measure.code) \(day.string)")
            }
            let plainWeek: Double? = Measures.weekValue(measure, days: days, entries: entries, work: work)
            let indexedWeek: Double? = Measures.weekValue(measure, days: days, entries: byCode, work: work)
            #expect(plainWeek == indexedWeek, "\(measure.code)")
        }
        // The values themselves: the sum of a day, the latest weight by order, work from the category's blocks only.
        #expect(Measures.dayValue(measures[0], on: days[0], entries: byCodeAndDay, work: byDay) == 750)
        #expect(Measures.dayValue(measures[1], on: days[0], entries: byCodeAndDay, work: byDay) == 80.1)
        #expect(Measures.dayValue(measures[3], on: days[0], entries: byCodeAndDay, work: byDay) == nil)
        let worked: Double = Measures.dayValue(measures[2], on: days[1], entries: byCodeAndDay, work: byDay) ?? 0
        #expect(abs(worked - 1.75) < 1e-9)
    }
}
