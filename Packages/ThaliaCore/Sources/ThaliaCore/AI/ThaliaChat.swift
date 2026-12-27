import Foundation

// Kv13: „Thalia fragen“ – a chat about the person's goals and weeks. Every turn is one structured answer
// (`ThaliaChat.schema`: `{answer, csv, change_summary}`): the text for the chat and, when the person asked for a change,
// correction rows in Thalia's plan CSV – the same contract as the document check's csv field. The App validates the rows
// with the import preview (one repair turn at most, `repairQuestion`) and shows them as a proposal card that opens the
// existing import preview: nothing changes until the person confirms there.
//
// Thalia's state goes into the user turn as a `<thalia_stand>` block (`contextText`) – the first turn always, later
// turns only when it changed (`digest`) – so the system prompt stays byte-stable and cached. The transcript
// (`ThaliaChatTranscript`) lives on this device only: the API history (append-only) and the bubbles.

/// The texts and readers of „Thalia fragen“.
public enum ThaliaChat {
    /// The chat's system prompt. Byte-stable: no dates, no counts (the state goes into the user turn).
    public static let system: [String] = [
        "Du bist Thalia, der Planungshelfer der Tracking-App „Thalia“. Die Person fragt dich nach ihren Jahreszielen, Kategorien, Messwerten, Wochenplänen und Wertungen oder bittet dich, etwas zu ändern. Ihren Stand in Thalia bekommst du im Block <thalia_stand>: Jahresziele und Kategorien mit ids, Ergebnisse, den Plan der aktuellen Woche als CSV, die Berichte der aktuellen und der letzten Woche und die Wertungen der letzten Wochen. Ein neuer Block ersetzt den vorigen.",
        "Antworte in answer kurz, freundlich und konkret, auf Deutsch in der du-Form mit richtigen Umlauten und ohne Markdown-Tabellen. Begründe Antworten auf Fragen wie „Warum war meine Woche schwächer?“ mit den Angaben aus dem Stand: Wertungen, verpasste Punkte, Power-Hours, Messwerte. Erfinde keine Werte; was „nicht mitgesendet“ ist, kennst du nicht. Was du nicht weißt, sagst du offen.",
        "Will die Person etwas ändern oder hinzufügen – Jahresziele, Kategorien, Punkte, Messwerte, Wochenziele, Fristen, Tage –, schreibst du die Änderung als CSV in das Feld csv: erste Zeile genau \(PlanCSV.header), dann nur goal-, category-, measure-, week-, day- und item-Zeilen; vorhandene ids genau so verwenden. Eine Woche in der Datei ersetzt den ganzen Wochenplan: Wenn du week-, measure- oder item-Zeilen schreibst, dann den vollständigen Plan dieser Woche aus dem Stand, mit der Änderung. In change_summary fasst du die Änderungen in einem Satz zusammen. Ohne Änderung bleiben csv und change_summary leer. Ist unklar, was die Person will, fragst du in answer nach, statt zu raten.",
        "Du machst nur Vorschläge: Die Person prüft jede Änderung in der Vorschau von Thalia und übernimmt sie erst dort. Schreib nie, dass etwas schon geändert ist. Antworte nur mit dem JSON nach dem Schema.",
    ]

    /// The answer's JSON Schema: `{answer, csv, change_summary}` – `answer` first, so it streams first
    /// (`streamingAnswer`). All keys required, `additionalProperties: false`, no limits.
    public static let schema: AIJSON = ThaliaAISchema.object([
        ("answer", ThaliaAISchema.text),
        ("csv", ThaliaAISchema.text),
        ("change_summary", ThaliaAISchema.text),
    ])

    /// What the chat knows of Thalia (`TrackerStore.aiChatContext`).
    public struct Context: Sendable, Hashable {
        /// The document check's structure (`ThaliaAIPrompts.structureText`): goals and categories with ids, results, the plan.
        public var structure: String
        public var currentWeek: WeekKey
        /// The current week's report (`WeekReport.markdown`), nil without a plan.
        public var currentReport: String?
        /// The last planned week before it and its report.
        public var lastWeek: WeekKey?
        public var lastReport: String?
        /// The recent weeks' scores, oldest first ("KW44: Wertung 7,1 · 22 von 28 PH").
        public var scores: [String]
        /// Whether Apple Health values are in the reports (the AI Health switch).
        public var includesHealth: Bool

        public init(structure: String, currentWeek: WeekKey, currentReport: String? = nil, lastWeek: WeekKey? = nil,
                    lastReport: String? = nil, scores: [String] = [], includesHealth: Bool = false) {
            self.structure = structure
            self.currentWeek = currentWeek
            self.currentReport = currentReport
            self.lastWeek = lastWeek
            self.lastReport = lastReport
            self.scores = scores
            self.includesHealth = includesHealth
        }
    }

    /// The `<thalia_stand>` block: the structure, the current and the last week's reports, the recent scores and – without
    /// Health – a line that the values are not sent.
    public static func contextText(_ context: Context) -> String {
        var out: [String] = ["<thalia_stand>"]
        out.append(context.structure.trimmingCharacters(in: .whitespacesAndNewlines))
        out.append("")
        out.append("### Aktuelle Woche \(context.currentWeek.label) (\(context.currentWeek.rangeLabelWithYear))")
        if let report = context.currentReport?.trimmingCharacters(in: .whitespacesAndNewlines), !report.isEmpty {
            out.append(demoted(report))
        } else {
            out.append("Noch kein Plan für diese Woche.")
        }
        out.append("")
        if let last = context.lastWeek {
            out.append("### Letzte Woche \(last.label) (\(last.rangeLabelWithYear))")
            let report: String = context.lastReport?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            out.append(report.isEmpty ? "Kein Bericht." : demoted(report))
            out.append("")
        }
        out.append("### Wertungen der letzten Wochen")
        if context.scores.isEmpty {
            out.append("Noch keine.")
        } else {
            out.append(contentsOf: context.scores.map { "- \($0)" })
        }
        if !context.includesHealth {
            out.append("")
            out.append("Apple-Health-Werte sind nicht mitgesendet (\(WeekReport.healthNotSent)).")
        }
        out.append("</thalia_stand>")
        return out.joined(separator: "\n")
    }

    /// A report's headings one level lower ("# Wochenbericht" → "#### Wochenbericht"), so they sit under the block's.
    static func demoted(_ markdown: String) -> String {
        markdown.components(separatedBy: "\n").map { line in
            line.hasPrefix("#") ? "###" + line : line
        }.joined(separator: "\n")
    }

    /// The user turn: the state block (when it is sent with this turn), then the person's message.
    public static func message(_ text: String, context: String?) -> String {
        let body: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let context, !context.isEmpty else { return body }
        return context + "\n\n" + body
    }

    /// A stable fingerprint of a state block (FNV-1a, 64 bit, hex) – the same text gives the same digest on every launch,
    /// so a later turn sends the state again only when it changed.
    public static func digest(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: max(0, 16 - hex.count)) + hex
    }

    /// The one follow-up when the preview found skipped rows or warnings in the proposal: the problems (each once, at most
    /// 20), then the request for the corrected answer.
    public static func repairQuestion(problems: [String]) -> String {
        let lines: [String] = ThaliaAIPrompts.unique(problems)
        let shown: [String] = Array(lines.prefix(20))
        var out: [String] = ["Thalias Vorschau hat beim Lesen deiner CSV in csv Folgendes gefunden:"]
        out.append(contentsOf: shown.map { "- \($0)" })
        if lines.count > shown.count { out.append("- … und \(lines.count - shown.count) weitere") }
        out.append("")
        out.append("Korrigiere diese Punkte und schick die Antwort noch einmal, mit der vollständigen korrigierten CSV in csv. Antworte nur mit dem JSON nach dem Schema.")
        return out.joined(separator: "\n")
    }

    /// What a repair turn should fix in a proposal's rows (`importText`, read by the preview as `document`): the rows the
    /// preview skipped and its warnings – without the note on the number of goals (`PlanCSV.goalCountWarning`): a
    /// proposal that changes one goal has one goal row on purpose. Empty: the rows can go to the card as they are.
    public static func repairProblems(rows: String, document: PlanCSV.Document) -> [String] {
        ThaliaAIPrompts.repairProblems(answer: rows, document: document).filter { !isGoalCountWarning($0) }
    }

    /// "Die Datei hat 1 Jahresziel (bisher immer 10)." / "… (in der App bisher 4)." (`PlanCSV.goalCountWarning`).
    static func isGoalCountWarning(_ line: String) -> Bool {
        line.hasPrefix("Die Datei hat ") && (line.contains("(bisher immer ") || line.contains("(in der App bisher "))
    }

    /// Reads a chat answer leniently: the JSON object (also inside a ```json block or between other text); without one, a
    /// plain text answer (a ```csv block in it becomes the rows). nil for an empty answer or JSON without any of the keys.
    public static func parseAnswer(_ raw: String) -> ThaliaChatAnswer? {
        if let object = ThaliaAIPrompts.jsonObject(in: raw) {
            guard !Set(object.keys).isDisjoint(with: ["answer", "csv", "change_summary"]) else { return nil }
            let answer = ThaliaChatAnswer(
                answer: ThaliaAIPrompts.text(object["answer"]),
                csv: (object["csv"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                changeSummary: ThaliaAIPrompts.text(object["change_summary"])
            )
            return answer.isEmpty ? nil : answer
        }
        let trimmed: String = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let plan = ThaliaAIPrompts.extractPlan(from: trimmed)
        guard let csv = plan.csv else { return ThaliaChatAnswer(answer: trimmed) }
        return ThaliaChatAnswer(answer: outsideFences(trimmed), csv: csv)
    }

    /// The lines of a text outside its ``` fences, trimmed.
    static func outsideFences(_ text: String) -> String {
        var outside: [String] = []
        var inBlock = false
        for line in text.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inBlock.toggle()
                continue
            }
            if !inBlock { outside.append(line) }
        }
        return outside.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The text of `answer` in a JSON answer that is still streaming, unescaped as far as it has arrived ("" before it
    /// starts) – the chat shows it while the rest of the answer comes.
    public static func streamingAnswer(_ partial: String) -> String {
        guard let key = partial.range(of: "\"answer\"") else { return "" }
        let scalars: [Unicode.Scalar] = Array(partial[key.upperBound...].unicodeScalars)
        var index = 0
        while index < scalars.count, scalars[index].properties.isWhitespace { index += 1 }
        guard index < scalars.count, scalars[index] == ":" else { return "" }
        index += 1
        while index < scalars.count, scalars[index].properties.isWhitespace { index += 1 }
        guard index < scalars.count, scalars[index] == "\"" else { return "" }
        index += 1
        var out = String.UnicodeScalarView()
        var pendingHigh: UInt32?
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "\"" { break }
            guard scalar == "\\" else {
                out.append(scalar)
                index += 1
                continue
            }
            guard index + 1 < scalars.count else { break }
            let escaped = scalars[index + 1]
            switch escaped {
            case "n": out.append("\n")
            case "t": out.append("\t")
            case "r": break
            case "b", "f": break
            case "u":
                guard index + 5 < scalars.count else { return String(out) }
                let hex = String(String.UnicodeScalarView(scalars[(index + 2)...(index + 5)]))
                guard let code = UInt32(hex, radix: 16) else { return String(out) }
                index += 6
                if (0xD800...0xDBFF).contains(code) {
                    pendingHigh = code
                } else if (0xDC00...0xDFFF).contains(code), let high = pendingHigh {
                    let combined: UInt32 = 0x10000 + ((high - 0xD800) << 10) + (code - 0xDC00)
                    if let value = Unicode.Scalar(combined) { out.append(value) }
                    pendingHigh = nil
                } else if let value = Unicode.Scalar(code) {
                    out.append(value)
                    pendingHigh = nil
                }
                continue
            default: out.append(escaped)
            }
            index += 2
        }
        return String(out)
    }

    /// The example questions on an empty chat.
    public static let examples: [String] = [
        "Füg beim Ziel Gesundheit einen Messwert Schlaf hinzu",
        "Setz Laufen auf 3× pro Woche",
        "Warum war meine letzte Woche schwächer?",
    ]
}

/// One answer of „Thalia fragen“ (`ThaliaChat.parseAnswer`).
public struct ThaliaChatAnswer: Sendable, Hashable, Codable {
    /// The text for the chat.
    public var answer: String
    /// Correction rows in the plan CSV format; "" without any.
    public var csv: String
    /// One sentence about the changes ("" without any).
    public var changeSummary: String

    public init(answer: String, csv: String = "", changeSummary: String = "") {
        self.answer = answer
        self.csv = csv
        self.changeSummary = changeSummary
    }

    /// Neither text nor rows.
    public var isEmpty: Bool { answer.isEmpty && csv.isEmpty && changeSummary.isEmpty }

    /// The rows for the import preview (`PlanHandoff.text`): as the document check's (`DocumentCheckResult.importText`) –
    /// the CSV out of a fence, with `PlanCSV.header` in front when its first line has no `type` column; nil without rows.
    public var importText: String? {
        DocumentCheckResult(summary: "", csv: csv).importText
    }

    /// What the chat shows: the answer, else the summary of the changes.
    public var shownText: String {
        answer.isEmpty ? changeSummary : answer
    }
}

/// The chat on this device: the bubbles and the API history. Saved as one file in Application Support (excluded from
/// backups, never synced, never exported); „Neuer Chat“ deletes it.
public struct ThaliaChatTranscript: Codable, Sendable, Hashable {
    /// A proposal under an answer: the rows the preview read without problems (or with the ones left after the repair).
    public struct Proposal: Codable, Sendable, Hashable {
        /// The rows for the import preview, with the header.
        public var csv: String
        /// One sentence about the changes.
        public var summary: String
        /// What the preview would create, change or remove (`ImportPreview.changeCount`).
        public var changeCount: Int
        /// The preview's headline ("KW45 2026 …: 180 Punkte in 18 Kategorien").
        public var headline: String
        /// What the preview still found after the repair turn.
        public var openProblems: [String]

        public init(csv: String, summary: String = "", changeCount: Int, headline: String = "", openProblems: [String] = []) {
            self.csv = csv
            self.summary = summary
            self.changeCount = changeCount
            self.headline = headline
            self.openProblems = openProblems
        }

        /// "Vorschlag · 3 Änderungen"
        public var title: String {
            "Vorschlag · " + Format.count(changeCount, "Änderung", "Änderungen")
        }
    }

    /// One bubble.
    public struct Entry: Codable, Sendable, Hashable, Identifiable {
        public enum Role: String, Codable, Sendable {
            case person, thalia
        }

        public var id: Int
        public var role: Role
        public var text: String
        public var date: Date
        public var proposal: Proposal?

        public init(id: Int, role: Role, text: String, date: Date, proposal: Proposal? = nil) {
            self.id = id
            self.role = role
            self.text = text
            self.date = date
            self.proposal = proposal
        }
    }

    /// The file format; a newer file than this app understands is read as empty.
    public static let currentVersion = 1
    /// From this many characters of history on, the chat suggests „Neuer Chat“ (it gets slower with every turn).
    public static let longCharacters = 400_000

    public var version: Int
    public var entries: [Entry]
    /// The API history, append-only (`AIConversation.history` after each turn).
    public var messages: [AIMessage]
    /// The digest of the last state block that went out (`ThaliaChat.digest`); nil: send it with the next turn.
    public var contextDigest: String?

    public init(entries: [Entry] = [], messages: [AIMessage] = [], contextDigest: String? = nil) {
        version = Self.currentVersion
        self.entries = entries
        self.messages = messages
        self.contextDigest = contextDigest
    }

    public var isEmpty: Bool { entries.isEmpty && messages.isEmpty }

    /// Adds a bubble and returns its id.
    @discardableResult
    public mutating func add(_ role: Entry.Role, _ text: String, proposal: Proposal? = nil, date: Date = Date()) -> Int {
        let id: Int = (entries.map(\.id).max() ?? -1) + 1
        entries.append(Entry(id: id, role: role, text: text, date: date, proposal: proposal))
        return id
    }

    /// Takes a bubble back (a message whose turn sent nothing).
    public mutating func remove(id: Int) {
        entries.removeAll { $0.id == id }
    }

    /// The characters of the history's content (what every new turn sends again).
    public var historyCharacters: Int {
        messages.reduce(0) { total, message in total + message.content.reduce(0) { $0 + $1.jsonString.count } }
    }

    /// The chat got long: „Neuer Chat“ answers faster.
    public var isLong: Bool { historyCharacters >= Self.longCharacters }

    /// The saved transcript, nil for a file of a newer version.
    public static func decoded(from data: Data) -> ThaliaChatTranscript? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let transcript = try? decoder.decode(ThaliaChatTranscript.self, from: data),
              transcript.version <= currentVersion else { return nil }
        return transcript
    }

    /// The transcript as a file (ISO 8601 dates, sorted keys – as `SnapshotFile` writes).
    public var encoded: Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }
}

public extension ImportPreview {
    /// How many things the import would create, change or remove: goals, categories, weeks, days, items, measures and the
    /// other records, the items and measures a replaced week drops, removed records and period rules. 0: nothing changes.
    var changeCount: Int {
        let counted: Int = counts.reduce(0) { total, line in total + line.1 + line.2 }
        let rules: Int = periodRules.created.count + periodRules.changed.count + periodRules.deleted.count
        return counted + removedItems.count + removedMeasures.count + removedRecords.count + rules
    }
}
