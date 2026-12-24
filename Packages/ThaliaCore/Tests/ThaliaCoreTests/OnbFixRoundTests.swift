import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 2, review round: what „Mein Tracking“ changes for a record saved from the legacy values (power-hours off or
// another length, no spending goal) reaches the planning prompt; the minutes of one power-hour reach the work totals and the
// week report; without power-hours the report has no work section; the import's goal count reaches a re-read file.
// Neutral sample data only.

enum OnbFixSample {
    static let week = WeekKey(year: 2027, week: 6)
    static let goals = [GoalRecord(key: "1", title: "Fitness"), GoalRecord(key: "2", title: "Lesen"), GoalRecord(key: "3", title: "Projekt")]
    static let categories = [CategoryRecord(key: "1.1", goalKey: "1", title: "Bewegung"), CategoryRecord(key: "2.1", goalKey: "2", title: "Bücher"),
                             CategoryRecord(key: "3.2", goalKey: "3", title: "Projekt A")]

    /// The record „Mein Tracking“ saves from the legacy values, with `change` applied.
    static func settings(_ change: (inout ThaliaProfile) -> Void) -> TrackingRules {
        var profile = ThaliaProfile.legacy
        change(&profile)
        return TrackingRules(profile: profile)
    }

    static func prompt(_ rules: TrackingRules, report: String? = nil) -> String {
        PlanPrompt.text(for: week, goals: goals, categories: categories, measures: [], lastWeekReport: report, tracking: rules)
    }

    static func work(_ powerHours: Double) -> [WorkRecord] {
        [WorkRecord(id: "w1", day: week.monday, categoryKey: "3.2", task: "Projekt A", powerHours: powerHours)]
    }

    static func report(_ rules: TrackingRules, work: [WorkRecord]) -> String {
        WeekReport.markdown(WeekReportInput(week: WeekRecord(week: week), goals: goals, categories: categories, items: [], measures: [],
                                            marks: [], work: work, today: week.monday, tracking: rules))
    }

    static let phPrinciple = "- Arbeit in Power-Hours: 1 PH = "
}

@Suite("Kv12 onboarding: review round – settings profile, power-hour minutes, report, goal count")
struct OnbFixPromptTests {
    @Test func aSettingsRecordWithoutPowerHoursLeavesThemOut() {
        let rules = OnbFixSample.settings { $0.usesPowerHours = false }
        #expect(rules.isLegacy)
        let parts = PlanPrompt.Parts(tracking: rules)
        #expect(parts.powerHourMinutes == nil)
        #expect(parts.spending == .finn && parts.apps == nil && parts.legacyGoalIDs, "the rest stays the owner's")
        let text = OnbFixSample.prompt(rules)
        #expect(!text.contains(OnbFixSample.phPrinciple))
        #expect(!text.contains("(„An Projekt A gearbeitet“)"), "the progress example without power-hours")
        #expect(!text.contains("arbeit:3.2 = Power-Hours"))
        #expect(text.contains("| goal | 1 … 10 | | Jahresziel | Absicht |"), "the owner's goal ids stay")
        #expect(text.contains("- Ausgaben kommen aus Finn:"))
    }

    @Test func aSettingsRecordWithAnotherLengthSaysIt() {
        let text = OnbFixSample.prompt(OnbFixSample.settings { $0.powerHourMinutes = 30 })
        #expect(text.contains(OnbFixSample.phPrinciple + "30 Fokusminuten."))
        #expect(!text.contains(OnbFixSample.phPrinciple + "50"))
    }

    @Test func aSettingsRecordWithoutSpendingGoalHasNoSpendingLine() {
        let rules = OnbFixSample.settings { $0.spendingGoalKey = nil }
        #expect(PlanPrompt.Parts(tracking: rules).spending == .off)
        let text = OnbFixSample.prompt(rules)
        #expect(!text.contains("- Ausgaben kommen aus Finn:"))
        #expect(!text.contains("- Ausgaben: genau ein measure"))
        #expect(text.contains(OnbFixSample.phPrinciple + "50 Fokusminuten."))
    }

    @Test func anUnchangedSettingsRecordIsTheLegacyPrompt() {
        let unchanged = TrackingRules(profile: .legacy)
        #expect(PlanPrompt.Parts(tracking: unchanged) == PlanPrompt.Parts.legacy)
        #expect(OnbFixSample.prompt(unchanged) == OnbFixSample.prompt(.legacy))
    }
}

@Suite("Kv12 onboarding: review round – minutes of one power-hour")
struct OnbFixWorkTests {
    @Test func workTotalsUseTheMinutes() {
        let legacy = WorkTotals(OnbFixSample.work(4))
        #expect(legacy.minutesPerPowerHour == 50)
        #expect(legacy.explanation == "4 PH × 50 min = 3 h 20 min netto")
        let short = WorkTotals(OnbFixSample.work(4), minutesPerPowerHour: 25)
        #expect(short.netMinutes == 100)
        #expect(short.explanation == "4 PH × 25 min = 1 h 40 min netto")
        #expect(short.shortText == legacy.shortText)
        #expect(WorkTotals.byCategory(OnbFixSample.work(2), minutesPerPowerHour: 30)["3.2"]?.netMinutes == 60)
        #expect(WorkTotals().explanation == "Keine Arbeit erfasst.")
    }

    @Test func theReportsWorkSectionFollowsTheProfile() {
        let legacy = OnbFixSample.report(.legacy, work: OnbFixSample.work(4))
        #expect(legacy.contains("## Arbeit (Power-Hours, 1 PH = 50 min)\n4 PH × 50 min = 3 h 20 min netto"))
        #expect(OnbFixSample.report(.legacy, work: []).contains("## Arbeit (Power-Hours, 1 PH = 50 min)\nKeine Arbeit erfasst."),
                "the owner's report keeps the section without work")
        let person = TrackingRules(profile: ThaliaProfile(name: "Sam", origin: .onboarding, workCategoryKeys: ["3.2"], powerHourMinutes: 25))
        #expect(OnbFixSample.report(person, work: OnbFixSample.work(4)).contains("## Arbeit (Power-Hours, 1 PH = 25 min)\n4 PH × 25 min = 1 h 40 min netto"))
    }

    @Test func withoutPowerHoursTheReportHasNoWorkSection() {
        let off = TrackingRules(profile: ThaliaProfile(name: "Sam", origin: .onboarding, usesPowerHours: false))
        let report = OnbFixSample.report(off, work: [])
        for phrase in ["## Arbeit", "Power-Hours", "Keine Arbeit erfasst."] {
            #expect(!report.contains(phrase), "\(phrase)")
        }
        #expect(report.contains("## Tage"))
        // Work that was recorded anyway (before switching off, or from a connected app) stays in the report.
        #expect(OnbFixSample.report(off, work: OnbFixSample.work(2)).contains("## Arbeit (Power-Hours, 1 PH = 50 min)"))
        // The whole prompt with that report: no power-hours anywhere.
        let text = OnbFixSample.prompt(off, report: report)
        for phrase in ["Power-Hours", "1 PH =", "arbeit:3.2"] {
            #expect(!text.contains(phrase), "\(phrase)")
        }
    }
}

@Suite("Kv12 onboarding: review round – the goal count of a re-read file")
struct OnbFixGoalCountTests {
    static func fiveGoalFile() -> String {
        var draft = OnboardingDraft(today: DayKey(year: 2027, month: 1, day: 13), id: "onb-fix-count")
        for id in ["gesundheit", "lernen", "freunde", "schlaf", "kreativ"] {
            if let starter = StarterLibrary.goal(id: id) { _ = draft.add(starter) }
        }
        return OnboardingBuilder.document(draft, firstWeek: WeekKey(year: 2027, week: 2), now: Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func importPreviewFromTextTakesTheCount() {
        let text = OnbFixGoalCountTests.fiveGoalFile()
        let owner = ImportPreview(text: text, existing: ExistingState())
        #expect(owner.document.warnings.contains("Die Datei hat 5 Jahresziele (bisher immer 10)."), "nil: as before")
        let person = ImportPreview(text: text, existing: ExistingState(), goalCount: 5)
        #expect(!person.document.warnings.contains { $0.hasPrefix("Die Datei hat") }, "\(person.document.warnings)")
        let other = ImportPreview(text: text, existing: ExistingState(), goalCount: 4)
        #expect(other.document.warnings.contains("Die Datei hat 5 Jahresziele (in der App bisher 4)."))
    }
}
