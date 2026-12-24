import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 2, spec "Core" 5: the planning prompt for the owner (no profile record = the legacy profile) stays byte for
// byte what it was before the prompt learned about profiles. The fingerprints below were taken from the prompt as it was
// built before that change, for the demo store (`Demo.content`, which is what `-Demo` launches show) with every section
// filled, for the Template fallback the store uses without goals, and for an empty store.

enum OnbPromptPin {
    static let today = DayKey(year: 2026, month: 11, day: 18)
    static var source: WeekKey { today.week }
    static var target: WeekKey { today.week.adding(weeks: 1) }

    /// FNV-1a (64 bit) of the UTF-8 bytes, hex – the same on every platform.
    static func fingerprint(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }

    /// The connected apps' sources as the store finds them in the inbox (neutral group names).
    static let appLinks: [ExchangeLinkOffer] = [
        ExchangeLinkOffer(code: "app:finn:habit=logged", label: "Finn · Gewohnheiten · Heute eingetragen"),
        ExchangeLinkOffer(code: "app:george:workout=tpl-1", label: "George · Workouts · Push"),
        ExchangeLinkOffer(code: "arbeit:3.2", label: "Theo · Power-Hours · Projekt A", detail: "Kategorie 3.2 Projekt A"),
    ]

    static let results = [GoalResultLine(goalKey: "5", goalTitle: "Lesen", title: "Bücher gelesen", text: "3 von 10", status: "auf Kurs")]

    /// The demo store's prompt for next week, as `TrackerStore.planningPrompt` assembles it: the structure, the source
    /// week's measures, report, change, plan and trend, results, a set day, the plan basis, a period rule, the sources.
    static func demoPrompt(tracking: TrackingRules? = nil, own: String? = nil) -> String {
        let content = Demo.content(today: today)
        let doc = content.document
        let week = doc.weeks.first { $0.week == source } ?? WeekRecord(week: source)
        let input = WeekReportInput(week: week, goals: doc.goals, categories: doc.categories, items: doc.items, measures: doc.measures,
                                    marks: doc.marks, days: doc.days, entries: doc.entries, work: doc.work, notes: doc.notes,
                                    reviews: doc.reviews, closedDays: Set(content.closedDays), isClosed: false, today: today)
        let report = WeekReport.markdown(input)
        let measures = doc.measures.filter { $0.week == source }
        let change = PlanChangeRecord(week: source, kind: .added, target: .measure, code: "plank", title: "Plank", detail: "min, ≥3 pro Tag",
                                      carryOver: true)
        let currentPlan = PlanCSV.export(doc.planOnly(week: source))
        let trend = ["KW44: Wertung 6,8 · 20 von 24 PH", "KW45: Wertung 7,0 · 22 von 24 PH", "KW46: Wertung 7,1 · 21 von 24 PH",
                     "KW47: Wertung –"]
        let setDays = [DayRecord(day: target.day(.friday), dayType: "Urlaub", note: "Ausflug")]
        let basis = "### Regeln\n- Lauftreff Dienstag 18:00."
        let ruleLines = ["r-lesen-q1 Lesen (1.1.–31.3.): bisher 0 Verstöße"]
        if let tracking {
            return PlanPrompt.text(for: target, goals: doc.goals, categories: doc.categories, measures: measures, lastWeekReport: report,
                                   changes: [change], currentPlan: currentPlan, currentPlanWeek: source, trend: trend, results: results,
                                   setDays: setDays, basis: basis, ruleLines: ruleLines, appLinks: appLinks, own: own, tracking: tracking)
        }
        return PlanPrompt.text(for: target, goals: doc.goals, categories: doc.categories, measures: measures, lastWeekReport: report,
                               changes: [change], currentPlan: currentPlan, currentPlanWeek: source, trend: trend, results: results,
                               setDays: setDays, basis: basis, ruleLines: ruleLines, appLinks: appLinks, own: own)
    }

    /// The store without goals: the Template fallback, nothing else.
    static func templatePrompt(tracking: TrackingRules? = nil) -> String {
        if let tracking {
            return PlanPrompt.text(for: target, goals: Template.goals, categories: Template.categories, measures: [], lastWeekReport: nil,
                                   tracking: tracking)
        }
        return PlanPrompt.text(for: target, goals: Template.goals, categories: Template.categories, measures: [], lastWeekReport: nil)
    }

    /// No structure at all.
    static func emptyPrompt(tracking: TrackingRules? = nil) -> String {
        if let tracking {
            return PlanPrompt.text(for: target, goals: [], categories: [], measures: [], lastWeekReport: nil, tracking: tracking)
        }
        return PlanPrompt.text(for: target, goals: [], categories: [], measures: [], lastWeekReport: nil)
    }

    /// Taken from the prompt before profiles existed (length in UTF-8 bytes, fingerprint).
    static let demo = (bytes: 27_081, fingerprint: "fbd4bd404460cbaf")
    static let demoOwn = (bytes: 27_117, fingerprint: "4b6bda73a4961a74")
    static let template = (bytes: 11_436, fingerprint: "c5fd3f2027bb124d")
    static let empty = (bytes: 10_913, fingerprint: "92adc402989910f6")

    /// Every way to be the legacy profile: none given, no record, a record in the trash, the record Einstellungen saves
    /// from the legacy values – also after changing values there that the prompt doesn't name (the chat app, the planning
    /// way, the work choice; origin "settings" keeps the owner's prompt). Power-hours off, another length or no spending
    /// goal do change it (`OnbFixPromptTests`).
    static var legacyRules: [TrackingRules] {
        var changed = ThaliaProfile.legacy
        changed.chatTarget = .claude
        changed.planningMethod = .manual
        changed.workCategoryKeys = ["3.2"]
        let trashed = ThaliaProfile(name: "Sam", origin: .onboarding, usesPowerHours: false, deletedAt: Date(timeIntervalSince1970: 1_800_000_000))
        return [.legacy, TrackingRules(profile: nil), TrackingRules(profile: .legacy), TrackingRules(profile: changed),
                TrackingRules(profile: trashed), TrackingRules(settings: [])]
    }
}

@Suite("Kv12 onboarding: the owner's planning prompt is unchanged")
struct OnbPromptLegacyTests {
    @Test func demoStorePromptIsPinned() {
        let text = OnbPromptPin.demoPrompt()
        #expect(text.utf8.count == OnbPromptPin.demo.bytes)
        #expect(OnbPromptPin.fingerprint(text) == OnbPromptPin.demo.fingerprint)
        let own = OnbPromptPin.demoPrompt(own: "Lauftreff Dienstag, sonst wie KW47.")
        #expect(own.utf8.count == OnbPromptPin.demoOwn.bytes)
        #expect(OnbPromptPin.fingerprint(own) == OnbPromptPin.demoOwn.fingerprint)
    }

    @Test func templateFallbackAndEmptyStoreArePinned() {
        let template = OnbPromptPin.templatePrompt()
        #expect(template.utf8.count == OnbPromptPin.template.bytes)
        #expect(OnbPromptPin.fingerprint(template) == OnbPromptPin.template.fingerprint)
        let empty = OnbPromptPin.emptyPrompt()
        #expect(empty.utf8.count == OnbPromptPin.empty.bytes)
        #expect(OnbPromptPin.fingerprint(empty) == OnbPromptPin.empty.fingerprint)
    }

    @Test func everyLegacyProfileGivesTheSameBytes() {
        let demo = OnbPromptPin.demoPrompt()
        let template = OnbPromptPin.templatePrompt()
        let empty = OnbPromptPin.emptyPrompt()
        for rules in OnbPromptPin.legacyRules {
            #expect(rules.isLegacy)
            #expect(OnbPromptPin.demoPrompt(tracking: rules) == demo)
            #expect(OnbPromptPin.templatePrompt(tracking: rules) == template)
            #expect(OnbPromptPin.emptyPrompt(tracking: rules) == empty)
        }
        // The connected apps don't change the owner's prompt either.
        let content = Demo.content(today: OnbPromptPin.today)
        let plain = PlanPrompt.text(for: OnbPromptPin.target, goals: content.document.goals, categories: content.document.categories,
                                    measures: [], lastWeekReport: nil)
        let withApps = PlanPrompt.text(for: OnbPromptPin.target, goals: content.document.goals, categories: content.document.categories,
                                       measures: [], lastWeekReport: nil, tracking: .legacy, connectedApps: ["finn"])
        #expect(plain == withApps)
    }

    @Test func legacyPartsAreTodaysLines() {
        #expect(PlanPrompt.Parts(tracking: .legacy) == PlanPrompt.Parts.legacy)
        #expect(PlanPrompt.principles == PlanPrompt.principleLines(.legacy))
        #expect(PlanPrompt.principles.count == 21)
        #expect(PlanPrompt.principles.contains("- Arbeit in Power-Hours: 1 PH = 50 Fokusminuten. Arbeitsbudgets (Power-Hours je Bereich) setzen meine Angaben für die Woche; ohne Angabe gilt der Ausgangsplan. Wochenziele pro Bereich als measure mit link arbeit:<Kategorie> und period woche."))
        #expect(PlanPrompt.principles.contains { $0.hasPrefix("- Ausgaben kommen aus Finn:") })
        #expect(PlanPrompt.principles.contains { $0.hasSuffix("Die Power-Hours kommen aus Theo: Wochenziele je Bereich bleiben measure mit link arbeit:<Kategorie>, keine Punkte zum Erfassen von Arbeitszeit.") })
        #expect(PlanPrompt.exampleCSV(OnbPromptPin.target) == PlanPrompt.exampleCSV(OnbPromptPin.target, powerHours: true))
    }
}
