import Testing
@testable import ThaliaCore

/// v19 (Unison Buddy): the tour's one new card and its wording.
@Suite("v19 tour 18 – Thalia begleitet")
struct V19BuddyTourTests {
    @Test func buddyStep() {
        #expect(ThaliaTour.version == 18)
        for catalog in [ThaliaTour.catalog(healthShare: false), ThaliaTour.catalog(healthShare: true)] {
            #expect(catalog.problems().isEmpty)
            // Someone who took the 1.17 tour gets just this card.
            #expect(catalog.steps(newerThan: 17).map(\.id) == ["whats-new", "buddy", "finish"])
        }
        let step = ThaliaTour.catalog.allSteps.first { $0.id == "buddy" }
        #expect(step?.since == 18)
        #expect(step?.body.contains("„Ruhig“") == true && step?.macBody.contains("(⌘,)") == true)
        // Right after "paper" (Darstellung), before "connected-apps".
        let ids = ThaliaTour.catalog.allSteps.map(\.id)
        if let paper = ids.firstIndex(of: "paper"), let buddy = ids.firstIndex(of: "buddy") {
            #expect(buddy == paper + 1)
        } else {
            Issue.record("paper or buddy missing")
        }
    }
}
