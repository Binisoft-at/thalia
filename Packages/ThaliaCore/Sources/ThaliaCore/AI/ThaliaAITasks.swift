import Foundation

// Kv12: the AI tasks Thalia runs with the person's own key.
//
// - The week plan: the planning prompt (`PlanPrompt.text`, sections A–F) goes in, a plan CSV comes out – through the
//   existing import preview, diff and apply, like a pasted answer. Apple Health values stay out unless the setting
//   says otherwise (`WeekReportInput.withoutHealth`).
// - The document check: a goals document, a CSV or any notes against Thalia's structure (goals, categories,
//   measures, results, the current week's plan) – findings and correction rows as JSON (`checkSchema`).
// - The model advice (`AIModelAdvisor`, ModelAdvisor.swift): which model and depth for a task.
// - Kv12 wave 2, the onboarding: goals and routines in the person's own words go in, a draft for "Thalia einrichten"
//   comes out as JSON (`onboardingSchema`, OnboardingAI.swift) – edited in the onboarding's screens before anything is made.
// - Kv13, „Thalia fragen“ (ThaliaChat.swift): a chat whose change requests come back as plan CSV rows for the preview;
//   „Thalia-Analyse“ (ThaliaAnalysis.swift): a short summary of the last weeks with three hints.
//
// Everything here is plain text and JSON: the App sends it with `AIConversation` and shows the answer. The AI only
// proposes – nothing changes until the person confirms in the preview. No model is named anywhere: the models come
// from the Models API at runtime.

/// One AI task of Thalia.
public enum ThaliaAITask: String, CaseIterable, Codable, Sendable, Identifiable {
    /// "Woche mit Thalia planen": the plan CSV for a week.
    case weekPlan
    /// "Ziele prüfen lassen": a document against Thalia's goals and plan.
    case documentCheck
    /// The pre-analysis: which model and depth suit a task.
    case modelAdvice
    /// Kv12 wave 2, "In eigenen Worten beschreiben (mit Claude)": a draft for "Thalia einrichten" from the person's text.
    case onboarding
    /// Kv13, „Thalia fragen“: a chat about goals and weeks; changes come as plan CSV rows for the import preview
    /// (`ThaliaChat`).
    case chat
    /// Kv13, „Thalia-Analyse“: a short summary of the last weeks with three hints (`ThaliaAnalysis`).
    case analysis

    /// The tasks of the planning loop, in this order – the onboarding runs once at the set-up and is not one of them (the
    /// list stays what Einstellungen, the demo and the tests go through). Kv13: the chat and the analysis have their own
    /// rows in Einstellungen (`ThaliaAITaskChoice`) and are not in this list either.
    public static let allCases: [ThaliaAITask] = [.weekPlan, .documentCheck, .modelAdvice]

    /// Kv13: the tasks with their own model and depth in Einstellungen → KI (Claude).
    public static let ownChoiceTasks: [ThaliaAITask] = [.chat, .analysis]

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .weekPlan: "Wochenplan"
        case .documentCheck: "Dokument prüfen"
        case .modelAdvice: "Modellempfehlung"
        case .onboarding: "Einrichtung"
        case .chat: "Thalia fragen"
        case .analysis: "Thalia-Analyse"
        }
    }

    /// The fixed system prompt. Byte-stable: no dates, no counts (they go into the question).
    public var system: [String] {
        switch self {
        case .weekPlan: ThaliaAIPrompts.weekPlanSystem
        case .documentCheck: ThaliaAIPrompts.checkSystem
        case .modelAdvice: AIModelAdvisor.adviceSystem
        case .onboarding: ThaliaAIPrompts.onboardingSystem
        case .chat: ThaliaChat.system
        case .analysis: ThaliaAnalysis.system
        }
    }

    /// The JSON Schema of the answer (`AIConversationSettings.outputFormat`); nil: free text (the week plan's CSV).
    public var outputFormat: AIJSON? {
        switch self {
        case .weekPlan: nil
        case .documentCheck: ThaliaAIPrompts.checkSchema
        case .modelAdvice: AIModelAdvisor.adviceSchema
        case .onboarding: ThaliaAIPrompts.onboardingSchema
        case .chat: ThaliaChat.schema
        case .analysis: ThaliaAnalysis.schema
        }
    }

    /// The output budget: the model's own limit (at most 64 000) for the plan, the check and the chat (a proposal can
    /// carry a whole week's plan), the kit's chat budget when the limit is unknown; 8 000 for the advice; at most 32 000
    /// for the analysis (a short JSON after thinking).
    public func maxTokens(for model: AIModelInfo?) -> Int {
        if self == .modelAdvice { return 8_000 }
        guard let limit = model?.maxOutputTokens, limit > 0 else { return AIAPI.chatMaxTokens }
        if self == .analysis { return min(limit, 32_000) }
        return min(limit, 64_000)
    }

    /// The conversation settings for one run: this task's system prompt and answer format, the chosen model and
    /// effort, fitted to what the model supports (`adapted(to:)`).
    public func settings(model: String, effort: AIEffort?, info: AIModelInfo? = nil) -> AIConversationSettings {
        let settings = AIConversationSettings(model: model, system: system, maxTokens: maxTokens(for: info), effort: effort,
                                              outputFormat: outputFormat)
        return settings.adapted(to: info)
    }
}

/// The texts of the AI tasks: system prompts, questions, answer schemas and readers.
public enum ThaliaAIPrompts {
    /// UserDefaults: whether the AI path sends Apple Health values (off by default).
    public static let includeHealthKey = "ai.includeHealth"

    // MARK: Week plan

    /// The week plan's system prompt.
    public static let weekPlanSystem: [String] = [
        "Du bist Thalia, der Planungshelfer der Tracking-App „Thalia“. Du erstellst den Wochenplan im CSV-Format aus Abschnitt A des Prompts: genau ein ```csv-Block mit der vorgegebenen Kopfzeile, danach höchstens fünf Zeilen Annahmen.",
        "Halte dich an den Vorrang aus Abschnitt A: die Angaben in F vor der Planbasis in B vor dem Ausgangsplan in D. Übernimm den Ausgangsplan vollständig mit seinen ids und Verknüpfungen und ändere nur, was F verlangt. Routinen, Grenzen und Tracking-Regeln bleiben. Werte mit „(wie KWnn)“ sind übernommene Vorgaben. „Offen“ heißt noch nicht geplant, nicht „0“: schreib „fehlt: …“ in die week-Zeile. „0“ heißt bewusst nichts: weglassen. Erfinde keine Werte und keine neuen Ziele.",
        "Du machst nur Vorschläge: Die Person prüft den Plan in der Vorschau von Thalia, bevor etwas gespeichert wird. Schreib auf Deutsch mit richtigen Umlauten.",
    ]

    /// The last line of the week question and of a repair question.
    public static let weekAnswerRule = "Antworte mit genau einem ```csv-Block nach Abschnitt A, danach höchstens 5 Zeilen Annahmen."

    /// The week plan's question: the whole planning prompt (with section F) and the answer rule.
    public static func weekQuestion(prompt: String) -> String {
        prompt.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + weekAnswerRule
    }

    /// The one follow-up when the preview found skipped rows or warnings (`repairProblems`): the problems as a list
    /// (each once, at most 20), then the request for the whole plan again.
    public static func repairQuestion(problems: [String]) -> String {
        let lines = unique(problems)
        let shown = Array(lines.prefix(20))
        var out = ["Thalias Vorschau hat beim Lesen deines Plans Folgendes gefunden:"]
        out.append(contentsOf: shown.map { "- \($0)" })
        if lines.count > shown.count { out.append("- … und \(lines.count - shown.count) weitere") }
        out.append("")
        out.append("Korrigiere diese Punkte und schick den vollständigen Wochenplan noch einmal, ohne etwas anderes zu ändern. " + weekAnswerRule)
        return out.joined(separator: "\n")
    }

    /// The problem when an answer has no CSV block with the header.
    public static let noCSVProblem = "Die Antwort hat keinen ```csv-Block mit der Kopfzeile aus Abschnitt A."

    /// What a repair turn should fix in `answer`, read by the preview as `document` (`ImportPreview.document`): no
    /// CSV at all, the rows it skipped, its warnings, and – with `target` – a missing week row or rows for another
    /// week (the import replaces every week a file plans). Empty: the answer can go to the preview as it is.
    public static func repairProblems(answer: String, document: PlanCSV.Document, target: WeekKey? = nil) -> [String] {
        guard extractPlan(from: answer).csv != nil else { return [noCSVProblem] }
        var problems = document.skipped + document.warnings
        if let target {
            if !document.weeks.contains(where: { $0.week == target }) {
                problems.append("Die week-Zeile für \(target.string) fehlt.")
            }
            let others = document.referencedWeeks.subtracting([target]).sorted()
            if !others.isEmpty {
                problems.append("Der Plan enthält Zeilen für \(others.map(\.label).joined(separator: ", ")) – bitte nur \(target.label) planen.")
            }
        }
        return unique(problems)
    }

    /// The plan in an answer: the first ```csv block with a header (`PlanCSV.extractCSV`), or a bare CSV that starts
    /// with the header; nil without one. `notes`: the lines outside the block (the assumptions), without list marks
    /// and short label lines ("Annahmen:"), at most 10.
    public static func extractPlan(from answer: String) -> (csv: String?, notes: [String]) {
        let text = answer.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = text.components(separatedBy: "\n")
        if text.contains("```") {
            var outside: [String] = []
            var inBlock = false
            for line in lines {
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    inBlock.toggle()
                    continue
                }
                if !inBlock { outside.append(line) }
            }
            guard PlanCSV.csvBlockCount(in: text) > 0 else { return (nil, noteLines(outside)) }
            let csv = PlanCSV.extractCSV(from: text).trimmingCharacters(in: .whitespacesAndNewlines)
            return (csv.isEmpty ? nil : csv, noteLines(outside))
        }
        guard let start = lines.firstIndex(where: isHeaderLine) else { return (nil, noteLines(lines)) }
        var end = start
        while end + 1 < lines.count, !lines[end + 1].trimmingCharacters(in: .whitespaces).isEmpty { end += 1 }
        let csv = lines[start...end].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let rest: [String] = Array(lines[..<start]) + Array(lines[(end + 1)...])
        return (csv, noteLines(rest))
    }

    /// A line with a `type` (or `typ`) column and at least two more – a CSV header.
    static func isHeaderLine(_ line: String) -> Bool {
        let cells = line.lowercased().split(whereSeparator: { ",;\t|".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }
        return cells.count >= 3 && (cells.contains("type") || cells.contains("typ"))
    }

    /// The assumption lines of an answer: trimmed, without list marks, bold marks, headings and short label lines.
    static func noteLines(_ lines: [String]) -> [String] {
        var notes: [String] = []
        for raw in lines {
            var line = raw.trimmingCharacters(in: .whitespaces)
            while line.hasPrefix("#") { line.removeFirst() }
            line = line.trimmingCharacters(in: .whitespaces)
            for mark in ["- ", "* ", "• ", "– "] where line.hasPrefix(mark) {
                line = String(line.dropFirst(mark.count))
                break
            }
            if let dot = line.firstIndex(where: { $0 == "." || $0 == ")" }), line[..<dot].allSatisfy(\.isNumber), !line[..<dot].isEmpty,
               line[line.index(after: dot)...].first == " " {
                line = String(line[line.index(after: dot)...])
            }
            line = line.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasSuffix(":"), line.split(separator: " ").count <= 4 { continue }
            notes.append(line)
        }
        return Array(notes.prefix(10))
    }

    // MARK: Document check

    /// The document check's system prompt.
    public static let checkSystem: [String] = [
        "Du bist Thalia, der Planungshelfer der Tracking-App „Thalia“. Du prüfst ein Dokument der Person – Ziele, Planbasis, eine CSV-Datei oder Notizen – gegen ihre Struktur in Thalia: Jahresziele, Kategorien mit ids, Messwerte, Ergebnisse und den Plan der aktuellen Woche.",
        "Finde Widersprüche, Lücken, doppelte oder veraltete Angaben und Dinge, die in Thalia fehlen oder anders heißen. Jede Feststellung bekommt eine Schwere: „fehler“ (passt nicht zusammen oder widerspricht sich), „hinweis“ (unklar oder besser machbar), „ok“ (stimmt überein – nur die wichtigsten). Zu jeder Feststellung gehört eine konkrete Korrektur.",
        "Korrekturen, die Thalia übernehmen kann, schreibst du zusätzlich als CSV in das Feld csv: erste Zeile genau \(PlanCSV.header), dann nur goal-, category-, measure-, week-, day- und item-Zeilen; vorhandene ids genau so verwenden. Eine Woche in der Datei ersetzt den ganzen Wochenplan: Wenn du week-, measure- oder item-Zeilen schreibst, dann den vollständigen Plan dieser Woche. Ohne nötige Änderung bleibt csv leer. Was du nicht entscheiden kannst, stellst du als Frage in questions.",
        "Du machst nur Vorschläge: Die Person prüft jede Änderung in der Vorschau von Thalia, bevor etwas gespeichert wird. Antworte nur mit dem JSON nach dem Schema, auf Deutsch, in der du-Form.",
    ]

    /// The document check's question: Thalia's structure (`structureText`), the document, then the request.
    public static func checkQuestion(structure: String, document: String, documentName: String) -> String {
        let cleaned = documentName.components(separatedBy: .newlines).joined(separator: " ")
            .replacingOccurrences(of: "\"", with: "'").replacingOccurrences(of: "<", with: "").replacingOccurrences(of: ">", with: "")
            .trimmingCharacters(in: .whitespaces)
        let name = cleaned.isEmpty ? "Dokument" : cleaned
        let body = document.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "</dokument>", with: "</ dokument>")
        return [
            "<thalia_struktur>",
            structure.trimmingCharacters(in: .whitespacesAndNewlines),
            "</thalia_struktur>",
            "",
            "<dokument name=\"\(name)\">",
            body,
            "</dokument>",
            "",
            "Prüfe das Dokument „\(name)“ gegen meine Struktur in Thalia: Was widerspricht sich, was fehlt in Thalia oder im Dokument, was ist doppelt, veraltet oder unklar? Nenne zu jeder Feststellung eine konkrete Korrektur. Schreib die Korrekturen, die Thalia übernehmen kann, als CSV in csv (sonst leer) und offene Fragen in questions. Antworte nur mit dem JSON nach dem Schema.",
        ].joined(separator: "\n")
    }

    /// The answer's JSON Schema: `{summary, findings: [{severity, area, title, detail, fix}], csv, questions}`. Every
    /// object has `additionalProperties: false` and all keys required; no numeric or length limits.
    public static let checkSchema: AIJSON = ThaliaAISchema.object([
        ("summary", ThaliaAISchema.text),
        ("findings", ThaliaAISchema.array(ThaliaAISchema.object([
            ("severity", ThaliaAISchema.oneOf(DocumentCheckResult.Severity.allCases.map(\.rawValue))),
            ("area", ThaliaAISchema.text),
            ("title", ThaliaAISchema.text),
            ("detail", ThaliaAISchema.text),
            ("fix", ThaliaAISchema.text),
        ]))),
        ("csv", ThaliaAISchema.text),
        ("questions", ThaliaAISchema.array(ThaliaAISchema.text)),
    ])

    /// Reads the check's answer leniently: a JSON object (also inside a ```json block or between other text);
    /// missing keys stay empty, an unknown severity reads as "hinweis", findings without title and detail are left
    /// out. nil when there is no object with any of the four keys.
    public static func parseCheck(_ json: String) -> DocumentCheckResult? {
        guard let object = jsonObject(in: json) else { return nil }
        let keys = Set(object.keys)
        guard !keys.isDisjoint(with: ["summary", "findings", "csv", "questions"]) else { return nil }
        var findings: [DocumentCheckResult.Finding] = []
        for entry in object["findings"]?.arrayValue ?? [] {
            guard entry.isObject else { continue }
            let title = text(entry["title"])
            let detail = text(entry["detail"])
            guard !title.isEmpty || !detail.isEmpty else { continue }
            findings.append(DocumentCheckResult.Finding(
                id: findings.count, severity: DocumentCheckResult.Severity(token: text(entry["severity"])),
                area: text(entry["area"]), title: title.isEmpty ? detail : title, detail: title.isEmpty ? "" : detail,
                fix: text(entry["fix"])
            ))
        }
        let questions: [String] = (object["questions"]?.arrayValue ?? []).map { text($0) }.filter { !$0.isEmpty }
        return DocumentCheckResult(summary: text(object["summary"]), findings: findings,
                                   csv: (object["csv"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                   questions: questions)
    }

    /// Thalia's structure for the check, with the existing formats only: the goals and categories as plan CSV
    /// (ids), the goals' results (`GoalResultLine.block`, without Health values when the lines hide them) and the
    /// plan of `planWeek` as plan CSV (week, days, measures with their sources, items).
    public static func structureText(goals: [GoalRecord], categories: [CategoryRecord], results: [GoalResultLine] = [],
                                     plan: PlanCSV.Document? = nil, planWeek: WeekKey? = nil) -> String {
        var out: [String] = []
        out.append("### Jahresziele und Kategorien (ids genau so verwenden)")
        if goals.isEmpty && categories.isEmpty {
            out.append("Noch keine Jahresziele in Thalia.")
        } else {
            var doc = PlanCSV.Document()
            doc.goals = goals.sortedByNumber()
            doc.categories = categories.sortedByKey()
            out.append("```csv")
            out.append(PlanCSV.export(doc).trimmingCharacters(in: .whitespacesAndNewlines))
            out.append("```")
        }
        out.append("")
        let block = GoalResultLine.block(results)
        if !block.isEmpty {
            out.append(contentsOf: block.map { $0.hasPrefix("## ") ? "#" + $0 : $0 })
        }
        let planDoc: PlanCSV.Document? = planWeek.flatMap { week in plan?.planOnly(week: week) }
        if let planWeek, let planDoc, !(planDoc.items.isEmpty && planDoc.measures.isEmpty) {
            out.append("### Plan von \(planWeek.label) (Messwerte mit Quelle und Punkte; ids genau so verwenden)")
            out.append("```csv")
            out.append(PlanCSV.export(planDoc).trimmingCharacters(in: .whitespacesAndNewlines))
            out.append("```")
        } else {
            out.append("### Plan der aktuellen Woche")
            out.append("Noch kein Wochenplan in Thalia.")
        }
        return out.joined(separator: "\n") + "\n"
    }

    // MARK: Helpers

    /// The JSON object in an answer: the whole text, a ```json block, or the text from the first "{" to the last "}".
    static func jsonObject(in text: String) -> AIJSON? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = try? AIJSON.parse(trimmed), value.isObject { return value }
        guard let open = trimmed.firstIndex(of: "{"), let close = trimmed.lastIndex(of: "}"), open < close else { return nil }
        guard let value = try? AIJSON.parse(String(trimmed[open...close])), value.isObject else { return nil }
        return value
    }

    /// A string value trimmed; "" for anything else.
    static func text(_ value: AIJSON?) -> String {
        (value?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Trimmed, non-empty, each once, in order.
    static func unique(_ lines: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !seen.contains(trimmed) else { continue }
            seen.insert(trimmed)
            result.append(trimmed)
        }
        return result
    }
}

/// The document check's answer (`ThaliaAIPrompts.parseCheck`).
public struct DocumentCheckResult: Sendable, Hashable, Codable {
    public enum Severity: String, CaseIterable, Codable, Sendable, Identifiable {
        case error = "fehler"
        case hint = "hinweis"
        case ok

        public var id: String { rawValue }

        /// The group's heading.
        public var title: String {
            switch self {
            case .error: "Fehler"
            case .hint: "Hinweise"
            case .ok: "Passt"
            }
        }

        /// SF Symbol of the group.
        public var symbol: String {
            switch self {
            case .error: "xmark.octagon"
            case .hint: "exclamationmark.triangle"
            case .ok: "checkmark.circle"
            }
        }

        /// "fehler", "hinweis", "ok" (also English words); anything else reads as a hint.
        public init(token: String) {
            switch token.trimmingCharacters(in: .whitespaces).lowercased() {
            case "fehler", "error", "problem", "widerspruch": self = .error
            case "ok", "passt", "in ordnung", "stimmt": self = .ok
            default: self = .hint
            }
        }
    }

    public struct Finding: Sendable, Hashable, Codable, Identifiable {
        /// Position in the answer.
        public var id: Int
        public var severity: Severity
        /// Where: "Ziel 2 · Lesen", "Messwert seiten", "Plan KW3".
        public var area: String
        public var title: String
        public var detail: String
        /// The concrete correction ("" when nothing is to do).
        public var fix: String

        public init(id: Int = 0, severity: Severity, area: String = "", title: String, detail: String = "", fix: String = "") {
            self.id = id
            self.severity = severity
            self.area = area
            self.title = title
            self.detail = detail
            self.fix = fix
        }
    }

    public var summary: String
    public var findings: [Finding]
    /// Correction rows in the plan CSV format; "" without any.
    public var csv: String
    /// What the AI couldn't decide.
    public var questions: [String]

    public init(summary: String, findings: [Finding] = [], csv: String = "", questions: [String] = []) {
        self.summary = summary
        self.findings = findings
        self.csv = csv
        self.questions = questions
    }

    /// The findings of one severity, in the answer's order.
    public func findings(_ severity: Severity) -> [Finding] { findings.filter { $0.severity == severity } }

    /// The severities with findings: Fehler, then Hinweise, then Passt.
    public var severities: [Severity] { Severity.allCases.filter { severity in findings.contains { $0.severity == severity } } }

    /// Whether there are correction rows ("Änderungen in der Vorschau öffnen").
    public var hasChanges: Bool { importText != nil }

    /// The correction rows for the import preview (`PlanHandoff.text`): the CSV out of a fence if the answer put one
    /// in, with `PlanCSV.header` in front when the first line has no `type` column; nil without rows.
    public var importText: String? {
        let raw = PlanCSV.extractCSV(from: csv).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let first = raw.components(separatedBy: .newlines).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        return ThaliaAIPrompts.isHeaderLine(first) ? raw : PlanCSV.header + "\n" + raw
    }
}

/// JSON Schema pieces for structured answers: objects with every key required and `additionalProperties: false`
/// (what structured output demands), members in the given order.
enum ThaliaAISchema {
    static let text: AIJSON = .object([.init("type", "string")])

    static func oneOf(_ values: [String]) -> AIJSON {
        .object([.init("type", "string"), .init("enum", .array(values.map { AIJSON.string($0) }))])
    }

    static func array(_ items: AIJSON) -> AIJSON {
        .object([.init("type", "array"), .init("items", items)])
    }

    static func object(_ properties: [(String, AIJSON)]) -> AIJSON {
        .object([
            .init("type", "object"),
            .init("properties", .object(properties.map { AIJSON.Member($0.0, $0.1) })),
            .init("required", .array(properties.map { AIJSON.string($0.0) })),
            .init("additionalProperties", false),
        ])
    }
}
