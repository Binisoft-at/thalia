import Foundation

// Kv12: the inputs of the Sunday planning, kept in the app instead of a note copied into a chat. Four kinds of
// JSON `AppSetting` records (the `SettingRecord` pattern, no schema change; prefixes in `SettingKeys`):
//   - `PlanSurvey` (`plan.survey.<id>`): a questionnaire – the own recap ("Mein Rückblick") or the feedback of a
//     close person ("Rückmeldung"); built-ins are used while nothing is stored
//   - `PlanSurveyAnswers` (`plan.answer.<week>.<surveyID>`): one week's answers to one questionnaire (the recap's
//     answers live in the existing `Reflection` rows – `PlanSurveyAnswers.fromReflections` reads them)
//   - `PlanFormSection` (`plan.form.<id>`): a section of the "Kommende Woche" form and its fields; the header
//     section `kopf` and one section per annual goal are built in
//   - `PlanFormAnswers` (`plan.week.<week>.<sectionID>`): one week's values of a section – a value, "Offen" or "0"
//     per field; a field without an entry takes its default (the latest earlier value when it carries over)
// `PlanForm` resolves a week's values, `WeekPlanningText.own` writes all of it as the text of prompt section F.
// None of it changes a plan or a score: the AI only proposes, the import preview decides.

// MARK: - Questionnaires

/// A questionnaire of the week planning: the own recap or the feedback of a close person.
public struct PlanSurvey: SettingRecord, Equatable {
    public static let prefix = SettingKeys.planSurvey
    public static let fieldNames: Set<String> = ["id", "title", "audience", "personLabel", "questions", "order", "scoreGoal",
                                                 "scoreShare", "createdAt", "modifiedAt", "deletedAt"]

    /// Who answers.
    public enum Audience: String, CaseIterable, Sendable {
        /// The person who plans ("self").
        case me = "self"
        /// Someone else – a close person ("person").
        case person = "person"
    }

    /// How a question is answered. One from a newer build reads as `text`.
    public enum QuestionKind: String, CaseIterable, Sendable {
        case text
        case scale10
        case scale10Reason
        case yesNo
        case yesNoReason

        /// "Freitext", "Skala 1–10", "Skala 1–10 mit Grund", "Ja/Nein", "Ja/Nein mit Grund".
        public var label: String {
            switch self {
            case .text: "Freitext"
            case .scale10: "Skala 1–10"
            case .scale10Reason: "Skala 1–10 mit Grund"
            case .yesNo: "Ja/Nein"
            case .yesNoReason: "Ja/Nein mit Grund"
            }
        }

        public var hasScore: Bool { self == .scale10 || self == .scale10Reason }
        public var hasYesNo: Bool { self == .yesNo || self == .yesNoReason }
        /// A reason next to the score or the yes/no.
        public var hasReason: Bool { self == .scale10Reason || self == .yesNoReason }
    }

    /// One question.
    public struct Question: Equatable, Sendable, Identifiable {
        public var id: String
        public var text: String
        /// As stored ("text", "scale10", …; one from a newer build is kept).
        public var kindText: String
        /// Fields this build doesn't know, written back unchanged.
        public var unknown: [String: JSONValue] = [:]

        static let fieldNames: Set<String> = ["id", "text", "kind"]

        public init(id: String, text: String, kind: QuestionKind = .text) {
            self.id = id
            self.text = text
            kindText = kind.rawValue
        }

        init(fields f: RecordFields) {
            id = f.text("id")
            text = f.text("text")
            kindText = f.optional("kind") ?? QuestionKind.text.rawValue
            unknown = f.object.filter { !Question.fieldNames.contains($0.key) }
        }

        var object: [String: JSONValue] {
            var w = FieldWriter(object: unknown)
            w.set("id", id)
            w.set("text", text)
            w.set("kind", kindText)
            return w.object
        }

        /// The kind that counts: an unknown one is `text`.
        public var kind: QuestionKind {
            get { QuestionKind(rawValue: kindText) ?? .text }
            set { kindText = newValue.rawValue }
        }
    }

    public var id: String
    public var title: String
    /// As stored ("self", "person"; one from a newer build is kept and reads as `.me`).
    public var audienceText: String
    /// The role of the person who answers ("Partner:in") – a role only, never a name or contact data.
    public var personLabel: String
    public var questions: [Question]
    /// Position among the questionnaires (smaller first).
    public var order: Int
    /// Kv13: the annual goal whose week grade the answers' scores count for ("" = none; `FeedbackScore`).
    public var scoreGoalKey: String = ""
    /// Kv13: their share of that grade, 0…1 (0.5 = half).
    public var scoreShare: Double = FeedbackScore.defaultShare
    public var createdAt: Date
    public var modifiedAt: Date
    public var deletedAt: Date?
    public var unknown: [String: JSONValue]

    public init(id: String = PlanSurvey.newID(), title: String, audience: Audience = .me, personLabel: String = PlanSurvey.defaultPersonLabel,
                questions: [Question] = [], order: Int = 0, createdAt: Date = Date(), modifiedAt: Date? = nil, deletedAt: Date? = nil) {
        self.id = id
        self.title = title
        audienceText = audience.rawValue
        self.personLabel = personLabel
        self.questions = questions
        self.order = order
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
        self.deletedAt = deletedAt
        unknown = [:]
    }

    public init(fields object: [String: JSONValue]) {
        let f = RecordFields(object)
        id = f.text("id")
        title = f.text("title")
        audienceText = f.optional("audience") ?? Audience.me.rawValue
        personLabel = f.optional("personLabel") ?? PlanSurvey.defaultPersonLabel
        questions = f.objects("questions").map(Question.init(fields:))
        order = PlanSurvey.int(f.number("order")) ?? 0
        scoreGoalKey = f.text("scoreGoal")
        scoreShare = FeedbackScore.clampedShare(f.number("scoreShare") ?? FeedbackScore.defaultShare)
        createdAt = f.date("createdAt") ?? f.date("modifiedAt") ?? Date(timeIntervalSince1970: 0)
        modifiedAt = f.date("modifiedAt") ?? createdAt
        deletedAt = f.date("deletedAt")
        unknown = PlanSurvey.unknownFields(in: object)
    }

    public var fields: [String: JSONValue] {
        var w = FieldWriter()
        w.set("id", id)
        w.set("title", title)
        w.set("audience", audienceText)
        w.set("personLabel", personLabel)
        w.set("questions", objects: questions.map(\.object))
        w.set("order", Double(order))
        // Kv13: only once a goal is chosen – a questionnaire without one is written exactly as before.
        if !scoreGoalKey.isEmpty {
            w.set("scoreGoal", scoreGoalKey)
            w.set("scoreShare", scoreShare)
        }
        w.set("createdAt", createdAt)
        w.set("modifiedAt", modifiedAt)
        w.set("deletedAt", deletedAt)
        return w.object
    }

    public init(from decoder: Decoder) throws { try self.init(settingFrom: decoder) }
    public func encode(to encoder: Encoder) throws { try encodeSetting(to: encoder) }

    /// The id is everything after the prefix (ids never need a dot, but one is kept whole).
    public mutating func adopt(settingKey: String) {
        if id.isEmpty, settingKey.hasPrefix(Self.prefix) { id = String(settingKey.dropFirst(Self.prefix.count)) }
    }

    /// Who answers: an unknown audience is `.me`.
    public var audience: Audience {
        get { Audience(rawValue: audienceText) ?? .me }
        set { audienceText = newValue.rawValue }
    }

    /// The question with `id`.
    public func question(_ id: String) -> Question? { questions.first { $0.id == id } }

    /// One of the built-in questionnaires (also when stored after an edit).
    public var isBuiltIn: Bool { PlanSurvey.builtIn.contains { $0.id == id } }

    // MARK: Built-ins

    /// The own recap.
    public static let recapID = "rueckblick"
    /// The feedback of a close person.
    public static let feedbackID = "rueckmeldung"
    /// The recap's free text ("Wie war die Woche?"), always first.
    public static let recapFreeQuestionID = "rueckblick.frei"
    /// The role shown when none is set.
    public static let defaultPersonLabel = "Nahestehende Person"

    /// "Mein Rückblick": the free text, then the seven week reflection questions with their existing ids – the answers
    /// are the close-week sheet's (`Reflection` rows, scope = week).
    public static var recap: PlanSurvey {
        let questions = [Question(id: recapFreeQuestionID, text: "Wie war die Woche? (in eigenen Worten)")]
            + ReflectionQuestion.week.map { Question(id: $0.id, text: $0.question) }
        return PlanSurvey(id: recapID, title: "Mein Rückblick", audience: .me, questions: questions, order: 0,
                          createdAt: Date(timeIntervalSince1970: 0))
    }

    /// "Rückmeldung": neutral questions that fit any close person (a friend, a coach, family, a partner) looking back
    /// on how the week went – how well the plans were carried out, kept promises, enough contact, then four open
    /// questions. Anything more personal is the owner's to write in their own copy.
    public static var feedback: PlanSurvey {
        let questions = [
            Question(id: "zufrieden", text: "Wie gut habe ich diese Woche umgesetzt, was ich mir vorgenommen hatte?", kind: .scale10Reason),
            Question(id: "zusagen", text: "Habe ich gehalten, was ich dir zugesagt hatte?", kind: .yesNo),
            Question(id: "kontakt", text: "Hatten wir diese Woche genug Kontakt?", kind: .yesNo),
            Question(id: "positiv", text: "Was ist dir diese Woche positiv aufgefallen?"),
            Question(id: "mehr", text: "Wo hätte ich mehr tun können?"),
            Question(id: "achten", text: "Worauf soll ich nächste Woche achten?"),
            Question(id: "sonst", text: "Möchtest du mir sonst noch etwas sagen?"),
        ]
        return PlanSurvey(id: feedbackID, title: "Rückmeldung", audience: .person, questions: questions, order: 1,
                          createdAt: Date(timeIntervalSince1970: 0))
    }

    /// The built-in questionnaires, in order.
    public static var builtIn: [PlanSurvey] { [recap, feedback] }

    /// The questionnaires to show: the built-ins, a stored record replacing the built-in with its id, then the stored
    /// ones of their own – not in the trash, by `order`, then title. A built-in whose stored copy is in the trash comes
    /// back as built (the recap and the feedback are steps of the planning and never go away).
    /// - Parameter stored: every stored record, those in the trash too.
    public static func surveys(stored: [PlanSurvey]) -> [PlanSurvey] {
        var result: [PlanSurvey] = []
        let builtIns = builtIn
        for survey in builtIns {
            if let copy = newest(stored.filter { $0.id == survey.id }), copy.deletedAt == nil { result.append(copy) } else { result.append(survey) }
        }
        let builtInIDs = Set(builtIns.map(\.id))
        var seen = builtInIDs
        for survey in stored where !seen.contains(survey.id) {
            seen.insert(survey.id)
            if let copy = newest(stored.filter { $0.id == survey.id }), copy.deletedAt == nil { result.append(copy) }
        }
        return result.enumerated().sorted { a, b in
            (a.element.order, a.element.title.lowercased(), a.offset) < (b.element.order, b.element.title.lowercased(), b.offset)
        }.map(\.element)
    }

    /// The questionnaire with `id` as shown (`surveys(stored:)`); nil when there is none or it is in the trash.
    public static func survey(_ id: String, stored: [PlanSurvey]) -> PlanSurvey? {
        surveys(stored: stored).first { $0.id == id }
    }

    /// The `Reflection` field of a recap question: the built-in ids as they are (shared with the close-week sheet),
    /// an own question under "frage.<id>".
    public static func reflectionField(forQuestion id: String) -> String {
        recapBuiltInQuestionIDs.contains(id) ? id : "frage." + id
    }

    /// The recap question a `Reflection` field belongs to; nil for a field of something else ("journal", "notiz").
    public static func questionID(forReflectionField field: String) -> String? {
        if recapBuiltInQuestionIDs.contains(field) { return field }
        if field.hasPrefix("frage."), field.count > 6 { return String(field.dropFirst(6)) }
        return nil
    }

    /// The ids of the built-in recap questions.
    public static var recapBuiltInQuestionIDs: Set<String> { Set([recapFreeQuestionID] + ReflectionQuestion.week.map(\.id)) }

    /// A new question id, unique in `questions`: "q-<slug of the text>", with "-2", "-3" … when taken.
    public static func newQuestionID(text: String, in questions: [Question]) -> String {
        let base = "q-" + WeekPlanningText.slug(text, limit: 32)
        return WeekPlanningText.unique(base, taken: Set(questions.map(\.id)))
    }

    static func newest(_ surveys: [PlanSurvey]) -> PlanSurvey? {
        surveys.max { $0.modifiedAt < $1.modifiedAt }
    }

    static func int(_ number: Double?) -> Int? {
        number.flatMap { abs($0) < 1e9 ? Int($0.rounded()) : nil }
    }
}

/// One week's answers to one questionnaire (`plan.answer.<week>.<surveyID>`). The respondent is a role only.
public struct PlanSurveyAnswers: SettingRecord, Equatable {
    public static let prefix = SettingKeys.planSurveyAnswers
    public static let fieldNames: Set<String> = ["id", "week", "surveyID", "respondent", "answers", "questionTexts", "source",
                                                 "createdAt", "modifiedAt", "deletedAt"]

    /// Where the answers were given.
    public enum Source: String, CaseIterable, Sendable {
        /// On this person's device ("Gerät weitergeben").
        case here = "hier"
        /// Sent back by the other person ("geteilt").
        case shared = "geteilt"
    }

    /// One answer: a score (1–10), a yes/no, a text (the reason next to them, or the answer itself).
    public struct Answer: Equatable, Sendable {
        public var score: Int?
        public var yes: Bool?
        public var text: String
        /// Fields this build doesn't know, written back unchanged.
        public var unknown: [String: JSONValue] = [:]

        static let fieldNames: Set<String> = ["score", "yes", "text"]

        public init(score: Int? = nil, yes: Bool? = nil, text: String = "") {
            self.score = score.map { min(10, max(0, $0)) }
            self.yes = yes
            self.text = text
        }

        init(fields f: RecordFields) {
            score = PlanSurvey.int(f.number("score")).map { min(10, max(0, $0)) }
            yes = f.bool("yes")
            text = f.text("text")
            unknown = f.object.filter { !Answer.fieldNames.contains($0.key) }
        }

        var object: [String: JSONValue] {
            var w = FieldWriter(object: unknown)
            w.set("score", score.map(Double.init))
            if let yes { w.set("yes", yes) }
            w.set("text", text)
            return w.object
        }

        /// Nothing given.
        public var isEmpty: Bool { score == nil && yes == nil && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        /// "8/10 – Grund", "8/10", "ja – Grund", "nein", or the text – as the prompt shows it.
        public var line: String {
            Answer.compose(head: head, reason: text.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        /// `line` as the `Reflection` row of a question of `kind` keeps it: an answer text that would read back as a
        /// score or a yes/no (a text-only "3 Läufe geschafft" to a 1–10 question) gets `textMark` in front, so
        /// `init(line:kind:)` gives exactly this answer again. A text question's row is `line`.
        public func line(for kind: PlanSurvey.QuestionKind) -> String {
            let reason = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard kind.hasScore || kind.hasYesNo, !reason.isEmpty, readsAsMore(reason, kind: kind) else { return line }
            return Answer.compose(head: head, reason: Answer.textMark + reason)
        }

        /// Reads a `Reflection` row back for a question of `kind` ("8/10 – Grund" → 8 and "Grund"; "ja – Grund"): the
        /// score only for a 1–10 question, ja/nein only for a yes/no question, one `textMark` in front of the text
        /// dropped. A text question keeps the whole line as its text.
        public init(line: String, kind: PlanSurvey.QuestionKind) {
            var rest = line.trimmingCharacters(in: .whitespacesAndNewlines)
            var score: Int?
            var yes: Bool?
            if kind.hasScore, let lead = Answer.scoreLead(in: rest) {
                score = lead.score
                rest = String(rest.dropFirst(lead.length))
            }
            if kind.hasYesNo, let lead = Answer.yesLead(in: rest) {
                yes = lead.yes
                rest = String(rest.dropFirst(lead.length))
            }
            if kind.hasScore || kind.hasYesNo, rest.hasPrefix(Answer.textMark) {
                rest = String(rest.dropFirst(Answer.textMark.count))
            }
            self.init(score: score, yes: yes, text: rest.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        /// Written in front of an answer text that would otherwise read as a score or a yes/no (`line(for:)`).
        static let textMark = "– "

        /// "8/10", "ja", "7/10, ja"; empty when neither is given.
        private var head: String {
            var parts: [String] = []
            if let score { parts.append("\(score)/10") }
            if let yes { parts.append(yes ? "ja" : "nein") }
            return parts.joined(separator: ", ")
        }

        private static func compose(head: String, reason: String) -> String {
            guard !head.isEmpty else { return reason }
            return reason.isEmpty ? head : "\(head) – \(reason)"
        }

        /// Whether `init(line:kind:)` would read more than text from this answer text at its place in the line.
        private func readsAsMore(_ reason: String, kind: PlanSurvey.QuestionKind) -> Bool {
            if reason.hasPrefix(Answer.textMark) { return true }
            if kind.hasScore, score == nil, yes == nil, Answer.scoreLead(in: reason) != nil { return true }
            if kind.hasYesNo, yes == nil, Answer.yesLead(in: reason) != nil { return true }
            return false
        }

        /// A score 0–10 at the start ("8/10 – ", "8 ", "8"): the score and the characters it takes.
        private static func scoreLead(in text: String) -> (score: Int, length: Int)? {
            guard let parts = WeekPlanningText.capture(#"^(\d{1,2})\s*(?:/\s*10)?(?:\s*[–—\-:,]\s*|\s+|$)"#, in: text),
                  let number = Int(parts[1]), number <= 10 else { return nil }
            return (number, parts[0].count)
        }

        /// "ja" or "nein" at the start ("ja – ", "Nein, "): the answer and the characters it takes.
        private static func yesLead(in text: String) -> (yes: Bool, length: Int)? {
            guard let parts = WeekPlanningText.capture(#"^(ja|nein)(?![\p{L}])\s*(?:[–—\-:,]\s*)?"#, in: text) else { return nil }
            return (parts[1].lowercased() == "ja", parts[0].count)
        }
    }

    public var week: WeekKey
    public var surveyID: String
    /// The role of the person who answered ("Partner:in"); empty for the own recap.
    public var respondent: String
    /// By question id.
    public var answers: [String: Answer]
    /// The question texts at the time of answering, by question id – a later edit of the questionnaire never changes
    /// what was asked.
    public var questionTexts: [String: String]
    /// As stored ("hier", "geteilt"; one from a newer build is kept).
    public var sourceText: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var deletedAt: Date?
    public var unknown: [String: JSONValue]

    /// The week of a record whose week can't be read (it is never shown: no week has it).
    static let unreadableWeek = WeekKey(year: 1970, week: 1)

    public init(week: WeekKey, surveyID: String, respondent: String = "", answers: [String: Answer] = [:],
                questionTexts: [String: String] = [:], source: Source = .here, createdAt: Date = Date(), modifiedAt: Date? = nil,
                deletedAt: Date? = nil) {
        self.week = week
        self.surveyID = surveyID
        self.respondent = respondent
        self.answers = answers
        self.questionTexts = questionTexts
        sourceText = source.rawValue
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
        self.deletedAt = deletedAt
        unknown = [:]
    }

    public init(fields object: [String: JSONValue]) {
        let f = RecordFields(object)
        let parsed = PlanSurveyAnswers.split(f.text("id"))
        week = f.week("week") ?? parsed?.week ?? PlanSurveyAnswers.unreadableWeek
        surveyID = f.optional("surveyID") ?? parsed?.rest ?? ""
        respondent = f.text("respondent")
        var answers: [String: Answer] = [:]
        for (key, value) in object["answers"]?.objectValue ?? [:] {
            if let fields = value.objectValue { answers[key] = Answer(fields: RecordFields(fields)) }
        }
        self.answers = answers
        questionTexts = f.stringMap("questionTexts")
        sourceText = f.optional("source") ?? Source.here.rawValue
        createdAt = f.date("createdAt") ?? f.date("modifiedAt") ?? Date(timeIntervalSince1970: 0)
        modifiedAt = f.date("modifiedAt") ?? createdAt
        deletedAt = f.date("deletedAt")
        unknown = PlanSurveyAnswers.unknownFields(in: object)
    }

    public var fields: [String: JSONValue] {
        var w = FieldWriter()
        w.set("id", id)
        w.set("week", week)
        w.set("surveyID", surveyID)
        w.set("respondent", respondent)
        w.object["answers"] = .object(answers.mapValues { JSONValue.object($0.object) })
        w.set("questionTexts", questionTexts)
        w.set("source", sourceText)
        w.set("createdAt", createdAt)
        w.set("modifiedAt", modifiedAt)
        w.set("deletedAt", deletedAt)
        return w.object
    }

    public init(from decoder: Decoder) throws { try self.init(settingFrom: decoder) }
    public func encode(to encoder: Encoder) throws { try encodeSetting(to: encoder) }

    /// "<week>.<surveyID>" ("2027-W02.rueckmeldung"); setting it sets both.
    public var id: String {
        get { "\(week.string).\(surveyID)" }
        set {
            guard let parsed = PlanSurveyAnswers.split(newValue) else { return }
            week = parsed.week
            surveyID = parsed.rest
        }
    }

    /// The week and the questionnaire come from the key when the JSON lacks them.
    public mutating func adopt(settingKey: String) {
        guard settingKey.hasPrefix(Self.prefix), let parsed = PlanSurveyAnswers.split(String(settingKey.dropFirst(Self.prefix.count))) else { return }
        if week == PlanSurveyAnswers.unreadableWeek { week = parsed.week }
        if surveyID.isEmpty { surveyID = parsed.rest }
    }

    /// `plan.answer.<week>.<surveyID>`
    public static func key(week: WeekKey, surveyID: String) -> String { "\(prefix)\(week.string).\(surveyID)" }

    /// Where the answers were given: an unknown source is `.here`.
    public var source: Source {
        get { Source(rawValue: sourceText) ?? .here }
        set { sourceText = newValue.rawValue }
    }

    /// At least one answer is given.
    public var hasAnswers: Bool { answers.values.contains { !$0.isEmpty } }

    /// The answer to a question; nil when it is not given.
    public func answer(_ questionID: String) -> Answer? {
        guard let answer = answers[questionID], !answer.isEmpty else { return nil }
        return answer
    }

    /// Sets the answer to `question` and keeps its text; an empty answer removes it.
    public mutating func set(_ answer: Answer, for question: PlanSurvey.Question) {
        if answer.isEmpty {
            answers[question.id] = nil
            questionTexts[question.id] = nil
        } else {
            answers[question.id] = answer
            questionTexts[question.id] = question.text
        }
    }

    /// Kv12 wave 3: the person changed answers that came through a share (`.shared`) on this device – from now on they are
    /// their own (`.here`): a newer feedback of the same person is only offered ("übernehmen?"), never stored over them.
    /// The respondent stays.
    public mutating func takeAsOwn() {
        if source == .shared { source = .here }
    }

    /// The recap's answers read from the `Reflection` rows of `week` (field → text, `PlanSurvey.reflectionField`).
    public static func fromReflections(week: WeekKey, survey: PlanSurvey, reflections: [String: String]) -> PlanSurveyAnswers {
        var result = PlanSurveyAnswers(week: week, surveyID: survey.id, createdAt: Date(timeIntervalSince1970: 0))
        for question in survey.questions {
            guard let text = reflections[PlanSurvey.reflectionField(forQuestion: question.id)],
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            result.set(Answer(line: text, kind: question.kind), for: question)
        }
        return result
    }

    /// The recap's answers as `Reflection` texts (field → text) – what `setReflection(scope:field:text:)` stores; an
    /// empty text for a question without an answer, so clearing one clears its row.
    public func reflections(survey: PlanSurvey) -> [String: String] {
        var result: [String: String] = [:]
        for question in survey.questions {
            result[PlanSurvey.reflectionField(forQuestion: question.id)] = answer(question.id)?.line(for: question.kind) ?? ""
        }
        return result
    }

    /// "2027-W02.rueckmeldung" → the week and the rest; nil when it doesn't start with a week.
    static func split(_ text: String) -> (week: WeekKey, rest: String)? {
        guard let dot = text.firstIndex(of: "."), let week = WeekKey(String(text[..<dot])) else { return nil }
        return (week, String(text[text.index(after: dot)...]))
    }
}

// MARK: - The "Kommende Woche" form

/// A section of the "Kommende Woche" form (`plan.form.<id>`): a title, an optional annual goal, its fields.
public struct PlanFormSection: SettingRecord, Equatable {
    public static let prefix = SettingKeys.planFormSection
    public static let fieldNames: Set<String> = ["id", "title", "goalKey", "order", "isHeader", "fields", "createdAt", "modifiedAt",
                                                 "deletedAt"]

    /// What a field holds. One from a newer build reads as `text`.
    public enum FieldKind: String, CaseIterable, Sendable {
        case text
        case number
        /// One entry per line.
        case list
        /// "ja" or "nein".
        case yesNo
        /// Kv13: „Arbeitszeit und Projekte“ – a `WorkBudget` as JSON (older builds read it as text).
        case budget

        /// "Text", "Zahl", "Liste", "Ja/Nein", "Arbeitszeit und Projekte".
        public var label: String {
            switch self {
            case .text: "Text"
            case .number: "Zahl"
            case .list: "Liste"
            case .yesNo: "Ja/Nein"
            case .budget: "Arbeitszeit und Projekte"
            }
        }
    }

    /// Where a field's default comes from. One from a newer build reads as `previousWeek`.
    public enum Carry: String, CaseIterable, Sendable {
        /// The latest earlier week's value ("vorwoche", the default).
        case previousWeek = "vorwoche"
        /// Empty every week ("neu").
        case fresh = "neu"

        /// "Wie Vorwoche", "Jede Woche neu".
        public var label: String {
            switch self {
            case .previousWeek: "Wie Vorwoche"
            case .fresh: "Jede Woche neu"
            }
        }
    }

    /// One field.
    public struct Field: Equatable, Sendable, Identifiable {
        public var id: String
        public var label: String
        /// As stored ("text", "number", "list", "yesNo"; one from a newer build is kept).
        public var kindText: String
        /// "Seiten", "×", "€" – for numbers.
        public var unit: String?
        /// A short help line in the form.
        public var hint: String?
        /// As stored ("vorwoche", "neu"; one from a newer build is kept).
        public var carryText: String
        /// Fields this build doesn't know, written back unchanged.
        public var unknown: [String: JSONValue] = [:]

        static let fieldNames: Set<String> = ["id", "label", "kind", "unit", "hint", "carry"]

        public init(id: String, label: String, kind: FieldKind = .text, unit: String? = nil, hint: String? = nil,
                    carry: Carry = .previousWeek) {
            self.id = id
            self.label = label
            kindText = kind.rawValue
            self.unit = unit
            self.hint = hint
            carryText = carry.rawValue
        }

        init(fields f: RecordFields) {
            id = f.text("id")
            label = f.text("label")
            kindText = f.optional("kind") ?? FieldKind.text.rawValue
            unit = f.optional("unit")
            hint = f.optional("hint")
            carryText = f.optional("carry") ?? Carry.previousWeek.rawValue
            unknown = f.object.filter { !Field.fieldNames.contains($0.key) }
        }

        var object: [String: JSONValue] {
            var w = FieldWriter(object: unknown)
            w.set("id", id)
            w.set("label", label)
            w.set("kind", kindText)
            w.set("unit", unit)
            w.set("hint", hint)
            w.set("carry", carryText)
            return w.object
        }

        /// The kind that counts: an unknown one is `text`.
        public var kind: FieldKind {
            get { FieldKind(rawValue: kindText) ?? .text }
            set { kindText = newValue.rawValue }
        }

        /// The default's source: an unknown one is `previousWeek`.
        public var carry: Carry {
            get { Carry(rawValue: carryText) ?? .previousWeek }
            set { carryText = newValue.rawValue }
        }
    }

    public var id: String
    public var title: String
    /// The annual goal the section belongs to; nil for one of its own.
    public var goalKey: String?
    /// Position in the form (smaller first; the header always comes first).
    public var order: Int
    /// The header section ("Diese Woche": Besonderheiten, Prioritäten, Zusagen).
    public var isHeader: Bool
    /// The section's fields, in order (JSON key "fields" – the Swift name differs because `fields` is the record's JSON).
    public var formFields: [Field]
    public var createdAt: Date
    public var modifiedAt: Date
    public var deletedAt: Date?
    public var unknown: [String: JSONValue]

    public init(id: String = PlanFormSection.newID(), title: String, goalKey: String? = nil, order: Int = 0, isHeader: Bool = false,
                formFields: [Field] = [], createdAt: Date = Date(), modifiedAt: Date? = nil, deletedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.goalKey = goalKey
        self.order = order
        self.isHeader = isHeader
        self.formFields = formFields
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
        self.deletedAt = deletedAt
        unknown = [:]
    }

    public init(fields object: [String: JSONValue]) {
        let f = RecordFields(object)
        id = f.text("id")
        title = f.text("title")
        goalKey = f.optional("goalKey")
        order = PlanSurvey.int(f.number("order")) ?? 0
        isHeader = f.bool("isHeader") ?? false
        formFields = f.objects("fields").map(Field.init(fields:))
        createdAt = f.date("createdAt") ?? f.date("modifiedAt") ?? Date(timeIntervalSince1970: 0)
        modifiedAt = f.date("modifiedAt") ?? createdAt
        deletedAt = f.date("deletedAt")
        unknown = PlanFormSection.unknownFields(in: object)
    }

    public var fields: [String: JSONValue] {
        var w = FieldWriter()
        w.set("id", id)
        w.set("title", title)
        w.set("goalKey", goalKey)
        w.set("order", Double(order))
        w.set("isHeader", isHeader)
        w.set("fields", objects: formFields.map(\.object))
        w.set("createdAt", createdAt)
        w.set("modifiedAt", modifiedAt)
        w.set("deletedAt", deletedAt)
        return w.object
    }

    public init(from decoder: Decoder) throws { try self.init(settingFrom: decoder) }
    public func encode(to encoder: Encoder) throws { try encodeSetting(to: encoder) }

    /// The id is everything after the prefix.
    public mutating func adopt(settingKey: String) {
        if id.isEmpty, settingKey.hasPrefix(Self.prefix) { id = String(settingKey.dropFirst(Self.prefix.count)) }
    }

    /// The field with `id`.
    public func field(_ id: String) -> Field? { formFields.first { $0.id == id } }

    /// A new field id, unique in this section: the label as a slug ("seiten-pro-tag"), "-2", "-3" … when taken.
    public func newFieldID(label: String) -> String {
        WeekPlanningText.unique(WeekPlanningText.slug(label, limit: 40), taken: Set(formFields.map(\.id)))
    }
}

/// One week's values of a form section (`plan.week.<week>.<sectionID>`).
public struct PlanFormAnswers: SettingRecord, Equatable {
    public static let prefix = SettingKeys.planFormAnswers
    public static let fieldNames: Set<String> = ["id", "week", "sectionID", "values", "note", "createdAt", "modifiedAt", "deletedAt"]

    /// What an entry says.
    public enum State: String, CaseIterable, Sendable {
        /// A value is set ("wert").
        case value = "wert"
        /// Not planned yet ("offen") – the prompt asks for "fehlt: …".
        case open = "offen"
        /// Deliberately nothing ("null") – "0".
        case nothing = "null"
    }

    /// One field's entry.
    public struct FieldValue: Equatable, Sendable {
        /// As stored ("wert", "offen", "null"; one from a newer build is kept and reads as no entry).
        public var stateText: String
        /// The value (for `value`; one entry per line for a list).
        public var value: String
        /// Fields this build doesn't know, written back unchanged.
        public var unknown: [String: JSONValue] = [:]

        static let fieldNames: Set<String> = ["state", "value"]

        public init(state: State, value: String = "") {
            stateText = state.rawValue
            self.value = state == .value ? value : ""
        }

        /// A value.
        public static func value(_ text: String) -> FieldValue { FieldValue(state: .value, value: text) }
        /// "Offen".
        public static var open: FieldValue { FieldValue(state: .open) }
        /// "0", deliberately nothing.
        public static var nothing: FieldValue { FieldValue(state: .nothing) }

        init(fields f: RecordFields) {
            stateText = f.optional("state") ?? State.value.rawValue
            value = f.text("value")
            unknown = f.object.filter { !FieldValue.fieldNames.contains($0.key) }
        }

        var object: [String: JSONValue] {
            var w = FieldWriter(object: unknown)
            w.set("state", stateText)
            w.set("value", value)
            return w.object
        }

        /// The state that counts; nil for one from a newer build (it reads as no entry).
        public var state: State? { State(rawValue: stateText) }
    }

    public var week: WeekKey
    public var sectionID: String
    /// By field id; a field without an entry takes its default.
    public var values: [String: FieldValue]
    /// The section's free text for the week.
    public var note: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var deletedAt: Date?
    public var unknown: [String: JSONValue]

    public init(week: WeekKey, sectionID: String, values: [String: FieldValue] = [:], note: String = "", createdAt: Date = Date(),
                modifiedAt: Date? = nil, deletedAt: Date? = nil) {
        self.week = week
        self.sectionID = sectionID
        self.values = values
        self.note = note
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
        self.deletedAt = deletedAt
        unknown = [:]
    }

    public init(fields object: [String: JSONValue]) {
        let f = RecordFields(object)
        let parsed = PlanSurveyAnswers.split(f.text("id"))
        week = f.week("week") ?? parsed?.week ?? PlanSurveyAnswers.unreadableWeek
        sectionID = f.optional("sectionID") ?? parsed?.rest ?? ""
        var values: [String: FieldValue] = [:]
        for (key, value) in object["values"]?.objectValue ?? [:] {
            if let fields = value.objectValue { values[key] = FieldValue(fields: RecordFields(fields)) }
        }
        self.values = values
        note = f.text("note")
        createdAt = f.date("createdAt") ?? f.date("modifiedAt") ?? Date(timeIntervalSince1970: 0)
        modifiedAt = f.date("modifiedAt") ?? createdAt
        deletedAt = f.date("deletedAt")
        unknown = PlanFormAnswers.unknownFields(in: object)
    }

    public var fields: [String: JSONValue] {
        var w = FieldWriter()
        w.set("id", id)
        w.set("week", week)
        w.set("sectionID", sectionID)
        w.object["values"] = .object(values.mapValues { JSONValue.object($0.object) })
        w.set("note", note)
        w.set("createdAt", createdAt)
        w.set("modifiedAt", modifiedAt)
        w.set("deletedAt", deletedAt)
        return w.object
    }

    public init(from decoder: Decoder) throws { try self.init(settingFrom: decoder) }
    public func encode(to encoder: Encoder) throws { try encodeSetting(to: encoder) }

    /// "<week>.<sectionID>" ("2027-W03.ziel-1"); setting it sets both.
    public var id: String {
        get { "\(week.string).\(sectionID)" }
        set {
            guard let parsed = PlanSurveyAnswers.split(newValue) else { return }
            week = parsed.week
            sectionID = parsed.rest
        }
    }

    /// The week and the section come from the key when the JSON lacks them.
    public mutating func adopt(settingKey: String) {
        guard settingKey.hasPrefix(Self.prefix), let parsed = PlanSurveyAnswers.split(String(settingKey.dropFirst(Self.prefix.count))) else { return }
        if week == PlanSurveyAnswers.unreadableWeek { week = parsed.week }
        if sectionID.isEmpty { sectionID = parsed.rest }
    }

    /// `plan.week.<week>.<sectionID>`
    public static func key(week: WeekKey, sectionID: String) -> String { "\(prefix)\(week.string).\(sectionID)" }

    /// Sets a field's entry; nil takes the default again ("Zurücksetzen").
    public mutating func set(_ fieldID: String, _ value: FieldValue?) {
        values[fieldID] = value
    }

    /// No entry and no note.
    public var isEmpty: Bool { values.isEmpty && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// The form for one week: the sections in order, each field's value with where it comes from.
public enum PlanForm {
    /// The header section.
    public static let headerID = "kopf"
    /// The one field of a built-in goal section.
    public static let changesFieldID = "aenderungen"
    /// The header's fields.
    public static let specialsFieldID = "besonderheiten"
    public static let prioritiesFieldID = "prioritaeten"
    public static let commitmentsFieldID = "zusagen"

    /// "ziel-<goalKey>" – the built-in section of an annual goal.
    public static func goalSectionID(_ goalKey: String) -> String { "ziel-" + goalKey }

    /// "Diese Woche": Besonderheiten (new each week), Wichtigste Prioritäten (carried over), Offene Zusagen (new each week).
    public static var header: PlanFormSection {
        PlanFormSection(id: headerID, title: "Diese Woche", order: 0, isHeader: true, formFields: [
            .init(id: specialsFieldID, label: "Besonderheiten", kind: .list, carry: .fresh),
            .init(id: prioritiesFieldID, label: "Wichtigste Prioritäten", kind: .list, carry: .previousWeek),
            .init(id: commitmentsFieldID, label: "Offene Zusagen", kind: .list, carry: .fresh),
        ], createdAt: Date(timeIntervalSince1970: 0))
    }

    /// The built-in section of an annual goal: its title, one field "Änderungen für diese Woche" – the person adds the rest.
    public static func goalSection(_ goal: GoalRecord, order: Int) -> PlanFormSection {
        let title = goal.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return PlanFormSection(id: goalSectionID(goal.key), title: title.isEmpty ? "Ziel \(goal.key)" : title, goalKey: goal.key,
                               order: order, formFields: [.init(id: changesFieldID, label: "Änderungen für diese Woche", kind: .text, carry: .fresh)],
                               createdAt: Date(timeIntervalSince1970: 0))
    }

    /// The header and one section per goal (by goal number), as built.
    public static func builtIn(goals: [GoalRecord]) -> [PlanFormSection] {
        let sorted = goals.enumerated().sorted { a, b in
            (Int(a.element.key) ?? 999, a.element.key, a.offset) < (Int(b.element.key) ?? 999, b.element.key, b.offset)
        }.map(\.element)
        var seen: Set<String> = []
        var result = [header]
        for goal in sorted where seen.insert(goal.key).inserted {
            result.append(goalSection(goal, order: (result.count) * 10))
        }
        return result
    }

    /// The sections to show: the built-ins, a stored record replacing the built-in with its id, then the stored ones of
    /// their own; those in the trash left out – except the header, which comes back as built. The header first, then by
    /// `order`, title.
    /// - Parameter stored: every stored record, those in the trash too (a goal section in the trash stays hidden).
    public static func sections(stored: [PlanFormSection], goals: [GoalRecord]) -> [PlanFormSection] {
        var newest: [String: PlanFormSection] = [:]
        for section in stored {
            if let current = newest[section.id], current.modifiedAt >= section.modifiedAt { continue }
            newest[section.id] = section
        }
        var result: [PlanFormSection] = []
        var seen: Set<String> = []
        for section in builtIn(goals: goals) {
            seen.insert(section.id)
            if let copy = newest[section.id] {
                if copy.deletedAt == nil { result.append(copy) } else if section.isHeader { result.append(section) }
            } else {
                result.append(section)
            }
        }
        for section in stored where !seen.contains(section.id) {
            seen.insert(section.id)
            if let copy = newest[section.id], copy.deletedAt == nil { result.append(copy) }
        }
        return result.enumerated().sorted { a, b in
            let x = a.element, y = b.element
            if x.isHeader != y.isHeader { return x.isHeader }
            return (x.order, x.title.lowercased(), a.offset) < (y.order, y.title.lowercased(), b.offset)
        }.map(\.element)
    }

    /// The sections that were deleted and can come back ("Abschnitt zurückholen" in "Kommende Woche"): the newest copy
    /// of each id when it is in the trash, never the header; the last deleted first.
    public static func deletedSections(stored: [PlanFormSection]) -> [PlanFormSection] {
        var newest: [String: PlanFormSection] = [:]
        for section in stored {
            if let current = newest[section.id], current.modifiedAt >= section.modifiedAt { continue }
            newest[section.id] = section
        }
        return newest.values.filter { $0.deletedAt != nil && !$0.isHeader && $0.id != headerID }.sorted { a, b in
            let x: Date = a.deletedAt ?? .distantPast, y: Date = b.deletedAt ?? .distantPast
            if x != y { return x > y }
            return (a.title.lowercased(), a.id) < (b.title.lowercased(), b.id)
        }
    }

    /// Where a field's value comes from.
    public enum Origin: Equatable, Sendable {
        /// Set for this week.
        case thisWeek
        /// The default: the latest earlier week's value (fields that carry over).
        case carried(from: WeekKey)
        /// "Offen" – not planned yet.
        case open
        /// "0" – deliberately nothing. (Compare with `== PlanForm.Origin.none` where an optional is around.)
        case none
        /// Nothing set and nothing to carry over.
        case empty
    }

    /// A field with its value for one week.
    public struct ResolvedField: Equatable, Sendable, Identifiable {
        public var field: PlanFormSection.Field
        /// The value (one entry per line for a list); empty for `open`, `none`, `empty`.
        public var value: String
        public var origin: Origin
        /// What the field would carry over without this week's entry, and from which week; nil when nothing.
        public var defaultValue: String?
        public var defaultWeek: WeekKey?

        public init(field: PlanFormSection.Field, value: String, origin: Origin, defaultValue: String? = nil, defaultWeek: WeekKey? = nil) {
            self.field = field
            self.value = value
            self.origin = origin
            self.defaultValue = defaultValue
            self.defaultWeek = defaultWeek
        }

        public var id: String { field.id }

        /// Something to say in the prompt (a value, "Offen" or "0").
        public var hasContent: Bool {
            if case .empty = origin { return false }
            return true
        }

        /// The chip next to the value: "wie KW51" (carried, or set to the same value), "geändert" (set to another value
        /// than the default), "Offen", "0"; nil for a value set without a default, or nothing.
        public var chip: String? {
            switch origin {
            case .carried(let week): return "wie \(week.label)"
            case .open: return "Offen"
            case .none: return "0"
            case .empty: return nil
            case .thisWeek:
                guard let defaultValue, let defaultWeek else { return nil }
                return PlanForm.same(defaultValue, value) ? "wie \(defaultWeek.label)" : "geändert"
            }
        }
    }

    /// A section with its fields resolved for one week.
    public struct ResolvedSection: Equatable, Sendable, Identifiable {
        public var section: PlanFormSection
        public var fields: [ResolvedField]
        /// The section's free text for the week.
        public var note: String

        public init(section: PlanFormSection, fields: [ResolvedField], note: String = "") {
            self.section = section
            self.fields = fields
            self.note = note
        }

        public var id: String { section.id }

        /// Something to say: a field with content or a note.
        public var hasContent: Bool {
            fields.contains(where: \.hasContent) || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// The entries of `sectionID` for `week` (the newest copy, not in the trash); nil when none.
    public static func answers(week: WeekKey, sectionID: String, in all: [PlanFormAnswers]) -> PlanFormAnswers? {
        all.filter { $0.week == week && $0.sectionID == sectionID && $0.deletedAt == nil }.max { $0.modifiedAt < $1.modifiedAt }
    }

    /// Each field of `section` for `week`: this week's entry ("wert" with a value, "offen", "null"); without one, a field
    /// that carries over takes the latest earlier week's value ("wert"); otherwise it is empty.
    /// - Parameter answers: the section's entries of every week (others are ignored).
    public static func resolve(section: PlanFormSection, week: WeekKey, answers: [PlanFormAnswers]) -> [ResolvedField] {
        let mine = answers.filter { $0.sectionID == section.id && $0.deletedAt == nil }
        let current = mine.filter { $0.week == week }.max { $0.modifiedAt < $1.modifiedAt }
        let earlier = mine.filter { $0.week < week }.enumerated().sorted { a, b in
            (a.element.week, a.element.modifiedAt) > (b.element.week, b.element.modifiedAt)
        }.map(\.element)
        return section.formFields.map { field in
            var carried: (value: String, week: WeekKey)?
            if field.carry == .previousWeek {
                for entry in earlier {
                    guard let stored = entry.values[field.id], stored.state == .value, !isBlank(stored.value) else { continue }
                    carried = (stored.value, entry.week)
                    break
                }
            }
            if let entry = current?.values[field.id], let state = entry.state {
                switch state {
                case .value:
                    if !isBlank(entry.value) {
                        return ResolvedField(field: field, value: entry.value, origin: .thisWeek, defaultValue: carried?.value,
                                             defaultWeek: carried?.week)
                    }
                case .open:
                    return ResolvedField(field: field, value: "", origin: .open, defaultValue: carried?.value, defaultWeek: carried?.week)
                case .nothing:
                    return ResolvedField(field: field, value: "", origin: .none, defaultValue: carried?.value, defaultWeek: carried?.week)
                }
            }
            if let carried {
                return ResolvedField(field: field, value: carried.value, origin: .carried(from: carried.week), defaultValue: carried.value,
                                     defaultWeek: carried.week)
            }
            return ResolvedField(field: field, value: "", origin: .empty)
        }
    }

    /// Every section resolved for `week`, in the given order, with its note.
    public static func resolve(sections: [PlanFormSection], week: WeekKey, answers: [PlanFormAnswers]) -> [ResolvedSection] {
        sections.map { section in
            ResolvedSection(section: section, fields: resolve(section: section, week: week, answers: answers),
                            note: PlanForm.answers(week: week, sectionID: section.id, in: answers)?.note ?? "")
        }
    }

    static func isBlank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The same value apart from spaces and case.
    static func same(_ a: String, _ b: String) -> Bool {
        func clean(_ text: String) -> String {
            text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        }
        return clean(a) == clean(b)
    }
}

// MARK: - The text for prompt section F

/// A questionnaire with one week's answers.
public struct FilledSurvey: Equatable, Sendable {
    public var survey: PlanSurvey
    public var answers: PlanSurveyAnswers

    public init(survey: PlanSurvey, answers: PlanSurveyAnswers) {
        self.survey = survey
        self.answers = answers
    }
}

/// What the app writes into prompt section F, under "### Mein Rückblick und Plan für KWnn:" (`PlanPrompt.text(own:)`).
public enum WeekPlanningText {
    public static let recapHeading = "#### Mein Rückblick"

    /// "#### Rückmeldung (Partner:in)"
    public static func feedbackHeading(_ respondent: String) -> String { "#### Rückmeldung (\(respondent))" }

    /// "#### Kommende Woche KW3"
    public static func comingHeading(_ week: WeekKey) -> String { "#### Kommende Woche \(week.label)" }

    /// The fixed rules above the week's statements.
    public static let rules: [String] = [
        "Regeln für diese Angaben:",
        "- Routinen, Grenzen und Tracking-Regeln bleiben, wie sie sind – es ändern sich nur die folgenden Wochenangaben.",
        "- Werte mit „(wie KW…)“ sind Standardwerte, übernommen aus der genannten Woche.",
        "- „Offen“ heißt: noch nicht geplant – in der description der week-Zeile als „fehlt: …“ nennen, nichts erfinden.",
        "- „0“ heißt: bewusst nichts – diesen Punkt in dieser Woche weglassen.",
    ]

    /// The markdown for section F: the own recap (free text first, then each answered question), the close person's
    /// feedback ("8/10 – Grund", "ja – Grund", text), then the coming week – the rules, the header's lists, one block per
    /// section ("- Cardio: 2 × (wie KW51)", "- Tennis: Offen", "- Mobilität: 0 (bewusst nichts)", the note). Unanswered
    /// questions and sections with nothing to say are left out; empty when there is nothing at all.
    /// - Parameters:
    ///   - week: the planned week.
    ///   - recap: the recap and its answers (the source week).
    ///   - feedback: the feedback and its answers (the source week).
    ///   - sections: the form resolved for `week` (`PlanForm.resolve(sections:week:answers:)`).
    public static func own(week: WeekKey, recap: FilledSurvey?, feedback: FilledSurvey?, sections: [PlanForm.ResolvedSection]) -> String {
        var blocks: [[String]] = []
        if let recap {
            let lines = answerLines(recap, freeFirst: true)
            if !lines.isEmpty { blocks.append([recapHeading] + lines) }
        }
        if let feedback {
            let lines = answerLines(feedback, freeFirst: false)
            if !lines.isEmpty {
                let respondent = [feedback.answers.respondent, feedback.survey.personLabel, PlanSurvey.defaultPersonLabel]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? PlanSurvey.defaultPersonLabel
                blocks.append([feedbackHeading(respondent)] + lines)
            }
        }
        let coming = comingLines(sections)
        if !coming.isEmpty { blocks.append([comingHeading(week)] + rules + [""] + coming) }
        return blocks.map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
    }

    /// "- Frage" and the answer indented under it, for every answered question in the questionnaire's order (the free
    /// text first in the recap), then answers to questions since removed (with the text they were asked with).
    static func answerLines(_ filled: FilledSurvey, freeFirst: Bool) -> [String] {
        var questions = filled.survey.questions
        if freeFirst, let index = questions.firstIndex(where: { $0.id == PlanSurvey.recapFreeQuestionID }), index > 0 {
            questions.insert(questions.remove(at: index), at: 0)
        }
        var asked = questions.map { (id: $0.id, text: $0.text) }
        let known = Set(asked.map(\.id))
        for id in filled.answers.answers.keys.sorted() where !known.contains(id) {
            asked.append((id: id, text: filled.answers.questionTexts[id] ?? id))
        }
        var out: [String] = []
        for question in asked {
            guard let answer = filled.answers.answer(question.id) else { continue }
            let text = clean(question.text)
            out.append("- \(text.isEmpty ? "Frage" : text)")
            out.append(contentsOf: lines(of: answer.line).map { "  " + $0 })
        }
        return out
    }

    /// The header's fields and note, then a block per section with something to say.
    static func comingLines(_ sections: [PlanForm.ResolvedSection]) -> [String] {
        var blocks: [[String]] = []
        for section in sections where section.section.isHeader && section.hasContent {
            blocks.append(fieldLines(section))
        }
        for section in sections where !section.section.isHeader && section.hasContent {
            let title = clean(section.section.title)
            blocks.append(["##### \(title.isEmpty ? "Ohne Titel" : title)"] + fieldLines(section))
        }
        var out: [String] = []
        for block in blocks {
            if !out.isEmpty { out.append("") }
            out.append(contentsOf: block)
        }
        return out
    }

    static func fieldLines(_ section: PlanForm.ResolvedSection) -> [String] {
        var out = section.fields.flatMap(fieldLines)
        let note = lines(of: section.note)
        if note.count == 1 {
            out.append("Notiz: \(note[0])")
        } else if !note.isEmpty {
            out.append("Notiz:")
            out.append(contentsOf: note)
        }
        return out
    }

    /// "- Label: Wert", "- Label: Wert (wie KW51)", a list as "- Label:" with "  - Eintrag" lines, "- Label: Offen",
    /// "- Label: 0 (bewusst nichts)"; nothing for an empty field.
    static func fieldLines(_ resolved: PlanForm.ResolvedField) -> [String] {
        let label = clean(resolved.field.label).isEmpty ? "Ohne Titel" : clean(resolved.field.label)
        var suffix = ""
        switch resolved.origin {
        case .empty: return []
        case .open: return ["- \(label): Offen"]
        case .none: return ["- \(label): 0 (bewusst nichts)"]
        case .carried(let week): suffix = " (wie \(week.label))"
        case .thisWeek: break
        }
        // Kv13: the work budget as its lines (available, units, projects, given and free).
        if resolved.field.kind == .budget {
            guard let budget = WorkBudget.decode(resolved.value) else { return [] }
            return ["- \(label)\(suffix):"] + budget.promptLines.map { line in
                let level: Int = line.prefix { $0 == " " }.count / 2
                return String(repeating: "  ", count: level + 1) + "- " + line.trimmingCharacters(in: .whitespaces)
            }
        }
        let items = lines(of: resolved.value)
        guard !items.isEmpty else { return [] }
        if resolved.field.kind == .list || items.count > 1 {
            return ["- \(label)\(suffix):"] + items.map { item in
                let bare = item.hasPrefix("- ") || item.hasPrefix("* ") || item.hasPrefix("• ") ? String(item.dropFirst(2)) : item
                return "  - \(bare)"
            }
        }
        var value = items[0]
        if resolved.field.kind == .number, let unit = resolved.field.unit?.trimmingCharacters(in: .whitespaces), !unit.isEmpty,
           !value.lowercased().hasSuffix(unit.lowercased()) {
            value += " \(unit)"
        }
        return ["- \(label): \(value)\(suffix)"]
    }

    /// The non-empty lines of a text, trimmed.
    static func lines(of text: String) -> [String] {
        text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// One line, single spaces.
    static func clean(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: Small text helpers (shared with `WeekNoteImport`)

    /// Lower case, umlauts spelled out ("ä" → "ae", "ß" → "ss"), other accents dropped.
    static func fold(_ text: String) -> String {
        var out = ""
        for character in text.lowercased() {
            switch character {
            case "ä": out += "ae"
            case "ö": out += "oe"
            case "ü": out += "ue"
            case "ß": out += "ss"
            default: out.append(character)
            }
        }
        return out.folding(options: [.diacriticInsensitive], locale: nil)
    }

    /// "Seiten pro Tag" → "seiten-pro-tag": folded, letters and digits, dashes between; "feld" when nothing is left.
    static func slug(_ text: String, limit: Int) -> String {
        var out = ""
        var dash = false
        for scalar in fold(text).unicodeScalars {
            if scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) {
                if dash, !out.isEmpty { out += "-" }
                dash = false
                out.unicodeScalars.append(scalar)
                if out.count >= limit { break }
            } else {
                dash = true
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "feld" : out
    }

    /// `base`, or "base-2", "base-3" … – the first not in `taken`.
    static func unique(_ base: String, taken: Set<String>) -> String {
        guard taken.contains(base) else { return base }
        var number = 2
        while taken.contains("\(base)-\(number)") { number += 1 }
        return "\(base)-\(number)"
    }

    /// The first match of `pattern` in `text` (case-insensitive): the whole match, then each group ("" when a group
    /// didn't take part); nil without a match.
    static func capture(_ pattern: String, in text: String) -> [String]? {
        guard let regex = RegexCache.shared.regex(pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else { return nil }
        return (0..<match.numberOfRanges).map { index in
            let part = match.range(at: index)
            guard part.location != NSNotFound, let bounds = Range(part, in: text) else { return "" }
            return String(text[bounds])
        }
    }
}

/// Compiled patterns of `WeekPlanningText.capture`, kept – a long note runs the same few patterns on every line.
final class RegexCache: @unchecked Sendable {
    static let shared = RegexCache()
    private var store: [String: NSRegularExpression] = [:]
    private let lock = NSLock()

    func regex(_ pattern: String) -> NSRegularExpression? {
        lock.lock()
        defer { lock.unlock() }
        if let regex = store[pattern] { return regex }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        store[pattern] = regex
        return regex
    }
}
