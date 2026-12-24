import Foundation
import SwiftData
import ThaliaCore

/// Sample data. It lives only in separate in-memory stores (`-Demo` launches for screenshots, the
/// tour's practice page) and never syncs. The content comes from ThaliaCore `Demo` (tested on Linux).
/// v10: its records – segments, results, books and readings, category week scores, the inbox of the
/// connected app "Demo" – come as `record` rows of the document, so no App Group is needed
/// (Grundregel 5: the real store never gets sample data).
/// v12: a neutral plan basis (five sections, one of each kind and one starting next week) and one period rule.
@MainActor
enum DemoData {
    /// `-Demo` launches: this week up to today, last week closed, earlier weeks as paper scores.
    static func seed(_ context: ModelContext) {
        seed(Demo.content(today: .today()), into: context)
    }

    /// The tour's practice page: this week only.
    static func seedPractice(_ context: ModelContext) {
        seed(Demo.content(today: .today(), history: false), into: context)
    }

    /// Kv12 wave 2: the practice page for a profile from „Thalia einrichten“ – a neutral week from the starter library
    /// (`Demo.neutralPractice`) with its own tracking profile, instead of the legacy template.
    static func seedNeutralPractice(_ context: ModelContext) {
        seed(Demo.neutralPractice(today: .today()), into: context)
    }

    private static func seed(_ content: Demo.Content, into context: ModelContext) {
        let store = TrackerStore(context: context)
        // The demo's segments and results belong to its goal year (the foundation year while today is in it).
        if store.goalPeriod.start != content.records.period.start { store.setGoalPeriod(content.records.period) }
        store.seed(content)
        // Only in-memory stores (the demo, the practice page) – never the real one.
        guard store.isInMemory else { return }
        store.withoutUndo { seedPlanBasis(content, store: store, today: .today()) }
    }

    /// v12 (§1.1, §1.4): neutral sections – general examples, nothing personal – and one rule over the quarter on an
    /// item of the demo week, so the Planbasis page and its CI screen show every part.
    private static func seedPlanBasis(_ content: Demo.Content, store: TrackerStore, today: DayKey) {
        let week: WeekKey = today.week
        let sections: [PlanBasisEntry] = [
            PlanBasisEntry(title: "Sport", text: "- Dreimal pro Woche Bewegung, je mindestens 30 Minuten.\n- Nach zwei harten Einheiten ein ruhiger Tag.",
                           kind: .rule, order: 1),
            PlanBasisEntry(title: "Früher schlafen", text: "Bildschirme um 22:30 aus, Licht dimmen.", kind: .rule,
                           from: week.adding(weeks: 1).day(.friday), order: 2),
            PlanBasisEntry(title: "Arzttermin", text: "Vormittag frei halten, kein Arbeitsblock vor 12:00.", kind: .appointment,
                           from: week.adding(weeks: 1).day(.wednesday), order: 3),
            PlanBasisEntry(title: "Laufen steigern", text: "Jede Woche fünf Minuten länger, höchstens 45 Minuten.", kind: .progression,
                           from: week.adding(weeks: -2).monday, to: week.adding(weeks: 10).sunday, order: 4),
            PlanBasisEntry(title: "Arbeitsbudget", text: "Power-Hours je Bereich stehen im Wochentext; ohne Angabe gilt der Ausgangsplan.",
                           kind: .note, order: 5),
        ]
        for section in sections { store.savePlanBasisEntry(section) }
        let candidates: [ItemRecord] = content.document.items.filter { $0.week == week && $0.categoryKey == "2.4" && $0.schedule == .fixed }
        guard let item = candidates.first else { return }
        let firstMonth: Int = ((today.month - 1) / 3) * 3 + 1
        let start = DayKey(year: today.year, month: firstMonth, day: 1)
        let next: DayKey = firstMonth == 10 ? DayKey(year: today.year + 1, month: 1, day: 1) : DayKey(year: today.year, month: firstMonth + 3, day: 1)
        let rule = PeriodRule(title: "Impulse im Quartal", categoryKey: item.categoryKey, from: start, to: next.adding(days: -1),
                              itemCode: item.code, note: "Beispiel: ✗ an diesem Punkt setzt die Quartalswertung der Kategorie auf 0.")
        store.savePeriodRule(rule)
    }
}
