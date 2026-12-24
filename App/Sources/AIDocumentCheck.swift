// Kv12 (A3): "Ziele prüfen lassen" – Claude checks a document against Thalia's goals and plan.
#if os(iOS) || os(macOS)
import SwiftUI
import Observation
import UniformTypeIdentifiers
import BinisoftKit
import ThaliaCore

// The sheet `AppSheet.aiCheck`: pick a file (PDF through `PlanBasisFile.read` with the plan basis's page picker, text,
// Markdown, CSV) or paste text → the recommendation card (`AIRecommendationCard`, task `.documentCheck`) → „Prüfen“
// (one structured answer, `ThaliaAIPrompts.checkSchema`) → the findings grouped by Fehler / Hinweise / Passt with
// their fixes, the open questions and – when Claude wrote correction rows – „Änderungen in der Vorschau öffnen“: the
// rows go through the existing import preview, diff and apply (`PlanHandoff` + `.importPlan(prompt: false)`), so
// nothing changes until the person confirms there. Sent: the document and Thalia's structure
// (`TrackerStore.aiStructureText`); the logs carry counts only. The demo answers with Core's canned result.

/// „Ziele prüfen lassen“ (the sheet `AppSheet.aiCheck`).
struct AIDocumentCheckView: View {
    /// `-DemoScreen ai-check`: the demo document, the canned recommendation and the canned result at once.
    @MainActor static var demoShowsResult = false

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    /// The text that is checked: a file's (read once) or the typed one.
    @State private var documentText: String
    /// The file's name, "" for typed text.
    @State private var fileName: String
    /// A PDF's pages that were taken (nil: not a PDF – the pages are estimated).
    @State private var pdfPages: Int?
    @State private var importsFile = false
    @State private var pendingPDF: PlanBasisPDF?
    @State private var fileProblem: String?
    /// Thalia's structure, built once when the sheet opens.
    @State private var structure: String?
    @State private var profile: AIPreflight.Profile?
    @State private var choice: AIModelAdvisor.Recommendation?
    @State private var run = AIDocumentCheckRun()
    @State private var didAppear = false
    /// Einstellungen → KI (Claude) on top of this sheet – the typed text stays.
    @State private var showsSettings = false

    /// - Parameters:
    ///   - text: a document to check right away (e.g. from the import), nil: pick or paste one.
    ///   - name: its file name.
    init(text: String? = nil, name: String? = nil) {
        let given: String = text ?? ""
        var shownName: String = ""
        if text != nil { shownName = name ?? AIDocumentCheckText.fileFallbackName }
        _documentText = State(initialValue: given)
        _fileName = State(initialValue: shownName)
    }

    /// The file types: PDF, text and Markdown (as the plan basis), CSV and any other text.
    static let types: [UTType] = PlanBasisFile.types + [.commaSeparatedText, .text]

    private var isFromFile: Bool { !fileName.isEmpty }

    private var hasDocument: Bool {
        !documentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The name the question gives the document.
    private var documentName: String {
        isFromFile ? fileName : AIDocumentCheckText.pastedName
    }

    /// Typed text that isn't checked yet, or a check that runs.
    private var isDirty: Bool {
        (!isFromFile && hasDocument && run.result == nil) || run.isRunning
    }

    /// What the pre-analysis depends on.
    private var input: AIDocumentCheckInput {
        AIDocumentCheckInput(text: documentText, name: documentName, pages: pdfPages, hasStructure: structure != nil)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .padding(Space.l)
                    .frame(maxWidth: 640, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .sheet(isPresented: $showsSettings) {
                settingsSheet
            }
            .thaliaCanvas()
            .background(Color.surfaceBackground)
            .navigationTitle(AIDocumentCheckText.title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    closeButton
                }
            }
        }
        .thaliaSheetFrame(width: 600, height: 820)
        .unsavedInput(isDirty, in: app)
        .fileImporter(isPresented: $importsFile, allowedContentTypes: Self.types) { result in
            load(result)
        }
        .sheet(isPresented: pdfSheetShown) {
            if let pdf = pendingPDF {
                PlanBasisPDFSheet(pdf: pdf) { first, last in
                    takePDF(pdf, first: first, last: last)
                }
            }
        }
        .onAppear(perform: appear)
        .onDisappear { run.stop() }
        // The pre-analysis follows the text a moment after the last keystroke.
        .task(id: input) { await analyze() }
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
        VStack(alignment: .leading, spacing: Space.l) {
            InfoNote(AIDocumentCheckText.intro, detail: AIDocumentCheckText.introDetail, symbol: ThaliaAI.settingsSymbol)
            documentCard
            if app.ai.readiness(choosing: choice?.modelID) != .ready {
                AISetupView(service: app.ai, model: choice?.modelID)
            }
            if hasDocument, app.ai.hasKey, let profile {
                AIRecommendationCard(task: .documentCheck, profile: profile, choice: $choice)
            }
            if hasDocument {
                runArea
            }
            if let result = run.result {
                AIDocumentCheckResultView(result: result, openPreview: openPreview)
            }
        }
    }

    /// The AI settings over the check (a route to Einstellungen would leave typed text behind or be refused).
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

    // MARK: The document

    private var documentCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Dokument")
                .font(.cardTitle)
                .accessibilityAddTraits(.isHeader)
            if isFromFile {
                fileSummary
            } else {
                textField
            }
            documentButtons
            if let fileProblem {
                Label(fileProblem, systemImage: "exclamationmark.triangle")
                    .font(.rowDetail)
                    .foregroundStyle(Color.statusOrange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private var fileSummary: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label(fileName, systemImage: fileSymbol)
                .font(.rowTitle.weight(.medium))
                .lineLimit(2)
            Text(sizeLine)
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
            Text(PlanBasisPDFSheet.preview(documentText))
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .lineLimit(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.m)
                .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
                .accessibilityLabel("Anfang des Dokuments")
                .accessibilityValue(PlanBasisPDFSheet.preview(documentText))
        }
    }

    private var fileSymbol: String {
        pdfPages == nil ? "doc.text" : "doc.richtext"
    }

    /// "4.200 Zeichen · 2 Seiten"
    private var sizeLine: String {
        let characters: String = Format.number(Double(documentText.count), decimals: 0) + " Zeichen"
        let pages: Int = pdfPages ?? AIPreflight.pages(characters: documentText.count)
        return characters + " · " + Format.count(pages, "Seite", "Seiten")
    }

    private var textField: some View {
        TextEditor(text: $documentText)
            .font(.rowDetail)
            .scrollContentBackground(.hidden)
            .frame(minHeight: 160, maxHeight: 320)
            .padding(Space.s)
            .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
            .overlay(alignment: .topLeading) {
                if documentText.isEmpty {
                    Text(AIDocumentCheckText.placeholder)
                        .font(.rowDetail)
                        .foregroundStyle(Color.textSecondary)
                        .padding(Space.m)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel("Text zum Prüfen")
            .disabled(run.isRunning)
    }

    private var documentButtons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s) {
                fileButton
                pasteButton
                removeButton
            }
            VStack(alignment: .leading, spacing: Space.s) {
                fileButton
                pasteButton
                removeButton
            }
        }
        .disabled(run.isRunning)
    }

    private var fileButton: some View {
        Button {
            fileProblem = nil
            importsFile = true
        } label: {
            Label(fileButtonTitle, systemImage: "doc.badge.plus")
        }
        .thaliaSecondaryAction()
    }

    private var fileButtonTitle: String {
        isFromFile ? "Andere Datei …" : "Datei wählen …"
    }

    private var pasteButton: some View {
        PasteButton(payloadType: String.self) { strings in
            let pasted: String = strings.joined(separator: "\n")
            Task { @MainActor in
                takePasted(pasted)
            }
        }
        .labelStyle(.titleAndIcon)
    }

    @ViewBuilder
    private var removeButton: some View {
        if hasDocument {
            Button(role: .destructive) {
                removeDocument()
            } label: {
                Label("Entfernen", systemImage: "trash")
            }
            .buttonStyle(.borderless)
        }
    }

    // MARK: Running

    @ViewBuilder
    private var runArea: some View {
        if run.isRunning {
            AIDocumentCheckProgress(run: run, name: documentName)
        } else {
            VStack(alignment: .leading, spacing: Space.m) {
                runOutcome
                checkButton
                Text(AIDocumentCheckText.sentNote)
                    .font(.hint)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The last run's end, if it didn't bring a result.
    @ViewBuilder
    private var runOutcome: some View {
        if let error = run.error {
            // No „Noch einmal versuchen“ here: „Noch einmal prüfen“ below is the retry.
            AIErrorCard(error, openSettings: { showsSettings = true })
        } else if run.unreadable {
            AIDocumentCheckNote(text: AIDocumentCheckText.unreadable, symbol: "questionmark.bubble")
        } else if run.ending == .cutOff || run.ending == .toolLimit {
            AIDocumentCheckNote(text: AIDocumentCheckText.cutOff, symbol: "scissors")
        } else if run.ending == .cancelled {
            Label("Gestoppt – nichts wurde geändert.", systemImage: "stop.circle")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
        }
    }

    /// „Prüfen“ – the screen's primary action until a result offers its changes (or while the setup above shows: its
    /// button is the one primary then).
    @ViewBuilder
    private var checkButton: some View {
        if run.result?.hasChanges == true {
            Button(action: check) {
                Label("Noch einmal prüfen", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .thaliaSecondaryAction()
            .disabled(!canCheck)
        } else if app.ai.readiness(choosing: choice?.modelID) != .ready {
            Button(action: check) {
                Label(checkTitle, systemImage: "checklist")
                    .frame(maxWidth: .infinity)
            }
            .thaliaSecondaryAction()
            .controlSize(.large)
            .disabled(true)
        } else {
            Button(action: check) {
                Label(checkTitle, systemImage: "checklist")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
            .disabled(!canCheck)
        }
    }

    private var checkTitle: String {
        run.result == nil && run.ending == nil ? "Prüfen" : "Noch einmal prüfen"
    }

    private var canCheck: Bool {
        guard hasDocument, !run.isRunning, structure != nil else { return false }
        guard app.ai.readiness(choosing: choice?.modelID) == .ready else { return false }
        // No model fits: the card says so; the run would only fail.
        return choice != nil || app.ai.models.isEmpty
    }

    // MARK: Actions

    private func appear() {
        guard !didAppear else { return }
        didAppear = true
        if structure == nil { structure = app.store.aiStructureText(today: app.today) }
        if Self.demoShowsResult {
            Self.demoShowsResult = false
            documentText = ThaliaAIDemo.documentText
            fileName = ThaliaAIDemo.documentName
            pdfPages = nil
            choice = ThaliaAIDemo.recommendation(task: .documentCheck)
            run.show(ThaliaAIDemo.checkResult)
        }
    }

    /// The question and the pre-analysis for the current text (typing waits a moment).
    private func analyze() async {
        guard hasDocument, let structure else {
            profile = nil
            return
        }
        if profile != nil {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
        }
        let question: String = ThaliaAIPrompts.checkQuestion(structure: structure, document: documentText, documentName: documentName)
        profile = app.store.aiCheckProfile(question: question, document: documentText, pages: pdfPages)
    }

    private func check() {
        guard canCheck, let structure else { return }
        let question: String = ThaliaAIPrompts.checkQuestion(structure: structure, document: documentText, documentName: documentName)
        let conversation: AIConversation
        do {
            conversation = try app.ai.makeConversation(task: .documentCheck, model: choice?.modelID, effort: choice?.effort,
                                                       demoAnswer: ThaliaAIDemo.checkJSON)
        } catch let error as AIError {
            run.fail(error)
            return
        } catch {
            run.fail(.transport(detail: String(describing: type(of: error))))
            return
        }
        AppLog.info("AI check started (\(question.count) characters, \(pdfPages ?? 0) PDF pages)", category: "ai")
        run.start(conversation, question: question, model: choice?.modelID ?? app.ai.selectedModelID, service: app.ai)
    }

    /// The correction rows into the import's preview, in place of this sheet (nothing is saved here).
    private func openPreview() {
        guard let text = run.result?.importText else { return }
        // The practice offers no import – nothing waits for a later one there.
        PlanHandoff.text = app.isSandbox ? nil : text
        app.sheet = .importPlan(prompt: false)
    }

    private func close() {
        run.stop()
        dismiss()
    }

    private func load(_ result: Result<URL, Error>) {
        switch PlanBasisFile.read(result) {
        case .failed(let message):
            fileProblem = message
        case .text(let name, let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                fileProblem = "\(name) ist leer."
                return
            }
            use(text, name: name, pages: nil)
        case .pdf(let pdf):
            if pdf.pages.count <= 1 {
                use(pdf.text(first: 1, last: 1), name: pdf.name, pages: 1)
            } else {
                pendingPDF = pdf
            }
        }
    }

    private func takePDF(_ pdf: PlanBasisPDF, first: Int, last: Int) {
        pendingPDF = nil
        let text: String = pdf.text(first: first, last: last)
        guard !text.isEmpty else {
            fileProblem = PlanBasisFile.emptyPDF(pdf.name)
            return
        }
        use(text, name: pdf.name, pages: max(1, last - first + 1))
    }

    private func takePasted(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        use(text, name: "", pages: nil)
    }

    private func use(_ text: String, name: String, pages: Int?) {
        fileProblem = nil
        documentText = text
        fileName = name
        pdfPages = pages
        run.reset()
    }

    private func removeDocument() {
        documentText = ""
        fileName = ""
        pdfPages = nil
        fileProblem = nil
        profile = nil
        run.reset()
    }

    private var pdfSheetShown: Binding<Bool> {
        Binding(
            get: { pendingPDF != nil },
            set: { if !$0 { pendingPDF = nil } }
        )
    }
}

/// What the pre-analysis is computed from (`task(id:)`).
struct AIDocumentCheckInput: Equatable {
    let text: String
    let name: String
    let pages: Int?
    let hasStructure: Bool
}

/// The texts of the document check.
enum AIDocumentCheckText {
    static let title = "Ziele prüfen lassen"
    static let intro = "Claude vergleicht ein Dokument mit deinen Zielen und dem Plan dieser Woche."
    static let introDetail = "Claude vergleicht ein Dokument mit deinen Zielen und dem Plan dieser Woche. Ziele, Planbasis, eine CSV-Datei oder Notizen: Claude sucht Widersprüche, Lücken und Doppeltes und schlägt Korrekturen vor. Geändert wird nichts – Korrekturen öffnest du in der Vorschau des Imports und übernimmst sie erst dort."
    static let placeholder = "Text einfügen oder eine Datei wählen (PDF, Text, Markdown, CSV) …"
    static let pastedName = "Eingefügter Text"
    static let fileFallbackName = "Dokument"
    static let sentNote = "Gesendet werden das Dokument und deine Struktur in Thalia: Ziele, Kategorien, Messwerte, Ergebnisse und der Plan dieser Woche."
    static let unreadable = "Die Antwort von Claude ließ sich nicht lesen. Prüf noch einmal – meist klappt es beim zweiten Mal."
    static let cutOff = "Die Prüfung wurde zu lang und ist abgeschnitten. Wähl unter „Ändern“ ein Modell mit mehr Platz oder prüf einen kürzeren Teil des Dokuments."
}

// MARK: - The run

/// One check: the conversation, its progress and its result. Lives as long as the sheet (`@State`).
@MainActor
@Observable
final class AIDocumentCheckRun {
    private(set) var isRunning = false
    /// Claude thinks (a thinking summary arrives).
    private(set) var isThinking = false
    /// Characters of the answer so far (the JSON).
    private(set) var receivedCharacters = 0
    /// A request is sent again ("Anthropic ist gerade ausgelastet").
    private(set) var isRetrying = false
    private(set) var result: DocumentCheckResult?
    private(set) var error: AIError?
    private(set) var ending: AITurnEnding?
    /// The answer came but wasn't the expected JSON.
    private(set) var unreadable = false

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var conversation: AIConversation?
    /// The model the check sends to (for `AIService.handle`).
    @ObservationIgnored private var model: String?

    func start(_ conversation: AIConversation, question: String, model: String?, service: AIService) {
        stop()
        reset()
        self.conversation = conversation
        self.model = model
        isRunning = true
        let run: AIDocumentCheckRun = self
        task = Task { @MainActor in
            let reply: (text: String, result: AITurnResult) = await conversation.complete(
                question, context: [AIPromptContext.now()],
                onEvent: { event in
                    Task { @MainActor in run.apply(event) }
                }
            )
            run.finish(text: reply.text, result: reply.result, service: service)
        }
    }

    /// Stops a running check (what was answered so far is dropped).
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

    /// An error before anything was sent (no key, no consent, no model).
    func fail(_ error: AIError) {
        reset()
        self.error = error
    }

    /// The demo's canned result.
    func show(_ result: DocumentCheckResult) {
        reset()
        self.result = result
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

    private func finish(text: String, result turn: AITurnResult, service: AIService) {
        isRunning = false
        isThinking = false
        isRetrying = false
        task = nil
        conversation = nil
        ending = turn.ending
        switch turn.ending {
        case .completed:
            if let parsed = ThaliaAIPrompts.parseCheck(text) {
                result = parsed
                AppLog.info("AI check finished (\(parsed.findings.count) findings, \(parsed.questions.count) questions, \(parsed.hasChanges ? "with" : "without") changes)", category: "ai")
            } else {
                unreadable = true
                AppLog.warning("AI check answer not readable (\(text.count) characters)", category: "ai")
            }
        case .failed(let failure):
            error = failure
            service.handle(failure, model: model, task: .documentCheck)
            AppLog.warning("AI check failed: \(failure.logDescription)", category: "ai")
        default:
            error = turn.ending.error
        }
    }
}

/// While Claude checks: what happens, how much has arrived, „Stoppen“.
private struct AIDocumentCheckProgress: View {
    let run: AIDocumentCheckRun
    let name: String

    private var title: String {
        if run.isRetrying { return "Anthropic ist gerade ausgelastet – neuer Versuch …" }
        if run.isThinking { return "Claude denkt nach …" }
        if run.receivedCharacters > 0 { return "Claude schreibt die Prüfung …" }
        return "Claude liest „\(name)“ …"
    }

    private var amount: String? {
        guard run.receivedCharacters > 0 else { return nil }
        return Format.number(Double(run.receivedCharacters), decimals: 0) + " Zeichen"
    }

    var body: some View {
        HStack(spacing: Space.m) {
            ProgressView()
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title)
                    .font(.rowDetail.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                if let amount {
                    Text(amount)
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                        .thaliaNumber()
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.s)
            Button("Stoppen") { run.stop() }
                .thaliaSecondaryAction()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }
}

/// A calm note about the last run (an unreadable or cut-off answer).
private struct AIDocumentCheckNote: View {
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

// MARK: - The result

/// The check's result: the summary, the findings by severity with their fixes, the open questions and the changes.
struct AIDocumentCheckResultView: View {
    let result: DocumentCheckResult
    let openPreview: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            summaryCard
            if result.hasChanges {
                changesCard
            }
            ForEach(result.severities) { severity in
                AIFindingGroup(severity: severity, findings: result.findings(severity))
            }
            if !result.questions.isEmpty {
                questionsCard
            }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Ergebnis")
                .font(.cardTitle)
                .accessibilityAddTraits(.isHeader)
            if !result.summary.isEmpty {
                Text(result.summary)
                    .font(.rowTitle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(countLine)
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    /// "1 Fehler · 2 Hinweise · 1 passt"; "Keine Feststellungen".
    private var countLine: String {
        var parts: [String] = []
        let errors: Int = result.findings(.error).count
        let hints: Int = result.findings(.hint).count
        let fine: Int = result.findings(.ok).count
        if errors > 0 { parts.append("\(errors) Fehler") }
        if hints > 0 { parts.append(Format.count(hints, "Hinweis", "Hinweise")) }
        if fine > 0 { parts.append("\(fine) passt") }
        return parts.isEmpty ? "Keine Feststellungen" : parts.joined(separator: " · ")
    }

    /// The correction rows (without the header).
    private var rowCount: Int {
        let lines: [String] = (result.importText ?? "").components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return max(0, lines.count - 1)
    }

    private var changesCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Vorgeschlagene Änderungen")
                    .font(.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                Text("Claude hat \(Format.count(rowCount, "Zeile", "Zeilen")) zum Übernehmen geschrieben. In der Vorschau siehst du genau, was sich ändert – gespeichert wird erst, wenn du dort bestätigst.")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: openPreview) {
                Label("Änderungen in der Vorschau öffnen", systemImage: "square.and.arrow.down.on.square")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard(accent: Brand.accent)
    }

    private var questionsCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label("Offene Fragen", systemImage: "questionmark.circle")
                .font(.cardTitle)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(result.questions.enumerated()), id: \.offset) { _, question in
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text("•")
                        .foregroundStyle(Color.textSecondary)
                        .accessibilityHidden(true)
                    Text(question)
                        .font(.rowDetail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text("Kläre sie im Dokument oder in Thalia und prüf danach noch einmal.")
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }
}

/// The findings of one severity in a card: the head with the symbol and the count, then one row per finding.
private struct AIFindingGroup: View {
    let severity: DocumentCheckResult.Severity
    let findings: [DocumentCheckResult.Finding]

    private var tint: Color {
        switch severity {
        case .error: Color.statusRed
        case .hint: Color.statusOrange
        case .ok: Color.statusGreen
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                Image(systemName: severity.symbol)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(severity.title)
                    .font(.cardTitle)
                Spacer(minLength: Space.s)
                Text("\(findings.count)")
                    .font(.metricInline)
                    .foregroundStyle(Color.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(Array(findings.enumerated()), id: \.element.id) { index, finding in
                if index > 0 {
                    Divider()
                }
                AIFindingRow(finding: finding)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard(accent: tint)
    }
}

/// One finding: where, what, why and the fix.
private struct AIFindingRow: View {
    let finding: DocumentCheckResult.Finding

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if !finding.area.isEmpty {
                Text(finding.area)
                    .font(.eyebrow)
                    .foregroundStyle(Color.textSecondary)
            }
            Text(finding.title)
                .font(.rowTitle.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            if !finding.detail.isEmpty {
                Text(finding.detail)
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !finding.fix.isEmpty {
                Label(finding.fix, systemImage: "wrench.and.screwdriver")
                    .font(.rowDetail)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Korrektur: \(finding.fix)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Integration (for the integration agent – the two A3 files change nothing outside themselves)
//
// AppModel.swift
//   - `AppSheet`: `case aiCheck` (doc: "Kv12: „Ziele prüfen lassen“ – a document against the goals and plan");
//     id: `case .aiCheck: "ai-check"`.
//   - `applyLaunchOptions()`: `case "ai-check": AIDocumentCheckView.demoShowsResult = true; sheet = .aiCheck`
//     (ci.env SCREENSHOT_SCREENS; the demo service is ready, the result is canned – no network).
//   - optional route: `route("ai-check")` → `sheet = .aiCheck` (Mac menu, deep link).
// RootView.swift
//   - `SheetContent.content`: `case .aiCheck: AIDocumentCheckView()`;
//   - `isUnavailableInPractice`: add `.aiCheck` (the practice page would send the practice data to nobody, but the
//     hand-off into the import isn't available there either).
// Entry points
//   - GoalsView ⋯ menu: `Button("Ziele prüfen lassen …", systemImage: "checklist") { app.sheet = .aiCheck }`.
//   - ImportView, planning or paste section: `Button("Dokument mit Thalia prüfen", systemImage: "checklist") {
//     app.sheet = .aiCheck }` (the sheet replaces the import; the check hands its rows back through `PlanHandoff`).
//   - Mac menu Ablage (ThaliaCommands): „Ziele prüfen lassen …“ next to „Wochenplan importieren“.
// The recommendation card (AIRecommendation.swift) needs nothing: it reads `app.ai` from the environment.
#endif
