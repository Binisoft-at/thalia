import Foundation

// Kv13: the feedback of a close person ("Rückmeldung") can count for one annual goal – for example half of a family
// goal's week grade. The questionnaire says which goal and how much (`PlanSurvey.scoreGoalKey`, `scoreShare`); a week's
// answers give the rating, the mean of their 1–10 scores. The goal's grade becomes (1 − share) × own + share × rating,
// the rating alone when nothing else of the goal counts that week (`GoalRating.blended`, `Scorer`).
//
// Answers that come late – after the week was closed – score it again: the answers' setting key is one of the keys that
// touch a week's score (`FeedbackScore.scoredWeek(settingKey:)`, read by the store's rescoring). Changing the goal or the
// share doesn't rewrite closed weeks; it counts from the next scoring of a week on.

/// What the feedback adds to one goal's week grade.
public struct GoalRating: Equatable, Sendable {
    /// 0–10: the mean of the answered scores.
    public var value: Double
    /// 0…1: the share of the goal's grade (0.5 = half).
    public var share: Double
    /// How many scores were answered.
    public var count: Int

    public init(value: Double, share: Double, count: Int = 1) {
        self.value = min(10, max(0, value))
        self.share = FeedbackScore.clampedShare(share)
        self.count = max(0, count)
    }

    /// The goal's grade with the rating: (1 − share) × `own` + share × rating.
    public func blended(own: Double) -> Double {
        (1 - share) * own + share * value
    }
}

/// The rule behind "Rückmeldung zählt für ein Ziel".
public enum FeedbackScore {
    /// Half – what a new choice starts with.
    public static let defaultShare: Double = 0.5
    /// The shares to choose from (Einstellungen, "Fragen bearbeiten").
    public static let shares: [Double] = [0.25, 0.5, 0.75, 1]

    /// `share` within 0…1 (a non-finite value is the default).
    public static func clampedShare(_ share: Double) -> Double {
        guard share.isFinite else { return defaultShare }
        return min(1, max(0, share))
    }

    /// "50 %"
    public static func shareText(_ share: Double) -> String {
        "\(Int((clampedShare(share) * 100).rounded())) %"
    }

    /// The scores of `answers` that count: every answer with a score whose question asks for one (a question the
    /// questionnaire no longer has still counts – its answer was given to a score question).
    public static func scores(_ answers: PlanSurveyAnswers?, survey: PlanSurvey) -> [Int] {
        guard let answers, answers.deletedAt == nil else { return [] }
        return answers.answers.keys.sorted().compactMap { (id: String) -> Int? in
            guard let score = answers.answers[id]?.score else { return nil }
            if let question = survey.question(id), !question.kind.hasScore { return nil }
            return min(10, max(0, score))
        }
    }

    /// The mean of the answered scores, nil without one.
    public static func rating(_ answers: PlanSurveyAnswers?, survey: PlanSurvey) -> (value: Double, count: Int)? {
        let given: [Int] = scores(answers, survey: survey)
        guard !given.isEmpty else { return nil }
        return (Double(given.reduce(0, +)) / Double(given.count), given.count)
    }

    /// The rating for the questionnaire's goal; empty without a goal, a share or a score.
    public static func goalRatings(survey: PlanSurvey, answers: PlanSurveyAnswers?) -> [String: GoalRating] {
        let goal: String = survey.scoreGoalKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !goal.isEmpty, survey.scoreShare > 0, let rating = rating(answers, survey: survey) else { return [:] }
        return [goal: GoalRating(value: rating.value, share: survey.scoreShare, count: rating.count)]
    }

    /// The settings a week's scoring reads for this: the feedback questionnaire and the week's answers to it.
    public static func settingKeys(week: WeekKey) -> [String] {
        [PlanSurvey.prefix + PlanSurvey.feedbackID, PlanSurveyAnswers.key(week: week, surveyID: PlanSurvey.feedbackID)]
    }

    /// The feedback questionnaire as stored (or the built-in one) and `week`'s answers, read from `settings`.
    public static func goalRatings(settings: [StoredSetting], week: WeekKey) -> [String: GoalRating] {
        let surveys: [PlanSurvey] = SettingRecords.decode(PlanSurvey.self, from: settings.filter { (setting: StoredSetting) -> Bool in
            setting.key == PlanSurvey.prefix + PlanSurvey.feedbackID
        }, includeDeleted: true)
        let survey: PlanSurvey = PlanSurvey.survey(PlanSurvey.feedbackID, stored: surveys) ?? PlanSurvey.feedback
        guard !survey.scoreGoalKey.isEmpty else { return [:] }
        let answerKey: String = PlanSurveyAnswers.key(week: week, surveyID: PlanSurvey.feedbackID)
        let answers: PlanSurveyAnswers? = SettingRecords.decode(PlanSurveyAnswers.self, from: settings.filter { (setting: StoredSetting) -> Bool in
            setting.key == answerKey
        }).first
        return goalRatings(survey: survey, answers: answers)
    }

    /// The week whose score a feedback answer changes: `plan.answer.<week>.rueckmeldung`; nil for any other key.
    public static func scoredWeek(settingKey key: String) -> WeekKey? {
        let suffix: String = "." + PlanSurvey.feedbackID
        guard key.hasPrefix(PlanSurveyAnswers.prefix), key.hasSuffix(suffix) else { return nil }
        let middle: String = String(key.dropFirst(PlanSurveyAnswers.prefix.count).dropLast(suffix.count))
        guard let week = WeekKey(middle), week.string == middle else { return nil }
        return week
    }

    /// "Rückmeldung 8/10 · zählt 50 %" – the line under a goal's grade; "8,5/10" for a mean.
    public static func line(_ rating: GoalRating) -> String {
        "Rückmeldung \(Format.score(rating.value))/10 · zählt \(shareText(rating.share))"
    }
}
