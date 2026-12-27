import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 (A2): "Woche mit Thalia planen" – the Sunday planning in five calm steps instead of a note copied into a chat:
//   1. "Rückblick KWnn": the week it looks back on (score, done and missed marks, what was missed most), a pasted weekly
//      note ("Notiz einfügen" → `WeekNoteImport` preview → Übernehmen) and the whole prompt for the manual path
//   2. "Mein Rückblick": the recap (free text first, then the questions) – the week's `Reflection` rows
//   3. "Rückmeldung": the feedback of a close person (1–10 with a reason, Ja/Nein, text) – `PlanSurveyAnswers`
//   4. "Kommende Woche KWnn": the header and one card per form section; each field shows its value and where it comes
//      from ("wie KW51", "geändert", "Offen", "0") – `PlanFormAnswers`, sections and fields `PlanFormSection`
//   5. "Plan erstellen": the recommendation (A3), the setup while something is missing, then Claude writes the plan; the
//      preview reads it, one automatic repair turn when it found skipped rows or warnings, then the answer goes to the
//      existing import (`PlanHandoff`) – nothing changes before the person confirms there.
// Everything typed is saved on its own (debounced, and when the step or the sheet changes). The questionnaires, the form
// and the store side live in WeekPlanningEditors.swift and Shared/TrackerStore+Planning.swift; the texts and the rules in
// Core (Planning/WeekPlanning.swift, Planning/WeekNoteImport.swift, AI/ThaliaAITasks.swift).
//
// Integration (for the integration agent – this file changes nothing outside it):
//   - AppSheet: `case planWithAI(WeekKey)` ("Woche mit Thalia planen", the planned week), id `"plan-ai-" + week.string`;
//     SheetContent: `case .planWithAI(let week): WeekPlanningView(week: week)`; add `.planWithAI` to
//     `isUnavailableInPractice` (the practice page reaches neither Claude nor the import).
//   - Entry points (titles in `WeekPlanningEntry`): CloseWeekView "Nächste Woche" (primary when `WeekPlanningEntry.isReady`,
//     the old prompt button stays), ImportView's planning section, the Week ⋯ menu ("KWnn mit Thalia planen"), NoPlanView,
//     the Mac menu Ablage – each `app.sheet = .planWithAI(week)` (the week to plan).
//   - Screenshots: `applyLaunchOptions()` `case "ai-plan", "ai-plan-run": sheet = .planWithAI(today.week.adding(weeks: 1))`;
//     the sheet itself opens step 4 with sample values ("ai-plan") or step 5 with a canned recommendation and a finished
//     plan ("ai-plan-run") – in memory only, never online (`WeekPlanningModel.applyDemo`). Config/ci.env: ai-plan and
//     ai-plan-run on the iPhone, ai-plan on the Mac. Kv12 wave 3: "ai-plan-feedback" opens this week's planning at step
//     „Rückmeldung“ with the demo's feedback of Sam for last week („Von Sam erhalten“).

// MARK: - Entry points

/// The words and the state the entry points show.
enum WeekPlanningEntry {
    /// "KW52 mit Thalia planen" (Week ⋯ menu, the import's planning section).
    static func title(_ week: WeekKey) -> String { "\(week.label) mit Thalia planen" }
    /// The closing sheet's primary button.
    static let shortTitle = "Mit Thalia planen"
    /// The Mac menu Ablage.
    static let menuTitle = "Woche mit Thalia planen…"
    /// The symbol of every entry point.
    static let symbol = "sparkles"

    /// Key and consent are there (a model can still come from the recommendation) – the entry points make it the primary
    /// action then; before, the old prompt button stays primary and this one waits as a secondary one.
    @MainActor
    static func isReady(_ ai: AIService) -> Bool {
        ai.hasKey && ai.hasConsent
    }
}

// MARK: - Steps

/// The five steps of the planning.
enum WeekPlanningStep: Int, CaseIterable, Identifiable {
    case overview
    case recap
    case feedback
    case coming
    case create

    var id: Int { rawValue }

    /// The navigation title.
    func title(source: WeekKey, target: WeekKey) -> String {
        switch self {
        case .overview: return "Rückblick \(source.label)"
        case .recap: return "Mein Rückblick"
        case .feedback: return "Rückmeldung"
        case .coming: return "Kommende Woche \(target.label)"
        case .create: return "Plan erstellen"
        }
    }

    /// The word of the progress dots (VoiceOver, the Mac's tooltip).
    var shortTitle: String {
        switch self {
        case .overview: return "Rückblick"
        case .recap: return "Mein Rückblick"
        case .feedback: return "Rückmeldung"
        case .coming: return "Kommende Woche"
        case .create: return "Plan erstellen"
        }
    }

    var next: WeekPlanningStep? { WeekPlanningStep(rawValue: rawValue + 1) }
    var previous: WeekPlanningStep? { WeekPlanningStep(rawValue: rawValue - 1) }
}

/// Where the AI run of step 5 stands.
enum WeekPlanRunPhase: Equatable {
    case idle
    /// The question is out, nothing is back yet.
    case sending
    case thinking
    case writing
    /// The preview reads the answer.
    case checking
    /// The one repair turn.
    case repairing
    /// Cut off or paused after many steps – „Weiter“.
    case paused
    case finished
    /// Answered, but without a plan.
    case noPlan
    case failed
    case stopped

    var isRunning: Bool {
        switch self {
        case .sending, .thinking, .writing, .checking, .repairing: return true
        default: return false
        }
    }

    /// The streaming phases (a late event may still move between them, never out of the checks).
    var isStreaming: Bool {
        self == .sending || self == .thinking || self == .writing
    }
}

// MARK: - Model

/// The wizard's state: what it read, what is typed (saved debounced), the AI run. One per sheet.
@MainActor
@Observable
final class WeekPlanningModel {
    /// The planned week.
    let target: WeekKey
    /// The week it looks back on (`TrackerStore.planningRecapWeek`).
    private(set) var source: WeekKey
    var step: WeekPlanningStep = .overview
    private(set) var loaded = false

    // Questionnaires
    private(set) var recapSurvey: PlanSurvey = PlanSurvey.recap
    private(set) var feedbackSurvey: PlanSurvey = PlanSurvey.feedback
    private(set) var recapAnswers: PlanSurveyAnswers
    private(set) var feedbackAnswers: PlanSurveyAnswers

    // The form
    private(set) var sections: [PlanFormSection] = []
    /// Deleted sections that can come back, the last deleted first.
    private(set) var deletedSections: [PlanFormSection] = []
    /// Every week's values (the defaults come from earlier weeks); the planned week's as typed.
    private(set) var formAnswers: [PlanFormAnswers] = []
    /// Kv13: „Bisher“ – the latest planned week before the target and its plan (goals, categories, items, measures).
    private(set) var baselineWeek: WeekKey?
    @ObservationIgnored private var baselinePlan: PlanCSV.Document?
    /// Kv13: the goals with categories that count as work – their sections offer „Arbeitszeit und Projekte“.
    private(set) var workGoalKeys: Set<String> = []

    // Saving
    @ObservationIgnored private var dirtyRecap: Set<String> = []
    @ObservationIgnored private var dirtyFeedback = false
    @ObservationIgnored private var dirtySections: Set<String> = []
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    // The manual path (step 1)
    private(set) var promptText: String?

    // Step 5
    var choice: AIModelAdvisor.Recommendation?
    private(set) var profile: AIPreflight.Profile?
    private(set) var question: String?
    /// Prompt section F as it is now.
    private(set) var ownText = ""
    /// Section F the finished plan was made with.
    private(set) var runOwn: String?
    private(set) var phase: WeekPlanRunPhase = .idle
    private(set) var thinkingCharacters = 0
    private(set) var streamedCharacters = 0
    private(set) var answer = ""
    private(set) var notes: [String] = []
    /// What the preview still finds after the repair turn.
    private(set) var remaining: [String] = []
    private(set) var repairCount = 0
    private(set) var repairNote: String?
    private(set) var headline: String?
    private(set) var error: AIError?
    private(set) var ending: AITurnEnding?
    @ObservationIgnored private var repaired = false
    @ObservationIgnored private var runID = 0
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var conversation: AIConversation?
    /// The model the current run sends to (the recommendation's, else the one chosen in Settings).
    @ObservationIgnored private var runModel: String?

    init(target: WeekKey) {
        self.target = target
        let before: WeekKey = target.adding(weeks: -1)
        source = before
        recapAnswers = PlanSurveyAnswers(week: before, surveyID: PlanSurvey.recapID)
        feedbackAnswers = PlanSurveyAnswers(week: before, surveyID: PlanSurvey.feedbackID)
    }

    // MARK: Loading

    func load(_ store: TrackerStore) {
        source = store.planningRecapWeek(for: target)
        reloadSurveys(store)
        reloadForm(store)
        loaded = true
    }

    /// After an import, an undo or an edit of a questionnaire (pending input is saved first).
    func reloadAll(_ store: TrackerStore) {
        flush(store)
        reloadSurveys(store)
        reloadForm(store)
    }

    private func reloadSurveys(_ store: TrackerStore) {
        recapSurvey = store.planSurvey(PlanSurvey.recapID)
        feedbackSurvey = store.planSurvey(PlanSurvey.feedbackID)
        recapAnswers = store.recapAnswers(week: source, survey: recapSurvey)
        feedbackAnswers = store.planSurveyAnswers(week: source, surveyID: PlanSurvey.feedbackID)
            ?? PlanSurveyAnswers(week: source, surveyID: PlanSurvey.feedbackID)
    }

    private func reloadForm(_ store: TrackerStore) {
        sections = store.planFormSections()
        deletedSections = store.deletedPlanFormSections()
        formAnswers = store.planFormAnswers()
        let week: WeekKey? = store.planningSourceWeek(for: target)
        baselinePlan = week.map { store.exportDocument(weeks: [$0]) }
        baselineWeek = week
        let rules: TrackingRules = store.trackingRules
        workGoalKeys = Set(store.liveCategories().filter { rules.isWork(categoryKey: $0.key, goalKey: $0.goalKey) }.map(\.goalKey))
    }

    /// Kv13: a goal section that counts as work and has no „Arbeitszeit und Projekte“ yet.
    func offersWorkBudget(_ section: PlanFormSection) -> Bool {
        guard let goalKey = section.goalKey, workGoalKeys.contains(goalKey) else { return false }
        return !section.formFields.contains { $0.kind == .budget }
    }

    /// Kv13: adds „Arbeitszeit und Projekte“ at the top of `section` (it carries over from week to week) and returns the
    /// field's id.
    func addWorkBudget(to section: PlanFormSection, store: TrackerStore) -> String {
        var edited: PlanFormSection = section
        let label: String = PlanFormSection.FieldKind.budget.label
        let field = PlanFormSection.Field(id: edited.newFieldID(label: label), label: label, kind: .budget, carry: .previousWeek)
        edited.formFields.insert(field, at: 0)
        saveSection(edited, store: store)
        return field.id
    }

    /// Kv13: what `section` had before the planned week – the goal's items and measures of `baselineWeek` and the
    /// section's „Jede Woche neu“ fields and note as last filled in.
    func baseline(for section: PlanFormSection) -> PlanBaseline {
        PlanBaseline.build(section: section, target: target, plan: baselinePlan, planWeek: baselineWeek, answers: formAnswers)
    }

    /// Kv13: adds `line` to the section's „Änderungen für diese Woche“ (a new line under what is there) and returns the
    /// field's id; nil when the section has no such field.
    @discardableResult
    func addChange(_ line: String, section: PlanFormSection, store: TrackerStore) -> String? {
        let fieldID: String = PlanForm.changesFieldID
        guard section.field(fieldID) != nil else { return nil }
        let current: String = PlanForm.resolve(section: section, week: target, answers: formAnswers)
            .first { $0.id == fieldID }.map { $0.origin == .thisWeek ? $0.value : "" } ?? ""
        let trimmed: String = current.trimmingCharacters(in: .whitespacesAndNewlines)
        let text: String = trimmed.isEmpty ? line : trimmed + "\n" + line
        setValue(.value(text), field: fieldID, section: section.id, store: store)
        return fieldID
    }

    /// The sheet goes: everything typed is saved, a running plan stops.
    func leave(_ store: TrackerStore) {
        flush(store)
        if phase.isRunning { stop() }
    }

    // MARK: Questionnaires

    func survey(_ id: String) -> PlanSurvey {
        id == PlanSurvey.feedbackID ? feedbackSurvey : recapSurvey
    }

    func answers(_ surveyID: String) -> PlanSurveyAnswers {
        surveyID == PlanSurvey.feedbackID ? feedbackAnswers : recapAnswers
    }

    func answer(_ question: PlanSurvey.Question, in surveyID: String) -> PlanSurveyAnswers.Answer {
        answers(surveyID).answers[question.id] ?? PlanSurveyAnswers.Answer()
    }

    func setAnswer(_ answer: PlanSurveyAnswers.Answer, for question: PlanSurvey.Question, in surveyID: String, store: TrackerStore) {
        if surveyID == PlanSurvey.feedbackID {
            feedbackAnswers.set(answer, for: question)
            // Kv12 wave 3: answers from a share changed here are this person's own from now on – a newer feedback of the
            // same person is only offered („übernehmen?“), never stored over them.
            feedbackAnswers.takeAsOwn()
            dirtyFeedback = true
        } else {
            recapAnswers.set(answer, for: question)
            dirtyRecap.insert(question.id)
        }
        scheduleSave(store)
    }

    /// The role of the person who answers the feedback ("Partner:in").
    var respondent: String { feedbackAnswers.respondent }

    func setRespondent(_ text: String, store: TrackerStore) {
        feedbackAnswers.respondent = text
        feedbackAnswers.takeAsOwn()
        dirtyFeedback = true
        scheduleSave(store)
    }

    /// Saves an edited questionnaire and reads the answers again (its questions may have changed).
    func saveSurvey(_ survey: PlanSurvey, store: TrackerStore) {
        flush(store)
        store.savePlanSurvey(survey)
        reloadSurveys(store)
    }

    /// Answers given, for the summary of step 5.
    func answeredCount(_ surveyID: String) -> Int {
        answers(surveyID).answers.values.filter { !$0.isEmpty }.count
    }

    // MARK: The form

    func resolvedSections() -> [PlanForm.ResolvedSection] {
        PlanForm.resolve(sections: sections, week: target, answers: formAnswers)
    }

    /// The planned week's entries of a section (a new, empty one when none are stored).
    func entry(_ sectionID: String) -> PlanFormAnswers {
        PlanForm.answers(week: target, sectionID: sectionID, in: formAnswers) ?? PlanFormAnswers(week: target, sectionID: sectionID)
    }

    /// A field's entry for the planned week; nil takes the default again.
    func setValue(_ value: PlanFormAnswers.FieldValue?, field: String, section: String, store: TrackerStore) {
        var current: PlanFormAnswers = entry(section)
        current.set(field, value)
        current.modifiedAt = Date()
        replace(current)
        dirtySections.insert(section)
        scheduleSave(store)
    }

    func note(_ sectionID: String) -> String { entry(sectionID).note }

    func setNote(_ text: String, section: String, store: TrackerStore) {
        var current: PlanFormAnswers = entry(section)
        current.note = text
        current.modifiedAt = Date()
        replace(current)
        dirtySections.insert(section)
        scheduleSave(store)
    }

    private func replace(_ answers: PlanFormAnswers) {
        formAnswers.removeAll { $0.week == answers.week && $0.sectionID == answers.sectionID }
        formAnswers.append(answers)
    }

    /// Saves an edited section (its fields) and reads the form again.
    func saveSection(_ section: PlanFormSection, store: TrackerStore) {
        flush(store)
        store.savePlanFormSection(section)
        reloadForm(store)
    }

    /// Deletes a section (it can come back with "Abschnitt zurückholen"); the change for "Widerrufen".
    func trashSection(_ section: PlanFormSection, store: TrackerStore) -> RecordChange {
        flush(store)
        let change: RecordChange = store.trashPlanFormSection(section)
        reloadForm(store)
        return change
    }

    /// Brings a deleted section back ("Abschnitt zurückholen").
    func restoreSection(_ section: PlanFormSection, store: TrackerStore) {
        flush(store)
        store.restorePlanFormSection(section)
        reloadForm(store)
    }

    /// Takes a section's removal back.
    func undoSectionChange(_ change: RecordChange, store: TrackerStore) {
        store.undo(change)
        reloadForm(store)
    }

    /// A new own section after the others, saved.
    func addSection(title: String, store: TrackerStore) {
        let trimmed: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        flush(store)
        store.savePlanFormSection(store.newPlanFormSection(title: trimmed, after: sections))
        reloadForm(store)
    }

    /// Statements with something to say, for the summary of step 5.
    func statementCount() -> Int {
        resolvedSections().reduce(0) { total, section in
            total + section.fields.filter(\.hasContent).count + (section.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : 1)
        }
    }

    // MARK: Saving

    /// Everything typed is saved 0.7 s after the last change.
    private func scheduleSave(_ store: TrackerStore) {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.flush(store)
        }
    }

    /// Saves what is typed and not saved yet.
    func flush(_ store: TrackerStore) {
        saveTask?.cancel()
        saveTask = nil
        if !dirtyRecap.isEmpty {
            for question in recapSurvey.questions where dirtyRecap.contains(question.id) {
                let given: PlanSurveyAnswers.Answer = recapAnswers.answers[question.id] ?? PlanSurveyAnswers.Answer()
                store.saveRecapAnswer(week: source, question: question, answer: given)
            }
            dirtyRecap = []
        }
        if dirtyFeedback {
            store.savePlanSurveyAnswers(feedbackAnswers)
            dirtyFeedback = false
        }
        if !dirtySections.isEmpty {
            for id in dirtySections.sorted() {
                store.savePlanFormAnswers(entry(id))
            }
            dirtySections = []
        }
    }

    // MARK: The manual path (step 1)

    /// The whole planning prompt with section F, for "Prompt kopieren" (the copy/paste path: as before, with Health).
    func buildPrompt(store: TrackerStore, today: DayKey) {
        flush(store)
        let own: String = store.planningOwnText(for: target)
        promptText = store.planningPrompt(for: target, today: today, own: own.isEmpty ? nil : own)
    }

    /// An answer pasted from another chat, or none, into the existing import (its preview decides).
    func handOff(_ text: String?, app: AppModel) {
        flush(app.store)
        if phase.isRunning { stop() }
        // The practice offers no import – nothing waits for a later one there.
        PlanHandoff.text = app.isSandbox ? nil : text
        app.sheet = .importPlan(prompt: false)
    }

    // MARK: Step 5

    /// Before step 5 shows: section F, the question and the pre-analysis as the inputs are now.
    func prepareRun(store: TrackerStore, today: DayKey) {
        guard !phase.isRunning else { return }
        flush(store)
        let own: String = store.planningOwnText(for: target)
        ownText = own
        let built: String = store.aiWeekQuestion(for: target, today: today, own: own.isEmpty ? nil : own,
                                                 includeHealth: ThaliaAI.includesHealth)
        question = built
        let analyzed: AIPreflight.Profile = store.aiWeekProfile(question: built, own: own)
        if analyzed != profile { profile = analyzed }
    }

    /// The finished plan was made before the inputs changed.
    var isStale: Bool {
        guard phase == .finished, let runOwn else { return false }
        return runOwn != ownText
    }

    /// "Plan erstellen": the question goes to Claude with the recommended model and depth.
    func run(ai: AIService, store: TrackerStore, today: DayKey) {
        guard !phase.isRunning else { return }
        prepareRun(store: store, today: today)
        guard let question else { return }
        let modelID: String? = choice?.modelID
        let effort: AIEffort? = choice?.effort
        runModel = modelID ?? ai.selectedModelID
        let started: AIConversation
        do {
            started = try ai.makeConversation(task: .weekPlan, model: modelID, effort: effort,
                                              demoAnswer: ThaliaAIDemo.weekPlanAnswer(for: target))
        } catch {
            let failure: AIError = (error as? AIError) ?? AIError.badResponse(detail: nil)
            fail(failure, ai: ai)
            return
        }
        resetRun()
        runOwn = ownText
        conversation = started
        phase = .sending
        let id: Int = runID
        AppLog.info("Week plan: started for \(target.string) (\(question.count) characters)", category: "ai")
        runTask = Task { [weak self] in
            guard let self else { return }
            let first = await self.drain(started.send(question, context: [AIPromptContext.now()]), run: id)
            guard self.isCurrent(id) else { return }
            self.answer = first.text
            guard self.finishTurn(first.result, ai: ai) else { return }
            await self.check(started, store: store, ai: ai, run: id)
        }
    }

    /// „Weiter“ after a cut-off answer: the rest is added, then the preview reads it.
    func continueRun(ai: AIService, store: TrackerStore) {
        guard phase == .paused, let current = conversation else { return }
        runID += 1
        let id: Int = runID
        ending = nil
        phase = .writing
        runTask = Task { [weak self] in
            guard let self else { return }
            let more = await self.drain(current.continueAnswer(), run: id)
            guard self.isCurrent(id) else { return }
            self.answer += more.text
            guard self.finishTurn(more.result, ai: ai) else { return }
            await self.check(current, store: store, ai: ai, run: id)
        }
    }

    /// "Stoppen": the answer so far is dropped, nothing changes.
    func stop() {
        guard phase.isRunning else { return }
        runID += 1
        runTask?.cancel()
        runTask = nil
        let running: AIConversation? = conversation
        Task { await running?.cancel() }
        phase = .stopped
        AppLog.info("Week plan: stopped", category: "ai")
    }

    private func resetRun() {
        runID += 1
        thinkingCharacters = 0
        streamedCharacters = 0
        answer = ""
        notes = []
        remaining = []
        repairCount = 0
        repairNote = nil
        headline = nil
        error = nil
        ending = nil
        repaired = false
    }

    private func isCurrent(_ id: Int) -> Bool {
        id == runID && !Task.isCancelled
    }

    /// Reads a turn's events on the main actor: the progress, the kept answer text, the result.
    private func drain(_ stream: AsyncStream<AIEvent>, run id: Int) async -> (text: String, result: AITurnResult) {
        var text = ""
        var result = AITurnResult(ending: .cancelled, keptUserMessage: false)
        for await event in stream {
            guard id == runID else { continue }
            hear(event)
            switch event {
            case .messageAdded(let message) where message.role == .assistant:
                text += message.text
            case .finished(let finished):
                result = finished
            default:
                break
            }
        }
        return (text, result)
    }

    private func hear(_ event: AIEvent) {
        switch event {
        case .thinkingDelta(let piece):
            thinkingCharacters += piece.count
            if phase.isStreaming { phase = .thinking }
        case .textDelta(let piece):
            streamedCharacters += piece.count
            if phase.isStreaming { phase = .writing }
        case .retrying(_, _, let discardPartial):
            if discardPartial { streamedCharacters = 0 }
        default:
            break
        }
    }

    /// True when the turn completed; else the phase says why it ended (stopped, paused, failed).
    private func finishTurn(_ result: AITurnResult, ai: AIService) -> Bool {
        switch result.ending {
        case .completed:
            return true
        case .cancelled:
            phase = .stopped
        case .cutOff, .toolLimit:
            ending = result.ending
            phase = .paused
        case .refused, .contextFull, .failed:
            fail(result.ending.error ?? AIError.badResponse(detail: nil), ai: ai)
        }
        return false
    }

    /// The preview reads the answer; skipped rows, warnings or a missing week row get one repair turn; then the plan is
    /// ready for the import.
    private func check(_ current: AIConversation, store: TrackerStore, ai: AIService, run id: Int) async {
        phase = .checking
        var preview: ImportPreview = await store.backgroundPreview(answer)
        guard isCurrent(id) else { return }
        var problems: [String] = ThaliaAIPrompts.repairProblems(answer: answer, document: preview.document, target: target)
        if !problems.isEmpty, !repaired {
            repaired = true
            repairCount = problems.count
            streamedCharacters = 0
            phase = .repairing
            AppLog.info("Week plan: one repair turn (\(problems.count) problems)", category: "ai")
            let second = await drain(current.send(ThaliaAIPrompts.repairQuestion(problems: problems)), run: id)
            guard isCurrent(id) else { return }
            if second.result.ending == .cancelled {
                phase = .stopped
                return
            }
            if second.result.ending == .completed, ThaliaAIPrompts.extractPlan(from: second.text).csv != nil {
                answer = second.text
                phase = .checking
                preview = await store.backgroundPreview(answer)
                guard isCurrent(id) else { return }
                problems = ThaliaAIPrompts.repairProblems(answer: answer, document: preview.document, target: target)
            } else {
                if let failure = second.result.ending.error { ai.handle(failure, model: runModel, task: .weekPlan) }
                repairNote = "Die Korrektur hat nicht geklappt – die Vorschau zeigt, was noch offen ist."
            }
        }
        let plan = ThaliaAIPrompts.extractPlan(from: answer)
        guard plan.csv != nil else {
            phase = .noPlan
            AppLog.notice("Week plan: the answer has no plan", category: "ai")
            return
        }
        notes = plan.notes
        remaining = problems
        headline = preview.headline
        phase = .finished
        AppLog.info("Week plan: ready (\(answer.count) characters, \(problems.count) open points)", category: "ai")
    }

    private func fail(_ failure: AIError, ai: AIService) {
        ai.handle(failure, model: runModel, task: .weekPlan)
        error = failure
        phase = .failed
        AppLog.notice("Week plan failed: \(failure.logDescription)", category: "ai")
    }

    // MARK: Demo (`-DemoScreen ai-plan`, `ai-plan-run`)

    /// The screenshots: step 4 with sample values, or step 5 with a canned recommendation and a finished plan – in memory
    /// only (nothing is saved, nothing goes online).
    func applyDemo(screen: String, store: TrackerStore, received: [ShareFeedback] = []) {
        let name: String = screen.hasSuffix("-ax") ? String(screen.dropLast(3)) : screen
        switch name {
        case "ai-plan":
            fillDemoForm()
            step = .coming
        case "ai-plan-work":
            // Kv13: step 4 with „Arbeitszeit und Projekte“ open – the work section first, its budget from the week before.
            fillDemoForm()
            fillDemoWorkBudget()
            step = .coming
        case "ai-plan-feedback":
            // Kv12 wave 3: step „Rückmeldung“ with the demo's feedback of Sam for the week looked back on, as stored from
            // the share (`.shared`, „Von Sam erhalten“) – in memory only.
            fillDemoForm()
            if let feedback = received.first(where: { (shown: ShareFeedback) -> Bool in shown.week == source }),
               let record = feedback.planSurveyAnswers(survey: feedbackSurvey, slotWeek: source, now: Date()) {
                feedbackAnswers = record
            }
            step = .feedback
        case "ai-plan-run":
            fillDemoForm()
            showDemoResult(store: store)
            step = .create
        default:
            break
        }
    }

    /// Sample statements: the header's lists (one carried from the week before), a changed number, "Offen" and "0".
    private func fillDemoForm() {
        let before: WeekKey = target.adding(weeks: -1)
        var header = PlanFormAnswers(week: target, sectionID: PlanForm.headerID)
        header.values[PlanForm.specialsFieldID] = .value("Dienstag Lauftreff 7 Uhr\nSamstag Familienfest")
        header.values[PlanForm.commitmentsFieldID] = .open
        var earlierHeader = PlanFormAnswers(week: before, sectionID: PlanForm.headerID)
        earlierHeader.values[PlanForm.prioritiesFieldID] = .value("Steuererklärung abschließen\nZwei Kapitel lesen")
        var demoAnswers: [PlanFormAnswers] = [header, earlierHeader]
        let goalSections: [PlanFormSection] = sections.filter { !$0.isHeader }
        if let first = goalSections.first, let index = sections.firstIndex(where: { $0.id == first.id }) {
            var section = first
            let runs = PlanFormSection.Field(id: "laeufe", label: "Läufe pro Woche", kind: .number, unit: "×", carry: .previousWeek)
            section.formFields.append(runs)
            sections[index] = section
            var now = PlanFormAnswers(week: target, sectionID: first.id)
            now.values[PlanForm.changesFieldID] = .value("Lauf am Dienstag statt Montag")
            now.values[runs.id] = .value("3")
            var earlier = PlanFormAnswers(week: before, sectionID: first.id)
            earlier.values[runs.id] = .value("2")
            demoAnswers += [now, earlier]
        }
        if goalSections.count > 1 {
            var open = PlanFormAnswers(week: target, sectionID: goalSections[1].id)
            open.values[PlanForm.changesFieldID] = .open
            demoAnswers.append(open)
        }
        if goalSections.count > 2 {
            var nothing = PlanFormAnswers(week: target, sectionID: goalSections[2].id)
            nothing.values[PlanForm.changesFieldID] = .nothing
            nothing.note = "Diese Woche bewusst Pause."
            demoAnswers.append(nothing)
        }
        formAnswers = demoAnswers
        if let free = recapSurvey.question(PlanSurvey.recapFreeQuestionID) {
            recapAnswers.set(PlanSurveyAnswers.Answer(text: "Ruhige Woche, zwei Läufe geschafft, abends zu spät ins Bett."), for: free)
        }
        if let first = feedbackSurvey.questions.first {
            feedbackAnswers.set(PlanSurveyAnswers.Answer(score: 8, text: "Fast alles geschafft, nur der Freitag ging unter."), for: first)
            feedbackAnswers.respondent = "Partner:in"
        }
    }

    /// Kv13: the field the demo opens in step 4 (`-DemoScreen ai-plan-work`).
    private(set) var demoExpandedField: String?

    /// Kv13: a work budget carried over from the week before, made-up names and numbers – in memory only.
    private func fillDemoWorkBudget() {
        let before: WeekKey = target.adding(weeks: -1)
        let isWork: (PlanFormSection) -> Bool = { [workGoalKeys] section in section.goalKey.map { workGoalKeys.contains($0) } ?? false }
        guard let index = sections.firstIndex(where: isWork) ?? sections.lastIndex(where: { !$0.isHeader }) else { return }
        var section: PlanFormSection = sections.remove(at: index)
        let field = PlanFormSection.Field(id: "arbeitszeit", label: PlanFormSection.FieldKind.budget.label, kind: .budget,
                                          carry: .previousWeek)
        section.formFields.insert(field, at: 0)
        sections.insert(section, at: sections.firstIndex { !$0.isHeader } ?? sections.endIndex)
        let course = WorkBudget.Units(id: "kurs", label: "Kurs-Einheiten", count: 8, hoursPerUnit: 0.6, hoursLabel: "Kurs-PH")
        let budget = WorkBudget(directHours: 18, unitsTitle: "Kurse",
                                units: [WorkBudget.Units(id: "gehalten", label: "Gehaltene Kurse", count: 4), course],
                                projects: [
                                    WorkBudget.Project(id: "web", title: "Website-Relaunch", targets: "Startseite live\nTexte für drei Unterseiten",
                                                       hours: [WorkBudget.directID: 10, course.id: 2]),
                                    WorkBudget.Project(id: "buch", title: "Buchhaltung", targets: "Belege Dezember erfasst",
                                                       hours: [WorkBudget.directID: 4]),
                                    WorkBudget.Project(id: "kurs", title: "Weiterbildung", targets: "Modul 3 abschließen",
                                                       hours: [WorkBudget.directID: 3, course.id: 2.8]),
                                ])
        var earlier = PlanFormAnswers(week: before, sectionID: section.id)
        earlier.values[field.id] = .value(budget.encoded)
        formAnswers.append(earlier)
        demoExpandedField = section.id + "." + field.id
    }

    private func showDemoResult(store: TrackerStore) {
        profile = ThaliaAIDemo.profile(task: .weekPlan)
        choice = ThaliaAIDemo.recommendation(task: .weekPlan)
        resetRun()
        answer = ThaliaAIDemo.weekPlanAnswer(for: target)
        streamedCharacters = answer.count
        notes = ThaliaAIDemo.weekPlanNotes
        phase = .finished
        let text: String = answer
        Task { [weak self] in
            let preview: ImportPreview = await store.backgroundPreview(text)
            self?.headline = preview.headline
        }
    }
}

// MARK: - The sheet

/// "Woche mit Thalia planen" for `week` (the planned week).
struct WeekPlanningView: View {
    let week: WeekKey
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var model: WeekPlanningModel
    /// The text field with the keyboard – „Weiter“ takes ⏎ only while none has it.
    @FocusState private var focusedField: String?

    init(week: WeekKey) {
        self.week = week
        _model = State(initialValue: WeekPlanningModel(target: week))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                stepContent
                    .padding(Space.l)
                    .frame(maxWidth: 640, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .id(model.step)
            .scrollDismissesKeyboard(.interactively)
            .thaliaCanvas()
            .background(Color.surfaceBackground)
            .safeAreaInset(edge: .bottom) {
                bar
            }
            .navigationTitle(title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { close() }
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .thaliaSheetFrame(width: 640, height: 820)
        .onAppear(perform: appear)
        .onDisappear { model.leave(app.store) }
        // While Claude writes, the sheet doesn't go by a swipe and menu commands wait.
        .unsavedInput(model.phase.isRunning, in: app)
    }

    private var title: String {
        model.step.title(source: model.source, target: model.target)
    }

    @ViewBuilder
    private var stepContent: some View {
        if model.loaded {
            switch model.step {
            case .overview:
                WeekPlanningOverviewStep(model: model)
            case .recap:
                WeekPlanningSurveyStep(model: model, surveyID: PlanSurvey.recapID, focus: $focusedField)
            case .feedback:
                WeekPlanningSurveyStep(model: model, surveyID: PlanSurvey.feedbackID, focus: $focusedField)
            case .coming:
                WeekPlanningComingStep(model: model, focus: $focusedField)
            case .create:
                WeekPlanningCreateStep(model: model)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    // MARK: The bar (progress, Zurück, the one primary action)

    private var bar: some View {
        VStack(spacing: Space.s) {
            WeekPlanningProgress(current: model.step, isLocked: model.phase.isRunning) { step in
                go(to: step)
            }
            HStack(spacing: Space.m) {
                if let previous = model.step.previous {
                    Button {
                        go(to: previous)
                    } label: {
                        Label("Zurück", systemImage: "chevron.left")
                    }
                    .thaliaSecondaryAction()
                    .controlSize(.large)
                    .disabled(model.phase.isRunning)
                }
                primaryAction
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    /// ⏎ on the Mac (and a hardware keyboard) – only while no text field has the keyboard, so typing never jumps on.
    private var returnKey: KeyboardShortcut? {
        focusedField == nil ? KeyboardShortcut.defaultAction : nil
    }

    @ViewBuilder
    private var primaryAction: some View {
        if model.step == .create {
            createAction
        } else if let next = model.step.next {
            Button {
                go(to: next)
            } label: {
                Text("Weiter")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
            .keyboardShortcut(returnKey)
        }
    }

    @ViewBuilder
    private var createAction: some View {
        switch model.phase {
        case .sending, .thinking, .writing, .checking, .repairing:
            Button(role: .cancel) {
                model.stop()
            } label: {
                Label("Stoppen", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
            }
            .thaliaSecondaryAction()
            .controlSize(.large)
        case .finished:
            Button {
                model.handOff(model.answer, app: app)
            } label: {
                // One line on every width: the short title where the long one would wrap.
                ViewThatFits(in: .horizontal) {
                    Label("In der Vorschau prüfen", systemImage: "eye").lineLimit(1)
                    Label("Vorschau prüfen", systemImage: "eye").lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
            .accessibilityLabel("In der Vorschau prüfen")
            .thaliaPrimaryAction()
            .keyboardShortcut(returnKey)
        case .paused:
            Button {
                model.continueRun(ai: app.ai, store: app.store)
            } label: {
                Label("Weiter schreiben", systemImage: "arrow.forward")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
            .keyboardShortcut(returnKey)
        case .idle, .noPlan, .failed, .stopped:
            if isAIReady {
                runButton
                    .thaliaPrimaryAction()
                    .disabled(!canRun)
                    .keyboardShortcut(returnKey)
            } else {
                // While the setup above shows, its button is the screen's one primary action.
                runButton
                    .thaliaSecondaryAction()
                    .controlSize(.large)
                    .disabled(true)
            }
        }
    }

    private var runButton: some View {
        Button {
            model.run(ai: app.ai, store: app.store, today: app.today)
        } label: {
            Label(runTitle, systemImage: "sparkles")
                .frame(maxWidth: .infinity)
        }
    }

    private var runTitle: String {
        model.phase == .idle ? "Plan erstellen" : "Noch einmal erstellen"
    }

    /// Key, consent and a model are there (else step 5 shows the setup).
    private var isAIReady: Bool {
        app.ai.readiness(choosing: model.choice?.modelID) == .ready
    }

    private var canRun: Bool {
        isAIReady && model.profile != nil
    }

    // MARK: Moving

    private func appear() {
        guard !model.loaded else { return }
        let store: TrackerStore = app.store
        model.load(store)
        if app.launch.isDemo, !app.isSandbox {
            model.applyDemo(screen: app.launch.screen ?? "", store: store, received: app.sharing.receivedFeedback(week: model.source))
        }
    }

    private func go(to step: WeekPlanningStep) {
        guard step != model.step, !model.phase.isRunning else { return }
        focusedField = nil
        let store: TrackerStore = app.store
        model.flush(store)
        if step == .create {
            model.prepareRun(store: store, today: app.today)
        }
        withMotion(Motion.page) {
            model.step = step
        }
    }

    private func close() {
        model.leave(app.store)
        dismiss()
    }
}

// MARK: - Progress

/// Five dots: the current step as a wide capsule in the accent, the steps before it in a softer accent; a tap jumps there.
struct WeekPlanningProgress: View {
    let current: WeekPlanningStep
    /// While Claude writes, the steps stay where they are.
    var isLocked = false
    let jump: (WeekPlanningStep) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(WeekPlanningStep.allCases) { step in
                Button {
                    jump(step)
                } label: {
                    dot(step)
                }
                .buttonStyle(.thaliaPress(scale: PressScale.small))
                .disabled(isLocked)
                .accessibilityLabel("Schritt \(step.rawValue + 1) von \(WeekPlanningStep.allCases.count): \(step.shortTitle)")
                .accessibilityAddTraits(step == current ? .isSelected : [])
                .help(step.shortTitle)
            }
        }
    }

    private func dot(_ step: WeekPlanningStep) -> some View {
        let isCurrent: Bool = step == current
        return Capsule()
            .fill(fill(for: step))
            .frame(width: isCurrent ? 24 : 8, height: 8)
            .frame(width: 40, height: 28)
            .contentShape(Rectangle())
    }

    private func fill(for step: WeekPlanningStep) -> Color {
        if step == current { return Color.accentFill }
        if step.rawValue < current.rawValue { return Brand.accent.opacity(0.45) }
        return Color.primary.opacity(0.14)
    }
}

// MARK: - Step 1: the week it looks back on

struct WeekPlanningOverviewStep: View {
    @Bindable var model: WeekPlanningModel
    @Environment(AppModel.self) private var app
    @State private var importsNote = false
    @State private var showsPrompt = false
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            BuddyCard(pose: .idle, title: "\(model.target.label) planen",
                      message: "Rückblick, Rückmeldung, die kommende Woche – dann schreibt Claude einen Vorschlag, den du in der Vorschau prüfst.")
            WeekReader(week: model.source, today: app.today, goalYear: false) { context in
                WeekPlanningSourceCard(context: context) {
                    model.flush(app.store)
                    app.sheet = .closeWeek(model.source)
                }
            }
            noteCard
            promptCard
        }
        .sheet(isPresented: $importsNote) {
            WeekNoteImportSheet(model: model)
                .thaliaLocalSheet(app)
        }
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Schon eine Wochennotiz geschrieben?")
                .font(.cardTitle)
                .accessibilityAddTraits(.isHeader)
            Text("Füg sie ganz ein – Thalia verteilt Rückblick, Rückmeldung und die Angaben für \(model.target.label) auf die nächsten Schritte.")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                importsNote = true
            } label: {
                Label("Notiz einfügen", systemImage: "doc.on.clipboard")
            }
            .thaliaSecondaryAction()
            .padding(.top, Space.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            DisclosureGroup(isExpanded: $showsPrompt) {
                promptContent
                    .padding(.top, Space.s)
            } label: {
                Label("Prompt ansehen", systemImage: "text.alignleft")
                    .font(.cardTitle)
            }
            .tint(Color.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
        .onChange(of: showsPrompt) { _, open in
            if open { model.buildPrompt(store: app.store, today: app.today) }
        }
    }

    @ViewBuilder
    private var promptContent: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            InfoNote("Für den Weg von Hand: kopieren, in einen Chat einfügen, die Antwort einsetzen.",
                     detail: "Der Prompt enthält alles, was Claude auch bekommt – mit deinen Angaben aus diesen Schritten und mit den Apple-Health-Werten. Die Antwort geht durch dieselbe Vorschau wie jeder Import.")
            if let prompt = model.promptText {
                Text(excerpt(prompt))
                    .font(.thaliaCaption.monospaced())
                    .foregroundStyle(Color.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(Space.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
                Button {
                    model.buildPrompt(store: app.store, today: app.today)
                    Clipboard.copy(model.promptText ?? prompt)
                    copied = true
                } label: {
                    Label(copyTitle, systemImage: copySymbol)
                }
                .thaliaSecondaryAction()
                HandoffPasteRow { pasted in
                    model.handOff(pasted, app: app)
                }
            } else {
                ProgressView()
            }
        }
    }

    private var copyTitle: String { copied ? "Prompt kopiert" : "Prompt kopieren" }

    private var copySymbol: String { copied ? "checkmark" : "doc.on.doc" }

    /// The first part of a long prompt (the whole one is copied).
    private func excerpt(_ prompt: String) -> String {
        let limit = 3_000
        guard prompt.count > limit else { return prompt }
        let total: String = Format.number(Double(prompt.count), decimals: 0)
        return String(prompt.prefix(limit)) + "\n\n… (insgesamt \(total) Zeichen – „Prompt kopieren“ nimmt alles)"
    }
}

/// The marks of a week: done, partly done, missed (up to today), and the items missed most.
struct WeekPlanningMarkCounts {
    struct Missed: Identifiable {
        let id: String
        let title: String
        let count: Int
    }

    var done = 0
    var partial = 0
    var missed = 0
    var topMissed: [Missed] = []

    init(context: WeekContext) {
        var byItem: [String: Missed] = [:]
        for item in context.items {
            for day in context.week.days where day <= context.today {
                switch context.mark(item, on: day) {
                case .done?:
                    done += 1
                case .partial?:
                    partial += 1
                case .missed?:
                    missed += 1
                    let title: String = "\(item.categoryKey) \(item.title)"
                    let before: Int = byItem[item.code]?.count ?? 0
                    byItem[item.code] = Missed(id: item.code, title: title, count: before + 1)
                default:
                    break
                }
            }
        }
        let sorted: [Missed] = byItem.values.sorted { a, b in
            if a.count != b.count { return a.count > b.count }
            return a.title < b.title
        }
        topMissed = Array(sorted.prefix(3))
    }
}

/// Step 1's summary of the week it looks back on: the score, the marks, what was missed most; a week not closed yet says so.
struct WeekPlanningSourceCard: View {
    let context: WeekContext
    let onCloseWeek: () -> Void

    private var counts: WeekPlanningMarkCounts { WeekPlanningMarkCounts(context: context) }

    private var progress: Double {
        let score: Double = context.shownScore ?? 0
        return min(1, max(0, score / 10))
    }

    var body: some View {
        let marks: WeekPlanningMarkCounts = counts
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .center, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(context.week.label)
                        .font(.displayTitle)
                    Text(context.week.rangeLabel)
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer(minLength: Space.s)
                ProgressRing(progress: progress, lineWidth: 6) {
                    Text(Format.score(context.shownScore, outOf: false))
                        .font(.metricInline)
                }
                .frame(width: 56, height: 56)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Wertung \(Format.score(context.shownScore, outOf: false))")
            }
            HStack(spacing: Space.s) {
                WeekPlanningFact(title: "Erledigt", value: marks.done, tint: Color.statusGreen)
                WeekPlanningFact(title: "Teilweise", value: marks.partial, tint: Color.statusOrange)
                WeekPlanningFact(title: "Verpasst", value: marks.missed, tint: Color.statusRed)
            }
            if !marks.topMissed.isEmpty {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Am häufigsten verpasst")
                        .font(.eyebrow)
                        .foregroundStyle(Color.textSecondary)
                    ForEach(marks.topMissed) { entry in
                        HStack(spacing: Space.s) {
                            Text(entry.title)
                                .font(.rowDetail)
                                .thaliaLineLimit(1)
                            Spacer(minLength: Space.s)
                            Text("\(entry.count)×")
                                .font(.metricInline)
                                .foregroundStyle(Color.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if !context.isClosed {
                closeHint
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private var closeHint: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label("\(context.week.label) ist noch nicht abgeschlossen – danach kennt der Plan verfehlte Ziele.",
                  systemImage: "exclamationmark.circle")
                .font(.rowDetail)
                .foregroundStyle(Color.statusOrange)
                .fixedSize(horizontal: false, vertical: true)
            Button("Erst Woche abschließen", systemImage: "checkmark.seal", action: onCloseWeek)
                .font(.rowDetail.weight(.semibold))
                .buttonStyle(.borderless)
                .tint(Brand.accent)
        }
    }
}

/// One number of the summary ("Erledigt 23").
struct WeekPlanningFact: View {
    let title: String
    let value: Int
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(title)
                .font(.eyebrow)
                .foregroundStyle(Color.textSecondary)
            Text(String(value))
                .font(.metricValue)
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.m)
        .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Step 5: the plan

struct WeekPlanningCreateStep: View {
    @Bindable var model: WeekPlanningModel
    @Environment(AppModel.self) private var app
    /// Einstellungen → KI (Claude) over the wizard (a route to Einstellungen would replace the wizard's sheet).
    @State private var showsSettings = false

    private var isReady: Bool {
        app.ai.readiness(choosing: model.choice?.modelID) == .ready
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            sendsCard
            if !isReady {
                AISetupView(service: app.ai, model: model.choice?.modelID)
            }
            if app.ai.hasKey, let profile = model.profile {
                AIRecommendationCard(task: .weekPlan, profile: profile, choice: $model.choice)
            }
            runContent
        }
        .sheet(isPresented: $showsSettings) {
            settingsSheet
                .thaliaLocalSheet(app)
        }
    }

    private var settingsSheet: some View {
        NavigationStack {
            ThaliaAISettingsPage()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fertig") { showsSettings = false }
                    }
                }
        }
        .thaliaSheetFrame(width: 540, height: 720)
    }

    // MARK: What goes along

    private var sendsCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Das bekommt Claude")
                .font(.cardTitle)
                .accessibilityAddTraits(.isHeader)
            ForEach(sendsLines, id: \.self) { line in
                Label(line, systemImage: "checkmark.circle")
                    .font(.rowDetail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Label(healthLine, systemImage: ThaliaAI.includesHealth ? "heart.fill" : "heart.slash")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            NavigationLink {
                AISharingInfoView()
            } label: {
                Text("Was gesendet wird")
                    .font(.rowDetail)
            }
            .tint(Brand.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private var sendsLines: [String] {
        let recap: Int = model.answeredCount(PlanSurvey.recapID)
        let feedback: Int = model.answeredCount(PlanSurvey.feedbackID)
        let statements: Int = model.statementCount()
        let who: String = model.respondent.trimmingCharacters(in: .whitespaces)
        let feedbackTitle: String = who.isEmpty ? "Rückmeldung" : "Rückmeldung (\(who))"
        return [
            "Plan, Bericht und Planbasis aus \(model.source.label)",
            "Mein Rückblick: " + (recap == 0 ? "leer" : Format.count(recap, "Antwort", "Antworten")),
            "\(feedbackTitle): " + (feedback == 0 ? "leer" : Format.count(feedback, "Antwort", "Antworten")),
            "Kommende Woche \(model.target.label): " + (statements == 0 ? "keine Angaben" : Format.count(statements, "Angabe", "Angaben")),
        ]
    }

    private var healthLine: String {
        ThaliaAI.includesHealth ? "Apple-Health-Werte werden mitgesendet" : "Apple-Health-Werte bleiben auf dem Gerät"
    }

    // MARK: The run

    @ViewBuilder
    private var runContent: some View {
        switch model.phase {
        case .idle:
            InfoNote("Claude schreibt einen Vorschlag für \(model.target.label) – vorher ändert sich nichts.",
                     detail: "Thalias Vorschau liest den Plan, bevor du ihn siehst; findet sie übersprungene Zeilen oder Warnungen, bittet Thalia Claude einmal um eine Korrektur. Danach öffnet „In der Vorschau prüfen“ den Import – erst dort entscheidest du.")
        case .sending, .thinking, .writing, .checking, .repairing:
            WeekPlanningRunCard(phase: model.phase, thinking: model.thinkingCharacters, written: model.streamedCharacters,
                                repairCount: model.repairCount)
        case .paused:
            if let ending = model.ending {
                AITurnNote(ending)
                    .thaliaCard()
            }
        case .finished:
            WeekPlanningResultCard(model: model) {
                model.run(ai: app.ai, store: app.store, today: app.today)
            }
        case .noPlan:
            Label("Claude hat keinen Plan geschickt. Versuch es noch einmal – oder mit einer gründlicheren Tiefe.",
                  systemImage: "exclamationmark.bubble")
                .font(.rowDetail)
                .foregroundStyle(Color.statusOrange)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .thaliaCard(accent: Color.statusOrange)
        case .failed:
            if let error = model.error {
                // No „Noch einmal versuchen“ here: „Noch einmal erstellen“ below is the retry.
                AIErrorCard(error, openSettings: { showsSettings = true })
            }
        case .stopped:
            Label("Gestoppt – nichts wurde geändert.", systemImage: "stop.circle")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .thaliaCard()
        }
    }
}

/// While Claude writes: a calm line, what is happening, how much has arrived.
struct WeekPlanningRunCard: View {
    let phase: WeekPlanRunPhase
    let thinking: Int
    let written: Int
    let repairCount: Int

    private var title: String {
        switch phase {
        case .sending: return "Claude liest deine Angaben …"
        case .thinking: return "Claude denkt nach …"
        case .writing: return "Claude schreibt den Plan …"
        case .checking: return "Thalia prüft den Plan …"
        case .repairing: return "Claude korrigiert den Plan …"
        default: return ""
        }
    }

    private var detail: String {
        switch phase {
        case .sending:
            return "Das kann bei einem gründlichen Plan eine Weile dauern."
        case .thinking:
            return "Überlegt: " + Format.number(Double(thinking), decimals: 0) + " Zeichen"
        case .writing:
            return "Geschrieben: " + Format.number(Double(written), decimals: 0) + " Zeichen"
        case .checking:
            return "Die Vorschau liest jede Zeile, bevor du sie siehst."
        case .repairing:
            let points: String = Format.count(repairCount, "Punkt", "Punkte")
            return "Die Vorschau hat \(points) gefunden – Claude bessert sie einmal nach. "
                + Format.number(Double(written), decimals: 0) + " Zeichen"
        default:
            return ""
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            ProgressView()
                .controlSize(.regular)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title)
                    .font(.cardTitle)
                Text(detail)
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
        .accessibilityElement(children: .combine)
    }
}

/// The finished plan: what the preview read, Claude's assumptions, what is still open – and „Neu erstellen“ when the
/// inputs changed since.
struct WeekPlanningResultCard: View {
    @Bindable var model: WeekPlanningModel
    let onRunAgain: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Label("Der Plan für \(model.target.label) ist bereit", systemImage: "checkmark.seal.fill")
                .font(.cardTitle)
                .foregroundStyle(Color.statusGreen)
            if let headline = model.headline {
                Text(headline)
                    .font(.rowDetail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !model.notes.isEmpty {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Annahmen von Claude")
                        .font(.eyebrow)
                        .foregroundStyle(Color.textSecondary)
                    ForEach(Array(model.notes.enumerated()), id: \.offset) { pair in
                        Label(pair.element, systemImage: "text.bubble")
                            .font(.rowDetail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if !model.remaining.isEmpty {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Bitte in der Vorschau prüfen")
                        .font(.eyebrow)
                        .foregroundStyle(Color.statusOrange)
                    ForEach(Array(model.remaining.prefix(5).enumerated()), id: \.offset) { pair in
                        Label(pair.element, systemImage: "exclamationmark.triangle")
                            .font(.rowMeta)
                            .foregroundStyle(Color.statusOrange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let note = model.repairNote {
                Text(note)
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.isStale {
                Label("Seitdem hast du Angaben geändert – erstell den Plan neu, damit sie drin sind.", systemImage: "arrow.triangle.2.circlepath")
                    .font(.rowDetail)
                    .foregroundStyle(Color.statusOrange)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Neu erstellen", systemImage: "sparkles", action: onRunAgain)
                    .thaliaSecondaryAction()
            }
            Text("Erst im Import entscheidest du – vorher ändert sich nichts.")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard(accent: Color.statusGreen)
    }
}
