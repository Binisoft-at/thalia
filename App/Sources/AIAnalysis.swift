// Kv13: „Thalia-Analyse“ – Claude sums up the last weeks with three hints for the next one.
#if os(iOS) || os(macOS)
import SwiftUI
import Observation
import BinisoftKit
import ThaliaCore

// The card in Rückblick (`AIAnalysisSection`, a section of `ReviewContent`): the last analysis with its date, „Analyse
// erstellen“ / „Aktualisieren“; only with a key or a saved analysis (nobody without AI sees an empty card). After
// „Woche abschließen“ it runs on its own in the background when „Nach jedem Wochenabschluss automatisch“ is on (off by
// default) and a key, the consent and a model are there (`AIAnalysisModel.weekClosed`, `ThaliaAnalysis.shouldAutoRun`) –
// closing never waits for it; the closed week shows a short line (`AIAnalysisCloseRow`).
//
// Sent: the goal review (`PeriodReport.markdown` without „## Bitte“, Health measures only with the AI Health switch, no
// values another device shares) and the last closed week's report (`TrackerStore.aiAnalysisQuestion`); the logs carry
// counts only. Nothing is proposed or changed. The analysis is kept on this device only (`AIDeviceFile.analysis`). The
// demo answers with Core's canned analysis (`ThaliaAIDemo.analysisJSON`), `-DemoScreen ai-analysis` shows it at once.

/// The running and the last „Thalia-Analyse“ (`AppModel.analysis`).
@MainActor
@Observable
final class AIAnalysisModel {
    private(set) var result: ThaliaAnalysisResult?
    private(set) var isRunning = false
    /// Claude thinks (a thinking summary arrives).
    private(set) var isThinking = false
    /// Characters of the answer so far (the JSON).
    private(set) var receivedCharacters = 0
    /// A request is sent again („Anthropic ist gerade ausgelastet“).
    private(set) var isRetrying = false
    private(set) var error: AIError?
    /// A calm note about the last run (cut off, unreadable, stopped).
    private(set) var note: String?
    /// The running analysis started on its own after a week was closed.
    private(set) var isAutomatic = false

    /// The demo and the practice page: canned answers, nothing read or saved.
    @ObservationIgnored private let isDemo: Bool
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var conversation: AIConversation?
    /// The model the run sends to (for `AIService.handle`).
    @ObservationIgnored private var model: String?

    init(isDemo: Bool) {
        self.isDemo = isDemo
        guard !isDemo, let data = AIDeviceFile.read(AIDeviceFile.analysis) else { return }
        result = ThaliaAnalysisResult.decoded(from: data)
    }

    /// Starts an analysis with the task's model and depth (`AIService.choice(for:)`). By hand an error shows on the
    /// card; an automatic run that can't start stays quiet.
    func start(app: AppModel, automatic: Bool = false) {
        guard !isRunning else { return }
        let service: AIService = app.ai
        let run: (modelID: String?, effort: AIEffort) = service.choice(for: .analysis)
        let settings: AIConversationSettings
        do {
            settings = try service.settings(for: .analysis, model: run.modelID, effort: run.effort)
        } catch let failure as AIError {
            if !automatic { self.error = failure }
            return
        } catch {
            if !automatic { self.error = .transport(detail: String(describing: type(of: error))) }
            return
        }
        error = nil
        note = nil
        isThinking = false
        isRetrying = false
        receivedCharacters = 0
        isRunning = true
        isAutomatic = automatic
        model = run.modelID ?? service.selectedModelID
        let built: (question: String, week: WeekKey?) = app.store.aiAnalysisQuestion(today: app.today, includeHealth: ThaliaAI.includesHealth)
        let question: String = built.question
        let week: WeekKey? = built.week
        let current: AIConversation = service.makeConversation(settings: settings, demoAnswer: ThaliaAIDemo.analysisJSON)
        conversation = current
        AppLog.info("AI analysis started (\(question.count) characters, \(automatic ? "after closing a week" : "by hand"))", category: "ai")
        let analysis: AIAnalysisModel = self
        task = Task { @MainActor in
            let reply: (text: String, result: AITurnResult) = await current.complete(
                question, context: [AIPromptContext.now()],
                onEvent: { (event: AIEvent) in
                    Task { @MainActor in analysis.apply(event) }
                }
            )
            analysis.finish(text: reply.text, result: reply.result, week: week, service: service)
        }
    }

    /// Stops a running analysis (nothing of it is kept).
    func stop() {
        task?.cancel()
        if let conversation {
            Task { await conversation.cancel() }
        }
    }

    /// After „Woche abschließen“ (`AppModel.closeWeek`): the analysis in the background when the person switched it on
    /// and a key, the consent and a model are there – a moment later, so the closing finishes first.
    func weekClosed(app: AppModel) {
        let service: AIService = app.ai
        let run: (modelID: String?, effort: AIEffort) = service.choice(for: .analysis)
        let enabled: Bool = UserDefaults.standard.bool(forKey: ThaliaAnalysis.autoRunKey)
        guard ThaliaAnalysis.shouldAutoRun(enabled: enabled, hasKey: service.hasKey, hasConsent: service.hasConsent,
                                           hasModel: service.readiness(choosing: run.modelID) == .ready, isDemo: isDemo,
                                           isSandbox: app.isSandbox, isRunning: isRunning) else { return }
        Task { @MainActor [weak self, weak app] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, let app else { return }
            self.start(app: app, automatic: true)
        }
    }

    /// `-DemoScreen ai-analysis`: the canned analysis, in memory.
    func showDemo(week: WeekKey) {
        error = nil
        note = nil
        result = ThaliaAIDemo.analysisResult(now: Date(), week: week)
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

    private func finish(text: String, result turn: AITurnResult, week: WeekKey?, service: AIService) {
        isRunning = false
        isThinking = false
        isRetrying = false
        task = nil
        conversation = nil
        switch turn.ending {
        case .completed:
            if let parsed = ThaliaAnalysis.parse(text, week: week) {
                result = parsed
                save(parsed)
                AppLog.info("AI analysis finished (\(parsed.wins.count) wins, \(parsed.slips.count) slips, \(parsed.hints.count) hints)", category: "ai")
            } else {
                note = AIAnalysisText.unreadable
                AppLog.warning("AI analysis answer not readable (\(text.count) characters)", category: "ai")
            }
        case .cancelled:
            note = AIAnalysisText.stopped
        case .cutOff, .toolLimit:
            note = AIAnalysisText.cutOff
        case .failed(let failure):
            error = failure
            service.handle(failure, model: model, task: .analysis)
            AppLog.warning("AI analysis failed: \(failure.logDescription)", category: "ai")
        default:
            error = turn.ending.error
        }
        isAutomatic = false
    }

    private func save(_ result: ThaliaAnalysisResult) {
        guard !isDemo, let data = result.encoded else { return }
        AIDeviceFile.write(data, to: AIDeviceFile.analysis)
    }
}

/// The texts of the analysis.
enum AIAnalysisText {
    static let intro = "Claude wertet deine letzten Wochen aus: was gut lief, was gerutscht ist, und drei Hinweise für die nächste Woche."
    static let sentNote = "Gesendet werden dein Rückblick und der Bericht der letzten abgeschlossenen Woche. Geändert wird nichts."
    static let unreadable = "Die Antwort von Claude ließ sich nicht lesen. Versuch es noch einmal – meist klappt es beim zweiten Mal."
    static let cutOff = "Die Analyse wurde zu lang und ist abgeschnitten. Versuch es noch einmal oder wähl in den Einstellungen ein anderes Modell."
    static let stopped = "Gestoppt."
    static let setup = "Richte zuerst unter Einstellungen → \(ThaliaAI.settingsTitle) den Schlüssel, die Zustimmung und ein Modell ein."

    /// „Erstellt heute, 14:05 · bis KW51“
    static func created(_ result: ThaliaAnalysisResult, today: DayKey) -> String {
        let day: String = DayKey(date: result.createdAt).relativeLabel(today: today)
        let time: String = result.createdAt.formatted(date: .omitted, time: .shortened)
        var line: String = "Erstellt " + (day == "Heute" || day == "Gestern" ? day.lowercased() : "am " + day) + ", " + time
        if let week = result.week { line += " · bis \(week.label)" }
        return line
    }
}

// MARK: - Rückblick

/// Rückblick's section „Thalia-Analyse“.
struct AIAnalysisSection: View {
    @Environment(AppModel.self) private var app

    private var analysis: AIAnalysisModel { app.analysis }

    private var isShown: Bool {
        !app.isSandbox && (app.ai.hasKey || analysis.result != nil || analysis.isRunning)
    }

    var body: some View {
        if isShown {
            Section {
                AIAnalysisContent(analysis: analysis)
            } header: {
                SectionHeader(ThaliaAITask.analysis.title)
            }
        }
    }
}

/// The section's rows: progress, the last run's problem, the analysis and the button.
private struct AIAnalysisContent: View {
    @Environment(AppModel.self) private var app
    let analysis: AIAnalysisModel

    private var isReady: Bool {
        app.ai.readiness(choosing: app.ai.choice(for: .analysis).modelID) == .ready
    }

    /// „Noch einmal versuchen“ on the error card – once the setup is complete.
    private var retry: (() -> Void)? {
        guard isReady else { return nil }
        let analysis: AIAnalysisModel = analysis
        let app: AppModel = app
        return { analysis.start(app: app) }
    }

    var body: some View {
        if analysis.isRunning {
            progressRow
        } else {
            if let error = analysis.error {
                AIErrorCard(error, retry: retry, openSettings: { app.openAISettings() })
            } else if let note = analysis.note {
                Label(note, systemImage: "pause.circle")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let result = analysis.result {
                AIAnalysisResultRows(result: result)
            } else {
                InfoNote(AIAnalysisText.intro, detail: AIAnalysisText.intro + " " + AIAnalysisText.sentNote, symbol: ThaliaAI.settingsSymbol)
            }
            actionRow
        }
    }

    private var progressRow: some View {
        HStack(spacing: Space.m) {
            ProgressView()
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(progressTitle)
                    .font(.rowDetail.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                if analysis.receivedCharacters > 0 {
                    Text(Format.number(Double(analysis.receivedCharacters), decimals: 0) + " Zeichen")
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                        .thaliaNumber()
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.s)
            Button("Stoppen") { analysis.stop() }
                .thaliaSecondaryAction()
        }
    }

    private var progressTitle: String {
        if analysis.isRetrying { return "Anthropic ist gerade ausgelastet – neuer Versuch …" }
        if analysis.isThinking { return "Claude denkt nach …" }
        if analysis.receivedCharacters > 0 { return "Claude schreibt die Analyse …" }
        return analysis.isAutomatic ? "Claude wertet die abgeschlossene Woche aus …" : "Claude liest deinen Rückblick …"
    }

    @ViewBuilder
    private var actionRow: some View {
        if isReady {
            Button {
                analysis.start(app: app)
            } label: {
                Label(analysis.result == nil ? "Analyse erstellen" : "Aktualisieren",
                      systemImage: analysis.result == nil ? ThaliaAI.settingsSymbol : "arrow.clockwise")
            }
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(AIAnalysisText.setup)
                    .font(.hint)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    app.openAISettings()
                } label: {
                    Label("Einstellungen öffnen", systemImage: "gearshape")
                }
            }
        }
    }
}

/// An analysis: the summary, the three hints, then what went well, what slipped and the trends behind „Mehr“.
struct AIAnalysisResultRows: View {
    @Environment(AppModel.self) private var app
    let result: ThaliaAnalysisResult
    @State private var showsMore = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if !result.summary.isEmpty {
                Text(result.summary)
                    .font(.rowTitle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !result.hints.isEmpty {
                group(title: "Für die nächste Woche", lines: result.hints, symbol: "lightbulb", tint: Brand.accent)
            }
            if hasMore {
                DisclosureGroup(isExpanded: $showsMore) {
                    VStack(alignment: .leading, spacing: Space.m) {
                        if !result.wins.isEmpty {
                            group(title: "Gut gelaufen", lines: result.wins, symbol: "checkmark.circle", tint: Color.statusGreen)
                        }
                        if !result.slips.isEmpty {
                            group(title: "Gerutscht", lines: result.slips, symbol: "arrow.down.right.circle", tint: Color.statusOrange)
                        }
                        if !result.trends.isEmpty {
                            group(title: "Trends", lines: result.trends, symbol: "chart.line.uptrend.xyaxis", tint: Color.textSecondary)
                        }
                    }
                    .padding(.top, Space.s)
                } label: {
                    Text("Gut gelaufen, gerutscht, Trends")
                        .font(.rowDetail.weight(.medium))
                }
            }
            Text(AIAnalysisText.created(result, today: app.today))
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
        }
        .padding(.vertical, Space.xs)
    }

    private var hasMore: Bool {
        !result.wins.isEmpty || !result.slips.isEmpty || !result.trends.isEmpty
    }

    private func group(title: String, lines: [String], symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title)
                .font(.eyebrow)
                .foregroundStyle(Color.textSecondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Label {
                    Text(line)
                        .font(.rowDetail)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: symbol)
                        .foregroundStyle(tint)
                }
            }
        }
    }
}

// MARK: - Woche abschließen

/// The closed week's line: the analysis runs in the background, or its first hint once it is there – „Im Rückblick“.
/// Nothing without the automatic analysis.
struct AIAnalysisCloseRow: View {
    @Environment(AppModel.self) private var app
    let week: WeekKey
    @AppStorage(ThaliaAnalysis.autoRunKey) private var autoAnalysis = false

    private var analysis: AIAnalysisModel { app.analysis }

    var body: some View {
        if autoAnalysis, !app.isSandbox {
            if analysis.isRunning {
                HStack(spacing: Space.s) {
                    ProgressView()
                    Text("Die Thalia-Analyse läuft im Hintergrund – du findest sie gleich im Rückblick.")
                        .font(.rowDetail)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            } else if let result = analysis.result, result.week == week, let hint = result.hints.first {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Label(hint, systemImage: "lightbulb")
                        .font(.rowDetail)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Thalia-Analyse im Rückblick") {
                        app.route("review")
                    }
                    .font(.rowDetail)
                }
            }
        }
    }
}
#endif
