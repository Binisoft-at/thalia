import Foundation
import Testing
@testable import ThaliaCore

/// Kv13: a close person's feedback counts for one goal's week grade.
@Suite("Kv13 feedback score")
struct Kv13FeedbackScoreTests {
    let week = WeekKey(year: 2027, week: 2)
    var monday: DayKey { week.monday }

    let goals = [GoalRecord(key: "1", title: "Gesundheit"), GoalRecord(key: "2", title: "Miteinander")]
    let categories = [
        CategoryRecord(key: "1.1", goalKey: "1", title: "Bewegung"),
        CategoryRecord(key: "2.1", goalKey: "2", title: "Zeit füreinander"),
    ]

    func kv13Items(_ category: String, count: Int = 10) -> [ItemRecord] {
        (1...count).map {
            ItemRecord(week: week, code: "\(category)-\($0)", categoryKey: category, position: $0, title: "Punkt \($0)", days: .everyDay)
        }
    }

    /// `done` of ten items ✓ on Monday, the rest ✗ – every other day N/A, so the category's week is Monday's score.
    func kv13Marks(_ category: String, done: Int) -> [String: Mark] {
        var result: [String: Mark] = [:]
        for n in 1...10 {
            result[WeekData.markKey("\(category)-\(n)", monday)] = n <= done ? .done : .missed
            for day in week.days where day != monday { result[WeekData.markKey("\(category)-\(n)", day)] = .notApplicable }
        }
        return result
    }

    func kv13MarkRecords(_ category: String, done: Int) -> [MarkRecord] {
        (1...10).flatMap { (n: Int) -> [MarkRecord] in
            week.days.map { (day: DayKey) -> MarkRecord in
                let mark: Mark = day != monday ? .notApplicable : (n <= done ? .done : .missed)
                return MarkRecord(week: week, itemCode: "\(category)-\(n)", day: day, mark: mark)
            }
        }
    }

    func kv13Survey(goal: String = "2", share: Double = 0.5) -> PlanSurvey {
        var survey = PlanSurvey.feedback
        survey.scoreGoalKey = goal
        survey.scoreShare = share
        return survey
    }

    func kv13Answers(_ scores: [String: Int], text: [String: String] = [:]) -> PlanSurveyAnswers {
        var answers: [String: PlanSurveyAnswers.Answer] = [:]
        for (id, score) in scores { answers[id] = PlanSurveyAnswers.Answer(score: score) }
        for (id, value) in text { answers[id] = PlanSurveyAnswers.Answer(text: value) }
        return PlanSurveyAnswers(week: week, surveyID: PlanSurvey.feedbackID, respondent: "Partner:in", answers: answers, source: .shared)
    }

    // MARK: Rating

    @Test func ratingIsTheMeanOfTheScoresOnly() throws {
        let survey = PlanSurvey(id: PlanSurvey.feedbackID, title: "Rückmeldung", audience: .person, questions: [
            PlanSurvey.Question(id: "a", text: "Wie lief die Woche?", kind: .scale10Reason),
            PlanSurvey.Question(id: "b", text: "Wie gut war die Zeit zusammen?", kind: .scale10),
            PlanSurvey.Question(id: "c", text: "Was war schön?", kind: .text),
        ])
        let answers = kv13Answers(["a": 8, "b": 7], text: ["c": "Der Ausflug am Samstag."])
        let rating = try #require(FeedbackScore.rating(answers, survey: survey))
        #expect(rating.value == 7.5)
        #expect(rating.count == 2)
    }

    @Test func aScoreOnATextQuestionDoesNotCount() {
        let survey = PlanSurvey(id: PlanSurvey.feedbackID, title: "Rückmeldung", audience: .person, questions: [
            PlanSurvey.Question(id: "c", text: "Was war schön?", kind: .text),
        ])
        #expect(FeedbackScore.rating(kv13Answers(["c": 3]), survey: survey) == nil)
        #expect(FeedbackScore.rating(nil, survey: survey) == nil)
    }

    @Test func noGoalOrNoShareMeansNoRating() {
        let answers = kv13Answers(["zufrieden": 8])
        #expect(FeedbackScore.goalRatings(survey: PlanSurvey.feedback, answers: answers).isEmpty)
        #expect(FeedbackScore.goalRatings(survey: kv13Survey(share: 0), answers: answers).isEmpty)
        #expect(FeedbackScore.goalRatings(survey: kv13Survey(), answers: nil).isEmpty)
        let ratings = FeedbackScore.goalRatings(survey: kv13Survey(), answers: answers)
        #expect(ratings == ["2": GoalRating(value: 8, share: 0.5, count: 1)])
    }

    @Test func deletedAnswersDoNotCount() {
        var answers = kv13Answers(["zufrieden": 8])
        answers.deletedAt = Date(timeIntervalSince1970: 100)
        #expect(FeedbackScore.goalRatings(survey: kv13Survey(), answers: answers).isEmpty)
    }

    // MARK: Scoring

    @Test func halfOfTheGoalGradeIsTheFeedback() {
        var data = WeekData(week: week, goals: goals, categories: categories, items: kv13Items("1.1") + kv13Items("2.1"),
                            marks: kv13Marks("1.1", done: 10).merging(kv13Marks("2.1", done: 6)) { a, _ in a })
        #expect(Scorer.score(data).goalWeek["2"]?.score == 6)
        data.goalRatings = ["2": GoalRating(value: 8, share: 0.5)]
        let score = Scorer.score(data)
        #expect(score.goalWeek["2"]?.score == 7)
        #expect(score.goalWeek["2"]?.own == 6)
        #expect(score.goalWeek["2"]?.rating?.value == 8)
        #expect(score.goalWeek["1"]?.rating == nil)
        #expect(score.overall == 8.5)
        #expect(score.goalsScored == 2)
    }

    @Test func aQuarterShareWeighsAQuarter() {
        var data = WeekData(week: week, goals: [goals[1]], categories: [categories[1]], items: kv13Items("2.1"),
                            marks: kv13Marks("2.1", done: 4))
        data.goalRatings = ["2": GoalRating(value: 8, share: 0.25)]
        #expect(Scorer.score(data).goalWeek["2"]?.score == 5)
    }

    @Test func theFeedbackAloneGradesAGoalWithNothingElseThatWeek() {
        var data = WeekData(week: week, goals: goals, categories: categories, items: kv13Items("1.1"),
                            marks: kv13Marks("1.1", done: 10))
        #expect(Scorer.score(data).goalWeek["2"]?.score == nil)
        data.goalRatings = ["2": GoalRating(value: 9, share: 0.5)]
        let score = Scorer.score(data)
        #expect(score.goalWeek["2"]?.score == 9)
        #expect(score.goalWeek["2"]?.own == nil)
        #expect(score.overall == 9.5)
        #expect(score.isComplete)
    }

    @Test func anOpenGoalStaysOpen() {
        // Monday's items of "2.1" without marks: the category has no score yet, the goal stays open.
        var marks = kv13Marks("1.1", done: 10)
        for day in week.days where day != monday {
            for n in 1...10 { marks[WeekData.markKey("2.1-\(n)", day)] = .notApplicable }
        }
        var data = WeekData(week: week, goals: goals, categories: categories, items: kv13Items("1.1") + kv13Items("2.1"), marks: marks)
        data.goalRatings = ["2": GoalRating(value: 9, share: 0.5)]
        let score = Scorer.score(data)
        #expect(score.goalWeek["2"]?.score == nil)
        #expect(score.goalWeek["2"]?.rating == nil)
        #expect(score.overall == 10)
    }

    @Test func anExcusedGoalGetsNoGradeFromTheFeedback() {
        var data = WeekData(week: week, goals: goals, categories: categories, items: kv13Items("1.1") + kv13Items("2.1"),
                            marks: kv13Marks("1.1", done: 10), excusedDays: Set(week.days))
        data.goalRatings = ["2": GoalRating(value: 9, share: 0.5)]
        let score = Scorer.score(data)
        #expect(score.isExcused)
        #expect(score.overall == nil)
        #expect(score.goalsScored <= score.goalsTotal || score.goalsTotal == 0)
    }

    @Test func theReportScoresWithTheFeedbackToo() {
        var input = WeekReportInput(week: WeekRecord(week: week), goals: goals, categories: categories,
                                    items: kv13Items("1.1") + kv13Items("2.1"), measures: [],
                                    marks: kv13MarkRecords("1.1", done: 10) + kv13MarkRecords("2.1", done: 6),
                                    isClosed: true, today: week.days[6])
        #expect(Scorer.score(input.weekData).goalWeek["2"]?.score == 6)
        input.goalRatings = ["2": GoalRating(value: 8, share: 0.5)]
        #expect(Scorer.score(input.weekData).goalWeek["2"]?.score == 7)
    }

    // MARK: Records and keys

    @Test func theQuestionnaireKeepsItsGoalAndShare() throws {
        let survey = kv13Survey(goal: "2", share: 0.75)
        let again = try #require(PlanSurvey(settingValue: survey.settingValue, key: survey.settingKey))
        #expect(again.scoreGoalKey == "2")
        #expect(again.scoreShare == 0.75)
        // Without a goal nothing new is written – the record stays what older builds wrote.
        let object = try #require(JSONText.object(PlanSurvey.feedback.settingValue))
        #expect(object["scoreGoal"] == nil)
        #expect(object["scoreShare"] == nil)
    }

    @Test func aShareOutsideTheRangeIsClamped() throws {
        let survey = try #require(PlanSurvey(settingValue: #"{"v":1,"id":"rueckmeldung","title":"R","scoreGoal":"2","scoreShare":3}"#))
        #expect(survey.scoreShare == 1)
        #expect(FeedbackScore.shareText(0.5) == "50 %")
        #expect(FeedbackScore.line(GoalRating(value: 7.5, share: 0.5)) == "Rückmeldung 7,5/10 · zählt 50 %")
    }

    @Test func ratingsAreReadFromTheStoredSettings() {
        let survey = kv13Survey()
        let answers = kv13Answers(["zufrieden": 6, "kontakt": 10])
        let other = PlanSurveyAnswers(week: week.adding(weeks: -1), surveyID: PlanSurvey.feedbackID, answers: ["zufrieden": PlanSurveyAnswers.Answer(score: 2)])
        let settings: [StoredSetting] = [survey].map { StoredSetting(key: $0.settingKey, value: $0.settingValue) }
            + [answers, other].map { StoredSetting(key: $0.settingKey, value: $0.settingValue) }
        // "kontakt" is a yes/no question: its score doesn't count.
        #expect(FeedbackScore.goalRatings(settings: settings, week: week) == ["2": GoalRating(value: 6, share: 0.5, count: 1)])
        #expect(FeedbackScore.settingKeys(week: week) == ["plan.survey.rueckmeldung", "plan.answer.2027-W02.rueckmeldung"])
    }

    @Test func onlyFeedbackAnswersTouchAWeeksScore() {
        #expect(FeedbackScore.scoredWeek(settingKey: "plan.answer.2027-W02.rueckmeldung") == week)
        #expect(FeedbackScore.scoredWeek(settingKey: "plan.answer.2027-W02.rueckblick") == nil)
        #expect(FeedbackScore.scoredWeek(settingKey: "plan.survey.rueckmeldung") == nil)
        #expect(FeedbackScore.scoredWeek(settingKey: "plan.answer.KW2.rueckmeldung") == nil)
    }
}
