// Kv13: „Thalia fragen“ – a chat with Claude about the person's goals, weeks and scores.
#if os(iOS) || os(macOS)
import SwiftUI
import Observation
import BinisoftKit
import ThaliaCore

// The sheet `AppSheet.aiChat` (iPhone, iPad and Mac, like the planning and the check): the person types in German, Claude
// answers in German. A change request („Füg beim Ziel … einen Messwert hinzu“, „Setz Laufen auf 3× pro Woche“) comes back
// as plan CSV rows in the answer's csv field (`ThaliaChat.schema`, one structured answer per turn). The rows are read by
// the import preview first (`TrackerStore.backgroundPreview`); skipped rows or warnings get one automatic repair turn
// (`ThaliaChat.repairQuestion`). Then the answer shows a proposal card („Vorschlag · 3 Änderungen · Ansehen…“) that opens
// the existing import preview (`PlanHandoff` + `.importPlan(prompt: false)`): „Übernehmen“ there applies it with the
// usual Undo. Nothing changes without that.
//
// Sent: the person's messages and Thalia's state (`TrackerStore.aiChatContext`: the document check's structure, this and
// the last week's reports, the last weeks' scores) – the state with the first turn and again only when it changed;
// Apple Health values only with the AI Health switch, photos never. The logs carry counts only. The chat stays on this
// device (`AIDeviceFile.chat`: excluded from backups, never synced, never exported); „Neuer Chat“ deletes it. The demo
// answers with Core's canned chat and saves nothing; `-DemoScreen ai-chat` shows a question, its answer and a proposal.

/// „Thalia fragen“ (the sheet `AppSheet.aiChat`).
struct AIChatView: View {
    /// `-DemoScreen ai-chat`: the canned question, answer and proposal at once.
    @MainActor static var demoShowsChat = false
    static let bottomID = "chat-bottom"

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var chat = AIChatModel()
    @State private var didAppear = false
    /// Einstellungen → KI (Claude) on top of the chat – the typed text stays.
    @State private var showsSettings = false
    @State private var confirmsNewChat = false
    @FocusState private var inputFocused: Bool

    /// Typed text that isn't sent, or a turn that runs.
    private var isDirty: Bool {
        !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || chat.isRunning
    }

    private var runModel: String? {
        app.ai.choice(for: .chat).modelID
    }

    private var isReady: Bool {
        app.ai.readiness(choosing: runModel) == .ready
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    content
                        .padding(Space.l)
                        .frame(maxWidth: 680, alignment: .leading)
                        .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: chat.scrollTick) { _, _ in
                    withMotion(Motion.reveal) { proxy.scrollTo(AIChatView.bottomID, anchor: .bottom) }
                }
            }
            .safeAreaInset(edge: .bottom) {
                inputBar
            }
            .sheet(isPresented: $showsSettings) {
                settingsSheet
            }
            .thaliaCanvas()
            .background(Color.surfaceBackground)
            .navigationTitle(ThaliaAITask.chat.title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    closeButton
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        confirmsNewChat = true
                    } label: {
                        Label("Neuer Chat", systemImage: "square.and.pencil")
                    }
                    .help("Neuer Chat")
                    .disabled(chat.transcript.isEmpty || chat.isRunning)
                }
            }
            .confirmationDialog("Neuen Chat beginnen?", isPresented: $confirmsNewChat, titleVisibility: .visible) {
                Button("Chat löschen", role: .destructive) { chat.newChat() }
                Button("Abbrechen", role: .cancel) { }
            } message: {
                Text("Der bisherige Chat wird auf diesem Gerät gelöscht. Übernommene Änderungen bleiben.")
            }
        }
        .thaliaSheetFrame(width: 640, height: 820)
        .unsavedInput(isDirty, in: app)
        .onAppear(perform: appear)
        .onDisappear { chat.stop() }
    }

    @ViewBuilder
    private var closeButton: some View {
        if isDirty {
            SheetCancelButton(isDirty: true) { close() }
        } else {
            SheetCloseButton { close() }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if chat.transcript.entries.isEmpty {
                InfoNote(AIChatText.intro, detail: AIChatText.introDetail, symbol: ThaliaAI.settingsSymbol)
            }
            if !isReady {
                AISetupView(service: app.ai, model: runModel)
            }
            if chat.transcript.entries.isEmpty && !chat.isRunning {
                examples
            }
            ForEach(chat.transcript.entries) { entry in
                AIChatBubble(entry: entry, openProposal: openProposal)
            }
            if chat.isRunning {
                AIChatPending(chat: chat)
            }
            turnOutcome
            if chat.transcript.isLong && !chat.isRunning {
                longNote
            }
            Color.clear
                .frame(height: 1)
                .id(AIChatView.bottomID)
        }
    }

    /// The example questions: a tap puts one into the field.
    private var examples: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Zum Beispiel")
                .font(.eyebrow)
                .foregroundStyle(Color.textSecondary)
            ForEach(ThaliaChat.examples, id: \.self) { example in
                Button {
                    chat.draft = example
                    inputFocused = true
                } label: {
                    Label(example, systemImage: "text.bubble")
                        .font(.rowDetail)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.borderless)
                .tint(Brand.accent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    /// The last turn's end, if it didn't bring an answer.
    @ViewBuilder
    private var turnOutcome: some View {
        if let error = chat.error {
            let retry: (() -> Void)? = chat.canRetry ? { chat.retry(app: app) } : nil
            AIErrorCard(error, retry: retry, openSettings: { showsSettings = true }, newChat: { chat.newChat() })
        } else if let note = chat.note {
            Label(note, systemImage: "pause.circle")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var longNote: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label(AIChatText.long, systemImage: "text.badge.plus")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Neuer Chat") { confirmsNewChat = true }
                .thaliaSecondaryAction()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    // MARK: Input

    private var inputBar: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .bottom, spacing: Space.s) {
                TextField(AIChatText.placeholder, text: $chat.draft, axis: .vertical)
                    .lineLimit(1...6)
                    .font(.rowTitle)
                    .focused($inputFocused)
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, Space.s)
                    .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
                    .disabled(chat.isRunning)
                    .onSubmit(send)
                    .accessibilityLabel("Nachricht an Thalia")
                if chat.isRunning {
                    Button {
                        chat.stop()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.borderless)
                    .tint(Brand.accent)
                    .accessibilityLabel("Stoppen")
                    .help("Stoppen")
                } else {
                    Button(action: send) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.borderless)
                    .tint(Brand.accent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canSend)
                    .accessibilityLabel("Senden")
                    .help("Senden (⌘↩)")
                }
            }
            Text(modelLine)
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.s)
        .background(.bar)
    }

    /// „Modell A · Standard · nur auf diesem Gerät“
    private var modelLine: String {
        let run: (modelID: String?, effort: AIEffort) = app.ai.choice(for: .chat)
        var parts: [String] = []
        if let id = run.modelID { parts.append(app.ai.displayName(for: id)) }
        parts.append(AIPreflight.Depth(effort: run.effort).title)
        parts.append("Chat nur auf diesem Gerät")
        return parts.joined(separator: " · ")
    }

    private var canSend: Bool {
        chat.canSend && isReady
    }

    // MARK: Settings

    /// The AI settings over the chat (a route to Einstellungen would leave the typed text behind or be refused).
    private var settingsSheet: some View {
        NavigationStack {
            ThaliaAISettingsPage(showsChatLink: false)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fertig") { showsSettings = false }
                    }
                }
        }
        .thaliaSheetFrame(width: 540, height: 720)
    }

    // MARK: Actions

    private func appear() {
        guard !didAppear else { return }
        didAppear = true
        if Self.demoShowsChat {
            Self.demoShowsChat = false
            chat.showDemo(store: app.store)
            return
        }
        chat.load(isDemo: app.ai.isDemo || app.isSandbox)
        if chat.transcript.entries.isEmpty { inputFocused = true }
    }

    private func send() {
        guard canSend else { return }
        chat.send(app: app)
    }

    /// The proposal's rows into the import's preview, in place of this sheet (nothing is saved here). The chat stays
    /// on this device and opens again with „Thalia fragen…“.
    private func openProposal(_ proposal: ThaliaChatTranscript.Proposal) {
        chat.stop()
        // The practice offers no import – nothing waits for a later one there.
        PlanHandoff.text = app.isSandbox ? nil : proposal.csv
        AppLog.info("AI chat proposal opened in the preview (\(proposal.changeCount) changes)", category: "ai")
        app.sheet = .importPlan(prompt: false)
    }

    private func close() {
        chat.stop()
        dismiss()
    }
}

/// The texts of the chat.
enum AIChatText {
    static let intro = "Frag Thalia nach deinen Zielen und Wochen – oder lass dir eine Änderung vorschlagen."
    static let introDetail = "Frag Thalia nach deinen Zielen und Wochen – oder lass dir eine Änderung vorschlagen. Claude kennt deine Ziele, Kategorien, Messwerte, diese und die letzte Woche und deine letzten Wertungen. Geändert wird nichts: Vorschläge öffnest du in der Vorschau des Imports und übernimmst sie erst dort. Der Chat bleibt nur auf diesem Gerät."
    static let placeholder = "Frag Thalia …"
    static let unreadable = "Die Antwort von Claude ließ sich nicht lesen. Frag noch einmal – meist klappt es beim zweiten Mal."
    static let cutOff = "Die Antwort wurde zu lang und ist abgeschnitten. Frag nach einem kleineren Teil oder wähl in den Einstellungen ein Modell mit mehr Platz."
    static let stopped = "Gestoppt – nichts wurde geändert."
    static let noChanges = "Die vorgeschlagenen Änderungen stehen schon so in Thalia."
    static let repairFailed = "Die Korrektur hat nicht geklappt – die Vorschau zeigt, was noch offen ist."
    static let long = "Der Chat ist lang geworden. Ein neuer Chat antwortet schneller."
}

// MARK: - The run

/// The chat: its transcript (bubbles and API history), the running turn and the draft. Lives as long as the sheet
/// (`@State`); the transcript is read from and saved to this device (`AIDeviceFile.chat`) after every turn.
@MainActor
@Observable
final class AIChatModel {
    enum Phase: Equatable {
        case idle
        /// The request is on its way.
        case sending
        case thinking
        case writing
        /// The preview reads the proposal.
        case checking
        /// The one repair turn.
        case repairing
    }

    private(set) var transcript = ThaliaChatTranscript()
    private(set) var phase: Phase = .idle
    /// The answer's JSON so far.
    private(set) var streamed = ""
    private(set) var isRetrying = false
    private(set) var error: AIError?
    /// A calm note about the last turn (cut off, stopped).
    private(set) var note: String?
    /// Changes whenever the chat should scroll to its end.
    private(set) var scrollTick = 0
    var draft = ""

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var conversation: AIConversation?
    /// The demo and the practice page: nothing read or saved.
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var loaded = false
    /// The model the turn sends to (for `AIService.handle`).
    @ObservationIgnored private var runModel: String?
    /// The text of the last turn that sent nothing (for „Noch einmal versuchen“).
    @ObservationIgnored private var failedText: String?

    var isRunning: Bool { phase != .idle }

    var canSend: Bool {
        !isRunning && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The last turn sent nothing and its text is back in the field.
    var canRetry: Bool { failedText != nil && !isRunning }

    /// The streamed answer text (the JSON's `answer` so far).
    var streamedAnswer: String { ThaliaChat.streamingAnswer(streamed) }

    func load(isDemo: Bool) {
        guard !loaded else { return }
        loaded = true
        self.isDemo = isDemo
        guard !isDemo, let data = AIDeviceFile.read(AIDeviceFile.chat),
              let saved = ThaliaChatTranscript.decoded(from: data) else { return }
        transcript = saved
        scrollTick += 1
    }

    /// Sends the draft: the state block when it changed since the last turn, then the message.
    func send(app: AppModel) {
        let text: String = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isRunning else { return }
        let service: AIService = app.ai
        let run: (modelID: String?, effort: AIEffort) = service.choice(for: .chat)
        let settings: AIConversationSettings
        do {
            settings = try service.settings(for: .chat, model: run.modelID, effort: run.effort)
        } catch let failure as AIError {
            self.error = failure
            return
        } catch {
            self.error = .transport(detail: String(describing: type(of: error)))
            return
        }
        let store: TrackerStore = app.store
        let state: String = store.aiChatContext(today: app.today, includeHealth: ThaliaAI.includesHealth)
        let digest: String = ThaliaChat.digest(state)
        let sendsState: Bool = transcript.contextDigest != digest
        let message: String = ThaliaChat.message(text, context: sendsState ? state : nil)
        error = nil
        note = nil
        streamed = ""
        isRetrying = false
        failedText = nil
        draft = ""
        runModel = run.modelID ?? service.selectedModelID
        let entryID: Int = transcript.add(.person, text)
        scrollTick += 1
        phase = .sending
        let current: AIConversation = service.makeConversation(settings: settings, history: transcript.messages,
                                                               demoAnswer: ThaliaAIDemo.chatJSON)
        conversation = current
        AppLog.info("AI chat turn started (\(message.count) characters, state \(sendsState ? "sent" : "unchanged"))", category: "ai")
        let chat: AIChatModel = self
        let sentDigest: String? = sendsState ? digest : nil
        task = Task { @MainActor in
            await chat.run(current, message: message, entryID: entryID, text: text, digest: sentDigest, store: store, service: service)
        }
    }

    /// „Noch einmal versuchen“ after a turn that sent nothing: the same text again.
    func retry(app: AppModel) {
        guard let text = failedText, !isRunning else { return }
        draft = text
        send(app: app)
    }

    /// Stops a running turn (what was answered of it is dropped).
    func stop() {
        task?.cancel()
        if let conversation {
            Task { await conversation.cancel() }
        }
    }

    /// „Neuer Chat“: the transcript goes, on this device too.
    func newChat() {
        stop()
        transcript = ThaliaChatTranscript()
        phase = .idle
        streamed = ""
        error = nil
        note = nil
        failedText = nil
        if !isDemo { AIDeviceFile.remove(AIDeviceFile.chat) }
        AppLog.info("AI chat cleared", category: "ai")
    }

    /// `-DemoScreen ai-chat`: the canned question and answer with its proposal, read by the real preview – in memory.
    func showDemo(store: TrackerStore) {
        loaded = true
        isDemo = true
        let answer: ThaliaChatAnswer = ThaliaAIDemo.chatAnswer
        var demo = ThaliaChatTranscript()
        demo.add(.person, ThaliaAIDemo.chatQuestion)
        var proposal: ThaliaChatTranscript.Proposal?
        if let rows = answer.importText {
            let preview: ImportPreview = store.preview(rows)
            proposal = ThaliaChatTranscript.Proposal(csv: rows, summary: answer.changeSummary, changeCount: max(1, preview.changeCount),
                                                     headline: preview.headline)
        }
        demo.add(.thalia, answer.shownText, proposal: proposal)
        transcript = demo
        scrollTick += 1
    }

    // MARK: The turn

    private func run(_ current: AIConversation, message: String, entryID: Int, text: String, digest: String?,
                     store: TrackerStore, service: AIService) async {
        let first: (text: String, result: AITurnResult) = await drain(current.send(message, context: [AIPromptContext.now()]))
        guard first.result.ending == .completed else {
            await fail(first.result, partial: first.text, current: current, entryID: entryID, text: text, digest: digest,
                       service: service)
            return
        }
        var answer: ThaliaChatAnswer? = ThaliaChat.parseAnswer(first.text)
        var proposal: ThaliaChatTranscript.Proposal?
        var extra: String?
        if var rows = answer?.importText {
            phase = .checking
            var preview: ImportPreview = await store.backgroundPreview(rows)
            var problems: [String] = ThaliaChat.repairProblems(rows: rows, document: preview.document)
            if !problems.isEmpty {
                phase = .repairing
                streamed = ""
                AppLog.info("AI chat: one repair turn (\(problems.count) problems)", category: "ai")
                let second: (text: String, result: AITurnResult) = await drain(current.send(ThaliaChat.repairQuestion(problems: problems)))
                if second.result.ending == .completed, let fixed = ThaliaChat.parseAnswer(second.text), let fixedRows = fixed.importText {
                    rows = fixedRows
                    answer?.csv = fixed.csv
                    if !fixed.changeSummary.isEmpty { answer?.changeSummary = fixed.changeSummary }
                    phase = .checking
                    preview = await store.backgroundPreview(rows)
                    problems = ThaliaChat.repairProblems(rows: rows, document: preview.document)
                } else {
                    if let failure = second.result.ending.error { service.handle(failure, model: runModel, task: .chat) }
                    extra = AIChatText.repairFailed
                }
            }
            if preview.hasChanges {
                proposal = ThaliaChatTranscript.Proposal(csv: rows, summary: answer?.changeSummary ?? "",
                                                         changeCount: max(1, preview.changeCount), headline: preview.headline,
                                                         openProblems: problems)
            } else {
                extra = AIChatText.noChanges
            }
        }
        transcript.messages = await current.history
        if let digest { transcript.contextDigest = digest }
        var bubble: String = answer?.shownText ?? ""
        if bubble.isEmpty && proposal == nil { bubble = AIChatText.unreadable }
        if let extra { bubble += (bubble.isEmpty ? "" : "\n\n") + extra }
        transcript.add(.thalia, bubble, proposal: proposal)
        end()
        save()
        AppLog.info("AI chat turn finished (\(answer == nil ? "unreadable" : "read"), \(proposal?.changeCount ?? 0) proposed changes, \(proposal?.openProblems.count ?? 0) open points)", category: "ai")
    }

    /// A turn that ended without a whole answer: a message nothing answered goes back into the field; what a cut-off
    /// answer said stays as a bubble (without a proposal – its rows may be cut off); the error or a calm note.
    private func fail(_ result: AITurnResult, partial: String, current: AIConversation, entryID: Int, text: String,
                      digest: String?, service: AIService) async {
        if result.keptUserMessage {
            transcript.messages = await current.history
            if let digest { transcript.contextDigest = digest }
            let said: String = ThaliaChat.streamingAnswer(partial).trimmingCharacters(in: .whitespacesAndNewlines)
            if !said.isEmpty { transcript.add(.thalia, said) }
        } else {
            transcript.remove(id: entryID)
            if draft.isEmpty { draft = text }
            failedText = text
        }
        switch result.ending {
        case .cancelled:
            note = AIChatText.stopped
        case .cutOff, .toolLimit:
            note = AIChatText.cutOff
        case .failed(let failure):
            error = failure
            service.handle(failure, model: runModel, task: .chat)
            AppLog.warning("AI chat turn failed: \(failure.logDescription)", category: "ai")
        default:
            error = result.ending.error
        }
        end()
        if result.keptUserMessage { save() }
    }

    private func end() {
        phase = .idle
        streamed = ""
        isRetrying = false
        task = nil
        conversation = nil
        scrollTick += 1
    }

    private func save() {
        guard !isDemo, let data = transcript.encoded else { return }
        AIDeviceFile.write(data, to: AIDeviceFile.chat)
    }

    /// Runs a stream to its end: the assistant's text and the turn's result; the progress on the way.
    private func drain(_ stream: AsyncStream<AIEvent>) async -> (text: String, result: AITurnResult) {
        var text = ""
        var result = AITurnResult(ending: .cancelled, keptUserMessage: false)
        for await event in stream {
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
        case .thinkingDelta:
            if phase == .sending || phase == .writing { phase = .thinking }
        case .textDelta(let piece):
            isRetrying = false
            streamed += piece
            if phase == .sending || phase == .thinking { phase = .writing }
        case .retrying(_, _, let discardPartial):
            isRetrying = true
            if discardPartial { streamed = "" }
        default:
            break
        }
    }
}

// MARK: - Bubbles

/// One bubble: the person's on the right in the accent, Thalia's on the left as a card – with its proposal.
private struct AIChatBubble: View {
    let entry: ThaliaChatTranscript.Entry
    let openProposal: (ThaliaChatTranscript.Proposal) -> Void

    var body: some View {
        switch entry.role {
        case .person:
            HStack {
                Spacer(minLength: Space.xl)
                Text(entry.text)
                    .font(.rowTitle)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, Space.s)
                    .background(Brand.accent.opacity(0.14), in: .rect(cornerRadius: Radius.control, style: .continuous))
                    .accessibilityLabel("Du: \(entry.text)")
            }
        case .thalia:
            VStack(alignment: .leading, spacing: Space.m) {
                Text(entry.text)
                    .font(.rowTitle)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Thalia: \(entry.text)")
                if let proposal = entry.proposal {
                    AIChatProposalCard(proposal: proposal) { openProposal(proposal) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .thaliaCard()
        }
    }
}

/// „Vorschlag · 3 Änderungen“ with the summary, the preview's headline and „Ansehen…“ – the preview decides.
private struct AIChatProposalCard: View {
    let proposal: ThaliaChatTranscript.Proposal
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label(proposal.title, systemImage: "doc.badge.gearshape")
                .font(.cardTitle)
                .foregroundStyle(Brand.accent)
            if !proposal.summary.isEmpty {
                Text(proposal.summary)
                    .font(.rowDetail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !proposal.headline.isEmpty {
                Text(proposal.headline)
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !proposal.openProblems.isEmpty {
                Label(Format.count(proposal.openProblems.count, "offener Punkt", "offene Punkte") + " – die Vorschau zeigt sie",
                      systemImage: "exclamationmark.triangle")
                    .font(.rowMeta)
                    .foregroundStyle(Color.statusOrange)
            }
            Button(action: open) {
                Label("Ansehen…", systemImage: "eye")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction(size: .regular)
            Text("Geändert wird erst, wenn du in der Vorschau „Übernehmen“ tippst.")
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// While Claude answers: the streamed text, or what happens.
private struct AIChatPending: View {
    let chat: AIChatModel

    private var title: String {
        if chat.isRetrying { return "Anthropic ist gerade ausgelastet – neuer Versuch …" }
        switch chat.phase {
        case .sending: return "Thalia liest deine Frage …"
        case .thinking: return "Claude denkt nach …"
        case .writing: return "Claude schreibt …"
        case .checking: return "Thalia prüft den Vorschlag in der Vorschau …"
        case .repairing: return "Claude korrigiert den Vorschlag …"
        case .idle: return ""
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            let shown: String = chat.phase == .writing ? chat.streamedAnswer : ""
            if !shown.isEmpty {
                Text(shown)
                    .font(.rowTitle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Space.s) {
                ProgressView()
                Text(title)
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }
}
#endif
