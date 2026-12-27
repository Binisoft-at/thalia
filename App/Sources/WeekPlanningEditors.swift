import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 (A2): the pieces of "Woche mit Thalia planen" (WeekPlanningView.swift) – the questionnaires of steps 2 and 3 with
// their editor ("Fragen bearbeiten"), the "Kommende Woche" form of step 4 with its quick values (Offen, 0, wie Vorwoche)
// and its editors ("Feld hinzufügen", "Abschnitt bearbeiten"), and the preview of a pasted weekly note ("Notiz einfügen").
// Everything typed goes to `WeekPlanningModel`, which saves it on its own; the editors save when "Fertig" is tapped.

// MARK: - Steps 2 and 3: the questionnaires

/// "Mein Rückblick" (the recap of the week it looks back on) or "Rückmeldung" (a close person's feedback on it).
struct WeekPlanningSurveyStep: View {
    @Bindable var model: WeekPlanningModel
    let surveyID: String
    var focus: FocusState<String?>.Binding
    @Environment(AppModel.self) private var app
    @State private var editsQuestions = false

    private var isFeedback: Bool { surveyID == PlanSurvey.feedbackID }

    var body: some View {
        let survey: PlanSurvey = model.survey(surveyID)
        VStack(alignment: .leading, spacing: Space.l) {
            intro(survey)
            if isFeedback {
                respondentCard(survey)
                    // Kv12 wave 3: feedback that arrived through a share meanwhile (on the step, whatever shows below).
                    .task(id: model.source) {
                        await WeekPlanningSharedFeedback.fetch(app: app, model: model)
                    }
                // Kv12 wave 3: „Von Sam erhalten“, offers to take over, „Rückmeldung anfragen“ – only when there is any (an
                // empty view would add a gap for everyone who shares nothing).
                if WeekPlanningSharedFeedback.hasContent(app: app, model: model) {
                    WeekPlanningSharedFeedback(model: model)
                }
            }
            ForEach(survey.questions) { question in
                WeekPlanningQuestionCard(question: question, answer: model.answer(question, in: surveyID),
                                         placeholder: placeholder(for: question), focusKey: surveyID + "." + question.id,
                                         focus: focus) { updated in
                    model.setAnswer(updated, for: question, in: surveyID, store: app.store)
                }
            }
            if survey.questions.isEmpty {
                Text("Noch keine Fragen – füg unten welche hinzu.")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .thaliaCard()
            }
            Button {
                editsQuestions = true
            } label: {
                Label("Fragen bearbeiten", systemImage: "slider.horizontal.3")
            }
            .thaliaSecondaryAction()
        }
        .sheet(isPresented: $editsQuestions) {
            PlanSurveyEditor(survey: model.survey(surveyID), goals: app.store.planningGoalRecords()) { edited in
                model.saveSurvey(edited, store: app.store)
            }
            .thaliaLocalSheet(app)
        }
    }

    @ViewBuilder
    private func intro(_ survey: PlanSurvey) -> some View {
        if isFeedback {
            // Answers that came in through a share („Von Sam erhalten“, unchanged) need no hand-over; once they are
            // edited the note is back.
            if !WeekPlanningSharedFeedback.showsReceived(model) {
                InfoNote("Gib das Gerät weiter: \(personLabel(survey)) beantwortet die Fragen zu \(model.source.label) selbst.",
                         detail: "Die Antworten bleiben bei \(model.source.label) und gehen in den Plan für \(model.target.label) ein. Danach gibst du das Gerät zurück und tippst auf „Weiter“. Leere Fragen fehlen einfach im Plan.",
                         symbol: "hand.raised")
            }
        } else {
            Text("Wie war \(model.source.label)? Erst in eigenen Worten, dann die Fragen – so viel oder wenig, wie du magst. Es sind dieselben Antworten wie beim Wochenabschluss.")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func personLabel(_ survey: PlanSurvey) -> String {
        let named: String = model.respondent.trimmingCharacters(in: .whitespaces)
        return named.isEmpty ? survey.personLabel : named
    }

    private func respondentCard(_ survey: PlanSurvey) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Wer antwortet?")
                .font(.eyebrow)
                .foregroundStyle(Color.textSecondary)
            TextField("Wer antwortet?", text: respondentBinding, prompt: Text(survey.personLabel))
                .font(.rowTitle)
                .textFieldStyle(.plain)
                .focused(focus, equals: "respondent")
                .submitLabel(.done)
                .frame(minHeight: 32)
            Text("Eine Rolle wie „Partner:in“ oder „Freund:in“ reicht – sie steht so im Plan.")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private var respondentBinding: Binding<String> {
        let store: TrackerStore = app.store
        let model: WeekPlanningModel = model
        return Binding(get: { model.respondent }, set: { model.setRespondent($0, store: store) })
    }

    /// The close-week sheet's hint for a built-in recap question, else a short one by kind.
    private func placeholder(for question: PlanSurvey.Question) -> String {
        if let builtIn = ReflectionQuestion.week.first(where: { $0.id == question.id }) { return builtIn.hint }
        if question.id == PlanSurvey.recapFreeQuestionID { return "Was war los, was lief gut, was nicht?" }
        if question.kind.hasReason { return "Warum? (optional)" }
        return "Antwort"
    }
}

/// One question: 1–10 and/or Ja/Nein as big buttons, a reason or the text below.
struct WeekPlanningQuestionCard: View {
    let question: PlanSurvey.Question
    let answer: PlanSurveyAnswers.Answer
    let placeholder: String
    let focusKey: String
    var focus: FocusState<String?>.Binding
    let onChange: (PlanSurveyAnswers.Answer) -> Void

    private var kind: PlanSurvey.QuestionKind { question.kind }

    private var showsText: Bool { kind == .text || kind.hasReason }

    private var lines: ClosedRange<Int> { kind == .text ? 3...10 : 1...6 }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(question.text)
                .font(.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if kind.hasScore {
                WeekPlanningScorePicker(score: answer.score) { picked in
                    var copy: PlanSurveyAnswers.Answer = answer
                    copy.score = picked
                    onChange(copy)
                }
            }
            if kind.hasYesNo {
                WeekPlanningYesNoPicker(yes: answer.yes) { picked in
                    var copy: PlanSurveyAnswers.Answer = answer
                    copy.yes = picked
                    onChange(copy)
                }
            }
            if showsText {
                TextField(question.text, text: textBinding, prompt: Text(placeholder), axis: .vertical)
                    .font(.rowTitle)
                    .lineLimit(lines)
                    .textFieldStyle(.plain)
                    .padding(Space.m)
                    .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
                    .focused(focus, equals: focusKey)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private var textBinding: Binding<String> {
        let current: PlanSurveyAnswers.Answer = answer
        let report: (PlanSurveyAnswers.Answer) -> Void = onChange
        return Binding(get: { current.text }, set: { text in
            var copy: PlanSurveyAnswers.Answer = current
            copy.text = text
            report(copy)
        })
    }
}

/// 1 to 10 as buttons: one row where it fits, else two rows of five. A tap on the chosen one takes it back.
struct WeekPlanningScorePicker: View {
    let score: Int?
    let onPick: (Int?) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(Array(1...10))
            VStack(spacing: Space.xs) {
                row(Array(1...5))
                row(Array(6...10))
            }
        }
    }

    private func row(_ values: [Int]) -> some View {
        HStack(spacing: Space.xs) {
            ForEach(values, id: \.self) { value in
                scoreButton(value)
            }
        }
    }

    private func scoreButton(_ value: Int) -> some View {
        let selected: Bool = score == value
        let fill: AnyShapeStyle = selected ? AnyShapeStyle(Color.accentFill) : AnyShapeStyle(Color.surfaceInset)
        return Button {
            withMotion(Motion.tap) {
                onPick(selected ? nil : value)
            }
        } label: {
            Text(String(value))
                .font(.metricInline)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                .background(fill, in: .rect(cornerRadius: Radius.control, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.thaliaPress(scale: PressScale.small))
        .accessibilityLabel("\(value) von 10")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// „Ja“ and „Nein“ as two wide buttons; a tap on the chosen one takes it back.
struct WeekPlanningYesNoPicker: View {
    let yes: Bool?
    let onPick: (Bool?) -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            choice(true, title: "Ja", symbol: "hand.thumbsup")
            choice(false, title: "Nein", symbol: "hand.thumbsdown")
        }
    }

    private func choice(_ value: Bool, title: String, symbol: String) -> some View {
        let selected: Bool = yes == value
        let fill: AnyShapeStyle = selected ? AnyShapeStyle(Color.accentFill) : AnyShapeStyle(Color.surfaceInset)
        return Button {
            withMotion(Motion.tap) {
                onPick(selected ? nil : value)
            }
        } label: {
            Label(title, systemImage: symbol)
                .font(.rowTitle.weight(.semibold))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(fill, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.thaliaPress(scale: PressScale.regular))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - "Fragen bearbeiten"

/// The questions of a questionnaire: rename, kind, order, delete, add. Saved with „Fertig“.
struct PlanSurveyEditor: View {
    let onSave: (PlanSurvey) -> Void
    /// Kv13: the annual goals the feedback can count for („Zählt in die Wochennote“).
    let goals: [GoalRecord]
    @Environment(\.dismiss) private var dismiss
    private let original: PlanSurvey
    @State private var draft: PlanSurvey
    @State private var newText = ""
    @State private var newKind: PlanSurvey.QuestionKind = .text

    init(survey: PlanSurvey, goals: [GoalRecord] = [], onSave: @escaping (PlanSurvey) -> Void) {
        original = survey
        self.goals = goals
        self.onSave = onSave
        _draft = State(initialValue: survey)
        _newKind = State(initialValue: survey.audience == .person ? .scale10Reason : .text)
    }

    private var trimmedNew: String { newText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isDirty: Bool { draft != original || !trimmedNew.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                questionsSection
                addSection
                if draft.audience == .person {
                    personSection
                }
                if draft.id == PlanSurvey.feedbackID {
                    PlanSurveyScoreSection(survey: $draft, goals: goals)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Fragen bearbeiten")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: isDirty) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { save() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .thaliaSheetFrame(width: 560, height: 680)
        .interactiveDismissDisabled(isDirty)
    }

    private var questionsSection: some View {
        Section {
            ForEach($draft.questions) { $question in
                PlanSurveyQuestionRow(question: $question, isFreeText: question.id == PlanSurvey.recapFreeQuestionID,
                                      canMoveUp: question.id != draft.questions.first?.id,
                                      canMoveDown: question.id != draft.questions.last?.id) { offset in
                    move(question.id, by: offset)
                } delete: {
                    remove(question.id)
                }
            }
            .onDelete { offsets in
                draft.questions.remove(atOffsets: offsets)
            }
            .onMove { from, to in
                draft.questions.move(fromOffsets: from, toOffset: to)
            }
        } header: {
            SectionHeader(draft.title)
        } footer: {
            Text("Gelöschte Fragen verschwinden nur hier – schon gegebene Antworten bleiben bei ihrer Woche.")
        }
    }

    private var addSection: some View {
        Section {
            TextField("Neue Frage", text: $newText, axis: .vertical)
                .lineLimit(1...4)
                .onSubmit(add)
            Picker("Antwort", selection: $newKind) {
                ForEach(PlanSurvey.QuestionKind.allCases, id: \.self) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            Button("Frage hinzufügen", systemImage: "plus.circle.fill", action: add)
                .disabled(trimmedNew.isEmpty)
        } header: {
            SectionHeader("Neue Frage")
        }
    }

    private var personSection: some View {
        Section {
            TextField("Wer antwortet", text: $draft.personLabel)
        } header: {
            SectionHeader("Wer antwortet")
        } footer: {
            Text("Steht im Feld „Wer antwortet?“, solange dort nichts eingetragen ist.")
        }
    }

    private func add() {
        let text: String = trimmedNew
        guard !text.isEmpty else { return }
        let id: String = PlanSurvey.newQuestionID(text: text, in: draft.questions)
        withMotion(Motion.tap) {
            draft.questions.append(PlanSurvey.Question(id: id, text: text, kind: newKind))
        }
        newText = ""
    }

    private func move(_ id: String, by offset: Int) {
        guard let index = draft.questions.firstIndex(where: { $0.id == id }) else { return }
        let target: Int = index + offset
        guard draft.questions.indices.contains(target) else { return }
        withMotion(Motion.tap) {
            draft.questions.swapAt(index, target)
        }
    }

    private func remove(_ id: String) {
        withMotion(Motion.tap) {
            draft.questions.removeAll { $0.id == id }
        }
    }

    private func save() {
        if !trimmedNew.isEmpty { add() }
        onSave(draft)
        dismiss()
    }
}

/// Kv13: „Zählt in die Wochennote“ of the feedback questionnaire – the mean of its 1–10 answers as part of one annual
/// goal's week grade (`FeedbackScore`), also when the answers come after the week was closed.
struct PlanSurveyScoreSection: View {
    @Binding var survey: PlanSurvey
    let goals: [GoalRecord]

    var body: some View {
        Section {
            Picker("Zählt für", selection: $survey.scoreGoalKey) {
                Text("Kein Ziel").tag("")
                ForEach(goals, id: \.key) { (goal: GoalRecord) in
                    Text(goal.title).tag(goal.key)
                }
                // A goal that is gone stays selectable until another is picked.
                if !survey.scoreGoalKey.isEmpty && !goals.contains(where: { $0.key == survey.scoreGoalKey }) {
                    Text("Ziel \(survey.scoreGoalKey)").tag(survey.scoreGoalKey)
                }
            }
            if !survey.scoreGoalKey.isEmpty {
                Picker("Anteil an der Wochennote", selection: $survey.scoreShare) {
                    ForEach(FeedbackScore.shares, id: \.self) { (share: Double) in
                        Text(FeedbackScore.shareText(share)).tag(share)
                    }
                    if !FeedbackScore.shares.contains(survey.scoreShare) {
                        Text(FeedbackScore.shareText(survey.scoreShare)).tag(survey.scoreShare)
                    }
                }
            }
        } header: {
            SectionHeader("Zählt in die Wochennote")
        } footer: {
            Text(footer)
        }
    }

    private var footer: String {
        guard let goal = goals.first(where: { $0.key == survey.scoreGoalKey }) else {
            return "Wähl ein Ziel: Der Schnitt der Antworten von 1 bis 10 zählt dann in dessen Wochennote."
        }
        return "Die Wochennote von „\(goal.title)“ ist dann zu \(FeedbackScore.shareText(survey.scoreShare)) der Schnitt der Antworten von 1 bis 10 – auch wenn sie erst nach dem Wochenabschluss kommen. Ohne Antwort zählt nur deine eigene Wertung."
    }
}

/// One question in the editor: its text, its kind, then buttons to move or delete it (the Mac has no swipe).
struct PlanSurveyQuestionRow: View {
    @Binding var question: PlanSurvey.Question
    /// The recap's free text stays free text.
    let isFreeText: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let move: (Int) -> Void
    let delete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            TextField("Frage", text: $question.text, axis: .vertical)
                .lineLimit(1...4)
            if isFreeText {
                Text(PlanSurvey.QuestionKind.text.label)
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
            } else {
                Picker("Antwort", selection: $question.kind) {
                    ForEach(PlanSurvey.QuestionKind.allCases, id: \.self) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                .font(.rowDetail)
            }
            WeekPlanningRowActions(canMoveUp: canMoveUp, canMoveDown: canMoveDown, move: move, delete: delete)
        }
        .padding(.vertical, Space.xxs)
    }
}

/// „Nach oben“, „Nach unten“ and „Löschen“ as small borderless buttons – each its own target inside a form row.
struct WeekPlanningRowActions: View {
    let canMoveUp: Bool
    let canMoveDown: Bool
    let move: (Int) -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            Button {
                move(-1)
            } label: {
                icon("arrow.up")
            }
            .disabled(!canMoveUp)
            .accessibilityLabel("Nach oben")
            .help("Nach oben")
            Button {
                move(1)
            } label: {
                icon("arrow.down")
            }
            .disabled(!canMoveDown)
            .accessibilityLabel("Nach unten")
            .help("Nach unten")
            Spacer(minLength: Space.s)
            Button(role: .destructive, action: delete) {
                icon("trash")
            }
            .tint(Color.statusRed)
            .accessibilityLabel("Löschen")
            .help("Löschen")
        }
        .buttonStyle(.borderless)
        .font(.rowDetail.weight(.semibold))
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .frame(minWidth: 36, minHeight: 32)
            .contentShape(Rectangle())
    }
}

// MARK: - Step 4: "Kommende Woche"

/// The sheets step 4 opens.
enum WeekPlanningFormSheet: Identifiable {
    /// "Abschnitt bearbeiten".
    case section(PlanFormSection)
    /// "Feld hinzufügen".
    case field(PlanFormSection)

    var id: String {
        switch self {
        case .section(let section): return "abschnitt." + section.id
        case .field(let section): return "feld." + section.id
        }
    }
}

/// The header and one card per form section; a field opens its editor in place.
struct WeekPlanningComingStep: View {
    @Bindable var model: WeekPlanningModel
    var focus: FocusState<String?>.Binding
    @Environment(AppModel.self) private var app
    /// The open field ("<section>.<field>"), one at a time.
    @State private var expanded: String? = nil
    @State private var sheet: WeekPlanningFormSheet? = nil
    @State private var addsSection = false
    @State private var newSectionTitle = ""
    /// Kv13: a field opened from elsewhere („Arbeitszeit und Projekte planen“, a line of „Bisher“) – scrolled to its top,
    /// as „Bisher“ above it can be long.
    @State private var scrollTarget: String? = nil

    var body: some View {
        ScrollViewReader { proxy in
            content
                .onChange(of: scrollTarget) { _, key in
                    guard let key else { return }
                    Task { @MainActor in
                        // After the opened field is laid out.
                        try? await Task.sleep(for: .milliseconds(200))
                        withMotion(Motion.reveal) {
                            proxy.scrollTo(key, anchor: .top)
                        }
                        scrollTarget = nil
                    }
                }
        }
    }

    private var content: some View {
        let resolved: [PlanForm.ResolvedSection] = model.resolvedSections()
        return VStack(alignment: .leading, spacing: Space.l) {
            Text(introText)
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(resolved) { section in
                WeekPlanningSectionCard(section: section, baseline: model.baseline(for: section.section),
                                        expanded: $expanded, focus: focus,
                                        offersWorkBudget: model.offersWorkBudget(section.section),
                                        onChange: { line in addChange(line, to: section.section) },
                                        onAddWorkBudget: { addWorkBudget(to: section.section) },
                                        onValue: { fieldID, value in
                                            model.setValue(value, field: fieldID, section: section.id, store: app.store)
                                        },
                                        onNote: { text in
                                            model.setNote(text, section: section.id, store: app.store)
                                        },
                                        onAddField: { sheet = .field(section.section) },
                                        onEdit: { sheet = .section(section.section) })
            }
            Button {
                newSectionTitle = ""
                addsSection = true
            } label: {
                Label("Abschnitt hinzufügen", systemImage: "plus.rectangle.on.rectangle")
            }
            .thaliaSecondaryAction()
            if !model.deletedSections.isEmpty {
                restoreMenu
            }
        }
        .sheet(item: $sheet) { shown in
            sheetContent(shown)
                .thaliaLocalSheet(app)
        }
        .onAppear {
            // Kv13: the demo opens „Arbeitszeit und Projekte“ (`-DemoScreen ai-plan-work`).
            if expanded == nil, let key = model.demoExpandedField {
                expanded = key
                scrollTarget = key
            }
        }
        .alert("Neuer Abschnitt", isPresented: $addsSection) {
            TextField("Titel", text: $newSectionTitle)
            Button("Hinzufügen") {
                model.addSection(title: newSectionTitle, store: app.store)
            }
            Button("Abbrechen", role: .cancel) { }
        } message: {
            Text("Zum Beispiel „Haushalt“ oder „Ehrenamt“. Er bekommt ein Feld für die Änderungen der Woche – weitere fügst du danach hinzu.")
        }
    }

    @ViewBuilder
    private func sheetContent(_ shown: WeekPlanningFormSheet) -> some View {
        switch shown {
        case .section(let section):
            PlanFormSectionEditor(section: section) { edited in
                model.saveSection(edited, store: app.store)
            } delete: {
                trash(section)
            }
        case .field(let section):
            PlanFormFieldEditor(section: section) { field in
                var edited: PlanFormSection = section
                edited.formFields.append(field)
                model.saveSection(edited, store: app.store)
                expanded = section.id + "." + field.id
            }
        }
    }

    /// Kv13: „Arbeitszeit und Projekte planen“ – the field comes in at the top and opens.
    private func addWorkBudget(to section: PlanFormSection) {
        let fieldID: String = model.addWorkBudget(to: section, store: app.store)
        let key: String = section.id + "." + fieldID
        withMotion(Motion.reveal) {
            expanded = key
        }
        scrollTarget = key
    }

    /// Kv13: names the week „Bisher“ comes from.
    private var introText: String {
        guard let week = model.baselineWeek else {
            return "Was steht in \(model.target.label) an? Ohne Eingabe gilt, was in der Vorwoche stand – tipp ein Feld an, um es zu ändern."
        }
        return "Was steht in \(model.target.label) an? Unter „Bisher“ steht je Ziel, was in \(week.label) geplant war. Bleibt es so, einfach weiter – sonst einen Punkt antippen oder ein Feld ändern."
    }

    /// Kv13: „Ändern…“ on a line of „Bisher“ – the line starts a new row in „Änderungen für diese Woche“, the field opens.
    private func addChange(_ line: String, to section: PlanFormSection) {
        guard let fieldID = model.addChange(line, section: section, store: app.store) else { return }
        let key: String = section.id + "." + fieldID
        withMotion(Motion.reveal) {
            expanded = key
        }
        scrollTarget = key
        let binding: FocusState<String?>.Binding = focus
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            binding.wrappedValue = key
        }
    }

    /// Deleted sections come back from here (a goal's section too – it has no other way back).
    private var restoreMenu: some View {
        Menu {
            ForEach(model.deletedSections, id: \.id) { (section: PlanFormSection) in
                Button(section.title) {
                    model.restoreSection(section, store: app.store)
                }
            }
        } label: {
            Label("Abschnitt zurückholen", systemImage: "arrow.uturn.backward")
        }
        .menuStyle(.button)
        .thaliaSecondaryAction()
        .fixedSize()
        .accessibilityHint("Holt einen gelöschten Abschnitt mit seinen Feldern zurück")
    }

    private func trash(_ section: PlanFormSection) {
        let store: TrackerStore = app.store
        let change: RecordChange = model.trashSection(section, store: store)
        guard !change.isEmpty else { return }
        let shown: WeekPlanningModel = model
        app.toasts.show("„\(section.title)“ gelöscht", symbol: "trash") {
            shown.undoSectionChange(change, store: store)
        }
    }
}

/// One section: its fields with value and chip, its note, "Feld hinzufügen" and "Abschnitt bearbeiten".
struct WeekPlanningSectionCard: View {
    let section: PlanForm.ResolvedSection
    /// Kv13: what the section had before (the goal's items and measures, earlier entries).
    var baseline: PlanBaseline = PlanBaseline(week: nil)
    @Binding var expanded: String?
    var focus: FocusState<String?>.Binding
    /// Kv13: the section counts as work and has no „Arbeitszeit und Projekte“ yet.
    var offersWorkBudget: Bool = false
    /// Kv13: a line of „Bisher“ to start a change with.
    var onChange: (String) -> Void = { _ in }
    /// Kv13: „Arbeitszeit und Projekte planen“.
    var onAddWorkBudget: () -> Void = { }
    let onValue: (String, PlanFormAnswers.FieldValue?) -> Void
    let onNote: (String) -> Void
    let onAddField: () -> Void
    let onEdit: () -> Void

    private var accent: Color? {
        guard let key = section.section.goalKey else { return nil }
        return GoalPalette.color(goal: key)
    }

    private var lastFieldID: String? { section.fields.last?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(section.section.title)
                    .font(.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.s)
                if section.hasContent {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.rowDetail)
                        .foregroundStyle(Color.statusGreen)
                        .accessibilityLabel("Ausgefüllt")
                }
            }
            if offersWorkBudget {
                Button(action: onAddWorkBudget) {
                    Label("Arbeitszeit und Projekte planen", systemImage: "chart.pie")
                }
                .thaliaSecondaryAction()
                .accessibilityHint("Verfügbare Arbeitszeit, Einheiten und je Projekt Ergebnisse und PH – wird jede Woche übernommen")
            }
            if !baseline.isEmpty {
                WeekPlanningBaselineBox(baseline: baseline, canChange: section.section.field(PlanForm.changesFieldID) != nil,
                                        onChange: onChange)
            }
            ForEach(section.fields) { field in
                let key: String = section.id + "." + field.id
                WeekPlanningFieldRow(field: field, focusKey: key, isExpanded: expanded == key, focus: focus,
                                     budgetProjects: baseline.groups.map(\.title)) {
                    withMotion(Motion.reveal) {
                        expanded = expanded == key ? nil : key
                    }
                } onValue: { value in
                    onValue(field.id, value)
                }
                .id(key)
                if field.id != lastFieldID {
                    Divider()
                }
            }
            if section.fields.isEmpty {
                Text("Noch keine Felder.")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
            }
            TextField("Notiz", text: noteBinding, prompt: Text("Notiz zu diesem Abschnitt (optional)"), axis: .vertical)
                .font(.rowDetail)
                .lineLimit(1...6)
                .textFieldStyle(.plain)
                .padding(Space.s)
                .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
                .focused(focus, equals: section.id + ".notiz")
                .padding(.top, Space.xs)
            HStack(spacing: Space.m) {
                Button("Feld hinzufügen", systemImage: "plus", action: onAddField)
                Spacer(minLength: Space.s)
                Button(action: onEdit) {
                    // One line next to „Feld hinzufügen“: the short title where the long one would wrap.
                    ViewThatFits(in: .horizontal) {
                        Label("Abschnitt bearbeiten", systemImage: "slider.horizontal.3").lineLimit(1)
                        Label("Bearbeiten", systemImage: "slider.horizontal.3").lineLimit(1)
                    }
                }
                .accessibilityLabel("Abschnitt bearbeiten")
            }
            .font(.rowDetail.weight(.semibold))
            .buttonStyle(.borderless)
            .tint(Brand.accent)
            .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard(accent: accent)
    }

    private var noteBinding: Binding<String> {
        let current: String = section.note
        let report: (String) -> Void = onNote
        return Binding(get: { current }, set: { report($0) })
    }
}

/// Kv13: „Bisher“ – what applied before the planned week, to compare with instead of the old notes: per category the
/// items and measures of the latest planned week, then the section's „Jede Woche neu“ fields and note as last filled in.
/// Open by default (the choice is remembered for all sections); „Ändern…“ on a line starts a change with it.
struct WeekPlanningBaselineBox: View {
    let baseline: PlanBaseline
    let canChange: Bool
    let onChange: (String) -> Void
    @AppStorage("plan.baseline.shown") private var isShown = true

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Button {
                withMotion(Motion.reveal) { isShown.toggle() }
            } label: {
                HStack(spacing: Space.s) {
                    Label {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("Bisher")
                                .font(.rowDetail.weight(.semibold))
                            if !baseline.summary.isEmpty {
                                Text(baseline.summary)
                                    .font(.rowMeta)
                                    .foregroundStyle(Color.textSecondary)
                            }
                        }
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(Color.textSecondary)
                    }
                    Spacer(minLength: Space.s)
                    Image(systemName: "chevron.down")
                        .font(.rowMeta.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                        .rotationEffect(.degrees(isShown ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isShown ? "Blendet aus, was bisher galt" : "Zeigt, was bisher galt")
            if isShown {
                ForEach(baseline.groups) { (group: PlanBaseline.Group) in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(group.title)
                            .font(.rowMeta.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(group.lines) { (line: PlanBaseline.Line) in
                            lineRow(line)
                        }
                    }
                }
                ForEach(baseline.earlier) { (entry: PlanBaseline.Earlier) in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("\(entry.label) · \(entry.week.label)")
                            .font(.rowMeta.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                        Text(entry.value)
                            .font(.rowDetail)
                            .foregroundStyle(Color.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                if canChange && !baseline.groups.isEmpty {
                    Text("Bleibt es so, einfach weiter. Sonst einen Punkt antippen – er kommt in „Änderungen für diese Woche“.")
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
    }

    @ViewBuilder
    private func lineRow(_ line: PlanBaseline.Line) -> some View {
        let row = HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: line.isMeasure ? "ruler" : "circle")
                .font(.system(size: 7, weight: .semibold))
                .foregroundStyle(Color.textSecondary)
                .frame(width: 10)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(line.title)
                    .font(.rowDetail)
                    .foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if !line.detail.isEmpty {
                    Text(line.detail)
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        if canChange {
            Button {
                onChange(line.changeStart)
            } label: {
                row
            }
            .buttonStyle(.plain)
            .accessibilityHint("Übernimmt den Punkt in „Änderungen für diese Woche“")
        } else {
            row
        }
    }
}

/// A field: label, value and where it comes from; a tap opens the editor with the quick values below it.
struct WeekPlanningFieldRow: View {
    let field: PlanForm.ResolvedField
    let focusKey: String
    let isExpanded: Bool
    var focus: FocusState<String?>.Binding
    /// Kv13: the first projects of a new work budget.
    var budgetProjects: [String] = []
    let toggle: () -> Void
    let onValue: (PlanFormAnswers.FieldValue?) -> Void

    private var kind: PlanFormSection.FieldKind { field.field.kind }

    /// The value as one short line (a list with " · ").
    private var valueText: String {
        switch field.origin {
        case .open: return "Offen – noch nicht geplant"
        case .none: return "0 – bewusst nichts"
        case .empty: return "Noch nichts eingetragen"
        case .thisWeek, .carried: return WeekPlanningFieldText.shown(field.value, kind: kind, unit: field.field.unit)
        }
    }

    private var hint: String {
        isExpanded ? "Schließt das Feld" : "Öffnet das Feld zum Ändern"
    }

    private var valueColor: Color {
        switch field.origin {
        case .thisWeek, .carried: return Color.primary
        default: return Color.textSecondary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Button(action: toggle) {
                HStack(alignment: .center, spacing: Space.s) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(field.field.label)
                            .font(.rowDetail.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                        Text(valueText)
                            .font(.rowTitle)
                            .foregroundStyle(valueColor)
                            .multilineTextAlignment(.leading)
                            .thaliaLineLimit(3)
                    }
                    Spacer(minLength: Space.s)
                    if let chip = field.chip {
                        WeekPlanningOriginChip(text: chip, origin: field.origin)
                    }
                    Image(systemName: "chevron.down")
                        .font(.rowMeta.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.thaliaPress(scale: PressScale.wide))
            .accessibilityHint(hint)
            if isExpanded {
                WeekPlanningFieldEditor(field: field, focusKey: focusKey, focus: focus, budgetProjects: budgetProjects, onValue: onValue)
                    .transition(.opacity)
            }
        }
    }
}

/// "wie KW51", "geändert", "Offen", "0" in a small capsule.
struct WeekPlanningOriginChip: View {
    let text: String
    let origin: PlanForm.Origin

    private var tint: Color {
        switch origin {
        case .thisWeek: return text == "geändert" ? Brand.accent : Color.textSecondary
        case .carried: return Color.textSecondary
        case .open: return Color.statusOrange
        case .none: return Color.textSecondary
        case .empty: return Color.textSecondary
        }
    }

    var body: some View {
        Text(text)
            .font(.badgeLabel)
            .foregroundStyle(tint)
            .padding(.horizontal, Space.s)
            .padding(.vertical, Space.xxs)
            .background(tint.opacity(0.12), in: .capsule)
            .fixedSize()
    }
}

/// The open field: its input by kind, then „Offen“, „0“ and „wie KWnn“ (or „Leeren“). Typing saves; an empty input takes
/// the default again.
struct WeekPlanningFieldEditor: View {
    let field: PlanForm.ResolvedField
    let focusKey: String
    var focus: FocusState<String?>.Binding
    /// Kv13: the first projects of a new work budget (the goal's categories).
    var budgetProjects: [String] = []
    let onValue: (PlanFormAnswers.FieldValue?) -> Void
    @State private var draft: String
    /// Kv13: a new value after „wie KWnn“ rebuilds the work budget's form.
    @State private var budgetToken = 0

    init(field: PlanForm.ResolvedField, focusKey: String, focus: FocusState<String?>.Binding, budgetProjects: [String] = [],
         onValue: @escaping (PlanFormAnswers.FieldValue?) -> Void) {
        self.field = field
        self.focusKey = focusKey
        self.focus = focus
        self.budgetProjects = budgetProjects
        self.onValue = onValue
        let start: String = field.value
        _draft = State(initialValue: start)
    }

    private var kind: PlanFormSection.FieldKind { field.field.kind }

    private var prompt: String {
        if let hint = field.field.hint, !hint.isEmpty { return hint }
        switch kind {
        case .list: return "Ein Eintrag pro Zeile"
        case .number: return "Zahl"
        default: return "Eintragen"
        }
    }

    private var resetTitle: String {
        guard let week = field.defaultWeek else { return "Leeren" }
        return "wie \(week.label)"
    }

    /// Something is set for this week (a value, "Offen" or "0") – reset takes it back.
    private var canReset: Bool {
        switch field.origin {
        case .thisWeek, .open, .none: return true
        case .carried, .empty: return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            input
            WrapLayout(spacing: Space.s) {
                if kind != .budget {
                    ChipButton(title: "Offen", isSelected: field.origin == PlanForm.Origin.open, symbol: "questionmark") {
                        pick(.open)
                    }
                    .accessibilityLabel("Offen – noch nicht geplant")
                    ChipButton(title: "0", isSelected: field.origin == PlanForm.Origin.none, symbol: "circle.slash") {
                        pick(.nothing)
                    }
                    .accessibilityLabel("0 – bewusst nichts")
                }
                if canReset {
                    ChipButton(title: resetTitle, isSelected: false, symbol: "arrow.uturn.backward") {
                        reset()
                    }
                }
            }
        }
        .padding(.bottom, Space.xs)
    }

    @ViewBuilder
    private var input: some View {
        switch kind {
        case .yesNo:
            WeekPlanningYesNoPicker(yes: yesValue) { picked in
                setYes(picked)
            }
        case .number:
            HStack(spacing: Space.s) {
                numberField
                if let unit = field.field.unit, !unit.isEmpty {
                    Text(unit)
                        .font(.rowTitle)
                        .foregroundStyle(Color.textSecondary)
                }
            }
        case .budget:
            // Kv13: „Arbeitszeit und Projekte“ – its own form; „wie KWnn“ starts it again from the week before.
            WorkBudgetEditor(start: WorkBudget.decode(field.value), projects: budgetProjects) { budget in
                onValue(PlanFormAnswers.FieldValue.value(budget.encoded))
            }
            .id(budgetToken)
        case .text, .list:
            TextField(field.field.label, text: textBinding, prompt: Text(prompt), axis: .vertical)
                .font(.rowTitle)
                .lineLimit(kind == .list ? 2...10 : 1...6)
                .textFieldStyle(.plain)
                .padding(Space.m)
                .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
                .focused(focus, equals: focusKey)
        }
    }

    @ViewBuilder
    private var numberField: some View {
        #if os(iOS)
        TextField(field.field.label, text: textBinding, prompt: Text(prompt))
            .font(.rowTitle)
            .keyboardType(.decimalPad)
            .textFieldStyle(.plain)
            .padding(Space.m)
            .frame(maxWidth: 160)
            .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
            .focused(focus, equals: focusKey)
        #else
        TextField(field.field.label, text: textBinding, prompt: Text(prompt))
            .font(.rowTitle)
            .textFieldStyle(.plain)
            .padding(Space.m)
            .frame(maxWidth: 160)
            .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
            .focused(focus, equals: focusKey)
        #endif
    }

    private var yesValue: Bool? {
        guard field.origin == PlanForm.Origin.thisWeek || isCarried else { return nil }
        return WeekPlanningFieldText.yes(field.value)
    }

    private var isCarried: Bool {
        if case .carried = field.origin { return true }
        return false
    }

    /// Typing saves at once (the model writes it debounced); an empty input takes the default again.
    private var textBinding: Binding<String> {
        Binding(get: { draft }, set: { text in
            draft = text
            let trimmed: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
            onValue(trimmed.isEmpty ? nil : PlanFormAnswers.FieldValue.value(text))
        })
    }

    private func setYes(_ picked: Bool?) {
        guard let picked else {
            onValue(nil)
            return
        }
        onValue(PlanFormAnswers.FieldValue.value(picked ? "ja" : "nein"))
    }

    private func pick(_ value: PlanFormAnswers.FieldValue) {
        focus.wrappedValue = nil
        draft = ""
        withMotion(Motion.tap) {
            onValue(value)
        }
    }

    private func reset() {
        focus.wrappedValue = nil
        draft = field.defaultValue ?? ""
        withMotion(Motion.tap) {
            onValue(nil)
            budgetToken += 1
        }
    }
}

/// How a form value reads in the row.
enum WeekPlanningFieldText {
    /// A list's entries with " · ", a number with its unit, „Ja“/„Nein“, else the text on one line.
    static func shown(_ value: String, kind: PlanFormSection.FieldKind, unit: String?) -> String {
        let trimmed: String = value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .list:
            let entries: [String] = trimmed.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .map { $0.hasPrefix("- ") ? String($0.dropFirst(2)) : $0 }
                .filter { !$0.isEmpty }
            return entries.joined(separator: " · ")
        case .number:
            guard let unit, !unit.isEmpty else { return trimmed }
            return trimmed + " " + unit
        case .yesNo:
            guard let yes = yes(trimmed) else { return trimmed }
            return yes ? "Ja" : "Nein"
        case .text:
            return trimmed.replacingOccurrences(of: "\n", with: " ")
        case .budget:
            return WorkBudget.decode(trimmed)?.summary ?? trimmed.replacingOccurrences(of: "\n", with: " ")
        }
    }

    /// "ja"/"nein" (also "yes", "no", "true", "false"); nil for anything else.
    static func yes(_ value: String) -> Bool? {
        switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "ja", "j", "yes", "true", "1": return true
        case "nein", "n", "no", "false": return false
        default: return nil
        }
    }
}

// MARK: - "Abschnitt bearbeiten" and "Feld hinzufügen"

/// A section's title and fields (label, kind, unit, default; order, delete); the section itself can go to "Zuletzt
/// gelöscht" (not the header). Saved with „Fertig“.
struct PlanFormSectionEditor: View {
    let onSave: (PlanFormSection) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    private let original: PlanFormSection
    @State private var draft: PlanFormSection
    @State private var newLabel = ""
    @State private var confirmsDelete = false

    init(section: PlanFormSection, save: @escaping (PlanFormSection) -> Void, delete: @escaping () -> Void) {
        original = section
        onSave = save
        onDelete = delete
        _draft = State(initialValue: section)
    }

    private var trimmedNew: String { newLabel.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isDirty: Bool { draft != original || !trimmedNew.isEmpty }

    private var titleFooter: String {
        if draft.isHeader { return "Steht im Plan über allen Abschnitten." }
        if draft.goalKey != nil { return "Gehört zu einem Jahresziel – der Titel steht so im Plan." }
        return "Ein eigener Abschnitt – der Titel steht so im Plan."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titel", text: $draft.title)
                } header: {
                    SectionHeader("Abschnitt")
                } footer: {
                    Text(titleFooter)
                }
                fieldsSection
                Section {
                    TextField("Neues Feld", text: $newLabel)
                        .onSubmit(addField)
                    Button("Feld hinzufügen", systemImage: "plus.circle.fill", action: addField)
                        .disabled(trimmedNew.isEmpty)
                } header: {
                    SectionHeader("Neues Feld")
                } footer: {
                    Text("Art, Einheit und Vorgabe stellst du danach in der Liste ein.")
                }
                if !draft.isHeader {
                    Section {
                        Button("Abschnitt löschen", systemImage: "trash", role: .destructive) {
                            confirmsDelete = true
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Abschnitt bearbeiten")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: isDirty) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { save() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("„\(original.title)“ löschen?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    dismiss()
                    onDelete()
                }
                Button("Abbrechen", role: .cancel) { }
            } message: {
                Text("Eingetragene Werte bleiben gespeichert. „Widerrufen“ im Hinweis oder „Abschnitt zurückholen“ unten im Formular holt ihn zurück.")
            }
        }
        .thaliaSheetFrame(width: 560, height: 680)
        .interactiveDismissDisabled(isDirty)
    }

    private var fieldsSection: some View {
        Section {
            ForEach($draft.formFields) { $field in
                PlanFormFieldEditRow(field: $field, canMoveUp: field.id != draft.formFields.first?.id,
                                     canMoveDown: field.id != draft.formFields.last?.id) { offset in
                    move(field.id, by: offset)
                } delete: {
                    remove(field.id)
                }
            }
            .onDelete { offsets in
                draft.formFields.remove(atOffsets: offsets)
            }
            .onMove { from, to in
                draft.formFields.move(fromOffsets: from, toOffset: to)
            }
        } header: {
            SectionHeader("Felder")
        } footer: {
            Text("Gelöschte Felder verschwinden nur aus dem Formular – frühere Werte bleiben bei ihrer Woche.")
        }
    }

    private func addField() {
        let label: String = trimmedNew
        guard !label.isEmpty else { return }
        let field = PlanFormSection.Field(id: draft.newFieldID(label: label), label: label)
        withMotion(Motion.tap) {
            draft.formFields.append(field)
        }
        newLabel = ""
    }

    private func move(_ id: String, by offset: Int) {
        guard let index = draft.formFields.firstIndex(where: { $0.id == id }) else { return }
        let target: Int = index + offset
        guard draft.formFields.indices.contains(target) else { return }
        withMotion(Motion.tap) {
            draft.formFields.swapAt(index, target)
        }
    }

    private func remove(_ id: String) {
        withMotion(Motion.tap) {
            draft.formFields.removeAll { $0.id == id }
        }
    }

    private func save() {
        if !trimmedNew.isEmpty { addField() }
        onSave(draft)
        dismiss()
    }
}

/// A field in the section editor's list: label, then kind and default.
struct PlanFormFieldSummary: View {
    let field: PlanFormSection.Field

    private var detail: String {
        var parts: [String] = [field.kind.label]
        if let unit = field.unit, !unit.isEmpty { parts.append(unit) }
        parts.append(field.carry.label)
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(field.label.isEmpty ? "Ohne Bezeichnung" : field.label)
                .font(.rowTitle)
            Text(detail)
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
        }
    }
}

/// "Feld hinzufügen": a new field for a section, saved into it with „Hinzufügen“.
struct PlanFormFieldEditor: View {
    let section: PlanFormSection
    let onAdd: (PlanFormSection.Field) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var field = PlanFormSection.Field(id: "", label: "")

    init(section: PlanFormSection, add: @escaping (PlanFormSection.Field) -> Void) {
        self.section = section
        onAdd = add
    }

    private var label: String { field.label.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            PlanFormFieldForm(field: $field)
                .navigationTitle("Feld für „\(section.title)“")
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCancelButton(isDirty: !label.isEmpty) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Hinzufügen") { add() }
                            .keyboardShortcut(.defaultAction)
                            .disabled(label.isEmpty)
                    }
                }
        }
        .thaliaSheetFrame(width: 520, height: 560)
        .interactiveDismissDisabled(!label.isEmpty)
    }

    private func add() {
        guard !label.isEmpty else { return }
        var added: PlanFormSection.Field = field
        added.label = label
        added.id = section.newFieldID(label: label)
        onAdd(added)
        dismiss()
    }
}

/// A field of the section editor: its summary, opened its settings and the buttons to move or delete it.
struct PlanFormFieldEditRow: View {
    @Binding var field: PlanFormSection.Field
    let canMoveUp: Bool
    let canMoveDown: Bool
    let move: (Int) -> Void
    let delete: () -> Void
    @State private var isOpen = false

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            PlanFormFieldRows(field: $field)
            WeekPlanningRowActions(canMoveUp: canMoveUp, canMoveDown: canMoveDown, move: move, delete: delete)
        } label: {
            PlanFormFieldSummary(field: field)
        }
    }
}

/// A field's settings as form rows: label, kind, unit (numbers), default, hint.
struct PlanFormFieldRows: View {
    @Binding var field: PlanFormSection.Field

    var body: some View {
        TextField("Bezeichnung", text: $field.label, prompt: Text("z. B. Seiten pro Tag"))
        Picker("Art", selection: $field.kind) {
            ForEach(PlanFormSection.FieldKind.allCases, id: \.self) { kind in
                Text(kind.label).tag(kind)
            }
        }
        if field.kind == .number {
            TextField("Einheit", text: unitBinding, prompt: Text("z. B. Seiten, ×, km"))
        }
        Picker("Vorgabe", selection: $field.carry) {
            ForEach(PlanFormSection.Carry.allCases, id: \.self) { carry in
                Text(carry.label).tag(carry)
            }
        }
        TextField("Hinweis", text: hintBinding, prompt: Text("Hilfe im leeren Feld (optional)"), axis: .vertical)
            .lineLimit(1...3)
    }

    private var unitBinding: Binding<String> {
        let binding: Binding<PlanFormSection.Field> = $field
        return Binding(get: { binding.wrappedValue.unit ?? "" }, set: { text in
            let trimmed: String = text.trimmingCharacters(in: .whitespaces)
            binding.wrappedValue.unit = trimmed.isEmpty ? nil : text
        })
    }

    private var hintBinding: Binding<String> {
        let binding: Binding<PlanFormSection.Field> = $field
        return Binding(get: { binding.wrappedValue.hint ?? "" }, set: { text in
            let trimmed: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
            binding.wrappedValue.hint = trimmed.isEmpty ? nil : text
        })
    }
}

/// "Feld hinzufügen"'s form: the field's settings with a word on the default.
struct PlanFormFieldForm: View {
    @Binding var field: PlanFormSection.Field

    private var carryFooter: String {
        switch field.carry {
        case .previousWeek: return "„Wie Vorwoche“: ohne Eingabe gilt der Wert der Woche davor."
        case .fresh: return "„Jede Woche neu“: jede Woche leer – gut für Termine und Besonderheiten."
        }
    }

    var body: some View {
        Form {
            Section {
                PlanFormFieldRows(field: $field)
            } header: {
                SectionHeader("Feld")
            } footer: {
                Text(carryFooter)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - "Notiz einfügen"

/// A whole weekly note pasted in: what Thalia read (recap, feedback, the coming week), what it didn't, „Übernehmen“.
struct WeekNoteImportSheet: View {
    @Bindable var model: WeekPlanningModel
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var goals: [GoalRecord] = []
    @State private var result: WeekNoteImport.Result? = nil
    @State private var parsing = false
    @State private var parseTask: Task<Void, Never>? = nil
    @State private var showsUnread = false
    @FocusState private var editing: Bool

    init(model: WeekPlanningModel) {
        self.model = model
    }

    private var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var canApply: Bool {
        guard let result, !parsing else { return false }
        return !result.isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    inputCard
                    if let result {
                        WeekNotePreviewCard(result: result, source: model.source, target: model.target,
                                            showsUnread: $showsUnread)
                    } else if parsing {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(Space.l)
                .frame(maxWidth: 600, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .thaliaCanvas()
            .background(Color.surfaceBackground)
            .safeAreaInset(edge: .bottom) {
                applyBar
            }
            .navigationTitle("Notiz einfügen")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: hasText) { dismiss() }
                }
            }
        }
        .thaliaSheetFrame(width: 600, height: 760)
        .interactiveDismissDisabled(hasText)
        .onAppear {
            goals = app.store.planningGoalRecords()
        }
        .onDisappear {
            parseTask?.cancel()
        }
        .onChange(of: text) { _, newText in
            scheduleParse(newText)
        }
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Die ganze Wochennotiz einfügen – Rückblick, Rückmeldung und die Angaben zur kommenden Woche. Thalia zeigt, was sie gelesen hat; erst „Übernehmen“ speichert.")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text)
                .font(.rowDetail)
                .scrollContentBackground(.hidden)
                .focused($editing)
                .accessibilityLabel("Wochennotiz")
                .frame(minHeight: 180, maxHeight: 320)
                .padding(Space.s)
                .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
            HStack(spacing: Space.s) {
                PasteButton(payloadType: String.self) { strings in
                    let pasted: String = strings.joined(separator: "\n")
                    Task { @MainActor in
                        text = pasted
                        editing = false
                    }
                }
                .labelStyle(.titleAndIcon)
                Spacer(minLength: Space.s)
                if hasText {
                    Button("Leeren", systemImage: "xmark.circle") {
                        text = ""
                    }
                    .buttonStyle(.borderless)
                    .font(.rowDetail)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private var applyBar: some View {
        Button {
            apply()
        } label: {
            Text("Übernehmen")
                .frame(maxWidth: .infinity)
        }
        .thaliaPrimaryAction()
        .disabled(!canApply)
        .keyboardShortcut(editing ? nil : KeyboardShortcut.defaultAction)
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    /// Reads the note off the main thread, 0.35 s after the last change.
    private func scheduleParse(_ newText: String) {
        parseTask?.cancel()
        let trimmed: String = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            result = nil
            parsing = false
            return
        }
        parsing = true
        let known: [GoalRecord] = goals
        parseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let parsed: WeekNoteImport.Result = await Task.detached(priority: .userInitiated) {
                WeekNoteImport.parse(newText, goals: known)
            }.value
            guard !Task.isCancelled else { return }
            result = parsed
            parsing = false
            AppLog.info("Planning: note read (\(parsed.summaryLines.count) parts, \(parsed.unread.count) lines not read)",
                        category: "ui")
        }
    }

    private func apply() {
        guard let result, canApply else { return }
        let store: TrackerStore = app.store
        let planning: WeekPlanningModel = model
        planning.flush(store)
        let records: WeekNoteImport.Records = store.weekNoteRecords(result, target: planning.target)
        let applied: WeekNoteApplied = store.applyWeekNote(records)
        planning.reloadAll(store)
        if applied.isEmpty {
            app.toasts.show("Nichts Neues in der Notiz", symbol: "info.circle")
        } else {
            app.toasts.show("Notiz übernommen", symbol: "checkmark.circle.fill") {
                store.undoWeekNote(applied)
                planning.reloadAll(store)
            }
        }
        dismiss()
    }
}

/// What the note gave, part by part; a week number other than the planned week's is named; lines not read fold out.
struct WeekNotePreviewCard: View {
    let result: WeekNoteImport.Result
    let source: WeekKey
    let target: WeekKey
    @Binding var showsUnread: Bool

    private var noteWeek: WeekKey? { result.week(near: target) }

    private var title: String { result.isEmpty ? "Nichts erkannt" : "Das hat Thalia gelesen" }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(title)
                .font(.cardTitle)
                .accessibilityAddTraits(.isHeader)
            if result.isEmpty {
                Text("Die Notiz hat keine bekannten Überschriften wie „Rückblick“, „Rückmeldung“ oder „Kommende Woche“.")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(result.summaryLines.filter { !$0.hasPrefix("Nicht gelesen") }, id: \.self) { line in
                Label(line, systemImage: "checkmark.circle")
                    .font(.rowDetail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !result.isEmpty {
                Text("Rückblick und Rückmeldung kommen zu \(source.label), die Angaben zur Woche zu \(target.label). Was schon da ist, wird ersetzt.")
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let noteWeek, noteWeek != target {
                Label("Die Notiz nennt \(noteWeek.label) – sie wird trotzdem für \(target.label) übernommen.",
                      systemImage: "exclamationmark.circle")
                    .font(.rowDetail)
                    .foregroundStyle(Color.statusOrange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !result.unread.isEmpty {
                DisclosureGroup(isExpanded: $showsUnread) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        ForEach(Array(result.unread.prefix(40).enumerated()), id: \.offset) { pair in
                            Text(pair.element)
                                .font(.rowMeta)
                                .foregroundStyle(Color.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, Space.xs)
                } label: {
                    Text("Nicht gelesen: " + Format.count(result.unread.count, "Zeile", "Zeilen"))
                        .font(.rowDetail.weight(.semibold))
                }
                .tint(Color.primary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }
}
