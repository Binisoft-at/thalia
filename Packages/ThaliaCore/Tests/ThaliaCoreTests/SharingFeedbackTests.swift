import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 3: the other person's "Rückmeldung" – built from the owner's questionnaire, the JSON round trip, the way
// into `PlanSurveyAnswers` (source "geteilt") and back, and the merge rule: answers given on the device, or someone
// else's, are never overwritten (`.offer`). Neutral sample text only.

enum ShrFeedbackFixture {
    static let week = WeekKey(year: 2027, week: 2)
    static let sent = Date(timeIntervalSince1970: 1_799_000_000)
    static let now = Date(timeIntervalSince1970: 1_799_100_000)
    static let survey = SharedSurvey(PlanSurvey.feedback)

    static func feedback(from name: String = "Sam", score: Int = 8, sentAt: Date = sent) -> ShareFeedback {
        ShareFeedback(week: week, survey: survey, fromName: name, answers: [
            "zufrieden": .init(score: score, text: "Schöne Abende"),
            "gemeinsam": .init(yes: true),
            "wunsch": .init(text: "Mehr Spaziergänge"),
            "besser": .init(),
            "unbekannt": .init(text: "nicht gefragt"),
        ], sentAt: sentAt)
    }

    static func here(_ text: String = "Selbst eingetragen", at date: Date = sent) -> PlanSurveyAnswers {
        var record = PlanSurveyAnswers(week: week, surveyID: PlanSurvey.feedbackID, respondent: "Partner:in", source: .here, createdAt: date)
        record.set(.init(text: text), for: PlanSurvey.feedback.questions[3])
        return record
    }
}

@Suite("Kv12 sharing: feedback")
struct SharingFeedbackTests {
    @Test func feedbackAnswersTheOwnersQuestions() throws {
        let feedback = ShrFeedbackFixture.feedback()
        #expect(feedback.v == 1 && feedback.week == ShrFeedbackFixture.week && feedback.surveyID == "rueckmeldung" && feedback.fromName == "Sam")
        // Only answered questions of the questionnaire, with the texts as asked.
        #expect(Set(feedback.answers.keys) == ["zufrieden", "gemeinsam", "wunsch"] && feedback.hasAnswers)
        #expect(feedback.questionTexts["zufrieden"] == "Wie zufrieden warst du diese Woche mit mir?" && feedback.questionTexts["besser"] == nil)
        #expect(feedback.answers["zufrieden"] == .init(score: 8, text: "Schöne Abende"))
        #expect(try ShareFeedback.decode(try feedback.jsonData()) == feedback)
        // Scores stay within 0–10, texts are trimmed and kept short.
        let wild = ShareFeedback.Answer(score: 14, text: "  " + String(repeating: "a", count: 3000) + " ")
        #expect(wild.score == 10 && wild.text.count == ShareFeedback.textLimit && wild.text.hasSuffix("…"))
        #expect(ShareFeedback.Answer(score: -3).score == 0)
    }

    @Test func toPlanSurveyAnswersAndBack() throws {
        let feedback = ShrFeedbackFixture.feedback()
        let record = feedback.planSurveyAnswers(now: ShrFeedbackFixture.now)
        #expect(record.week == ShrFeedbackFixture.week && record.surveyID == PlanSurvey.feedbackID && record.respondent == "Sam")
        #expect(record.source == .shared && record.sourceText == "geteilt" && record.createdAt == ShrFeedbackFixture.sent)
        #expect(record.modifiedAt == ShrFeedbackFixture.now && record.settingKey == "plan.answer.2027-W02.rueckmeldung")
        #expect(record.answer("zufrieden")?.line == "8/10 – Schöne Abende" && record.answer("gemeinsam")?.yes == true)
        #expect(record.questionTexts["wunsch"] == "Was wünschst du dir konkret von mir für nächste Woche?")
        // The planning's text reads it like answers given on the device.
        let text = WeekPlanningText.own(week: ShrFeedbackFixture.week.adding(weeks: 1), recap: nil,
                                        feedback: FilledSurvey(survey: PlanSurvey.feedback, answers: record), sections: [])
        #expect(text.hasPrefix("#### Rückmeldung (Sam)") && text.contains("  8/10 – Schöne Abende"))
        // And back: the stored answers as feedback again.
        let back = ShareFeedback(record, sentAt: ShrFeedbackFixture.sent)
        #expect(back == feedback)
        #expect(feedback.fingerprint == "2027-W02|rueckmeldung|Sam|\(JSONText.timestamp(ShrFeedbackFixture.sent))")
    }

    @Test func nothingStoredOrEmptyStoredIsReplaced() {
        let feedback = ShrFeedbackFixture.feedback()
        let record = feedback.planSurveyAnswers(now: ShrFeedbackFixture.now)
        #expect(feedback.merge(into: nil, now: ShrFeedbackFixture.now) == .store(record))
        let empty = PlanSurveyAnswers(week: ShrFeedbackFixture.week, surveyID: PlanSurvey.feedbackID, source: .here)
        #expect(feedback.merge(into: empty, now: ShrFeedbackFixture.now) == .store(record))
        // Empty feedback changes nothing.
        let blank = ShareFeedback(week: ShrFeedbackFixture.week, fromName: "Sam", answers: ["gut": .init()], sentAt: ShrFeedbackFixture.sent)
        #expect(!blank.hasAnswers && blank.merge(into: nil, now: ShrFeedbackFixture.now) == .unchanged)
    }

    @Test func answersGivenOnTheDeviceAreNeverOverwritten() {
        let feedback = ShrFeedbackFixture.feedback()
        let here = ShrFeedbackFixture.here()
        let result = feedback.merge(into: here, now: ShrFeedbackFixture.now)
        #expect(result == .offer(feedback.planSurveyAnswers(now: ShrFeedbackFixture.now)))
        // Even a much newer feedback is only offered.
        let newer = ShrFeedbackFixture.feedback(sentAt: ShrFeedbackFixture.now.addingTimeInterval(86_400))
        if case .offer = newer.merge(into: here, now: ShrFeedbackFixture.now) {} else { Issue.record("expected an offer") }
        // The same answers given on the device: nothing to offer.
        var same = feedback.planSurveyAnswers(now: ShrFeedbackFixture.now)
        same.source = .here
        same.respondent = ""
        #expect(feedback.merge(into: same, now: ShrFeedbackFixture.now) == .unchanged)
        #expect(ShareTexts.feedbackOffer("Sam") == "Von Sam erhalten – übernehmen?" && ShareTexts.feedbackReceived("") == "Von Jemand erhalten")
    }

    @Test func theSamePersonsNewerFeedbackReplacesTheOlder() {
        let first = ShrFeedbackFixture.feedback(score: 6)
        let stored = first.planSurveyAnswers(now: ShrFeedbackFixture.now)
        let later = ShrFeedbackFixture.feedback(score: 9, sentAt: ShrFeedbackFixture.sent.addingTimeInterval(3_600))
        #expect(later.merge(into: stored, now: ShrFeedbackFixture.now) == .store(later.planSurveyAnswers(now: ShrFeedbackFixture.now)))
        // The same again, or an older one: nothing.
        #expect(first.merge(into: stored, now: ShrFeedbackFixture.now) == .unchanged)
        let older = ShrFeedbackFixture.feedback(score: 2, sentAt: ShrFeedbackFixture.sent.addingTimeInterval(-3_600))
        #expect(older.merge(into: stored, now: ShrFeedbackFixture.now) == .unchanged)
        // The name compared without case and extra spaces.
        let sameName = ShrFeedbackFixture.feedback(from: " sam ", score: 9, sentAt: ShrFeedbackFixture.sent.addingTimeInterval(60))
        if case .store = sameName.merge(into: stored, now: ShrFeedbackFixture.now) {} else { Issue.record("expected store") }
    }

    @Test func someoneElsesSharedAnswersAreOnlyOffered() {
        let stored = ShrFeedbackFixture.feedback(from: "Kim").planSurveyAnswers(now: ShrFeedbackFixture.now)
        let other = ShrFeedbackFixture.feedback(from: "Sam", score: 3, sentAt: ShrFeedbackFixture.now)
        #expect(other.merge(into: stored, now: ShrFeedbackFixture.now) == .offer(other.planSurveyAnswers(now: ShrFeedbackFixture.now)))
    }

    @Test func aRecordInTheTrashStaysThereUnlessSentAfterwards() {
        let feedback = ShrFeedbackFixture.feedback()
        var deleted = ShrFeedbackFixture.here()
        deleted.deletedAt = ShrFeedbackFixture.sent.addingTimeInterval(60)
        #expect(feedback.merge(into: deleted, now: ShrFeedbackFixture.now) == .unchanged)
        let afterwards = ShrFeedbackFixture.feedback(sentAt: ShrFeedbackFixture.sent.addingTimeInterval(120))
        #expect(afterwards.merge(into: deleted, now: ShrFeedbackFixture.now) == .store(afterwards.planSurveyAnswers(now: ShrFeedbackFixture.now)))
    }

    @Test func readsTolerantlyAndRefusesNewerVersions() throws {
        let json = #"{"v":1,"week":"2027-W02","fromName":"Sam","answers":{"zufrieden":{"score":"7","text":"ok","neu":1},"x":"kaputt"},"questionTexts":{"zufrieden":"Wie?"},"sentAt":"2027-01-10T08:00:00.000Z","extra":[1]}"#
        let read = try ShareFeedback.decode(Data(json.utf8))
        #expect(read.answers == ["zufrieden": .init(score: 7, text: "ok")] && read.questionTexts == ["zufrieden": "Wie?"])
        #expect(read.surveyID == "rueckmeldung" && read.sentAt == ExchangeDate.parse("2027-01-10T08:00:00.000Z"))
        #expect(throws: ShareError.newerVersion) { try ShareFeedback.decode(Data(#"{"v":2,"week":"2027-W02"}"#.utf8)) }
        #expect(throws: ShareError.damaged) { try ShareFeedback.decode(Data(#"{"v":1,"fromName":"Sam"}"#.utf8)) }
    }
}
