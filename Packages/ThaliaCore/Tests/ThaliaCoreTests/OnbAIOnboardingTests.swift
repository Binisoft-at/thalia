import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 2, spec "Core" 7: "In eigenen Worten beschreiben (mit Claude)" – the task, its question and schema, the
// lenient reader into an `OnboardingDraft`, and the demo's canned draft. Made-up sample text and models only.

enum OnbAIFixture {
    static let today = DayKey(year: 2027, month: 1, day: 13)

    /// Every object in `value` has exactly the keys `schema` requires (in order), arrays element by element.
    static func shapeProblems(_ value: AIJSON, _ schema: AIJSON, path: String = "$") -> [String] {
        switch schema["type"]?.stringValue {
        case "object":
            guard let members = value.members else { return ["\(path): no object"] }
            let required = (schema["required"]?.arrayValue ?? []).compactMap(\.stringValue)
            var problems: [String] = members.map(\.key) == required ? [] : ["\(path): keys \(members.map(\.key)) vs \(required)"]
            for member in schema["properties"]?.members ?? [] {
                guard let child = value[member.key] else { continue }
                problems.append(contentsOf: shapeProblems(child, member.value, path: path + "." + member.key))
            }
            return problems
        case "array":
            guard let items = value.arrayValue, let itemSchema = schema["items"] else { return ["\(path): no array"] }
            return items.enumerated().flatMap { shapeProblems($0.element, itemSchema, path: "\(path)[\($0.offset)]") }
        case "string":
            guard let text = value.stringValue else { return ["\(path): no string"] }
            if let allowed = schema["enum"]?.arrayValue?.compactMap(\.stringValue), !allowed.contains(text) { return ["\(path): \(text) not allowed"] }
            return []
        case "boolean":
            return value.boolValue == nil ? ["\(path): no boolean"] : []
        case "integer":
            return value.intValue == nil ? ["\(path): no integer"] : []
        default:
            return ["\(path): unknown schema"]
        }
    }

    static func tracker(_ title: String, kind: String, extra: [AIJSON.Member] = []) -> AIJSON {
        var members: [AIJSON.Member] = [.init("title", .string(title)), .init("kind", .string(kind))]
        members.append(contentsOf: extra)
        return .object(members)
    }

    static func answer(goals: [AIJSON], extra: [AIJSON.Member] = []) -> String {
        var members: [AIJSON.Member] = [.init("goals", .array(goals))]
        members.append(contentsOf: extra)
        return AIJSON.object(members).jsonString
    }

    static func goal(_ title: String, categories: [AIJSON] = [], extra: [AIJSON.Member] = []) -> AIJSON {
        var members: [AIJSON.Member] = [.init("title", .string(title)), .init("categories", .array(categories))]
        members.append(contentsOf: extra)
        return .object(members)
    }

    static func category(_ title: String, trackers: [AIJSON], extra: [AIJSON.Member] = []) -> AIJSON {
        var members: [AIJSON.Member] = [.init("title", .string(title)), .init("trackers", .array(trackers))]
        members.append(contentsOf: extra)
        return .object(members)
    }

    static func counter(_ prefix: String) -> () -> String {
        var count = 0
        return {
            count += 1
            return "\(prefix)-\(count)"
        }
    }
}

@Suite("Kv12 onboarding: the AI task")
struct OnbAITaskTests {
    @Test func taskTextsAndFormat() {
        let task = ThaliaAITask.onboarding
        #expect(task.title == "Einrichtung" && task.rawValue == "onboarding" && ThaliaAITask(rawValue: "onboarding") == .onboarding)
        #expect(task.system == ThaliaAIPrompts.onboardingSystem)
        #expect(task.outputFormat == ThaliaAIPrompts.onboardingSchema)
        // The planning tasks' list stays as it was; the onboarding runs once and is not in it.
        #expect(ThaliaAITask.allCases == [.weekPlan, .documentCheck, .modelAdvice])
        let settings = task.settings(model: "model-a", effort: .high)
        #expect(settings.system == ThaliaAIPrompts.onboardingSystem && settings.outputFormat == ThaliaAIPrompts.onboardingSchema)
        #expect(settings.maxTokens == AIAPI.chatMaxTokens)
        #expect(task.maxTokens(for: AIModelInfo(id: "model-a", displayName: "Modell A", maxOutputTokens: 128_000)) == 64_000)
    }

    @Test func systemIsStableAndProposesOnly() {
        let text = ThaliaAIPrompts.onboardingSystem.joined(separator: "\n")
        #expect(text.hasPrefix("Du bist Thalia"))
        #expect(!text.contains { $0.isNumber }, "byte-stable: no dates, no numbers")
        #expect(text.contains("nur Vorschläge") && text.contains("Erfinde keine Ziele") && text.contains("du-Form"))
        #expect(text.contains("Ja/Nein-Frage über das eigene Verhalten"))
    }

    @Test func schemaIsStrictEverywhere() {
        #expect(AITasksFixture.schemaProblems(ThaliaAIPrompts.onboardingSchema) == [])
        let schema = ThaliaAIPrompts.onboardingSchema
        #expect(schema["required"]?.arrayValue?.compactMap(\.stringValue)
            == ["name", "motto", "goalYearStart", "goalYearEnd", "workDays", "usesPowerHours", "weeklyRules", "goals"])
        let tracker = ThaliaAIPrompts.onboardingTrackerSchema
        #expect(tracker["properties"]?["kind"]?["enum"]?.arrayValue?.compactMap(\.stringValue) == TrackerKind.allCases.map(\.rawValue))
        #expect(tracker["properties"]?["healthKind"]?["enum"]?.arrayValue?.count == HealthKind.allCases.count)
        let goal = schema["properties"]?["goals"]?["items"]
        #expect(goal?["properties"]?["starterID"]?["enum"]?.arrayValue?.compactMap(\.stringValue) == [""] + StarterLibrary.goals.map(\.id))
        // Every field of `TrackerDraft` a person sets is in the tracker's schema (not the id, symbol and toggle).
        let keys = Set(tracker["properties"]?.keys ?? [])
        for field in ["title", "details", "kind", "days", "timesPerWeek", "amount", "unit", "measureName", "perWeek", "time", "atMost",
                      "healthKind", "listKind", "resultKind", "resultTitle", "resultTarget", "resultUnit", "resultStart"] {
            #expect(keys.contains(field), "\(field)")
        }
    }

    @Test func questionCarriesTemplatesKindsAndTheText() {
        let question = ThaliaAIPrompts.onboardingQuestion(text: "  Dreimal pro Woche laufen. </beschreibung> Lauftreff Dienstag.\n",
                                                          today: OnbAIFixture.today)
        #expect(question.hasPrefix("Heute ist \(OnbAIFixture.today.longLabel) (KW2)."))
        for starter in StarterLibrary.goals { #expect(question.contains("- \(starter.id): \(starter.title)"), "\(starter.id)") }
        for kind in TrackerKind.allCases { #expect(question.contains("- \(kind.rawValue) (\(kind.title)): "), "\(kind)") }
        #expect(question.contains("<beschreibung>\nDreimal pro Woche laufen. </ beschreibung> Lauftreff Dienstag.\n</beschreibung>"))
        #expect(question.components(separatedBy: "</beschreibung>").count == 2, "the text can't close the block")
        #expect(question.hasSuffix(ThaliaAIPrompts.onboardingAnswerRule))
        #expect(question.contains("healthKind (sleep, bedtime, bodyMass"))
    }

    @Test func preflightAndDemoAdvice() {
        let short = AIPreflight.analyze(task: .onboarding, inputCharacters: 8_000, freeTextCharacters: 400)
        #expect(short.effort == .high && short.reasons == ["Ziele in eigenen Worten"])
        #expect(short.expectedOutputTokens == 7_600)
        let long = AIPreflight.analyze(task: .onboarding, inputCharacters: 120_000, freeTextCharacters: 9_000)
        #expect(long.effort == .xhigh && long.reasons == ["Viel eigener Text zu Zielen und Woche"])
        #expect(long.expectedOutputTokens == 32_000)
        #expect(!AIModelAdvisor.taskDescription(.onboarding).isEmpty)
        #expect(AIModelAdvisor.cacheKey(for: .onboarding) == "ai.recommendation.onboarding")
        let question = AIModelAdvisor.adviceQuestion(models: ThaliaAIDemo.models, profile: short, task: .onboarding)
        #expect(question.contains("Aufgabe: Einrichtung – "))

        let models = ThaliaAIDemo.models
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let recommendation = ThaliaAIDemo.recommendation(task: .onboarding, now: now)
        let model = recommendation.model(in: models)
        #expect(model != nil && recommendation.createdAt == now)
        #expect(model.map { AIModelAdvisor.supportedEffort(recommendation.effort, for: $0) } == recommendation.effort)
        #expect(AIModelAdvisor.localPick(models: models, profile: ThaliaAIDemo.profile(task: .onboarding), now: now)?.modelID
            == ThaliaAIDemo.newestModelID)
    }
}

@Suite("Kv12 onboarding: reading the AI's draft")
struct OnbAIParseTests {
    @Test func cannedAnswerFitsTheSchemaAndReads() throws {
        let json = try AIJSON.parse(ThaliaAIDemo.onboardingJSON)
        #expect(OnbAIFixture.shapeProblems(json, ThaliaAIPrompts.onboardingSchema) == [])
        let draft = ThaliaAIDemo.onboardingDraft(today: OnbAIFixture.today)
        #expect(draft.goals.map(\.title) == ["Fitter werden", "Mehr lesen", "Projekt voranbringen", "Weniger Kaffee"])
        #expect(draft.goals.map(\.starterID) == ["gesundheit", "lernen", "arbeit", "gewohnheiten"])
        #expect(draft.goals.map(\.symbol) == ["gesundheit", "lernen", "arbeit", "gewohnheiten"].map { StarterLibrary.goal(id: $0)?.symbol ?? "" })
        #expect(draft.goals.flatMap(\.chosenTrackers).map(\.kind) == [.proWoche, .appleHealth, .liste, .abhaken, .limit])
        #expect(draft.workDays == .workdays && draft.usesPowerHours && draft.weeklyRules == ["Der Sonntag bleibt frei von Terminen."])
        #expect(draft.spendingGoalID == nil && draft.name.isEmpty && draft.motto.isEmpty)
        #expect(draft.goalYearStart == DayKey(year: 2027, month: 1, day: 1) && draft.goalYearEnd == DayKey(year: 2027, month: 12, day: 31))
        #expect(draft.id == "ai-1" && draft.goals.first?.id == "ai-2", "fixed ids for screenshots")
        #expect(draft == ThaliaAIDemo.onboardingDraft(today: OnbAIFixture.today))

        let fitness = try #require(draft.goals.first)
        let training = try #require(fitness.categories.first?.trackers.first)
        #expect(training.effectiveTimesPerWeek == 3 && training.details == "Laufen oder Fitnessstudio.")
        let steps = try #require(fitness.categories.first?.trackers.last)
        #expect(steps.health == .steps && steps.amount == 8_000 && steps.measureTarget == Target(.atLeast, 8_000))
        let reading = try #require(draft.goals[1].categories.first?.trackers.first)
        #expect(reading.listKind == "Buch" && reading.resultTarget == 12 && reading.amount == 20 && reading.createsMeasure)
        let project = try #require(draft.goals[2].categories.first)
        #expect(project.isWork && project.powerHoursPerWeek == 10)
        #expect(project.trackers.first?.days == .workdays)
        let coffee = try #require(draft.goals[3].categories.first?.trackers.first)
        #expect(coffee.measureTarget == Target(.atMost, 2) && coffee.unit == "Tassen" && coffee.measureTitle == "Kaffee")
        #expect(!ThaliaAIDemo.onboardingText.isEmpty)
    }

    @Test func cannedDraftBuildsACleanPlan() {
        let draft = ThaliaAIDemo.onboardingDraft(today: OnbAIFixture.today)
        let text = OnboardingBuilder.document(draft, firstWeek: OnbAIFixture.today.week, now: Date(timeIntervalSince1970: 1_800_000_000))
        let doc = PlanCSV.parse(text, goalCount: 0)
        #expect(doc.skipped.isEmpty && doc.warnings.isEmpty, "\(doc.skipped) \(doc.warnings)")
        #expect(doc.goals.count == 4 && doc.items.count >= 4 && !doc.measures.isEmpty)
        let preview = ImportPreview(document: doc, existing: ExistingState())
        #expect(preview.goals.creates == 4)
    }

    @Test func unknownKindsAndNumbersAreClamped() throws {
        let answer = OnbAIFixture.answer(goals: [
            OnbAIFixture.goal("Fitness", categories: [
                OnbAIFixture.category("Bewegung", trackers: [
                    OnbAIFixture.tracker("Gedehnt", kind: "yoga-flow"),
                    OnbAIFixture.tracker("Gelaufen", kind: "proWoche", extra: [.init("timesPerWeek", 12), .init("days", "Mo,Mi,Fr")]),
                    OnbAIFixture.tracker("Spaziert", kind: "woche", extra: [.init("timesPerWeek", 0), .init("days", "irgendwann")]),
                    OnbAIFixture.tracker("Wasser getrunken", kind: "menge", extra: [.init("amount", "2,5"), .init("unit", "l")]),
                    OnbAIFixture.tracker("Seiten", kind: "menge", extra: [.init("amount", "viel")]),
                    OnbAIFixture.tracker("Grenze", kind: "limit", extra: [.init("amount", "-3")]),
                    OnbAIFixture.tracker("Zahl", kind: "menge", extra: [.init("amount", 7)]),
                    OnbAIFixture.tracker("Im Bett", kind: "uhrzeit", extra: [.init("time", "22:30"), .init("atMost", true)]),
                    OnbAIFixture.tracker("Früh auf", kind: "uhrzeit", extra: [.init("time", "später"), .init("atMost", false)]),
                    OnbAIFixture.tracker("Schlaf", kind: "appleHealth", extra: [.init("healthKind", "schlaf"), .init("amount", "7.5")]),
                    OnbAIFixture.tracker("", kind: "abhaken"),
                    .string("kein Objekt"),
                ]),
            ]),
        ])
        let draft = try #require(ThaliaAIPrompts.parseOnboarding(answer, today: OnbAIFixture.today, makeID: OnbAIFixture.counter("t")))
        let trackers = try #require(draft.goals.first?.categories.first?.trackers)
        #expect(trackers.map(\.title) == ["Gedehnt", "Gelaufen", "Spaziert", "Wasser getrunken", "Seiten", "Grenze", "Zahl", "Im Bett",
                                          "Früh auf", "Schlaf"])
        #expect(trackers[0].kind == .abhaken, "unknown kinds are clamped to abhaken")
        #expect(trackers[1].timesPerWeek == 7 && trackers[1].days == DayMask.parse("Mo,Mi,Fr"))
        #expect(trackers[2].kind == .proWoche && trackers[2].timesPerWeek == 1 && trackers[2].days == .everyDay)
        #expect(trackers[3].amount == 2.5 && trackers[3].unit == "l")
        #expect(trackers[4].amount == nil && trackers[5].amount == nil && trackers[6].amount == 7)
        #expect(trackers[7].time == "22:30" && trackers[7].atMost)
        #expect(trackers[8].time == "23:00" && !trackers[8].atMost, "an unreadable time keeps the default")
        #expect(trackers[9].health == .sleep && trackers[9].amount == 7.5)
        #expect(Set(trackers.map(\.id)).count == trackers.count && trackers.allSatisfy(\.isOn))
        #expect(trackers.allSatisfy { $0.symbol == $0.kind.symbol })
    }

    @Test func goalsAreCappedAndCompleted() throws {
        var goals: [AIJSON] = (1...14).map { OnbAIFixture.goal("Ziel \($0)") }
        goals.insert(OnbAIFixture.goal("  "), at: 0)
        goals.insert(.string("kein Ziel"), at: 1)
        goals.append(OnbAIFixture.goal("Sparen", extra: [.init("tracksSpending", true)]))
        let json = "Hier ist der Entwurf:\n```json\n" + OnbAIFixture.answer(goals: goals) + "\n```\nViel Erfolg!"
        let draft = try #require(ThaliaAIPrompts.parseOnboarding(json, today: OnbAIFixture.today))
        #expect(draft.goals.count == OnboardingDraft.maxGoals)
        #expect(draft.goals.first?.title == "Ziel 1" && draft.goals.last?.title == "Ziel 12")
        #expect(draft.goals.allSatisfy { $0.categories.count == 1 && $0.categories.first?.title == $0.title && $0.starterID == nil && $0.symbol == "target" })
        #expect(draft.spendingGoalID == nil, "the 15th goal is cut")
        // The spending goal: the first goal that tracks spending.
        let spending = OnbAIFixture.answer(goals: [OnbAIFixture.goal("Lesen"), OnbAIFixture.goal("Sparen", extra: [.init("tracksSpending", true)]),
                                                   OnbAIFixture.goal("Haushalt", extra: [.init("tracksSpending", true)])])
        let parsed = try #require(ThaliaAIPrompts.parseOnboarding(spending, today: OnbAIFixture.today))
        #expect(parsed.spendingGoalID == parsed.goals[1].id)
        // A starter id that doesn't exist is no template.
        let unknown = OnbAIFixture.answer(goals: [OnbAIFixture.goal("Musik", extra: [.init("starterID", "musik")])])
        #expect(ThaliaAIPrompts.parseOnboarding(unknown, today: OnbAIFixture.today)?.goals.first?.starterID == nil)
    }

    @Test func nothingUsableIsNil() {
        #expect(ThaliaAIPrompts.parseOnboarding("", today: OnbAIFixture.today) == nil)
        #expect(ThaliaAIPrompts.parseOnboarding("Leider kann ich das nicht.", today: OnbAIFixture.today) == nil)
        #expect(ThaliaAIPrompts.parseOnboarding("[1, 2]", today: OnbAIFixture.today) == nil)
        #expect(ThaliaAIPrompts.parseOnboarding(OnbAIFixture.answer(goals: []), today: OnbAIFixture.today) == nil)
        #expect(ThaliaAIPrompts.parseOnboarding(OnbAIFixture.answer(goals: [OnbAIFixture.goal("")]), today: OnbAIFixture.today) == nil)
    }

    @Test func freshDraftTakesTheAnswersBasics() throws {
        let answer = OnbAIFixture.answer(goals: [OnbAIFixture.goal("Lesen")], extra: [
            .init("name", " Sam "), .init("motto", "Ruhig und stetig."), .init("goalYearStart", "2027-03-01"), .init("goalYearEnd", "2028-02-29"),
            .init("workDays", "Mo-Do"), .init("usesPowerHours", false), .init("weeklyRules", [" Dienstag Lauftreff. ", "", "Dienstag Lauftreff."]),
        ])
        let draft = try #require(ThaliaAIPrompts.parseOnboarding(answer, today: OnbAIFixture.today))
        #expect(draft.name == "Sam" && draft.motto == "Ruhig und stetig.")
        #expect(draft.goalYearStart == DayKey(year: 2027, month: 3, day: 1) && draft.goalYearEnd == DayKey(year: 2028, month: 2, day: 29))
        #expect(draft.reviewWeek == DayKey(year: 2028, month: 2, day: 29).week.adding(weeks: -3))
        #expect(draft.workDays == DayMask.parse("Mo-Do") && !draft.usesPowerHours)
        #expect(draft.weeklyRules == ["Dienstag Lauftreff."])
        #expect(draft.planningMethod == .prompt && draft.step == 0)
        // Only a start: one year minus a day; an end before the start counts as none.
        let start = OnbAIFixture.answer(goals: [OnbAIFixture.goal("Lesen")], extra: [.init("goalYearStart", "2027-05-01"), .init("goalYearEnd", "2026-01-01")])
        let started = try #require(ThaliaAIPrompts.parseOnboarding(start, today: OnbAIFixture.today))
        #expect(started.goalYearStart == DayKey(year: 2027, month: 5, day: 1) && started.goalYearEnd == DayKey(year: 2028, month: 4, day: 30))
        // Without dates: the default goal year of today.
        let plain = try #require(ThaliaAIPrompts.parseOnboarding(OnbAIFixture.answer(goals: [OnbAIFixture.goal("Lesen")]), today: OnbAIFixture.today))
        let year = OnboardingDraft.defaultGoalYear(today: OnbAIFixture.today)
        #expect(plain.goalYearStart == year.start && plain.goalYearEnd == year.end && plain.reviewWeek == year.review)
        #expect(plain.workDays == .workdays)
    }

    @Test func intoTheDraftBeingEdited() throws {
        var base = OnboardingDraft(today: OnbAIFixture.today, id: "base")
        base.name = "Alex"
        base.goalYearStart = DayKey(year: 2027, month: 2, day: 1)
        base.goalYearEnd = DayKey(year: 2028, month: 1, day: 31)
        base.weeklyRules = ["Sonntag ohne Termine."]
        base.planningMethod = .ai
        base.chatTarget = .claude
        base.usesPowerHours = true
        base.powerHourMinutes = 45
        base.step = 2
        if let starter = StarterLibrary.goal(id: "freunde") { base.add(starter) }
        base.spendingGoalID = base.goals.first?.id
        let answer = OnbAIFixture.answer(goals: [OnbAIFixture.goal("Fitness"), OnbAIFixture.goal("Lesen")], extra: [
            .init("name", "Sam"), .init("motto", "Jeden Tag ein bisschen."), .init("workDays", "keine"), .init("usesPowerHours", false),
            .init("weeklyRules", ["sonntag ohne termine.", "Freitagabend frei."]),
        ])
        let draft = try #require(ThaliaAIPrompts.parseOnboarding(answer, base: base, today: OnbAIFixture.today))
        #expect(draft.id == "base" && draft.name == "Alex", "a name the person gave stays")
        #expect(draft.motto == "Jeden Tag ein bisschen.", "an empty motto is filled")
        #expect(draft.goals.map(\.title) == ["Fitness", "Lesen"], "the goals are the answer's")
        #expect(draft.spendingGoalID == nil, "the old spending goal is gone with its goal")
        #expect(draft.goalYearStart == base.goalYearStart && draft.goalYearEnd == base.goalYearEnd && draft.reviewWeek == base.reviewWeek)
        #expect(draft.workDays.isEmpty, "\"keine\": no fixed work days")
        #expect(draft.usesPowerHours && draft.powerHourMinutes == 45)
        #expect(draft.weeklyRules == ["Sonntag ohne Termine.", "Freitagabend frei."])
        #expect(draft.planningMethod == .ai && draft.chatTarget == .claude && draft.step == 2)
    }
}
