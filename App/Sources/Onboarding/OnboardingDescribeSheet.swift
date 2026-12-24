import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 2 (App 1, step 3): "In eigenen Worten beschreiben (mit Claude)" – goals, routines and the week in the
// person's own words go to Claude (wave 1's AI: own key, consent, the recommendation card), one JSON draft comes back
// (`ThaliaAIPrompts.onboardingSchema`, read by `parseOnboarding`). It is shown first; only "Entwurf übernehmen" puts its
// goals into the onboarding's draft, where every goal, category and tracker can still be changed. Nothing is created
// here. The text stays on this device (UserDefaults) until the set-up is done; the log carries counts only.

enum OnboardingDescribeText {
    static let title = "In eigenen Worten"
    static let buttonTitle = "In eigenen Worten beschreiben (mit Claude)"
    static let intro = "Beschreib, was dir dieses Jahr wichtig ist – Claude macht daraus Ziele, Kategorien und Punkte."
    static let introDetail = "Gesendet wird nur dieser Text (und das heutige Datum). Du siehst den Vorschlag zuerst und änderst ihn in den nächsten Schritten. Nichts wird angelegt, bevor du „Thalia einrichten“ tippst."
    static let prompt = "Zum Beispiel: Ich will fitter werden, dreimal pro Woche laufen und früher schlafen. Ich lerne Spanisch und will zwölf Bücher lesen. Abends will ich weniger am Handy sein."
    static let unreadable = "Die Antwort von Claude ließ sich nicht lesen. Versuch es noch einmal – meist klappt es beim zweiten Mal."
    static let cutOff = "Die Antwort wurde zu lang und ist abgeschnitten. Wähl unter „Ändern“ ein Modell mit mehr Platz oder kürz den Text."
}

// MARK: - The run

/// One run: the conversation, its progress and the draft it brought. Lives as long as the sheet (`@State`).
@MainActor
@Observable
final class OnboardingDescribeRun {
    private(set) var isRunning = false
    private(set) var isThinking = false
    private(set) var receivedCharacters = 0
    private(set) var isRetrying = false
    private(set) var result: OnboardingDraft?
    private(set) var error: AIError?
    private(set) var ending: AITurnEnding?
    /// The answer came but wasn't the expected JSON.
    private(set) var unreadable = false

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var conversation: AIConversation?
    @ObservationIgnored private var model: String?

    /// Sends `question`; the answer is read onto `base` (its name, planning choice and set-up step stay).
    func start(_ conversation: AIConversation, question: String, base: OnboardingDraft, today: DayKey, model: String?,
               service: AIService) {
        stop()
        reset()
        self.conversation = conversation
        self.model = model
        isRunning = true
        let run: OnboardingDescribeRun = self
        task = Task { @MainActor in
            let reply: (text: String, result: AITurnResult) = await conversation.complete(
                question, context: [AIPromptContext.now()],
                onEvent: { event in
                    Task { @MainActor in run.apply(event) }
                }
            )
            run.finish(text: reply.text, result: reply.result, base: base, today: today, service: service)
        }
    }

    func stop() {
        task?.cancel()
        if let conversation {
            Task { await conversation.cancel() }
        }
    }

    func reset() {
        isThinking = false
        isRetrying = false
        receivedCharacters = 0
        result = nil
        error = nil
        ending = nil
        unreadable = false
    }

    func fail(_ error: AIError) {
        reset()
        self.error = error
    }

    /// The demo's canned draft.
    func show(_ draft: OnboardingDraft) {
        reset()
        result = draft
        ending = .completed
    }

    private func apply(_ event: AIEvent) {
        guard isRunning else { return }
        switch event {
        case .thinkingDelta:
            isThinking = true
        case .textDelta(let text):
            isThinking = false
            isRetrying = false
            receivedCharacters += text.count
        case .retrying(_, _, let discardPartial):
            isRetrying = true
            if discardPartial { receivedCharacters = 0 }
        case .requestStarted:
            isThinking = false
        default:
            break
        }
    }

    private func finish(text: String, result turn: AITurnResult, base: OnboardingDraft, today: DayKey, service: AIService) {
        isRunning = false
        isThinking = false
        isRetrying = false
        task = nil
        conversation = nil
        ending = turn.ending
        switch turn.ending {
        case .completed:
            if let parsed = ThaliaAIPrompts.parseOnboarding(text, base: base, today: today), !parsed.liveGoals.isEmpty {
                result = parsed
                AppLog.info("AI onboarding draft (\(parsed.liveGoals.count) goals, \(parsed.chosenTrackerCount) trackers)", category: "ai")
            } else {
                unreadable = true
                AppLog.warning("AI onboarding answer not readable (\(text.count) characters)", category: "ai")
            }
        case .failed(let failure):
            error = failure
            service.handle(failure, model: model, task: .onboarding)
            AppLog.warning("AI onboarding failed: \(failure.logDescription)", category: "ai")
        default:
            error = turn.ending.error
        }
    }
}

// MARK: - The sheet

/// The text, the AI's set-up and recommendation, the run and its draft.
struct OnboardingDescribeSheet: View {
    let model: OnboardingModel
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var run = OnboardingDescribeRun()
    @State private var profile: AIPreflight.Profile?
    @State private var choice: AIModelAdvisor.Recommendation?
    @State private var showsSettings = false
    @State private var didAppear = false
    @FocusState private var editing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .padding(Space.l)
                    .frame(maxWidth: 640, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .thaliaCanvas()
            .background(Color.surfaceBackground)
            .navigationTitle(OnboardingDescribeText.title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { close() }
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .thaliaSheetFrame(width: 600, height: 780)
        .onAppear(perform: appear)
        .task(id: text) { await analyze() }
        .onChange(of: text) { _, typed in
            keep(typed)
        }
        .sheet(isPresented: $showsSettings) {
            settingsSheet
        }
        // While Claude writes, the sheet doesn't go by a swipe.
        .unsavedInput(run.isRunning, in: app)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            InfoNote(OnboardingDescribeText.intro, detail: OnboardingDescribeText.introDetail, symbol: ThaliaAI.settingsSymbol)
            editor
            if app.ai.readiness(choosing: choice?.modelID) != .ready {
                AISetupView(service: app.ai, model: choice?.modelID)
            }
            if hasText, app.ai.hasKey, let profile {
                AIRecommendationCard(task: .onboarding, profile: profile, choice: $choice)
            }
            if hasText {
                runArea
            }
            if let draft = run.result {
                OnboardingDescribeResult(draft: draft, replaces: model.draft.liveGoals.count) {
                    adopt(draft)
                }
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Deine Ziele in deinen Worten")
            TextField("Deine Ziele", text: $text, prompt: Text(OnboardingDescribeText.prompt), axis: .vertical)
                .font(.rowTitle)
                .lineLimit(6...14)
                .textFieldStyle(.plain)
                .padding(Space.m)
                .background(Color.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
                .focused($editing)
                .disabled(run.isRunning)
            Text(Format.count(text.count, "Zeichen", "Zeichen"))
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .monospacedDigit()
        }
    }

    // MARK: The run

    @ViewBuilder
    private var runArea: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if run.isRunning {
                progress
            } else {
                outcome
                runButton
            }
        }
    }

    private var progress: some View {
        HStack(spacing: Space.m) {
            ProgressView()
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(progressTitle)
                    .font(.rowTitle)
                if run.receivedCharacters > 0 {
                    Text(Format.number(Double(run.receivedCharacters), decimals: 0) + " Zeichen")
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: Space.s)
            Button(role: .cancel) {
                run.stop()
            } label: {
                Label("Stoppen", systemImage: "stop.fill")
            }
            .thaliaSecondaryAction()
        }
        .thaliaCard()
    }

    private var progressTitle: String {
        if run.isRetrying { return "Anthropic ist gerade ausgelastet – neuer Versuch …" }
        if run.isThinking { return "Claude denkt nach …" }
        if run.receivedCharacters > 0 { return "Claude schreibt den Entwurf …" }
        return "Claude liest deinen Text …"
    }

    @ViewBuilder
    private var outcome: some View {
        if let error = run.error {
            AIErrorCard(error, openSettings: { showsSettings = true })
        } else if run.unreadable {
            OnboardingNote(text: OnboardingDescribeText.unreadable, symbol: "questionmark.bubble")
        } else if run.ending == .cutOff || run.ending == .toolLimit {
            OnboardingNote(text: OnboardingDescribeText.cutOff, symbol: "scissors")
        } else if run.ending == .cancelled {
            Label("Gestoppt – nichts wurde geändert.", systemImage: "stop.circle")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
        }
    }

    /// "Entwurf erstellen" – the primary action until a draft is there (then "Entwurf übernehmen" is).
    @ViewBuilder
    private var runButton: some View {
        if run.result != nil || app.ai.readiness(choosing: choice?.modelID) != .ready {
            Button(action: start) {
                Label(runTitle, systemImage: "sparkles")
                    .frame(maxWidth: .infinity)
            }
            .thaliaSecondaryAction()
            .controlSize(.large)
            .disabled(!canRun)
        } else {
            Button(action: start) {
                Label(runTitle, systemImage: "sparkles")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
            .disabled(!canRun)
        }
    }

    private var runTitle: String {
        run.result == nil && run.ending == nil ? "Entwurf erstellen" : "Neuer Entwurf"
    }

    private var hasText: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canRun: Bool {
        guard hasText, !run.isRunning else { return false }
        guard app.ai.readiness(choosing: choice?.modelID) == .ready else { return false }
        return choice != nil || app.ai.models.isEmpty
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
        .thaliaLocalSheet(app)
    }

    // MARK: Actions

    private func appear() {
        guard !didAppear else { return }
        didAppear = true
        if model.isDemo {
            text = ThaliaAIDemo.onboardingText
            if model.demoShowsAIResult {
                model.demoShowsAIResult = false
                choice = ThaliaAIDemo.recommendation(task: .onboarding)
                run.show(ThaliaAIDemo.onboardingDraft(today: app.today))
            }
        } else {
            text = UserDefaults.standard.string(forKey: OnboardingStorage.descriptionKey) ?? ""
        }
    }

    /// The text stays on this device until the set-up is done (not in the demo).
    private func keep(_ typed: String) {
        guard didAppear, !model.isDemo else { return }
        UserDefaults.standard.set(typed, forKey: OnboardingStorage.descriptionKey)
    }

    private func question() -> String {
        ThaliaAIPrompts.onboardingQuestion(text: text, today: app.today)
    }

    /// The pre-analysis for the current text (typing waits a moment).
    private func analyze() async {
        guard hasText else {
            profile = nil
            return
        }
        if profile != nil {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
        }
        let system: Int = ThaliaAITask.onboarding.system.reduce(0) { $0 + $1.count }
        let asked: String = question()
        profile = AIPreflight.analyze(task: .onboarding, inputCharacters: asked.count + system, freeTextCharacters: text.count)
    }

    private func start() {
        guard canRun else { return }
        editing = false
        let asked: String = question()
        let conversation: AIConversation
        do {
            conversation = try app.ai.makeConversation(task: .onboarding, model: choice?.modelID, effort: choice?.effort,
                                                       demoAnswer: ThaliaAIDemo.onboardingJSON)
        } catch let error as AIError {
            run.fail(error)
            return
        } catch {
            run.fail(.transport(detail: String(describing: type(of: error))))
            return
        }
        AppLog.info("AI onboarding started (\(asked.count) characters)", category: "ai")
        run.start(conversation, question: asked, base: model.draft, today: app.today,
                  model: choice?.modelID ?? app.ai.selectedModelID, service: app.ai)
    }

    /// "Entwurf übernehmen": its goals into the onboarding (the person edits them in the next steps).
    private func adopt(_ draft: OnboardingDraft) {
        model.adopt(draft)
        run.stop()
        dismiss()
    }

    private func close() {
        run.stop()
        dismiss()
    }
}

// MARK: - The draft Claude wrote

/// The proposal: its goals with their categories and trackers, the rules – and "Entwurf übernehmen".
struct OnboardingDescribeResult: View {
    let draft: OnboardingDraft
    /// Goals chosen so far – they are replaced.
    let replaces: Int
    let adopt: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Label("Vorschlag von Claude", systemImage: ThaliaAI.settingsSymbol)
                .font(.cardTitle)
                .foregroundStyle(.primary)
            ForEach(draft.liveGoals) { goal in
                goalRow(goal)
            }
            if !draft.liveRules.isEmpty {
                Label(Format.count(draft.liveRules.count, "Wochenregel", "Wochenregeln"), systemImage: "list.bullet.rectangle")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
            }
            if replaces > 0 {
                Text("Ersetzt deine " + Format.count(replaces, "gewähltes Ziel", "gewählten Ziele") + ".")
                    .font(.rowMeta)
                    .foregroundStyle(Color.statusOrange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: adopt) {
                Label("Entwurf übernehmen", systemImage: "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard(accent: Brand.accent)
    }

    private func goalRow(_ goal: OnboardingDraft.Goal) -> some View {
        let categories: Int = goal.categories.count
        let trackers: Int = goal.chosenTrackers.count
        let detail: String = Format.count(categories, "Kategorie", "Kategorien") + " · " + Format.count(trackers, "Punkt", "Punkte")
        return HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: goal.symbol)
                .foregroundStyle(Brand.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(goal.title)
                    .font(.rowTitle)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A short note in a card with an orange edge (an answer that couldn't be read, a cut-off one).
struct OnboardingNote: View {
    let text: String
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.rowDetail)
            .foregroundStyle(Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .thaliaCard(accent: Color.statusOrange)
    }
}
