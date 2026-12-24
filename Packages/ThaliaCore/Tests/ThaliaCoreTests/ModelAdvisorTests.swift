import Foundation
import Testing
@testable import ThaliaCore

// Kv12 C3: the pre-analysis (`AIPreflight`) and the model recommendation (`AIModelAdvisor`) with made-up models.

enum AdvisorFixture {
    static let stamp = Date(timeIntervalSince1970: 1_800_000_000)

    static func model(_ id: String, name: String? = nil, created: Date?, input: Int? = 200_000, output: Int? = 64_000,
                      efforts: [AIEffort]? = AIEffort.allCases, effortControl: Bool? = true) -> AIModelInfo {
        AIModelInfo(id: id, displayName: name ?? "Modell \(id.suffix(1).uppercased())", createdAt: created, maxInputTokens: input,
                    maxOutputTokens: output, supportsAdaptiveThinking: true, supportsEffort: effortControl, supportedEfforts: efforts)
    }

    static func day(_ year: Int, _ month: Int, _ day: Int) -> Date { ThaliaAIDemo.day(year, month, day) }

    /// Listed oldest first on purpose: the newest is "model-a".
    static var models: [AIModelInfo] {
        [model("model-b", created: day(2026, 3, 1), efforts: [.low, .medium, .high]),
         model("model-a", created: day(2026, 10, 1), input: 1_000_000, output: 128_000)]
    }

    static func plan(characters: Int = 32_000, sections: Int = 6, rules: Int = 3) -> AIPreflight.Profile {
        AIPreflight.analyze(task: .weekPlan, inputCharacters: characters, sections: sections, rules: rules)
    }
}

@Suite("Kv12 AI preflight")
struct AIPreflightTests {
    @Test func tokensAreCharactersOverThreePointTwoRoundedUp() {
        #expect(AIPreflight.tokens(characters: 0) == 0)
        #expect(AIPreflight.tokens(characters: -5) == 0)
        #expect(AIPreflight.tokens(characters: 1) == 1)
        #expect(AIPreflight.tokens(characters: 32) == 10)
        #expect(AIPreflight.tokens(characters: 33) == 11)
        #expect(AIPreflight.tokens(characters: 3_200) == 1_000)
        #expect(AIPreflight.tokens(characters: 3_201) == 1_001)
        #expect(AIPreflight.pages(characters: 0) == 0)
        #expect(AIPreflight.pages(characters: 1) == 1)
        #expect(AIPreflight.pages(characters: 3_000) == 1)
        #expect(AIPreflight.pages(characters: 3_001) == 2)
    }

    @Test func smallWeekPlanStaysAtStandard() {
        let profile = AIPreflight.analyze(task: .weekPlan, inputCharacters: 6_400, sections: 4, rules: 2, freeTextCharacters: 300)
        #expect(profile.estimatedInputTokens == 2_000)
        #expect(profile.requiredInputTokens == 2_600)
        #expect(profile.expectedOutputTokens == 4_000 + 4 * 350)
        #expect(profile.complexity < 0.6)
        #expect(profile.effort == .high)
        #expect(profile.depth == .standard)
        #expect(profile.reasons == ["Überschaubare Woche"])
        #expect(profile.documentPages == nil)
        // Never below "Standard", even for nothing at all.
        #expect(AIPreflight.analyze(task: .weekPlan, inputCharacters: 0).effort == .high)
    }

    @Test func largeWeekPlanGoesDeep() {
        let profile = AIPreflight.analyze(task: .weekPlan, inputCharacters: 160_000, sections: 12, rules: 15, freeTextCharacters: 3_000)
        #expect(profile.estimatedInputTokens == 50_000)
        #expect(profile.complexity == 1)
        #expect(profile.effort == .xhigh)
        #expect(profile.depth == .gruendlich)
        #expect(profile.reasons == ["Viele Kategorien und Regeln", "Langer Prompt (etwa 50.000 Tokens)", "Viel eigener Text für die Woche"])
    }

    @Test func xhighFromComplexitySixTenths() {
        // 0.3 (12 sections) + 0.25 (15 rules) + 0.15 × free text share.
        let exactly = AIPreflight.analyze(task: .weekPlan, inputCharacters: 0, sections: 12, rules: 15, freeTextCharacters: 1_000)
        #expect(exactly.complexity == 0.6)
        #expect(exactly.effort == .xhigh)
        let below = AIPreflight.analyze(task: .weekPlan, inputCharacters: 0, sections: 12, rules: 15, freeTextCharacters: 600)
        #expect(below.complexity == 0.58)
        #expect(below.effort == .high)
    }

    @Test func documentCheckByLength() {
        let short = AIPreflight.analyze(task: .documentCheck, inputCharacters: 10_000, documentPages: 2)
        #expect(short.expectedOutputTokens == 2_500 + 400)
        #expect(short.effort == .high && short.depth == .standard)
        #expect(short.reasons == ["Kurzes Dokument (2 Seiten)"])
        let long = AIPreflight.analyze(task: .documentCheck, inputCharacters: 40_000, sections: 10, rules: 2, documentPages: 12)
        #expect(long.effort == .xhigh && long.depth == .gruendlich)
        #expect(long.reasons == ["Langes Dokument (12 Seiten)", "Viele Kategorien und Regeln"])
        let estimated = AIPreflight.analyze(task: .documentCheck, inputCharacters: 9_001)
        #expect(estimated.documentPages == 4)
        #expect(estimated.reasons == ["Dokument mit 4 Seiten"])
        #expect(AIPreflight.analyze(task: .documentCheck, inputCharacters: 500, documentPages: 1).reasons == ["Kurzes Dokument (1 Seite)"])
        // A very long text is long without a page count, too.
        let dense = AIPreflight.analyze(task: .documentCheck, inputCharacters: 100_000, documentPages: 3)
        #expect(dense.effort == .xhigh)
        #expect(dense.reasons == ["Langer Text (etwa 31.000 Tokens)"])
        #expect(AIPreflight.analyze(task: .documentCheck, inputCharacters: 1_000).expectedOutputTokens == 2_540)
    }

    @Test func adviceIsLight() {
        let profile = AIPreflight.analyze(task: .modelAdvice, inputCharacters: 2_000)
        #expect(profile.expectedOutputTokens == 600)
        #expect(profile.effort == .low && profile.depth == .schnell)
        #expect(profile.complexity == 0)
        #expect(profile.reasons == ["Kurze Frage – wenig Aufwand"])
    }

    @Test func depthAndEffort() {
        #expect(AIEffort.allCases.map { AIPreflight.Depth(effort: $0) } == [.schnell, .schnell, .standard, .gruendlich, .gruendlich])
        #expect(AIPreflight.Depth.allCases.map(\.effort) == [.medium, .high, .xhigh])
        #expect(AIPreflight.Depth.allCases.map(\.title) == ["Schnell", "Standard", "Gründlich"])
        for depth in AIPreflight.Depth.allCases { #expect(AIPreflight.Depth(effort: depth.effort) == depth) }
    }

    @Test func profileIsCodable() throws {
        let profile = AIPreflight.analyze(task: .documentCheck, inputCharacters: 12_345, sections: 3, rules: 1, documentPages: 5)
        let data = try JSONEncoder().encode(profile)
        #expect(try JSONDecoder().decode(AIPreflight.Profile.self, from: data) == profile)
    }
}

@Suite("Kv12 model advisor: local pick")
struct AIModelAdvisorLocalTests {
    @Test func limitsDecide() {
        let profile = AdvisorFixture.plan(characters: 32_000, sections: 4) // 10 000 tokens in, 5 400 out
        #expect(profile.requiredInputTokens == 13_000)
        #expect(AIModelAdvisor.fits(AdvisorFixture.model("model-x", created: nil, input: 13_000, output: 5_400), profile: profile))
        #expect(!AIModelAdvisor.fits(AdvisorFixture.model("model-x", created: nil, input: 12_999), profile: profile))
        #expect(!AIModelAdvisor.fits(AdvisorFixture.model("model-x", created: nil, output: 5_399), profile: profile))
        #expect(AIModelAdvisor.fits(AdvisorFixture.model("model-x", created: nil, input: nil, output: nil), profile: profile),
                "a limit the API didn't state doesn't exclude")
    }

    @Test func newestFittingModelWins() throws {
        let pick = try #require(AIModelAdvisor.localPick(models: AdvisorFixture.models, profile: AdvisorFixture.plan(),
                                                         now: AdvisorFixture.stamp))
        #expect(pick.modelID == "model-a")
        #expect(pick.effort == .high)
        #expect(pick.source == .local)
        #expect(pick.createdAt == AdvisorFixture.stamp)
        #expect(pick.alternativeModelID == nil)
        #expect(pick.reason == "Das neueste Modell, dessen Grenzen für diese Aufgabe reichen.")
        // Deterministic.
        #expect(AIModelAdvisor.localPick(models: AdvisorFixture.models, profile: AdvisorFixture.plan(), now: AdvisorFixture.stamp) == pick)
        #expect(AIModelAdvisor.localPick(models: AdvisorFixture.models.reversed(), profile: AdvisorFixture.plan(), now: AdvisorFixture.stamp) == pick)
    }

    @Test func preferredModelWhenItFits() throws {
        let pick = try #require(AIModelAdvisor.localPick(models: AdvisorFixture.models, profile: AdvisorFixture.plan(), preferred: "model-b",
                                                         now: AdvisorFixture.stamp))
        #expect(pick.modelID == "model-b")
        #expect(pick.reason == "Dein gewähltes Modell reicht für diese Aufgabe.")
        // Too small for a big prompt (200 000 context): the newest that fits, and why.
        let big = AdvisorFixture.plan(characters: 600_000)
        let other = try #require(AIModelAdvisor.localPick(models: AdvisorFixture.models, profile: big, preferred: "model-b"))
        #expect(other.modelID == "model-a")
        #expect(other.reason == "Dein gewähltes Modell ist für diese Aufgabe zu klein – deshalb das neueste, das reicht.")
        // An unknown preference is ignored.
        #expect(AIModelAdvisor.localPick(models: AdvisorFixture.models, profile: AdvisorFixture.plan(), preferred: "model-z")?.modelID == "model-a")
    }

    @Test func noModelFits() {
        #expect(AIModelAdvisor.localPick(models: [], profile: AdvisorFixture.plan()) == nil)
        let huge = AdvisorFixture.plan(characters: 4_000_000)
        #expect(AIModelAdvisor.localPick(models: AdvisorFixture.models, profile: huge) == nil)
    }

    @Test func effortFallsBackToWhatTheModelSupports() throws {
        let deep = AdvisorFixture.plan(characters: 160_000, sections: 12, rules: 15)
        #expect(deep.effort == .xhigh)
        let limited = AdvisorFixture.model("model-b", created: AdvisorFixture.day(2026, 3, 1), input: 1_000_000, output: 128_000,
                                           efforts: [.low, .medium, .high])
        let pick = try #require(AIModelAdvisor.localPick(models: [limited], profile: deep))
        #expect(pick.effort == .high)
        #expect(pick.reason == "Das neueste Modell, dessen Grenzen für diese Aufgabe reichen. „Gründlich“ kann es nicht, deshalb „Standard“.")

        let onlyDeep = AdvisorFixture.model("model-c", created: nil, efforts: [.max, .xhigh])
        #expect(AIModelAdvisor.supportedEffort(.high, for: onlyDeep) == .xhigh, "nothing below: the nearest above")
        #expect(AIModelAdvisor.supportedEffort(.max, for: limited) == .high)
        #expect(AIModelAdvisor.supportedEffort(.medium, for: limited) == .medium)
        #expect(AIModelAdvisor.supportedEffort(.xhigh, for: AdvisorFixture.model("model-d", created: nil, efforts: nil)) == .xhigh,
                "unknown: as wanted")
        #expect(AIModelAdvisor.supportedEffort(.xhigh, for: AdvisorFixture.model("model-e", created: nil, efforts: nil, effortControl: false))
            == .xhigh, "no effort control: the conversation leaves it out")
    }

    @Test func modelsWithoutADateComeLast() {
        let undated = AdvisorFixture.model("model-u", created: nil)
        let dated = AdvisorFixture.model("model-b", created: AdvisorFixture.day(2025, 1, 1))
        #expect(AIModelAdvisor.localPick(models: [undated, dated], profile: AdvisorFixture.plan())?.modelID == "model-b")
        #expect(AIModelAdvisor.localPick(models: [undated, AdvisorFixture.model("model-v", created: nil)], profile: AdvisorFixture.plan())?.modelID
            == "model-u", "the list's order")
    }
}

@Suite("Kv12 model advisor: advice")
struct AIModelAdvisorAdviceTests {
    @Test func questionListsModelsAndProfile() {
        let small = AdvisorFixture.model("model-c", name: "Modell C", created: nil, input: 8_000, output: nil, efforts: nil)
        let models = AdvisorFixture.models + [small]
        let profile = AIPreflight.analyze(task: .weekPlan, inputCharacters: 32_000, sections: 9, rules: 4, freeTextCharacters: 1_200)
        let question = AIModelAdvisor.adviceQuestion(models: models, profile: profile, task: .weekPlan)
        let lines = question.components(separatedBy: "\n")
        #expect(lines.first?.hasPrefix("Aufgabe: Wochenplan – den vollständigen Wochenplan als CSV") == true)
        #expect(lines.contains("- Eingabe: etwa 10.000 Tokens (Kontext mindestens 13.000 Tokens)"))
        #expect(lines.contains("- Erwartete Antwort: etwa 7.150 Tokens"))
        #expect(lines.contains("- Umfang: 9 Kategorien, 4 Regeln, 1.200 Zeichen eigener Text"))
        #expect(lines.contains("- Thalias Einschätzung: Tiefe high – Viele Kategorien und Regeln"))
        let listed = lines.filter { $0.hasPrefix("- id: ") }
        #expect(listed == [
            "- id: model-a · Name: Modell A · erschienen: 2026-10-01 · Kontext: 1.000.000 Tokens · Antwort bis: 128.000 Tokens · Tiefen: low, medium, high, xhigh, max",
            "- id: model-b · Name: Modell B · erschienen: 2026-03-01 · Kontext: 200.000 Tokens · Antwort bis: 64.000 Tokens · Tiefen: low, medium, high",
            "- id: model-c · Name: Modell C · erschienen: unbekannt · Kontext: 8.000 Tokens · Antwort bis: nicht angegeben · Tiefen: nicht angegeben · zu klein für diese Aufgabe",
        ])
        #expect(question.hasSuffix("Begründe beides in je einem Satz auf Deutsch."))
    }

    @Test func adviceSchemaFollowsTheRules() {
        #expect(AITasksFixture.schemaProblems(AIModelAdvisor.adviceSchema) == [])
        #expect(AIModelAdvisor.adviceSchema["required"] == ["modelID", "effort", "reason", "alternativeModelID", "alternativeReason"])
        #expect(AIModelAdvisor.adviceSchema["properties"]?["effort"]?["enum"] == ["low", "medium", "high", "xhigh", "max"])
    }

    @Test func parseAdviceAcceptsOnlyListedModels() throws {
        let models = AdvisorFixture.models
        let json = #"{"modelID":"model-a","effort":"xhigh","reason":" Am gründlichsten. ","alternativeModelID":"model-b","alternativeReason":"Schneller."}"#
        let advice = try #require(AIModelAdvisor.parseAdvice(json, models: models, now: AdvisorFixture.stamp))
        #expect(advice == AIModelAdvisor.Recommendation(modelID: "model-a", effort: .xhigh, reason: "Am gründlichsten.",
                                                         alternativeModelID: "model-b", alternativeReason: "Schneller.",
                                                         source: .advice, createdAt: AdvisorFixture.stamp))
        #expect(AIModelAdvisor.parseAdvice(#"{"modelID":"model-z","effort":"high","reason":"","alternativeModelID":"","alternativeReason":""}"#,
                                           models: models) == nil)
        #expect(AIModelAdvisor.parseAdvice("Keine Ahnung.", models: models) == nil)
        #expect(AIModelAdvisor.parseAdvice(#"{"effort":"high"}"#, models: models) == nil)
    }

    @Test func parseAdviceClampsAndCleansUp() throws {
        let models = AdvisorFixture.models
        let clamped = try #require(AIModelAdvisor.parseAdvice(
            "```json\n{\"modelID\":\"model-b\",\"effort\":\"MAX\",\"reason\":\"\",\"alternativeModelID\":\"model-b\",\"alternativeReason\":\"Gleich.\"}\n```",
            models: models))
        #expect(clamped.effort == .high, "model-b goes up to high")
        #expect(clamped.reason == "Von Claude empfohlen.")
        #expect(clamped.alternativeModelID == nil && clamped.alternativeReason == nil, "the same model is no alternative")
        let unknown = try #require(AIModelAdvisor.parseAdvice(
            #"{"modelID":"model-a","effort":"turbo","reason":"Passt.","alternativeModelID":"model-q","alternativeReason":"Gibt es nicht."}"#,
            models: models))
        #expect(unknown.effort == .high, "an unreadable effort counts as high")
        #expect(unknown.alternativeModelID == nil && unknown.alternativeReason == nil)
        let noReason = try #require(AIModelAdvisor.parseAdvice(
            #"{"modelID":"model-a","effort":"low","reason":"Kurz.","alternativeModelID":"model-b","alternativeReason":" "}"#, models: models))
        #expect(noReason.alternativeModelID == "model-b" && noReason.alternativeReason == nil)
    }
}

@Suite("Kv12 model advisor: recommendation and cache")
struct AIModelAdvisorCacheTests {
    let recommendation = AIModelAdvisor.Recommendation(modelID: "model-a", effort: .xhigh, reason: "Am gründlichsten.",
                                                       alternativeModelID: "model-b", alternativeReason: "Schneller.", source: .advice,
                                                       createdAt: AdvisorFixture.stamp)

    @Test func recommendationReadsAndCodes() throws {
        let models = AdvisorFixture.models
        #expect(recommendation.headline(models: models) == "Empfohlen: Modell A · Gründlich")
        #expect(recommendation.depth == .gruendlich)
        #expect(recommendation.model(in: models)?.id == "model-a")
        #expect(recommendation.alternative(in: models)?.displayName == "Modell B")
        #expect(AIModelAdvisor.Recommendation(modelID: "model-q", effort: .low, reason: "", source: .local).headline(models: models)
            == "Empfohlen: model-q · Leicht")
        let data = try JSONEncoder().encode(recommendation)
        #expect(try JSONDecoder().decode(AIModelAdvisor.Recommendation.self, from: data) == recommendation)
        #expect(recommendation.isFresh(now: AdvisorFixture.stamp.addingTimeInterval(13 * 86_400)))
        #expect(!recommendation.isFresh(now: AdvisorFixture.stamp.addingTimeInterval(14 * 86_400)))
        #expect(!recommendation.isFresh(now: AdvisorFixture.stamp.addingTimeInterval(-3_600)), "not from the future")
    }

    @Test func cacheHoldsForTheSameModelList() {
        let models = AdvisorFixture.models
        let data = AIModelAdvisor.cacheData(recommendation, models: models)
        let tomorrow = AdvisorFixture.stamp.addingTimeInterval(86_400)
        #expect(AIModelAdvisor.cachedRecommendation(from: data, models: models, now: tomorrow) == recommendation)
        #expect(AIModelAdvisor.cachedRecommendation(from: data, models: models.reversed(), now: tomorrow) == recommendation,
                "the order doesn't matter")
        let more = models + [AdvisorFixture.model("model-n", created: AdvisorFixture.day(2026, 12, 1))]
        #expect(AIModelAdvisor.cachedRecommendation(from: data, models: more, now: tomorrow) == nil, "a new model asks again")
        #expect(AIModelAdvisor.cachedRecommendation(from: data, models: models, now: AdvisorFixture.stamp.addingTimeInterval(15 * 86_400)) == nil)
        #expect(AIModelAdvisor.cachedRecommendation(from: nil, models: models) == nil)
        #expect(AIModelAdvisor.cachedRecommendation(from: Data("kaputt".utf8), models: models) == nil)
        // The recommended model is gone (a list made without it).
        let other = [AdvisorFixture.model("model-b", created: AdvisorFixture.day(2026, 3, 1), efforts: [.low, .medium, .high])]
        let stale = AIModelAdvisor.cacheData(recommendation, models: other)
        #expect(AIModelAdvisor.cachedRecommendation(from: stale, models: other, now: tomorrow) == nil)
        #expect(AIModelAdvisor.cacheKey(for: .weekPlan) == "ai.recommendation.weekPlan")
        #expect(AIModelAdvisor.cacheKey(for: .documentCheck) == "ai.recommendation.documentCheck")
    }

    @Test func modelListHashIsStable() {
        let models = AdvisorFixture.models
        let hash = AIModelAdvisor.modelListHash(models)
        #expect(hash == AIModelAdvisor.modelListHash(models))
        #expect(hash == AIModelAdvisor.modelListHash(models.reversed()))
        var changed = models
        changed[0].maxOutputTokens = 32_000
        #expect(hash != AIModelAdvisor.modelListHash(changed), "a changed limit is a new list")
        let isHex: Bool = !hash.isEmpty && hash.allSatisfy { $0.isHexDigit }
        #expect(isHex)
    }
}
