import Foundation
import Testing
@testable import ThaliaCore

/// Kv12 (1.19): tour 19 – the one new card „Woche mit Thalia planen“, its place and its wording.
@Suite("Kv12 tour 19 – Woche mit Thalia planen")
struct Kv12TourNineteenTests {
    @Test func aiPlanStep() throws {
        // Kv12 wave 2: tour 20 adds "Eigene Ziele, eigenes Tracking" (OnbIntegrationTests) – the 1.18 list below without it.
        #expect(ThaliaTour.version >= 19)
        for catalog in [ThaliaTour.catalog(healthShare: false), ThaliaTour.catalog(healthShare: true)] {
            #expect(catalog.problems().isEmpty)
            // Someone who took the 1.18 tour gets just this card.
            #expect(catalog.steps(newerThan: 18).filter { $0.since <= 19 }.map(\.id) == ["whats-new", "ai-plan", "finish"])
        }
        let step = try #require(ThaliaTour.catalog.allSteps.first { $0.id == "ai-plan" })
        #expect(step.since == 19 && step.symbol == "sparkles" && step.title == "Woche mit Thalia planen")
        // The app's own words: the entry point, the settings page, the preview, the document check.
        for phrase in ["„Mit Thalia planen“", "„KI (Claude)“", "Vorschau", "„Ziele prüfen lassen…“", "Claude Console"] {
            #expect(step.body.contains(phrase), "\(phrase)")
            #expect(step.macBody.contains(phrase), "\(phrase)")
        }
        #expect(step.body.contains("Apple-Health-Werte gehen nur mit"))
        #expect(step.macBody.contains("Ablage → „Woche mit Thalia planen…“") && step.macBody.contains("(⌘,)"))
        // Right after the hand-off card of the week's closing.
        let ids = ThaliaTour.catalog.allSteps.map(\.id)
        let handoff = try #require(ids.firstIndex(of: "week-handoff"))
        #expect(ids.firstIndex(of: "ai-plan") == handoff + 1)
        // Tour wording (since 8): no „du“, „Du“ or „dein“ – in the touch and the Mac text.
        for text in [step.body, step.macBody] {
            #expect(!text.contains(" du ") && !text.contains("Du ") && !text.contains("dein"))
        }
    }
}

/// Kv12: the links of the AI screens – `AppModel.route` reads these names (plan-ai, ai-check, settings:ki).
@Suite("Kv12 links to the AI screens")
struct Kv12RouteLinkTests {
    @Test func aiLinks() throws {
        let plan = try #require(URL(string: "thalia://plan-ai/2026-W52"))
        #expect(ThaliaRoute(url: plan)?.destination == "plan-ai:2026-W52")
        let planNow = try #require(URL(string: "thalia://plan-ai"))
        #expect(ThaliaRoute(url: planNow)?.destination == "plan-ai")
        let check = try #require(URL(string: "thalia://ai-check"))
        #expect(ThaliaRoute(url: check)?.destination == "ai-check")
        let settings = try #require(URL(string: "thalia://settings/ki"))
        #expect(ThaliaRoute(url: settings) == .settings("ki"))
        #expect(ThaliaRoute(url: settings)?.destination == "settings:ki")
    }
}
