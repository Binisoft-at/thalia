import Foundation
import Testing
@testable import ThaliaCore

/// Kv12 wave 2 (A5): without a profile record – and with one saved in Einstellungen from today's values – every call
/// site that now asks `TrackingRules` answers exactly as before.
@Suite struct OnbRulesLegacyTests {
    private let today = DayKey(year: 2026, month: 11, day: 4)

    private func onbRulesMarks(_ doc: PlanCSV.Document) -> [String: Mark] {
        var marks: [String: Mark] = [:]
        for mark in doc.marks { if let m = mark.mark { marks[WeekData.markKey(mark.itemCode, mark.day)] = m } }
        return marks
    }

    /// The rule as it was before the profile: goal 3 without 3.1, none when an item of the week has its own day rule.
    private func onbRulesOldWorkCategories(items: [ItemRecord], categories: [CategoryRecord]) -> Set<String> {
        let explicit = items.contains { $0.dayRule != .auto }
        return explicit ? [] : Set(categories.filter { $0.goalKey == "3" && $0.key != "3.1" }.map(\.key))
    }

    @Test func templateWeekScoresTheSameWithoutAndWithTheLegacyProfile() {
        let doc = Demo.content(today: today, history: false).document
        let items = doc.items.filter { $0.week == today.week }
        let marks = onbRulesMarks(doc)
        let free: Set<DayKey> = [today.week.day(.saturday), today.week.day(.sunday)]
        let before = WeekData(week: today.week, goals: doc.goals, categories: doc.categories, items: items, marks: marks, workFreeDays: free)
        let none = WeekData(week: today.week, goals: doc.goals, categories: doc.categories, items: items, marks: marks, workFreeDays: free,
                            tracking: .legacy)
        // Saved once in „Mein Tracking“ without a change: origin settings, the legacy work rule.
        let saved = WeekData(week: today.week, goals: doc.goals, categories: doc.categories, items: items, marks: marks, workFreeDays: free,
                             tracking: TrackingRules(profile: .legacy))
        let expected = onbRulesOldWorkCategories(items: items, categories: doc.categories)
        #expect(before.workCategories == expected)
        #expect(none.workCategories == expected)
        #expect(saved.workCategories == expected)
        for item in items {
            #expect(none.plannedDays(item) == before.plannedDays(item), "\(item.code)")
            #expect(saved.plannedDays(item) == before.plannedDays(item), "\(item.code)")
        }
        let score = Scorer.score(before)
        #expect(Scorer.score(none).overall == score.overall)
        #expect(Scorer.score(saved).overall == score.overall)
        #expect(Scorer.score(saved).goalsScored == score.goalsScored)
    }

    @Test func templateCategoriesCountAsWorkUnderGoalThree() {
        let rules = TrackingRules.legacy
        let work = rules.workCategoryKeys(Template.categories)
        #expect(work == Set(Template.categories.filter { $0.goalKey == "3" && $0.key != "3.1" }.map(\.key)))
        #expect(WeekData.workCategories(items: [], categories: Template.categories) == work)
        #expect(WeekData.workCategories(items: [], categories: Template.categories, tracking: TrackingRules(profile: .legacy)) == work)
        // The power-hours entry under every category of goal 3 – the morning routine included, as before.
        #expect(rules.offersPowerHours(categoryKey: "3.1", goalKey: "3"))
        #expect(rules.offersPowerHours(categoryKey: "3.2", goalKey: "3"))
        #expect(!rules.offersPowerHours(categoryKey: "2.4", goalKey: "2"))
    }

    @Test func dayRulesStayAsTheyAreWithTheLegacyRule() {
        let doc = Demo.content(today: today, history: false).document
        let items = doc.items.filter { $0.week == today.week }
        let measures = doc.measures.filter { $0.week == today.week }
        for rules in [TrackingRules.legacy, TrackingRules(profile: .legacy)] {
            let resolved = rules.resolvingDayRules(items: items, measures: measures, categories: doc.categories)
            #expect(resolved.items == items)
            #expect(resolved.measures == measures)
        }
    }

    @Test func powerHourChipsAndSpendingAsBefore() {
        let rules = TrackingRules.legacy
        let sorted = Template.categories.sorted { CategoryRecord.sortKey($0.key).lexicographicallyPrecedes(CategoryRecord.sortKey($1.key)) }
        let business = sorted.filter { $0.goalKey == "3" && $0.key != "3.1" }.map(\.key)
        #expect(rules.powerHourChipKeys(Template.categories) == business)
        // Without business areas: the first six areas.
        let others = Template.categories.filter { $0.goalKey != "3" }
        let firstSix = others.sorted { CategoryRecord.sortKey($0.key).lexicographicallyPrecedes(CategoryRecord.sortKey($1.key)) }
            .prefix(6).map(\.key)
        #expect(rules.powerHourChipKeys(others) == Array(firstSix))
        // „Ausgaben“ goes to the first category of goal 8.
        let goalEight = sorted.first { $0.goalKey == "8" }?.key
        #expect(goalEight != nil)
        #expect(rules.spendingCategoryKey(Template.categories) == goalEight)
        #expect(TrackingRules(profile: .legacy).spendingCategoryKey(Template.categories) == goalEight)
    }

    @Test func powerHourTextsAsBefore() {
        let rules = TrackingRules.legacy
        #expect(rules.powerHourSummary(2) == "1 PH = 50 Minuten · 2 PH = 1 h 40 min")
        for amount in [0.25, 1, 1.5, 3.75] {
            let old = "1 PH = \(Format.number(Double(PowerHour.minutes))) Minuten · \(Format.powerHours(amount)) = \(Format.duration(minutes: Int(PowerHour.minutes(amount).rounded())))"
            #expect(rules.powerHourSummary(amount) == old, "\(amount)")
        }
        #expect(rules.minutes(powerHours: 3) == PowerHour.minutes(3))
        #expect(rules.usesPowerHours)
    }

    @Test func chatTextsReadChatGPTWithTodaysLink() {
        let chat = TrackingRules.legacy.chat
        #expect(chat == ChatApp.legacy)
        #expect(chat.url == ChatGPTLinkFixture.url)
        #expect(chat.openTitle == "ChatGPT öffnen")
        #expect(chat.handoffTitle == "Prompt kopieren und ChatGPT öffnen")
        #expect(chat.withTitle == "Mit ChatGPT")
        #expect(chat.inPhrase == "in ChatGPT")
        #expect(ChatApp.sentence(chat.inPhrase) + " einfügen" == "In ChatGPT einfügen")
        #expect("Plan \(chat.fromPhrase) einfügen – oder eine Woche wiederholen." == "Plan aus ChatGPT einfügen – oder eine Woche wiederholen.")
        #expect("Text \(chat.forPhrase)" == "Text für ChatGPT")
        #expect("\(chat.subject) bitten, die Woche zu korrigieren." == "ChatGPT bitten, die Woche zu korrigieren.")
        #expect("Oder hier einfügen: \(chat.wholeAnswer()) oder nur die CSV" == "Oder hier einfügen: ChatGPTs ganze Antwort oder nur die CSV")
        #expect(chat.wholeAnswer(capitalized: true) == "ChatGPTs ganze Antwort")
        #expect(TrackingRules(profile: .legacy).chat == ChatApp.legacy)
    }

    @Test func savingTheLegacyValuesUnchangedIsNoChange() {
        var profile = ThaliaProfile.legacy
        #expect(profile.hasSameChoices(as: .legacy))
        profile.modifiedAt = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(profile.hasSameChoices(as: .legacy), "stamps don't count")
        profile.usesPowerHours = false
        #expect(!profile.hasSameChoices(as: .legacy))
        var chat = ThaliaProfile.legacy
        chat.chatTarget = .claude
        #expect(!chat.hasSameChoices(as: .legacy))
        var work = ThaliaProfile.legacy
        work.workCategoryKeys = ["3.2"]
        #expect(!work.hasSameChoices(as: .legacy))
    }

    @Test func tourTextsNameTheChatAppNeutrally() {
        for step in ThaliaTour.catalog.allSteps {
            for text in [step.body, step.macBody] {
                // „Mit ChatGPT“ is the way's name for the legacy profile (pinned by the past-weeks card).
                let rest = text.replacingOccurrences(of: "„Mit ChatGPT“", with: "")
                #expect(!rest.contains("ChatGPT"), "\(step.id)")
            }
        }
    }
}

/// Today's link of "ChatGPT öffnen" (the app's `ChatGPTLink.url`).
private enum ChatGPTLinkFixture {
    static let url = URL(string: "https://chatgpt.com")
}
