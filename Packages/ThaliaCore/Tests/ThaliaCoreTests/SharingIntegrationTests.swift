import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 3 (1.20, tour 21): the integration – tour 21 („Teilen und Rechenschaft“, its place and wording) and the links
// `AppModel.open(_:)` and `AppModel.route` read (the invite before every other route, thalia://settings/teilen). Neutral
// sample names only (Alex, Sam, Kim).

/// Kv12 wave 3: tour 21 – the one new card „Teilen und Rechenschaft“.
@Suite("Kv12 tour 21 – Teilen und Rechenschaft")
struct SharingIntegrationTourTests {
    @Test func sharingStep() throws {
        #expect(ThaliaTour.version >= 21)
        for catalog in [ThaliaTour.catalog(healthShare: false), ThaliaTour.catalog(healthShare: true)] {
            #expect(catalog.problems().isEmpty)
            // Someone who took tour 20 gets this card, the tour-22 cards (Kv13Tour22Tests) and the tour-23 card (Kv14TestNotesTests).
            #expect(catalog.steps(newerThan: 20).map(\.id) == ["whats-new", "sharing", "feedback-link", "ai-chat", "plan-coming", "test-notes", "finish"])
            // 1.19 (tour 19) → 1.20: both new cards, in tour order.
            #expect(catalog.steps(newerThan: 19).filter { $0.since <= 21 }.map(\.id) == ["whats-new", "tracking", "sharing", "finish"])
        }
        let step = try #require(ThaliaTour.catalog.allSteps.first { $0.id == "sharing" })
        #expect(step.since == 21 && step.symbol == "person.2" && step.title == "Teilen und Rechenschaft")
        // Right after "Eigene Ziele, eigenes Tracking"; the last card stays "finish".
        let ids = ThaliaTour.catalog.allSteps.map(\.id)
        let tracking = try #require(ids.firstIndex(of: "tracking"))
        #expect(ids.firstIndex(of: "sharing") == tracking + 1)
        #expect(ids.last == "finish" && ids.filter { $0 == "sharing" }.count == 1)
    }

    @Test func sharingStepUsesTheAppsWords() throws {
        let step = try #require(ThaliaTour.catalog.allSteps.first { $0.id == "sharing" })
        // The app's own words: the page, the invite, both ways, the feedback's place, ending, what never goes.
        for phrase in ["Teilen und Rechenschaft", "„Person einladen“", "„Live in Thalia“", "QR-Code",
                       "„Wochenbericht per Nachricht“", "Schritt „Rückmeldung“", "„Woche mit Thalia planen“",
                       "„Teilen beenden“", "verschlüsselt", "Reflexionen, Antworten und Werte aus Apple Health gehen nie mit",
                       "„Geteilt mit mir“"] {
            #expect(step.body.contains(phrase), "\(phrase)")
            #expect(step.macBody.contains(phrase), "\(phrase)")
        }
        // Where to find it: iPhone and iPad – Einstellungen and Heute → ⋯; the Mac – the menu, ⌘, and the sidebar.
        #expect(step.body.hasPrefix("Einstellungen → „Teilen und Rechenschaft“") && step.body.contains("Heute → ⋯"))
        #expect(step.macBody.hasPrefix("Ablage → „Teilen und Rechenschaft…“") && step.macBody.contains("(⌘,)"))
        #expect(step.macBody.contains("Seitenleiste") && !step.macBody.contains("Heute → ⋯"))
        // Tour wording (since 8): no „du“, „Du“, „dein“ or „deine“ – in the touch and the Mac text; no device names.
        for text in [step.body, step.macBody] {
            #expect(!text.contains(" du ") && !text.contains("Du ") && !text.contains("dein") && !text.contains("Dein"))
            #expect(!text.contains("iPhone") && !text.contains("iPad") && !text.contains("Apple Watch"))
            #expect(!text.contains("ChatGPT") && !text.contains("Claude"))
        }
    }

    @Test func fullTourCardCounts() {
        // Kv14 (tour 23): welcome, 54 steps, finish – 57 with the TestFlight step `health-share`.
        #expect(ThaliaTour.catalog(healthShare: false).allSteps.count == 56)
        #expect(ThaliaTour.catalog(healthShare: true).allSteps.count == 57)
        #expect(ThaliaTour.catalog(healthShare: true).allSteps.last?.id == "finish")
    }
}

/// Kv12 wave 3: the links – an invite is recognised before every other route; the settings page by both names.
@Suite("Kv12 wave 3 links to the sharing")
struct SharingIntegrationRouteTests {
    /// An invite with fixed values (never a real one).
    static func shrAppInvite(name: String = "Kim") throws -> ShareInvite {
        let key = ShareBase64URL.encode(Data((0..<32).map { UInt8(($0 * 11 + 5) % 256) }))
        return try #require(ShareInvite(token: "fedcba9876543210fedcba9876543210", key: key, name: name))
    }

    @Test func invitesComeBeforeOtherRoutes() throws {
        let invite = try Self.shrAppInvite()
        let url = try #require(invite.url)
        #expect(url.absoluteString.hasPrefix("thalia://teilen?"))
        #expect(ShareInvite.isInviteURL(url) && ShareInvite(url: url) == invite)
        // `ThaliaRoute` alone would read the host as an unknown name – hence `AppModel.open(_:)` asks `isInviteURL` first.
        #expect(ThaliaRoute(url: url)?.isPlace != true)
        // A broken invite is still recognised (it opens „Einladung annehmen“ with "Kein gültiger Thalia-Link"), never a
        // route to somewhere else.
        let broken = try #require(URL(string: "thalia://teilen?t=123&k=abc"))
        #expect(ShareInvite.isInviteURL(broken) && ShareInvite(url: broken) == nil)
        // Other links aren't invites.
        for text in ["thalia://today", "thalia://settings/teilen", "thalia://week/2026-W52", "thalia://teilenx"] {
            let other = try #require(URL(string: text))
            #expect(!ShareInvite.isInviteURL(other), "\(text)")
        }
    }

    @Test func theSharingPageHasTwoNames() throws {
        let german = try #require(URL(string: "thalia://settings/teilen"))
        #expect(ThaliaRoute(url: german) == .settings("teilen"))
        #expect(ThaliaRoute(url: german)?.destination == "settings:teilen")
        let english = try #require(URL(string: "thalia://settings/sharing"))
        #expect(ThaliaRoute(url: english) == .settings("sharing"))
        #expect(ThaliaRoute(url: english)?.destination == "settings:sharing")
        let upper = try #require(URL(string: "THALIA://settings/Teilen"))
        #expect(ThaliaRoute(url: upper)?.destination == "settings:teilen")
    }

    @Test func pastedMessagesWithTheInviteAreRead() throws {
        let invite = try Self.shrAppInvite(name: "Sam")
        let message = "Hallo Alex,\nhier ist mein Link für Thalia: \(invite.link)\nBis Sonntag!"
        #expect(ShareInvite.find(in: message) == invite)
        #expect(ShareInvite.find(in: "Hallo Alex, bis Sonntag!") == nil)
    }
}
