import Foundation
import Testing
@testable import ThaliaCore

// Kv12 C2: the text of prompt section F (`WeekPlanningText.own`) and its place in the planning prompt
// (`PlanPrompt.text(own:)`). Neutral sample text only.

enum WPTextFixture {
    static let stamp = Date(timeIntervalSince1970: 1_798_000_000)
    static let source = WeekKey(year: 2027, week: 2)
    static let target = WeekKey(year: 2027, week: 3)

    static var recap: FilledSurvey {
        let survey = PlanSurvey.recap
        var answers = PlanSurveyAnswers(week: source, surveyID: survey.id, createdAt: stamp)
        // Answered out of order: the free text still comes first, an unanswered question is left out.
        answers.set(.init(text: "Lauftreff Dienstag"), for: survey.questions[3])
        answers.set(.init(text: "Ruhige Woche.\nViel draußen."), for: survey.questions[0])
        answers.set(.init(text: ""), for: survey.questions[2])
        return FilledSurvey(survey: survey, answers: answers)
    }

    static var feedback: FilledSurvey {
        let survey = PlanSurvey.feedback
        var answers = PlanSurveyAnswers(week: source, surveyID: survey.id, respondent: "Partner:in", createdAt: stamp)
        answers.set(.init(score: 8, text: "zwei Termine verschoben"), for: survey.questions[0])
        answers.set(.init(yes: true), for: survey.questions[1])
        answers.set(.init(yes: false, text: "zu wenig am Wochenende"), for: survey.questions[2])
        answers.set(.init(text: "Mehr Pausen einplanen"), for: survey.questions[5])
        // An answer to a question since removed keeps the text it was asked with.
        answers.answers["alt"] = .init(text: "Gern wieder")
        answers.questionTexts["alt"] = "Sollen wir wieder kochen?"
        return FilledSurvey(survey: survey, answers: answers)
    }

    static var sections: [PlanFormSection] {
        [
            PlanForm.header,
            PlanFormSection(id: "ziel-1", title: "Fitness", goalKey: "1", order: 10, formFields: [
                .init(id: "cardio", label: "Cardio", kind: .number, unit: "×"),
                .init(id: "tennis", label: "Tennis"),
                .init(id: "mobilitaet", label: "Mobilität"),
                .init(id: "termine", label: "Termine", kind: .list, carry: .fresh),
                .init(id: "kurs", label: "Kurs", carry: .fresh),
            ], createdAt: stamp),
            PlanFormSection(id: "ziel-2", title: "Lesen", goalKey: "2", order: 20, formFields: [
                .init(id: "seiten", label: "Seiten pro Tag", kind: .number, unit: "Seiten"),
            ], createdAt: stamp),
            PlanFormSection(id: "ziel-3", title: "Finanzen", goalKey: "3", order: 30, formFields: [
                .init(id: "limit", label: "Tageslimit", kind: .number, unit: "€", carry: .fresh),
            ], createdAt: stamp),
        ]
    }

    static var answers: [PlanFormAnswers] {
        [
            PlanFormAnswers(week: source, sectionID: "kopf", values: ["prioritaeten": .value("Projekt A\nSteuer"), "besonderheiten": .value("Alt")],
                            createdAt: stamp),
            PlanFormAnswers(week: target, sectionID: "kopf", values: ["besonderheiten": .value("Dienstag Feiertag")], createdAt: stamp),
            PlanFormAnswers(week: source, sectionID: "ziel-1", values: ["cardio": .value("2")], createdAt: stamp),
            PlanFormAnswers(week: target, sectionID: "ziel-1", values: ["tennis": .nothing, "mobilitaet": .open,
                                                                         "termine": .value("Lauf Dienstag 7 Uhr\nSchwimmen Freitag")],
                            note: "Knie schonen.", createdAt: stamp),
            PlanFormAnswers(week: source, sectionID: "ziel-2", values: ["seiten": .value("15")], createdAt: stamp),
            PlanFormAnswers(week: target, sectionID: "ziel-2", values: ["seiten": .value("20")], createdAt: stamp),
            PlanFormAnswers(week: source, sectionID: "ziel-3", values: ["limit": .value("30")], createdAt: stamp),
        ]
    }

    static var resolved: [PlanForm.ResolvedSection] { PlanForm.resolve(sections: sections, week: target, answers: answers) }
}

@Suite("Kv12 week planning: the text for section F")
struct WeekPlanningTextTests {
    @Test func ownTextInFull() {
        let text = WeekPlanningText.own(week: WPTextFixture.target, recap: WPTextFixture.recap, feedback: WPTextFixture.feedback,
                                        sections: WPTextFixture.resolved)
        let expected = """
        #### Mein Rückblick
        - Wie war die Woche? (in eigenen Worten)
          Ruhige Woche.
          Viel draußen.
        - Was hat gut genug funktioniert, um es zu wiederholen?
          Lauftreff Dienstag

        #### Rückmeldung (Partner:in)
        - Wie gut habe ich diese Woche umgesetzt, was ich mir vorgenommen hatte?
          8/10 – zwei Termine verschoben
        - Habe ich gehalten, was ich dir zugesagt hatte?
          ja
        - Hatten wir diese Woche genug Kontakt?
          nein – zu wenig am Wochenende
        - Worauf soll ich nächste Woche achten?
          Mehr Pausen einplanen
        - Sollen wir wieder kochen?
          Gern wieder

        #### Kommende Woche KW3
        Regeln für diese Angaben:
        - Routinen, Grenzen und Tracking-Regeln bleiben, wie sie sind – es ändern sich nur die folgenden Wochenangaben.
        - Werte mit „(wie KW…)“ sind Standardwerte, übernommen aus der genannten Woche.
        - „Offen“ heißt: noch nicht geplant – in der description der week-Zeile als „fehlt: …“ nennen, nichts erfinden.
        - „0“ heißt: bewusst nichts – diesen Punkt in dieser Woche weglassen.

        - Besonderheiten:
          - Dienstag Feiertag
        - Wichtigste Prioritäten (wie KW2):
          - Projekt A
          - Steuer

        ##### Fitness
        - Cardio: 2 × (wie KW2)
        - Tennis: 0 (bewusst nichts)
        - Mobilität: Offen
        - Termine:
          - Lauf Dienstag 7 Uhr
          - Schwimmen Freitag
        Notiz: Knie schonen.

        ##### Lesen
        - Seiten pro Tag: 20 Seiten
        """
        #expect(text == expected)
        // Finanzen has nothing for KW3 (its limit starts new each week): left out.
        #expect(!text.contains("Finanzen"))
    }

    @Test func partsWithNothingAreLeftOut() {
        let empty = FilledSurvey(survey: PlanSurvey.feedback, answers: PlanSurveyAnswers(week: WPTextFixture.source, surveyID: "rueckmeldung"))
        let nothing = PlanForm.resolve(sections: WPTextFixture.sections, week: WPTextFixture.target, answers: [])
        #expect(WeekPlanningText.own(week: WPTextFixture.target, recap: nil, feedback: empty, sections: nothing) == "")
        // Only the coming week; without a respondent the questionnaire's role is named.
        var feedback = WPTextFixture.feedback
        feedback.answers.respondent = " "
        let text = WeekPlanningText.own(week: WPTextFixture.target, recap: nil, feedback: feedback, sections: nothing)
        #expect(text.hasPrefix("#### Rückmeldung (Nahestehende Person)\n") && !text.contains("#### Kommende Woche"))
        // A multi-line note and a single-line list.
        let section = PlanFormSection(id: "s", title: "Freunde", formFields: [.init(id: "treffen", label: "Treffen", kind: .list)],
                                      createdAt: WPTextFixture.stamp)
        let values = PlanFormAnswers(week: WPTextFixture.target, sectionID: "s", values: ["treffen": .value("Freund:in A (Mittwoch)")],
                                     note: "Zeile eins\nZeile zwei", createdAt: WPTextFixture.stamp)
        let resolved = PlanForm.resolve(sections: [section], week: WPTextFixture.target, answers: [values])
        let coming = WeekPlanningText.own(week: WPTextFixture.target, recap: nil, feedback: nil, sections: resolved)
        #expect(coming.hasSuffix("##### Freunde\n- Treffen:\n  - Freund:in A (Mittwoch)\nNotiz:\nZeile eins\nZeile zwei"))
    }

    @Test func promptCarriesTheOwnTextUnderTheLastHeading() {
        let goals = [GoalRecord(key: "1", title: "Gesundheit")]
        let categories = [CategoryRecord(key: "1.1", goalKey: "1", title: "Bewegung")]
        let plain = PlanPrompt.text(for: WPTextFixture.target, goals: goals, categories: categories, measures: [], lastWeekReport: nil)
        let own = WeekPlanningText.own(week: WPTextFixture.target, recap: WPTextFixture.recap, feedback: WPTextFixture.feedback,
                                       sections: WPTextFixture.resolved)
        let text = PlanPrompt.text(for: WPTextFixture.target, goals: goals, categories: categories, measures: [], lastWeekReport: nil,
                                   own: "\n" + own + "\n\n")
        // Without own text nothing changes (the copy/paste path); with it, the text sits right under the heading.
        #expect(plain.hasSuffix("\n### Mein Rückblick und Plan für KW3:\n"))
        #expect(PlanPrompt.text(for: WPTextFixture.target, goals: goals, categories: categories, measures: [], lastWeekReport: nil, own: " \n") == plain)
        #expect(text == plain + own + "\n")
        #expect(text.contains("### Mein Rückblick und Plan für KW3:\n#### Mein Rückblick\n- Wie war die Woche? (in eigenen Worten)\n"))
        // The section headings stay exactly as they are (E only with period rules).
        let headings = text.components(separatedBy: "\n").filter { $0.hasPrefix("## ") }
        #expect(headings == plain.components(separatedBy: "\n").filter { $0.hasPrefix("## ") })
        #expect(headings == PlanPrompt.headings(for: WPTextFixture.target).filter { $0 != "## E. Zeitraum-Regeln" })
    }

    @Test func helpers() {
        #expect(WeekPlanningText.slug("Seiten pro Tag", limit: 40) == "seiten-pro-tag")
        #expect(WeekPlanningText.slug("Mobilität & Dehnen!", limit: 40) == "mobilitaet-dehnen")
        #expect(WeekPlanningText.slug("Größe", limit: 40) == "groesse" && WeekPlanningText.slug("–", limit: 40) == "feld")
        #expect(WeekPlanningText.slug("Ein sehr langer Titel", limit: 8) == "ein-sehr")
        #expect(WeekPlanningText.unique("a", taken: ["a", "a-2"]) == "a-3" && WeekPlanningText.unique("b", taken: ["a"]) == "b")
        #expect(WeekPlanningText.fold("Rückblick Café") == "rueckblick cafe")
        #expect(WeekPlanningText.feedbackHeading("Partner:in") == "#### Rückmeldung (Partner:in)")
        #expect(WeekPlanningText.comingHeading(WPTextFixture.target) == "#### Kommende Woche KW3")
        // The rules name the four points and no tour wording applies here; no "du" in the rules.
        #expect(WeekPlanningText.rules.count == 5 && !WeekPlanningText.rules.joined().contains(" du "))
    }
}
