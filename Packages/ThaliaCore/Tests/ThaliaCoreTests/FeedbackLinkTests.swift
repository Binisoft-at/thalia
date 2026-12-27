import Foundation
import Testing
@testable import ThaliaCore

/// Kv13: "Rückmeldung per Link" – the questionnaire link, the answer link and the page's payload.
@Suite("Kv13 feedback link")
struct Kv13FeedbackLinkTests {
    let week = WeekKey(year: 2027, week: 2)
    let token = ShrInviteFixture.token
    let key = ShrInviteFixture.key
    let cipher = ShrFakeCipher()

    var survey: PlanSurvey {
        PlanSurvey(id: PlanSurvey.feedbackID, title: "Rückmeldung", audience: .person, questions: [
            PlanSurvey.Question(id: "zufrieden", text: "Wie zufrieden bist du mit der Woche?", kind: .scale10Reason),
            PlanSurvey.Question(id: "zusagen", text: "Wurden Zusagen eingehalten?", kind: .yesNo),
            PlanSurvey.Question(id: "positiv", text: "Was lief gut?", kind: .text),
        ])
    }

    /// What the page (docs/r/index.html) sent in a browser run: JSON.stringify of its payload, ISO date from toISOString.
    static let pagePayload = #"{"v":1,"week":"2027-W02","surveyID":"rueckmeldung","fromName":"","answers":{"zufrieden":{"text":"Viel geschafft, der Freitag war voll.","score":8},"zusagen":{"text":"","yes":true},"positiv":{"text":"Die Läufe am Morgen."}},"questionTexts":{"zufrieden":"Wie zufrieden bist du mit der Woche?","zusagen":"Wurden Zusagen eingehalten?","positiv":"Was lief gut?"},"sentAt":"2026-12-27T12:43:11.263Z"}"#

    @Test func theQuestionnaireLinkCarriesEverythingAfterTheHash() throws {
        let link = FeedbackLink.requestLink(token: token, key: key, week: week, ownerName: "Alex Kim", survey: SharedSurvey(survey))
        #expect(link.hasPrefix("https://binisoft-at.github.io/thalia/r/#v=1&t=\(token)&k=\(key)&w=2027-W02&n=Alex%20Kim&q="))
        let base = try #require(link.split(separator: "#").first)
        #expect(!base.contains(key))
        let request = try #require(FeedbackLink.request(in: link))
        #expect(request.token == token)
        #expect(request.key == key)
        #expect(request.week == week)
        #expect(request.ownerName == "Alex Kim")
        #expect(request.survey.questions.map(\.id) == ["zufrieden", "zusagen", "positiv"])
        #expect(request.survey.questions.map(\.kind) == [.scale10Reason, .yesNo, .text])
    }

    @Test func aBrokenQuestionnaireLinkIsRefused() {
        let link = FeedbackLink.requestLink(token: token, key: key, week: week, ownerName: "Alex", survey: SharedSurvey(survey))
        #expect(FeedbackLink.request(in: link.replacingOccurrences(of: "w=2027-W02", with: "w=KW2")) == nil)
        #expect(FeedbackLink.request(in: link.replacingOccurrences(of: "t=\(token)", with: "t=123")) == nil)
        let empty = FeedbackLink.requestLink(token: token, key: key, week: week, ownerName: "Alex",
                                             survey: SharedSurvey(id: PlanSurvey.feedbackID, title: "R", questions: []))
        #expect(FeedbackLink.request(in: empty) == nil)
    }

    @Test func theAnswerRoundTripsWithTheSharesKey() throws {
        let feedback = ShareFeedback(week: week, fromName: "", answers: ["zufrieden": ShareFeedback.Answer(score: 7, text: "Gut")],
                                     questionTexts: ["zufrieden": "Wie zufrieden bist du mit der Woche?"],
                                     sentAt: Date(timeIntervalSince1970: 1_798_400_000))
        let answer = try FeedbackLink.answer(feedback, token: token, key: key, cipher: cipher)
        #expect(answer.link.hasPrefix("https://binisoft-at.github.io/thalia/a/#v=1&t=\(token)&d="))
        #expect(!answer.link.contains(key))
        #expect(answer.appLink.hasPrefix("thalia://antwort?t=\(token)&d="))
        #expect(try answer.feedback(key: key, cipher: cipher) == feedback)
        #expect(throws: ShareError.self) { try answer.feedback(key: ShrCodecFixture.otherKey, cipher: cipher) }
    }

    @Test func theAnswerIsFoundInAMessageAndInBothLinkForms() throws {
        let feedback = ShareFeedback(week: week, fromName: "", answers: ["positiv": ShareFeedback.Answer(text: "Alles")],
                                     sentAt: Date(timeIntervalSince1970: 1_798_400_000))
        let answer = try FeedbackLink.answer(feedback, token: token, key: key, cipher: cipher)
        #expect(FeedbackLink.findAnswer(in: "Meine Rückmeldung zu KW 2 für Alex:\n" + answer.link + "\nLiebe Grüße") == answer)
        #expect(FeedbackLink.findAnswer(in: answer.appLink) == answer)
        // Words and a full stop right after the link aren't part of it.
        #expect(FeedbackLink.findAnswer(in: "Hier: " + answer.link + ". Danke!") == answer)
        #expect(FeedbackLink.findAnswer(in: answer.link + " Liebe Grüße") == answer)
        #expect(FeedbackLink.findAnswer(in: "thalia://teilen?t=\(token)&k=\(key)") == nil)
        #expect(FeedbackLink.findAnswer(in: "https://binisoft-at.github.io/thalia/a/#v=1&t=123&d=abc") == nil)
        #expect(FeedbackLink.isAnswerURL(try #require(URL(string: answer.appLink))))
        #expect(!FeedbackLink.isAnswerURL(try #require(URL(string: "thalia://teilen?t=1"))))
    }

    @Test func thePagesPayloadIsReadAndBoundToTheQuestionnaire() throws {
        let feedback = try ShareFeedback.decode(Data(Self.pagePayload.utf8))
        #expect(feedback.week == week)
        #expect(feedback.answers["zufrieden"] == ShareFeedback.Answer(score: 8, text: "Viel geschafft, der Freitag war voll."))
        #expect(feedback.answers["zusagen"] == ShareFeedback.Answer(yes: true))
        #expect(abs(feedback.sentAt.timeIntervalSince1970 - 1_798_375_391.263) < 0.001)
        let checked = try #require(feedback.signed(as: "Sam").validated(survey: survey, slotWeek: week))
        #expect(checked.fromName == "Sam")
        #expect(checked.answers.count == 3)
        // Stored as the week's answers – and the score counts for the goal the questionnaire names.
        guard case .store(let record) = checked.merge(into: nil, survey: survey, slotWeek: week, now: Date(timeIntervalSince1970: 1_798_400_000)) else {
            Issue.record("expected the answers to be stored")
            return
        }
        #expect(record.source == .shared)
        var counting = survey
        counting.scoreGoalKey = "2"
        #expect(FeedbackScore.goalRatings(survey: counting, answers: record) == ["2": GoalRating(value: 8, share: 0.5, count: 1)])
    }

    @Test func theWeekAskedAboutAndTheWeeksTaken() {
        let friday = DayKey(year: 2027, month: 1, day: 15)
        let monday = DayKey(year: 2027, month: 1, day: 11)
        #expect(friday.weekday == .friday && monday.weekday == .monday)
        #expect(FeedbackLink.suggestedWeek(today: friday) == week)
        #expect(FeedbackLink.suggestedWeek(today: monday) == WeekKey(year: 2027, week: 1))
        // Late answers count; the future and very old weeks don't.
        #expect(FeedbackLink.accepts(week: week, today: monday))
        #expect(FeedbackLink.accepts(week: week.adding(weeks: -12), today: monday))
        #expect(!FeedbackLink.accepts(week: week.adding(weeks: -13), today: monday))
        #expect(!FeedbackLink.accepts(week: week.adding(weeks: 1), today: monday))
        let message = FeedbackLink.message(link: "https://example.org/r/#x", week: week)
        #expect(message.contains("KW 2") && message.hasSuffix("\nhttps://example.org/r/#x"))
    }

    @Test func aLinkOnlyShareSharesNothing() {
        let share = OutgoingShare.make(partnerLabel: "Sam", ownerName: "Alex", scope: .none, mode: .feedback)
        #expect(!share.publishes && share.invite == nil && share.mode.label == "Rückmeldung per Link")
        #expect(!share.scope.allGoals && share.scope.goalKeys.isEmpty && !share.scope.measures && !share.scope.workTotals)
        #expect(ShareFeedback.samePerson(" sam ", "Sam"))
    }
}
