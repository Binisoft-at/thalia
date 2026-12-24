import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 2, spec "Core" 5 and 6: the planning prompt for a profile from "Thalia einrichten" (only what the person uses:
// power-hours with their minutes, connected apps, spending), and the import's goal-count warning against the app's own
// number of goals. Neutral sample structure only.

enum OnbPromptProfileFixture {
    static let week = WeekKey(year: 2027, week: 6)
    static let goals = [GoalRecord(key: "1", title: "Fitness"), GoalRecord(key: "2", title: "Lesen"), GoalRecord(key: "3", title: "Projekt")]
    static let categories = [CategoryRecord(key: "1.1", goalKey: "1", title: "Bewegung"), CategoryRecord(key: "2.1", goalKey: "2", title: "Bücher"),
                             CategoryRecord(key: "3.1", goalKey: "3", title: "Projekt A")]

    static func rules(powerHours: Bool = true, minutes: Int = 45, spending: String? = "2") -> TrackingRules {
        TrackingRules(profile: ThaliaProfile(name: "Sam", origin: .onboarding, workCategoryKeys: ["3.1"], usesPowerHours: powerHours,
                                             powerHourMinutes: minutes, spendingGoalKey: spending))
    }

    static func prompt(_ rules: TrackingRules, appLinks: [ExchangeLinkOffer] = [], connected: Set<String> = []) -> String {
        PlanPrompt.text(for: week, goals: goals, categories: categories, measures: [], lastWeekReport: nil, appLinks: appLinks,
                        tracking: rules, connectedApps: connected)
    }

    /// Section A only (the principles, the format, the example) – section C lists the sources by their labels.
    static func sectionA(_ text: String) -> String {
        text.components(separatedBy: "## B. Planbasis").first ?? text
    }

    static let appNames = ["Theo", "Finn", "George", "Nina", "Serena"]
}

@Suite("Kv12 onboarding: the planning prompt follows the profile")
struct OnbPromptProfileTests {
    @Test func powerHoursWithTheProfilesMinutes() {
        let text = OnbPromptProfileFixture.prompt(OnbPromptProfileFixture.rules(minutes: 45))
        #expect(text.contains("- Arbeit in Power-Hours: 1 PH = 45 Fokusminuten."))
        #expect(!text.contains("1 PH = 50"))
        #expect(text.contains("Messwerte (measure) nur für Dinge mit einer Zahl: Power-Hours, Anzahlen"))
        #expect(text.contains("- unit (measure): PH, Stück"))
        #expect(text.contains("arbeit:3.2 = Power-Hours aus den Arbeitsblöcken dieser Kategorie"))
        #expect(text.contains("projekt_a_ph"), "the example keeps the PH measure")
        #expect(text.contains("| goal | 1, 2, 3 … | | Jahresziel | Absicht |"))
        #expect(!text.contains("1 … 10"))
    }

    @Test func withoutPowerHoursNothingAboutThem() {
        let text = OnbPromptProfileFixture.prompt(OnbPromptProfileFixture.rules(powerHours: false))
        for phrase in ["Power-Hours", "1 PH =", "PH, Stück", "arbeit:3.2", "projekt_a_ph", "8 PH", "(„An Projekt A gearbeitet“)"] {
            #expect(!text.contains(phrase), "\(phrase)")
        }
        #expect(text.contains("- unit (measure): Stück, Seiten, €, kg, h, min, Uhrzeit, %."))
        #expect(text.contains("(100 Seiten Lesen, 3 Einheiten Sport / Verein …)") && text.contains("(„Gelesen“)"))
        #expect(text.contains("(Tag mit Wert = erledigt)"))
        #expect(text.contains("- Werte aus verbundenen Apps: Was eine App liefert"))
        // The shorter example is still valid input.
        let example = PlanCSV.parse(PlanPrompt.exampleCSV(OnbPromptProfileFixture.week, powerHours: false),
                                    knownCategories: ["1.1": "a", "1.2": "b", "2.2": "c", "4": "e"])
        #expect(example.skipped.isEmpty && example.warnings.isEmpty, "\(example.skipped) \(example.warnings)")
        #expect(example.items.count == 5 && example.measures.map(\.code) == ["seiten"])
    }

    @Test func noAppIsNamedWithoutAConnection() {
        let text = OnbPromptProfileFixture.prompt(OnbPromptProfileFixture.rules())
        for name in OnbPromptProfileFixture.appNames {
            #expect(!text.contains(name), "\(name)")
            #expect(!text.contains("app:\(name.lowercased())"), "\(name)")
        }
        #expect(text.contains("app:<app>:<art>[=<ref>] = Werte aus einer verbundenen App (nur Codes aus Abschnitt C; =X zählt auch X-…)."))
        // With a spending goal but no Finn: the amounts are entered in the measure.
        #expect(text.contains("- Ausgaben: genau ein measure „Ausgaben“ in € (Tagesgrenze als target, wenn ich eine nenne) – die Beträge trage ich dort ein"))
    }

    @Test func connectedAppsBringTheirLines() {
        let offers = [
            ExchangeLinkOffer(code: "app:george:workout=tpl-1", label: "George · Workouts · Push"),
            ExchangeLinkOffer(code: "arbeit:3.1", label: "Theo · Power-Hours · Projekt A", detail: "Kategorie 3.1 Projekt A"),
        ]
        let text = OnbPromptProfileFixture.prompt(OnbPromptProfileFixture.rules(), appLinks: offers, connected: ["Finn"])
        let a = OnbPromptProfileFixture.sectionA(text)
        #expect(a.contains("Die Power-Hours kommen aus Theo:"))
        #expect(a.contains("- Ausgaben kommen aus Finn:"))
        #expect(a.contains("(z. B. app:george:workout=tpl-1 zählt Workouts, app:george:cardio=tpl-1 deren Cardio-Teile, app:theo:task erledigte Aufgaben der Kategorie; =X zählt auch X-…, z. B. app:george:workout=frei alle frei-…)"))
        #expect(!a.contains("Nina") && !a.contains("nina") && !a.contains("Serena") && !a.contains("serena"))
        #expect(text.contains("### Verbundene Apps – Quellen für link\n"))
        // Theo's power-hours line only while power-hours are on; Finn's spending line only with a spending goal.
        let noPH = OnbPromptProfileFixture.sectionA(OnbPromptProfileFixture.prompt(OnbPromptProfileFixture.rules(powerHours: false, spending: nil),
                                                                                    appLinks: offers, connected: ["finn"]))
        #expect(!noPH.contains("Die Power-Hours kommen aus Theo") && !noPH.contains("Ausgaben"))
        #expect(noPH.contains("app:theo:task erledigte Aufgaben der Kategorie"), "Theo's tasks don't need power-hours")
        // Serena and Nina by their source ids.
        let sleep = OnbPromptProfileFixture.sectionA(OnbPromptProfileFixture.prompt(OnbPromptProfileFixture.rules(), connected: ["serena", "nina"]))
        #expect(sleep.contains("(z. B. app:nina:kcal den Tageswert, app:serena:sleep_h die Schlafdauer; Serena liefert außerdem bedtime"))
        #expect(!sleep.contains("george") && !sleep.contains("Theo") && !sleep.contains("Finn"))
    }

    @Test func appsBehindTheSources() {
        let offers = [
            ExchangeLinkOffer(code: "app:finn:habit=logged", label: "Finn · Gewohnheiten · Heute eingetragen"),
            ExchangeLinkOffer(code: "arbeit:3.1", label: "Theo · Power-Hours · Projekt A"),
            ExchangeLinkOffer(code: "", label: "Theo · Power-Hours · Privat", detail: "ohne Kategorie – zählt nirgends"),
            ExchangeLinkOffer(code: "app:george:cardio=tpl-1", label: "Mein Training · Cardio"),
        ]
        #expect(PlanPrompt.appIDs(offers) == ["finn", "theo", "george"])
        #expect(PlanPrompt.appIDs([]).isEmpty)
        let parts = PlanPrompt.Parts(tracking: OnbPromptProfileFixture.rules(), appLinks: offers, connectedApps: ["Serena"])
        #expect(parts.apps == Set(["finn", "theo", "george", "serena"]))
        #expect(parts.powerHourMinutes == 45 && parts.spending == .finn && !parts.legacyGoalIDs)
        #expect(PlanPrompt.Parts(tracking: OnbPromptProfileFixture.rules(spending: nil)).spending == .off)
        #expect(PlanPrompt.Parts(tracking: OnbPromptProfileFixture.rules(minutes: 500)).powerHourMinutes == 50, "out of range reads as 50")
    }

    @Test func aNewPersonWithoutStructureGetsNoTemplate() {
        let rules = OnbPromptProfileFixture.rules()
        let text = PlanPrompt.text(for: OnbPromptProfileFixture.week, goals: [], categories: [], measures: [], lastWeekReport: nil, tracking: rules)
        #expect(text.contains("Noch keine Struktur in der App"))
        #expect(text.contains("Keine Vorwoche in der App"))
        #expect(text.hasSuffix("### Mein Rückblick und Plan für KW6:\n"))
        #expect(PlanPrompt.headings(for: OnbPromptProfileFixture.week).filter { $0 != "## E. Zeitraum-Regeln" }
            == text.components(separatedBy: "\n").filter { $0.hasPrefix("## ") })
    }
}

@Suite("Kv12 onboarding: the import compares the goals with the app's")
struct OnbPromptGoalCountTests {
    static func file(goals count: Int) -> String {
        var doc = PlanCSV.Document()
        doc.goals = (1...count).map { GoalRecord(key: String($0), title: "Ziel \($0)") }
        doc.categories = (1...count).map { CategoryRecord(key: "\($0).1", goalKey: String($0), title: "Bereich \($0)") }
        return PlanCSV.export(doc)
    }

    @Test func withoutACountTenAsAlways() {
        #expect(PlanCSV.parse(Self.file(goals: 3)).warnings == ["Die Datei hat 3 Jahresziele (bisher immer 10)."])
        #expect(PlanCSV.parse(Self.file(goals: 10)).warnings.isEmpty)
        #expect(PlanCSV.parse(Self.file(goals: 1), goalCount: nil).warnings == ["Die Datei hat 1 Jahresziel (bisher immer 10)."])
        #expect(PlanCSV.goalCountWarning(fileGoals: 0, goalCount: nil) == nil, "no goal rows, no warning")
    }

    @Test func comparedWithTheAppsGoals() {
        #expect(PlanCSV.parse(Self.file(goals: 3), goalCount: 3).warnings.isEmpty)
        #expect(PlanCSV.parse(Self.file(goals: 10), goalCount: 3).warnings == ["Die Datei hat 10 Jahresziele (in der App bisher 3)."])
        #expect(PlanCSV.parse(Self.file(goals: 4), goalCount: 0).warnings.isEmpty, "a new structure")
        #expect(PlanCSV.parse(Self.file(goals: 12), goalCount: 0).warnings.isEmpty)
        // The preview reads the same way (the import's own path with the count).
        let doc = PlanCSV.parse(Self.file(goals: 5), knownCategories: [:], knownGoals: [], goalCount: 0)
        let preview = ImportPreview(document: doc, existing: ExistingState())
        #expect(preview.document.warnings.isEmpty && preview.goals.creates == 5)
    }

    @Test func theCountACallSitePasses() {
        let owner = TrackingRules.legacy
        let person = OnbPromptProfileFixture.rules()
        #expect(PlanCSV.goalCount(storeGoals: 10, tracking: owner) == nil, "the owner: ten, as always")
        #expect(PlanCSV.goalCount(storeGoals: 0, tracking: owner) == 0, "an empty store sets up a new structure")
        #expect(PlanCSV.goalCount(storeGoals: 4, tracking: person) == 4)
        #expect(PlanCSV.goalCount(storeGoals: 0, tracking: person) == 0)
        #expect(PlanCSV.goalCount(storeGoals: 10, tracking: TrackingRules(profile: .legacy)) == nil)
    }

    @Test func anOnboardingFileWithFiveGoalsReadsWithoutNotices() {
        var draft = OnboardingDraft(today: DayKey(year: 2027, month: 1, day: 13), id: "onb-count")
        for id in ["gesundheit", "lernen", "freunde", "schlaf", "kreativ"] {
            if let starter = StarterLibrary.goal(id: id) { draft.add(starter) }
        }
        let text = OnboardingBuilder.document(draft, firstWeek: WeekKey(year: 2027, week: 2), now: Date(timeIntervalSince1970: 1_800_000_000))
        let doc = PlanCSV.parse(text, goalCount: PlanCSV.goalCount(storeGoals: 0, tracking: .legacy))
        #expect(doc.goals.count == 5)
        #expect(doc.skipped.isEmpty && doc.warnings.isEmpty, "\(doc.skipped) \(doc.warnings)")
    }
}
