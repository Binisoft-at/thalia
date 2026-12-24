import Foundation

// Kv12 wave 3: the `meta` record of a share – the owner's name, what is shared (lines), the feedback questionnaire the
// other person answers ("Rückmeldung"), the weeks published, when the share last changed (`scopedAt`: weeks made before
// are fetched again) and when it ended. The other side shows "Geteilt beendet" when it says so or is gone after the
// device saw it once – a meta never seen is "Noch nichts da" (the owner's first upload hasn't landed yet).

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
    /// When the share last changed (`OutgoingShare.modifiedAt`: the scope, the owner's name) – a week made before it was
    /// made under the old scope and is fetched again (`isStale`). Nil from a build before it.
    public var scopedAt: Date?
    /// The share ended ("Teilen beenden").
    public var endedAt: Date?

    public init(v: Int = ShareMeta.version, ownerName: String, scopeSummary: [String] = [], survey: SharedSurvey? = nil, weeks: [WeekKey] = [],
                generatedAt: Date, scopedAt: Date? = nil, endedAt: Date? = nil) {
        self.v = v
        self.ownerName = ownerName
        self.scopeSummary = scopeSummary
        self.survey = survey
        self.weeks = weeks
        self.generatedAt = generatedAt
        self.scopedAt = scopedAt
        self.endedAt = endedAt
    }

    /// The meta of `share`: its name, scope lines, the feedback questionnaire and the weeks published (newest first).
    /// - Parameters:
    ///   - survey: the owner's "Rückmeldung" (`PlanSurvey.survey(PlanSurvey.feedbackID, stored:)`); nil: none.
    ///   - goals: the annual goals (a selection is named by their titles).
    public static func make(share: OutgoingShare, survey: PlanSurvey?, goals: [GoalRecord], weeks: [WeekKey], now: Date) -> ShareMeta {
        ShareMeta(ownerName: ShareInvite.cleanName(share.ownerName), scopeSummary: share.scope.summaryLines(goals: goals),
                  survey: survey.map(SharedSurvey.init), weeks: Array(Set(weeks)).sorted(by: >), generatedAt: now, scopedAt: share.modifiedAt,
                  endedAt: share.endedAt)
    }

    enum CodingKeys: String, CodingKey { case v, ownerName, scopeSummary, survey, weeks, generatedAt, scopedAt, endedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = c.shareInt(.v) ?? 1
        ownerName = c.shareText(.ownerName) ?? ""
        scopeSummary = c.shareTexts(.scopeSummary)
        survey = c.shareObject(SharedSurvey.self, .survey)
        weeks = Array(Set(c.shareTexts(.weeks).compactMap { WeekKey($0) })).sorted(by: >)
        generatedAt = c.shareDate(.generatedAt) ?? Date(timeIntervalSince1970: 0)
        scopedAt = c.shareDate(.scopedAt)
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
        try c.encodeIfPresent(scopedAt, forKey: .scopedAt)
        try c.encodeIfPresent(endedAt, forKey: .endedAt)
    }

    /// The share ended.
    public var isEnded: Bool { endedAt != nil }

    /// "Geteilt beendet" on the other side: the meta is missing (deleted) or says the share ended. A device that never saw
    /// a meta asks `followState(_:seenBefore:)` instead: missing then means "nothing uploaded yet".
    public static func isEnded(_ meta: ShareMeta?) -> Bool { meta?.isEnded ?? true }

    /// What the other side shows after fetching the meta.
    public enum FollowState: Equatable, Sendable {
        /// The share is there.
        case active
        /// No meta, and this device never saw one: the owner's first upload hasn't landed yet (still running, offline, not
        /// signed in to iCloud) – "Noch nichts da", never "Geteilt beendet".
        case waiting
        /// "Geteilt beendet": the meta says so, or it is gone after this device saw it (only ending deletes it).
        case ended
    }

    /// The state of a followed share after a fetch: `meta` as fetched (nil: missing), `seenBefore` whether this device has
    /// fetched a meta or a week of it before.
    public static func followState(_ meta: ShareMeta?, seenBefore: Bool) -> FollowState {
        guard let meta else { return seenBefore ? .ended : .waiting }
        return meta.isEnded ? .ended : .active
    }

    /// A week fetched before the share last changed: made under the old scope – it is dropped and fetched again.
    public func isStale(_ snapshot: SharedWeekSnapshot) -> Bool {
        guard let scopedAt else { return false }
        return snapshot.generatedAt < scopedAt
    }

    /// The share changed between two metas (its stamp or its scope lines): every week is fetched again.
    public static func scopeChanged(from old: ShareMeta?, to new: ShareMeta) -> Bool {
        guard let old else { return false }
        if old.scopeSummary != new.scopeSummary { return true }
        switch (old.scopedAt, new.scopedAt) {
        case (nil, nil): return false
        case (let a?, let b?): return abs(a.timeIntervalSince(b)) >= 0.5
        default: return true
        }
    }
}
