import Foundation
import Testing
@testable import ThaliaCore

/// Kv13: „Arbeitszeit und Projekte“ – available hours (typed in plus units × factor), what is given to projects, the
/// texts, the stored JSON and how it carries over as a form field. Made-up names and numbers only.
@Suite("Kv13 work budget")
struct WorkBudgetTests {
    private var sample: WorkBudget {
        let course = WorkBudget.Units(id: "kurs", label: "Kurs-Einheiten", count: 8, hoursPerUnit: 0.6, hoursLabel: "Kurs-PH")
        return WorkBudget(directHours: 20, unitsTitle: "Kurse",
                          units: [WorkBudget.Units(id: "gehalten", label: "Gehaltene Kurse", count: 6), course],
                          projects: [
                              WorkBudget.Project(id: "a", title: "Website", targets: "Startseite live\nTexte fertig",
                                                 hours: [WorkBudget.directID: 10, "kurs": 2]),
                              WorkBudget.Project(id: "b", title: "Buchhaltung", hours: [WorkBudget.directID: 8]),
                          ])
    }

    @Test func availableGivenFree() {
        let budget = sample
        // 8 units × 0,6 = 4,8 PH, exactly (no 4,800000000000001); counted-only units give no hours.
        #expect(budget.hourKinds.map(\.id) == [WorkBudget.directID, "kurs"])
        #expect(budget.hourKinds.map(\.label) == ["Fokus-PH", "Kurs-PH"])
        #expect(budget.hourKinds.last?.available == 4.8)
        #expect(budget.totalAvailable == 24.8)
        #expect(budget.assigned(WorkBudget.directID) == 18 && budget.assigned("kurs") == 2)
        #expect(budget.totalAssigned == 20 && budget.totalFree == 4.8)
        #expect(budget.free("kurs") == 2.8 && !budget.isOverbooked)
        var over = budget
        over.projects[1].hours[WorkBudget.directID] = 12
        #expect(over.isOverbooked && over.free(WorkBudget.directID) == -2)
    }

    @Test func texts() {
        let budget = sample
        #expect(budget.summary == "24,8 PH verfügbar · 20 PH verteilt · 2 Projekte")
        #expect(budget.availableFormula == "Fokus-PH 20 + Kurs-PH 4,8 (8 Kurs-Einheiten × 0,6)")
        #expect(budget.totalUnits == 14)
        #expect(budget.promptLines == [
            "Verfügbare Arbeitszeit: 24,8 PH = Fokus-PH 20 + Kurs-PH 4,8 (8 Kurs-Einheiten × 0,6)",
            "Kurse: 14 geplant – Gehaltene Kurse 6 · Kurs-Einheiten 8",
            "Projekt „Website“: 12 PH (Fokus-PH 10 · Kurs-PH 2) – Ergebnisse/Targets:",
            "  Startseite live",
            "  Texte fertig",
            "Projekt „Buchhaltung“: 8 PH (Fokus-PH 8)",
            "Zugewiesen: Fokus-PH 18 von 20 · Kurs-PH 2 von 4,8 · frei 4,8 PH",
        ])
        // Targets keep their nesting as typed; bullets and empty lines go.
        #expect(WorkBudget.outline("- Abgaben:\n  - Bericht\n\n\t• Folien\nTermin") == ["Abgaben:", "  Bericht", "  Folien", "Termin"])
        var single = budget
        single.units.removeFirst()
        #expect(single.totalUnits == nil && single.promptLines[1] == "Kurse: Kurs-Einheiten 8")
        // A unit kind without its own hours name.
        let plain = WorkBudget.Units(id: "x", label: "Sitzungen", count: 2, hoursPerUnit: 1.5)
        #expect(plain.hoursName == "Sitzungen in PH" && plain.hours == 3)
    }

    @Test func storedFormRoundTrip() throws {
        let budget = sample
        let text = budget.encoded
        #expect(text.hasPrefix("{") && WorkBudget.decode(text) == budget)
        // Sorted keys: the same budget is the same text.
        #expect(WorkBudget.decode(text)?.encoded == text)
        #expect(WorkBudget.decode("") == nil && WorkBudget.decode("Fokus 20") == nil)
        // A sparse value from another build still reads.
        let sparse = try #require(WorkBudget.decode(#"{"projects":[{"title":"Neu"}],"later":true}"#))
        #expect(sparse.directLabel == "Fokus-PH" && sparse.projects.map(\.title) == ["Neu"] && sparse.units.isEmpty)
    }

    @Test func numbersAndStarter() {
        #expect(WorkBudget.number("0,6") == 0.6 && WorkBudget.number("0.6") == 0.6 && WorkBudget.number("1.234,5") == 1234.5)
        #expect(WorkBudget.number("") == nil && WorkBudget.number("abc") == nil && WorkBudget.number("-3") == 0)
        #expect(WorkBudget.text(4.8) == "4,8" && WorkBudget.text(20) == "20")
        let starter = WorkBudget.starter(projects: ["Website", " Website ", "", "Buchhaltung"])
        #expect(starter.projects.map(\.title) == ["Website", "Buchhaltung"] && starter.directHours == nil)
        #expect(WorkBudget.starter(projects: []).projects.map(\.title) == ["Projekt 1"])
    }

    @Test func carriesOverAsAFormField() throws {
        let field = PlanFormSection.Field(id: "arbeitszeit", label: PlanFormSection.FieldKind.budget.label, kind: .budget)
        #expect(field.kind == .budget && field.carry == .previousWeek && field.label == "Arbeitszeit und Projekte")
        let section = PlanFormSection(title: "Arbeit", goalKey: "3", formFields: [field])
        let week = WeekKey(year: 2026, week: 52)
        var earlier = PlanFormAnswers(week: week, sectionID: section.id)
        earlier.values[field.id] = .value(sample.encoded)
        let resolved = try #require(PlanForm.resolve(section: section, week: week.adding(weeks: 1), answers: [earlier]).first)
        #expect(resolved.origin == .carried(from: week) && WorkBudget.decode(resolved.value) == sample)
        // The prompt shows the budget as its lines, marked as carried over.
        let lines = WeekPlanningText.fieldLines(resolved)
        #expect(lines.first == "- Arbeitszeit und Projekte (wie KW52):")
        #expect(lines.dropFirst().first == "  - Verfügbare Arbeitszeit: 24,8 PH = Fokus-PH 20 + Kurs-PH 4,8 (8 Kurs-Einheiten × 0,6)")
        #expect(lines.count == 1 + sample.promptLines.count)
        #expect(lines.contains("  - Projekt „Website“: 12 PH (Fokus-PH 10 · Kurs-PH 2) – Ergebnisse/Targets:"))
        #expect(lines.contains("    - Startseite live"))
        // A pasted weekly note never writes into it.
        let pasted = WeekNoteImport.Field(label: "Arbeitszeit", kind: .text, state: .value, value: "20", text: "20")
        #expect(pasted.entry(kind: .budget) == nil)
    }
}
