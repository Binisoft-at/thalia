import Foundation
import Testing
@testable import ThaliaCore

/// Kv12 wave 2 (A5): a profile from „Thalia einrichten“ switches the call sites – work categories and day rules, the
/// power-hours, the spending goal, the chat app's wording – and the tour practises on a neutral starter week.
@Suite struct OnbRulesProfileTests {
    private let today = DayKey(year: 2026, month: 11, day: 4)

    /// Work is "2.4" only, power-hours of 60 minutes, spending under goal 5, Claude.
    private var onbRulesProfile: ThaliaProfile {
        ThaliaProfile(origin: .onboarding, workCategoryKeys: ["2.4"], usesPowerHours: true, powerHourMinutes: 60,
                      spendingGoalKey: "5", chatTarget: .claude)
    }

    private func onbRulesItems(_ week: WeekKey) -> [ItemRecord] {
        [
            ItemRecord(week: week, code: "3.2-01", categoryKey: "3.2", title: "Thema A vorbereiten"),
            ItemRecord(week: week, code: "2.4-01", categoryKey: "2.4", title: "Zehn Minuten lesen"),
            ItemRecord(week: week, code: "5-01", categoryKey: "5", title: "Belege sortieren"),
        ]
    }

    private func onbRulesMeasures(_ week: WeekKey) -> [MeasureRecord] {
        [
            MeasureRecord(week: week, code: "fokus_a", categoryKey: "2.4", title: "Fokus A", unit: "min"),
            MeasureRecord(week: week, code: "fokus_b", categoryKey: "3.2", title: "Fokus B", unit: "min"),
        ]
    }

    @Test func aProfileChoosesTheWorkCategories() {
        let week = today.week
        let saturday = week.day(.saturday)
        let items = onbRulesItems(week)
        let rules = TrackingRules(profile: onbRulesProfile)
        #expect(!rules.isLegacy && !rules.usesLegacyWorkRule)
        let legacy = WeekData(week: week, goals: Template.goals, categories: Template.categories, items: items, workFreeDays: [saturday])
        let profile = WeekData(week: week, goals: Template.goals, categories: Template.categories, items: items, workFreeDays: [saturday],
                               tracking: rules)
        #expect(legacy.workCategories.contains("3.2") && !legacy.workCategories.contains("2.4"))
        #expect(profile.workCategories == ["2.4"])
        // On a free day the legacy rule leaves out the goal-3 item; the profile leaves out the reading item instead.
        #expect(!legacy.isPlanned(items[0], on: saturday) && legacy.isPlanned(items[1], on: saturday))
        #expect(profile.isPlanned(items[0], on: saturday) && !profile.isPlanned(items[1], on: saturday))
        #expect(profile.isPlanned(items[2], on: saturday))
        // An explicit day rule in the plan: the plan says it item by item, also with a profile.
        var explicit = items
        explicit[2].dayRule = .always
        #expect(WeekData.workCategories(items: explicit, categories: Template.categories, tracking: rules).isEmpty)
    }

    @Test func resolvedDayRulesScoreLikeTheProfile() {
        let week = today.week
        let free: Set<DayKey> = [week.day(.saturday), week.day(.sunday)]
        let items = onbRulesItems(week)
        let measures = onbRulesMeasures(week)
        let rules = TrackingRules(profile: onbRulesProfile)
        let resolved = rules.resolvingDayRules(items: items, measures: measures, categories: Template.categories)
        #expect(resolved.items.allSatisfy { $0.dayRule != .auto })
        #expect(resolved.items.first { $0.code == "2.4-01" }?.dayRule == .workOnly)
        #expect(resolved.items.first { $0.code == "3.2-01" }?.dayRule == .always)
        #expect(resolved.measures.first { $0.code == "fokus_a" }?.dayRule == .workOnly)
        #expect(resolved.measures.first { $0.code == "fokus_b" }?.dayRule == .always)
        // Titles, codes and the rest stay.
        #expect(resolved.items.map(\.title) == items.map(\.title))

        var marks: [String: Mark] = [:]
        for item in items { for day in week.days { marks[WeekData.markKey(item.code, day)] = day.weekday.rawValue % 2 == 0 ? .done : .missed } }
        let withProfile = WeekData(week: week, goals: Template.goals, categories: Template.categories, items: items, marks: marks,
                                   workFreeDays: free, tracking: rules)
        // The report scores with the legacy rules – from the resolved rules it reaches the same days and score.
        let report = WeekData(week: week, goals: Template.goals, categories: Template.categories, items: resolved.items, marks: marks,
                              workFreeDays: free)
        for (original, written) in zip(items, resolved.items) {
            #expect(report.plannedDays(written) == withProfile.plannedDays(original), "\(original.code)")
        }
        #expect(Scorer.score(report).overall == Scorer.score(withProfile).overall)
        for (original, written) in zip(measures, resolved.measures) {
            #expect(Measures.isWorkMeasure(written, workCategories: report.workCategories)
                    == Measures.isWorkMeasure(original, workCategories: withProfile.workCategories), "\(original.code)")
        }
    }

    @Test func powerHoursFollowTheProfile() {
        let rules = TrackingRules(profile: onbRulesProfile)
        #expect(rules.powerHourMinutes == 60)
        #expect(rules.powerHourSummary(2) == "1 PH = 60 Minuten · 2 PH = 2 h")
        #expect(rules.powerHourChipKeys(Template.categories) == ["2.4"])
        #expect(rules.offersPowerHours(categoryKey: "2.4", goalKey: "2"))
        #expect(!rules.offersPowerHours(categoryKey: "3.2", goalKey: "3"))
        var off = onbRulesProfile
        off.usesPowerHours = false
        let without = TrackingRules(profile: off)
        #expect(!without.usesPowerHours)
        #expect(!without.offersPowerHours(categoryKey: "2.4", goalKey: "2"))
    }

    @Test func spendingFollowsTheProfile() {
        let rules = TrackingRules(profile: onbRulesProfile)
        #expect(rules.spendingCategoryKey(Template.categories) == "5")
        var none = onbRulesProfile
        none.spendingGoalKey = nil
        #expect(TrackingRules(profile: none).spendingCategoryKey(Template.categories) == nil)
    }

    @Test func chatTextsFollowTheProfile() {
        let claude = TrackingRules(profile: onbRulesProfile).chat
        #expect(claude.name == "Claude" && claude.url != nil)
        #expect(claude.handoffTitle == "Prompt kopieren und Claude öffnen")
        #expect(claude.inPhrase == "in Claude" && claude.withTitle == "Mit Claude")
        #expect(claude.wholeAnswer() == "Claudes ganze Antwort")

        var own = onbRulesProfile
        own.chatTarget = .other
        own.chatName = "Mein Chat"
        own.chatURL = "https://chat.example.org"
        let named = TrackingRules(profile: own).chat
        #expect(named.url?.absoluteString == "https://chat.example.org")
        #expect(named.wholeAnswer() == "die ganze Antwort von Mein Chat")
        #expect(named.wholeAnswer(capitalized: true) == "Die ganze Antwort von Mein Chat")
        #expect(named.forPhrase == "für Mein Chat")

        own.chatName = ""
        own.chatURL = "http://chat.example.org"
        let unnamed = TrackingRules(profile: own).chat
        #expect(unnamed.url == nil, "only https is opened")
        #expect(unnamed.isUnnamed)
        #expect(unnamed.handoffTitle == "Prompt kopieren")
        #expect(unnamed.inPhrase == "in der Chat-App" && unnamed.fromPhrase == "aus der Chat-App")
        #expect(unnamed.subject == "Die Chat-App" && unnamed.withTitle == "Mit der Chat-App")
        #expect(unnamed.wholeAnswer() == "die ganze Antwort der Chat-App")
    }

    @Test func exchangeAndExtrasCarryTheRules() {
        let week = today.week
        let rules = TrackingRules(profile: onbRulesProfile)
        let input = WeekExtras.Input(week: week, items: onbRulesItems(week), measures: onbRulesMeasures(week),
                                     categories: Template.categories, tracking: rules)
        #expect(input.tracking == rules)
        #expect(WeekExtras.Input(week: week, items: [], measures: []).tracking == .legacy)
        // Without anything from other apps, the extras are the same with either rules.
        let plain = WeekExtras.compute(WeekExtras.Input(week: week, items: onbRulesItems(week), measures: onbRulesMeasures(week),
                                                        categories: Template.categories))
        let ruled = WeekExtras.compute(input)
        #expect(plain.entries == ruled.entries && plain.work == ruled.work && plain.marks == ruled.marks)
    }

    // MARK: Neutral practice week

    @Test func neutralPracticeWeekHasItsOwnProfile() {
        let content = Demo.neutralPractice(today: today)
        let doc = content.document
        let rows = doc.records.filter { $0.key == ThaliaProfile.mainKey }
        #expect(rows.count == 1)
        let rules = TrackingRules(settings: rows.map { StoredSetting(key: $0.key, value: $0.value) })
        #expect(rules.hasProfile && !rules.isLegacy)
        #expect(rules.usesPowerHours)
        #expect(!rules.workCategoryKeys(doc.categories).isEmpty)
        #expect(rules.spendingCategoryKey(doc.categories) != nil)

        // Only this week, marks up to today, work only in work categories.
        #expect(!doc.items.isEmpty && doc.items.allSatisfy { $0.week == today.week })
        #expect(!doc.marks.isEmpty && doc.marks.allSatisfy { $0.day <= today })
        #expect(doc.marks.contains { $0.day == today } || doc.marks.contains { $0.day < today })
        #expect(!doc.work.isEmpty)
        let work = rules.workCategoryKeys(doc.categories)
        #expect(doc.work.allSatisfy { work.contains($0.categoryKey) && $0.day <= today })
        #expect(doc.entries.allSatisfy { $0.day <= today })
        #expect(content.closedDays.allSatisfy { $0 < today })
        #expect(content.closedWeeks.isEmpty)
    }

    @Test func neutralPracticeWeekIsNotTheTemplate() {
        let doc = Demo.neutralPractice(today: today).document
        let template = Demo.content(today: today, history: false).document
        #expect(Set(doc.goals.map(\.title)).isDisjoint(with: Set(Template.goals.map(\.title))))
        #expect(Set(doc.categories.map(\.title)).isDisjoint(with: Set(Template.categories.map(\.title))))
        #expect(Set(doc.items.map(\.title)).isDisjoint(with: Set(template.items.map(\.title))))
        #expect(Set(doc.work.map(\.task)).isDisjoint(with: Set(template.work.map(\.task))))
    }

    @Test func neutralPracticeWeekIsStableAndRoundTrips() {
        let a = Demo.neutralPractice(today: today).document
        let b = Demo.neutralPractice(today: today).document
        #expect(PlanCSV.export(a) == PlanCSV.export(b))
        let parsed = PlanCSV.parse(PlanCSV.export(a))
        #expect(parsed.skipped.isEmpty, "\(parsed.skipped.prefix(3))")
        #expect(parsed.items.count == a.items.count)
        #expect(parsed.marks.count == a.marks.count)
        #expect(parsed.records.contains { $0.key == ThaliaProfile.mainKey })
    }

    @Test func neutralPracticeWeekScores() {
        let content = Demo.neutralPractice(today: today)
        let doc = content.document
        let rows = doc.records.filter { $0.key == ThaliaProfile.mainKey }
        let rules = TrackingRules(settings: rows.map { StoredSetting(key: $0.key, value: $0.value) })
        var marks: [String: Mark] = [:]
        for mark in doc.marks { if let m = mark.mark { marks[WeekData.markKey(mark.itemCode, mark.day)] = m } }
        let score = Scorer.score(WeekData(week: today.week, goals: doc.goals, categories: doc.categories, items: doc.items, marks: marks,
                                          tracking: rules))
        let overall = score.overall ?? -1
        #expect(overall > 3 && overall <= 10, "\(overall)")
        // Every weekday of the week until today has something to mark.
        for day in today.week.days where day <= today {
            #expect(doc.items.contains { $0.applies(on: day) }, "\(day)")
        }
    }
}
