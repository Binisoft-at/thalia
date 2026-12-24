import Foundation
import Testing
@testable import ThaliaCore

// Kv12 C2: reading a pasted weekly note (`WeekNoteImport.parse`) and turning it into records. Every note here is made
// up – neutral categories (Fitness, Lesen, Finanzen, Freunde), neutral people ("Partner:in", "Freund:in A").

enum WPNoteFixture {
    static let goals = [GoalRecord(key: "1", title: "Fitness und Gesundheit"), GoalRecord(key: "2", title: "Lesen und Lernen"),
                        GoalRecord(key: "3", title: "Finanzen"), GoalRecord(key: "4", title: "Freunde und Familie")]
    static let stamp = Date(timeIntervalSince1970: 1_798_000_000)
    static let recapWeek = WeekKey(year: 2027, week: 11)
    static let planWeek = WeekKey(year: 2027, week: 12)

    /// The usual shape: four numbered parts in capitals, numbered category blocks with "* Label: value" bullets.
    static let full = """
    1 ZUSAMMENFASSUNG LETZTE WOCHE
    Wertung 7,2 – gute Woche, zwei Trainings verpasst.
    Seiten gelesen: 120
    Was lief schief?
    Zu spät ins Bett.

    2 RÜCKBLICK
    Die Woche war ruhig und gut geplant.
    Am Mittwoch war ich müde, der Rest lief.

    Was hat gut genug funktioniert, um es zu wiederholen?
    Der Lauf am Morgen vor der Arbeit.

    Was soll sich nächste Woche ändern?
    Früher ins Bett.

    3 FEEDBACK (Partner:in)
    1. Wie gut habe ich diese Woche umgesetzt, was ich mir vorgenommen hatte? (1–10)
    8
    -2: zwei Termine verschoben
    2. Habe ich gehalten, was ich dir zugesagt hatte?
    Ja
    3. Hatten wir diese Woche genug Kontakt?
    Nein, am Wochenende war zu viel los.
    4. Was ist dir diese Woche positiv aufgefallen?
    Das Kochen am Freitag.
    5. Worauf soll ich nächste Woche achten?
    Mehr Pausen einplanen.
    Und pünktlich Feierabend machen.

    4 COMING WEEK MUST HAVES
    Details:
    * Routinen, Limits und Tracking-Regeln bleiben.
    * Nur die Wochenangaben ändern sich.
    * Vorausgefüllte Werte sind Standard.
    * Offen: noch nicht geplant, 0: bewusst nichts.

    Woche: 12

    Besonderheiten:
    * Dienstag Feiertag
    * Freitag Besuch

    Wichtigste Prioritäten:
    * Projekt A abschließen
    * Steuererklärung

    Offene Zusagen:
    * Buch zurückgeben

    1. Fitness
    * Trainingswoche: 3
    * Cardio: 2x
    * Termine:
      * Lauf Dienstag 7 Uhr
      * Schwimmen Freitag 18:30
    * Mobilität: Offen
    * Tennis: 0

    2. Lesen
    * Hauptbuch: Ein Roman
    * Seiten pro Tag: 20
    * Nebenbuch: keine

    3 FINANZEN
    * Update: Sonntag
    * Tageslimit: 30 €
    * Sonderausgaben:
      * Geschenk 40 €

    4. Freunde
    * Treffen:
      * Freund:in A (Mittwoch)
    * Anrufen: Offen
    * Plan:
      * Montag: Spieleabend
      * Samstag: Wanderung
    Lieber draußen als drinnen.
    """

    /// Markdown headings, English part names, "-" bullets, a "Von:" line, answers on the question's line.
    static let markdown = """
    # Weekly note KW 3

    ## Recap
    Busy week. Work went well, sleep did not.

    ## Feedback
    Von: Partner:in
    - How well did I follow through on my plans this week? (1-10)
    - 7
    - -3: too many late evenings
    - Did I keep my promises?
    - Yes, mostly.
    - Did we talk often enough? No
    Noch eine Zeile ohne Frage davor

    ## Coming week
    Rules:
    - keep routines
    - only weekly items change

    Week: 3

    Specials: Monday off

    ### Fitness
    - Cardio: 3x
    - Strength: Offen
    ### Reading
    - Pages per day: 15
    - Book: Ein Sachbuch
    """

    /// Only the coming week, copied from a notes app: "•" bullets, tabs, blocks as bullets.
    static let bullets = "Woche: 52\nBesonderheiten: keine\n• Fitness\n\t• Cardio: 2 × 30 min\n\t• Lauftreff Dienstag: ja\n"
        + "• Finanzen\n\t• Tageslimit: 25 €\n\t• Sonderausgaben: 0\n\t• Notiz: Rechnung prüfen\n"

    /// Only the questionnaire, answers partly on the question's line.
    static let questionnaire = """
    Wie gut lief meine Woche aus deiner Sicht? (1–10) 9
    Habe ich mich an die Absprachen gehalten? Ja – sehr.
    Hatten wir genug Kontakt?
    Nein
    Was soll ich als Nächstes anpacken?
    Mehr Pausen.
    """

    /// Plain headings with colons, bold blocks, a bullet "Details:", checkboxes, a combined list, three levels of bullets.
    static let mixed = """
    Rückblick:
    Viel geschafft, wenig geschlafen. Der Lauftreff Dienstag war gut.

    Rückmeldung von Partner:in
    * Umsetzung der Vorhaben (1-10): 8/10 – fast alles geschafft
    * Habe ich Wort gehalten?
      * Ja
    * Was soll ich anders machen?
      * Weniger am Handy sein.
      * Pünktlicher sein.

    Kommende Woche:
    * Details:
      * Routinen bleiben
      * Offen heißt noch nicht geplant
    **Woche:** 7
    Wichtigste Priorität/offene Zusagen:
    - [ ] Projekt B vorbereiten
    - [x] Rückruf Werkstatt
    **Fitness**
    - Trainingsplan:
      - Montag:
        - Oberkörper
      - Donnerstag: Beine
    - Laufen: 2 x pro Woche
    **Hobby**
    - Kochen: neues Rezept
    - Termin: Do 19:00
    """

    static func field(_ result: WeekNoteImport.Result, _ section: String, _ label: String) -> WeekNoteImport.Field? {
        result.sections.first { $0.title == section }?.fields.first { $0.label == label }
    }
}

@Suite("Kv12 week planning: reading a weekly note")
struct WeekPlanningNoteImportTests {
    @Test func fullNoteInFourParts() throws {
        let result = WeekNoteImport.parse(WPNoteFixture.full, goals: WPNoteFixture.goals)
        // Part 1 (the summary) is left out, its question too.
        #expect(!result.recapText.contains("Wertung") && !result.recapQuestions.contains { $0.text == "Was lief schief?" })
        #expect(result.recapText == "Die Woche war ruhig und gut geplant.\nAm Mittwoch war ich müde, der Rest lief.")
        #expect(result.recapQuestions.map(\.text) == ["Was hat gut genug funktioniert, um es zu wiederholen?", "Was soll sich nächste Woche ändern?"])
        #expect(result.recapQuestions.map(\.answer.text) == ["Der Lauf am Morgen vor der Arbeit.", "Früher ins Bett."])

        #expect(result.respondent == "Partner:in")
        #expect(result.feedback.count == 5)
        let first = result.feedback[0]
        #expect(first.text == "Wie gut habe ich diese Woche umgesetzt, was ich mir vorgenommen hatte?" && first.isScale && first.kind == .scale10Reason)
        #expect(first.answer == .init(score: 8, text: "zwei Termine verschoben"))
        #expect(result.feedback[1].answer == .init(yes: true) && result.feedback[1].kind == .yesNo)
        #expect(result.feedback[2].answer == .init(yes: false, text: "am Wochenende war zu viel los.") && result.feedback[2].kind == .yesNoReason)
        #expect(result.feedback[3].answer == .init(text: "Das Kochen am Freitag.") && result.feedback[3].kind == .text)
        #expect(result.feedback[4].answer.text == "Mehr Pausen einplanen.\nUnd pünktlich Feierabend machen.")

        #expect(result.weekNumber == 12)
        #expect(result.specials == ["Dienstag Feiertag", "Freitag Besuch"])
        #expect(result.priorities == ["Projekt A abschließen", "Steuererklärung"])
        #expect(result.commitments == ["Buch zurückgeben"])
        // The rules preamble is fixed text: none of it is read.
        #expect(result.headerFields.isEmpty && result.headerNote.isEmpty && result.unread.isEmpty)

        #expect(result.sections.map(\.title) == ["Fitness", "Lesen", "Finanzen", "Freunde"])
        #expect(result.sections.map(\.goalKey) == ["1", "2", "3", "4"])
        #expect(result.sections[0].fields.map(\.label) == ["Trainingswoche", "Cardio", "Termine", "Mobilität", "Tennis"])
        let cardio = try #require(WPNoteFixture.field(result, "Fitness", "Cardio"))
        #expect(cardio.kind == .number && cardio.unit == "×" && cardio.value == "2" && cardio.state == .value && cardio.text == "2x")
        let dates = try #require(WPNoteFixture.field(result, "Fitness", "Termine"))
        #expect(dates.kind == .list && dates.value == "Lauf Dienstag 7 Uhr\nSchwimmen Freitag 18:30")
        #expect(WPNoteFixture.field(result, "Fitness", "Mobilität")?.state == .open)
        #expect(WPNoteFixture.field(result, "Fitness", "Tennis")?.state == .nothing)
        #expect(WPNoteFixture.field(result, "Lesen", "Seiten pro Tag")?.value == "20")
        #expect(WPNoteFixture.field(result, "Lesen", "Nebenbuch")?.state == .nothing)
        #expect(WPNoteFixture.field(result, "Lesen", "Hauptbuch")?.value == "Ein Roman")
        let limit = try #require(WPNoteFixture.field(result, "Finanzen", "Tageslimit"))
        #expect(limit.kind == .number && limit.unit == "€" && limit.value == "30")
        #expect(WPNoteFixture.field(result, "Finanzen", "Sonderausgaben")?.value == "Geschenk 40 €")
        // A gender colon is no label; nested labels become "Parent › Child"; a line without a label is the note.
        #expect(WPNoteFixture.field(result, "Freunde", "Treffen")?.value == "Freund:in A (Mittwoch)")
        #expect(WPNoteFixture.field(result, "Freunde", "Plan › Montag")?.value == "Spieleabend")
        #expect(WPNoteFixture.field(result, "Freunde", "Plan › Samstag")?.value == "Wanderung")
        #expect(result.sections[3].note == "Lieber draußen als drinnen.")
        #expect(result.summaryLines == ["Mein Rückblick: Freitext · 2 Antworten", "Rückmeldung (Partner:in): 5 Antworten",
                                        "Kommende Woche KW12: 4 Abschnitte · 18 Angaben"])
        #expect(result.week(near: WPNoteFixture.recapWeek) == WPNoteFixture.planWeek)
    }

    @Test func markdownAndEnglishNames() {
        let result = WeekNoteImport.parse(WPNoteFixture.markdown, goals: WPNoteFixture.goals)
        #expect(result.recapText == "Busy week. Work went well, sleep did not." && result.recapQuestions.isEmpty)
        #expect(result.respondent == "Partner:in")
        #expect(result.feedback.map(\.text) == ["How well did I follow through on my plans this week?", "Did I keep my promises?",
                                                "Did we talk often enough?"])
        #expect(result.feedback[0].answer == .init(score: 7, text: "too many late evenings"))
        #expect(result.feedback[1].answer == .init(yes: true, text: "mostly."))
        // The line after the last answer belongs to it.
        #expect(result.feedback[2].answer == .init(yes: false, text: "Noch eine Zeile ohne Frage davor"))
        #expect(result.weekNumber == 3 && result.specials == ["Monday off"] && result.priorities == nil)
        #expect(result.sections.map(\.title) == ["Fitness", "Reading"] && result.sections.map(\.goalKey) == ["1", nil])
        #expect(WPNoteFixture.field(result, "Fitness", "Cardio")?.value == "3" && WPNoteFixture.field(result, "Fitness", "Strength")?.state == .open)
        #expect(WPNoteFixture.field(result, "Reading", "Pages per day")?.kind == .number)
    }

    @Test func comingWeekOnlyWithBulletBlocks() {
        let result = WeekNoteImport.parse(WPNoteFixture.bullets, goals: WPNoteFixture.goals)
        #expect(result.weekNumber == 52 && result.specials == [] && result.feedback.isEmpty && result.recapText.isEmpty)
        #expect(result.sections.map(\.title) == ["Fitness", "Finanzen"] && result.sections.map(\.goalKey) == ["1", "3"])
        // "2 × 30 min" is no single number: text.
        let cardio = WPNoteFixture.field(result, "Fitness", "Cardio")
        #expect(cardio?.kind == .text && cardio?.value == "2 × 30 min")
        #expect(WPNoteFixture.field(result, "Fitness", "Lauftreff Dienstag")?.kind == .yesNo)
        #expect(WPNoteFixture.field(result, "Fitness", "Lauftreff Dienstag")?.value == "ja")
        #expect(WPNoteFixture.field(result, "Finanzen", "Tageslimit")?.value == "25")
        #expect(WPNoteFixture.field(result, "Finanzen", "Sonderausgaben")?.state == .nothing)
        #expect(result.sections[1].note == "Rechnung prüfen" && result.sections[1].fields.count == 2)
        #expect(result.week(near: WeekKey(year: 2027, week: 1)) == WeekKey(year: 2026, week: 52))
    }

    @Test func questionnaireOnItsOwn() {
        let result = WeekNoteImport.parse(WPNoteFixture.questionnaire, goals: [])
        #expect(result.sections.isEmpty && result.weekNumber == nil)
        #expect(result.feedback.map(\.text) == ["Wie gut lief meine Woche aus deiner Sicht?", "Habe ich mich an die Absprachen gehalten?",
                                                "Hatten wir genug Kontakt?", "Was soll ich als Nächstes anpacken?"])
        #expect(result.feedback.map(\.answer) == [.init(score: 9), .init(yes: true, text: "sehr."), .init(yes: false),
                                                  .init(text: "Mehr Pausen.")])
    }

    @Test func mixedStyles() throws {
        let result = WeekNoteImport.parse(WPNoteFixture.mixed, goals: WPNoteFixture.goals)
        #expect(result.recapText == "Viel geschafft, wenig geschlafen. Der Lauftreff Dienstag war gut.")
        #expect(result.respondent == "Partner:in")
        #expect(result.feedback.map(\.text) == ["Umsetzung der Vorhaben", "Habe ich Wort gehalten?", "Was soll ich anders machen?"])
        #expect(result.feedback[0].answer == .init(score: 8, text: "fast alles geschafft"))
        #expect(result.feedback[1].answer == .init(yes: true))
        #expect(result.feedback[2].answer == .init(text: "Weniger am Handy sein.\nPünktlicher sein."))
        #expect(result.weekNumber == 7)
        // "Priorität/offene Zusagen" together: the priorities. Checkboxes are dropped.
        #expect(result.priorities == ["Projekt B vorbereiten", "Rückruf Werkstatt"] && result.commitments == nil)
        #expect(result.headerFields.isEmpty && result.headerNote.isEmpty)
        #expect(result.sections.map(\.title) == ["Fitness", "Hobby"] && result.sections.map(\.goalKey) == ["1", nil])
        let plan = try #require(WPNoteFixture.field(result, "Fitness", "Trainingsplan › Montag"))
        #expect(plan.kind == .list && plan.value == "Oberkörper")
        #expect(WPNoteFixture.field(result, "Fitness", "Trainingsplan › Donnerstag")?.value == "Beine")
        #expect(WPNoteFixture.field(result, "Fitness", "Laufen")?.kind == .text)
        // A time's colon is no label: "Termin: Do 19:00".
        #expect(WPNoteFixture.field(result, "Hobby", "Termin")?.value == "Do 19:00")
    }

    @Test func thaliasOwnPromptIsLeftOutAndItsTextReadBack() throws {
        let sections = WPTextFixture.resolved
        let own = WeekPlanningText.own(week: WPTextFixture.target, recap: nil, feedback: WPTextFixture.feedback, sections: sections)
        let prompt = PlanPrompt.text(for: WPTextFixture.target, goals: [GoalRecord(key: "1", title: "Fitness")], categories: [],
                                     measures: [], lastWeekReport: "# Wochenbericht KW2\n## Wochenreflexion\n**Rückmeldung von außen:** gut",
                                     own: own)
        let result = WeekNoteImport.parse("Meine Notiz\n\n" + prompt, goals: [GoalRecord(key: "1", title: "Fitness")])
        // Nothing of the prompt itself is read (its report, its rules, its example).
        #expect(result.recapText.isEmpty && result.unread.isEmpty)
        #expect(result.respondent == "Partner:in" && result.feedback.count == 5)
        #expect(result.feedback[0].answer == .init(score: 8, text: "zwei Termine verschoben"))
        #expect(result.feedback[2].answer == .init(yes: false, text: "zu wenig am Wochenende"))
        #expect(result.weekNumber == 3)
        #expect(result.specials == ["Dienstag Feiertag"] && result.priorities == ["Projekt A", "Steuer"])
        #expect(result.sections.map(\.title) == ["Fitness", "Lesen"] && result.sections[0].goalKey == "1")
        let cardio = try #require(WPNoteFixture.field(result, "Fitness", "Cardio"))
        #expect(cardio.value == "2" && cardio.unit == "×")
        #expect(WPNoteFixture.field(result, "Fitness", "Tennis")?.state == .nothing)
        #expect(WPNoteFixture.field(result, "Fitness", "Mobilität")?.state == .open)
        #expect(WPNoteFixture.field(result, "Fitness", "Termine")?.value == "Lauf Dienstag 7 Uhr\nSchwimmen Freitag")
        #expect(result.sections[0].note == "Knie schonen." && WPNoteFixture.field(result, "Lesen", "Seiten pro Tag")?.unit == "Seiten")
    }

    @Test func labelledScoresRecapBulletsAndPartNamesInSentences() {
        let note = """
        Woche: 12
        2 RÜCKBLICK
        Feedback war gut.
        * Montag viel geschafft
        * Dienstag krank

        3 FEEDBACK
        Insgesamt eine gute Woche.
        Wie zufrieden (1 - 10)? 7 – passt
        Zuhören (1–10)
        Punkte: 6
        War die Woche ausgewogen?
        Jein.

        4 COMING WEEK
        Fitness:
        * Cardio: 2
        Lesen:
        * Seiten: 20
        5. Rückmeldung an Team
        * Termin: Freitag
        """
        let result = WeekNoteImport.parse(note, goals: WPNoteFixture.goals)
        // A sentence naming a part starts none; bullets of the free text stay bullets.
        #expect(result.recapText == "Feedback war gut.\n- Montag viel geschafft\n- Dienstag krank")
        #expect(result.feedback.map(\.answer) == [.init(score: 7, text: "passt"), .init(score: 6), .init(text: "Jein.")])
        #expect(result.unread == ["Insgesamt eine gute Woche."] && result.weekNumber == 12)
        // Inside the coming week a block named like a part stays a block (the part headings are in capitals).
        #expect(result.sections.map(\.title) == ["Fitness", "Lesen", "Rückmeldung an Team"])
        #expect(result.sections.map(\.goalKey) == ["1", "2", nil])
    }

    @Test func emptyAndOddInput() {
        #expect(WeekNoteImport.parse("", goals: []).isEmpty)
        #expect(WeekNoteImport.parse("\n\n   \n", goals: []).isEmpty)
        let windows = WeekNoteImport.parse("Woche: 9\r\n1. Lesen\r\n* Seiten: 10\r\n", goals: WPNoteFixture.goals)
        #expect(windows.weekNumber == 9 && WPNoteFixture.field(windows, "Lesen", "Seiten")?.value == "10")
        // A training week inside a block is no week number; "Woche: 60" none at all.
        let inside = WeekNoteImport.parse("1. Fitness\n* Woche: 3 von 13\nWoche: 60", goals: [])
        #expect(inside.weekNumber == nil && WPNoteFixture.field(inside, "Fitness", "Woche")?.value == "3 von 13")
    }

    @Test func labelsAndSimilarity() {
        func pair(_ text: String) -> [String]? { WeekNoteImport.splitLabel(text).map { [$0.label, $0.value] } }
        #expect(pair("Cardio: 2x") == ["Cardio", "2x"] && pair("Lauf Dienstag 7:30") == nil)
        #expect(pair("Partner:in kommt") == nil && pair("Freund:innen treffen") == nil)
        #expect(pair("Link: https://example.org") == ["Link", "https://example.org"] && pair("Mo 7:00: Lauf") == ["Mo 7:00", "Lauf"])
        #expect(pair("Warum? Darum: so") == nil && pair("Termin:inklusive") == ["Termin", "inklusive"])
        #expect(WeekNoteImport.similarity("Fitness", "Fitness") == 1 && WeekNoteImport.similarity("FITNESS!", "fitness") == 1)
        #expect(WeekNoteImport.similarity("Freunde und Familie", "Familie und Freunde") == 0.95)
        #expect(WeekNoteImport.similarity("Fitness", "Fitness und Gesundheit") > 0.6)
        #expect(WeekNoteImport.similarity("Fitness", "Finanzen") < 0.6 && WeekNoteImport.similarity("Lesen", "") == 0)
        #expect(WeekNoteImport.matchGoal("Finanzen", goals: WPNoteFixture.goals) == "3")
        #expect(WeekNoteImport.matchGoal("Kochen", goals: WPNoteFixture.goals) == nil)
        #expect(WeekNoteImport.displayTitle("FINANZEN UND SPAREN") == "Finanzen und Sparen" && WeekNoteImport.displayTitle("Lesen") == "Lesen")
    }
}

@Suite("Kv12 week planning: a note as records")
struct WeekPlanningNoteApplyTests {
    var live: (surveys: [PlanSurvey], sections: [PlanFormSection]) {
        (PlanSurvey.surveys(stored: []), PlanForm.sections(stored: [], goals: WPNoteFixture.goals))
    }

    @Test func fullNoteIntoRecords() throws {
        let result = WeekNoteImport.parse(WPNoteFixture.full, goals: WPNoteFixture.goals)
        let records = result.records(recapWeek: WPNoteFixture.recapWeek, planWeek: WPNoteFixture.planWeek, surveys: live.surveys,
                                     surveyAnswers: [], sections: live.sections, formAnswers: [], now: WPNoteFixture.stamp)
        // The recap: the free text and the two known questions under their existing fields.
        #expect(records.recapWeek == WPNoteFixture.recapWeek)
        #expect(records.reflections == ["rueckblick.frei": "Die Woche war ruhig und gut geplant.\nAm Mittwoch war ich müde, der Rest lief.",
                                        "wiederholen": "Der Lauf am Morgen vor der Arbeit.", "aendern": "Früher ins Bett."])
        // The feedback: every question known, so the questionnaire stays as it is.
        #expect(records.surveys.isEmpty)
        let answers = try #require(records.surveyAnswers.first)
        #expect(records.surveyAnswers.count == 1 && answers.week == WPNoteFixture.recapWeek && answers.surveyID == "rueckmeldung")
        #expect(answers.respondent == "Partner:in" && answers.source == .here && answers.modifiedAt == WPNoteFixture.stamp)
        #expect(answers.answer("zufrieden") == .init(score: 8, text: "zwei Termine verschoben"))
        #expect(answers.answer("zusagen") == .init(yes: true))
        // A yes/no question keeps the words after "Nein".
        #expect(answers.answer("kontakt") == .init(yes: false, text: "am Wochenende war zu viel los."))
        #expect(answers.answer("positiv") == .init(text: "Das Kochen am Freitag."))
        #expect(answers.answer("achten") == .init(text: "Mehr Pausen einplanen.\nUnd pünktlich Feierabend machen."))
        #expect(answers.answer("mehr") == nil && answers.answer("sonst") == nil && answers.questionTexts.count == 5)

        // The form: the header lists, each block into its goal's section with new fields.
        #expect(records.sections.map(\.id) == ["ziel-1", "ziel-2", "ziel-3", "ziel-4"])
        let fitness = try #require(records.sections.first { $0.id == "ziel-1" })
        #expect(fitness.title == "Fitness und Gesundheit" && fitness.createdAt == WPNoteFixture.stamp)
        #expect(fitness.formFields.map(\.id) == ["aenderungen", "trainingswoche", "cardio", "termine", "mobilitaet", "tennis"])
        #expect(fitness.field("cardio")?.kind == .number && fitness.field("cardio")?.unit == "×" && fitness.field("termine")?.kind == .list)
        #expect(fitness.field("mobilitaet")?.kind == .text && fitness.field("cardio")?.carry == .previousWeek)
        let friends = try #require(records.sections.first { $0.id == "ziel-4" })
        #expect(friends.formFields.map(\.id) == ["aenderungen", "treffen", "anrufen", "plan-montag", "plan-samstag"])
        #expect(friends.field("plan-montag")?.label == "Plan › Montag")

        let byID = Dictionary(uniqueKeysWithValues: records.formAnswers.map { ($0.sectionID, $0) })
        #expect(records.formAnswers.map(\.sectionID) == ["kopf", "ziel-1", "ziel-2", "ziel-3", "ziel-4"])
        #expect(records.formAnswers.allSatisfy { $0.week == WPNoteFixture.planWeek })
        #expect(byID["kopf"]?.values["besonderheiten"] == .value("Dienstag Feiertag\nFreitag Besuch"))
        #expect(byID["kopf"]?.values["prioritaeten"] == .value("Projekt A abschließen\nSteuererklärung"))
        #expect(byID["kopf"]?.values["zusagen"] == .value("Buch zurückgeben"))
        #expect(byID["ziel-1"]?.values["cardio"] == .value("2") && byID["ziel-1"]?.values["mobilitaet"] == .open)
        #expect(byID["ziel-1"]?.values["tennis"] == .nothing && byID["ziel-1"]?.values["aenderungen"] == nil)
        #expect(byID["ziel-3"]?.values["tageslimit"] == .value("30"))
        #expect(byID["ziel-4"]?.note == "Lieber draußen als drinnen.")
        #expect(byID["ziel-4"]?.values["plan-samstag"] == .value("Wanderung"))

        // What it gives back reads as the note said.
        let stored = PlanForm.sections(stored: records.sections, goals: WPNoteFixture.goals)
        let resolved = PlanForm.resolve(sections: stored, week: WPNoteFixture.planWeek, answers: records.formAnswers)
        let text = WeekPlanningText.own(week: WPNoteFixture.planWeek, recap: nil, feedback: nil, sections: resolved)
        #expect(text.contains("##### Fitness und Gesundheit\n- Trainingswoche: 3\n- Cardio: 2 ×\n- Termine:\n  - Lauf Dienstag 7 Uhr\n"))
        #expect(text.contains("- Mobilität: Offen\n- Tennis: 0 (bewusst nichts)"))
        #expect(text.contains("- Tageslimit: 30 €"))
    }

    @Test func aSecondImportReusesSectionsAndFields() {
        let first = WeekNoteImport.parse(WPNoteFixture.full, goals: WPNoteFixture.goals)
            .records(recapWeek: WPNoteFixture.recapWeek, planWeek: WPNoteFixture.planWeek, surveys: live.surveys, surveyAnswers: [],
                     sections: live.sections, formAnswers: [], now: WPNoteFixture.stamp)
        let sections = PlanForm.sections(stored: first.sections, goals: WPNoteFixture.goals)
        let note = """
        4 KOMMENDE WOCHE
        Woche: 13
        1. Fitness
        * Cardio: 3x
        * Mobilität: 2 × 15 Minuten
        * Klettern: Offen
        """
        let later = Date(timeIntervalSince1970: 1_798_200_000)
        let second = WeekNoteImport.parse(note, goals: WPNoteFixture.goals)
            .records(recapWeek: WPNoteFixture.planWeek, planWeek: WeekKey(year: 2027, week: 13), surveys: live.surveys,
                     surveyAnswers: first.surveyAnswers, sections: sections, formAnswers: first.formAnswers, now: later)
        #expect(second.reflections.isEmpty && second.surveyAnswers.isEmpty && second.surveys.isEmpty)
        // Only the new field "Klettern" changes the section.
        #expect(second.sections.map(\.id) == ["ziel-1"] && second.sections[0].formFields.last?.id == "klettern")
        #expect(second.sections[0].createdAt == WPNoteFixture.stamp && second.sections[0].modifiedAt == later)
        #expect(second.formAnswers.count == 1)
        let values = second.formAnswers[0]
        #expect(values.week == WeekKey(year: 2027, week: 13) && values.values["cardio"] == .value("3"))
        // A text in a field read as text stays as written.
        #expect(values.values["mobilitaet"] == .value("2 × 15 Minuten") && values.values["klettern"] == .open)
        // KW12's values are not touched; KW13 carries what it doesn't say.
        let resolved = PlanForm.resolve(section: second.sections[0], week: WeekKey(year: 2027, week: 13),
                                        answers: first.formAnswers + second.formAnswers)
        #expect(resolved.first { $0.id == "trainingswoche" }?.origin == .carried(from: WPNoteFixture.planWeek))
        // "0" in KW12 is nothing to carry over.
        #expect(resolved.first { $0.id == "tennis" }?.origin == .empty)
    }

    @Test func newFeedbackQuestionsAndExistingAnswers() throws {
        let note = """
        3 RÜCKMELDUNG
        Wie gut habe ich diese Woche umgesetzt, was ich mir vorgenommen hatte? (1-10)
        6 – zu viel Arbeit
        Hast du genug geschlafen?
        Ja
        Welcher Abend war der schönste?
        Der Freitag.
        """
        let result = WeekNoteImport.parse(note, goals: [])
        var survey = PlanSurvey.feedback
        survey.personLabel = "Partner:in"
        var existing = PlanSurveyAnswers(week: WPNoteFixture.recapWeek, surveyID: survey.id, respondent: "Partner:in", source: .shared,
                                         createdAt: WPNoteFixture.stamp)
        existing.set(.init(text: "Auf genug Schlaf"), for: survey.questions[5])
        let (updated, answers) = result.feedbackRecords(week: WPNoteFixture.recapWeek, survey: survey, existing: existing,
                                                        now: WPNoteFixture.stamp)
        let changed = try #require(updated)
        #expect(changed.questions.count == 9)
        #expect(changed.questions.suffix(2).map(\.id) == ["q-hast-du-genug-geschlafen", "q-welcher-abend-war-der-schoenste"])
        #expect(changed.questions.suffix(2).map(\.kind) == [.yesNo, .text])
        #expect(changed.createdAt == WPNoteFixture.stamp && changed.modifiedAt == WPNoteFixture.stamp)
        let merged = try #require(answers)
        #expect(merged.respondent == "Partner:in" && merged.source == .shared && merged.answers.count == 4)
        #expect(merged.answer("zufrieden") == .init(score: 6, text: "zu viel Arbeit") && merged.answer("achten") == .init(text: "Auf genug Schlaf"))
        #expect(merged.answer("q-hast-du-genug-geschlafen") == .init(yes: true))
        #expect(merged.questionTexts["q-welcher-abend-war-der-schoenste"] == "Welcher Abend war der schönste?")
        // A role given by the app wins.
        let named = result.feedbackRecords(week: WPNoteFixture.recapWeek, survey: survey, existing: nil, respondent: "Freund:in")
        #expect(named.answers?.respondent == "Freund:in" && named.answers?.source == .here)
        // No feedback in the note: nothing.
        let none = WeekNoteImport.parse("2 RÜCKBLICK\nGut.", goals: []).feedbackRecords(week: WPNoteFixture.recapWeek, survey: survey, existing: nil)
        #expect(none.survey == nil && none.answers == nil)
    }

    @Test func recapQuestionsReadForTheStoredKind() {
        let note = """
        Rückblick
        Ruhige Woche.
        Was hat gut funktioniert?
        Der Lauftreff.
        Warum war ich so müde?
        Zu wenig Schlaf.
        Wie war der Schlaf? (1–10)
        5
        """
        var recap = PlanSurvey.recap
        recap.questions.append(.init(id: "q-schlaf", text: "Wie war der Schlaf?", kind: .scale10))
        let reflections = WeekNoteImport.parse(note, goals: []).recapReflections(survey: recap)
        // Known questions under their fields, a question the recap doesn't ask goes into the free text.
        #expect(reflections["wiederholen"] == "Der Lauftreff.")
        #expect(reflections["frage.q-schlaf"] == "5/10")
        #expect(reflections["rueckblick.frei"] == "Ruhige Woche.\n\nWarum war ich so müde?\nZu wenig Schlaf.")
        #expect(reflections.count == 3)
    }

    @Test func blocksWithoutAGoalAndAHeaderField() throws {
        let note = """
        4 MUST HAVES
        Fokus der Woche: Projekt A
        Ein Satz für alle Tage.
        **Hobby**
        - Kochen: neues Rezept
        - Kochen: zweites Rezept
        """
        let result = WeekNoteImport.parse(note, goals: WPNoteFixture.goals)
        #expect(result.headerFields.map(\.label) == ["Fokus der Woche"] && result.headerNote == "Ein Satz für alle Tage.")
        let records = result.records(recapWeek: WPNoteFixture.recapWeek, planWeek: WPNoteFixture.planWeek, surveys: live.surveys,
                                     surveyAnswers: [], sections: live.sections, formAnswers: [], now: WPNoteFixture.stamp)
        #expect(records.sections.map(\.id) == ["kopf", "abschnitt-hobby"])
        let hobby = try #require(records.sections.last)
        // A new section after the others, two lines with one label: two fields.
        #expect(hobby.title == "Hobby" && hobby.goalKey == nil && hobby.order == 50 && hobby.formFields.map(\.id) == ["kochen", "kochen-2"])
        #expect(records.sections[0].formFields.last?.id == "fokus-der-woche")
        let header = try #require(records.formAnswers.first { $0.sectionID == "kopf" })
        #expect(header.values["fokus-der-woche"] == .value("Projekt A") && header.note == "Ein Satz für alle Tage.")
        #expect(records.reflections.isEmpty && records.surveyAnswers.isEmpty && !records.isEmpty)
    }
}
