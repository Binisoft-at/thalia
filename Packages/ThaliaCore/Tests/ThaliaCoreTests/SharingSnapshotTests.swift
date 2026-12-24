import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 3: the shared week – the scope filters (item names, notes, measures, PH totals, a goal selection), the mark
// codes per day, the same scoring and measure rules as the week report, Apple Health never with numbers, the JSON round
// trip with unknown fields, the size limit. Neutral sample data only.

/// A week to share: three goals, four categories, a Health measure, a weekly and a daily measure, work blocks, notes.
enum ShrFixture {
    static let week = WeekKey(year: 2026, week: 52)
    static let now = Date(timeIntervalSince1970: 1_798_200_000)
    static func day(_ weekday: Weekday) -> DayKey { week.day(weekday) }

    static let goals = [GoalRecord(key: "2", title: "Lesen"), GoalRecord(key: "1", title: "Fitness"), GoalRecord(key: "3", title: "Projekte")]
    static let categories = [
        CategoryRecord(key: "1.1", goalKey: "1", title: "Bewegung"),
        CategoryRecord(key: "1.2", goalKey: "1", title: "Schlaf"),
        CategoryRecord(key: "2.1", goalKey: "2", title: "Bücher"),
        CategoryRecord(key: "3.2", goalKey: "3", title: "Projekt A"),
    ]
    static let walk = ItemRecord(week: week, code: "1.1-01", categoryKey: "1.1", position: 1, title: "Spaziergang gemacht")
    static let club = ItemRecord(week: week, code: "1.1-02", categoryKey: "1.1", position: 2, title: "Training im Verein",
                                 days: DayMask.parse("Di,Do,Sa") ?? .everyDay, schedule: .weekly(2))
    static let stretch = ItemRecord(week: week, code: "1.1-03", categoryKey: "1.1", position: 3, title: "Dehnen", days: .workdays,
                                    secondary: true)
    static let bed = ItemRecord(week: week, code: "1.2-01", categoryKey: "1.2", position: 1, title: "Vor 23 Uhr im Bett")
    static let read = ItemRecord(week: week, code: "2.1-01", categoryKey: "2.1", position: 1, title: "Gelesen", schedule: .progress,
                                 measure: "seiten", dayRule: .always)
    static let project = ItemRecord(week: week, code: "3.2-01", categoryKey: "3.2", position: 1, title: "An Projekt A gearbeitet",
                                    days: .workdays, schedule: .progress, measure: "projekt_a_ph", dayRule: .workOnly)
    static let steps = MeasureRecord(week: week, code: "schritte", categoryKey: "1.1", position: 1, title: "Schritte", unit: "Schritte",
                                     target: Target.parse(">=8000"), period: .day, source: .health(.steps))
    static let pages = MeasureRecord(week: week, code: "seiten", categoryKey: "2.1", position: 2, title: "Lesen", unit: "Seiten",
                                     target: Target.parse(">=100"), period: .week)
    static let projectHours = MeasureRecord(week: week, code: "projekt_a_ph", categoryKey: "3.2", position: 3, title: "Projekt A",
                                            unit: "PH", target: Target.parse(">=8"), period: .week, source: .work(category: "3.2"))
    static let water = MeasureRecord(week: week, code: "wasser", position: 4, title: "Wasser", unit: "l", target: Target.parse(">=2"),
                                     period: .day)

    static func mark(_ item: ItemRecord, _ weekday: Weekday, _ mark: Mark, note: String = "") -> MarkRecord {
        MarkRecord(week: week, itemCode: item.code, day: day(weekday), mark: mark, note: note)
    }

    static var marks: [MarkRecord] {
        [mark(walk, .monday, .done), mark(walk, .tuesday, .done), mark(walk, .wednesday, .missed, note: "Regen"),
         mark(walk, .thursday, .partial), mark(walk, .friday, .notApplicable),
         mark(club, .tuesday, .done), mark(club, .thursday, .missed)]
            + [Weekday.monday, .tuesday, .wednesday, .thursday, .friday].map { mark(bed, $0, .done) }
    }

    static var entries: [EntryRecord] {
        week.days.map { EntryRecord(code: "schritte", day: $0, value: 9_123) } + [
            EntryRecord(code: "seiten", day: day(.monday), value: 30), EntryRecord(code: "seiten", day: day(.wednesday), value: 30),
            EntryRecord(code: "wasser", day: day(.monday), value: 2.5), EntryRecord(code: "wasser", day: day(.tuesday), value: 1.5),
        ]
    }

    static var work: [WorkRecord] {
        [WorkRecord(id: "w1", day: day(.monday), categoryKey: "3.2", task: "Landingpage", powerHours: 2),
         WorkRecord(id: "w2", day: day(.tuesday), categoryKey: "3.2", task: "Texte", result: "Entwurf fertig", powerHours: 1.5)]
    }

    static var days: [DayRecord] {
        [DayRecord(day: day(.monday), dayType: "Arbeitstag"), DayRecord(day: day(.saturday), dayType: "Familientag", note: "Ausflug")]
    }

    static func input(days: [DayRecord] = days, isClosed: Bool = false, today: DayKey = day(.friday)) -> WeekReportInput {
        WeekReportInput(week: WeekRecord(week: week, title: "Ruhig bleiben"), goals: goals, categories: categories,
                        items: [walk, club, stretch, bed, read, project], measures: [steps, pages, projectHours, water], marks: marks,
                        days: days, entries: entries, work: work, closedDays: [day(.monday), day(.tuesday)], isClosed: isClosed,
                        today: today)
    }

    static func snapshot(_ scope: ShareScope = ShareScope(), input: WeekReportInput = input(), maxBytes: Int = ShareCodec.maxPayloadBytes)
        -> SharedWeekSnapshot {
        SharedWeekSnapshot.make(input: input, scope: scope, ownerName: "Alex", now: now, maxBytes: maxBytes)
    }

    static func json(_ snapshot: SharedWeekSnapshot) -> String {
        String(decoding: (try? snapshot.jsonData()) ?? Data(), as: UTF8.self)
    }

    static func category(_ key: String, in snapshot: SharedWeekSnapshot) -> SharedCategory? {
        snapshot.categories.first { $0.key == key }
    }
}

@Suite("Kv12 sharing: the shared week")
struct SharingSnapshotTests {
    @Test func headAndScoreAreTheAppsAndTheReports() throws {
        let input = ShrFixture.input()
        let snapshot = ShrFixture.snapshot()
        let score = Scorer.score(input.weekData)
        #expect(snapshot.v == 1 && snapshot.ownerName == "Alex" && snapshot.week == ShrFixture.week)
        #expect(snapshot.title == "KW52 · 21.–27. Dez." && snapshot.asOf == ShrFixture.day(.friday) && snapshot.generatedAt == ShrFixture.now)
        #expect(snapshot.allGoals && !snapshot.isClosed && !snapshot.isExcused && !snapshot.truncated)
        #expect(snapshot.score == score.overall)
        // Goals by number, their scores and colours; every category with the scorer's week score.
        #expect(snapshot.goals.map(\.key) == ["1", "2", "3"] && snapshot.goals.map(\.name) == ["Fitness", "Lesen", "Projekte"])
        #expect(snapshot.goals.map(\.colorName) == ["coral", "violet", "teal"])
        for goal in snapshot.goals { #expect(goal.score == score.goalWeek[goal.key]?.score) }
        #expect(snapshot.categories.map(\.key) == ["1.1", "1.2", "2.1", "3.2"])
        for category in snapshot.categories { #expect(category.score == score.categoryWeek[category.key], "\(category.key)") }
        // Days: type and closed flag.
        #expect(snapshot.days.map(\.day) == ShrFixture.week.days)
        #expect(snapshot.days[0].dayType == "Arbeitstag" && snapshot.days[0].closed && snapshot.days[1].closed && !snapshot.days[2].closed)
        #expect(snapshot.days[5].dayType == "Familientag" && snapshot.days[2].dayType == nil)
    }

    @Test func itemNamesOffNumbersItemsAndMeasuresPerCategory() throws {
        let snapshot = ShrFixture.snapshot(ShareScope(itemNames: false))
        let move = try #require(ShrFixture.category("1.1", in: snapshot))
        #expect(move.name == "Bewegung" && move.items.map(\.title) == ["Punkt 1", "Punkt 2", "Punkt 3"])
        #expect(ShrFixture.category("1.2", in: snapshot)?.items.map(\.title) == ["Punkt 1"])
        #expect(move.measures.map(\.name) == ["Messwert 1"] && ShrFixture.category("2.1", in: snapshot)?.measures.map(\.name) == ["Messwert 1"])
        #expect(snapshot.measures.map(\.name) == ["Messwert 1"])
        let json = ShrFixture.json(snapshot)
        // The units stay ("Schritte", "Seiten"): they say what is counted, not what it is called.
        for title in ["Spaziergang", "Training im Verein", "Dehnen", "Vor 23 Uhr", "Gelesen", "An Projekt A gearbeitet", #""name":"Schritte""#,
                      "Wasser"] {
            #expect(!json.contains(title), "\(title)")
        }
        // On: the real titles.
        let named = ShrFixture.snapshot(ShareScope(itemNames: true))
        #expect(ShrFixture.category("1.1", in: named)?.items.map(\.title) == ["Spaziergang gemacht", "Training im Verein", "Dehnen"])
        #expect(ShrFixture.category("2.1", in: named)?.measures.map(\.name) == ["Lesen"] && named.measures.map(\.name) == ["Wasser"])
    }

    @Test func markCodesPerDay() throws {
        let snapshot = ShrFixture.snapshot()
        let move = try #require(ShrFixture.category("1.1", in: snapshot))
        // ✓ ✓ ✗ ½ N/A, open Saturday and Sunday.
        #expect(move.items[0].marks == ["1", "1", "0", "0.5", "na", nil, nil])
        #expect(move.items[0].done == 2.5 && move.items[0].planned == 6 && move.items[0].countText == "2,5 von 6")
        // 2× a week on Tue, Thu, Sat: "-" on the other days.
        #expect(move.items[1].marks == ["-", "1", "-", "0", "-", nil, "-"])
        #expect(move.items[1].done == 1 && move.items[1].planned == 2)
        #expect(move.items[2].isSecondary && move.items[2].marks == [nil, nil, nil, nil, nil, "-", "-"])
        #expect(move.items[0].states == [.done, .done, .missed, .partial, .notApplicable, .open, .open])
        #expect(move.items[1].states.map(\.symbol) == ["", "✓", "", "✗", "", "○", ""])
        // A progress item follows its measure: worked Mon and Tue, N/A on the other work days, "-" at the weekend.
        let project = try #require(ShrFixture.category("3.2", in: snapshot)?.items.first)
        #expect(project.marks == ["1", "1", "na", "na", "na", "-", "-"])
        #expect(project.progress == 3.5 / 8)
        let read = try #require(ShrFixture.category("2.1", in: snapshot)?.items.first)
        #expect(read.progress == 0.6)
    }

    @Test func codesAndStatesReadBack() {
        #expect(SharedMarkState(code: "1") == .done && SharedMarkState(code: "0.5") == .partial && SharedMarkState(code: "0") == .missed)
        #expect(SharedMarkState(code: "na") == .notApplicable && SharedMarkState(code: nil) == .open && SharedMarkState(code: "-") == .notPlanned)
        // An unknown code from a newer build reads as open.
        #expect(SharedMarkState(code: "0.75") == .open)
        #expect(SharedMarkState.allCases.map(\.label) == ["Erledigt", "Teilweise", "Nicht erledigt", "Entfällt", "Offen", "Nicht geplant"])
        #expect(SharedItem(title: "x", marks: [], done: 0, planned: 0).state(at: 3) == .notPlanned)
    }

    @Test func healthMeasuresNeverCarryNumbers() throws {
        let snapshot = ShrFixture.snapshot(ShareScope(itemNames: true))
        let steps = try #require(ShrFixture.category("1.1", in: snapshot)?.measures.first)
        #expect(steps.name == "Schritte" && steps.notShared)
        #expect(steps.targetText == nil && steps.actualText == nil && steps.statusText == nil && steps.met == nil)
        #expect(steps.line == ShareTexts.healthNotShared && steps.line == "aus Apple Health – nicht geteilt")
        let json = ShrFixture.json(snapshot)
        #expect(!json.contains("9123") && !json.contains("9.123") && !json.contains("8000") && !json.contains("8.000"))
        // A Health kind this build doesn't know is no number either.
        let future = MeasureRecord(week: ShrFixture.week, code: "carbs", title: "Kohlenhydrate", unit: "g", source: MeasureSource(raw: "health:carbs"))
        #expect(SharedWeekSnapshot.isHealthBacked(future) && !SharedWeekSnapshot.isHealthBacked(ShrFixture.water))
        // Even a record that claims numbers for a Health measure shows none.
        let forged = #"{"name":"Schritte","unit":"","period":"tag","notShared":true,"actual":"9123","target":"≥ 8000","met":true}"#
        let read = try JSONDecoder().decode(SharedMeasure.self, from: Data(forged.utf8))
        #expect(read.notShared && read.actualText == nil && read.targetText == nil && read.met == nil)
    }

    @Test func measuresMatchTheWeekReport() throws {
        let input = ShrFixture.input()
        let snapshot = ShrFixture.snapshot(ShareScope(itemNames: true))
        let pages = try #require(ShrFixture.category("2.1", in: snapshot)?.measures.first)
        #expect(pages.actualText == "60 Seiten" && pages.targetText == "≥ 100 Seiten" && pages.met == false && pages.period == "woche")
        // The status word is the week report's.
        let report = WeekReport.markdown(input)
        let status = try #require(pages.statusText)
        #expect(report.contains("- Lesen: 60 Seiten in der Woche (Ziel ≥ 100 – \(status))"))
        let hours = try #require(ShrFixture.category("3.2", in: snapshot)?.measures.first)
        #expect(hours.actualText == "3,5 PH" && hours.targetText == "≥ 8 PH" && hours.met == false)
        #expect(report.contains("- Projekt A: 3,5 PH in der Woche (Ziel ≥ 8 – \(hours.statusText ?? "?"))"))
        // A daily target: the average of the recorded days and on how many it was met.
        let water = try #require(snapshot.measures.first)
        #expect(water.actualText == "Ø 2 l" && water.targetText == "≥ 2 l pro Tag" && water.statusText == "an 1 von 2 Tagen" && water.met == nil)
        #expect(report.contains("- Wasser: Ø 2 l (Ziel ≥ 2: an 1 von 2 Tagen)"))
        #expect(water.line == "Ø 2 l (Ziel ≥ 2 l pro Tag – an 1 von 2 Tagen)")
        #expect(SharedMeasure(name: "x", unit: "", period: "tag").line == "nicht erfasst")
    }

    @Test func notesOnlyWhenShared() throws {
        let off = ShrFixture.snapshot(ShareScope(notes: false))
        #expect(off.weekNote == nil && off.dayNotes == nil && off.categories.allSatisfy { $0.note == nil })
        let json = ShrFixture.json(off)
        for text in ["Regen", "Ruhig bleiben", "Ausflug", "Landingpage", "Entwurf fertig"] { #expect(!json.contains(text), "\(text)") }
        let on = ShrFixture.snapshot(ShareScope(notes: true))
        #expect(on.weekNote == "Ruhig bleiben")
        #expect(on.dayNotes == [SharedDayNote(day: ShrFixture.day(.saturday), text: "Ausflug")])
        #expect(ShrFixture.category("1.1", in: on)?.note == "Mi · Punkt 1: Regen")
        let named = ShrFixture.snapshot(ShareScope(itemNames: true, notes: true))
        #expect(ShrFixture.category("1.1", in: named)?.note == "Mi · Spaziergang gemacht: Regen")
        // Work blocks never: their tasks and results stay out, notes or not.
        #expect(!ShrFixture.json(named).contains("Landingpage") && !ShrFixture.json(named).contains("Entwurf"))
    }

    @Test func measuresAndPowerHoursFollowTheScope() throws {
        let none = ShrFixture.snapshot(ShareScope(measures: false, workTotals: false))
        #expect(none.categories.allSatisfy { $0.measures.isEmpty } && none.measures.isEmpty && none.workTotal == nil)
        // PH totals off: the PH measure goes too, the others stay.
        let noWork = ShrFixture.snapshot(ShareScope(itemNames: true, measures: true, workTotals: false))
        #expect(ShrFixture.category("3.2", in: noWork)?.measures.isEmpty == true && noWork.workTotal == nil)
        #expect(ShrFixture.category("2.1", in: noWork)?.measures.map(\.name) == ["Lesen"])
        let all = ShrFixture.snapshot()
        #expect(all.workTotal == 3.5)
    }

    @Test func aSelectionSharesOnlyItsGoals() throws {
        let input = ShrFixture.input()
        let snapshot = ShrFixture.snapshot(ShareScope(allGoals: false, goalKeys: ["2"], itemNames: true, notes: true))
        #expect(!snapshot.allGoals && snapshot.goals.map(\.key) == ["2"] && snapshot.categories.map(\.key) == ["2.1"])
        // Loose measures only with every goal; PH only of the shared categories.
        #expect(snapshot.measures.isEmpty && snapshot.workTotal == 0)
        // The score of the shared goals with the same scorer.
        var shared = input.weekData
        shared.goals = input.goals.filter { $0.key == "2" }
        #expect(snapshot.score == Scorer.score(shared).overall)
        #expect(snapshot.goals.first?.score == Scorer.score(input.weekData).goalWeek["2"]?.score)
        let json = ShrFixture.json(snapshot)
        for text in ["Bewegung", "Schlaf", "Projekt A", "Fitness", "Spaziergang", "Wasser", "Regen"] { #expect(!json.contains(text), "\(text)") }
        // Nothing selected: nothing to see.
        let empty = ShrFixture.snapshot(ShareScope(allGoals: false, goalKeys: []))
        #expect(empty.goals.isEmpty && empty.categories.isEmpty && empty.score == nil)
    }

    @Test func excusedAndFrozenWeeks() {
        let sick = ShrFixture.week.days.map { DayRecord(day: $0, dayType: "Krank") }
        let excused = ShrFixture.snapshot(input: ShrFixture.input(days: sick, isClosed: true))
        #expect(excused.isExcused && excused.score == nil && excused.isClosed)
        // A frozen closed week keeps the score it stored (every goal shared).
        let frozen = SharedWeekSnapshot.make(input: ShrFixture.input(isClosed: true), scope: ShareScope(), ownerName: "Alex", now: ShrFixture.now,
                                             storedScore: 7.25, storedGoalScores: ["1": 8, "2": 6.5])
        #expect(frozen.score == 7.25 && frozen.goals.map(\.score) == [8, 6.5, nil])
    }

    @Test func jsonRoundTripsAndIgnoresUnknownFields() throws {
        let snapshot = ShrFixture.snapshot(ShareScope(itemNames: true, notes: true))
        let data = try snapshot.jsonData()
        #expect(try SharedWeekSnapshot.decode(data) == snapshot)
        // Stable: keys sorted, dates ISO 8601 with milliseconds.
        #expect(try snapshot.jsonData() == data)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.hasPrefix(#"{"allGoals":true,"asOf":"2026-12-25","categories":["#))
        #expect(text.contains(#""generatedAt":"2026-12-25T12:00:00.000Z""#) && text.contains(#""v":1"#))
        // Fields from a newer build are ignored – at the top, in a category, an item, a measure.
        var object = try #require(JSONText.object(text))
        object["neu"] = .string("später")
        if case .array(var categories)? = object["categories"], case .object(var first)? = categories.first {
            first["farbe"] = .number(3)
            if case .array(var items)? = first["items"], case .object(var item)? = items.first {
                item["gewicht"] = .bool(true)
                items[0] = .object(item)
                first["items"] = .array(items)
            }
            categories[0] = .object(first)
            object["categories"] = .array(categories)
        }
        let extended = Data(JSONText.string(object).utf8)
        #expect(try SharedWeekSnapshot.decode(extended) == snapshot)
        // Odd or missing values read as defaults; an unreadable item is skipped, not the whole category.
        let odd = #"{"v":1,"week":"2026-W52","categories":[{"key":"1.1","items":[{"title":"A","marks":["1"]},"kaputt"]}]}"#
        let read = try SharedWeekSnapshot.decode(Data(odd.utf8))
        #expect(read.title == "KW52 · 21.–27. Dez." && read.days.count == 7 && read.categories.first?.items.count == 1)
        #expect(read.categories.first?.items.first?.marks == ["1", nil, nil, nil, nil, nil, nil] && read.categories.first?.colorName == "coral")
    }

    @Test func aNewerVersionOrBrokenJSONIsRefused() {
        let newer = #"{"v":2,"week":"2026-W52","ownerName":"Alex"}"#
        #expect(throws: ShareError.newerVersion) { try SharedWeekSnapshot.decode(Data(newer.utf8)) }
        #expect(throws: ShareError.newerVersion) { try ShareMeta.decode(Data(#"{"v":"3"}"#.utf8)) }
        #expect(throws: ShareError.damaged) { try SharedWeekSnapshot.decode(Data("kein json".utf8)) }
        #expect(throws: ShareError.damaged) { try SharedWeekSnapshot.decode(Data(#"{"v":1,"week":"KW99"}"#.utf8)) }
        #expect(throws: ShareError.damaged) { try SharedWeekSnapshot.decode(Data("[1,2]".utf8)) }
        // A missing v reads as 1.
        #expect((try? SharedWeekSnapshot.decode(Data(#"{"week":"2026-W52"}"#.utf8)))?.week == ShrFixture.week)
        #expect(ShareError.newerVersion.message == "Neuere Thalia-Version nötig" && ShareError.damaged.message == "Daten beschädigt")
        #expect(ShareError.invalidInvite.errorDescription == "Einladung ungültig")
    }

    @Test func aLargeWeekIsTrimmedToTheLimit() throws {
        let many = (1...400).map { number in
            ItemRecord(week: ShrFixture.week, code: "1.1-\(number)", categoryKey: "1.1", position: number,
                       title: "Ein recht langer Punkt mit vielen Wörtern Nummer \(number)")
        }
        let notes = many.prefix(50).map { MarkRecord(week: ShrFixture.week, itemCode: $0.code, day: ShrFixture.day(.monday), mark: .missed,
                                                     note: String(repeating: "Notiz ", count: 20)) }
        let input = WeekReportInput(week: WeekRecord(week: ShrFixture.week, title: "Motto"), goals: ShrFixture.goals,
                                    categories: ShrFixture.categories, items: many + [ShrFixture.bed], measures: [], marks: notes,
                                    days: ShrFixture.days, today: ShrFixture.day(.friday))
        let full = ShrFixture.snapshot(ShareScope(itemNames: true, notes: true), input: input)
        #expect(!full.truncated && full.byteCount > 30_000)
        let trimmed = ShrFixture.snapshot(ShareScope(itemNames: true, notes: true), input: input, maxBytes: 30_000)
        #expect(trimmed.truncated && trimmed.byteCount <= 30_000)
        #expect(trimmed.weekNote == nil && trimmed.dayNotes == nil && trimmed.categories.allSatisfy { $0.note == nil })
        // Items go from the end of the largest category; the small one keeps its item, the order stays.
        let move = try #require(ShrFixture.category("1.1", in: trimmed))
        #expect(move.items.count < 400 && move.items.count > 50 && move.items.first?.title == full.categories.first?.items.first?.title)
        #expect(ShrFixture.category("1.2", in: trimmed)?.items.count == 1)
        // Within the limit nothing changes.
        #expect(full.fitted(maxBytes: full.byteCount) == full)
    }

    @Test func colorNamesFollowTheGoalPalette() {
        #expect(ShareColors.names.count == GoalColors.all.count)
        #expect(ShareColors.name(goal: "1") == "coral" && ShareColors.name(goal: "10") == "raspberry" && ShareColors.name(goal: "3.2") == "teal")
        #expect(ShareColors.index(name: "Teal") == 2 && ShareColors.index(name: "beige") == nil)
    }
}
