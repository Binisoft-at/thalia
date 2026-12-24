// Kv12 (A3): the recommendation card of an AI task – which model and which depth a run uses.
#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKit
import ThaliaCore

// The card shows the task's pre-analysis (`AIPreflight.Profile`, computed by the screen) and the model and depth the
// run will use:
// 1. the person's own choice for this task, if "Für diese Aufgabe merken" was on (UserDefaults, this device);
// 2. else Claude's advice from the last 14 days for this task and model list (`AIModelAdvisor.cachedRecommendation`);
// 3. else Thalia's own pick (`AIModelAdvisor.localPick`) at once, and – once the key and the consent are there –
//    Claude is asked (`AIModelAdvisor.adviceQuestion`, structured answer `adviceSchema`); its advice replaces the
//    local pick and is cached. A failed or unusable answer keeps the local pick.
// "Ändern" opens a model and a depth picker for this run. The choice goes to the screen through `choice`; the screen
// runs with `choice?.modelID` and `choice?.effort` (`app.ai.makeConversation(task:model:effort:demoAnswer:)`).
// The demo (`-Demo`) asks the demo transport (canned advice, no network) and saves nothing.

/// The recommendation card: "Empfohlen: Modell A · Gründlich", the reason, the task's reasons and "Ändern".
///
///     @State private var choice: AIModelAdvisor.Recommendation?
///     AIRecommendationCard(task: .documentCheck, profile: profile, choice: $choice)
///
/// Reads the AI service from the environment (`app.ai`). A choice the screen already holds (the step shown again, a
/// demo hook) is kept.
struct AIRecommendationCard: View {
    @Environment(AppModel.self) private var app

    let task: ThaliaAITask
    let profile: AIPreflight.Profile
    @Binding var choice: AIModelAdvisor.Recommendation?

    init(task: ThaliaAITask, profile: AIPreflight.Profile, choice: Binding<AIModelAdvisor.Recommendation?>) {
        self.task = task
        self.profile = profile
        _choice = choice
    }

    var body: some View {
        AIRecommendationPanel(service: app.ai, task: task, profile: profile, choice: $choice)
    }
}

// MARK: - Logic (no SwiftUI)

/// The texts of the card.
enum AIRecommendationText {
    /// The reason of a choice made with "Ändern" for this run.
    static let ownReason = "Deine Wahl für diesen Lauf."
    /// The reason of a choice remembered for the task.
    static let rememberedReason = "Deine Wahl für diese Aufgabe – gemerkt auf diesem Gerät."
    /// The line while Claude is asked.
    static let asking = "Claude sucht das passende Modell aus …"
    /// The line when the advice couldn't be had.
    static let adviceFailed = "Claude konnte gerade nicht gefragt werden – das ist Thalias eigene Wahl nach den Grenzen der Modelle."
    /// No model fits the task.
    static let nothingFits = "Für so viel Text reicht keines deiner Modelle. Kürze den Text oder teile ihn auf."
    /// No models yet.
    static let noModels = "Sobald dein Schlüssel eingerichtet ist, empfiehlt Thalia hier ein Modell und eine Tiefe."
    /// The chosen model is gone.
    static let modelGone = "Dieses Modell ist nicht mehr verfügbar – wähle ein anderes."
    /// The chosen model is too small.
    static let tooSmall = "Für diese Aufgabe hat das Modell zu wenig Platz – die Antwort kann abbrechen."
}

/// The card's decisions – pure functions over the model list, the profile and the stored data (and the one advice
/// request), so the view only shows them.
enum AIRecommendationLogic {
    typealias Recommendation = AIModelAdvisor.Recommendation

    /// UserDefaults key of the remembered choice of a task: "ai.choice.weekPlan".
    static func rememberKey(for task: ThaliaAITask) -> String { "ai.choice.\(task.rawValue)" }

    /// Whether a recommendation is the person's own choice (not Thalia's or Claude's).
    static func isOwn(_ recommendation: Recommendation) -> Bool {
        recommendation.source == .local
            && (recommendation.reason == AIRecommendationText.ownReason || recommendation.reason == AIRecommendationText.rememberedReason)
    }

    /// The position of an effort (low first).
    static func rank(_ effort: AIEffort) -> Int {
        AIEffort.allCases.firstIndex(of: effort) ?? 0
    }

    /// The person's own choice: `depth` as far as the model supports it.
    static func own(modelID: String, depth: AIPreflight.Depth, models: [AIModelInfo], remembered: Bool,
                    now: Date = Date()) -> Recommendation {
        let model: AIModelInfo? = models.first { $0.id == modelID }
        let effort: AIEffort = model.map { AIModelAdvisor.supportedEffort(depth.effort, for: $0) } ?? depth.effort
        let reason: String = remembered ? AIRecommendationText.rememberedReason : AIRecommendationText.ownReason
        return Recommendation(modelID: modelID, effort: effort, reason: reason, source: .local, createdAt: now)
    }

    /// The same choice, remembered or for this run only.
    static func marked(_ recommendation: Recommendation, remembered: Bool) -> Recommendation {
        var copy = recommendation
        copy.reason = remembered ? AIRecommendationText.rememberedReason : AIRecommendationText.ownReason
        copy.source = .local
        copy.alternativeModelID = nil
        copy.alternativeReason = nil
        return copy
    }

    /// The remembered choice of a task when its model is still listed (its depth fitted to the model).
    static func remembered(from data: Data?, models: [AIModelInfo]) -> Recommendation? {
        guard let data, let stored = try? JSONDecoder().decode(Recommendation.self, from: data),
              let model = stored.model(in: models) else { return nil }
        var choice: Recommendation = marked(stored, remembered: true)
        choice.effort = AIModelAdvisor.supportedEffort(stored.effort, for: model)
        return choice
    }

    /// The remembered choice as stored data.
    static func rememberData(_ recommendation: Recommendation) -> Data? {
        try? JSONEncoder().encode(marked(recommendation, remembered: true))
    }

    /// Claude's advice of the last 14 days for this task and model list, if its model still fits the task.
    static func cached(from data: Data?, task: ThaliaAITask, models: [AIModelInfo], profile: AIPreflight.Profile,
                       now: Date = Date()) -> Recommendation? {
        guard let cached = AIModelAdvisor.cachedRecommendation(from: data, models: models, now: now),
              let model = cached.model(in: models), AIModelAdvisor.fits(model, profile: profile) else { return nil }
        return floored(cached, model: model, task: task)
    }

    /// A week plan never runs below "Standard" (`AIPreflight`): a lower advice is raised as far as the model allows.
    static func floored(_ recommendation: Recommendation, model: AIModelInfo, task: ThaliaAITask) -> Recommendation {
        guard task == .weekPlan, rank(recommendation.effort) < rank(.high) else { return recommendation }
        var raised = recommendation
        let effort: AIEffort = AIModelAdvisor.supportedEffort(.high, for: model)
        if rank(effort) > rank(recommendation.effort) { raised.effort = effort }
        return raised
    }

    /// What the card starts with.
    struct Start: Equatable {
        /// Claude's advice or Thalia's pick – what "Zur Empfehlung zurück" goes back to.
        var advised: Recommendation?
        /// What the run uses.
        var choice: Recommendation?
        var isOwnChoice: Bool
        var remember: Bool
        /// No listed model fits the task.
        var nothingFits: Bool
        /// Ask Claude now (no fresh advice and nothing chosen yet), with Thalia's pick as the fallback.
        var asksAdvice: Bool
    }

    /// The card's start: the screen's choice stays (an own one, or an advice); else the remembered choice; else the
    /// cached advice; else Thalia's pick – and then Claude is asked when `canAsk` (key and consent).
    static func start(task: ThaliaAITask, models: [AIModelInfo], profile: AIPreflight.Profile, preferred: String?,
                      current: Recommendation?, advised: Recommendation?, cachedData: Data?, rememberedData: Data?,
                      canAsk: Bool, now: Date = Date()) -> Start {
        let local: Recommendation? = AIModelAdvisor.localPick(models: models, profile: profile, preferred: preferred, now: now)
        let cachedAdvice: Recommendation? = cached(from: cachedData, task: task, models: models, profile: profile, now: now)
        let fallback: Recommendation? = cachedAdvice ?? local
        let nothingFits: Bool = local == nil
        if let current, current.model(in: models) != nil {
            if isOwn(current) {
                return Start(advised: advised ?? fallback, choice: current, isOwnChoice: true,
                             remember: current.reason == AIRecommendationText.rememberedReason, nothingFits: nothingFits,
                             asksAdvice: false)
            }
            if current.source == .advice {
                return Start(advised: current, choice: current, isOwnChoice: false, remember: false, nothingFits: nothingFits,
                             asksAdvice: false)
            }
        }
        if let own = remembered(from: rememberedData, models: models) {
            return Start(advised: fallback, choice: own, isOwnChoice: true, remember: true, nothingFits: nothingFits,
                         asksAdvice: false)
        }
        let asks: Bool = cachedAdvice == nil && local != nil && canAsk
        return Start(advised: fallback, choice: fallback, isOwnChoice: false, remember: false, nothingFits: nothingFits,
                     asksAdvice: asks)
    }

    /// The task changed size: the advice stays while its model still fits, else Thalia's pick for the new size.
    static func refit(advised: Recommendation?, models: [AIModelInfo], profile: AIPreflight.Profile,
                      preferred: String?, now: Date = Date()) -> (advised: Recommendation?, nothingFits: Bool) {
        let local: Recommendation? = AIModelAdvisor.localPick(models: models, profile: profile, preferred: preferred, now: now)
        if let advised, advised.source == .advice, let model = advised.model(in: models),
           AIModelAdvisor.fits(model, profile: profile) {
            return (advised, local == nil)
        }
        return (local, local == nil)
    }

    /// The depths a model supports (all three when it doesn't say), with `current` always in the list.
    static func depthChoices(model: AIModelInfo?, current: AIPreflight.Depth) -> [AIPreflight.Depth] {
        guard let model else { return AIPreflight.Depth.allCases }
        let supported: [AIPreflight.Depth] = AIPreflight.Depth.allCases.filter { model.supports($0.effort) != false }
        var list: [AIPreflight.Depth] = supported.isEmpty ? AIPreflight.Depth.allCases : supported
        if !list.contains(current) { list.append(current) }
        return list
    }

    /// The advice from Claude's answer: only a completed answer with a listed model that fits the task.
    static func advice(from text: String, ending: AITurnEnding, task: ThaliaAITask, models: [AIModelInfo],
                       profile: AIPreflight.Profile, now: Date = Date()) -> Recommendation? {
        guard ending == .completed, let advice = AIModelAdvisor.parseAdvice(text, models: models, now: now),
              let model = advice.model(in: models), AIModelAdvisor.fits(model, profile: profile) else { return nil }
        return floored(advice, model: model, task: task)
    }

    /// The canned advice of the demo as the JSON `AIModelAdvisor.adviceSchema` asks for.
    static func demoAdviceJSON(for task: ThaliaAITask) -> String {
        let advice: Recommendation = ThaliaAIDemo.recommendation(task: task)
        let object: AIJSON = .object([
            .init("modelID", .string(advice.modelID)),
            .init("effort", .string(advice.effort.rawValue)),
            .init("reason", .string(advice.reason)),
            .init("alternativeModelID", .string(advice.alternativeModelID ?? "")),
            .init("alternativeReason", .string(advice.alternativeReason ?? "")),
        ])
        return object.jsonString
    }

    /// Asks Claude once which model and depth suit `task` (a small request with Thalia's pick for the advice task)
    /// and returns the usable advice, nil when there is none (an error, a refusal, an unusable answer, a stop). A
    /// rejected key or a refused model is passed to the service (Settings shows the key; the model leaves the list).
    @MainActor
    static func askAdvice(service: AIService, task: ThaliaAITask, models: [AIModelInfo], profile: AIPreflight.Profile,
                          fallback: Recommendation) async -> Recommendation? {
        let question: String = AIModelAdvisor.adviceQuestion(models: models, profile: profile, task: task)
        let system: Int = ThaliaAITask.modelAdvice.system.reduce(0) { $0 + $1.count }
        let adviceProfile: AIPreflight.Profile = AIPreflight.analyze(task: .modelAdvice, inputCharacters: question.count + system)
        let asker: Recommendation? = AIModelAdvisor.localPick(models: models, profile: adviceProfile, preferred: service.selectedModelID)
        let askerID: String = asker?.modelID ?? fallback.modelID
        let conversation: AIConversation
        do {
            conversation = try service.makeConversation(task: .modelAdvice, model: askerID,
                                                        effort: asker?.effort ?? .low, demoAnswer: demoAdviceJSON(for: task))
        } catch {
            return nil
        }
        let reply: (text: String, result: AITurnResult) = await conversation.complete(question)
        if case .failed(let error) = reply.result.ending, error == .invalidKey || error == .badModel {
            service.handle(error, model: askerID, task: task)
        }
        guard let advice = advice(from: reply.text, ending: reply.result.ending, task: task, models: models, profile: profile) else {
            AppLog.notice("AI advice not used (\(reply.text.count) characters)", category: "ai")
            return nil
        }
        AppLog.info("AI advice for \(task.rawValue) (\(models.count) models)", category: "ai")
        return advice
    }
}

// MARK: - View

/// The card for a given service (`AIRecommendationCard` passes `app.ai`).
struct AIRecommendationPanel: View {
    let service: AIService
    let task: ThaliaAITask
    let profile: AIPreflight.Profile
    @Binding var choice: AIModelAdvisor.Recommendation?
    private let defaults: UserDefaults

    /// Claude's advice or Thalia's pick – what "Zur Empfehlung zurück" goes back to.
    @State private var advised: AIModelAdvisor.Recommendation?
    @State private var isAsking = false
    @State private var adviceNote: String?
    @State private var isEditing = false
    @State private var remember = false
    @State private var isOwnChoice = false
    @State private var nothingFits = false

    init(service: AIService, task: ThaliaAITask, profile: AIPreflight.Profile,
         choice: Binding<AIModelAdvisor.Recommendation?>, defaults: UserDefaults = .standard) {
        self.service = service
        self.task = task
        self.profile = profile
        _choice = choice
        self.defaults = defaults
    }

    /// What the card shows: the run's choice, else the recommendation.
    private var shown: AIModelAdvisor.Recommendation? {
        choice ?? advised
    }

    /// Loads again when the models, the key or the consent change.
    private var loadKey: String {
        let list: String = AIModelAdvisor.modelListHash(service.models)
        return "\(task.rawValue)|\(list)|\(service.hasKey)|\(service.hasConsent)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            head
            content
            reasonsLine
            statusLine
            if isEditing, shown != nil {
                editor
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
        .accessibilityElement(children: .contain)
        .task(id: loadKey) { await load() }
        .onChange(of: profile) { refit() }
    }

    // MARK: Parts

    private var head: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Label("Modell und Tiefe", systemImage: ThaliaAI.settingsSymbol)
                .font(.eyebrow)
                .foregroundStyle(Brand.accent)
            Spacer(minLength: Space.s)
            if shown != nil {
                Button(isEditing ? "Fertig" : "Ändern") {
                    withMotion(Motion.page) { isEditing.toggle() }
                }
                .font(.rowDetail)
                .buttonStyle(.borderless)
                .tint(Brand.accent)
                .accessibilityHint("Modell und Tiefe für diesen Lauf wählen")
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let shown {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(headline(shown))
                    .font(.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(shown.reason)
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let alternative = alternativeLine(shown) {
                    Text(alternative)
                        .font(.hint)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let warning = fitWarning(shown) {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.hint)
                        .foregroundStyle(Color.statusOrange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if service.models.isEmpty {
            placeholder
        } else if nothingFits {
            Label(AIRecommendationText.nothingFits, systemImage: "exclamationmark.triangle")
                .font(.rowDetail)
                .foregroundStyle(Color.statusOrange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        if service.isLoadingModels {
            HStack(spacing: Space.s) {
                ProgressView()
                    .controlSize(.small)
                Text("Die Modelle werden geladen …")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(AIRecommendationText.noModels)
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The pre-analysis in one line: "Viele Kategorien und Regeln · etwa 16.000 Tokens".
    @ViewBuilder
    private var reasonsLine: some View {
        if !reasonsText.isEmpty {
            Label(reasonsText, systemImage: "gauge.with.dots.needle.50percent")
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Einschätzung: \(reasonsText)")
        }
    }

    private var reasonsText: String {
        var parts: [String] = profile.reasons
        if profile.estimatedInputTokens > 0 {
            parts.append("etwa \(Format.number(Double(profile.estimatedInputTokens), decimals: 0)) Tokens")
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var statusLine: some View {
        if isAsking {
            HStack(spacing: Space.s) {
                ProgressView()
                    .controlSize(.small)
                Text(AIRecommendationText.asking)
                    .font(.hint)
                    .foregroundStyle(Color.textSecondary)
            }
            .accessibilityElement(children: .combine)
        } else if let adviceNote {
            Text(adviceNote)
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if let shown {
            Text(sourceText(shown))
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Divider()
            HStack(spacing: Space.s) {
                Text("Modell")
                    .font(.rowDetail)
                Spacer(minLength: Space.s)
                Picker("Modell", selection: modelBinding) {
                    ForEach(service.models) { model in
                        Text(model.displayName).tag(model.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Picker("Tiefe", selection: depthBinding) {
                    ForEach(depthChoices) { depth in
                        Text(depth.title).tag(depth)
                    }
                }
                .pickerStyle(.segmented)
                Text(currentDepth.detail)
                    .font(.hint)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Für diese Aufgabe merken", isOn: rememberBinding)
                .font(.rowDetail)
            if isOwnChoice, advised != nil {
                Button("Zur Empfehlung zurück") { backToAdvice() }
                    .font(.rowDetail)
                    .buttonStyle(.borderless)
                    .tint(Brand.accent)
            }
        }
    }

    // MARK: Texts

    private func headline(_ recommendation: AIModelAdvisor.Recommendation) -> String {
        guard AIRecommendationLogic.isOwn(recommendation) else { return recommendation.headline(models: service.models) }
        return "Deine Wahl: \(service.displayName(for: recommendation.modelID)) · \(recommendation.effort.title)"
    }

    private func alternativeLine(_ recommendation: AIModelAdvisor.Recommendation) -> String? {
        guard !AIRecommendationLogic.isOwn(recommendation), let model = recommendation.alternative(in: service.models) else {
            return nil
        }
        let reason: String = recommendation.alternativeReason ?? ""
        return reason.isEmpty ? "Günstiger: \(model.displayName)" : "Günstiger: \(model.displayName) – \(reason)"
    }

    private func fitWarning(_ recommendation: AIModelAdvisor.Recommendation) -> String? {
        guard let model = recommendation.model(in: service.models) else {
            return service.models.isEmpty ? nil : AIRecommendationText.modelGone
        }
        return AIModelAdvisor.fits(model, profile: profile) ? nil : AIRecommendationText.tooSmall
    }

    private func sourceText(_ recommendation: AIModelAdvisor.Recommendation) -> String {
        if AIRecommendationLogic.isOwn(recommendation) { return "Von dir gewählt" }
        switch recommendation.source {
        case .advice: return "Von Claude empfohlen"
        case .local: return "Thalias Wahl nach den Grenzen der Modelle"
        }
    }

    // MARK: Pickers

    private var currentModelID: String {
        if let id = shown?.modelID { return id }
        return service.models.first?.id ?? ""
    }

    private var currentDepth: AIPreflight.Depth {
        shown?.depth ?? profile.depth
    }

    private var depthChoices: [AIPreflight.Depth] {
        AIRecommendationLogic.depthChoices(model: service.model(currentModelID), current: currentDepth)
    }

    private var modelBinding: Binding<String> {
        Binding(
            get: { currentModelID },
            set: { chooseOwn(modelID: $0, depth: currentDepth) }
        )
    }

    private var depthBinding: Binding<AIPreflight.Depth> {
        Binding(
            get: { currentDepth },
            set: { chooseOwn(modelID: currentModelID, depth: $0) }
        )
    }

    private var rememberBinding: Binding<Bool> {
        Binding(
            get: { remember },
            set: { setRemember($0) }
        )
    }

    // MARK: Choices

    /// A choice made with "Ändern": this run uses it (and later runs too when "merken" is on).
    private func chooseOwn(modelID: String, depth: AIPreflight.Depth) {
        guard !modelID.isEmpty else { return }
        let own: AIModelAdvisor.Recommendation = AIRecommendationLogic.own(modelID: modelID, depth: depth, models: service.models,
                                                                           remembered: remember)
        choice = own
        isOwnChoice = true
        if remember { store(own) }
    }

    private func setRemember(_ on: Bool) {
        remember = on
        if on {
            guard let current = shown else { return }
            let own: AIModelAdvisor.Recommendation = AIRecommendationLogic.marked(current, remembered: true)
            choice = own
            isOwnChoice = true
            store(own)
        } else {
            if !service.isDemo { defaults.removeObject(forKey: AIRecommendationLogic.rememberKey(for: task)) }
            if let current = choice, AIRecommendationLogic.isOwn(current) {
                choice = AIRecommendationLogic.marked(current, remembered: false)
            }
        }
    }

    private func backToAdvice() {
        setRemember(false)
        isOwnChoice = false
        choice = advised
    }

    /// Keeps the person's choice for the task on this device (not in the demo).
    private func store(_ recommendation: AIModelAdvisor.Recommendation) {
        guard !service.isDemo, let data = AIRecommendationLogic.rememberData(recommendation) else { return }
        defaults.set(data, forKey: AIRecommendationLogic.rememberKey(for: task))
    }

    // MARK: Loading

    private func load() async {
        let models: [AIModelInfo] = service.models
        guard !models.isEmpty else {
            // The list comes with the key; a new list changes `loadKey` and loads again.
            if service.hasKey, !service.isLoadingModels { await service.refreshModels() }
            return
        }
        // The demo reads and writes nothing.
        let cachedData: Data? = service.isDemo ? nil : defaults.data(forKey: AIModelAdvisor.cacheKey(for: task))
        let rememberedData: Data? = service.isDemo ? nil : defaults.data(forKey: AIRecommendationLogic.rememberKey(for: task))
        let local: AIModelAdvisor.Recommendation? = AIModelAdvisor.localPick(models: models, profile: profile,
                                                                              preferred: service.selectedModelID)
        let canAsk: Bool = local.map { service.readiness(choosing: $0.modelID) == .ready } ?? false
        let start: AIRecommendationLogic.Start = AIRecommendationLogic.start(
            task: task, models: models, profile: profile, preferred: service.selectedModelID, current: choice,
            advised: advised, cachedData: cachedData, rememberedData: rememberedData, canAsk: canAsk)
        advised = start.advised
        nothingFits = start.nothingFits
        isOwnChoice = start.isOwnChoice
        remember = start.remember
        if choice != start.choice { choice = start.choice }
        guard start.asksAdvice, let fallback = local else { return }

        isAsking = true
        adviceNote = nil
        let advice: AIModelAdvisor.Recommendation? = await AIRecommendationLogic.askAdvice(
            service: service, task: task, models: models, profile: profile, fallback: fallback)
        isAsking = false
        guard !Task.isCancelled else { return }
        guard let advice else {
            adviceNote = AIRecommendationText.adviceFailed
            return
        }
        if !service.isDemo, let data = AIModelAdvisor.cacheData(advice, models: models) {
            defaults.set(data, forKey: AIModelAdvisor.cacheKey(for: task))
        }
        withMotion(Motion.reveal) {
            advised = advice
            if !isOwnChoice { choice = advice }
        }
    }

    /// The task changed size (a longer document, more sections).
    private func refit() {
        let models: [AIModelInfo] = service.models
        guard !models.isEmpty else { return }
        let fitted: (advised: AIModelAdvisor.Recommendation?, nothingFits: Bool) = AIRecommendationLogic.refit(
            advised: advised, models: models, profile: profile, preferred: service.selectedModelID)
        advised = fitted.advised
        nothingFits = fitted.nothingFits
        if !isOwnChoice { choice = fitted.advised }
    }
}
#endif
