import Foundation
import SwiftData
import BinisoftKit
import ThaliaCore

// Kv12 (A2, "Woche mit Thalia planen"): the store side of the planning wizard – the questionnaires and their answers, the
// "Kommende Woche" form with its defaults, the text of prompt section F and the import of a pasted weekly note. The
// records are JSON `AppSetting`s (`PlanSurvey`, `PlanSurveyAnswers`, `PlanFormSection`, `PlanFormAnswers`; Core's
// Planning/WeekPlanning.swift) written through `write`/`commit` like every v10 record: one copy per key, unknown fields
// kept, deleting sets `deletedAt` (a deleted form section comes back with "Abschnitt zurückholen" in the form, not
// through "Zuletzt gelöscht"), and every change returns what it replaced. The recap's answers
// are the week's `Reflection` rows (scope = the week, field = the question id), shared with "Woche abschließen".
// Nothing here changes a plan or a score: the AI only proposes, the import preview decides (`SettingKeys.week(of:)` is nil
// for these keys, so no week is scored again). Logs carry counts only – the answers are the person's own words.

/// What "Übernehmen" of a pasted weekly note changed – `undoWeekNote(_:)` puts it back (the records exactly, the recap's
/// `Reflection` texts as they were).
struct WeekNoteApplied {
    /// The records written (questionnaires, answers, form sections, form values).
    var change = RecordChange()
    /// The recap week's `Reflection` scope ("2027-W02").
    var scope = ""
    /// The recap texts before, by field ("" where there was none).
    var previousReflections: [String: String] = [:]

    var isEmpty: Bool { change.isEmpty && previousReflections.isEmpty }
}

extension TrackerStore {
    // MARK: Weeks

    /// The week the planning of `target` looks back on – the recap, the feedback and the summary of step 1: the week the
    /// planning prompt starts from (`planningSourceWeek`), or the week before `target` when no earlier week has a plan.
    func planningRecapWeek(for target: WeekKey) -> WeekKey {
        planningSourceWeek(for: target) ?? target.adding(weeks: -1)
    }

    /// The annual goals as records (the form's built-in sections, the note's category blocks).
    func planningGoalRecords() -> [GoalRecord] {
        liveGoals().map(\.record)
    }

    // MARK: Questionnaires

    /// The questionnaires as shown: the built-in recap and feedback (a stored copy replacing each), then the own ones.
    func planSurveys() -> [PlanSurvey] {
        PlanSurvey.surveys(stored: records(PlanSurvey.self, includeDeleted: true))
    }

    /// The questionnaire with `id` as shown; the built-in one when nothing usable is stored.
    func planSurvey(_ id: String) -> PlanSurvey {
        if let shown = PlanSurvey.survey(id, stored: records(PlanSurvey.self, includeDeleted: true)) { return shown }
        return PlanSurvey.builtIn.first { $0.id == id } ?? PlanSurvey(id: id, title: id)
    }

    /// Saves a questionnaire (new or edited; a built-in one is stored under its own id). Question texts trimmed, empty
    /// questions left out.
    @discardableResult
    func savePlanSurvey(_ survey: PlanSurvey) -> RecordChange {
        var copy = survey
        copy.title = survey.title.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.personLabel = survey.personLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.questions = survey.questions.compactMap { (question: PlanSurvey.Question) -> PlanSurvey.Question? in
            var trimmed = question
            trimmed.text = question.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.text.isEmpty ? nil : trimmed
        }
        if copy.createdAt == Date(timeIntervalSince1970: 0) { copy.createdAt = Date() }
        copy.deletedAt = nil
        AppLog.info("Planning: questionnaire saved (\(copy.questions.count) questions)", category: "store")
        return save(copy)
    }

    /// Every stored answer record (all weeks and questionnaires, not in the trash).
    func planSurveyAnswers() -> [PlanSurveyAnswers] {
        records(PlanSurveyAnswers.self)
    }

    /// One week's answers to a questionnaire (the newest copy, not in the trash); nil when none are stored.
    func planSurveyAnswers(week: WeekKey, surveyID: String) -> PlanSurveyAnswers? {
        record(PlanSurveyAnswers.self, key: PlanSurveyAnswers.key(week: week, surveyID: surveyID)).flatMap { $0.isInTrash ? nil : $0 }
    }

    /// Saves one week's answers to a questionnaire. Nothing stored and nothing answered: nothing is written.
    @discardableResult
    func savePlanSurveyAnswers(_ answers: PlanSurveyAnswers) -> RecordChange {
        let stored: PlanSurveyAnswers? = record(PlanSurveyAnswers.self, key: answers.settingKey)
        guard stored != nil || answers.hasAnswers || !answers.respondent.trimmingCharacters(in: .whitespaces).isEmpty else {
            return RecordChange()
        }
        var copy = answers
        copy.respondent = answers.respondent.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.deletedAt = nil
        if let stored { copy.createdAt = stored.createdAt }
        return save(copy)
    }

    // MARK: The recap (Reflection rows)

    /// The week's `Reflection` texts by field (the newest copy of each) – the recap's answers and the close-week sheet's.
    func planningReflections(week: WeekKey) -> [String: String] {
        let scope: String = week.string
        let rows: [Reflection] = fetch(FetchDescriptor<Reflection>(predicate: #Predicate<Reflection> { $0.scope == scope }))
            .sorted { $0.modifiedAt < $1.modifiedAt }
        var result: [String: String] = [:]
        for row in rows { result[row.field] = row.text }
        return result
    }

    /// The recap's answers for `week`, read from its `Reflection` rows.
    func recapAnswers(week: WeekKey, survey: PlanSurvey) -> PlanSurveyAnswers {
        PlanSurveyAnswers.fromReflections(week: week, survey: survey, reflections: planningReflections(week: week))
    }

    /// Saves the answer to one recap question as its `Reflection` row ("" clears it) – the same row the close-week sheet
    /// shows for the built-in questions.
    func saveRecapAnswer(week: WeekKey, question: PlanSurvey.Question, answer: PlanSurveyAnswers.Answer) {
        let text: String = answer.isEmpty ? "" : answer.line(for: question.kind)
        setReflection(scope: week.string, field: PlanSurvey.reflectionField(forQuestion: question.id), text: text)
    }

    // MARK: The "Kommende Woche" form

    /// The form's sections as shown: the header first, then one per annual goal and the own ones (stored copies win).
    func planFormSections() -> [PlanFormSection] {
        PlanForm.sections(stored: records(PlanFormSection.self, includeDeleted: true), goals: planningGoalRecords())
    }

    /// Saves a form section (new or edited; a built-in one is stored under its own id). Title and labels trimmed, fields
    /// without a label left out.
    @discardableResult
    func savePlanFormSection(_ section: PlanFormSection) -> RecordChange {
        var copy = section
        copy.title = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.formFields = section.formFields.compactMap { (field: PlanFormSection.Field) -> PlanFormSection.Field? in
            var trimmed = field
            trimmed.label = field.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let unit: String = (field.unit ?? "").trimmingCharacters(in: .whitespaces)
            trimmed.unit = unit.isEmpty ? nil : unit
            return trimmed.label.isEmpty ? nil : trimmed
        }
        if copy.createdAt == Date(timeIntervalSince1970: 0) { copy.createdAt = Date() }
        AppLog.info("Planning: form section saved (\(copy.formFields.count) fields)", category: "store")
        return save(copy)
    }

    /// Deletes a form section (a built-in goal section stays hidden until it is brought back with
    /// `restorePlanFormSection`; the header can't go). Its values stay with their weeks.
    @discardableResult
    func trashPlanFormSection(_ section: PlanFormSection) -> RecordChange {
        guard !section.isHeader else { return RecordChange() }
        var copy = section
        if copy.createdAt == Date(timeIntervalSince1970: 0) { copy.createdAt = Date() }
        return save(copy.trashed())
    }

    /// The deleted form sections, the last deleted first ("Abschnitt zurückholen" in "Kommende Woche").
    func deletedPlanFormSections() -> [PlanFormSection] {
        PlanForm.deletedSections(stored: records(PlanFormSection.self, includeDeleted: true))
    }

    /// Brings a deleted form section back, with its fields as they were.
    @discardableResult
    func restorePlanFormSection(_ section: PlanFormSection) -> RecordChange {
        guard section.deletedAt != nil else { return RecordChange() }
        AppLog.info("Planning: form section restored (\(section.formFields.count) fields)", category: "store")
        return save(section.restored())
    }

    /// A new own section after the others (not saved): id "abschnitt-<slug>", one text field "Änderungen für diese Woche".
    func newPlanFormSection(title: String, after sections: [PlanFormSection]) -> PlanFormSection {
        let taken: Set<String> = Set(records(PlanFormSection.self, includeDeleted: true).map(\.id) + sections.map(\.id))
        let base: String = "abschnitt-" + PlanFormSection.slug(title)
        var id = base
        var number = 2
        while taken.contains(id) {
            id = "\(base)-\(number)"
            number += 1
        }
        let order: Int = (sections.map(\.order).max() ?? 0) + 10
        return PlanFormSection(id: id, title: title, order: order, formFields: [
            PlanFormSection.Field(id: PlanForm.changesFieldID, label: "Änderungen für diese Woche", kind: .text, carry: .fresh),
        ])
    }

    /// Every stored form value record (all weeks – the defaults come from earlier weeks).
    func planFormAnswers() -> [PlanFormAnswers] {
        records(PlanFormAnswers.self)
    }

    /// Saves one week's values of a section. Nothing stored and nothing entered: nothing is written.
    @discardableResult
    func savePlanFormAnswers(_ answers: PlanFormAnswers) -> RecordChange {
        let stored: PlanFormAnswers? = record(PlanFormAnswers.self, key: answers.settingKey)
        guard stored != nil || !answers.isEmpty else { return RecordChange() }
        var copy = answers
        copy.deletedAt = nil
        if let stored { copy.createdAt = stored.createdAt }
        return save(copy)
    }

    /// The form for `target`: every section with each field's value and where it comes from.
    func resolvedPlanForm(for target: WeekKey) -> [PlanForm.ResolvedSection] {
        PlanForm.resolve(sections: planFormSections(), week: target, answers: planFormAnswers())
    }

    // MARK: Prompt section F

    /// The statements gathered in the app for planning `target` (`WeekPlanningText.own`): the recap and the feedback of
    /// the week it looks back on, the form for `target`. Empty when nothing is filled in.
    func planningOwnText(for target: WeekKey) -> String {
        let recapWeek: WeekKey = planningRecapWeek(for: target)
        let recap: PlanSurvey = planSurvey(PlanSurvey.recapID)
        let feedback: PlanSurvey = planSurvey(PlanSurvey.feedbackID)
        let feedbackAnswers: PlanSurveyAnswers = planSurveyAnswers(week: recapWeek, surveyID: feedback.id)
            ?? PlanSurveyAnswers(week: recapWeek, surveyID: feedback.id)
        let own: String = WeekPlanningText.own(week: target,
                                               recap: FilledSurvey(survey: recap, answers: recapAnswers(week: recapWeek, survey: recap)),
                                               feedback: FilledSurvey(survey: feedback, answers: feedbackAnswers),
                                               sections: resolvedPlanForm(for: target))
        AppLog.info("Planning: own statements for \(target.string) (\(own.count) characters)", category: "store")
        return own
    }

    // MARK: A pasted weekly note

    /// The records a pasted note gives for planning `target` (nothing is saved): the recap and the feedback for the week it
    /// looks back on, the coming week's values for `target`.
    func weekNoteRecords(_ result: WeekNoteImport.Result, target: WeekKey, respondent: String? = nil) -> WeekNoteImport.Records {
        result.records(recapWeek: planningRecapWeek(for: target), planWeek: target, surveys: planSurveys(),
                       surveyAnswers: planSurveyAnswers(), sections: planFormSections(), formAnswers: planFormAnswers(),
                       respondent: respondent)
    }

    /// "Übernehmen": saves what a pasted note gave – the recap into the week's `Reflection` rows, the questionnaires, the
    /// feedback's answers, the form's sections and values. Returns what it replaced (`undoWeekNote`).
    @discardableResult
    func applyWeekNote(_ records: WeekNoteImport.Records) -> WeekNoteApplied {
        var applied = WeekNoteApplied()
        applied.scope = records.recapWeek.string
        let before: [String: String] = planningReflections(week: records.recapWeek)
        for field in records.reflections.keys.sorted() {
            let text: String = (records.reflections[field] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let previous: String = before[field] ?? ""
            guard text != previous else { continue }
            applied.previousReflections[field] = previous
            setReflection(scope: applied.scope, field: field, text: text)
        }
        let now = Date()
        for survey in records.surveys { write(survey, now: now, change: &applied.change) }
        for answers in records.surveyAnswers { write(answers, now: now, change: &applied.change) }
        for section in records.sections {
            var copy = section
            if copy.createdAt == Date(timeIntervalSince1970: 0) { copy.createdAt = now }
            write(copy, now: now, change: &applied.change)
        }
        for answers in records.formAnswers { write(answers, now: now, change: &applied.change) }
        applied.change = commit(applied.change)
        AppLog.info("Planning: note taken over (\(applied.previousReflections.count) recap answers, \(applied.change.before.count) records)",
                    category: "store")
        return applied
    }

    /// Takes "Übernehmen" back: the records as they were, the recap texts as they were.
    func undoWeekNote(_ applied: WeekNoteApplied) {
        if !applied.change.isEmpty { undo(applied.change) }
        for field in applied.previousReflections.keys.sorted() {
            setReflection(scope: applied.scope, field: field, text: applied.previousReflections[field] ?? "")
        }
    }
}

extension PlanFormSection {
    /// "Mein Hobby" → "mein-hobby" (letters and digits, dashes between; "abschnitt" when nothing is left) – the id of an
    /// own section ("abschnitt-mein-hobby").
    static func slug(_ title: String) -> String {
        var out = ""
        var dash = false
        let folded: String = title.lowercased()
            .replacingOccurrences(of: "ä", with: "ae").replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue").replacingOccurrences(of: "ß", with: "ss")
            .folding(options: [.diacriticInsensitive], locale: nil)
        for scalar in folded.unicodeScalars {
            if scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) {
                if dash, !out.isEmpty { out += "-" }
                dash = false
                out.unicodeScalars.append(scalar)
                if out.count >= 40 { break }
            } else {
                dash = true
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "abschnitt" : out
    }
}
