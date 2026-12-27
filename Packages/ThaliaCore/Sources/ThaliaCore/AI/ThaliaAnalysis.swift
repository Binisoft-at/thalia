import Foundation

// Kv13: „Thalia-Analyse“ – a short summary of how the last weeks went, with three hints for the next one. In: the goal
// review (`PeriodReport.markdown` without its „## Bitte“, Apple Health measures left out unless the AI Health switch is
// on) and the last closed week's report (`WeekReport.markdown`). Out: one structured answer
// (`{summary, wins, slips, trends, hints}`), read leniently. Nothing is proposed or changed: the card in Rückblick only
// shows it. Stored on this device only (one file, excluded from backups).

/// The texts, reader and rules of „Thalia-Analyse“.
public enum ThaliaAnalysis {
    /// UserDefaults: „Nach jedem Wochenabschluss automatisch“ (off by default).
    public static let autoRunKey = "ai.analysis.auto"

    /// How many hints the card shows.
    public static let hintCount = 3

    /// The analysis' system prompt. Byte-stable: no dates, no counts (they go into the question).
    public static let system: [String] = [
        "Du bist Thalia, der Planungshelfer der Tracking-App „Thalia“. Du schreibst eine kurze Auswertung der letzten Wochen aus dem Rückblick der Person (Jahresziele mit Durchschnitt und Trend, oft verpasste Punkte, Power-Hours je Bereich, Messwerte, geparkte Ideen) und dem Bericht der zuletzt abgeschlossenen Woche.",
        "summary: zwei bis drei Sätze zum Stand. wins: was gut lief. slips: was gerutscht ist. trends: wie sich Jahresziele, verpasste Punkte, Power-Hours und Messwerte über die Wochen entwickeln, mit den Zahlen aus dem Rückblick. hints: genau drei konkrete, kleine Schritte für die nächste Woche – wiederholen statt steigern, ohne unnötigen Druck. Jeder Eintrag ist ein kurzer Satz.",
        "Die Wertungen messen Verhalten, nicht Ergebnisse. Erfinde keine Werte; was „nicht mitgesendet“ ist, kennst du nicht. Du änderst nichts und schlägst keine Daten vor. Schreib auf Deutsch in der du-Form, mit richtigen Umlauten und ohne Markdown. Antworte nur mit dem JSON nach dem Schema.",
    ]

    /// The answer's JSON Schema: `{summary, wins, slips, trends, hints}`. All keys required, `additionalProperties: false`,
    /// no limits.
    public static let schema: AIJSON = ThaliaAISchema.object([
        ("summary", ThaliaAISchema.text),
        ("wins", ThaliaAISchema.array(ThaliaAISchema.text)),
        ("slips", ThaliaAISchema.array(ThaliaAISchema.text)),
        ("trends", ThaliaAISchema.array(ThaliaAISchema.text)),
        ("hints", ThaliaAISchema.array(ThaliaAISchema.text)),
    ])

    /// The goal review for the analysis: `report.markdown` without „## Bitte“ (the request is the analysis' own) and without
    /// the measures in `hiddenHealthCodes` – they are named with `WeekReport.healthNotSent` instead of their values.
    public static func reviewText(_ report: PeriodReport, period: GoalPeriod, segment: SegmentSpan? = nil,
                                  results: [GoalResultLine] = [], hiddenHealthCodes: Set<String> = []) -> String {
        var shown: PeriodReport = report
        let hidden: [PeriodReport.MeasureChange] = report.measures.filter { hiddenHealthCodes.contains($0.code) }
        shown.measures = report.measures.filter { !hiddenHealthCodes.contains($0.code) }
        var text: String = withoutRequest(shown.markdown(period: period, segment: segment, results: results))
        if !hidden.isEmpty {
            text += "\n\n## Messwerte aus Apple Health\n" + hidden.map { "- \($0.title): \(WeekReport.healthNotSent)" }.joined(separator: "\n")
        }
        return text
    }

    /// A review's Markdown without its „## Bitte“ section (up to the next heading or the end), trimmed.
    public static func withoutRequest(_ markdown: String) -> String {
        var lines: [String] = markdown.components(separatedBy: "\n")
        if let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "## Bitte" }) {
            var end = start + 1
            while end < lines.count, !lines[end].hasPrefix("#") { end += 1 }
            lines.removeSubrange(start..<end)
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The question: the review, the last closed week's report (when there is one) and the request.
    public static func question(review: String, lastWeek: WeekKey? = nil, lastWeekReport: String? = nil) -> String {
        var out: [String] = ["<rueckblick>", review.trimmingCharacters(in: .whitespacesAndNewlines), "</rueckblick>", ""]
        if let lastWeek, let report = lastWeekReport?.trimmingCharacters(in: .whitespacesAndNewlines), !report.isEmpty {
            out.append("<letzte_woche name=\"\(lastWeek.label)\">")
            out.append(report)
            out.append("</letzte_woche>")
            out.append("")
        }
        out.append("Schreib meine Thalia-Analyse: kurz, was gut lief, was gerutscht ist und wie die Trends der letzten Wochen aussehen (Jahresziele mit Durchschnitt und Trend, oft verpasste Punkte, Power-Hours, Messwerte), dazu genau \(hintCount) konkrete Hinweise für die nächste Woche. Antworte nur mit dem JSON nach dem Schema.")
        return out.joined(separator: "\n")
    }

    /// Reads the answer leniently: the JSON object (also inside a ```json block or between other text); a list may come as
    /// one string; empty lines are left out; at most `hintCount` hints. nil without an object with any of the keys, or
    /// when everything is empty.
    public static func parse(_ raw: String, createdAt: Date = Date(), week: WeekKey? = nil) -> ThaliaAnalysisResult? {
        guard let object = ThaliaAIPrompts.jsonObject(in: raw) else { return nil }
        guard !Set(object.keys).isDisjoint(with: ["summary", "wins", "slips", "trends", "hints"]) else { return nil }
        let result = ThaliaAnalysisResult(
            summary: ThaliaAIPrompts.text(object["summary"]),
            wins: list(object["wins"]), slips: list(object["slips"]), trends: list(object["trends"]),
            hints: Array(list(object["hints"]).prefix(hintCount)), createdAt: createdAt, week: week
        )
        return result.isEmpty ? nil : result
    }

    /// The strings of a list (a single string as one entry), trimmed, without empty ones and list marks.
    static func list(_ value: AIJSON?) -> [String] {
        let raw: [String]
        if let items = value?.arrayValue {
            raw = items.map { (item: AIJSON) -> String in
                if let text = item.stringValue { return text }
                return ThaliaAIPrompts.text(item["text"])
            }
        } else if let single = value?.stringValue {
            raw = single.components(separatedBy: "\n")
        } else {
            raw = []
        }
        return raw.map(unmarked).filter { !$0.isEmpty }
    }

    /// A line without a leading list mark ("- ", "• ", "1. ").
    static func unmarked(_ line: String) -> String {
        var text: String = line.trimmingCharacters(in: .whitespacesAndNewlines)
        for mark in ["- ", "* ", "• ", "– "] where text.hasPrefix(mark) {
            text = String(text.dropFirst(mark.count))
            break
        }
        if let dot = text.firstIndex(where: { $0 == "." || $0 == ")" }), !text[..<dot].isEmpty, text[..<dot].allSatisfy(\.isNumber),
           text[text.index(after: dot)...].first == " " {
            text = String(text[text.index(after: dot)...])
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// Whether closing a week starts the analysis on its own: only with „Nach jedem Wochenabschluss automatisch“ on, a key,
    /// the consent and a model – never in the demo or the practice page, never twice at once.
    public static func shouldAutoRun(enabled: Bool, hasKey: Bool, hasConsent: Bool, hasModel: Bool, isDemo: Bool,
                                     isSandbox: Bool, isRunning: Bool) -> Bool {
        enabled && hasKey && hasConsent && hasModel && !isDemo && !isSandbox && !isRunning
    }

    /// The last closed week up to `week` among `closed` (nil without one).
    public static func lastClosedWeek(_ closed: [WeekKey], upTo week: WeekKey) -> WeekKey? {
        closed.filter { $0 <= week }.max()
    }
}

/// One „Thalia-Analyse“ (`ThaliaAnalysis.parse`), as the card shows and the device keeps it.
public struct ThaliaAnalysisResult: Codable, Sendable, Hashable {
    public var summary: String
    /// What went well.
    public var wins: [String]
    /// What slipped.
    public var slips: [String]
    /// How things develop over the weeks.
    public var trends: [String]
    /// Concrete hints for next week (at most `ThaliaAnalysis.hintCount`).
    public var hints: [String]
    public var createdAt: Date
    /// The last closed week it looked at.
    public var week: WeekKey?

    public init(summary: String, wins: [String] = [], slips: [String] = [], trends: [String] = [], hints: [String] = [],
                createdAt: Date = Date(), week: WeekKey? = nil) {
        self.summary = summary
        self.wins = wins
        self.slips = slips
        self.trends = trends
        self.hints = hints
        self.createdAt = createdAt
        self.week = week
    }

    public var isEmpty: Bool {
        summary.isEmpty && wins.isEmpty && slips.isEmpty && trends.isEmpty && hints.isEmpty
    }

    /// The saved analysis (ISO 8601 dates).
    public static func decoded(from data: Data) -> ThaliaAnalysisResult? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ThaliaAnalysisResult.self, from: data)
    }

    /// The analysis as a file (ISO 8601 dates, sorted keys).
    public var encoded: Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }
}

/// The model and depth of one AI task when it differs from the ones chosen in Einstellungen → KI (Claude) – „Thalia
/// fragen“ and „Thalia-Analyse“ have a row each there. Stored as JSON in UserDefaults (`key(for:)`); nil parts: „Wie oben“.
public struct ThaliaAITaskChoice: Codable, Sendable, Hashable {
    /// nil: the model chosen above.
    public var modelID: String?
    /// nil: the depth chosen above.
    public var depth: AIPreflight.Depth?

    public init(modelID: String? = nil, depth: AIPreflight.Depth? = nil) {
        self.modelID = modelID
        self.depth = depth
    }

    /// UserDefaults key: "ai.task.chat".
    public static func key(for task: ThaliaAITask) -> String { "ai.task.\(task.rawValue)" }

    /// The stored choice; „Wie oben“ for nothing or unreadable data.
    public static func decoded(from data: Data?) -> ThaliaAITaskChoice {
        guard let data, let choice = try? JSONDecoder().decode(ThaliaAITaskChoice.self, from: data) else { return ThaliaAITaskChoice() }
        return choice
    }

    public var encoded: Data? { try? JSONEncoder().encode(self) }

    /// Both „Wie oben“.
    public var isDefault: Bool { modelID == nil && depth == nil }

    /// The model and effort of a run: the own model while the list still has it (else `selectedModelID`), the own depth's
    /// effort (else `effort`), lowered or raised to what the model supports.
    public func resolved(selectedModelID: String?, effort: AIEffort, models: [AIModelInfo]) -> (modelID: String?, effort: AIEffort) {
        let own: String? = modelID.flatMap { id in models.contains(where: { $0.id == id }) ? id : nil }
        let model: String? = own ?? selectedModelID
        let wanted: AIEffort = depth?.effort ?? effort
        guard let model, let info = models.first(where: { $0.id == model }) else { return (model, wanted) }
        return (model, AIModelAdvisor.supportedEffort(wanted, for: info))
    }
}
