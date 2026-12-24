import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 2 (Core 4): the onboarding's draft built into a plan file for the existing import and into the records
// (profile, plan basis, goal year). Every starter goal and every tracking kind reads without skipped rows or warnings;
// applied to an empty store it creates what the draft says. Neutral sample data only.

enum OnbCoreBuildFixture {
    static let today = DayKey(year: 2026, month: 12, day: 24)
    static let week = DayKey(year: 2026, month: 12, day: 28).week
    static let now = Date(timeIntervalSince1970: 1_798_000_000)

    /// The warning about the number of goals ("bisher immer 10") – the app's plan files always had ten; a draft with
    /// another number gets it until the import knows about own goal counts.
    static func isGoalCountWarning(_ text: String) -> Bool { text.contains("bisher immer 10") }

    static func parse(_ text: String) -> PlanCSV.Document { PlanCSV.parse(text) }

    /// The app's state after an import of `doc` (like the store keeps it).
    static func state(from doc: PlanCSV.Document) -> ExistingState {
        var state = ExistingState()
        for goal in doc.goals { state.goals[goal.key] = goal }
        for category in doc.categories { state.categories[category.key] = category }
        for week in doc.weeks { state.weeks[week.week.string] = week }
        for day in doc.days { state.days[day.day.string] = day }
        for item in doc.items { state.items[item.key] = item }
        for measure in doc.measures { state.measures[measure.key] = measure }
        for row in doc.records { state.records[row.key] = row }
        return state
    }

    /// A draft with every starter goal from `starters` (all their trackers chosen), filled up to ten goals with own ones.
    static func draft(_ starters: [StarterGoal], allOn: Bool = true, filler: Int = 10) -> OnboardingDraft {
        var draft = OnboardingDraft(today: today, id: "onb-test")
        for starter in starters { draft.add(starter) }
        var number = 1
        while draft.goals.count < filler {
            draft.addGoal(title: "Eigenes Ziel \(number)")
            number += 1
        }
        if allOn {
            for g in draft.goals.indices {
                for c in draft.goals[g].categories.indices {
                    for t in draft.goals[g].categories[c].trackers.indices { draft.goals[g].categories[c].trackers[t].isOn = true }
                }
            }
        }
        return draft
    }

    /// One tracker of every kind and variant, spread over ten goals: amounts, limits and Health values by day and week,
    /// times, lists with and without a daily amount, results of every kind, a work category with power-hours.
    static func everyKind() -> OnboardingDraft {
        var draft = OnboardingDraft(today: today, id: "onb-kinds")
        draft.name = "Sam"
        draft.usesPowerHours = true
        draft.powerHourMinutes = 45
        draft.weeklyRules = ["Sonntag bleibt frei.", "Dienstags ist Lauftreff."]
        func tracker(_ id: String, _ title: String, _ kind: TrackerKind, edit: (inout TrackerDraft) -> Void = { _ in }) -> TrackerDraft {
            var t = TrackerDraft.make(kind, title: title, id: id)
            edit(&t)
            return t
        }
        let health = HealthKind.allCases.enumerated().map { index, kind in
            tracker("h\(index)", "Gesundheitswert \(index + 1)", .appleHealth) { $0.setHealthKind(kind) }
        }
        let goals: [(String, [OnboardingDraft.Category])] = [
            ("Abhaken", [
                OnboardingDraft.Category(id: "c-abhaken", title: "Täglich", trackers: [
                    tracker("a1", "Gestreckt", .abhaken),
                    tracker("a2", "Gelaufen", .abhaken) { $0.days = DayMask([.monday, .wednesday, .friday]) },
                    tracker("a3", "Leer", .abhaken) { $0.days = DayMask(rawValue: 0) },
                ]),
                OnboardingDraft.Category(id: "c-woche", title: "Pro Woche", trackers: [
                    tracker("w1", "Schwimmen gewesen", .proWoche) { $0.timesPerWeek = 2 },
                    tracker("w2", "Am Wochenende gekocht", .proWoche) { $0.days = .weekend; $0.timesPerWeek = 1 },
                ]),
            ]),
            ("Mengen", [
                OnboardingDraft.Category(id: "c-menge", title: "Mengen", trackers: [
                    tracker("m1", "Genug getrunken", .menge) { $0.amount = 2; $0.unit = "l"; $0.measureName = "Wasser" },
                    tracker("m2", "150 Minuten bewegt", .menge) { $0.amount = 150; $0.unit = "min"; $0.perWeek = true; $0.measureName = "Bewegung" },
                    tracker("m3", "Ohne Ziel gezählt", .menge) { $0.amount = nil; $0.unit = "Stück" },
                ]),
            ]),
            ("Grenzen", [
                OnboardingDraft.Category(id: "c-limit", title: "Grenzen", trackers: [
                    tracker("l1", "Höchstens zwei Kaffee", .limit) { $0.amount = 2; $0.unit = "Tassen"; $0.measureName = "Kaffee" },
                    tracker("l2", "Wenig Bildschirm pro Woche", .limit) { $0.amount = 300; $0.unit = "min"; $0.perWeek = true; $0.measureName = "Bildschirm" },
                    tracker("l3", "Nichts Süßes", .limit) { $0.amount = 0; $0.unit = "Stück"; $0.measureName = "Süßes" },
                ]),
            ]),
            ("Zeiten", [
                OnboardingDraft.Category(id: "c-zeit", title: "Zeiten", trackers: [
                    tracker("u1", "Vor 23:00 im Bett", .uhrzeit) { $0.measureName = "Bettzeit" },
                    tracker("u2", "Nach 06:30 aufgestanden", .uhrzeit) { $0.time = "06:30"; $0.atMost = false; $0.measureName = "Aufstehen" },
                ]),
            ]),
            ("Apple Health", [OnboardingDraft.Category(id: "c-health", title: "Health", trackers: health)]),
            ("Listen", [
                OnboardingDraft.Category(id: "c-liste", title: "Lesen", trackers: [
                    tracker("li1", "Zwölf Bücher gelesen", .liste),
                    tracker("li2", "Täglich gelesen", .liste) { $0.amount = 20; $0.unit = "Seiten"; $0.measureName = "Seiten"; $0.resultTarget = 6 },
                    tracker("li3", "Kurse abgeschlossen", .liste) { $0.listKind = "Kurs"; $0.resultTarget = 2 },
                ]),
            ]),
            ("Ergebnisse", [
                OnboardingDraft.Category(id: "c-ergebnis", title: "Ergebnisse", trackers: [
                    tracker("r1", "Erste-Hilfe-Kurs gemacht", .jahresergebnis) { $0.resultKind = "check" },
                    tracker("r2", "Treffen organisiert", .jahresergebnis) { $0.resultTarget = 24; $0.resultUnit = "Treffen" },
                    tracker("r3", "Rücklage aufgebaut", .jahresergebnis) {
                        $0.resultKind = "value"; $0.resultTarget = 1000; $0.resultUnit = "€"; $0.resultStart = 0; $0.resultTitle = "Rücklage"
                    },
                    tracker("r4", "Gewicht gehalten", .jahresergebnis) { $0.resultKind = "value"; $0.resultTarget = 75; $0.atMost = true; $0.resultUnit = "kg" },
                ]),
            ]),
            ("Optional", [
                OnboardingDraft.Category(id: "c-optional", title: "Optional", trackers: [
                    tracker("o1", "Tagebuch geschrieben", .optional),
                    tracker("o2", "Abgewählt", .abhaken) { $0.isOn = false },
                    tracker("o3", "   ", .abhaken),
                ]),
            ]),
            ("Arbeit", [
                OnboardingDraft.Category(id: "c-fokus", title: "Fokus", isWork: true, powerHoursPerWeek: 10, trackers: [
                    tracker("f1", "Mails um 16:00 geschlossen", .abhaken) { $0.days = .workdays },
                ]),
                OnboardingDraft.Category(id: "c-team", title: "Team", isWork: true, trackers: [
                    tracker("t1", "Einen Kollegen gefragt", .proWoche) { $0.timesPerWeek = 2 },
                ]),
            ]),
            ("Finanzen", [
                OnboardingDraft.Category(id: "c-geld", title: "Haushalt", trackers: [tracker("g1", "Ausgaben notiert", .abhaken)]),
                OnboardingDraft.Category(id: "c-sparen", title: "Sparen", trackers: []),
            ]),
        ]
        for (index, entry) in goals.enumerated() {
            draft.goals.append(OnboardingDraft.Goal(id: "g\(index + 1)", title: entry.0, intent: "Absicht \(index + 1).", categories: entry.1))
        }
        draft.spendingGoalID = "g10"
        draft.chatTarget = .other
        draft.chatName = "Mein Chat"
        draft.chatURL = "https://chat.example.org"
        return draft
    }
}

@Suite("Kv12 wave 2: onboarding builder")
struct OnbCoreBuilderTests {
    @Test func everyStarterGoalImportsWithoutWarnings() {
        let all = StarterLibrary.goals
        // Ten goals each: the first ten templates, then the rest filled up with own goals.
        let drafts = [OnbCoreBuildFixture.draft(Array(all.prefix(10))), OnbCoreBuildFixture.draft(Array(all.dropFirst(10)))]
        var covered: Set<String> = []
        for draft in drafts {
            #expect(draft.goals.count == 10)
            covered.formUnion(draft.goals.compactMap(\.starterID))
            let plan = OnboardingBuilder.plan(draft, firstWeek: OnbCoreBuildFixture.week, now: OnbCoreBuildFixture.now)
            let text = OnboardingBuilder.document(draft, firstWeek: OnbCoreBuildFixture.week, now: OnbCoreBuildFixture.now)
            let parsed = OnbCoreBuildFixture.parse(text)
            #expect(parsed.warnings.isEmpty, "\(parsed.warnings)")
            #expect(parsed.skipped.isEmpty, "\(parsed.skipped)")
            #expect(parsed.goals == plan.goals && parsed.categories == plan.categories)
            #expect(parsed.items.count == plan.items.count && parsed.measures.count == plan.measures.count)
            #expect(parsed.records.count == plan.records.count && parsed.weeks.count == 1 && parsed.days.count == 7)
            #expect(Set(parsed.items.map(\.key)) == Set(plan.items.map(\.key)))
            #expect(Set(parsed.measures.map(\.key)) == Set(plan.measures.map(\.key)))
            #expect(!plan.items.isEmpty)
        }
        #expect(covered == Set(all.map(\.id)), "every template was built")
        // With the suggestions as they start (some off) it reads cleanly too.
        let asOffered = OnbCoreBuildFixture.draft(Array(all.prefix(10)), allOn: false)
        let parsed = OnbCoreBuildFixture.parse(OnboardingBuilder.document(asOffered, firstWeek: OnbCoreBuildFixture.week))
        #expect(parsed.warnings.isEmpty && parsed.skipped.isEmpty, "\(parsed.warnings) \(parsed.skipped)")
        let chosen = asOffered.goals.flatMap(\.chosenTrackers).count
        let everything = OnbCoreBuildFixture.draft(Array(all.prefix(10))).goals.flatMap(\.chosenTrackers).count
        #expect(chosen < everything, "the templates start with some suggestions off")
    }

    @Test func everyTrackingKindImportsWithoutWarnings() {
        let draft = OnbCoreBuildFixture.everyKind()
        let kinds = Set(draft.goals.flatMap(\.chosenTrackers).map(\.kind))
        #expect(kinds == Set(TrackerKind.allCases))
        let text = OnboardingBuilder.document(draft, firstWeek: OnbCoreBuildFixture.week, now: OnbCoreBuildFixture.now)
        let parsed = OnbCoreBuildFixture.parse(text)
        #expect(parsed.warnings.isEmpty, "\(parsed.warnings)")
        #expect(parsed.skipped.isEmpty, "\(parsed.skipped)")
        let plan = OnboardingBuilder.plan(draft, firstWeek: OnbCoreBuildFixture.week, now: OnbCoreBuildFixture.now)
        // What the file says comes back as it was built.
        #expect(parsed.items.sorted { $0.key < $1.key } == plan.items.sorted { $0.key < $1.key })
        #expect(parsed.measures.sorted { $0.position < $1.position } == plan.measures.sorted { $0.position < $1.position })
        #expect(parsed.days.sorted { $0.day < $1.day } == plan.days.sorted { $0.day < $1.day })
        #expect(parsed.weeks == plan.weeks && parsed.goals == plan.goals && parsed.categories == plan.categories)
        #expect(parsed.plannedWeeks == [OnbCoreBuildFixture.week] && parsed.measuredWeeks == [OnbCoreBuildFixture.week])
        #expect(Set(parsed.records.map(\.key)) == Set(plan.records.map(\.key)))
    }

    @Test func kindsMapOntoTheExistingRows() throws {
        let draft = OnbCoreBuildFixture.everyKind()
        let plan = OnboardingBuilder.plan(draft, firstWeek: OnbCoreBuildFixture.week, now: OnbCoreBuildFixture.now)
        func item(_ title: String) throws -> ItemRecord { try #require(plan.items.first { $0.title == title }, "\(title)") }
        func measure(_ code: String) throws -> MeasureRecord { try #require(plan.measures.first { $0.code == code }, "\(code)") }

        // Keys: goals 1…10 in order, categories n.m, items "n.m-01" …
        #expect(plan.goals.map(\.key) == (1...10).map(String.init))
        #expect(plan.goals.map(\.title) == draft.goals.map(\.title) && plan.goals[0].details == "Absicht 1.")
        #expect(plan.categories.filter { $0.goalKey == "1" }.map(\.key) == ["1.1", "1.2"])
        let keys = OnboardingBuilder.keys(draft)
        #expect(keys.goals["g1"] == "1" && keys.goals["g10"] == "10" && keys.categories["c-woche"] == "1.2" && keys.categories["c-sparen"] == "10.2")
        #expect(plan.items.filter { $0.categoryKey == "1.1" }.map(\.code) == ["1.1-01", "1.1-02", "1.1-03"])
        #expect(plan.items.allSatisfy { $0.week == OnbCoreBuildFixture.week })

        // abhaken: fixed on its days (none = every day); pro Woche: N times; optional: never scored.
        #expect(try item("Gestreckt").schedule == .fixed && item("Gestreckt").days == .everyDay)
        #expect(try item("Gelaufen").days == DayMask([.monday, .wednesday, .friday]) && item("Leer").days == .everyDay)
        #expect(try item("Schwimmen gewesen").schedule == .weekly(2) && item("Am Wochenende gekocht").days == .weekend)
        #expect(try item("Tagebuch geschrieben").schedule == .optional)
        #expect(!plan.items.contains { $0.title == "Abgewählt" || $0.title.trimmingCharacters(in: .whitespaces).isEmpty })

        // menge by day: measure with its target and the item that follows it; by week: weekly measure + progress item.
        let water = try measure("wasser")
        #expect(water.unit == "l" && water.target == Target(.atLeast, 2) && water.period == .day && water.source == .manual)
        #expect(try item("Genug getrunken").schedule == .fixed && item("Genug getrunken").measure == "wasser")
        #expect(try item("Genug getrunken").target == Target(.atLeast, 2))
        let move = try measure("bewegung")
        #expect(move.period == .week && move.target == Target(.atLeast, 150) && move.unit == "min")
        #expect(try item("150 Minuten bewegt").schedule == .progress && item("150 Minuten bewegt").measure == "bewegung")
        // Without an amount: the measure counts, the item is checked by hand.
        let counted = try item("Ohne Ziel gezählt")
        let countedMeasure = try measure(counted.measure)
        #expect(counted.target == nil && countedMeasure.target == nil)

        // limit: "höchstens" by day with its item; by week the measure alone (shown, not scored).
        #expect(try measure("kaffee").target == Target(.atMost, 2) && item("Höchstens zwei Kaffee").target == Target(.atMost, 2))
        #expect(try measure("bildschirm").period == .week && measure("bildschirm").target == Target(.atMost, 300))
        #expect(!plan.items.contains { $0.title == "Wenig Bildschirm pro Woche" })
        #expect(try measure("suesses").target == Target(.atMost, 0) && item("Nichts Süßes").measure == "suesses")

        // uhrzeit: "spätestens" / "frühestens" as a time target.
        #expect(try measure("bettzeit").target == Target(.atMost, 23 * 60, isTime: true) && measure("bettzeit").unit == "Uhrzeit")
        #expect(try item("Vor 23:00 im Bett").target == Target(.atMost, 23 * 60, isTime: true))
        #expect(try measure("aufstehen").target == Target(.atLeast, 390, isTime: true))

        // Apple Health: the measure reads the type; an item only with a target.
        let healthMeasures = plan.measures.filter { if case .health(_) = $0.source { return true } else { return false } }
        #expect(Set(healthMeasures.compactMap { if case .health(let kind) = $0.source { return kind } else { return nil } }) == Set(HealthKind.allCases))
        for measure in healthMeasures {
            let linked = plan.items.filter { $0.measure == measure.code }
            #expect(linked.count == (measure.target == nil ? 0 : 1), "\(measure.title)")
            #expect(linked.allSatisfy { $0.target == measure.target })
        }

        // liste: a result counting the finished entries; with a daily amount also a list measure and its item.
        let results = OnboardingBuilder.results(draft, now: OnbCoreBuildFixture.now)
        let books = try #require(results.first { $0.title == "Zwölf Bücher gelesen" })
        #expect(books.kind == .count && books.source == "list:buch" && books.target == Target(.atLeast, 12).raw && books.unit == "Bücher")
        let pages = try #require(plan.measures.first { $0.source == .list(kind: "buch") })
        #expect(pages.target == Target(.atLeast, 20) && pages.unit == "Seiten" && pages.period == .day)
        #expect(try item("Täglich gelesen").measure == pages.code)
        #expect(results.first { $0.title == "Täglich gelesen" }?.target == Target(.atLeast, 6).raw)
        #expect(results.first { $0.title == "Kurse abgeschlossen" }?.source == "list:kurs")
        #expect(!plan.items.contains { $0.title == "Zwölf Bücher gelesen" || $0.title == "Kurse abgeschlossen" })

        // jahresergebnis: checked, counted or a value – no item, no measure.
        let check = try #require(results.first { $0.title == "Erste-Hilfe-Kurs gemacht" })
        #expect(check.kind == .check && check.target.isEmpty && check.unit.isEmpty && check.source.isEmpty)
        #expect(results.first { $0.title == "Treffen organisiert" }?.target == Target(.atLeast, 24).raw)
        let savings = try #require(results.first { $0.title == "Rücklage" })
        #expect(savings.kind == .value && savings.target == Target(.atLeast, 1000).raw && savings.start == 0 && savings.unit == "€")
        #expect(results.first { $0.title == "Gewicht gehalten" }?.target == Target(.atMost, 75).raw)
        #expect(results.allSatisfy { $0.periodStart == draft.goalPeriod.start })
        #expect(results.filter { $0.goalKey == "7" }.map(\.position) == [1, 2, 3, 4])
        #expect(Set(results.map(\.id)).count == results.count && results.allSatisfy { !$0.id.contains(".") })

        // Work: its items and measures count on work days only; power-hours as the weekly target with its progress item.
        let focus = try #require(plan.measures.first { $0.source == .work(category: "9.1") })
        #expect(focus.unit == "PH" && focus.target == Target(.atLeast, 10) && focus.period == .week && focus.dayRule == .workOnly)
        let worked = try item("An Fokus gearbeitet")
        #expect(worked.schedule == .progress && worked.measure == focus.code && worked.dayRule == .workOnly && worked.days == .workdays)
        #expect(plan.items.filter { $0.categoryKey.hasPrefix("9.") }.allSatisfy { $0.dayRule == .workOnly })
        #expect(plan.items.filter { !$0.categoryKey.hasPrefix("9.") }.allSatisfy { $0.dayRule == .auto })
        #expect(!plan.measures.contains { $0.source == .work(category: "9.2") }, "no PH target given for Team")

        // Spending: "Ausgaben" in € in the first category of the chosen goal.
        let spending = try #require(plan.measures.first { $0.title == "Ausgaben" })
        #expect(spending.categoryKey == "10.1" && spending.unit == "€" && spending.period == .day && spending.target == nil)

        // The first week: its row, the day types from the work days.
        #expect(plan.weeks.map(\.week) == [OnbCoreBuildFixture.week] && plan.weeks[0].title == OnboardingBuilder.weekTitle)
        #expect(plan.days.map(\.dayType) == ["Arbeitstag", "Arbeitstag", "Arbeitstag", "Arbeitstag", "Arbeitstag", "Frei", "Frei"])
        // Measure codes are unique, positions in order.
        #expect(Set(plan.measures.map(\.code)).count == plan.measures.count)
        #expect(plan.measures.map(\.position) == Array(1...plan.measures.count))
    }

    @Test func aBuiltPlanAppliesToAnEmptyStore() throws {
        let draft = OnbCoreBuildFixture.everyKind()
        let plan = OnboardingBuilder.plan(draft, firstWeek: OnbCoreBuildFixture.week, now: OnbCoreBuildFixture.now)
        let text = OnboardingBuilder.document(draft, firstWeek: OnbCoreBuildFixture.week, now: OnbCoreBuildFixture.now)
        let preview = ImportPreview(text: text, existing: ExistingState())
        #expect(preview.document.warnings.isEmpty && preview.document.skipped.isEmpty, "\(preview.document.warnings)")
        #expect(preview.goals.creates == 10 && preview.goals.updates == 0)
        #expect(preview.categories.creates == plan.categories.count && plan.categories.count == 13)
        #expect(preview.items.creates == plan.items.count && preview.measures.creates == plan.measures.count)
        #expect(preview.weeks.creates == 1 && preview.days.creates == 7)
        #expect(preview.records.creates == OnboardingBuilder.results(draft).count && preview.records.creates == 7)
        #expect(preview.replacedWeeks.isEmpty && preview.removedItems.isEmpty && preview.notices.isEmpty)
        // The results arrive as the builder made them.
        let built = Dictionary(uniqueKeysWithValues: OnboardingBuilder.results(draft, now: OnbCoreBuildFixture.now).map { ($0.settingKey, $0) })
        for entry in preview.records.entries {
            let read = try #require(GoalResult(settingValue: entry.record.value, key: entry.key))
            #expect(read == built[entry.key], "\(entry.key)")
        }
        // Applying it twice changes nothing.
        let again = ImportPreview(text: text, existing: OnbCoreBuildFixture.state(from: preview.document))
        #expect(!again.hasChanges, "\(again.lines)")

        // A plan of the starter goals as they are offered, too.
        let starters = OnbCoreBuildFixture.draft(Array(StarterLibrary.goals.prefix(10)), allOn: false)
        let starterPlan = OnboardingBuilder.plan(starters, firstWeek: OnbCoreBuildFixture.week)
        let starterPreview = ImportPreview(text: PlanCSV.export(starterPlan), existing: ExistingState())
        #expect(starterPreview.document.warnings.isEmpty && starterPreview.document.skipped.isEmpty)
        #expect(starterPreview.goals.creates == 10 && starterPreview.items.creates == starterPlan.items.count)
        #expect(starterPreview.measures.creates == starterPlan.measures.count && starterPreview.records.creates == starterPlan.records.count)
    }

    @Test func recordsCarryProfileRulesAndGoalYear() throws {
        let draft = OnbCoreBuildFixture.everyKind()
        let records = OnboardingBuilder.records(draft, now: OnbCoreBuildFixture.now)
        let profile = records.profile
        #expect(profile.settingKey == ThaliaProfile.mainKey && profile.origin == .onboarding && profile.name == "Sam")
        #expect(profile.workCategoryKeys == ["9.1", "9.2"] && !profile.legacyWorkRule)
        #expect(profile.usesPowerHours && profile.powerHourMinutes == 45 && profile.spendingGoalKey == "10")
        #expect(profile.planningMethod == .prompt && profile.chatTarget == .other && profile.chatName == "Mein Chat")
        #expect(profile.chatURL == "https://chat.example.org" && profile.createdAt == OnbCoreBuildFixture.now)
        let rules = TrackingRules(profile: profile)
        #expect(!rules.isLegacy && rules.isWork(categoryKey: "9.1", goalKey: "9") && !rules.isWork(categoryKey: "3.2", goalKey: "3"))
        #expect(rules.chat.url?.host == "chat.example.org" && rules.powerHourMinutes == 45)
        let plan = OnboardingBuilder.plan(draft, firstWeek: OnbCoreBuildFixture.week)
        #expect(rules.spendingCategoryKey(plan.categories) == "10.1")
        #expect(rules.workCategoryKeys(plan.categories) == ["9.1", "9.2"])
        // Through its JSON unchanged.
        #expect(ThaliaProfile(settingValue: profile.settingValue, key: profile.settingKey) == profile)

        // Plan basis: the work days and each weekly rule as a section of kind "regel".
        #expect(records.planBasis.map(\.kind) == [.rule, .rule, .rule])
        #expect(records.planBasis.map(\.title) == ["Arbeitstage: \(DayMask.workdays.label)", "Sonntag bleibt frei.", "Dienstags ist Lauftreff."])
        #expect(records.planBasis[0].text.hasSuffix("frei.") && records.planBasis.map(\.order) == [0, 10, 20])
        #expect(Set(records.planBasis.map(\.id)).count == 3 && records.planBasis.allSatisfy { !$0.id.contains(".") })
        for entry in records.planBasis {
            #expect(PlanBasisEntry(settingValue: entry.settingValue, key: entry.settingKey) == entry)
        }

        // The goal year: the draft's dates, the default motto, as settings rows too.
        #expect(records.goalPeriod.start == DayKey(year: 2026, month: 12, day: 1) && records.goalPeriod.end == DayKey(year: 2027, month: 11, day: 30))
        #expect(records.goalPeriod.motto == OnboardingDraft.defaultMotto)
        #expect(records.settings.map(\.key) == ["goal.start", "goal.end", "goal.review", "goal.motto"])
        #expect(records.settings.map(\.value) == ["2026-12-01", "2027-11-30", draft.reviewWeek.string, OnboardingDraft.defaultMotto])
        // The results as the plan file has them.
        #expect(records.results == OnboardingBuilder.results(draft, now: OnbCoreBuildFixture.now) && records.results.count == 7)
        let fileRows = OnboardingBuilder.plan(draft, firstWeek: OnbCoreBuildFixture.week, now: OnbCoreBuildFixture.now).records
        #expect(fileRows == records.results.map { SettingRow(key: $0.settingKey, value: $0.settingValue) })
    }

    @Test func profileValuesAreSafe() {
        var draft = OnbCoreBuildFixture.everyKind()
        draft.chatURL = "http://chat.example.org"
        draft.powerHourMinutes = 500
        draft.name = "  "
        draft.spendingGoalID = "gibt-es-nicht"
        var profile = OnboardingBuilder.records(draft).profile
        #expect(profile.chatURL.isEmpty && profile.powerHourMinutes == 50 && profile.name == nil && profile.spendingGoalKey == nil)
        draft.chatTarget = .claude
        draft.chatURL = "https://chat.example.org"
        profile = OnboardingBuilder.records(draft).profile
        #expect(profile.chatTarget == .claude && profile.chatName.isEmpty && profile.chatURL.isEmpty)
        #expect(TrackingRules(profile: profile).chat.url?.absoluteString == "https://claude.ai")
        // No work days: no day types, no plan basis section for them.
        draft.workDays = DayMask(rawValue: 0)
        #expect(OnboardingBuilder.plan(draft, firstWeek: OnbCoreBuildFixture.week).days.isEmpty)
        #expect(!OnboardingBuilder.records(draft).planBasis.contains { $0.title.hasPrefix("Arbeitstage") })
        // Power-hours off: no PH measure even with a target.
        draft.usesPowerHours = false
        let plan = OnboardingBuilder.plan(draft, firstWeek: OnbCoreBuildFixture.week)
        #expect(!plan.measures.contains { $0.unit == "PH" } && !plan.items.contains { $0.title == "An Fokus gearbeitet" })
        #expect(!OnboardingBuilder.records(draft).profile.usesPowerHours)
    }

    @Test func draftsAreBuiltForgivingly() {
        var draft = OnboardingDraft(today: OnbCoreBuildFixture.today, id: "onb-edge")
        draft.goals = [
            OnboardingDraft.Goal(id: "blank", title: "  "),
            OnboardingDraft.Goal(id: "solo", title: "Garten\nanlegen", categories: []),
            OnboardingDraft.Goal(id: "two", title: "Zwei", categories: [
                OnboardingDraft.Category(id: "x", title: "", trackers: [TrackerDraft.make(.abhaken, title: "Verloren", id: "lost")]),
                OnboardingDraft.Category(id: "y", title: "Lesen", trackers: [
                    TrackerDraft.make(.menge, title: "Gelesen", id: "r1"), TrackerDraft.make(.menge, title: "Gelesen", id: "r2"),
                    TrackerDraft.make(.jahresergebnis, title: "Ein Ergebnis", id: "same.id"),
                    TrackerDraft.make(.jahresergebnis, title: "Noch eins", id: "same-id"),
                ]),
            ]),
        ]
        let plan = OnboardingBuilder.plan(draft, firstWeek: OnbCoreBuildFixture.week)
        #expect(plan.goals.map(\.title) == ["Garten anlegen", "Zwei"] && plan.goals.map(\.key) == ["1", "2"])
        #expect(plan.categories.map(\.key) == ["1.1", "2.1"] && plan.categories[0].title == "Garten anlegen")
        #expect(OnboardingBuilder.keys(draft).categories["solo#"] == "1.1")
        // Two measures of the same name get their own codes.
        #expect(plan.measures.map(\.code) == ["gelesen", "gelesen_2"])
        #expect(plan.items.filter { $0.title == "Gelesen" }.map(\.measure) == ["gelesen", "gelesen_2"])
        // Result ids stay unique and without dots.
        let ids = OnboardingBuilder.results(draft).map(\.id)
        #expect(ids == ["onb-edge-same-id", "onb-edge-same-id-2"])
        // Only the goal-count warning (two goals instead of ten), nothing skipped.
        let parsed = OnbCoreBuildFixture.parse(PlanCSV.export(plan))
        #expect(parsed.skipped.isEmpty && parsed.warnings.allSatisfy(OnbCoreBuildFixture.isGoalCountWarning), "\(parsed.warnings)")
        // At most twelve goals are built.
        var many = OnboardingDraft(today: OnbCoreBuildFixture.today)
        many.goals = (1...14).map { OnboardingDraft.Goal(title: "Ziel \($0)") }
        #expect(OnboardingBuilder.plan(many, firstWeek: OnbCoreBuildFixture.week).goals.count == 12)
        // An empty draft builds an empty plan with its week.
        let empty = OnboardingBuilder.plan(OnboardingDraft(today: OnbCoreBuildFixture.today), firstWeek: OnbCoreBuildFixture.week)
        #expect(empty.goals.isEmpty && empty.items.isEmpty && empty.records.isEmpty && empty.weeks.count == 1 && empty.plannedWeeks.isEmpty)
    }

    @Test func spendingNeedsNoSecondEuroMeasure() {
        var draft = OnbCoreBuildFixture.everyKind()
        draft.goals[9].categories[0].trackers.append(TrackerDraft(title: "Unter 30 € geblieben", kind: .limit, amount: 30, unit: "€", measureName: "Ausgaben"))
        let plan = OnboardingBuilder.plan(draft, firstWeek: OnbCoreBuildFixture.week)
        #expect(plan.measures.filter { Units.normalized($0.unit) == "€" }.count == 1)
        #expect(plan.measures.filter { $0.title == "Ausgaben" }.count == 1)
        var noSpending = OnbCoreBuildFixture.everyKind()
        noSpending.spendingGoalID = nil
        let without = OnboardingBuilder.plan(noSpending, firstWeek: OnbCoreBuildFixture.week)
        #expect(!without.measures.contains { $0.title == "Ausgaben" || Units.normalized($0.unit) == "€" })
    }

    @Test func buildingIsRepeatable() {
        let draft = OnbCoreBuildFixture.everyKind()
        let one = OnboardingBuilder.document(draft, firstWeek: OnbCoreBuildFixture.week, now: OnbCoreBuildFixture.now)
        let two = OnboardingBuilder.document(draft, firstWeek: OnbCoreBuildFixture.week, now: OnbCoreBuildFixture.now)
        #expect(one == two)
        #expect(OnboardingBuilder.records(draft, now: OnbCoreBuildFixture.now) == OnboardingBuilder.records(draft, now: OnbCoreBuildFixture.now))
        // The file names no owner content.
        for word in OnbCoreStarterFixture.ownerWords { #expect(!one.lowercased().contains(word), "\(word)") }
    }

    @Test func summaryCountsWhatIsCreated() {
        let draft = OnbCoreBuildFixture.everyKind()
        let summary = OnboardingBuilder.summary(draft, firstWeek: OnbCoreBuildFixture.week)
        let plan = OnboardingBuilder.plan(draft, firstWeek: OnbCoreBuildFixture.week)
        #expect(summary.goals == 10 && summary.categories == 13 && summary.items == plan.items.count && summary.measures == plan.measures.count)
        #expect(summary.results == 7 && summary.rules == 3 && summary.trackers == draft.chosenTrackerCount && summary.week == OnbCoreBuildFixture.week)
        #expect(summary.lines.first == "10 Jahresziele · 13 Kategorien")
        // The chosen trackers are the "Punkte" (as the goal rows count them), the measures come on top.
        #expect(summary.lines[1] == Format.count(draft.chosenTrackerCount, "Punkt", "Punkte") + " · dazu "
            + Format.count(plan.measures.count, "Messwert", "Messwerte"))
        #expect(!summary.lines.contains { $0.contains("Tracker") })
        #expect(summary.lines.contains("7 Jahresergebnisse") && summary.lines.contains("3 Regeln in der Planbasis"))
        #expect(summary.lines.last == "Erste Woche: \(OnbCoreBuildFixture.week.label) (\(OnbCoreBuildFixture.week.rangeLabel))")
        let small = OnboardingBuilder.summary(OnboardingDraft.sample(today: OnbCoreBuildFixture.today), firstWeek: OnbCoreBuildFixture.week)
        #expect(small.lines.first == "3 Jahresziele · \(Format.count(small.categories, "Kategorie", "Kategorien"))")
    }
}
