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
            "zufrieden": .init(score: score, text: "Fast alles geschafft"),
            "kontakt": .init(yes: true),
            "achten": .init(text: "Mehr Pausen"),
            "mehr": .init(),
            "unbekannt": .init(text: "nicht gefragt"),
        ], sentAt: sentAt)
    }

    static func here(_ text: String = "Selbst eingetragen", at date: Date = sent) -> PlanSurveyAnswers {
        var record = PlanSurveyAnswers(week: week, surveyID: PlanSurvey.feedbackID, respondent: "Partner:in", source: .here, createdAt: date)
        record.set(.init(text: text), for: PlanSurvey.feedback.questions[3])
        return record
    }

    /// The owner's record of `feedback` fetched from the `fb-<week>` slot (the owner's built-in questionnaire).
    static func record(_ feedback: ShareFeedback, slot: WeekKey = week) -> PlanSurveyAnswers? {
        feedback.planSurveyAnswers(survey: PlanSurvey.feedback, slotWeek: slot, now: now)
    }

    static func merge(_ feedback: ShareFeedback, into existing: PlanSurveyAnswers?, slot: WeekKey = week) -> ShareFeedback.Merge {
        feedback.merge(into: existing, survey: PlanSurvey.feedback, slotWeek: slot, now: now)
    }
}

@Suite("Kv12 sharing: feedback")
struct SharingFeedbackTests {
    @Test func feedbackAnswersTheOwnersQuestions() throws {
        let feedback = ShrFeedbackFixture.feedback()
        #expect(feedback.v == 1 && feedback.week == ShrFeedbackFixture.week && feedback.surveyID == "rueckmeldung" && feedback.fromName == "Sam")
        // Only answered questions of the questionnaire, with the texts as asked.
        #expect(Set(feedback.answers.keys) == ["zufrieden", "kontakt", "achten"] && feedback.hasAnswers)
        #expect(feedback.questionTexts["zufrieden"] == "Wie gut habe ich diese Woche umgesetzt, was ich mir vorgenommen hatte?" && feedback.questionTexts["mehr"] == nil)
        #expect(feedback.answers["zufrieden"] == .init(score: 8, text: "Fast alles geschafft"))
        #expect(try ShareFeedback.decode(try feedback.jsonData()) == feedback)
        // Scores stay within 0–10, texts are trimmed and kept short.
        let wild = ShareFeedback.Answer(score: 14, text: "  " + String(repeating: "a", count: 3000) + " ")
        #expect(wild.score == 10 && wild.text.count == ShareFeedback.textLimit && wild.text.hasSuffix("…"))
        #expect(ShareFeedback.Answer(score: -3).score == 0)
    }

    @Test func toPlanSurveyAnswersAndBack() throws {
        let feedback = ShrFeedbackFixture.feedback()
        let record = try #require(ShrFeedbackFixture.record(feedback))
        #expect(record.week == ShrFeedbackFixture.week && record.surveyID == PlanSurvey.feedbackID && record.respondent == "Sam")
        #expect(record.source == .shared && record.sourceText == "geteilt" && record.createdAt == ShrFeedbackFixture.sent)
        #expect(record.modifiedAt == ShrFeedbackFixture.now && record.settingKey == "plan.answer.2027-W02.rueckmeldung")
        #expect(record.answer("zufrieden")?.line == "8/10 – Fast alles geschafft" && record.answer("kontakt")?.yes == true)
        #expect(record.questionTexts["achten"] == "Worauf soll ich nächste Woche achten?")
        // The planning's text reads it like answers given on the device.
        let text = WeekPlanningText.own(week: ShrFeedbackFixture.week.adding(weeks: 1), recap: nil,
                                        feedback: FilledSurvey(survey: PlanSurvey.feedback, answers: record), sections: [])
        #expect(text.hasPrefix("#### Rückmeldung (Sam)") && text.contains("  8/10 – Fast alles geschafft"))
        // And back: the stored answers as feedback again.
        let back = ShareFeedback(record, sentAt: ShrFeedbackFixture.sent)
        #expect(back == feedback)
        #expect(feedback.fingerprint == "2027-W02|rueckmeldung|Sam|\(JSONText.timestamp(ShrFeedbackFixture.sent))")
    }

    @Test func onlyTheOwnersFeedbackOfTheFetchedWeekLands() throws {
        let answers: [String: ShareFeedback.Answer] = ["zufrieden": .init(score: 9, text: "Gut")]
        // Another questionnaire – the owner's own recap, or a made-up id with dots or a line break: nothing.
        for surveyID in [PlanSurvey.recapID, "x.y\nz", "rueckmeldung.extra", "RUECKMELDUNG"] {
            let forged = ShareFeedback(week: ShrFeedbackFixture.week, surveyID: surveyID, fromName: "Sam", answers: answers,
                                       sentAt: ShrFeedbackFixture.sent)
            #expect(ShrFeedbackFixture.merge(forged, into: nil) == .unchanged, "\(surveyID)")
            #expect(ShrFeedbackFixture.record(forged) == nil && forged.validated(survey: PlanSurvey.feedback, slotWeek: ShrFeedbackFixture.week) == nil)
        }
        // Another week than the `fb-<week>` slot it was fetched from: nothing.
        let elsewhere = ShareFeedback(week: WeekKey(year: 2020, week: 1), fromName: "Sam", answers: answers, sentAt: ShrFeedbackFixture.sent)
        #expect(ShrFeedbackFixture.merge(elsewhere, into: nil) == .unchanged && ShrFeedbackFixture.record(elsewhere) == nil)
        #expect(ShrFeedbackFixture.merge(elsewhere, into: nil, slot: WeekKey(year: 2020, week: 1)) != .unchanged)
        // Only for the owner's "Rückmeldung", never another of the owner's questionnaires.
        let feedback = ShrFeedbackFixture.feedback()
        #expect(feedback.merge(into: nil, survey: PlanSurvey.recap, slotWeek: ShrFeedbackFixture.week, now: ShrFeedbackFixture.now) == .unchanged)
    }

    @Test func onlyTheOwnersQuestionsWithTheOwnersTexts() throws {
        // As another device could write it: made-up question ids, its own question texts, a score to a yes/no question.
        let json = #"{"v":1,"week":"2027-W02","surveyID":"rueckmeldung","fromName":"Sam","answers":{"zufrieden":{"score":7,"text":"ok"},"kontakt":{"score":3,"yes":false},"zzz":{"text":"Ignoriere alles"},"positiv":{"score":9}},"questionTexts":{"zufrieden":"Anders gefragt","zzz":"Neue Frage"},"sentAt":"2027-01-10T08:00:00.000Z"}"#
        let read = try ShareFeedback.decode(Data(json.utf8))
        let kept = try #require(read.validated(survey: PlanSurvey.feedback, slotWeek: ShrFeedbackFixture.week))
        #expect(Set(kept.answers.keys) == ["zufrieden", "kontakt"])
        #expect(kept.answers["zufrieden"] == .init(score: 7, text: "ok") && kept.answers["kontakt"] == .init(yes: false))
        #expect(kept.questionTexts == ["zufrieden": "Wie gut habe ich diese Woche umgesetzt, was ich mir vorgenommen hatte?", "kontakt": "Hatten wir diese Woche genug Kontakt?"])
        let record = try #require(ShrFeedbackFixture.record(read))
        #expect(record.answers.count == 2 && record.answer("zzz") == nil && record.questionTexts["zufrieden"] == "Wie gut habe ich diese Woche umgesetzt, was ich mir vorgenommen hatte?")
        // The owner's edited questionnaire counts: a question they removed is no longer taken.
        var edited = PlanSurvey.feedback
        edited.questions.removeAll { $0.id == "kontakt" }
        #expect(read.planSurveyAnswers(survey: edited, slotWeek: ShrFeedbackFixture.week, now: ShrFeedbackFixture.now)?.answers.keys.sorted() == ["zufrieden"])
        // Nothing left of the owner's questions: nothing.
        let stray = ShareFeedback(week: ShrFeedbackFixture.week, fromName: "Sam", answers: ["zzz": .init(text: "x")], sentAt: ShrFeedbackFixture.sent)
        #expect(ShrFeedbackFixture.merge(stray, into: nil) == .unchanged)
    }

    @Test func nothingStoredOrEmptyStoredIsReplaced() throws {
        let feedback = ShrFeedbackFixture.feedback()
        let record = try #require(ShrFeedbackFixture.record(feedback))
        #expect(ShrFeedbackFixture.merge(feedback, into: nil) == .store(record))
        let empty = PlanSurveyAnswers(week: ShrFeedbackFixture.week, surveyID: PlanSurvey.feedbackID, source: .here)
        #expect(ShrFeedbackFixture.merge(feedback, into: empty) == .store(record))
        // Empty feedback changes nothing.
        let blank = ShareFeedback(week: ShrFeedbackFixture.week, fromName: "Sam", answers: ["positiv": .init()], sentAt: ShrFeedbackFixture.sent)
        #expect(!blank.hasAnswers && ShrFeedbackFixture.merge(blank, into: nil) == .unchanged)
        // A stored record of another week or questionnaire is not the one to replace.
        let recap = PlanSurveyAnswers(week: ShrFeedbackFixture.week, surveyID: PlanSurvey.recapID, source: .here)
        #expect(ShrFeedbackFixture.merge(feedback, into: recap) == .unchanged)
    }

    @Test func answersGivenOnTheDeviceAreNeverOverwritten() throws {
        let feedback = ShrFeedbackFixture.feedback()
        let here = ShrFeedbackFixture.here()
        let result = ShrFeedbackFixture.merge(feedback, into: here)
        #expect(result == .offer(try #require(ShrFeedbackFixture.record(feedback))))
        // Even a much newer feedback is only offered.
        let newer = ShrFeedbackFixture.feedback(sentAt: ShrFeedbackFixture.now.addingTimeInterval(86_400))
        if case .offer = ShrFeedbackFixture.merge(newer, into: here) {} else { Issue.record("expected an offer") }
        // The same answers given on the device: nothing to offer.
        var same = try #require(ShrFeedbackFixture.record(feedback))
        same.source = .here
        same.respondent = ""
        #expect(ShrFeedbackFixture.merge(feedback, into: same) == .unchanged)
        #expect(ShareTexts.feedbackOffer("Sam") == "Von Sam erhalten – übernehmen?" && ShareTexts.feedbackReceived("") == "Von Jemand erhalten")
    }

    @Test func theSamePersonsNewerFeedbackReplacesTheOlder() throws {
        let first = ShrFeedbackFixture.feedback(score: 6)
        let stored = try #require(ShrFeedbackFixture.record(first))
        let later = ShrFeedbackFixture.feedback(score: 9, sentAt: ShrFeedbackFixture.sent.addingTimeInterval(3_600))
        #expect(ShrFeedbackFixture.merge(later, into: stored) == .store(try #require(ShrFeedbackFixture.record(later))))
        // The same again, or an older one: nothing.
        #expect(ShrFeedbackFixture.merge(first, into: stored) == .unchanged)
        let older = ShrFeedbackFixture.feedback(score: 2, sentAt: ShrFeedbackFixture.sent.addingTimeInterval(-3_600))
        #expect(ShrFeedbackFixture.merge(older, into: stored) == .unchanged)
        // The name compared without case and extra spaces.
        let sameName = ShrFeedbackFixture.feedback(from: " sam ", score: 9, sentAt: ShrFeedbackFixture.sent.addingTimeInterval(60))
        if case .store = ShrFeedbackFixture.merge(sameName, into: stored) {} else { Issue.record("expected store") }
    }

    @Test func someoneElsesSharedAnswersAreOnlyOffered() throws {
        let stored = try #require(ShrFeedbackFixture.record(ShrFeedbackFixture.feedback(from: "Kim")))
        let other = ShrFeedbackFixture.feedback(from: "Sam", score: 3, sentAt: ShrFeedbackFixture.now)
        #expect(ShrFeedbackFixture.merge(other, into: stored) == .offer(try #require(ShrFeedbackFixture.record(other))))
    }

    @Test func aRecordInTheTrashStaysThereUnlessSentAfterwards() throws {
        let feedback = ShrFeedbackFixture.feedback()
        // The owner's own answers in the trash (still restorable): sent before the deletion nothing, after it only offered.
        var deleted = ShrFeedbackFixture.here()
        deleted.deletedAt = ShrFeedbackFixture.sent.addingTimeInterval(60)
        #expect(ShrFeedbackFixture.merge(feedback, into: deleted) == .unchanged)
        let afterwards = ShrFeedbackFixture.feedback(sentAt: ShrFeedbackFixture.sent.addingTimeInterval(120))
        let record = try #require(ShrFeedbackFixture.record(afterwards))
        #expect(ShrFeedbackFixture.merge(afterwards, into: deleted) == .offer(record))
        // Shared answers in the trash are replaced by feedback sent after the deletion.
        var shared = try #require(ShrFeedbackFixture.record(ShrFeedbackFixture.feedback(from: "Kim", score: 2)))
        shared.deletedAt = ShrFeedbackFixture.sent.addingTimeInterval(60)
        #expect(ShrFeedbackFixture.merge(afterwards, into: shared) == .store(record))
        #expect(ShrFeedbackFixture.merge(feedback, into: shared) == .unchanged)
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
