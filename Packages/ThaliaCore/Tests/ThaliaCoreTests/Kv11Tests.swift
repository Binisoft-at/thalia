import Foundation
import Testing
@testable import ThaliaCore

/// Kv11: Finn's spending reaches the week's expense measure also when there are several.
@Suite("v18 Kv11 Finn spending")
struct Kv11SpendingTests {
    let week = WeekKey(year: 2026, week: 52)

    func measure(_ code: String, title: String) -> MeasureRecord {
        MeasureRecord(week: week, code: code, categoryKey: "8", title: title, unit: "€", target: Target.parse("<50"),
                      source: MeasureSource(raw: ""))
    }

    @Test func severalExpenseMeasuresTheTotalOneIsFed() {
        let measures = [measure("essen", title: "Ausgaben Essen"), measure("aus", title: "Ausgaben gesamt")]
        #expect(SpendingFeed.fedCode(measures: measures, items: []) == "aus")
        #expect(SpendingFeed.fedCode(measures: [measure("essen", title: "Essen"), measure("aus", title: "Tagesausgaben")], items: []) == "aus")
        // Two totals or none: the planning links the right one.
        #expect(SpendingFeed.fedCode(measures: [measure("a", title: "Ausgaben"), measure("b", title: "Ausgaben")], items: []) == nil)
        #expect(SpendingFeed.fedCode(measures: [measure("a", title: "Essen"), measure("b", title: "Freizeit")], items: []) == nil)
    }

    @Test func totalTitles() {
        for title in ["Ausgaben", "Ausgaben gesamt", "Gesamtausgaben", "Tagesausgaben", "Ausgaben (alle)", "Ausgaben pro Tag"] {
            #expect(SpendingFeed.isTotal(title), "\(title)")
        }
        for title in ["Ausgaben Essen", "Essen", "Freizeit-Ausgaben gesamt", ""] {
            #expect(!SpendingFeed.isTotal(title), "\(title)")
        }
    }

    @Test func budgetLeftIsAMoneyMetric() {
        let metric = ExchangeMetric.named("budget_left")
        #expect(metric?.unit == "€" && metric?.agg == .last && metric?.title == "Budget übrig")
        #expect(!AppSource.resultOnlyKinds.contains("budget_left"))
    }
}

@Suite("v18 tour 17")
struct TourSeventeenTests {
    @Test func newSteps() {
        #expect(ThaliaTour.version >= 17)
        let new = ["folded-rows", "quick-note", "last-value", "capture-now", "reminder-actions", "week-handoff", "goal-bars",
                   "review-mean", "day-books", "mac-desk", "quick-find", "handoff", "watch-next", "complications", "siri-mark", "widgets-gallery", "paper"]
        #expect(ThaliaTour.catalog.allSteps.filter { $0.since == 17 }.map(\.id) == new)
        for catalog in [ThaliaTour.catalog(healthShare: false), ThaliaTour.catalog(healthShare: true)] {
            #expect(catalog.problems().isEmpty)
            #expect(catalog.steps(newerThan: 16).filter { $0.since <= 17 }.map(\.id) == ["whats-new"] + new + ["finish"])
        }
        let note = ThaliaTour.catalog.allSteps.first { $0.id == "quick-note" }
        #expect(note?.body.contains("„Notiz…“") == true && note?.macBody.contains("Rechtsklick") == true)
    }
}
