import Foundation
import Testing
@testable import ThaliaCore

/// Kv12 wave 2 (1.20): tour 20 – the one new card „Eigene Ziele, eigenes Tracking“, its place and its wording.
@Suite("Kv12 wave 2 tour 20 – Eigene Ziele, eigenes Tracking")
struct OnbIntegrationTourTests {
    @Test func trackingStep() throws {
        // Kv12 wave 3: tour 21 adds "Teilen und Rechenschaft" (SharingIntegrationTests) – the 1.19 list below without it.
        #expect(ThaliaTour.version >= 20)
        for catalog in [ThaliaTour.catalog(healthShare: false), ThaliaTour.catalog(healthShare: true)] {
            #expect(catalog.problems().isEmpty)
            // Someone who took the 1.19 tour gets just this card.
            #expect(catalog.steps(newerThan: 19).filter { $0.since <= 20 }.map(\.id) == ["whats-new", "tracking", "finish"])
        }
        let step = try #require(ThaliaTour.catalog.allSteps.first { $0.id == "tracking" })
        #expect(step.since == 20 && step.symbol == "slider.horizontal.3" && step.title == "Eigene Ziele, eigenes Tracking")
        // The app's own words: the entry point, the settings page and its choices.
        for phrase in ["„Thalia einrichten“", "„Mein Tracking“", "Power-Hours", "Apple Health", "Chat-App"] {
            #expect(step.body.contains(phrase), "\(phrase)")
            #expect(step.macBody.contains(phrase), "\(phrase)")
        }
        #expect(step.body.contains("Einstellungen → „Mein Tracking“"))
        #expect(step.macBody.contains("Einstellungen (⌘,) → Allgemein → „Mein Tracking“"))
        // Right after the AI planning card (which stays right after the hand-off card).
        let ids = ThaliaTour.catalog.allSteps.map(\.id)
        let aiPlan = try #require(ids.firstIndex(of: "ai-plan"))
        #expect(ids.firstIndex(of: "tracking") == aiPlan + 1)
        #expect(ids.firstIndex(of: "week-handoff").map { $0 + 1 } == aiPlan)
        // Tour wording (since 8): no „du“, „Du“ or „dein“, and no chat app by name – in the touch and the Mac text.
        for text in [step.body, step.macBody] {
            #expect(!text.contains(" du ") && !text.contains("Du ") && !text.contains("dein"))
            #expect(!text.contains("ChatGPT"))
        }
    }

    /// 1.18 → 1.20: both new cards, in tour order.
    @Test func twoVersionsBack() {
        for catalog in [ThaliaTour.catalog(healthShare: false), ThaliaTour.catalog(healthShare: true)] {
            #expect(catalog.steps(newerThan: 18).filter { $0.since <= 20 }.map(\.id) == ["whats-new", "ai-plan", "tracking", "finish"])
        }
    }
}

/// Kv12 wave 2: the links of the new screens – `AppModel.route` reads these names (onboarding, settings:tracking).
@Suite("Kv12 wave 2 links to the onboarding and Mein Tracking")
struct OnbIntegrationRouteTests {
    @Test func onboardingLinks() throws {
        let onboarding = try #require(URL(string: "thalia://onboarding"))
        #expect(ThaliaRoute(url: onboarding) == .legacy("onboarding"))
        #expect(ThaliaRoute(url: onboarding)?.destination == "onboarding")
        #expect(ThaliaRoute(url: onboarding)?.isPlace == false)
        let tracking = try #require(URL(string: "thalia://settings/tracking"))
        #expect(ThaliaRoute(url: tracking) == .settings("tracking"))
        #expect(ThaliaRoute(url: tracking)?.destination == "settings:tracking")
        let named = try #require(URL(string: "thalia://settings/mein-tracking"))
        #expect(ThaliaRoute(url: named)?.destination == "settings:mein-tracking")
    }
}
