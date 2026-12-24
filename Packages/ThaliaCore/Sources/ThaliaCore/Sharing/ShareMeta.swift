import Foundation

// Kv12 wave 3: the `meta` record of a share – the owner's name, what is shared (lines), the feedback questionnaire the
// other person answers ("Rückmeldung"), the weeks published and when the share ended. The other side shows "Geteilt
// beendet" when it is missing or ended.

/// A questionnaire as the other person gets it: ids, texts and kinds of the questions only.
public struct SharedSurvey: Codable, Equatable, Sendable {
    /// One question.
    public struct Question: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var text: String
        /// As written ("scale10Reason" …; one from a newer build reads as text, `kind`).
        public var kindText: String

        public init(id: String, text: String, kind: PlanSurvey.QuestionKind = .text) {
            self.id = id
            self.text = text
            kindText = kind.rawValue
        }

        enum CodingKeys: String, CodingKey { case id, text, kind }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = c.shareText(.id) ?? ""
            text = c.shareText(.text) ?? ""
            kindText = c.shareText(.kind) ?? PlanSurvey.QuestionKind.text.rawValue
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(text, forKey: .text)
            try c.encode(kindText, forKey: .kind)
        }

        /// The kind that counts: an unknown one is text.
        public var kind: PlanSurvey.QuestionKind { PlanSurvey.QuestionKind(rawValue: kindText) ?? .text }
    }

    public var id: String
    public var title: String
    public var questions: [Question]

    public init(id: String = PlanSurvey.feedbackID, title: String, questions: [Question]) {
        self.id = id
        self.title = title
        self.questions = questions
    }

    /// The questions of `survey` (the owner's "Rückmeldung"), without empty ones.
    public init(_ survey: PlanSurvey) {
        id = survey.id
        title = survey.title
        questions = survey.questions.filter { !$0.id.isEmpty && !WeekPlanningText.clean($0.text).isEmpty }.map {
            Question(id: $0.id, text: ShareClamp.text(WeekPlanningText.clean($0.text), limit: 500), kind: $0.kind)
        }
    }

    enum CodingKeys: String, CodingKey { case id, title, questions }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.shareText(.id) ?? PlanSurvey.feedbackID
        title = c.shareText(.title) ?? ""
        questions = c.shareList(Question.self, .questions).filter { !$0.id.isEmpty }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(questions, forKey: .questions)
    }

    /// As a `PlanSurvey` (audience "person") – the other person's form uses the same answer rules.
    public var planSurvey: PlanSurvey {
        PlanSurvey(id: id, title: title, audience: .person, questions: questions.map { PlanSurvey.Question(id: $0.id, text: $0.text, kind: $0.kind) },
                   order: 1, createdAt: Date(timeIntervalSince1970: 0))
    }

    /// The question with `id`.
    public func question(_ id: String) -> Question? { questions.first { $0.id == id } }
}

/// The `meta` record of a share, payload `v: 1`.
public struct ShareMeta: SharePayload, Equatable {
    public static let version = 1

    public var v: Int
    public var ownerName: String
    /// What is shared, one line each (`ShareScope.summaryLines`).
    public var scopeSummary: [String]
    /// The questionnaire the other person answers; nil: none.
    public var survey: SharedSurvey?
    /// The week records published, newest first.
    public var weeks: [WeekKey]
    public var generatedAt: Date
    /// The share ended ("Teilen beenden").
    public var endedAt: Date?

    public init(v: Int = ShareMeta.version, ownerName: String, scopeSummary: [String] = [], survey: SharedSurvey? = nil, weeks: [WeekKey] = [],
                generatedAt: Date, endedAt: Date? = nil) {
        self.v = v
        self.ownerName = ownerName
        self.scopeSummary = scopeSummary
        self.survey = survey
        self.weeks = weeks
        self.generatedAt = generatedAt
        self.endedAt = endedAt
    }

    /// The meta of `share`: its name, scope lines, the feedback questionnaire and the weeks published (newest first).
    /// - Parameters:
    ///   - survey: the owner's "Rückmeldung" (`PlanSurvey.survey(PlanSurvey.feedbackID, stored:)`); nil: none.
    ///   - goals: the annual goals (a selection is named by their titles).
    public static func make(share: OutgoingShare, survey: PlanSurvey?, goals: [GoalRecord], weeks: [WeekKey], now: Date) -> ShareMeta {
        ShareMeta(ownerName: ShareInvite.cleanName(share.ownerName), scopeSummary: share.scope.summaryLines(goals: goals),
                  survey: survey.map(SharedSurvey.init), weeks: Array(Set(weeks)).sorted(by: >), generatedAt: now, endedAt: share.endedAt)
    }

    enum CodingKeys: String, CodingKey { case v, ownerName, scopeSummary, survey, weeks, generatedAt, endedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = c.shareInt(.v) ?? 1
        ownerName = c.shareText(.ownerName) ?? ""
        scopeSummary = c.shareTexts(.scopeSummary)
        survey = c.shareObject(SharedSurvey.self, .survey)
        weeks = Array(Set(c.shareTexts(.weeks).compactMap { WeekKey($0) })).sorted(by: >)
        generatedAt = c.shareDate(.generatedAt) ?? Date(timeIntervalSince1970: 0)
        endedAt = c.shareDate(.endedAt)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ShareMeta.version, forKey: .v)
        try c.encode(ownerName, forKey: .ownerName)
        try c.encode(scopeSummary, forKey: .scopeSummary)
        try c.encodeIfPresent(survey, forKey: .survey)
        try c.encode(weeks.map(\.string), forKey: .weeks)
        try c.encode(generatedAt, forKey: .generatedAt)
        try c.encodeIfPresent(endedAt, forKey: .endedAt)
    }

    /// The share ended.
    public var isEnded: Bool { endedAt != nil }

    /// "Geteilt beendet" on the other side: the meta is missing (deleted) or says the share ended.
    public static func isEnded(_ meta: ShareMeta?) -> Bool { meta?.isEnded ?? true }
}
