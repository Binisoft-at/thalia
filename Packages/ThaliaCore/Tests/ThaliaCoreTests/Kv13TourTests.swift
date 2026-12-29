import Foundation
import Testing
@testable import ThaliaCore

/// Kv13 (1.21, tour 22): the two new cards „Rückmeldung per Link“ and „Thalia fragen“ – their place, the app's words and
/// the tour wording.
@Suite("Kv13 tour 22")
struct Kv13Tour22Tests {
    @Test func newCardsAndPlace() throws {
        // Kv14: tour 23 adds „Testnotizen“ after these cards (Kv14TestNotesTests).
        #expect(ThaliaTour.version >= 22)
        for catalog in [ThaliaTour.catalog(healthShare: false), ThaliaTour.catalog(healthShare: true)] {
            #expect(catalog.problems().isEmpty)
            // Someone who took tour 21 gets just these cards (and the tour-23 card, Kv14TestNotesTests).
            #expect(catalog.steps(newerThan: 21).filter { $0.since <= 22 }.map(\.id) == ["whats-new", "feedback-link", "ai-chat", "plan-coming", "finish"])
        }
        // Right after „Teilen und Rechenschaft“, in this order.
        let ids = ThaliaTour.catalog.allSteps.map(\.id)
        let sharing = try #require(ids.firstIndex(of: "sharing"))
        #expect(ids.firstIndex(of: "feedback-link") == sharing + 1 && ids.firstIndex(of: "ai-chat") == sharing + 2)
        #expect(ids.firstIndex(of: "plan-coming") == sharing + 3)
        #expect(ids.last == "finish")
    }

    @Test func feedbackLinkUsesTheAppsWords() throws {
        let step = try #require(ThaliaTour.catalog.allSteps.first { $0.id == "feedback-link" })
        #expect(step.since == 22 && step.title == "Rückmeldung per Link")
        for phrase in ["„Rückmeldung per Link“", "„Person hinzufügen“", "„Link schicken“", "„In Thalia öffnen“",
                       "„Antworten“", "„Fragen und Wertung bearbeiten“", "„Zählt in die Wochennote“", "50 %",
                       "nach dem Wochenabschluss"] {
            #expect(step.body.contains(phrase), "\(phrase)")
            #expect(step.macBody.contains(phrase), "\(phrase)")
        }
        #expect(step.body.hasPrefix("Einstellungen → „Teilen und Rechenschaft“"))
        #expect(step.macBody.hasPrefix("Ablage → „Teilen und Rechenschaft…“"))
    }

    @Test func chatUsesTheAppsWords() throws {
        let step = try #require(ThaliaTour.catalog.allSteps.first { $0.id == "ai-chat" })
        #expect(step.since == 22 && step.title == "Thalia fragen")
        for phrase in ["„Thalia fragen…“", "„Ansehen…“", "„Importieren“", "„Neuer Chat“", "„Thalia-Analyse“",
                       "„Analyse erstellen“", "„KI (Claude)“", "„Nach jedem Wochenabschluss automatisch“"] {
            #expect(step.body.contains(phrase), "\(phrase)")
            #expect(step.macBody.contains(phrase), "\(phrase)")
        }
        #expect(step.body.hasPrefix("Heute → ⋯ oder Woche → ⋯") && step.macBody.hasPrefix("Ablage → „Thalia fragen…“"))
    }

    @Test func comingWeekUsesTheAppsWords() throws {
        let step = try #require(ThaliaTour.catalog.allSteps.first { $0.id == "plan-coming" })
        #expect(step.since == 22)
        for phrase in ["„Woche mit Thalia planen“", "„Kommende Woche“", "„Bisher“", "„Änderungen für diese Woche“",
                       "„Arbeitszeit und Projekte planen“", "Ergebnisse/Targets", "„Verteilt“", "„Namen und Einheiten…“"] {
            #expect(step.body.contains(phrase), "\(phrase)")
            #expect(step.macBody.contains(phrase), "\(phrase)")
        }
    }

    @Test func tourWording() {
        for step in ThaliaTour.catalog.allSteps where step.since == 22 {
            for text in [step.body, step.macBody] {
                #expect(!text.contains(" du ") && !text.contains("Du ") && !text.contains("dein") && !text.contains("Dein"), "\(step.id)")
                #expect(!text.contains("iPhone") && !text.contains("iPad") && !text.contains("Apple Watch"), "\(step.id)")
            }
        }
    }
}
