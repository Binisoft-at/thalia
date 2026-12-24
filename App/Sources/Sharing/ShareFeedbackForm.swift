import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 3 (A7): „Rückmeldung geben“ – the followed person's own questions („Rückmeldung“, `ShareMeta.survey`) for
// one of their weeks, with the cards of the week planning (score 0–10, yes/no, text); „Senden“ writes it, signed with
// the name this person gives here. Sent once, it opens with the answers to change them. `-DemoScreen share-feedback`
// fills in sample answers.

/// The feedback form (pushed from a followed person's week, or in `ShareFeedbackSheet`).
struct ShareFeedbackForm: View {
    let incomingID: String
    let week: WeekKey
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var answers: [String: PlanSurveyAnswers.Answer] = [:]
    @State private var myName = ""
    @State private var prepared = false
    @State private var sending = false
    @State private var edited = false
    /// Why the last „Senden“ didn't go out (shown above the button).
    @State private var sendProblem: ShareProblem?
    @FocusState private var focus: String?

    var body: some View {
        let sharing: ShareService = app.sharing
        let share: IncomingShare? = sharing.incomingShare(id: incomingID)
        let survey: SharedSurvey? = share.flatMap { (shown: IncomingShare) -> SharedSurvey? in sharing.survey(of: shown) }
        SharingScroll {
            if let share, let survey {
                form(share: share, survey: survey)
            } else {
                SharingEmptyCard(symbol: "questionmark.bubble", title: ShareProblem.noQuestions.title,
                                 text: ShareProblem.noQuestions.hint)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if let share, survey != nil {
                sendBar(share)
            }
        }
        .navigationTitle("Rückmeldung \(week.label)")
        .inlineNavigationTitle()
        .onAppear { prepare(share: share, survey: survey) }
        .unsavedInput(edited && !sending, in: app)
    }

    // MARK: The form

    private func form(share: IncomingShare, survey: SharedSurvey) -> some View {
        let name: String = app.sharing.ownerName(of: share)
        let questions: [PlanSurvey.Question] = survey.planSurvey.questions
        let status: ShareStatus = app.sharing.status(of: share)
        return VStack(alignment: .leading, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(survey.title.isEmpty ? "Rückmeldung an \(name)" : survey.title)
                    .font(.displayTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("\(name) hat diese Fragen zu \(week.label) vorbereitet. Deine Antworten gehen an \(name) und fließen in die Wochenplanung von \(name) ein. Plant \(name) mit einer KI, gehen sie dafür auch an den KI-Dienst.")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let sent = app.sharing.sentFeedback(share, week: week) {
                Label("Gesendet \(SyncDevice.seenText(sent.sentAt)) – „Senden“ ersetzt die Antworten.", systemImage: "checkmark.circle.fill")
                    .font(.rowDetail)
                    .foregroundStyle(Color.statusGreen)
                    .fixedSize(horizontal: false, vertical: true)
            }
            nameCard
            ForEach(questions, id: \.id) { (question: PlanSurvey.Question) in
                WeekPlanningQuestionCard(question: question,
                                         answer: answers[question.id] ?? PlanSurveyAnswers.Answer(),
                                         placeholder: "Deine Antwort",
                                         focusKey: question.id,
                                         focus: $focus) { (answer: PlanSurveyAnswers.Answer) in
                    answers[question.id] = answer
                    edited = true
                }
            }
            if let problem = status.problem, !status.isWorking {
                SharingProblemCard(problem)
            }
        }
    }

    private var nameCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Dein Name für Rückmeldungen")
                .font(.eyebrow)
                .foregroundStyle(Color.textSecondary)
            TextField("Dein Name", text: nameBinding, prompt: Text("z. B. Sam"))
                .font(.rowTitle)
                .textFieldStyle(.plain)
                .focused($focus, equals: "name")
                .submitLabel(.done)
                .frame(minHeight: 32)
            Text("Steht bei deinen Antworten. Leer: „Jemand“.")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    /// Typing marks the form as changed (not the name filled in on opening).
    private var nameBinding: Binding<String> {
        Binding<String>(get: { myName }, set: { (value: String) in
            myName = value
            edited = true
        })
    }

    private var hasAnswers: Bool {
        answers.values.contains { (answer: PlanSurveyAnswers.Answer) -> Bool in !answer.isEmpty }
    }

    private func sendBar(_ share: IncomingShare) -> some View {
        VStack(spacing: Space.s) {
            // A failed „Senden“ shows right above the button – the card at the end may be out of sight.
            if let problem = sendProblem, !sending {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Label(problem.title, systemImage: "exclamationmark.icloud.fill")
                        .font(.rowDetail.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(problem.hint)
                        .font(.rowMeta)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Color.statusOrange)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            if !hasAnswers {
                Text("Beantworte mindestens eine Frage.")
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
            }
            Button {
                send(share)
            } label: {
                HStack(spacing: Space.s) {
                    if sending { ProgressView().controlSize(.small) }
                    Text(sending ? "Wird gesendet …" : "Senden")
                }
                .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
            .disabled(!hasAnswers || sending)
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    // MARK: Actions

    /// The answers already sent (to change them), the demo's sample answers, or nothing.
    private func prepare(share: IncomingShare?, survey: SharedSurvey?) {
        guard !prepared, let share else { return }
        myName = share.myName
        if let sent = app.sharing.sentFeedback(share, week: week) {
            var restored: [String: PlanSurveyAnswers.Answer] = [:]
            for (id, answer) in sent.answers { restored[id] = answer.planAnswer }
            answers = restored
        } else if app.launch.isDemo, app.launch.screen == "share-feedback", let survey {
            answers = ShareFeedbackSamples.answers(survey)
        }
        prepared = true
    }

    private func send(_ share: IncomingShare) {
        focus = nil
        let sharing: ShareService = app.sharing
        let name: String = ShareInvite.cleanName(myName)
        if name != share.myName {
            sharing.setMyName(share, name: name)
        }
        let signed: IncomingShare = sharing.incomingShare(id: share.id) ?? share
        let given: [String: PlanSurveyAnswers.Answer] = answers.filter { !$0.value.isEmpty }
        let shownWeek: WeekKey = week
        let owner: String = sharing.ownerName(of: share)
        sending = true
        sendProblem = nil
        Task { @MainActor in
            let sent: Bool = await sharing.sendFeedback(signed, week: shownWeek, answers: given)
            sending = false
            if !sent {
                sendProblem = sharing.status(of: signed).problem
                    ?? ShareProblem(title: "Nicht gesendet", hint: "Versuch es gleich noch einmal.")
            }
            if sent {
                edited = false
                app.toasts.show("Rückmeldung an \(owner) gesendet", symbol: "paperplane.fill")
                dismiss()
            }
        }
    }
}

/// `-DemoScreen share-feedback`: made-up answers for each kind of question.
enum ShareFeedbackSamples {
    static func answers(_ survey: SharedSurvey) -> [String: PlanSurveyAnswers.Answer] {
        let texts: [String] = ["Die Woche hat ruhig gewirkt, du warst oft draußen.",
                               "Gern wieder so viel Zeit für das gemeinsame Abendessen.",
                               "Mehr Pausen am Nachmittag."]
        var result: [String: PlanSurveyAnswers.Answer] = [:]
        for (index, question) in survey.questions.enumerated() {
            let text: String = texts[index % texts.count]
            let kind: PlanSurvey.QuestionKind = question.kind
            var answer = PlanSurveyAnswers.Answer()
            if kind.hasScore { answer.score = 8 - index % 2 }
            if kind.hasYesNo { answer.yes = index % 2 == 0 }
            if kind == .text || kind.hasReason { answer.text = text }
            result[question.id] = answer
        }
        return result
    }
}
