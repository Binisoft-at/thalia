import Foundation
import Testing
@testable import ThaliaCore

// George 2.0 (Thalia 1.19): `fitness_score` is a table metric ("Fitnesswert", Punkte, last value of the day);
// George's parts of the score and the per-workout figures it gives Hera are `ExchangeMetric.extended`: neither counted
// nor listed as unknown. `workout.done` / `cardio.done` now carry whole active minutes – still counted 1 each.

@Suite("George fitness metrics")
struct GeorgeFitnessExchangeTests {
    let week = WeekKey(year: 2026, week: 47)
    let saturday = V10.day(11, 21)

    func value(_ id: String, _ metric: String, _ number: Double) -> ExchangeFact {
        ExchangeFact(id: id, kind: "value", ref: "george-fitness", refTitle: "Fitness", value: number, metric: metric)
    }

    func day(_ facts: [ExchangeFact]) -> ExchangeDayFile {
        ExchangeDayFile(source: "george", day: "2026-11-21", generatedAt: "2026-11-21T20:00:00+01:00", facts: facts)
    }

    var sample: ExchangeDayFile {
        day([
            value("fs-2026-11-21", "fitness_score", 72),
            value("fst-2026-11-21", "fitness_strength", 68),
            value("fco-2026-11-21", "fitness_consistency", 80),
            value("se-1", "session_effort", 7),
            value("eb-1", "energy_before", 4),
            value("hs-1", "hard_sets", 14),
            value("vk-1", "volume_kg", 5200),
            value("ml-1", "muscle_load", 3),
            ExchangeFact(id: "wo-1", kind: "workout.done", ref: "tpl-a", refTitle: "Ganzkörper A", title: "Ganzkörper A", value: 48,
                         unit: "min", at: "2026-11-21T18:40:00+01:00"),
            ExchangeFact(id: "cardio-1", kind: "cardio.done", ref: "tpl-a", refTitle: "Ganzkörper A", title: "Ganzkörper A · Cardio",
                         value: 15, unit: "min", at: "2026-11-21T18:40:00+01:00"),
        ])
    }

    @Test func fitnessScoreIsATableMetric() {
        let metric = ExchangeMetric.named("fitness_score")
        #expect(metric?.title == "Fitnesswert" && metric?.unit == "Punkte" && metric?.agg == .last)
        #expect(AppSource.kindChoices.contains("fitness_score"), "offered in the measure editor")
        #expect(!AppSource.resultOnlyKinds.contains("fitness_score"))
        #expect(AppSource(raw: "app:george:fitness_score")?.suggestedUnit == "Punkte")
        for id in ExchangeMetric.extended {
            #expect(ExchangeMetric.named(id) == nil, "\(id) is not a table metric")
            #expect(!AppSource.kindChoices.contains(id))
        }
    }

    @Test func theWeekCountsOnlyTheScore() throws {
        let measures = [
            MeasureRecord(week: week, code: "fitness", categoryKey: "1.1", title: "Fitnesswert", unit: "Punkte",
                          source: MeasureSource(raw: "app:george:fitness_score"), aggregation: .last),
            MeasureRecord(week: week, code: "workouts", categoryKey: "1.1", title: "Workouts", unit: "Stück",
                          source: MeasureSource(raw: "app:george:workout")),
            MeasureRecord(week: week, code: "cardio", categoryKey: "1.1", title: "Cardio", unit: "Stück",
                          source: MeasureSource(raw: "app:george:cardio")),
        ]
        let effect = ExchangeDerivation.week(week, inbox: [sample], items: [], measures: measures)
        func entry(_ code: String) -> Double? { effect.entries.first { $0.code == code && $0.day == saturday }?.value }
        #expect(entry("fitness") == 72)
        #expect(entry("workouts") == 1 && entry("cardio") == 1, "minutes on *.done don't change the count")
        #expect(effect.unused.isEmpty && effect.ignored == 0, "the extended metrics are not „unbekannt“")
        // The overview: 3 used facts (score, workout, cardio), nothing unknown.
        let summary = ExchangeOverview.summaries(inbox: [sample], today: V10.today).first
        #expect(summary?.factCount == 3 && summary?.unused == 0)
        // The arrivals list leaves the sister-app figures out.
        #expect(ExchangeOverview.arrivals(inbox: [sample], today: V10.today).count == 3)
        // The day page shows the score with its unit.
        let offers = ExchangeOverview.linkOffers(inbox: [sample], today: V10.today).map(\.code)
        #expect(offers.contains("app:george:fitness_score"))
        #expect(!offers.contains { $0.contains("fitness_strength") || $0.contains("volume_kg") })
    }

    @Test func aTrulyUnknownMetricIsStillListed() {
        let file = day([value("x-1", "something_new", 3), value("fs-1", "fitness_score", 70)])
        let effect = ExchangeDerivation.week(week, inbox: [file], items: [], measures: [])
        #expect(effect.unused.map(\.id) == ["x-1"])
        #expect(ExchangeOverview.summaries(inbox: [file], today: V10.today).first?.unused == 1)
        #expect(!file.facts[0].isForSisterApps && !file.facts[1].isForSisterApps)
        #expect(value("hs-2", "Hard_Sets", 10).isForSisterApps, "case-insensitive like the table")
    }
}
