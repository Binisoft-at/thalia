import Foundation

// Kv12: before each AI task Thalia looks at it (`AIPreflight`: size, structure, rules, free text → tokens,
// complexity, depth and effort) and recommends a model (`AIModelAdvisor`): first locally from the Models API's facts
// (limits, efforts, release date), then – once per task and model list, cached 14 days – by asking Claude itself
// which of the listed models gives the best answer. Only ids from the list count; no model is named in code.

/// The pre-analysis of an AI task.
public enum AIPreflight {
    /// The depth the card shows; each stands for one effort level.
    public enum Depth: String, CaseIterable, Codable, Sendable, Identifiable {
        case schnell, standard, gruendlich

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .schnell: "Schnell"
            case .standard: "Standard"
            case .gruendlich: "Gründlich"
            }
        }

        public var detail: String {
            switch self {
            case .schnell: "Kurz nachdenken – für kleine Aufgaben."
            case .standard: "Sorgfältig – für die meisten Aufgaben."
            case .gruendlich: "Länger nachdenken – für große Pläne und lange Dokumente."
            }
        }

        /// The effort the depth sends.
        public var effort: AIEffort {
            switch self {
            case .schnell: .medium
            case .standard: .high
            case .gruendlich: .xhigh
            }
        }

        /// low and medium → schnell, high → standard, xhigh and max → gründlich.
        public init(effort: AIEffort) {
            switch effort {
            case .low, .medium: self = .schnell
            case .high: self = .standard
            case .xhigh, .max: self = .gruendlich
            }
        }
    }

    /// What the analysis found.
    public struct Profile: Sendable, Hashable, Codable {
        public var task: ThaliaAITask
        public var inputCharacters: Int
        /// characters / 3.2, rounded up.
        public var estimatedInputTokens: Int
        public var expectedOutputTokens: Int
        public var sections: Int
        public var rules: Int
        public var freeTextCharacters: Int
        /// Pages of the checked document (given, or estimated from the characters); nil for other tasks.
        public var documentPages: Int?
        /// 0…1 from size, sections, rules, free text (and pages).
        public var complexity: Double
        public var depth: Depth
        public var effort: AIEffort
        /// Plain German, for the card ("Viele Kategorien und Regeln", "Langes Dokument (12 Seiten)").
        public var reasons: [String]

        public init(task: ThaliaAITask, inputCharacters: Int, estimatedInputTokens: Int, expectedOutputTokens: Int, sections: Int = 0,
                    rules: Int = 0, freeTextCharacters: Int = 0, documentPages: Int? = nil, complexity: Double, depth: Depth,
                    effort: AIEffort, reasons: [String] = []) {
            self.task = task
            self.inputCharacters = inputCharacters
            self.estimatedInputTokens = estimatedInputTokens
            self.expectedOutputTokens = expectedOutputTokens
            self.sections = sections
            self.rules = rules
            self.freeTextCharacters = freeTextCharacters
            self.documentPages = documentPages
            self.complexity = complexity
            self.depth = depth
            self.effort = effort
            self.reasons = reasons
        }

        /// The context a model needs: 1.3 × the estimated input, rounded up.
        public var requiredInputTokens: Int { (estimatedInputTokens * 13 + 9) / 10 }
    }

    /// A model's context must hold this multiple of the estimated input.
    public static let inputMargin = 1.3
    /// Characters of a page, for documents without a page count.
    public static let charactersPerPage = 3_000
    /// From this many pages a document counts as long.
    public static let longDocumentPages = 10

    /// Estimated tokens: characters / 3.2, rounded up (exact in integers).
    public static func tokens(characters: Int) -> Int {
        guard characters > 0 else { return 0 }
        return (characters * 10 + 31) / 32
    }

    /// Estimated pages: 3 000 characters a page, rounded up; 0 for no text.
    public static func pages(characters: Int) -> Int {
        guard characters > 0 else { return 0 }
        return (characters + charactersPerPage - 1) / charactersPerPage
    }

    /// - Parameters:
    ///   - inputCharacters: everything sent (system prompt and question).
    ///   - sections: the plan's categories (week plan) or the structure's categories (check).
    ///   - rules: plan basis entries and period rules.
    ///   - freeTextCharacters: the person's own text (recap, feedback, notes for the week).
    ///   - documentPages: the checked document's pages; nil: estimated from `inputCharacters` (check only).
    public static func analyze(task: ThaliaAITask, inputCharacters: Int, sections: Int = 0, rules: Int = 0, freeTextCharacters: Int = 0,
                               documentPages: Int? = nil) -> Profile {
        let characters = max(0, inputCharacters)
        let sections = max(0, sections)
        let rules = max(0, rules)
        let freeText = max(0, freeTextCharacters)
        let input = tokens(characters: characters)
        var pages: Int? = documentPages.map { max(0, $0) }
        if task == .documentCheck, pages == nil { pages = Self.pages(characters: characters) }

        let output: Int
        switch task {
        case .weekPlan: output = 4_000 + 350 * sections
        case .documentCheck: output = 2_500 + (characters * 40 + 999) / 1_000
        case .modelAdvice: output = 600
        // Kv12 wave 2: a draft of goals, categories and trackers – grows with the person's text.
        case .onboarding: output = min(32_000, 6_000 + 4 * freeText)
        // Kv13: an answer, and with a change request a week's plan as CSV.
        case .chat: output = 3_000 + 350 * sections
        // Kv13: a short JSON (summary, lists, three hints).
        case .analysis: output = 2_000
        }

        let size = share(Double(input), of: 50_000)
        let sectionShare = share(Double(sections), of: 12)
        let ruleShare = share(Double(rules), of: 15)
        let freeShare = share(Double(freeText), of: 3_000)
        let pageShare = share(Double(pages ?? 0), of: 20)
        var complexity: Double
        switch task {
        case .weekPlan: complexity = 0.3 * size + 0.3 * sectionShare + 0.25 * ruleShare + 0.15 * freeShare
        case .documentCheck: complexity = 0.35 * size + 0.35 * pageShare + 0.15 * sectionShare + 0.15 * ruleShare
        case .modelAdvice: complexity = 0
        case .onboarding: complexity = 0.5 * freeShare + 0.5 * size
        case .chat: complexity = 0.4 * size + 0.3 * sectionShare + 0.2 * ruleShare + 0.1 * freeShare
        case .analysis: complexity = 0.6 * size + 0.4 * sectionShare
        }
        complexity = (min(1, max(0, complexity)) * 100).rounded() / 100

        let manyParts = sections >= 8 || rules >= 8
        let isLong = (pages ?? 0) >= longDocumentPages || input >= 30_000
        let effort: AIEffort
        var reasons: [String] = []
        switch task {
        case .weekPlan:
            // A week plan never gets less than "Standard".
            effort = complexity >= 0.6 ? .xhigh : .high
            if manyParts { reasons.append("Viele Kategorien und Regeln") }
            if input >= 15_000 { reasons.append("Langer Prompt (etwa \(roundedTokens(input)) Tokens)") }
            if freeText >= 1_500 { reasons.append("Viel eigener Text für die Woche") }
            if reasons.isEmpty { reasons.append("Überschaubare Woche") }
        case .documentCheck:
            effort = isLong || complexity >= 0.6 ? .xhigh : .high
            let pageText = Format.count(pages ?? 0, "Seite", "Seiten")
            if (pages ?? 0) >= longDocumentPages {
                reasons.append("Langes Dokument (\(pageText))")
            } else if isLong {
                reasons.append("Langer Text (etwa \(roundedTokens(input)) Tokens)")
            } else if (pages ?? 0) <= 3 {
                reasons.append("Kurzes Dokument (\(pageText))")
            } else {
                reasons.append("Dokument mit \(pageText)")
            }
            if manyParts { reasons.append("Viele Kategorien und Regeln") }
        case .modelAdvice:
            effort = .low
            reasons.append("Kurze Frage – wenig Aufwand")
        case .onboarding:
            effort = complexity >= 0.6 ? .xhigh : .high
            reasons.append(freeText >= 1_500 ? "Viel eigener Text zu Zielen und Woche" : "Ziele in eigenen Worten")
        case .chat:
            effort = complexity >= 0.6 ? .xhigh : .high
            reasons.append(manyParts ? "Fragen zu vielen Kategorien und Regeln" : "Fragen zu deinen Zielen und Wochen")
        case .analysis:
            effort = .high
            reasons.append("Rückblick über die letzten Wochen")
        }
        return Profile(task: task, inputCharacters: characters, estimatedInputTokens: input, expectedOutputTokens: output,
                       sections: sections, rules: rules, freeTextCharacters: freeText, documentPages: pages, complexity: complexity,
                       depth: Depth(effort: effort), effort: effort, reasons: reasons)
    }

    static func share(_ value: Double, of full: Double) -> Double { min(1, max(0, value / full)) }

    /// "18.000": to the thousand (to the hundred below 1 000).
    static func roundedTokens(_ tokens: Int) -> String {
        let step = tokens >= 1_000 ? 1_000 : 100
        let rounded = ((tokens + step / 2) / step) * step
        return Format.number(Double(rounded), decimals: 0)
    }
}

/// The model recommendation for an AI task.
public enum AIModelAdvisor {
    public struct Recommendation: Sendable, Hashable, Codable {
        public enum Source: String, Codable, Sendable {
            /// Claude's own advice (`parseAdvice`).
            case advice
            /// Thalia's rule (`localPick`).
            case local
        }

        public var modelID: String
        public var effort: AIEffort
        /// One German sentence.
        public var reason: String
        public var alternativeModelID: String?
        public var alternativeReason: String?
        public var source: Source
        public var createdAt: Date

        public init(modelID: String, effort: AIEffort, reason: String, alternativeModelID: String? = nil, alternativeReason: String? = nil,
                    source: Source, createdAt: Date = Date()) {
            self.modelID = modelID
            self.effort = effort
            self.reason = reason
            self.alternativeModelID = alternativeModelID
            self.alternativeReason = alternativeReason
            self.source = source
            self.createdAt = createdAt
        }

        public var depth: AIPreflight.Depth { AIPreflight.Depth(effort: effort) }

        public func model(in models: [AIModelInfo]) -> AIModelInfo? { models.first { $0.id == modelID } }

        public func alternative(in models: [AIModelInfo]) -> AIModelInfo? {
            guard let alternativeModelID else { return nil }
            return models.first { $0.id == alternativeModelID }
        }

        /// "Empfohlen: Modell A · Gründlich" (the id when the model isn't listed).
        public func headline(models: [AIModelInfo]) -> String {
            "Empfohlen: \(model(in: models)?.displayName ?? modelID) · \(effort.title)"
        }

        /// Younger than `AIModelAdvisor.cacheDuration` (and not from the future).
        public func isFresh(now: Date = Date()) -> Bool {
            let age = now.timeIntervalSince(createdAt)
            return age >= -60 && age < AIModelAdvisor.cacheDuration
        }
    }

    /// How long a recommendation is kept: 14 days.
    public static let cacheDuration: TimeInterval = 14 * 24 * 60 * 60

    // MARK: Local pick

    /// Whether the model's limits fit the task: context ≥ 1.3 × the estimated input, output ≥ the expected answer.
    /// A limit the API didn't state doesn't exclude a model.
    public static func fits(_ model: AIModelInfo, profile: AIPreflight.Profile) -> Bool {
        if let limit = model.maxInputTokens, limit < profile.requiredInputTokens { return false }
        if let limit = model.maxOutputTokens, limit < profile.expectedOutputTokens { return false }
        return true
    }

    /// `wanted` if the model supports it (or didn't say); else the highest supported level below it, else the lowest
    /// above it. A model without effort control keeps `wanted` (the conversation leaves it out, `adapted(to:)`).
    public static func supportedEffort(_ wanted: AIEffort, for model: AIModelInfo) -> AIEffort {
        guard model.supportsEffort != false, let levels = model.supportedEfforts, !levels.isEmpty, !levels.contains(wanted) else {
            return wanted
        }
        let sorted = levels.sorted { $0.rank < $1.rank }
        return sorted.last(where: { $0.rank < wanted.rank }) ?? sorted.first(where: { $0.rank > wanted.rank }) ?? wanted
    }

    /// Thalia's own pick: of the models whose limits fit, `preferred` if it is one of them, else the newest (release
    /// date; without one the list's order). The profile's effort, lowered to what the model supports. nil when no
    /// model fits. Deterministic.
    public static func localPick(models: [AIModelInfo], profile: AIPreflight.Profile, preferred: String? = nil,
                                 now: Date = Date()) -> Recommendation? {
        let fitting = AIModelsAPI.newestFirst(models).filter { fits($0, profile: profile) }
        let preferredModel: AIModelInfo? = preferred.flatMap { id in fitting.first { $0.id == id } }
        guard let model = preferredModel ?? fitting.first else { return nil }
        let effort = supportedEffort(profile.effort, for: model)
        var reason: String
        if preferredModel != nil {
            reason = "Dein gewähltes Modell reicht für diese Aufgabe."
        } else if let preferred, models.contains(where: { $0.id == preferred }) {
            reason = "Dein gewähltes Modell ist für diese Aufgabe zu klein – deshalb das neueste, das reicht."
        } else {
            reason = "Das neueste Modell, dessen Grenzen für diese Aufgabe reichen."
        }
        if effort != profile.effort {
            reason += " „\(profile.effort.title)“ kann es nicht, deshalb „\(effort.title)“."
        }
        return Recommendation(modelID: model.id, effort: effort, reason: reason, source: .local, createdAt: now)
    }

    // MARK: Claude's advice

    /// The advice's system prompt.
    public static let adviceSystem: [String] = [
        "Du hilfst der App Thalia, für eine KI-Aufgabe das passende Modell von Claude und die passende Tiefe (effort) zu wählen. Du bekommst die Modelle, die der Schlüssel der Person nutzen kann – mit id, Name, Erscheinungsdatum, Grenzen und unterstützten Tiefen – und das Profil der Aufgabe.",
        "Wähle nur ids und Tiefen aus der Liste; ein Modell, dessen Kontext oder Antwortlänge nicht reicht, kommt nicht in Frage. Ziel ist die bestmögliche Antwort für genau diese Aufgabe. Nenne zusätzlich eine günstigere Alternative, die noch gut genug ist, oder lass alternativeModelID leer. Begründe beides in je einem kurzen Satz auf Deutsch in der du-Form. Antworte nur mit dem JSON nach dem Schema.",
    ]

    /// `{modelID, effort, reason, alternativeModelID, alternativeReason}` – all required, `additionalProperties: false`.
    public static let adviceSchema: AIJSON = ThaliaAISchema.object([
        ("modelID", ThaliaAISchema.text),
        ("effort", ThaliaAISchema.oneOf(AIEffort.allCases.map(\.rawValue))),
        ("reason", ThaliaAISchema.text),
        ("alternativeModelID", ThaliaAISchema.text),
        ("alternativeReason", ThaliaAISchema.text),
    ])

    /// The advice's question: the task and its profile, then every model with id, name, release date, limits and
    /// efforts (newest first), then what to choose.
    public static func adviceQuestion(models: [AIModelInfo], profile: AIPreflight.Profile, task: ThaliaAITask) -> String {
        var out: [String] = []
        out.append("Aufgabe: \(task.title) – \(taskDescription(task)).")
        out.append("")
        out.append("Profil der Aufgabe:")
        out.append("- Eingabe: etwa \(Format.number(Double(profile.estimatedInputTokens), decimals: 0)) Tokens (Kontext mindestens \(Format.number(Double(profile.requiredInputTokens), decimals: 0)) Tokens)")
        out.append("- Erwartete Antwort: etwa \(Format.number(Double(profile.expectedOutputTokens), decimals: 0)) Tokens")
        out.append("- Komplexität: \(Format.number(profile.complexity, decimals: 2)) von 1")
        var parts: [String] = []
        if profile.sections > 0 { parts.append("\(profile.sections) Kategorien") }
        if profile.rules > 0 { parts.append("\(profile.rules) Regeln") }
        if profile.freeTextCharacters > 0 { parts.append("\(Format.number(Double(profile.freeTextCharacters), decimals: 0)) Zeichen eigener Text") }
        if let pages = profile.documentPages, pages > 0 { parts.append(Format.count(pages, "Seite", "Seiten")) }
        if !parts.isEmpty { out.append("- Umfang: " + parts.joined(separator: ", ")) }
        out.append("- Thalias Einschätzung: Tiefe \(profile.effort.rawValue) – \(profile.reasons.joined(separator: "; "))")
        out.append("")
        out.append("Modelle, die der Schlüssel nutzen kann (neueste zuerst):")
        for model in AIModelsAPI.newestFirst(models) {
            var line = "- id: \(model.id) · Name: \(model.displayName)"
            line += " · erschienen: \(model.createdAt.map(dayText) ?? "unbekannt")"
            line += " · Kontext: \(model.maxInputTokens.map { "\(Format.number(Double($0), decimals: 0)) Tokens" } ?? "nicht angegeben")"
            line += " · Antwort bis: \(model.maxOutputTokens.map { "\(Format.number(Double($0), decimals: 0)) Tokens" } ?? "nicht angegeben")"
            line += " · Tiefen: \(effortText(model))"
            if !fits(model, profile: profile) { line += " · zu klein für diese Aufgabe" }
            out.append(line)
        }
        out.append("")
        out.append("Welches Modell und welche Tiefe (effort) liefern für diese Aufgabe die bestmögliche Antwort? Nenne außerdem eine günstigere Alternative aus der Liste, die noch gut genug ist (sonst alternativeModelID leer). Begründe beides in je einem Satz auf Deutsch.")
        return out.joined(separator: "\n")
    }

    static func taskDescription(_ task: ThaliaAITask) -> String {
        switch task {
        case .weekPlan:
            "den vollständigen Wochenplan als CSV aus einem langen Planungsprompt erstellen (Regeln, Vorwoche, Rückblick, Rückmeldung und Angaben für die neue Woche)"
        case .documentCheck:
            "ein Dokument gegen die Ziele, Messwerte und den Plan in Thalia prüfen und Korrekturen vorschlagen"
        case .modelAdvice:
            "für eine Aufgabe ein Modell und eine Tiefe empfehlen"
        case .onboarding:
            "aus der eigenen Beschreibung einer Person Jahresziele, Kategorien und Tracking-Punkte für die Einrichtung als JSON vorschlagen"
        case .chat:
            "Fragen zu Zielen, Wochen und Wertungen beantworten und gewünschte Änderungen als Plan-CSV für die Vorschau vorschlagen"
        case .analysis:
            "aus dem Rückblick der letzten Wochen eine kurze Auswertung mit drei Hinweisen für die nächste Woche schreiben"
        }
    }

    /// "low, medium, high"; "keine Tiefen-Steuerung"; "nicht angegeben".
    static func effortText(_ model: AIModelInfo) -> String {
        if model.supportsEffort == false { return "keine Tiefen-Steuerung" }
        guard let levels = model.supportedEfforts else { return "nicht angegeben" }
        let sorted = levels.sorted { $0.rank < $1.rank }
        return sorted.isEmpty ? "keine" : sorted.map(\.rawValue).joined(separator: ", ")
    }

    /// "2026-10-01" (UTC).
    static func dayText(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.formatOptions = [.withFullDate]
        return formatter.string(from: date)
    }

    /// Reads the advice: the model must be in `models` (else nil), an effort it doesn't support is moved to the
    /// nearest supported one (`supportedEffort`; an unreadable effort counts as "high"), an alternative that isn't
    /// listed or is the same model is dropped.
    public static func parseAdvice(_ json: String, models: [AIModelInfo], now: Date = Date()) -> Recommendation? {
        guard let object = ThaliaAIPrompts.jsonObject(in: json) else { return nil }
        let id = ThaliaAIPrompts.text(object["modelID"])
        guard !id.isEmpty, let model = models.first(where: { $0.id == id }) else { return nil }
        let wanted = AIEffort(rawValue: ThaliaAIPrompts.text(object["effort"]).lowercased()) ?? .standard
        let effort = supportedEffort(wanted, for: model)
        let reason = ThaliaAIPrompts.text(object["reason"])
        var alternativeID: String? = ThaliaAIPrompts.text(object["alternativeModelID"])
        if let candidate = alternativeID, candidate.isEmpty || candidate == model.id || !models.contains(where: { $0.id == candidate }) {
            alternativeID = nil
        }
        let alternativeReason: String = ThaliaAIPrompts.text(object["alternativeReason"])
        return Recommendation(modelID: model.id, effort: effort, reason: reason.isEmpty ? "Von Claude empfohlen." : reason,
                              alternativeModelID: alternativeID,
                              alternativeReason: alternativeID == nil || alternativeReason.isEmpty ? nil : alternativeReason,
                              source: .advice, createdAt: now)
    }

    // MARK: Cache (the App keeps it in UserDefaults)

    /// One cached recommendation with the model list it was made for.
    public struct CacheEntry: Sendable, Hashable, Codable {
        public var modelList: String
        public var recommendation: Recommendation

        public init(modelList: String, recommendation: Recommendation) {
            self.modelList = modelList
            self.recommendation = recommendation
        }
    }

    /// UserDefaults key of a task's recommendation: "ai.recommendation.weekPlan".
    public static func cacheKey(for task: ThaliaAITask) -> String { "ai.recommendation.\(task.rawValue)" }

    /// A stable fingerprint of the model list (ids, dates, limits, efforts; order doesn't matter): FNV-1a, hex.
    public static func modelListHash(_ models: [AIModelInfo]) -> String {
        let lines: [String] = models.map { model in
            let date = model.createdAt.map { String(Int64($0.timeIntervalSince1970)) } ?? "-"
            let input: String = model.maxInputTokens.map { String($0) } ?? "-"
            let output: String = model.maxOutputTokens.map { String($0) } ?? "-"
            return [model.id, date, input, output, effortText(model)].joined(separator: "|")
        }.sorted()
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in lines.joined(separator: "\n").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }

    /// The cache entry as JSON.
    public static func cacheData(_ recommendation: Recommendation, models: [AIModelInfo]) -> Data? {
        try? JSONEncoder().encode(CacheEntry(modelList: modelListHash(models), recommendation: recommendation))
    }

    /// The cached recommendation if it was made for this model list, is fresh and its model is still listed; else nil.
    public static func cachedRecommendation(from data: Data?, models: [AIModelInfo], now: Date = Date()) -> Recommendation? {
        guard let data, let entry = try? JSONDecoder().decode(CacheEntry.self, from: data) else { return nil }
        guard entry.modelList == modelListHash(models), entry.recommendation.isFresh(now: now),
              entry.recommendation.model(in: models) != nil else { return nil }
        return entry.recommendation
    }
}
