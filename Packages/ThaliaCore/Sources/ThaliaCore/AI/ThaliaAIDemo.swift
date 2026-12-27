import Foundation

// Kv12: canned AI texts for `-Demo` launches and screenshots – the demo never goes online. Two made-up models
// ("model-a" the newest, "model-b"), a recommendation, a week-plan answer that is a valid plan CSV for the demo
// structure (written by the real exporter from the template week, so the preview reads it without warnings) and a
// document-check result. Made-up, neutral text only.

/// Canned AI answers for the demo.
public enum ThaliaAIDemo {
    /// The newer of the two demo models.
    public static let newestModelID = "model-a"
    /// The older demo model.
    public static let olderModelID = "model-b"

    /// Two made-up models, newest first.
    public static let models: [AIModelInfo] = [
        AIModelInfo(id: newestModelID, displayName: "Modell A", createdAt: day(2026, 10, 1), maxInputTokens: 1_000_000,
                    maxOutputTokens: 128_000, supportsAdaptiveThinking: true, supportsEffort: true,
                    supportedEfforts: [.low, .medium, .high, .xhigh, .max]),
        AIModelInfo(id: olderModelID, displayName: "Modell B", createdAt: day(2026, 3, 1), maxInputTokens: 200_000,
                    maxOutputTokens: 64_000, supportsAdaptiveThinking: true, supportsEffort: true,
                    supportedEfforts: [.low, .medium, .high]),
    ]

    /// A typical profile of the task (the card's reasons).
    public static func profile(task: ThaliaAITask) -> AIPreflight.Profile {
        switch task {
        case .weekPlan:
            AIPreflight.analyze(task: .weekPlan, inputCharacters: 52_000, sections: 18, rules: 8, freeTextCharacters: 1_800)
        case .documentCheck:
            AIPreflight.analyze(task: .documentCheck, inputCharacters: 21_000, sections: 18, rules: 6, documentPages: 4)
        case .modelAdvice:
            AIPreflight.analyze(task: .modelAdvice, inputCharacters: 2_400)
        case .onboarding:
            AIPreflight.analyze(task: .onboarding, inputCharacters: 9_000, freeTextCharacters: onboardingText.count)
        case .chat:
            AIPreflight.analyze(task: .chat, inputCharacters: 24_000, sections: 18, rules: 6, freeTextCharacters: chatQuestion.count)
        case .analysis:
            AIPreflight.analyze(task: .analysis, inputCharacters: 12_000, sections: 18)
        }
    }

    /// The canned advice for a task.
    public static func recommendation(task: ThaliaAITask, now: Date = Date()) -> AIModelAdvisor.Recommendation {
        switch task {
        case .weekPlan:
            AIModelAdvisor.Recommendation(
                modelID: newestModelID, effort: .xhigh,
                reason: "Viele Kategorien, eigene Regeln und ein langer Rückblick – das neueste Modell plant am gründlichsten.",
                alternativeModelID: olderModelID, alternativeReason: "Reicht für eine ruhige Woche und antwortet schneller.",
                source: .advice, createdAt: now)
        case .documentCheck:
            AIModelAdvisor.Recommendation(
                modelID: newestModelID, effort: .high,
                reason: "Ein kurzes Dokument – sorgfältig prüfen reicht, gründlicher bringt hier wenig.",
                alternativeModelID: olderModelID, alternativeReason: "Findet die groben Widersprüche ebenso.",
                source: .advice, createdAt: now)
        case .modelAdvice:
            AIModelAdvisor.Recommendation(modelID: newestModelID, effort: .low, reason: "Eine kurze Frage.", source: .local,
                                          createdAt: now)
        case .onboarding:
            AIModelAdvisor.Recommendation(
                modelID: newestModelID, effort: .high,
                reason: "Ein kurzer Text über Ziele und Woche – sorgfältig reicht für einen guten Entwurf.",
                alternativeModelID: olderModelID, alternativeReason: "Schafft den Entwurf ebenso, etwas knapper.",
                source: .advice, createdAt: now)
        case .chat:
            AIModelAdvisor.Recommendation(
                modelID: newestModelID, effort: .high,
                reason: "Fragen zu deinen Zielen und Wochen – sorgfältig reicht für gute Antworten.",
                alternativeModelID: olderModelID, alternativeReason: "Antwortet auf kurze Fragen ebenso.",
                source: .advice, createdAt: now)
        case .analysis:
            AIModelAdvisor.Recommendation(
                modelID: newestModelID, effort: .high,
                reason: "Ein Rückblick über die letzten Wochen – sorgfältig reicht.",
                alternativeModelID: olderModelID, alternativeReason: "Schafft die kurze Auswertung ebenso.",
                source: .advice, createdAt: now)
        }
    }

    // MARK: Week plan

    /// The assumption lines under the canned plan.
    public static let weekPlanNotes: [String] = [
        "Rhythmus der Vorwoche übernommen – nichts gesteigert.",
        "Samstag bleibt frei, keine Arbeitspunkte.",
        "fehlt: Budget für Ausgaben – steht in der week-Zeile.",
    ]

    /// The canned answer for planning `target`: one ```csv block (the template week, written by the exporter, with
    /// a new motto) and the assumption lines – as Claude would answer.
    public static func weekPlanAnswer(for target: WeekKey) -> String {
        var doc = Template.week(target, includeStructure: false)
        doc.weeks = [WeekRecord(week: target, title: "Ruhig starten, Rhythmus halten",
                                details: "Wie die Vorwoche, nichts gesteigert. fehlt: Budget für Ausgaben.")]
        let csv = PlanCSV.export(doc).trimmingCharacters(in: .whitespacesAndNewlines)
        return (["```csv", csv, "```", ""] + weekPlanNotes.map { "- \($0)" }).joined(separator: "\n") + "\n"
    }

    // MARK: Document check

    /// The checked document's name on the demo screen.
    public static let documentName = "Meine Ziele 2027.md"

    /// A made-up goals document.
    public static let documentText = """
    # Meine Ziele 2027

    ## Bücher
    Zwölf Bücher im Jahr, Hörbücher zählen. Jeden Abend 20 Minuten lesen.

    ## Fitness
    Dreimal pro Woche Sport, eine Einheit davon im Lauftreff am Dienstag.

    ## Familie
    Der Samstag bleibt frei für die Familie.
    """

    /// The canned check result: one error with a correction row (a category's description, valid against the
    /// template structure), one hint, one match and an open question.
    public static var checkResult: DocumentCheckResult {
        DocumentCheckResult(
            summary: "Das Dokument passt im Großen zu deinen Zielen. Beim Bücherziel widersprechen sich die Zahlen, beim Sport fehlt ein Messwert.",
            findings: [
                DocumentCheckResult.Finding(
                    id: 0, severity: .error, area: "Ziel 5 · Bücher", title: "Andere Zahl an Büchern",
                    detail: "Das Dokument nennt zwölf Bücher im Jahr, das Ziel in Thalia zehn.",
                    fix: "Die Beschreibung der Kategorie 5 auf zwölf Bücher ändern – die Zeile steht in der Vorschau."),
                DocumentCheckResult.Finding(
                    id: 1, severity: .hint, area: "Ziel 1 · Training", title: "Sport ohne Wochen-Messwert",
                    detail: "Das Dokument plant dreimal Sport pro Woche, Thalia zählt die Einheiten nicht.",
                    fix: "Einen Messwert „Einheiten“ pro Woche mit Ziel ≥ 3 anlegen, wenn du die Zahl verfolgen willst."),
                DocumentCheckResult.Finding(
                    id: 2, severity: .ok, area: "Ziel 10 · Familie", title: "Freier Samstag passt",
                    detail: "Der Samstag ist im Plan und im Dokument frei.", fix: ""),
            ],
            csv: checkCSV,
            questions: ["Soll das Lesen am Abend auch am Wochenende als Punkt gelten?"]
        )
    }

    /// The check's correction rows: category 5 of the template with a new description, written by the exporter.
    static var checkCSV: String {
        guard var category = Template.categories.first(where: { $0.key == "5" }) ?? Template.categories.first else { return "" }
        category.details = "Zwölf Bücher im Jahr, Hörbücher zählen; jeden Abend 20 Minuten."
        var doc = PlanCSV.Document()
        doc.categories = [category]
        return PlanCSV.export(doc).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `checkResult` as the JSON the check's schema asks for (what `ThaliaAIPrompts.parseCheck` reads).
    public static var checkJSON: String {
        let result = checkResult
        let findings: [AIJSON] = result.findings.map { finding in
            AIJSON.object([
                .init("severity", .string(finding.severity.rawValue)),
                .init("area", .string(finding.area)),
                .init("title", .string(finding.title)),
                .init("detail", .string(finding.detail)),
                .init("fix", .string(finding.fix)),
            ])
        }
        let object: AIJSON = .object([
            .init("summary", .string(result.summary)),
            .init("findings", .array(findings)),
            .init("csv", .string(result.csv)),
            .init("questions", .array(result.questions.map { AIJSON.string($0) })),
        ])
        return object.jsonString
    }

    static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }
}
