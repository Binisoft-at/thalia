import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 3: "Wochenbericht per Nachricht" – plain text a messenger shows well, only the shared scope, the same
// numbers as the snapshot.

@Suite("Kv12 sharing: the week report by message")
struct SharingReportTextTests {
    @Test func theTextShowsTheSharedWeek() throws {
        let snapshot = ShrFixture.snapshot()
        let text = ShareReportText.text(snapshot)
        let lines = text.components(separatedBy: "\n")
        #expect(lines[0] == "Wochenbericht KW52 · 21.–27. Dez. – Alex")
        #expect(lines[1] == "Woche läuft (Stand Fr, 25. Dez.) · Wochenwertung \(Format.score(snapshot.score, outOf: true))")
        #expect(lines[2] == ShareReportText.legend)
        #expect(ShareReportText.subject(snapshot) == "Wochenbericht KW52 von Alex")
        // Goals, then their categories with items: count and the days so far (Saturday and Sunday are still to come).
        let fitness = try #require(snapshot.goals.first)
        #expect(text.contains("\n\nFitness – \(Format.score(fitness.score, outOf: true))\n\nBewegung – "))
        #expect(text.contains("\n• Punkt 1 – 2,5 von 6: Mo ✓ Di ✓ Mi ✗ Do ½ Fr –\n"))
        #expect(text.contains("\n• Punkt 2 – 1 von 2: Di ✓ Do ✗\n"))
        // An untouched "Nebensache" owes nothing: no count, only the days so far.
        #expect(text.contains("\n• Punkt 3 (Nebensache): Mo ○ Di ○ Mi ○ Do ○ Fr ○\n"))
        #expect(text.contains("\n• Punkt 1 – Wochenziel zu 60 %: "))
        // Measures: Health without numbers, the others as the snapshot says.
        #expect(text.contains("\nMesswerte:\n• Messwert 1: aus Apple Health – nicht geteilt\n"))
        #expect(text.contains("• Messwert 1: 60 Seiten (Ziel ≥ 100 Seiten – "))
        #expect(text.contains("\n\nWeitere Messwerte:\n• Messwert 1: Ø 2 l (Ziel ≥ 2 l pro Tag – an 1 von 2 Tagen)\n"))
        #expect(text.contains("\n\nPower-Hours: 3,5 PH\n") && text.hasSuffix("\n\nGeteilt aus Thalia\n"))
        // Plain text: no tables, headings or bold.
        #expect(!text.contains("|") && !text.contains("#") && !text.contains("**"))
        // Notes off: none of them.
        for note in ["Regen", "Ruhig bleiben", "Ausflug", "Motto", "Notizen"] { #expect(!text.contains(note), "\(note)") }
    }

    @Test func theSectionsAreTheTextsBlocks() {
        let snapshot = ShrFixture.snapshot(ShareScope(notes: true))
        let sections = ShareReportText.sections(snapshot)
        #expect(sections.map { $0.lines.joined(separator: "\n") }.joined(separator: "\n\n") + "\n" == ShareReportText.text(snapshot))
        #expect(sections.first?.kind == .head && sections.last?.kind == .footer && sections.last?.title == ShareReportText.footer)
        #expect(sections.filter { $0.kind == .goal }.map(\.title).map { $0.components(separatedBy: " – ")[0] } == ["Fitness", "Lesen", "Projekte"])
        let category = sections.first { $0.kind == .category }
        #expect(category?.title.hasPrefix("Bewegung – ") == true && category?.body.first?.hasPrefix("• Punkt 1 – ") == true)
        #expect(sections.contains { $0.kind == .motto } && sections.contains { $0.kind == .dayNotes } && sections.contains { $0.kind == .work })
        // Only the shared scope: what isn't shared is in no block (a PDF drawn from them shows no more than the text).
        let off = ShareReportText.sections(ShrFixture.snapshot(ShareScope(allGoals: false, goalKeys: ["2"], workTotals: false)))
        let all = off.flatMap(\.lines).joined(separator: "\n")
        for text in ["Fitness", "Bewegung", "Projekte", "Ruhig bleiben", "Ausflug", "Power-Hours", "9123"] { #expect(!all.contains(text), "\(text)") }
    }

    @Test func notesAndNamesWhenShared() {
        let text = ShareReportText.text(ShrFixture.snapshot(ShareScope(itemNames: true, notes: true)))
        #expect(text.contains("• Spaziergang gemacht – 2,5 von 6: "))
        #expect(text.contains("\nNotizen:\n• Mi · Spaziergang gemacht: Regen"))
        #expect(text.contains("\n\nMotto: Ruhig bleiben\n") && text.contains("\n\nNotizen zum Tag:\n• Sa: Ausflug\n"))
        #expect(text.contains("• Schritte: aus Apple Health – nicht geteilt"))
    }

    @Test func aSelectionNamesItsScore() {
        let snapshot = ShrFixture.snapshot(ShareScope(allGoals: false, goalKeys: ["2"], workTotals: false),
                                           input: ShrFixture.input(isClosed: true, today: ShrFixture.day(.sunday)))
        #expect(snapshot.score != nil)
        let text = ShareReportText.text(snapshot)
        #expect(text.contains("Wertung der geteilten Ziele") && !text.contains("Wochenwertung"))
        #expect(text.contains("\n\nLesen – ") && !text.contains("Fitness") && !text.contains("Bewegung") && !text.contains("Power-Hours"))
    }

    @Test func closedExcusedAndTrimmedWeeks() {
        let closed = ShareReportText.text(ShrFixture.snapshot(input: ShrFixture.input(isClosed: true, today: ShrFixture.day(.sunday))))
        #expect(closed.components(separatedBy: "\n")[1].hasPrefix("Woche abgeschlossen · Wochenwertung "))
        // A closed week shows its open days.
        #expect(closed.contains("• Punkt 1 – 2,5 von 6: Mo ✓ Di ✓ Mi ✗ Do ½ Fr – Sa ○ So ○\n"))
        let sick = ShrFixture.week.days.map { DayRecord(day: $0, dayType: "Krank") }
        let excused = ShareReportText.text(ShrFixture.snapshot(input: ShrFixture.input(days: sick, isClosed: true)))
        #expect(excused.contains("Woche abgeschlossen · Woche zählt nicht (krank/Urlaub)"))
        var trimmed = ShrFixture.snapshot()
        trimmed.truncated = true
        trimmed.score = nil
        let text = ShareReportText.text(trimmed)
        #expect(text.contains("noch keine Wertung") && text.contains("\n\nGekürzt: Nicht alles passte in den Bericht.\n\n"))
        // Without a name.
        trimmed.ownerName = ""
        #expect(ShareReportText.text(trimmed).hasPrefix("Wochenbericht KW52 · 21.–27. Dez.\n") && ShareReportText.subject(trimmed) == "Wochenbericht KW52")
    }
}
