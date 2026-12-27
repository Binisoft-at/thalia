import Foundation
import Testing
@testable import ThaliaCore

/// Kv13: „Bisher“ in step 4 of the week planning – the goal's items and measures of the latest planned week, the
/// section's earlier „Jede Woche neu“ entries and note. Made-up sample plan only.
@Suite("Kv13 plan baseline")
struct PlanBaselineTests {
    private let week = WeekKey(year: 2026, week: 52)
    private let target = WeekKey(year: 2026, week: 53)

    private var categories: [CategoryRecord] {
        [CategoryRecord(key: "1.10", goalKey: "1", title: "Schlaf"),
         CategoryRecord(key: "1.2", goalKey: "1", title: "Bewegung"),
         CategoryRecord(key: "2.1", goalKey: "2", title: "Lesen"),
         CategoryRecord(key: "1.3", goalKey: "1", title: "Leer")]
    }

    private var items: [ItemRecord] {
        [ItemRecord(week: week, code: "1.2-02", categoryKey: "1.2", position: 2, title: "Laufen", schedule: .weekly(2)),
         ItemRecord(week: week, code: "1.2-01", categoryKey: "1.2", position: 1, title: "Krafttraining",
                    days: DayMask.parse("Mo,Mi,Fr")!),
         ItemRecord(week: week, code: "1.2-03", categoryKey: "1.2", position: 3, title: "Dehnen", days: .workdays,
                    schedule: .weekly(3), secondary: true),
         ItemRecord(week: week, code: "1.10-01", categoryKey: "1.10", position: 1, title: "Bildschirm aus",
                    target: Target.parse("<=22:30")),
         ItemRecord(week: target.adding(weeks: -2), code: "1.2-09", categoryKey: "1.2", title: "Alte Woche"),
         ItemRecord(week: week, code: "2.1-01", categoryKey: "2.1", title: "Zehn Seiten")]
    }

    private var measures: [MeasureRecord] {
        [MeasureRecord(week: week, code: "schritte", categoryKey: "1.2", position: 1, title: "Schritte", unit: "",
                       target: Target.parse(">=8000"), period: .day)]
    }

    @Test func groupsInSheetOrderWithTheirLines() throws {
        let groups = PlanBaseline.groups(goalKey: "1", week: week, categories: categories, items: items, measures: measures)
        // 1.2 before 1.10; the other goal's category, the empty one and other weeks' items stay out.
        #expect(groups.map(\.id) == ["1.2", "1.10"])
        let move = try #require(groups.first)
        #expect(move.lines.map(\.title) == ["Krafttraining", "Laufen", "Dehnen", "Schritte"])
        #expect(move.lines.map(\.detail) == ["Mo, Mi, Fr", "2× pro Woche", "3× pro Woche (Mo–Fr) · Nebensache", "≥ 8.000 pro Tag"])
        #expect(move.lines.last?.isMeasure == true && move.lines.first?.isMeasure == false)
        #expect(groups.last?.lines.first?.detail == "täglich · ≤ 22:30")
    }

    @Test func detailTexts() {
        let conditional = ItemRecord(week: week, code: "x", categoryKey: "1.2", title: "Ruhe", days: .weekend, schedule: .conditional)
        #expect(PlanBaseline.itemDetail(conditional) == "bedingt · Sa, So")
        let progress = ItemRecord(week: week, code: "y", categoryKey: "1.2", title: "Projekt", schedule: .progress)
        #expect(PlanBaseline.itemDetail(progress) == "Wochenfortschritt")
        let weight = MeasureRecord(week: week, code: "gewicht", categoryKey: "1.2", title: "Gewicht", unit: "kg")
        #expect(PlanBaseline.measureDetail(weight) == "in kg, ohne Ziel")
        let line = PlanBaseline.Line(id: "a", title: "Laufen", detail: "2× pro Woche")
        #expect(line.changeStart == "Laufen (2× pro Woche): ")
        #expect(PlanBaseline.Line(id: "b", title: "Laufen", detail: "").changeStart == "Laufen: ")
    }

    @Test func earlierEntriesOfFreshFieldsAndNote() {
        let section = PlanForm.goalSection(GoalRecord(key: "1", title: "Fit"), order: 0)
        var last = PlanFormAnswers(week: week, sectionID: section.id)
        last.values[PlanForm.changesFieldID] = .value("Laufen am Dienstag statt Montag")
        var older = PlanFormAnswers(week: week.adding(weeks: -1), sectionID: section.id)
        older.values[PlanForm.changesFieldID] = .value("Älter")
        older.note = "Notiz von früher"
        var ancient = PlanFormAnswers(week: target.adding(weeks: -9), sectionID: section.id)
        ancient.note = "Zu alt"
        var current = PlanFormAnswers(week: target, sectionID: section.id)
        current.values[PlanForm.changesFieldID] = .value("Diese Woche")
        let earlier = PlanBaseline.earlier(section: section, before: target, answers: [older, current, last, ancient])
        #expect(earlier.map(\.id) == [PlanForm.changesFieldID, PlanBaseline.noteID])
        #expect(earlier.first?.value == "Laufen am Dienstag statt Montag" && earlier.first?.week == week)
        #expect(earlier.last?.value == "Notiz von früher" && earlier.last?.label == "Notiz")
        // Nothing within the last 8 weeks: nothing.
        #expect(PlanBaseline.earlier(section: section, before: target, answers: [ancient]).isEmpty)
    }

    @Test func buildAndSummary() {
        let section = PlanForm.goalSection(GoalRecord(key: "1", title: "Fit"), order: 0)
        var plan = PlanCSV.Document()
        plan.categories = categories
        plan.items = items
        plan.measures = measures
        let baseline = PlanBaseline.build(section: section, target: target, plan: plan, planWeek: week, answers: [])
        #expect(baseline.week == week && baseline.lineCount == 5)
        #expect(baseline.summary == "KW52 · 2 Kategorien · 5 Punkte")
        // No plan before: empty, no summary.
        let none = PlanBaseline.build(section: section, target: target, plan: nil, planWeek: nil, answers: [])
        #expect(none.isEmpty && none.summary.isEmpty && none.week == nil)
        // A section without a goal has only its earlier entries.
        let own = PlanFormSection(title: "Haushalt")
        #expect(PlanBaseline.build(section: own, target: target, plan: plan, planWeek: week, answers: []).groups.isEmpty)
    }
}
