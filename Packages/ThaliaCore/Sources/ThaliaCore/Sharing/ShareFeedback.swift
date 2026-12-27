import Foundation

// Kv12 wave 3: the other person's "Rückmeldung" for a week (`fb-<week>`). It answers the owner's questionnaire from
// `meta` and lands in the owner's Thalia as `PlanSurveyAnswers(week, surveyID: "rueckmeldung", respondent: <name>,
// source: .shared)` – step 3 of "Woche mit Thalia planen" reads it like answers given on the device. What comes from the
// other person's device is bound to the owner's side first (`validated(survey:slotWeek:)`): only the "Rückmeldung" of the
// fetched `fb-<week>` slot, only the owner's questions with the owner's question texts. Merging never overwrites answers
// the owner already has for that week from their own device (`.here`, also in the trash) or from someone else: those
// come back as `.offer` ("Von <Name> erhalten – übernehmen?").

/// One week's feedback of the other person, payload `v: 1`.
public struct ShareFeedback: SharePayload, Equatable {
    public static let version = 1
    /// An answer text is kept to this many characters.
    public static let textLimit = 2000

    /// One answer: a score (0–10), a yes/no, a text (the reason next to them, or the answer itself).
    public struct Answer: Codable, Equatable, Sendable {
        public var score: Int?
        public var yes: Bool?
        public var text: String

        public init(score: Int? = nil, yes: Bool? = nil, text: String = "") {
            self.score = score.map { min(10, max(0, $0)) }
            self.yes = yes
            self.text = ShareClamp.text(text.trimmingCharacters(in: .whitespacesAndNewlines), limit: ShareFeedback.textLimit)
        }

        public init(_ answer: PlanSurveyAnswers.Answer) {
            self.init(score: answer.score, yes: answer.yes, text: answer.text)
        }

        enum CodingKeys: String, CodingKey { case score, yes, text }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(score: c.shareInt(.score), yes: c.shareBool(.yes), text: c.shareText(.text) ?? "")
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(score, forKey: .score)
            try c.encodeIfPresent(yes, forKey: .yes)
            try c.encode(text, forKey: .text)
        }

        /// As the owner's answer.
        public var planAnswer: PlanSurveyAnswers.Answer { PlanSurveyAnswers.Answer(score: score, yes: yes, text: text) }

        /// Nothing given.
        public var isEmpty: Bool { planAnswer.isEmpty }
    }

    public var v: Int
    public var week: WeekKey
    /// The questionnaire answered ("rueckmeldung").
    public var surveyID: String
    /// The other person's name ("Dein Name für Rückmeldungen").
    public var fromName: String
    /// By question id; empty answers are left out.
    public var answers: [String: Answer]
    /// The question texts as asked, by question id.
    public var questionTexts: [String: String]
    public var sentAt: Date

    public init(v: Int = ShareFeedback.version, week: WeekKey, surveyID: String = PlanSurvey.feedbackID, fromName: String,
                answers: [String: Answer], questionTexts: [String: String] = [:], sentAt: Date) {
        self.v = v
        self.week = week
        self.surveyID = surveyID.isEmpty ? PlanSurvey.feedbackID : surveyID
        self.fromName = ShareInvite.cleanName(fromName)
        let given = answers.filter { !$0.value.isEmpty }
        self.answers = given
        self.questionTexts = questionTexts.filter { given[$0.key] != nil }.mapValues { ShareClamp.text($0, limit: 500) }
        self.sentAt = sentAt
    }

    /// The other person's answers to the owner's questionnaire (from `meta`): the texts as asked, empty answers left out.
    public init(week: WeekKey, survey: SharedSurvey, fromName: String, answers: [String: PlanSurveyAnswers.Answer], sentAt: Date) {
        var given: [String: Answer] = [:]
        var texts: [String: String] = [:]
        for question in survey.questions {
            guard let answer = answers[question.id], !answer.isEmpty else { continue }
            given[question.id] = Answer(answer)
            texts[question.id] = question.text
        }
        self.init(week: week, surveyID: survey.id, fromName: fromName, answers: given, questionTexts: texts, sentAt: sentAt)
    }

    /// The feedback in stored answers (the way back: the other person's device keeps what it sent).
    public init(_ answers: PlanSurveyAnswers, fromName: String? = nil, sentAt: Date) {
        var given: [String: Answer] = [:]
        for (id, answer) in answers.answers where !answer.isEmpty { given[id] = Answer(answer) }
        self.init(week: answers.week, surveyID: answers.surveyID, fromName: fromName ?? answers.respondent, answers: given,
                  questionTexts: answers.questionTexts, sentAt: sentAt)
    }

    enum CodingKeys: String, CodingKey { case v, week, surveyID, fromName, answers, questionTexts, sentAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let week = c.shareWeek(.week) else {
            throw DecodingError.dataCorruptedError(forKey: .week, in: c, debugDescription: "No week")
        }
        var answers: [String: Answer] = [:]
        for (id, value) in c.shareValue(.answers)?.objectValue ?? [:] {
            guard let object = value.objectValue else { continue }
            let fields = RecordFields(object)
            answers[id] = Answer(score: fields.number("score").flatMap { abs($0) < 1e9 ? Int($0.rounded()) : nil }, yes: fields.bool("yes"),
                                 text: fields.text("text"))
        }
        self.init(v: c.shareInt(.v) ?? 1, week: week, surveyID: c.shareText(.surveyID) ?? PlanSurvey.feedbackID,
                  fromName: c.shareText(.fromName) ?? "", answers: answers, questionTexts: c.shareTextMap(.questionTexts),
                  sentAt: c.shareDate(.sentAt) ?? Date(timeIntervalSince1970: 0))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ShareFeedback.version, forKey: .v)
        try c.encode(week.string, forKey: .week)
        try c.encode(surveyID, forKey: .surveyID)
        try c.encode(fromName, forKey: .fromName)
        try c.encode(answers, forKey: .answers)
        try c.encode(questionTexts, forKey: .questionTexts)
        try c.encode(sentAt, forKey: .sentAt)
    }

    /// At least one answer.
    public var hasAnswers: Bool { answers.values.contains { !$0.isEmpty } }

    /// The feedback signed with the owner's own label of the share it came through (`OutgoingShare.partnerLabel`) instead
    /// of the name its sender chose – so a second invitee who signs as "Sam" can't replace Sam's answers. An empty label
    /// keeps the sender's name ("Jemand" when that is empty too).
    public func signed(as label: String) -> ShareFeedback {
        let name = ShareInvite.cleanName(label)
        guard !name.isEmpty else { return self }
        var copy = self
        copy.fromName = name
        return copy
    }

    /// Who sent it and when – for "Von <Name> erhalten – übernehmen?" dismissed once (the App remembers it).
    public var fingerprint: String { "\(week.string)|\(surveyID)|\(fromName)|\(JSONText.timestamp(sentAt))" }

    /// The feedback as the owner's side takes it – nil unless it answers the owner's "Rückmeldung"
    /// (`PlanSurvey.feedbackID`) for the week of the `fb-<week>` slot it was fetched from. What the other person's device
    /// wrote is never trusted beyond that: only answers to questions of the owner's questionnaire are kept, each only as
    /// far as its question takes it (a score for a 1–10 question, ja/nein for a yes/no question, the text), with the
    /// question texts of the owner's questionnaire – never the sender's. Nil, too, when no answer is left.
    /// - Parameters:
    ///   - survey: the owner's "Rückmeldung" (`PlanSurvey.survey(PlanSurvey.feedbackID, stored:) ?? PlanSurvey.feedback`).
    ///   - slotWeek: the week of the `fb-<week>` slot that was fetched.
    public func validated(survey: PlanSurvey, slotWeek: WeekKey) -> ShareFeedback? {
        guard week == slotWeek, surveyID == PlanSurvey.feedbackID, survey.id == PlanSurvey.feedbackID else { return nil }
        var kept: [String: Answer] = [:]
        var texts: [String: String] = [:]
        for question in SharedSurvey(survey).questions {
            guard let answer = answers[question.id] else { continue }
            let fitted = Answer(score: question.kind.hasScore ? answer.score : nil, yes: question.kind.hasYesNo ? answer.yes : nil,
                                text: answer.text)
            guard !fitted.isEmpty else { continue }
            kept[question.id] = fitted
            texts[question.id] = question.text
        }
        guard !kept.isEmpty else { return nil }
        return ShareFeedback(week: week, surveyID: PlanSurvey.feedbackID, fromName: fromName, answers: kept, questionTexts: texts,
                             sentAt: sentAt)
    }

    /// As the owner's record: `PlanSurveyAnswers(week, "rueckmeldung", respondent: fromName, source: .shared)`, created
    /// when it was sent, changed `now` – of what `validated(survey:slotWeek:)` keeps; nil when it keeps nothing.
    public func planSurveyAnswers(survey: PlanSurvey, slotWeek: WeekKey, now: Date) -> PlanSurveyAnswers? {
        validated(survey: survey, slotWeek: slotWeek)?.record(now: now)
    }

    /// The record of the feedback as it is, unchecked – only for feedback that went through `validated(survey:slotWeek:)`.
    func record(now: Date) -> PlanSurveyAnswers {
        var record = PlanSurveyAnswers(week: week, surveyID: PlanSurvey.feedbackID, respondent: fromName, source: .shared, createdAt: sentAt,
                                       modifiedAt: now)
        for (id, answer) in answers where !answer.isEmpty {
            record.answers[id] = answer.planAnswer
            record.questionTexts[id] = questionTexts[id] ?? id
        }
        return record
    }

    // MARK: Merging

    /// What to do with fetched feedback.
    public enum Merge: Equatable, Sendable {
        /// Save it (`PlanSurveyAnswers`, `source: .shared`) – nothing would be lost.
        case store(PlanSurveyAnswers)
        /// Answers for that week are there already (given on the device, or by someone else, also in the trash): ask
        /// first – "Von <Name> erhalten – übernehmen?"; accepting saves this record.
        case offer(PlanSurveyAnswers)
        /// Nothing new (the same answers, older than what is stored, empty), or not for the owner's "Rückmeldung" of
        /// the fetched week (`validated(survey:slotWeek:)`).
        case unchanged
    }

    /// The merge rule, after `validated(survey:slotWeek:)`: answers given on the device (`.here`) are never overwritten,
    /// and neither are someone else's shared answers – both give `.offer`. The same person's earlier feedback is replaced
    /// by a newer one. A record in the trash stays there unless the feedback was sent after it was deleted; then the
    /// same person's (or anyone's shared) answers are replaced, the owner's own (`.here`, still restorable in "Zuletzt
    /// gelöscht") are only offered.
    /// - Parameters:
    ///   - existing: the stored `plan.answer.<slotWeek>.rueckmeldung` (newest copy, also one in the trash); nil: none.
    ///   - survey: the owner's "Rückmeldung" (`PlanSurvey.survey(PlanSurvey.feedbackID, stored:) ?? PlanSurvey.feedback`).
    ///   - slotWeek: the week of the `fb-<week>` slot that was fetched.
    public func merge(into existing: PlanSurveyAnswers?, survey: PlanSurvey, slotWeek: WeekKey, now: Date) -> Merge {
        guard let feedback = validated(survey: survey, slotWeek: slotWeek) else { return .unchanged }
        let record = feedback.record(now: now)
        guard let existing else { return .store(record) }
        // Another week's or questionnaire's record is not the one this feedback would replace.
        guard existing.settingKey == record.settingKey else { return .unchanged }
        if let deleted = existing.deletedAt {
            guard sentAt > deleted else { return .unchanged }
            return existing.source == .shared ? .store(record) : .offer(record)
        }
        guard existing.hasAnswers else { return .store(record) }
        let same = ShareFeedback.sameAnswers(existing, record)
        switch existing.source {
        case .here:
            return same ? .unchanged : .offer(record)
        case .shared:
            guard ShareFeedback.samePerson(existing.respondent, fromName) else { return same ? .unchanged : .offer(record) }
            if same { return .unchanged }
            return sentAt > existing.createdAt ? .store(record) : .unchanged
        }
    }

    /// The same answers apart from spaces at the ends and fields of newer builds.
    static func sameAnswers(_ a: PlanSurveyAnswers, _ b: PlanSurveyAnswers) -> Bool {
        func given(_ answers: PlanSurveyAnswers) -> [String: [String]] {
            var result: [String: [String]] = [:]
            for (id, answer) in answers.answers where !answer.isEmpty {
                result[id] = [answer.score.map(String.init) ?? "", answer.yes.map { $0 ? "ja" : "nein" } ?? "",
                              answer.text.trimmingCharacters(in: .whitespacesAndNewlines)]
            }
            return result
        }
        return given(a) == given(b)
    }

    /// The same person: the names alike apart from spaces and capitals.
    public static func samePerson(_ a: String, _ b: String) -> Bool {
        WeekPlanningText.clean(a).lowercased() == WeekPlanningText.clean(b).lowercased()
    }
}

// MARK: - The weeks the other person answers for

/// "Rückmeldung geben" on the other side: the owner's running week (the newest shared one) and the week before – the
/// owner's device fetches feedback for exactly these (`SharePublishPlan.feedbackSlots`).
public enum ShareFeedbackWeeks {
    /// The running week and the week before, newest first.
    public static func slots(newest: WeekKey) -> [WeekKey] {
        SharePublishPlan.feedbackSlots(currentWeek: newest).compactMap { $0.week }
    }

    /// The week offered first: the week before while it is closed, has no feedback from this device yet and the running
    /// week has no closed day (the owner closes and plans at the weekend; the answer comes on Monday) – else the running week.
    /// - Parameters:
    ///   - newest: the owner's running week.
    ///   - previous: the week before as shared (nil: not fetched).
    ///   - current: the running week as shared.
    ///   - sent: the weeks this device sent feedback for.
    public static func suggested(newest: WeekKey, previous: SharedWeekSnapshot?, current: SharedWeekSnapshot?, sent: [WeekKey]) -> WeekKey {
        let before = newest.adding(weeks: -1)
        guard let previous, previous.week == before, previous.isClosed, !sent.contains(before) else { return newest }
        let currentStarted = current.map { (week: SharedWeekSnapshot) -> Bool in week.days.contains { $0.closed } } ?? false
        return currentStarted ? newest : before
    }
}
