import Foundation
import Testing
@testable import ThaliaCore

// Kv12 C2: the week planning records – keys, JSON round trips with unknown fields, built-ins, the order of
// questionnaires and form sections, resolving a week's values (carried, Offen, 0, empty). Neutral sample text only.

enum WPRecordFixture {
    static let stamp = Date(timeIntervalSince1970: 1_798_000_000)
    static let later = Date(timeIntervalSince1970: 1_798_100_000)
    static func week(_ number: Int, _ year: Int = 2027) -> WeekKey { WeekKey(year: year, week: number) }
    static let goals = [GoalRecord(key: "2", title: "Lesen und Lernen"), GoalRecord(key: "1", title: "Fitness und Gesundheit"),
                        GoalRecord(key: "10", title: "Finanzen")]

    static var fitness: PlanFormSection {
        PlanFormSection(id: "ziel-1", title: "Fitness", goalKey: "1", order: 10, formFields: [
            .init(id: "cardio", label: "Cardio", kind: .number, unit: "×"),
            .init(id: "termine", label: "Termine", kind: .list, carry: .fresh),
            .init(id: "tennis", label: "Tennis"),
            .init(id: "mobilitaet", label: "Mobilität"),
        ], createdAt: stamp)
    }

    static func answers(_ week: WeekKey, _ values: [String: PlanFormAnswers.FieldValue], note: String = "", at date: Date = stamp,
                        deleted: Bool = false) -> PlanFormAnswers {
        PlanFormAnswers(week: week, sectionID: "ziel-1", values: values, note: note, createdAt: date, deletedAt: deleted ? date : nil)
    }
}

@Suite("Kv12 week planning: records and keys")
struct WeekPlanningRecordTests {
    @Test func prefixesAreBackedUpButNeverAWeek() {
        let prefixes = [SettingKeys.planSurvey, SettingKeys.planSurveyAnswers, SettingKeys.planFormSection, SettingKeys.planFormAnswers]
        #expect(prefixes == ["plan.survey.", "plan.answer.", "plan.form.", "plan.week."])
        for prefix in prefixes {
            #expect(SettingKeys.all.contains(prefix) && SettingKeys.records.contains(prefix), "\(prefix)")
        }
        let keys = [PlanSurvey.feedback.settingKey, PlanSurveyAnswers.key(week: WPRecordFixture.week(2), surveyID: "rueckmeldung"),
                    WPRecordFixture.fitness.settingKey, PlanFormAnswers.key(week: WPRecordFixture.week(3), sectionID: "ziel-1")]
        #expect(keys == ["plan.survey.rueckmeldung", "plan.answer.2027-W02.rueckmeldung", "plan.form.ziel-1", "plan.week.2027-W03.ziel-1"])
        for key in keys {
            #expect(SettingKeys.isV10(key) && PlanCSV.isBackupSetting(key), "\(key)")
            // Saving one never scores a week anew.
            #expect(SettingKeys.week(of: key) == nil && SettingKeys.day(of: key) == nil, "\(key)")
        }
        // The plan basis keys are not taken by the new prefixes.
        for prefix in prefixes { #expect(!SettingKeys.planBasis.hasPrefix(prefix) && !SettingKeys.periodRule.hasPrefix(prefix)) }
    }

    @Test func surveyRoundTripsAndKeepsUnknownFields() throws {
        let json = """
        {"v":3,"id":"eigen","title":"Abendfragen","audience":"person","personLabel":"Partner:in","order":4,"farbe":"blau",
         "questions":[{"id":"a","text":"Wie war der Abend?","kind":"scale10Reason","hilfe":"kurz"},{"id":"b","text":"Neu?","kind":"skala5"}],
         "createdAt":"2026-12-01T10:00:00.000Z","modifiedAt":"2026-12-02T10:00:00.000Z"}
        """
        let survey = try #require(PlanSurvey(settingValue: json))
        #expect(survey.id == "eigen" && survey.title == "Abendfragen" && survey.audience == .person && survey.personLabel == "Partner:in")
        #expect(survey.order == 4 && survey.questions.map(\.id) == ["a", "b"])
        #expect(survey.questions[0].kind == .scale10Reason && survey.questions[0].unknown["hilfe"] == .string("kurz"))
        // An unknown kind reads as text and is kept.
        #expect(survey.questions[1].kind == .text && survey.questions[1].kindText == "skala5")
        let again = try #require(PlanSurvey(settingValue: survey.settingValue))
        #expect(again == survey)
        let object = try #require(JSONText.object(survey.settingValue))
        #expect(object["farbe"] == .string("blau") && object["v"] == .number(3))
        let first = try #require(object["questions"]?.arrayValue?.first?.objectValue)
        #expect(first["hilfe"] == .string("kurz"))
        // Missing fields read as defaults.
        let bare = try #require(PlanSurvey(settingValue: "{}", key: "plan.survey.leer"))
        #expect(bare.id == "leer" && bare.audience == .me && bare.personLabel == PlanSurvey.defaultPersonLabel && bare.questions.isEmpty)
    }

    @Test func answersRoundTripAndTakeWeekAndSurveyFromTheKey() throws {
        var answers = PlanSurveyAnswers(week: WPRecordFixture.week(2), surveyID: PlanSurvey.feedbackID, respondent: "Partner:in",
                                        source: .shared, createdAt: WPRecordFixture.stamp)
        let feedback = PlanSurvey.feedback
        answers.set(.init(score: 8, text: "Fast alles geschafft"), for: feedback.questions[0])
        answers.set(.init(yes: true), for: feedback.questions[1])
        answers.set(.init(), for: feedback.questions[2])
        #expect(answers.id == "2027-W02.rueckmeldung" && answers.settingKey == "plan.answer.2027-W02.rueckmeldung")
        #expect(answers.answers.count == 2 && answers.questionTexts["zufrieden"] == "Wie gut habe ich diese Woche umgesetzt, was ich mir vorgenommen hatte?")
        #expect(answers.answer("kontakt") == nil && answers.hasAnswers && answers.source == .shared)
        let again = try #require(PlanSurveyAnswers(settingValue: answers.settingValue, key: answers.settingKey))
        #expect(again == answers)
        // A copy without week and survey in its JSON takes both from the key.
        let bare = try #require(PlanSurveyAnswers(settingValue: #"{"answers":{"x":{"score":11,"yes":"ja","text":"t","neu":1}}}"#,
                                                  key: "plan.answer.2027-W05.eigen.zwei"))
        #expect(bare.week == WPRecordFixture.week(5) && bare.surveyID == "eigen.zwei")
        // A score is kept within 0…10, a "ja" reads as yes, unknown fields of an answer stay.
        #expect(bare.answers["x"]?.score == 10 && bare.answers["x"]?.yes == true && bare.answers["x"]?.unknown["neu"] == .number(1))
        // Decoding a prefix finds it.
        let decoded = SettingRecords.decode(PlanSurveyAnswers.self, from: [StoredSetting(key: answers.settingKey, value: answers.settingValue)])
        #expect(decoded == [answers])
    }

    @Test func sectionAndValuesRoundTrip() throws {
        var section = WPRecordFixture.fitness
        section.unknown["farbe"] = .string("grün")
        section.formFields[0].unknown["ziel"] = .number(3)
        let again = try #require(PlanFormSection(settingValue: section.settingValue))
        #expect(again == section && again.field("cardio")?.unit == "×" && again.field("termine")?.carry == .fresh)
        #expect(again.field("tennis")?.carry == .previousWeek && again.field("tennis")?.kind == .text)
        let object = try #require(JSONText.object(section.settingValue))
        #expect(object["fields"]?.arrayValue?.count == 4 && object["goalKey"] == .string("1") && object["isHeader"] == .bool(false))
        // An unknown kind and carry read as text / "vorwoche".
        let odd = try #require(PlanFormSection(settingValue: #"{"id":"x","fields":[{"id":"f","label":"F","kind":"uhrzeit","carry":"plan"}]}"#))
        #expect(odd.formFields[0].kind == .text && odd.formFields[0].carry == .previousWeek && odd.formFields[0].kindText == "uhrzeit")

        var values = PlanFormAnswers(week: WPRecordFixture.week(3), sectionID: "ziel-1", note: "Knie schonen.", createdAt: WPRecordFixture.stamp)
        values.set("cardio", .value("2"))
        values.set("tennis", .nothing)
        values.set("mobilitaet", .open)
        values.set("termine", .value("A"))
        values.set("termine", nil)
        #expect(values.id == "2027-W03.ziel-1" && values.values.count == 3 && !values.isEmpty)
        #expect(PlanFormAnswers.FieldValue.open.value.isEmpty && PlanFormAnswers.FieldValue(state: .nothing, value: "x").value.isEmpty)
        let read = try #require(PlanFormAnswers(settingValue: values.settingValue, key: values.settingKey))
        #expect(read == values && read.values["tennis"]?.state == .nothing && read.values["mobilitaet"]?.state == .open)
        // The section id may carry a dot: only the first dot after the week splits.
        let dotted = try #require(PlanFormAnswers(settingValue: "{}", key: "plan.week.2027-W03.ziel.1"))
        #expect(dotted.week == WPRecordFixture.week(3) && dotted.sectionID == "ziel.1")
        // An unknown state is kept and reads as no entry.
        let unknown = try #require(PlanFormAnswers(settingValue: #"{"week":"2027-W03","sectionID":"s","values":{"f":{"state":"spaeter","value":"1"}}}"#))
        #expect(unknown.values["f"]?.state == nil && unknown.values["f"]?.stateText == "spaeter")
    }

    @Test func builtInSurveysUseTheExistingReflectionIDs() {
        let recap = PlanSurvey.recap
        #expect(recap.id == "rueckblick" && recap.title == "Mein Rückblick" && recap.audience == .me)
        #expect(recap.questions.first?.id == PlanSurvey.recapFreeQuestionID && recap.questions.first?.text == "Wie war die Woche? (in eigenen Worten)")
        #expect(Array(recap.questions.dropFirst().map(\.id)) == ReflectionQuestion.week.map(\.id))
        let feedback = PlanSurvey.feedback
        #expect(feedback.id == "rueckmeldung" && feedback.title == "Rückmeldung" && feedback.audience == .person)
        #expect(feedback.personLabel == "Nahestehende Person" && feedback.questions.count == 7)
        #expect(feedback.questions.map(\.kind) == [.scale10Reason, .yesNo, .yesNo, .text, .text, .text, .text])
        // The recap's built-in ids are stored as they are, an own question under "frage.".
        #expect(PlanSurvey.reflectionField(forQuestion: "interpretation") == "interpretation")
        #expect(PlanSurvey.reflectionField(forQuestion: "rueckblick.frei") == "rueckblick.frei")
        #expect(PlanSurvey.reflectionField(forQuestion: "q-schlaf") == "frage.q-schlaf")
        #expect(PlanSurvey.questionID(forReflectionField: "frage.q-schlaf") == "q-schlaf")
        #expect(PlanSurvey.questionID(forReflectionField: "journal") == nil && PlanSurvey.questionID(forReflectionField: "aendern") == "aendern")
        #expect(PlanSurvey.newQuestionID(text: "Wie zufrieden?", in: [.init(id: "q-wie-zufrieden", text: "")]) == "q-wie-zufrieden-2")
    }

    @Test func surveysInOrderWithStoredCopiesAndTheTrash() {
        var feedback = PlanSurvey.feedback
        feedback.title = "Rückmeldung Partner:in"
        feedback.modifiedAt = WPRecordFixture.later
        var deletedRecap = PlanSurvey.recap
        deletedRecap.title = "Alt"
        deletedRecap.deletedAt = WPRecordFixture.stamp
        let own = PlanSurvey(id: "eigen", title: "Abend", order: 0, createdAt: WPRecordFixture.stamp)
        let gone = PlanSurvey(id: "weg", title: "Weg", createdAt: WPRecordFixture.stamp, deletedAt: WPRecordFixture.stamp)
        let shown = PlanSurvey.surveys(stored: [feedback, deletedRecap, own, gone])
        // A built-in in the trash comes back as built; own ones in the trash stay away; by order, then title.
        #expect(shown.map(\.id) == ["eigen", "rueckblick", "rueckmeldung"])
        #expect(shown[1].title == "Mein Rückblick" && shown[2].title == "Rückmeldung Partner:in")
        #expect(PlanSurvey.survey("weg", stored: [gone]) == nil && PlanSurvey.survey("rueckmeldung", stored: [])?.isBuiltIn == true)
    }

    @Test func formSectionsBuiltInPerGoalAndStoredOverride() {
        let built = PlanForm.sections(stored: [], goals: WPRecordFixture.goals)
        #expect(built.map(\.id) == ["kopf", "ziel-1", "ziel-2", "ziel-10"])
        #expect(built[0].isHeader && built[0].title == "Diese Woche")
        #expect(built[0].formFields.map(\.id) == ["besonderheiten", "prioritaeten", "zusagen"])
        #expect(built[0].formFields.map(\.carry) == [.fresh, .previousWeek, .fresh] && built[0].formFields.allSatisfy { $0.kind == .list })
        #expect(built[1].title == "Fitness und Gesundheit" && built[1].goalKey == "1")
        #expect(built[1].formFields == [.init(id: "aenderungen", label: "Änderungen für diese Woche", kind: .text, carry: .fresh)])

        var edited = WPRecordFixture.fitness
        edited.order = 40
        var deletedGoal = PlanForm.goalSection(WPRecordFixture.goals[0], order: 20)
        deletedGoal.deletedAt = WPRecordFixture.stamp
        deletedGoal.modifiedAt = WPRecordFixture.later
        var deletedHeader = PlanForm.header
        deletedHeader.deletedAt = WPRecordFixture.stamp
        let own = PlanFormSection(id: "abschnitt-hobby", title: "Hobby", order: 15, createdAt: WPRecordFixture.stamp)
        let shown = PlanForm.sections(stored: [edited, deletedGoal, deletedHeader, own], goals: WPRecordFixture.goals)
        // The header always first and back as built; a goal section in the trash stays hidden; a stored copy replaces
        // the built-in and sorts by its own order.
        #expect(shown.map(\.id) == ["kopf", "abschnitt-hobby", "ziel-10", "ziel-1"])
        #expect(shown[0].deletedAt == nil && shown[3].title == "Fitness")
    }

    @Test func deletedSectionsCanComeBack() {
        var goal = PlanForm.goalSection(WPRecordFixture.goals[1], order: 10)
        goal.deletedAt = WPRecordFixture.stamp
        goal.modifiedAt = WPRecordFixture.stamp
        var hobby = PlanFormSection(id: "abschnitt-hobby", title: "Hobby", order: 15, createdAt: WPRecordFixture.stamp)
        hobby.deletedAt = WPRecordFixture.later
        hobby.modifiedAt = WPRecordFixture.later
        // A section restored later (its newest copy is live) and the header never show up.
        var garden = PlanFormSection(id: "abschnitt-garten", title: "Garten", order: 20, createdAt: WPRecordFixture.stamp)
        garden.deletedAt = WPRecordFixture.stamp
        let restoredGarden = garden.restored(now: WPRecordFixture.later)
        var header = PlanForm.header
        header.deletedAt = WPRecordFixture.stamp
        let deleted = PlanForm.deletedSections(stored: [goal, hobby, garden, restoredGarden, header])
        #expect(deleted.map(\.id) == ["abschnitt-hobby", goal.id])
        // Back from the trash, the goal's section shows again.
        let shown = PlanForm.sections(stored: [goal.restored(now: WPRecordFixture.later)], goals: WPRecordFixture.goals)
        #expect(shown.map(\.id).contains(goal.id))
        #expect(!PlanForm.sections(stored: [goal], goals: WPRecordFixture.goals).map(\.id).contains(goal.id))
    }
}

@Suite("Kv12 week planning: a week's values")
struct WeekPlanningResolveTests {
    @Test func thisWeekCarriedOpenNothingAndEmpty() {
        let section = WPRecordFixture.fitness
        let all = [
            WPRecordFixture.answers(WPRecordFixture.week(1), ["cardio": .value("3"), "termine": .value("Lauf"), "tennis": .value("Halle")]),
            WPRecordFixture.answers(WPRecordFixture.week(2), ["cardio": .nothing, "tennis": .value("Platz")], note: "Alt"),
            WPRecordFixture.answers(WPRecordFixture.week(3), ["tennis": .nothing, "mobilitaet": .open], note: "Knie schonen."),
            // Another section's values and a later week never count.
            PlanFormAnswers(week: WPRecordFixture.week(2), sectionID: "ziel-2", values: ["cardio": .value("9")], createdAt: WPRecordFixture.stamp),
            WPRecordFixture.answers(WPRecordFixture.week(4), ["cardio": .value("5")]),
        ]
        let resolved = PlanForm.resolve(section: section, week: WPRecordFixture.week(3), answers: all)
        #expect(resolved.map(\.id) == ["cardio", "termine", "tennis", "mobilitaet"])
        // Carried: the latest earlier week with a value ("0" in KW2 is no value to carry).
        #expect(resolved[0].origin == .carried(from: WPRecordFixture.week(1)) && resolved[0].value == "3" && resolved[0].chip == "wie KW1")
        // A field that starts new each week carries nothing.
        #expect(resolved[1].origin == .empty && resolved[1].value.isEmpty && !resolved[1].hasContent && resolved[1].chip == nil)
        #expect(resolved[2].origin == PlanForm.Origin.none && resolved[2].chip == "0" && resolved[2].defaultValue == "Platz")
        #expect(resolved[3].origin == .open && resolved[3].chip == "Offen")
        let sections = PlanForm.resolve(sections: [section], week: WPRecordFixture.week(3), answers: all)
        #expect(sections.count == 1 && sections[0].note == "Knie schonen." && sections[0].hasContent)
    }

    @Test func aValueSetThisWeekSaysChangedOrLikeTheDefault() {
        let section = WPRecordFixture.fitness
        let all = [
            WPRecordFixture.answers(WPRecordFixture.week(2), ["cardio": .value("2"), "tennis": .value("Halle")]),
            WPRecordFixture.answers(WPRecordFixture.week(3), ["cardio": .value("3"), "tennis": .value(" halle "), "mobilitaet": .value("  ")]),
        ]
        let resolved = PlanForm.resolve(section: section, week: WPRecordFixture.week(3), answers: all)
        #expect(resolved[0].origin == .thisWeek && resolved[0].value == "3" && resolved[0].chip == "geändert")
        #expect(resolved[0].defaultValue == "2" && resolved[0].defaultWeek == WPRecordFixture.week(2))
        #expect(resolved[2].origin == .thisWeek && resolved[2].chip == "wie KW2")
        // A blank value counts as no entry; nothing earlier: empty.
        #expect(resolved[3].origin == .empty)
        // Without any earlier week a set value has no chip.
        let alone = PlanForm.resolve(section: section, week: WPRecordFixture.week(2), answers: all)
        #expect(alone[0].origin == .thisWeek && alone[0].chip == nil)
    }

    @Test func trashAndDuplicatesAndUnknownStates() {
        let section = WPRecordFixture.fitness
        var unknown = PlanFormAnswers.FieldValue.value("7")
        unknown.stateText = "spaeter"
        let all = [
            WPRecordFixture.answers(WPRecordFixture.week(1), ["cardio": .value("1")]),
            WPRecordFixture.answers(WPRecordFixture.week(2), ["cardio": .value("4")], deleted: true),
            WPRecordFixture.answers(WPRecordFixture.week(3), ["cardio": unknown], at: WPRecordFixture.stamp),
            WPRecordFixture.answers(WPRecordFixture.week(3), ["tennis": .value("Neu")], at: WPRecordFixture.later),
        ]
        let resolved = PlanForm.resolve(section: section, week: WPRecordFixture.week(3), answers: all)
        // The trash doesn't count; of two copies of one week the newer counts; an unknown state is no entry.
        #expect(resolved[0].origin == .carried(from: WPRecordFixture.week(1)) && resolved[0].value == "1")
        #expect(resolved[2].origin == .thisWeek && resolved[2].value == "Neu")
        #expect(PlanForm.answers(week: WPRecordFixture.week(3), sectionID: "ziel-1", in: all)?.modifiedAt == WPRecordFixture.later)
    }

    @Test func answerLinesAndReflections() {
        typealias Answer = PlanSurveyAnswers.Answer
        #expect(Answer(score: 8, text: "Mehr Zeit").line == "8/10 – Mehr Zeit" && Answer(score: 8).line == "8/10")
        #expect(Answer(yes: false, text: "Zu wenig").line == "nein – Zu wenig" && Answer(yes: true).line == "ja")
        #expect(Answer(text: " Gut. ").line == "Gut." && Answer(score: 7, yes: true).line == "7/10, ja")
        #expect(Answer(line: "8/10 – Mehr Zeit", kind: .scale10Reason) == Answer(score: 8, text: "Mehr Zeit"))
        #expect(Answer(line: "9", kind: .scale10) == Answer(score: 9))
        #expect(Answer(line: "nein – Zu wenig", kind: .yesNoReason) == Answer(yes: false, text: "Zu wenig"))
        #expect(Answer(line: "Ja", kind: .yesNo) == Answer(yes: true))
        // A text question keeps everything as text.
        #expect(Answer(line: "8/10 – ja", kind: .text) == Answer(text: "8/10 – ja"))
        #expect(Answer(line: "Jahresende", kind: .yesNo) == Answer(text: "Jahresende"))

        var recap = PlanSurvey.recap
        recap.questions.append(.init(id: "q-schlaf", text: "Wie war der Schlaf?", kind: .scale10Reason))
        let reflections = ["rueckblick.frei": "Ruhige Woche.", "wiederholen": "Lauftreff Dienstag", "frage.q-schlaf": "6/10 – zu spät",
                           "journal": "ja", "aendern": "  "]
        let answers = PlanSurveyAnswers.fromReflections(week: WPRecordFixture.week(2), survey: recap, reflections: reflections)
        #expect(answers.surveyID == "rueckblick" && answers.answers.count == 3)
        #expect(answers.answer("q-schlaf") == Answer(score: 6, text: "zu spät") && answers.answer("aendern") == nil)
        #expect(answers.questionTexts["wiederholen"] == "Was hat gut genug funktioniert, um es zu wiederholen?")
        let back = answers.reflections(survey: recap)
        #expect(back["frage.q-schlaf"] == "6/10 – zu spät" && back["rueckblick.frei"] == "Ruhige Woche." && back["aendern"] == "")
        #expect(back["journal"] == nil && back.count == recap.questions.count)
    }

    @Test func answerLinesRoundTripForEveryKind() {
        typealias Answer = PlanSurveyAnswers.Answer
        // A text-only answer to a 1–10 question that starts with a number stays text.
        let counted = Answer(text: "3 Läufe geschafft")
        #expect(counted.line(for: .scale10Reason) == "– 3 Läufe geschafft")
        #expect(Answer(line: counted.line(for: .scale10Reason), kind: .scale10Reason) == counted)
        // "ja" after a score is text for a 1–10 question (no yes/no there).
        let scored = Answer(score: 8, text: "ja, war gut")
        #expect(scored.line(for: .scale10Reason) == "8/10 – ja, war gut")
        #expect(Answer(line: scored.line(for: .scale10Reason), kind: .scale10Reason) == scored)
        // A text-only answer to a yes/no question that starts with "Nein" stays text.
        let declined = Answer(text: "Nein, eher nicht")
        #expect(Answer(line: declined.line(for: .yesNoReason), kind: .yesNoReason) == declined)
        // A text that starts with the mark itself keeps it.
        let dashed = Answer(text: "– Lesen am Abend")
        #expect(Answer(line: dashed.line(for: .scale10), kind: .scale10) == dashed)
        let dashedScore = Answer(score: 4, text: "– Lesen am Abend")
        #expect(Answer(line: dashedScore.line(for: .scale10Reason), kind: .scale10Reason) == dashedScore)
        // Plain answers are written as before; a text question never gets the mark.
        #expect(Answer(score: 6, text: "zu spät").line(for: .scale10Reason) == "6/10 – zu spät")
        #expect(Answer(yes: true, text: "ja, gern").line(for: .yesNoReason) == "ja – ja, gern")
        #expect(Answer(line: "ja – ja, gern", kind: .yesNoReason) == Answer(yes: true, text: "ja, gern"))
        #expect(Answer(text: "3 Läufe").line(for: .text) == "3 Läufe")
        #expect(Answer(text: "12 Läufe").line(for: .scale10) == "12 Läufe")
        let cases: [(Answer, PlanSurvey.QuestionKind)] = [
            (Answer(score: 0), .scale10), (Answer(score: 10, text: "10 von 10"), .scale10Reason),
            (Answer(text: "10"), .scale10), (Answer(text: "ja"), .yesNo), (Answer(yes: false, text: "nein"), .yesNoReason),
            (Answer(text: "– "), .yesNo), (Answer(text: "Ruhige Woche"), .scale10Reason),
        ]
        for (answer, kind) in cases {
            let read = Answer(line: answer.line(for: kind), kind: kind)
            #expect(read.score == answer.score && read.yes == answer.yes)
            #expect(read.text == answer.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // The stored recap rows read back the same.
        var recap = PlanSurvey.recap
        recap.questions.append(.init(id: "q-laeufe", text: "Wie liefen die Läufe? (1–10)", kind: .scale10Reason))
        var answers = PlanSurveyAnswers(week: WPRecordFixture.week(2), surveyID: recap.id)
        answers.set(counted, for: recap.questions[recap.questions.count - 1])
        let rows = answers.reflections(survey: recap)
        #expect(rows["frage.q-laeufe"] == "– 3 Läufe geschafft")
        let again = PlanSurveyAnswers.fromReflections(week: WPRecordFixture.week(2), survey: recap, reflections: rows)
        #expect(again.answer("q-laeufe") == counted)
    }
}
