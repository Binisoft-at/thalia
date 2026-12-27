import Foundation

// Kv12: "Notiz einfügen" – a weekly note pasted from another app, read into the planning inputs (WeekPlanning.swift).
// The note's usual shape: numbered parts – last week's summary or the planning prompt (left out), a recap of free
// sentences and questions, a close person's feedback (questions with "(1–10)", a score on its own line, "-2: reason"
// lines, "Ja"/"Nein"), and the coming week: a rules preamble ("Details:" bullets, fixed text – left out), "Woche: 12",
// lists ("Besonderheiten:", "Wichtigste Prioritäten:", "Offene Zusagen:"), then one numbered block per category with
// "* Label: value" bullets, nested bullets allowed. Reading is tolerant: headings in capitals or not, "1." / "2" /
// "## …" / "**…**", bullets "*", "-", "•", German or English part names. Nothing is saved here: `Result.records(…)`
// turns the result into records the app shows in a preview and saves on "Übernehmen".

public enum WeekNoteImport {
    /// A question of the recap or the feedback with its answer.
    public struct Question: Equatable, Sendable {
        /// The question as written, without numbering and without "(1–10)".
        public var text: String
        /// The kind the answer suggests (a new question gets it).
        public var kind: PlanSurvey.QuestionKind
        /// The answer read for `kind`.
        public var answer: PlanSurveyAnswers.Answer
        /// The answer's lines as written – read again for the kind of a stored question.
        public var answerLines: [String]
        /// The question said "(1–10)".
        public var isScale: Bool

        public init(text: String, kind: PlanSurvey.QuestionKind, answer: PlanSurveyAnswers.Answer, answerLines: [String] = [],
                    isScale: Bool = false) {
            self.text = text
            self.kind = kind
            self.answer = answer
            self.answerLines = answerLines
            self.isScale = isScale
        }
    }

    /// A "Label: value" line of the coming week.
    public struct Field: Equatable, Sendable {
        /// "Cardio", nested ones as "Termine › Dienstag".
        public var label: String
        /// The kind the value suggests (a new field gets it).
        public var kind: PlanFormSection.FieldKind
        /// For a number: "×", "Seiten", "€".
        public var unit: String?
        /// `value`, "offen" ("Offen"), "null" ("0", "keine"); nil when nothing is written.
        public var state: PlanFormAnswers.State?
        /// The value: the number alone for a number, one entry per line for a list, "ja"/"nein".
        public var value: String
        /// The value as written ("30 €").
        public var text: String

        public init(label: String, kind: PlanFormSection.FieldKind = .text, unit: String? = nil, state: PlanFormAnswers.State?,
                    value: String = "", text: String = "") {
            self.label = label
            self.kind = kind
            self.unit = unit
            self.state = state
            self.value = value
            self.text = text
        }

        /// The entry for a stored field of `kind` with `unit`: the number alone when the units agree, else as written.
        public func entry(kind target: PlanFormSection.FieldKind = .text, unit targetUnit: String? = nil) -> PlanFormAnswers.FieldValue? {
            guard let state else { return nil }
            switch state {
            case .open: return .open
            case .nothing: return .nothing
            case .value:
                switch target {
                case .number:
                    let same = WeekPlanningText.fold(unit ?? "") == WeekPlanningText.fold(targetUnit ?? "")
                    return .value(kind == .number && same ? value : text)
                case .yesNo: return .value(kind == .yesNo ? value : text)
                case .list: return .value(value)
                case .text: return .value(kind == .list ? value : text)
                // Kv13: a pasted note never replaces the work budget (it is edited in its own form).
                case .budget: return nil
                }
            }
        }
    }

    /// A category block of the coming week.
    public struct Section: Equatable, Sendable {
        public var title: String
        /// The annual goal with the most similar title; nil when none is close.
        public var goalKey: String?
        public var fields: [Field]
        /// Lines without "Label:" (and "Notiz: …").
        public var note: String

        public init(title: String, goalKey: String? = nil, fields: [Field] = [], note: String = "") {
            self.title = title
            self.goalKey = goalKey
            self.fields = fields
            self.note = note
        }
    }

    /// What a note says.
    public struct Result: Equatable, Sendable {
        /// The recap's free sentences.
        public var recapText = ""
        /// Questions with answers inside the recap.
        public var recapQuestions: [Question] = []
        /// The feedback's questions with their answers.
        public var feedback: [Question] = []
        /// "Partner:in" – from "Feedback (Partner:in)", "Feedback von …" or a "Von: …" line.
        public var respondent: String?
        /// "Woche: 12" – the planned week's number.
        public var weekNumber: Int?
        /// "Besonderheiten" – nil when the note doesn't say, empty for "keine".
        public var specials: [String]?
        /// "Wichtigste Prioritäten".
        public var priorities: [String]?
        /// "Offene Zusagen".
        public var commitments: [String]?
        /// Other "Label: value" lines above the categories.
        public var headerFields: [Field] = []
        /// Other lines above the categories.
        public var headerNote = ""
        /// The category blocks.
        public var sections: [Section] = []
        /// Lines that fit nowhere (shown in the preview as "Nicht gelesen").
        public var unread: [String] = []

        public init() {}

        /// Nothing was read.
        public var isEmpty: Bool {
            recapText.isEmpty && recapQuestions.isEmpty && feedback.isEmpty && weekNumber == nil && specials == nil && priorities == nil
                && commitments == nil && headerFields.isEmpty && headerNote.isEmpty && sections.isEmpty
        }

        /// The week numbered `weekNumber` closest to `reference` (this year, the one before or after); nil without one.
        public func week(near reference: WeekKey) -> WeekKey? {
            guard let number = weekNumber else { return nil }
            let candidates = (reference.year - 1...reference.year + 1).compactMap { year -> WeekKey? in
                number >= 1 && number <= WeekKey.weeksIn(year: year) ? WeekKey(year: year, week: number) : nil
            }
            return candidates.min { abs($0.monday.ordinal - reference.monday.ordinal) < abs($1.monday.ordinal - reference.monday.ordinal) }
        }

        /// One line per part for the preview: "Mein Rückblick: Freitext · 2 Antworten", "Rückmeldung: 5 Antworten",
        /// "Kommende Woche KW12: 4 Abschnitte · 15 Angaben", "Nicht gelesen: 2 Zeilen".
        public var summaryLines: [String] {
            var out: [String] = []
            let recapAnswers = recapQuestions.filter { !$0.answer.isEmpty }.count
            let recapParts = [recapText.isEmpty ? nil : "Freitext", recapAnswers > 0 ? Format.count(recapAnswers, "Antwort", "Antworten") : nil]
                .compactMap { $0 }
            if !recapParts.isEmpty { out.append("Mein Rückblick: " + recapParts.joined(separator: " · ")) }
            let feedbackAnswers = feedback.filter { !$0.answer.isEmpty }.count
            if !feedback.isEmpty {
                let who = respondent.map { " (\($0))" } ?? ""
                out.append("Rückmeldung\(who): " + Format.count(feedbackAnswers, "Antwort", "Antworten"))
            }
            let headerCount = [specials, priorities, commitments].compactMap { $0 }.count + headerFields.count
            let fieldCount = sections.reduce(headerCount) { $0 + $1.fields.count }
            if weekNumber != nil || headerCount > 0 || !sections.isEmpty || !headerNote.isEmpty {
                let title = weekNumber.map { "Kommende Woche KW\($0)" } ?? "Kommende Woche"
                out.append("\(title): " + [Format.count(sections.count, "Abschnitt", "Abschnitte"), Format.count(fieldCount, "Angabe", "Angaben")]
                    .joined(separator: " · "))
            }
            if !unread.isEmpty { out.append("Nicht gelesen: " + Format.count(unread.count, "Zeile", "Zeilen")) }
            return out
        }
    }

    // MARK: Reading

    /// Reads a pasted weekly note; `goals` give each category block its annual goal (by title).
    public static func parse(_ text: String, goals: [GoalRecord]) -> Result {
        let lines = withoutPrompt(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")).map(tokenize)
        var parts: [(part: Part, heading: NoteLine?, lines: [NoteLine])] = []
        var current = Part.preamble
        var currentHeading: NoteLine?
        var buffer: [NoteLine] = []
        var sawHeading = false
        for line in lines {
            if let part = partKind(line), part != current, switches(to: part, at: line, from: current, heading: currentHeading) {
                parts.append((current, currentHeading, buffer))
                current = part
                currentHeading = line
                buffer = []
                sawHeading = true
                continue
            }
            buffer.append(line)
        }
        parts.append((current, currentHeading, buffer))

        var result = Result()
        if !sawHeading {
            // No part names: a questionnaire on its own, or (usually) the coming week on its own.
            let all = parts.flatMap(\.lines)
            let questions = all.filter { question(in: $0, inline: true) != nil }.count
            let labels = all.filter { !$0.isBlank && splitLabel($0.labelText).map { !$0.value.isEmpty } == true }.count
            if questions >= 2, questions > labels {
                readFeedback(all, heading: nil, into: &result)
            } else {
                readComing(all, heading: nil, goals: goals, into: &result)
            }
            return result
        }
        var preambleWeek: Int?
        for part in parts {
            switch part.part {
            case .preamble:
                // A title line ("Woche: 12" at the top) counts when the coming week doesn't say.
                preambleWeek = preambleWeek ?? part.lines.lazy.compactMap { weekNumber(in: $0.content) }.first
            case .summary: continue
            case .recap: readRecap(part.lines, into: &result)
            case .feedback: readFeedback(part.lines, heading: part.heading, into: &result)
            case .coming: readComing(part.lines, heading: part.heading, goals: goals, into: &result)
            }
        }
        if result.weekNumber == nil { result.weekNumber = preambleWeek }
        return result
    }

    /// The parts of a note.
    enum Part: Equatable {
        /// Before the first part heading (a title).
        case preamble
        /// Last week's summary, the planning prompt – left out.
        case summary
        case recap
        case feedback
        case coming
    }

    /// The part names (folded, `WeekPlanningText.fold`) – checked in this order.
    static let partNames: [(part: Part, names: [String])] = [
        (.feedback, ["feedback", "rueckmeldung"]),
        (.coming, ["coming week", "kommende woche", "must have", "must-have", "musthave", "naechste woche", "next week", "upcoming week"]),
        (.recap, ["rueckblick", "recap", "review", "reflexion", "reflection"]),
        (.summary, ["zusammenfassung", "summary", "letzte woche", "last week", "vorwoche", "wochenbericht", "bericht", "report", "prompt",
                    "auswertung"]),
    ]

    /// Thalia's own planning prompt pasted into the note: from its first line or "## A. CSV-Anweisungen" up to and with
    /// "### Mein Rückblick und Plan für KWnn:" – left out (what follows that heading is read).
    static func withoutPrompt(_ lines: [String]) -> [String] {
        var out: [String] = []
        var inPrompt = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !inPrompt, trimmed.hasPrefix("## A. CSV-Anweisungen") || trimmed.hasPrefix("Du hilfst mir, meinen Wochenplan für") {
                inPrompt = true
                continue
            }
            if inPrompt {
                if trimmed.hasPrefix("### Mein Rückblick und Plan für") { inPrompt = false }
                continue
            }
            out.append(line)
        }
        return out
    }

    /// The part a heading line names; nil when the line is no part heading.
    static func partKind(_ line: NoteLine) -> Part? {
        guard !line.isBlank, line.bullet == nil, line.indent <= 3 else { return nil }
        var title = line.content.trimmingCharacters(in: .whitespaces)
        while title.hasSuffix(":") { title = String(title.dropLast()).trimmingCharacters(in: .whitespaces) }
        guard !title.isEmpty, title.count <= 80, !title.hasSuffix("?"), scaleMarker(in: title) == nil else { return nil }
        let strong = line.headingLevel != nil || line.isBold || line.number != nil || isAllCaps(title)
        if !strong {
            // A short title on its own line: up to four words, no sentence and no "Label: value".
            let words = title.split(whereSeparator: \.isWhitespace)
            guard words.count <= 4, !title.contains(where: { ".!,;".contains($0) }) else { return nil }
            if let split = splitLabel(title), !split.value.isEmpty { return nil }
        }
        // The part's name near the start ("2 RÜCKBLICK", "Mein Wochenrückblick", "Teil 3: Feedback"), not inside a sentence.
        let folded = WeekPlanningText.fold(title)
        guard folded.split(whereSeparator: \.isWhitespace).count <= 8 else { return nil }
        for entry in partNames {
            for name in entry.names {
                if let range = folded.range(of: name), folded.distance(from: folded.startIndex, to: range.lowerBound) <= 10 { return entry.part }
            }
        }
        return nil
    }

    /// Inside the coming week (the last part, with numbered category blocks of its own) only a heading like the part's
    /// own heading starts another part: the same markdown level, capitals like it, or a higher number than its own.
    static func switches(to part: Part, at line: NoteLine, from current: Part, heading: NoteLine?) -> Bool {
        guard current == .coming, let heading else { return true }
        if let level = heading.headingLevel { return (line.headingLevel ?? 99) <= level }
        if isAllCaps(heading.content) { return isAllCaps(line.content) }
        if let number = heading.number.flatMap(Double.init), let other = line.number.flatMap(Double.init) { return other > number }
        return line.headingLevel != nil || line.isBold
    }

    // MARK: Recap and feedback

    /// The recap: free sentences up to the first question, then questions with their answers.
    static func readRecap(_ lines: [NoteLine], into result: inout Result) {
        let read = questionsAndText(lines, inline: false)
        let free = paragraphs(read.free)
        if !free.isEmpty { result.recapText = result.recapText.isEmpty ? free : result.recapText + "\n\n" + free }
        result.recapQuestions += read.questions
    }

    /// The feedback: questions with their answers; a "Von: …" line before them names the respondent.
    static func readFeedback(_ lines: [NoteLine], heading: NoteLine?, into result: inout Result) {
        if result.respondent == nil, let heading { result.respondent = respondent(inHeading: heading.content) }
        let read = questionsAndText(lines, inline: true)
        for line in read.free where !line.isEmpty {
            if let split = splitLabel(line), ["von", "from", "person", "befragt", "respondent"].contains(WeekPlanningText.fold(split.label)),
               !split.value.isEmpty {
                if result.respondent == nil { result.respondent = split.value }
            } else {
                result.unread.append(line)
            }
        }
        result.feedback += read.questions
    }

    /// "Feedback (Partner:in)", "3 RÜCKMELDUNG VON PARTNER:IN" → "Partner:in"; nil without one.
    static func respondent(inHeading heading: String) -> String? {
        var who: String?
        if let open = heading.lastIndex(of: "("), let close = heading.lastIndex(of: ")"), open < close {
            who = String(heading[heading.index(after: open)..<close])
        } else if let parts = WeekPlanningText.capture(#"\b(?:von|from)\s+(.+)$"#, in: heading) {
            who = parts[1]
        }
        guard var name = who?.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ":"))), !name.isEmpty,
              name.count <= 40, !["aussen", "extern", "anderen", "others", "outside"].contains(WeekPlanningText.fold(name)) else { return nil }
        if isAllCaps(name) { name = name.prefix(1).uppercased() + name.dropFirst().lowercased() }
        return name
    }

    /// Lines up to the first question (free text, blank lines kept as ""), then each question with the lines up to the next.
    static func questionsAndText(_ lines: [NoteLine], inline: Bool) -> (free: [String], questions: [Question]) {
        var free: [String] = []
        var open: [(text: String, scale: Bool, lines: [String])] = []
        for line in lines {
            if line.isBlank {
                if open.isEmpty { free.append("") }
                continue
            }
            if let found = question(in: line, inline: inline) {
                open.append((found.text, found.scale, found.inline.map { [$0] } ?? []))
                continue
            }
            let text = answerText(line)
            if open.isEmpty { free.append(line.bullet == nil ? text : "- " + text) } else { open[open.count - 1].lines.append(text) }
        }
        let questions = open.map { entry -> Question in
            let read = interpret(entry.lines, kind: nil, scale: entry.scale)
            return Question(text: entry.text, kind: read.kind, answer: read.answer, answerLines: entry.lines, isScale: entry.scale)
        }
        return (free, questions)
    }

    /// A line as an answer line: the bullet gone, but "- 2: reason" written with a space stays a deduction ("-2: reason").
    static func answerText(_ line: NoteLine) -> String {
        if let bullet = line.bullet, "-–−".contains(bullet), WeekPlanningText.capture(#"^\d{1,2}\s*:"#, in: line.text) != nil {
            return "-" + line.text
        }
        return line.text
    }

    /// The question on `line`: it ends with "?" or says "(1–10)"; with `inline`, an answer after the "?" on the same line
    /// ("Genug Zeit? Ja") is the answer's first line. nil for any other line.
    static func question(in line: NoteLine, inline: Bool) -> (text: String, scale: Bool, inline: String?)? {
        guard !line.isBlank else { return nil }
        var text = line.numberPunct ? line.content : line.text
        while text.hasSuffix(":") || text.hasSuffix("*") { text = String(text.dropLast()).trimmingCharacters(in: .whitespaces) }
        guard text.count <= 220, deduction(text) == nil else { return nil }
        if let marker = scaleMarker(in: text) {
            let before = String(text[..<marker.lowerBound])
            var after = String(text[marker.upperBound...])
            var question = before
            if let mark = after.lastIndex(of: "?") {
                question += after[...mark]
                after = String(after[after.index(after: mark)...])
            }
            let answer = after.trimmingCharacters(in: CharacterSet(charactersIn: " :–—-")).trimmingCharacters(in: .whitespaces)
            let cleaned = cleanQuestion(question)
            guard !cleaned.isEmpty else { return nil }
            return (cleaned, true, answer.isEmpty ? nil : answer)
        }
        if text.hasSuffix("?") {
            let cleaned = cleanQuestion(text)
            return cleaned.count >= 3 ? (cleaned, false, nil) : nil
        }
        if inline, let mark = text.lastIndex(of: "?") {
            let head = String(text[...mark])
            let answer = String(text[text.index(after: mark)...]).trimmingCharacters(in: CharacterSet(charactersIn: " :–—-"))
            guard head.count >= 8, !answer.isEmpty, answer.count <= 60 else { return nil }
            return (cleanQuestion(head), false, answer)
        }
        return nil
    }

    /// "(1–10)", "(1-10)", "(1 bis 10)", "(von 1 bis 10)".
    static func scaleMarker(in text: String) -> Range<String.Index>? {
        guard let parts = WeekPlanningText.capture(#"\(\s*(?:von\s*)?1\s*(?:[-–—]|bis)\s*10\s*\)"#, in: text) else { return nil }
        return text.range(of: parts[0])
    }

    static func cleanQuestion(_ text: String) -> String {
        var cleaned = WeekPlanningText.clean(text).replacingOccurrences(of: " ?", with: "?")
        while cleaned.hasSuffix(":") { cleaned = String(cleaned.dropLast()) }
        return cleaned.trimmingCharacters(in: .whitespaces)
    }

    /// "-2: zu wenig Zeit" → (2, "zu wenig Zeit"); nil for any other line.
    static func deduction(_ text: String) -> (points: Int, reason: String)? {
        guard let parts = WeekPlanningText.capture(#"^[-–−]\s?(\d{1,2})\s*(?:punkte?|pkt\.?)?\s*[:)]\s*(.*)$"#, in: text),
              let points = Int(parts[1]) else { return nil }
        return (points, parts[2].trimmingCharacters(in: .whitespaces))
    }

    /// The answer in `lines` for a question of `kind` (nil: the kind the lines suggest – a score makes a scale, "Ja"/"Nein" a
    /// yes/no, else text). A score is a number 1–10 on its own line (or "8/10"), for a "(1–10)" question also at the start
    /// of the first line; "-2: reason" lines are the reason; "Ja"/"Nein" starts a yes/no answer.
    static func interpret(_ lines: [String], kind: PlanSurvey.QuestionKind?, scale: Bool) -> (kind: PlanSurvey.QuestionKind, answer: PlanSurveyAnswers.Answer) {
        let wantsScore = kind.map(\.hasScore) ?? true
        let wantsYes = kind.map(\.hasYesNo) ?? true
        let scaled = scale || (kind?.hasScore ?? false)
        let deductions = lines.filter { deduction($0) != nil }.count
        var score: Int?
        var yes: Bool?
        var texts: [String] = []
        for raw in lines {
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            // "Punkte: 6", "Score: 8/10" – the number counts.
            if wantsScore, score == nil, let label = WeekPlanningText.capture(#"^(?:score|punkte?|pkt\.?|wert|bewertung|note|rating)\s*:\s*(?=\d)"#, in: line) {
                line = String(line.dropFirst(label[0].count))
            }
            if let found = deduction(line), kind != .text {
                texts.append(deductions == 1 ? found.reason : line)
                continue
            }
            let first = score == nil && yes == nil && texts.isEmpty
            if wantsScore, score == nil, yes == nil, first || scaled, let found = leadingScore(line, loose: scaled && first) {
                score = found.score
                if !found.rest.isEmpty { texts.append(found.rest) }
                continue
            }
            if wantsYes, yes == nil, score == nil, texts.isEmpty, let found = leadingYesNo(line) {
                yes = found.yes
                if !found.rest.isEmpty { texts.append(found.rest) }
                continue
            }
            texts.append(line)
        }
        let text = texts.joined(separator: "\n")
        let resolved: PlanSurvey.QuestionKind
        if let kind {
            resolved = kind
        } else if score != nil || scale {
            resolved = text.isEmpty ? .scale10 : .scale10Reason
        } else if yes != nil {
            resolved = text.isEmpty ? .yesNo : .yesNoReason
        } else {
            resolved = .text
        }
        if resolved == .text { return (.text, PlanSurveyAnswers.Answer(text: lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n"))) }
        return (resolved, PlanSurveyAnswers.Answer(score: score, yes: yes, text: text))
    }

    /// "8", "8/10", "8 von 10", "7,5" (rounded) on its own; with `loose` also "8 – reason" / "8, reason"; "8/10 – reason" always.
    static func leadingScore(_ line: String, loose: Bool) -> (score: Int, rest: String)? {
        let number = #"(\d{1,2}(?:[.,]\d)?)"#
        var found: [String]?
        if let alone = WeekPlanningText.capture("^" + number + #"\s*(?:/\s*10|von\s*10|punkte|pkt\.?)?\s*$"#, in: line) {
            found = [alone[0], alone[1], ""]
        } else if let withTen = WeekPlanningText.capture("^" + number + #"\s*(?:/\s*10|von\s*10)\s*[–—\-:,.]?\s*(.+)$"#, in: line) {
            found = withTen
        } else if loose, let withRest = WeekPlanningText.capture("^" + number + #"\s*(?:[–—\-:,.]\s*|\s+)(.+)$"#, in: line) {
            found = withRest
        }
        guard let found, let value = Double(found[1].replacingOccurrences(of: ",", with: ".")), value >= 0, value <= 10 else { return nil }
        return (Int(value.rounded()), found[2].trimmingCharacters(in: .whitespaces))
    }

    /// "Ja", "Nein, …", "ja – …", "Yes", "No" → the answer and what follows.
    static func leadingYesNo(_ line: String) -> (yes: Bool, rest: String)? {
        guard let parts = WeekPlanningText.capture(#"^(ja|nein|yes|no)(?![\p{L}\d])[\s,.;:!–—\-]*(.*)$"#, in: line) else { return nil }
        let word = parts[1].lowercased()
        return (word == "ja" || word == "yes", parts[2].trimmingCharacters(in: .whitespaces))
    }

    /// Lines with blank lines between paragraphs (several blank lines count as one), trimmed.
    static func paragraphs(_ lines: [String]) -> String {
        var out: [String] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if let last = out.last, !last.isEmpty { out.append("") }
            } else {
                out.append(trimmed)
            }
        }
        while out.last == "" { out.removeLast() }
        return out.joined(separator: "\n")
    }

    // MARK: The coming week

    /// How a category block's heading is written – a plain "Title:" or a bullet starts a block only like the first one.
    enum HeadingStyle: Equatable {
        case markdown, bold, numbered, caps, plain, bullet
        var isStrong: Bool { self == .markdown || self == .bold || self == .numbered || self == .caps }
    }

    enum HeaderList {
        case specials, priorities, commitments
    }

    /// The coming week: the rules preamble left out, the week's number, the header lists, then the category blocks.
    static func readComing(_ lines: [NoteLine], heading: NoteLine?, goals: [GoalRecord], into result: inout Result) {
        if result.weekNumber == nil, let heading, let number = headingWeek(heading.content) { result.weekNumber = number }
        var section: Int?
        var style: HeadingStyle?
        var bulletIndent: Int?
        var index = 0
        var headerNote: [String] = []
        var notes: [Int: [String]] = [:]
        while index < lines.count {
            let line = lines[index]
            if line.isBlank {
                index += 1
                continue
            }
            // Another heading of this part ("#### Kommende Woche KW3"): only its week number counts.
            if partKind(line) == .coming {
                if result.weekNumber == nil, let number = headingWeek(line.content) { result.weekNumber = number }
                index += 1
                continue
            }
            let split = splitLabel(line.labelText)
            let label = split?.label ?? stripColon(line.content)
            let topLevel = section == nil || line.bullet == nil
            // The rules preamble ("Details:" with bullets) is fixed text.
            if isDetails(label), (split?.value.isEmpty ?? true) || section == nil, topLevel {
                index = skipDetails(lines, from: index)
                continue
            }
            if topLevel, let number = weekNumber(in: line.content) {
                if result.weekNumber == nil { result.weekNumber = number }
                index += 1
                continue
            }
            if topLevel, let list = headerList(label), split != nil || hasChildren(lines, index) {
                let block = node(lines, at: index)
                var items: [String] = []
                if let value = split?.value, !value.isEmpty { items.append(value) }
                items += block.node.children.flatMap { flatten($0, path: []) }
                let nothing = items.count == 1 && isNothing(items[0])
                let open = items.count == 1 && isOpen(items[0])
                let values: [String]? = open ? nil : (nothing ? [] : items.filter { !$0.isEmpty })
                if let values {
                    switch list {
                    case .specials: result.specials = (result.specials ?? []) + values
                    case .priorities: result.priorities = (result.priorities ?? []) + values
                    case .commitments: result.commitments = (result.commitments ?? []) + values
                    }
                }
                if line.bullet == nil { section = nil }
                index = block.next
                continue
            }
            if let heading = sectionHeading(line, split: split) {
                let indentFits = heading.style != .bullet || bulletIndent == nil || bulletIndent == line.indent
                var starts = heading.style.isStrong
                if !starts, indentFits, hasChildren(lines, index), childrenHaveLabels(lines, index) || heading.style == .plain {
                    starts = section == nil || style == heading.style || matchGoal(heading.title, goals: goals) != nil
                }
                if starts {
                    result.sections.append(Section(title: displayTitle(heading.title), goalKey: matchGoal(heading.title, goals: goals)))
                    section = result.sections.count - 1
                    style = heading.style
                    if heading.style == .bullet { bulletIndent = line.indent }
                    index += 1
                    continue
                }
            }
            let block = node(lines, at: index)
            index = block.next
            let read = read(block.node)
            if let section {
                result.sections[section].fields += read.fields
                notes[section, default: []] += read.notes
            } else {
                result.headerFields += read.fields
                headerNote += read.notes
            }
        }
        for (section, lines) in notes {
            let note = lines.joined(separator: "\n")
            result.sections[section].note = result.sections[section].note.isEmpty ? note : result.sections[section].note + "\n" + note
        }
        if !headerNote.isEmpty {
            let note = headerNote.joined(separator: "\n")
            result.headerNote = result.headerNote.isEmpty ? note : result.headerNote + "\n" + note
        }
    }

    /// The fields and note lines of one line with its nested lines: "Label: value" a field, nested ones "Parent › Child",
    /// nested lines without "Label:" a list (or added to the value); "Notiz: …" and lines without a label the note.
    static func read(_ node: NoteNode) -> (fields: [Field], notes: [String]) {
        let split = splitLabel(node.line.labelText)
        if let split, isNote(split.label) {
            return ([], [split.value].filter { !$0.isEmpty } + node.children.flatMap { flatten($0, path: []) })
        }
        if split == nil, node.children.isEmpty { return ([], [node.line.text]) }
        return (fields(node, path: []), [])
    }

    static func fields(_ node: NoteNode, path: [String]) -> [Field] {
        let split = splitLabel(node.line.labelText)
        let label = split?.label ?? stripColon(node.line.labelText)
        let value = split?.value ?? ""
        let name = (path + [label]).joined(separator: " › ")
        guard !node.children.isEmpty else { return [field(name, value)] }
        let groups = node.children.filter { splitLabel($0.line.labelText) != nil || !$0.children.isEmpty }
        let items = node.children.filter { splitLabel($0.line.labelText) == nil && $0.children.isEmpty }.map { $0.line.text }
        var out: [Field] = []
        if !items.isEmpty {
            if value.isEmpty {
                out.append(Field(label: name, kind: .list, state: .value, value: items.joined(separator: "\n"), text: items.joined(separator: "\n")))
            } else {
                out.append(field(name, ([value] + items).joined(separator: "; ")))
            }
        } else if !value.isEmpty {
            out.append(field(name, value))
        }
        for group in groups { out += fields(group, path: path + [label]) }
        return out
    }

    /// The texts of a line and its nested lines ("Freitag Besuch › Spieleabend").
    static func flatten(_ node: NoteNode, path: [String]) -> [String] {
        guard !node.children.isEmpty else { return [(path + [node.line.text]).joined(separator: " › ")] }
        let head = stripColon(node.line.text)
        return node.children.flatMap { flatten($0, path: head.isEmpty ? path : path + [head]) }
    }

    /// A field from "Label" and its value: "Offen", "0"/"keine" (deliberately nothing), a number with its unit ("2x",
    /// "30 €", "20 Seiten"), "ja"/"nein", else text. "(wie KW12)" at the end (Thalia's own text) is dropped.
    static func field(_ label: String, _ written: String) -> Field {
        var value = written.trimmingCharacters(in: .whitespaces)
        if let parts = WeekPlanningText.capture(#"^(.*?)\s*\(wie KW\s*\d{1,2}\)\s*$"#, in: value) { value = parts[1] }
        guard !value.isEmpty else { return Field(label: label, state: nil) }
        if isOpen(value) { return Field(label: label, state: .open, text: value) }
        if isNothing(value) { return Field(label: label, state: .nothing, text: value) }
        if let parts = WeekPlanningText.capture(#"^(\d+(?:[.,]\d+)?)\s*([^\d\s][^\d]{0,15})?$"#, in: value) {
            var unit = parts[2].trimmingCharacters(in: .whitespaces)
            if unit.split(separator: " ").count <= 2, !unit.contains(where: { "()[]:;,".contains($0) }) {
                if ["x", "×", "mal"].contains(unit.lowercased()) { unit = "×" }
                return Field(label: label, kind: .number, unit: unit.isEmpty ? nil : unit, state: .value, value: parts[1], text: value)
            }
        }
        let folded = WeekPlanningText.fold(value)
        if ["ja", "yes"].contains(folded) { return Field(label: label, kind: .yesNo, state: .value, value: "ja", text: value) }
        if ["nein", "no"].contains(folded) { return Field(label: label, kind: .yesNo, state: .value, value: "nein", text: value) }
        return Field(label: label, state: .value, value: value, text: value)
    }

    static func isOpen(_ value: String) -> Bool {
        ["offen", "noch offen", "open", "tbd", "?", "??"].contains(WeekPlanningText.fold(value).trimmingCharacters(in: .whitespaces))
    }

    static func isNothing(_ value: String) -> Bool {
        let folded = WeekPlanningText.fold(value).trimmingCharacters(in: .whitespaces)
        if ["nichts", "keine", "keiner", "keins", "kein", "bewusst nichts", "0 (bewusst nichts)", "-", "–", "—", "none"].contains(folded) {
            return true
        }
        return WeekPlanningText.capture(#"^0+(?:[.,]0+)?\s*(?:x|×|mal|min|minuten|h|std\.?|stunden|ph|€|eur|seiten|km|einheiten)?$"#,
                                        in: folded) != nil
    }

    static func isNote(_ label: String) -> Bool {
        ["notiz", "notizen", "anmerkung", "anmerkungen", "note", "notes", "kommentar"].contains(WeekPlanningText.fold(label))
    }

    static func isDetails(_ label: String) -> Bool {
        let folded = WeekPlanningText.fold(label)
        return ["details", "regeln", "rules", "spielregeln", "anleitung"].contains(folded) || folded.hasPrefix("regeln ")
            || folded.hasPrefix("details ")
    }

    /// "Besonderheiten", "Wichtigste Prioritäten" (also with "/offene Zusagen": the priorities), "Offene Zusagen".
    static func headerList(_ label: String) -> HeaderList? {
        let folded = WeekPlanningText.fold(label)
        guard folded.count <= 50 else { return nil }
        if folded.contains("prioritaet") || folded.contains("priorit") { return .priorities }
        if folded.contains("zusage") || folded.contains("commitment") { return .commitments }
        if folded.contains("besonderheit") || folded.contains("special") { return .specials }
        return nil
    }

    /// "4 KOMMENDE WOCHE KW12", "Coming week (week 12)" → 12; nil without a number.
    static func headingWeek(_ text: String) -> Int? {
        guard let parts = WeekPlanningText.capture(#"\b(?:kw|woche|week)\s*:?\s*(\d{1,2})(?!\d)"#, in: WeekPlanningText.fold(text)),
              let number = Int(parts[1]), number >= 1, number <= 53 else { return nil }
        return number
    }

    /// "Woche: 12", "KW 12", "Week: 12" → 12; nil otherwise.
    static func weekNumber(in text: String) -> Int? {
        let folded = WeekPlanningText.fold(text).trimmingCharacters(in: .whitespaces)
        guard let parts = WeekPlanningText.capture(#"^(?:kalenderwoche|woche|week|kw)\s*:?\s*(?:kw\s*)?(\d{1,2})(?!\d)"#, in: folded),
              let number = Int(parts[1]), number >= 1, number <= 53 else { return nil }
        return number
    }

    /// A line that starts a category block, with its title; nil for a field ("Label: value") or any other line.
    static func sectionHeading(_ line: NoteLine, split: (label: String, value: String)?) -> (title: String, style: HeadingStyle)? {
        if let split, !split.value.isEmpty { return nil }
        let title = stripColon(split?.label ?? line.content)
        guard !title.isEmpty, title.count <= 60, !title.hasSuffix("?") else { return nil }
        if line.headingLevel != nil { return (title, .markdown) }
        if line.bullet != nil { return (title, .bullet) }
        if line.isBold { return (title, .bold) }
        if line.number != nil, line.numberPunct || title.first?.isUppercase == true { return (title, .numbered) }
        if isAllCaps(title) { return (title, .caps) }
        return isShortTitle(title) ? (title, .plain) : nil
    }

    /// "FINANZEN UND SPAREN" → "Finanzen und Sparen"; anything else as written.
    static func displayTitle(_ title: String) -> String {
        guard isAllCaps(title) else { return title }
        let small: Set<String> = ["und", "oder", "für", "mit", "von", "der", "die", "das", "im", "am", "zu", "and", "or", "of"]
        return title.lowercased().split(separator: " ").enumerated().map { index, word in
            let text = String(word)
            return index > 0 && small.contains(text) ? text : text.prefix(1).uppercased() + text.dropFirst()
        }.joined(separator: " ")
    }

    /// Past the rules preamble at `index`: a bullet's nested lines, or a plain line's bullets (and sentences) up to the next
    /// blank line or structure (week, lists, headings).
    static func skipDetails(_ lines: [NoteLine], from index: Int) -> Int {
        let head = lines[index]
        var next = index + 1
        if head.bullet != nil {
            while next < lines.count, lines[next].isBlank || lines[next].indent > head.indent { next += 1 }
            return next
        }
        var sawItem = false
        while next < lines.count {
            let line = lines[next]
            if line.isBlank {
                if sawItem { break }
                next += 1
                continue
            }
            if isStructure(line) { break }
            if line.bullet == nil, line.indent <= head.indent, sawItem { break }
            sawItem = true
            next += 1
        }
        return next
    }

    /// The week's number, a header list, the rules preamble or a strong heading.
    static func isStructure(_ line: NoteLine) -> Bool {
        let split = splitLabel(line.labelText)
        let label = split?.label ?? stripColon(line.content)
        if weekNumber(in: line.content) != nil || headerList(label) != nil || isDetails(label) { return true }
        if line.bullet == nil, let heading = sectionHeading(line, split: split), heading.style.isStrong { return true }
        return false
    }

    /// The next non-blank line is a bullet or indented deeper.
    static func hasChildren(_ lines: [NoteLine], _ index: Int) -> Bool {
        var next = index + 1
        while next < lines.count, lines[next].isBlank { next += 1 }
        guard next < lines.count else { return false }
        return lines[next].indent > lines[index].indent || (lines[index].bullet == nil && lines[next].bullet != nil)
    }

    /// Some nested line of `index` says "Label: value".
    static func childrenHaveLabels(_ lines: [NoteLine], _ index: Int) -> Bool {
        node(lines, at: index).node.children.contains { splitLabel($0.line.labelText) != nil }
    }

    // MARK: Lines

    /// A line of the note.
    struct NoteLine: Equatable {
        /// Leading spaces (a tab counts 4).
        var indent: Int
        /// Without bullet, markdown "#" and bold marks.
        var text: String
        /// "*", "-", "•" …; nil for a line without one.
        var bullet: Character?
        /// "##" → 2.
        var headingLevel: Int?
        /// "1" of "1. Fitness", "4" of "4 COMING WEEK".
        var number: String?
        /// Numbered with "." or ")" ("1. Fitness", "2) Lesen").
        var numberPunct: Bool
        /// `text` without the numbering.
        var content: String
        /// The whole line was bold.
        var isBold: Bool

        var isBlank: Bool { text.isEmpty }
        /// The text to read "Label: value" from: without "1." numbering, but "3 Einheiten" kept.
        var labelText: String { numberPunct ? content : text }
    }

    /// A line with its nested lines.
    struct NoteNode: Equatable {
        var line: NoteLine
        var children: [NoteNode]
    }

    static func tokenize(_ raw: String) -> NoteLine {
        var line = raw.replacingOccurrences(of: "\t", with: "    ")
        for space in ["\u{00A0}", "\u{2007}", "\u{202F}"] { line = line.replacingOccurrences(of: space, with: " ") }
        for invisible in ["\u{200B}", "\u{FEFF}", "\u{200E}", "\u{200F}"] { line = line.replacingOccurrences(of: invisible, with: "") }
        let indent = line.prefix { $0 == " " }.count
        var text = line.trimmingCharacters(in: .whitespaces)
        var level: Int?
        if text.hasPrefix("#") {
            let hashes = text.prefix { $0 == "#" }.count
            let rest = text.dropFirst(hashes)
            if hashes <= 6, rest.isEmpty || rest.first == " " {
                level = hashes
                text = rest.trimmingCharacters(in: .whitespaces)
                while text.hasSuffix("#") { text = String(text.dropLast()).trimmingCharacters(in: .whitespaces) }
            }
        }
        if text.hasPrefix(">") { text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces) }
        var bullet: Character?
        if let first = text.first, "*-•–—+·◦▪‣".contains(first) {
            let rest = text.dropFirst()
            if rest.first == " " {
                bullet = first
                text = rest.trimmingCharacters(in: .whitespaces)
            } else if rest.isEmpty {
                text = ""
            }
        }
        for box in ["[ ] ", "[x] ", "[X] "] where text.hasPrefix(box) { text = String(text.dropFirst(box.count)) }
        var bold = false
        for mark in ["**", "__"] where text.count > 4 && text.hasPrefix(mark) {
            if text.hasSuffix(mark), !text.dropFirst(2).dropLast(2).contains(mark) {
                bold = true
                text = String(text.dropFirst(2).dropLast(2))
            } else if text.hasSuffix(mark + ":"), !text.dropFirst(2).dropLast(3).contains(mark) {
                bold = true
                text = String(text.dropFirst(2).dropLast(3)) + ":"
            }
        }
        text = text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
        var number: String?
        var punct = false
        var content = text
        if let parts = WeekPlanningText.capture(#"^(\d{1,2}(?:\.\d{1,2})?)(?:([.)])\s*|\s+)(\S.*)$"#, in: text) {
            number = parts[1]
            punct = !parts[2].isEmpty
            content = parts[3]
        }
        return NoteLine(indent: indent, text: text, bullet: bullet, headingLevel: level, number: number, numberPunct: punct, content: content,
                        isBold: bold)
    }

    /// The line at `index` with the lines nested under it: deeper indented ones – for a plain "Label:" line without a
    /// value also the bullets right under it – and where the next line starts.
    static func node(_ lines: [NoteLine], at index: Int) -> (node: NoteNode, next: Int) {
        let head = lines[index]
        let split = splitLabel(head.labelText)
        let opensList = head.bullet == nil && (split.map { $0.value.isEmpty } ?? isShortTitle(head.labelText))
        func belongs(_ line: NoteLine) -> Bool {
            if line.indent > head.indent { return true }
            return opensList && line.bullet != nil && line.indent >= head.indent && !isStructure(line)
        }
        var end = index + 1
        while end < lines.count {
            if lines[end].isBlank {
                var next = end + 1
                while next < lines.count, lines[next].isBlank { next += 1 }
                guard next < lines.count, belongs(lines[next]) else { break }
                end = next
                continue
            }
            guard belongs(lines[end]) else { break }
            end += 1
        }
        return (NoteNode(line: head, children: tree(Array(lines[(index + 1)..<end]))), end)
    }

    /// Lines as a tree by indentation.
    static func tree(_ lines: [NoteLine]) -> [NoteNode] {
        var nodes: [NoteNode] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if line.isBlank {
                index += 1
                continue
            }
            var end = index + 1
            while end < lines.count, lines[end].isBlank || lines[end].indent > line.indent { end += 1 }
            nodes.append(NoteNode(line: line, children: tree(Array(lines[(index + 1)..<end]))))
            index = end
        }
        return nodes
    }

    /// "Label: value" → both, trimmed; nil without such a colon. A colon between digits ("7:30"), before "//" (a link) or
    /// of a gender form ("Partner:in", "Freund:innen") doesn't count; a label is short and no question.
    static func splitLabel(_ text: String) -> (label: String, value: String)? {
        let characters = Array(text)
        for index in characters.indices where characters[index] == ":" {
            let before: Character? = index > 0 ? characters[index - 1] : nil
            let after: Character? = index + 1 < characters.count ? characters[index + 1] : nil
            if let before, let after, before.isNumber, after.isNumber { continue }
            if after == "/" { continue }
            if let before, before.isLetter {
                let rest = String(characters[(index + 1)...]).lowercased()
                let gender = ["innen", "in"].contains { form in
                    guard rest.hasPrefix(form) else { return false }
                    let following = rest.dropFirst(form.count).first
                    return following.map { !$0.isLetter } ?? true
                }
                if gender { continue }
            }
            let label = String(characters[..<index]).trimmingCharacters(in: .whitespaces)
            let value = String(characters[(index + 1)...]).trimmingCharacters(in: .whitespaces)
            guard !label.isEmpty, label.count <= 60, !label.contains("?"), label.split(separator: " ").count <= 8 else { return nil }
            return (label, value)
        }
        return nil
    }

    /// Up to five words and no sentence ("Termine", "Freitag Besuch").
    static func isShortTitle(_ text: String) -> Bool {
        let title = stripColon(text)
        return !title.isEmpty && title.split(whereSeparator: \.isWhitespace).count <= 5 && !title.contains(where: { ".!,;?".contains($0) })
    }

    static func stripColon(_ text: String) -> String {
        var out = text.trimmingCharacters(in: .whitespaces)
        while out.hasSuffix(":") { out = String(out.dropLast()).trimmingCharacters(in: .whitespaces) }
        return out
    }

    /// At least three letters, none of them lower case ("FITNESS", "4 COMING WEEK").
    static func isAllCaps(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter)
        return letters.count >= 3 && !letters.contains(where: \.isLowercase)
    }

    // MARK: Matching

    /// The annual goal whose title is closest to `title` (at least 0.6, `similarity`); nil when none is.
    static func matchGoal(_ title: String, goals: [GoalRecord]) -> String? {
        var best: (key: String, score: Double)?
        for goal in goals {
            let score = similarity(title, goal.title)
            if score >= 0.6, score > (best?.score ?? 0) { best = (goal.key, score) }
        }
        return best?.key
    }

    /// How alike two titles are, 0…1: the same words 1 (any order 0.95), the words of one inside the other 0.6–1 by
    /// share, otherwise the overlap of letter pairs (Dice). Folded: case, umlauts, punctuation don't count.
    public static func similarity(_ a: String, _ b: String) -> Double {
        let x = words(a)
        let y = words(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        let joinedX = x.joined()
        let joinedY = y.joined()
        if joinedX == joinedY { return 1 }
        let setX = Set(x)
        let setY = Set(y)
        if setX == setY { return 0.95 }
        let (small, large) = setX.count <= setY.count ? (setX, setY) : (setY, setX)
        if small.isSubset(of: large) { return 0.6 + 0.4 * Double(small.count) / Double(large.count) }
        return dice(joinedX, joinedY)
    }

    static func words(_ text: String) -> [String] {
        WeekPlanningText.fold(text).split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    static func dice(_ a: String, _ b: String) -> Double {
        func pairs(_ text: String) -> [String] {
            let characters = Array(text)
            guard characters.count > 1 else { return [text] }
            return (0..<(characters.count - 1)).map { String(characters[$0...($0 + 1)]) }
        }
        let x = pairs(a)
        var y = pairs(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        var common = 0
        for pair in x {
            if let index = y.firstIndex(of: pair) {
                common += 1
                y.remove(at: index)
            }
        }
        return 2 * Double(common) / Double(x.count + pairs(b).count)
    }
}

// MARK: - Turning a note into records

extension WeekNoteImport {
    /// What "Übernehmen" saves: everything a `Result` gives, as records (nothing is saved here).
    public struct Records: Equatable, Sendable {
        /// The recap's answers as `Reflection` texts of the recap week (field → text, scope = `recapWeek.string`).
        public var reflections: [String: String] = [:]
        public var recapWeek: WeekKey
        /// Questionnaires that got new questions (new or changed records).
        public var surveys: [PlanSurvey] = []
        /// The feedback's answers for the recap week.
        public var surveyAnswers: [PlanSurveyAnswers] = []
        /// Form sections that are new or got new fields.
        public var sections: [PlanFormSection] = []
        /// The planned week's entries, one record per section.
        public var formAnswers: [PlanFormAnswers] = []

        public init(recapWeek: WeekKey) {
            self.recapWeek = recapWeek
        }

        public var isEmpty: Bool {
            reflections.isEmpty && surveys.isEmpty && surveyAnswers.isEmpty && sections.isEmpty && formAnswers.isEmpty
        }
    }
}

extension WeekNoteImport.Result {
    /// Everything as records: the recap into the recap week's `Reflection` texts, the feedback's answers for the recap week
    /// (new questions added to the stored feedback questionnaire), the coming week's values for the planned week (sections and
    /// fields matched by title, new ones added).
    /// - Parameters:
    ///   - surveys: the questionnaires as shown (`PlanSurvey.surveys(stored:)`).
    ///   - surveyAnswers: the stored answers (any weeks; the recap week's feedback is updated).
    ///   - sections: the form's sections as shown (`PlanForm.sections(stored:goals:)`).
    ///   - formAnswers: the stored entries (any weeks; the planned week's are updated).
    ///   - respondent: the role to store ("Partner:in"); nil: the note's, the stored one, the questionnaire's.
    public func records(recapWeek: WeekKey, planWeek: WeekKey, surveys: [PlanSurvey], surveyAnswers: [PlanSurveyAnswers],
                        sections: [PlanFormSection], formAnswers: [PlanFormAnswers], respondent: String? = nil,
                        now: Date = Date()) -> WeekNoteImport.Records {
        var records = WeekNoteImport.Records(recapWeek: recapWeek)
        let recap = surveys.first { $0.id == PlanSurvey.recapID } ?? PlanSurvey.recap
        records.reflections = recapReflections(survey: recap)
        let feedbackSurvey = surveys.first { $0.id == PlanSurvey.feedbackID } ?? PlanSurvey.feedback
        let existing = surveyAnswers.filter { $0.week == recapWeek && $0.surveyID == feedbackSurvey.id && $0.deletedAt == nil }
            .max { $0.modifiedAt < $1.modifiedAt }
        let feedback = feedbackRecords(week: recapWeek, survey: feedbackSurvey, existing: existing, respondent: respondent, now: now)
        if let survey = feedback.survey { records.surveys.append(survey) }
        if let answers = feedback.answers { records.surveyAnswers.append(answers) }
        let form = formRecords(week: planWeek, sections: sections, existing: formAnswers, now: now)
        records.sections = form.sections
        records.formAnswers = form.answers
        return records
    }

    /// The recap as `Reflection` texts (field → text): a question like one of `survey`'s (by text) under its field, the
    /// free sentences and the other questions with their answers ("Frage\nAntwort") in the free text.
    public func recapReflections(survey: PlanSurvey) -> [String: String] {
        var result: [String: String] = [:]
        var free: [String] = recapText.isEmpty ? [] : [recapText]
        var used: Set<String> = []
        for question in recapQuestions {
            let candidates = survey.questions.filter { $0.id != PlanSurvey.recapFreeQuestionID && !used.contains($0.id) }
            if let match = WeekNoteImport.bestQuestion(question.text, in: candidates) {
                used.insert(match.id)
                let answer = WeekNoteImport.interpret(question.answerLines, kind: match.kind, scale: question.isScale).answer
                if !answer.isEmpty { result[PlanSurvey.reflectionField(forQuestion: match.id)] = answer.line(for: match.kind) }
            } else {
                let answer = question.answerLines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                free.append(([question.text] + answer).joined(separator: "\n"))
            }
        }
        if !free.isEmpty { result[PlanSurvey.reflectionField(forQuestion: PlanSurvey.recapFreeQuestionID)] = free.joined(separator: "\n\n") }
        return result
    }

    /// The feedback's answers for `week` – merged into `existing` – and, when the note asks questions `survey` lacks, the
    /// questionnaire with them added (nil when unchanged). Answers are read again for the stored question's kind.
    public func feedbackRecords(week: WeekKey, survey: PlanSurvey, existing: PlanSurveyAnswers?, respondent: String? = nil,
                                now: Date = Date()) -> (survey: PlanSurvey?, answers: PlanSurveyAnswers?) {
        guard !feedback.isEmpty else { return (nil, nil) }
        var updated = survey
        var changed = false
        var used: Set<String> = []
        var answers = existing ?? PlanSurveyAnswers(week: week, surveyID: survey.id, createdAt: now)
        answers.deletedAt = nil
        for question in feedback {
            let target: PlanSurvey.Question
            if let match = WeekNoteImport.bestQuestion(question.text, in: updated.questions.filter { !used.contains($0.id) }) {
                target = match
            } else {
                target = PlanSurvey.Question(id: PlanSurvey.newQuestionID(text: question.text, in: updated.questions), text: question.text,
                                             kind: question.kind)
                updated.questions.append(target)
                changed = true
            }
            used.insert(target.id)
            let answer = WeekNoteImport.interpret(question.answerLines, kind: target.kind, scale: question.isScale).answer
            if !answer.isEmpty { answers.set(answer, for: target) }
        }
        let who = [respondent, self.respondent, existing?.respondent, survey.personLabel]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? PlanSurvey.defaultPersonLabel
        answers.respondent = who
        answers.modifiedAt = now
        if changed {
            if updated.createdAt == Date(timeIntervalSince1970: 0) { updated.createdAt = now }
            updated.modifiedAt = now
            updated.deletedAt = nil
        }
        return (changed ? updated : nil, answers.hasAnswers || existing != nil ? answers : nil)
    }

    /// The coming week's values as entries of `week`: the header lists into the header section, each block into the section
    /// with the most similar title (else the one of its goal, else a new section), each line into the field with the most
    /// similar label (else a new field). Returns the sections that are new or got fields, and the entries that changed.
    public func formRecords(week: WeekKey, sections live: [PlanFormSection], existing: [PlanFormAnswers],
                            now: Date = Date()) -> (sections: [PlanFormSection], answers: [PlanFormAnswers]) {
        var all = live
        var changedSections: [String] = []
        var entries: [String: PlanFormAnswers] = [:]
        var changedEntries: [String] = []

        func markSection(_ id: String) { if !changedSections.contains(id) { changedSections.append(id) } }
        func entry(_ sectionID: String) -> PlanFormAnswers {
            if let entry = entries[sectionID] { return entry }
            var stored = PlanForm.answers(week: week, sectionID: sectionID, in: existing) ?? PlanFormAnswers(week: week, sectionID: sectionID, createdAt: now)
            stored.deletedAt = nil
            return stored
        }
        func store(_ value: PlanFormAnswers.FieldValue?, field: String, section: String) {
            guard let value else { return }
            var current = entry(section)
            current.values[field] = value
            entries[section] = current
            if !changedEntries.contains(section) { changedEntries.append(section) }
        }
        func storeNote(_ note: String, section: String) {
            guard !note.isEmpty else { return }
            var current = entry(section)
            current.note = note
            entries[section] = current
            if !changedEntries.contains(section) { changedEntries.append(section) }
        }
        /// The field for a note line in section `index`: the most similar unused label, else a new one.
        func fieldIndex(for field: WeekNoteImport.Field, section index: Int, used: inout Set<String>) -> Int {
            let fields = all[index].formFields
            var best: (index: Int, score: Double)?
            for (position, candidate) in fields.enumerated() where !used.contains(candidate.id) {
                let score = WeekNoteImport.similarity(field.label, candidate.label)
                if score >= 0.7, score > (best?.score ?? 0) { best = (position, score) }
            }
            if let best {
                used.insert(fields[best.index].id)
                return best.index
            }
            let kind: PlanFormSection.FieldKind = field.state == .value ? field.kind : .text
            let new = PlanFormSection.Field(id: all[index].newFieldID(label: field.label), label: field.label, kind: kind,
                                            unit: kind == .number ? field.unit : nil)
            all[index].formFields.append(new)
            used.insert(new.id)
            markSection(all[index].id)
            return all[index].formFields.count - 1
        }

        // The header.
        let headerIndex: Int
        if let index = all.firstIndex(where: \.isHeader) {
            headerIndex = index
        } else {
            all.insert(PlanForm.header, at: 0)
            headerIndex = 0
        }
        let header = all[headerIndex].id
        let lists: [(id: String, items: [String]?)] = [(PlanForm.specialsFieldID, specials), (PlanForm.prioritiesFieldID, priorities),
                                                       (PlanForm.commitmentsFieldID, commitments)]
        var usedHeader: Set<String> = []
        for list in lists {
            guard let items = list.items else { continue }
            if all[headerIndex].field(list.id) == nil, let builtIn = PlanForm.header.field(list.id) {
                all[headerIndex].formFields.append(builtIn)
                markSection(header)
            }
            usedHeader.insert(list.id)
            store(items.isEmpty ? .nothing : .value(items.joined(separator: "\n")), field: list.id, section: header)
        }
        for field in headerFields {
            let index = fieldIndex(for: field, section: headerIndex, used: &usedHeader)
            let target = all[headerIndex].formFields[index]
            store(field.entry(kind: target.kind, unit: target.unit), field: target.id, section: header)
        }
        storeNote(headerNote, section: header)

        // The category blocks.
        var claimed: Set<String> = [header]
        for parsed in sections {
            var target: Int?
            var best = 0.0
            for (index, section) in all.enumerated() where !section.isHeader && !claimed.contains(section.id) {
                let score = WeekNoteImport.similarity(parsed.title, section.title)
                if score >= 0.75, score > best { (target, best) = (index, score) }
            }
            if target == nil, let goal = parsed.goalKey {
                let candidates = all.indices.filter { !all[$0].isHeader && !claimed.contains(all[$0].id) && all[$0].goalKey == goal }
                target = candidates.first { all[$0].id == PlanForm.goalSectionID(goal) } ?? candidates.first
            }
            let index: Int
            if let target {
                index = target
            } else {
                let id = WeekPlanningText.unique("abschnitt-" + WeekPlanningText.slug(parsed.title, limit: 32), taken: Set(all.map(\.id)))
                let order = (all.map(\.order).max() ?? 0) + 10
                all.append(PlanFormSection(id: id, title: parsed.title, goalKey: parsed.goalKey, order: order, createdAt: now))
                markSection(id)
                index = all.count - 1
            }
            claimed.insert(all[index].id)
            var used: Set<String> = []
            for field in parsed.fields {
                let position = fieldIndex(for: field, section: index, used: &used)
                let stored = all[index].formFields[position]
                store(field.entry(kind: stored.kind, unit: stored.unit), field: stored.id, section: all[index].id)
            }
            storeNote(parsed.note, section: all[index].id)
        }

        let savedSections = changedSections.compactMap { id -> PlanFormSection? in
            guard var section = all.first(where: { $0.id == id }) else { return nil }
            if section.createdAt == Date(timeIntervalSince1970: 0) { section.createdAt = now }
            section.modifiedAt = now
            section.deletedAt = nil
            return section
        }
        let savedEntries = changedEntries.compactMap { id -> PlanFormAnswers? in
            guard var entry = entries[id] else { return nil }
            entry.modifiedAt = now
            return entry
        }
        return (savedSections, savedEntries)
    }
}

extension WeekNoteImport {
    /// The question among `candidates` whose text is most like `text` (at least 0.7); nil when none is.
    static func bestQuestion(_ text: String, in candidates: [PlanSurvey.Question]) -> PlanSurvey.Question? {
        let cleaned = strippedScale(text)
        var best: (question: PlanSurvey.Question, score: Double)?
        for candidate in candidates {
            let score = similarity(cleaned, strippedScale(candidate.text))
            if score >= 0.7, score > (best?.score ?? 0) { best = (candidate, score) }
        }
        return best?.question
    }

    static func strippedScale(_ text: String) -> String {
        guard let marker = scaleMarker(in: text) else { return text }
        var copy = text
        copy.removeSubrange(marker)
        return copy
    }
}
