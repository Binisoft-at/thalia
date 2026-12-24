// Copy of BinisoftKit v1.2 AI (handbook main 80eda4e), app side – delete when Vendor/BinisoftKit is synced to v1.2
// Thalia changes (propose them for the kit): the demo mode (no network, no Keychain, a ready state with the two demo
// models), conversations for one task with its own model and depth (`makeConversation(task:…)`,
// `readiness(choosing:)`), the shared keychain group from Info.plist, German texts.
#if os(iOS) || os(macOS)
import Foundation
import Observation
import BinisoftKit
import ThaliaCore

/// Everything Thalia needs to use AI: the key (Keychain), the model list, the chosen model and depth, the consent and
/// the monthly token tally. `AppModel` owns one (`app.ai`) and reloads it when the app becomes active; Settings → KI
/// (Claude) (`ThaliaAISettingsPage`) and the AI screens read it.
///
/// - The key lives only in the Keychain (`AIKeychain`); this object knows only its hint.
/// - The chosen model is stored per app; the last choice made in any Binisoft app is the default for apps where nothing
///   was chosen yet (shared App Group defaults). Nothing is chosen automatically: until the owner picks one,
///   `readiness` is `.needsModel` (a task may still run with the model its recommendation picked,
///   `readiness(choosing:)`).
/// - Consent is stored on this device with `consentVersion`; raising the version asks again. Without it,
///   `makeConversation` refuses.
/// - Demo (`-Demo`, CI screenshots; also the tour's practice page): never the network, never the Keychain, nothing
///   saved. It reports a checked key (`sk-ant-…demo`), the two demo models (`ThaliaAIDemo.models`, "Modell A" chosen),
///   consent and some usage; every conversation answers from canned text (`AIDemoTransport`).
@MainActor
@Observable
final class AIService {
    /// What's missing before a task can start, in the order the owner fixes it.
    enum Readiness: Sendable, Equatable {
        case ready
        case needsKey
        case needsConsent
        case needsModel
    }

    /// The result of checking the key against the API.
    enum KeyStatus: Sendable, Equatable {
        /// Saved, not checked since launch.
        case unchecked
        case checking
        /// The API accepted it (the model list loaded).
        case valid
        case failed(AIError)
    }

    let appName: String
    /// Raise it when the app starts sending something new; consent is asked again.
    let consentVersion: Int
    /// The demo: no network, no Keychain, nothing saved (see the type's note).
    let isDemo: Bool

    private(set) var hasKey = false
    /// `sk-ant-…xyz4`, nil without a key.
    private(set) var keyHint: String?
    private(set) var keyStatus: KeyStatus = .unchecked
    /// Where the key is stored (after saving in this session).
    private(set) var keyLocation: AIKeychain.Location?
    /// Newest first, as the API lists them.
    private(set) var models: [AIModelInfo] = []
    private(set) var isLoadingModels = false
    private(set) var modelsError: AIError?
    private(set) var selectedModelID: String?
    private(set) var effort: AIEffort = .standard
    private(set) var consent: AIConsent?
    private(set) var usage = AIUsage()

    private let defaults: UserDefaults
    private let sharedDefaults: UserDefaults?
    private let sharedKeychainGroup: String?
    private let transport: any AITransport
    private let usageFile: SnapshotFile<AIUsage>?
    /// Models that reject server-side fallbacks (remembered on this device).
    let fallbackSupport: AIFallbackSupport
    /// Models the API refused in this session ("Modell nicht verfügbar"): left out of `models` until the next launch,
    /// so neither the advice nor Thalia's pick offers them again.
    @ObservationIgnored private var refusedModelIDs: Set<String> = []

    private enum Keys {
        static let model = "binisoft.ai.model"
        static let effort = "binisoft.ai.effort"
        static let consent = "binisoft.ai.consent"
        static let models = "binisoft.ai.models"
        static let noFallbacks = "binisoft.ai.noFallbacks"
        /// In the shared App Group defaults: the model chosen last in any Binisoft app.
        static let sharedModel = "binisoft.ai.sharedModel"
    }

    /// - Parameters:
    ///   - appName: used for the usage file folder and texts ("KI in Thalia nutzen?").
    ///   - consentVersion: the version of what the app sends (`ThaliaAI.consentVersion`).
    ///   - isDemo: `-Demo` and the tour's practice page – no network, no Keychain, nothing saved.
    init(appName: String = ThaliaAI.appName, consentVersion: Int = ThaliaAI.consentVersion, isDemo: Bool = false,
         defaults: UserDefaults = .standard, sharedKeychainGroup: String? = AIKeychain.sharedGroup,
         sharedAppGroup: String? = AppIdentifiers.main.sharedAppGroup, transport: (any AITransport)? = nil) {
        self.appName = appName
        self.consentVersion = consentVersion
        self.isDemo = isDemo
        self.defaults = defaults
        self.sharedKeychainGroup = isDemo ? nil : sharedKeychainGroup
        sharedDefaults = isDemo ? nil : sharedAppGroup.flatMap { UserDefaults(suiteName: $0) }
        if isDemo {
            self.transport = transport ?? AIDemoTransport()
            usageFile = nil
            fallbackSupport = AIFallbackSupport()
        } else {
            self.transport = transport ?? AIHTTPTransport()
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            usageFile = support.map {
                SnapshotFile<AIUsage>(folder: $0.appendingPathComponent(appName, isDirectory: true), name: "ai-usage.json")
            }
            let rejected = Set(defaults.stringArray(forKey: Keys.noFallbacks) ?? [])
            fallbackSupport = AIFallbackSupport(rejectedModels: rejected) { [defaults] models in
                defaults.set(models.sorted(), forKey: Keys.noFallbacks)
            }
        }
        if isDemo {
            loadDemo()
        } else {
            reload()
        }
    }

    // MARK: State

    var readiness: Readiness {
        readiness(choosing: nil)
    }

    /// The readiness of a task that runs with `model` (e.g. the recommended one): no chosen model is needed then.
    func readiness(choosing model: String?) -> Readiness {
        if !hasKey { return .needsKey }
        if !hasConsent { return .needsConsent }
        if (model ?? selectedModelID ?? "").isEmpty { return .needsModel }
        return .ready
    }

    var hasConsent: Bool { consent?.covers(version: consentVersion) == true }

    /// The consent saved in `defaults` covers `version`. Thread-safe: a running conversation asks before every request,
    /// so turning "Daten an Anthropic senden" off stops it at once.
    nonisolated static func storedConsent(in defaults: UserDefaults, covers version: Int) -> Bool {
        guard let data = defaults.data(forKey: Keys.consent),
              let consent = try? JSONDecoder().decode(AIConsent.self, from: data) else { return false }
        return consent.covers(version: version)
    }

    var selectedModel: AIModelInfo? {
        guard let selectedModelID else { return nil }
        return model(selectedModelID)
    }

    /// The model with this id from the list, nil when the list doesn't know it.
    func model(_ id: String) -> AIModelInfo? {
        models.first { $0.id == id }
    }

    /// The name to show for a model id (the id itself when the list doesn't know it).
    func displayName(for modelID: String) -> String {
        model(modelID)?.displayName ?? modelID
    }

    /// Reads everything again (call when the app becomes active: another Binisoft app may have added or removed the
    /// key). The demo keeps its state.
    func reload() {
        guard !isDemo else { return }
        let key = AIKeychain.read(sharedGroup: sharedKeychainGroup)
        let hadKey = hasKey
        hasKey = key != nil
        keyHint = key.map(AIKey.hint(for:))
        if hasKey != hadKey { keyStatus = .unchecked }
        if let data = defaults.data(forKey: Keys.models), let cached = try? JSONDecoder().decode([AIModelInfo].self, from: data) {
            models = cached
        }
        selectedModelID = defaults.string(forKey: Keys.model) ?? sharedDefaults?.string(forKey: Keys.sharedModel)
        effort = defaults.string(forKey: Keys.effort).flatMap(AIEffort.init(rawValue:)) ?? .standard
        consent = defaults.data(forKey: Keys.consent).flatMap { try? JSONDecoder().decode(AIConsent.self, from: $0) }
        usage = usageFile?.read() ?? AIUsage()
    }

    // MARK: Key

    /// Checks a pasted key with the API (the model list) and saves it in the Keychain.
    ///
    /// Returns `.valid` when the API accepted it. Offline (or while Anthropic is busy), the key is saved unchecked
    /// (`.unchecked`) and checked later. Throws `AIKeyFormatError` (not a key), `AIError` (the API refused it: wrong
    /// key, no permission …) or `AIKeychain.SaveError`. The demo checks only the format and keeps nothing.
    @discardableResult
    func saveKey(_ pasted: String) async throws -> KeyStatus {
        let key = AIKey.normalized(pasted)
        if let problem = AIKey.problem(with: key) { throw AIKeyFormatError(message: problem) }
        if isDemo {
            hasKey = true
            keyHint = AIKey.hint(for: key)
            keyLocation = .shared
            models = ThaliaAIDemo.models
            modelsError = nil
            keyStatus = .valid
            return keyStatus
        }
        let previous = keyStatus
        keyStatus = .checking
        var list: [AIModelInfo]?
        do {
            list = try await AIModelsAPI.fetchAll(transport: transport, apiKey: key)
        } catch let error as AIError where error == .offline || error.isTransient {
            AppLog.notice("AI key saved without a check (\(error.logDescription))", category: "ai")
        } catch let error as AIError {
            keyStatus = previous == .checking ? .unchecked : previous
            AppLog.warning("AI key check failed: \(error.logDescription)", category: "ai")
            throw error
        } catch {
            keyStatus = previous == .checking ? .unchecked : previous
            throw AIError.transport(detail: String(describing: type(of: error)))
        }
        do {
            keyLocation = try AIKeychain.save(key, sharedGroup: sharedKeychainGroup)
        } catch {
            keyStatus = previous == .checking ? .unchecked : previous
            throw error
        }
        hasKey = true
        keyHint = AIKey.hint(for: key)
        if let list {
            store(models: list)
            modelsError = nil
            keyStatus = .valid
        } else {
            keyStatus = .unchecked
        }
        return keyStatus
    }

    /// Checks the saved key again (and refreshes the model list).
    func validateKey() async {
        if isDemo {
            loadDemoModels()
            return
        }
        guard let key = AIKeychain.read(sharedGroup: sharedKeychainGroup) else {
            hasKey = false
            keyHint = nil
            keyStatus = .unchecked
            return
        }
        keyStatus = .checking
        do {
            store(models: try await AIModelsAPI.fetchAll(transport: transport, apiKey: key))
            keyStatus = .valid
            modelsError = nil
        } catch let error as AIError {
            keyStatus = .failed(error)
            modelsError = error
        } catch {
            keyStatus = .failed(.transport(detail: String(describing: type(of: error))))
        }
    }

    /// Loads the model list (needs a key). Keeps the cached list when it fails.
    func refreshModels() async {
        if isDemo {
            loadDemoModels()
            return
        }
        guard let key = AIKeychain.read(sharedGroup: sharedKeychainGroup) else { return }
        guard !isLoadingModels else { return }
        isLoadingModels = true
        defer { isLoadingModels = false }
        do {
            store(models: try await AIModelsAPI.fetchAll(transport: transport, apiKey: key))
            modelsError = nil
            keyStatus = .valid
        } catch let error as AIError {
            modelsError = error
            if error == .invalidKey { keyStatus = .failed(error) }
            AppLog.warning("AI model list: \(error.logDescription)", category: "ai")
        } catch {
            modelsError = .transport(detail: String(describing: type(of: error)))
        }
    }

    /// Removes the key from the Keychain – in every Binisoft app on every device. The demo only forgets its own.
    func removeKey() {
        if !isDemo { AIKeychain.delete() }
        hasKey = false
        keyHint = nil
        keyStatus = .unchecked
        keyLocation = nil
    }

    private func store(models fetched: [AIModelInfo]) {
        let list: [AIModelInfo] = fetched.filter { !refusedModelIDs.contains($0.id) }
        models = list
        guard !isDemo else { return }
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: Keys.models) }
        AppLog.info("AI: \(list.count) models available", category: "ai")
    }

    // MARK: Choices

    func selectModel(_ id: String?) {
        selectedModelID = id
        guard !isDemo else { return }
        defaults.set(id, forKey: Keys.model)
        if let id { sharedDefaults?.set(id, forKey: Keys.sharedModel) }
    }

    func setEffort(_ effort: AIEffort) {
        self.effort = effort
        guard !isDemo else { return }
        defaults.set(effort.rawValue, forKey: Keys.effort)
    }

    func giveConsent() {
        let consent = AIConsent(version: consentVersion)
        self.consent = consent
        guard !isDemo else { return }
        if let data = try? JSONEncoder().encode(consent) { defaults.set(data, forKey: Keys.consent) }
        AppLog.notice("AI: consent given (version \(consentVersion))", category: "ai")
    }

    func withdrawConsent() {
        consent = nil
        guard !isDemo else { return }
        defaults.removeObject(forKey: Keys.consent)
        AppLog.notice("AI: consent withdrawn", category: "ai")
    }

    /// Reacts to an error from a task: a rejected key is shown in Settings; a model the API refused (`model`, the one
    /// the failed request used – nil: the one chosen in Settings) is left out of the list for this session, its
    /// cached advice for `task` is dropped and the list reloaded. The choice in Settings is cleared only when it is
    /// that model – a refused recommendation leaves it alone.
    func handle(_ error: AIError, model: String? = nil, task: ThaliaAITask? = nil) {
        switch error {
        case .invalidKey:
            keyStatus = .failed(error)
        case .badModel:
            let failed: String? = model ?? selectedModelID
            let which: String = failed == selectedModelID ? "the chosen one" : "a recommended one"
            AppLog.notice("AI: a model was not available (\(which)) – left out for this session", category: "ai")
            if let failed {
                refusedModelIDs.insert(failed)
                models.removeAll { $0.id == failed }
            }
            if failed == nil || failed == selectedModelID {
                selectModel(nil)
                if !isDemo, let failed, sharedDefaults?.string(forKey: Keys.sharedModel) == failed {
                    sharedDefaults?.removeObject(forKey: Keys.sharedModel)
                }
            }
            if let task, !isDemo { defaults.removeObject(forKey: AIModelAdvisor.cacheKey(for: task)) }
            Task { await refreshModels() }
        default:
            break
        }
    }

    // MARK: Usage

    func record(_ tokens: AITokenCount, model: String) {
        usage.record(tokens, model: model)
        guard !isDemo else { return }
        do {
            try usageFile?.write(usage)
        } catch {
            AppLog.warning("AI usage couldn't be saved: \(error.localizedDescription)", category: "ai")
        }
    }

    // MARK: Conversations

    /// The settings a new conversation would use now (fitted to the chosen model).
    func conversationSettings(system: [String]) throws -> AIConversationSettings {
        try check(readiness)
        let settings = AIConversationSettings(model: selectedModelID ?? "", system: system, effort: effort)
        return settings.adapted(to: selectedModel)
    }

    /// The settings of one run of `task`: its system prompt and answer format, `model` and `effort` (nil: the ones
    /// chosen in Settings), fitted to what the model supports. Throws `.noKey`, `.noConsent` or `.noModel`.
    func settings(for task: ThaliaAITask, model: String? = nil, effort: AIEffort? = nil) throws -> AIConversationSettings {
        try check(readiness(choosing: model))
        let id: String = model ?? selectedModelID ?? ""
        return task.settings(model: id, effort: effort ?? self.effort, info: self.model(id))
    }

    /// A new conversation with the chosen model and depth. Throws `.noKey`, `.noConsent` or `.noModel` when something
    /// is missing (show `AISetupView` instead).
    ///
    /// - Parameters:
    ///   - system: byte-stable system prompt blocks (no dates – use `AIPromptContext.now()` in the user turn).
    ///   - toolbox: the app's tools; keep their order fixed.
    ///   - history: a saved transcript to continue.
    ///   - demoAnswer: what the demo answers (ignored outside the demo).
    func makeConversation(system: [String], toolbox: (any AIToolbox)? = nil, history: [AIMessage] = [],
                          demoAnswer: String? = nil) throws -> AIConversation {
        let chat: AIConversationSettings = try conversationSettings(system: system)
        return makeConversation(settings: chat, toolbox: toolbox, history: history, demoAnswer: demoAnswer)
    }

    /// A new conversation for one run of `task` (`settings(for:model:effort:)`): the week plan, the document check or
    /// the model advice, with the model and depth the recommendation card picked. The demo answers with `demoAnswer`
    /// (Core's canned text for the task) and never goes online.
    func makeConversation(task: ThaliaAITask, model: String? = nil, effort: AIEffort? = nil,
                          demoAnswer: String? = nil) throws -> AIConversation {
        let run: AIConversationSettings = try self.settings(for: task, model: model, effort: effort)
        return makeConversation(settings: run, demoAnswer: demoAnswer)
    }

    /// A conversation with exactly these settings. Call it only once `readiness(choosing:)` is `.ready` – the
    /// conversation still checks the consent before every request and fails without a key.
    func makeConversation(settings: AIConversationSettings, toolbox: (any AIToolbox)? = nil, history: [AIMessage] = [],
                          demoAnswer: String? = nil) -> AIConversation {
        let onUsage: @Sendable (String, AITokenCount) -> Void = { [weak self] model, tokens in
            Task { @MainActor in self?.record(tokens, model: model) }
        }
        if isDemo {
            let demo = AIDemoTransport(answer: demoAnswer ?? AIDemoTransport.defaultAnswer)
            return AIConversation(settings: settings, toolbox: toolbox, transport: demo, history: history,
                                  fallbackSupport: fallbackSupport, apiKey: { "demo" }, permission: { nil },
                                  onUsage: onUsage)
        }
        let group = sharedKeychainGroup
        let defaults = defaults
        let consentVersion = consentVersion
        return AIConversation(
            settings: settings,
            toolbox: toolbox,
            transport: transport,
            history: history,
            fallbackSupport: fallbackSupport,
            apiKey: { AIKeychain.read(sharedGroup: group) },
            permission: {
                AIService.storedConsent(in: defaults, covers: consentVersion) ? nil : AIError.noConsent
            },
            onUsage: onUsage
        )
    }

    /// The error for a readiness that isn't `.ready`.
    private func check(_ readiness: Readiness) throws {
        switch readiness {
        case .needsKey: throw AIError.noKey
        case .needsConsent: throw AIError.noConsent
        case .needsModel: throw AIError.noModel
        case .ready: break
        }
    }

    // MARK: Demo

    /// The demo's state: a checked key, the two demo models with the newer one chosen, the standard depth, consent and
    /// a little usage this month.
    private func loadDemo() {
        hasKey = true
        keyHint = AIKey.prefix + "…" + "demo"
        keyLocation = .shared
        loadDemoModels()
        selectedModelID = ThaliaAIDemo.newestModelID
        effort = .standard
        consent = AIConsent(version: consentVersion)
        usage = Self.demoUsage()
    }

    private func loadDemoModels() {
        models = ThaliaAIDemo.models
        modelsError = nil
        keyStatus = .valid
    }

    /// Made-up token counts for the demo's "Verbrauch" (two weeks planned, one document checked).
    static func demoUsage(now: Date = Date()) -> AIUsage {
        var usage = AIUsage()
        for _ in 0..<4 {
            usage.record(AITokenCount(input: 9_400, output: 5_200, cacheWrite: 3_100, cacheRead: 38_000),
                         model: ThaliaAIDemo.newestModelID, at: now)
        }
        usage.record(AITokenCount(input: 2_600, output: 900), model: ThaliaAIDemo.olderModelID, at: now)
        return usage
    }
}

/// A pasted text that can't be an API key (says why, in plain words).
struct AIKeyFormatError: Error, Sendable, Equatable {
    let message: String
}

// MARK: - Integration (for the integration agent – the files of this folder change nothing outside it)
//
// AppModel.swift
//   - a property next to `healthShare`:
//         /// Kv12: the AI features (key, model, consent, usage) – `ThaliaAISettingsPage`, the AI sheets.
//         let ai: AIService
//   - in `init`, before `guard !isSandbox else { return }`:
//         self.ai = AIService(appName: ThaliaAI.appName, consentVersion: ThaliaAI.consentVersion,
//                             isDemo: launch.isDemo || isSandbox)
//     (the practice page gets a demo service: no Keychain, no network).
//   - reload when the app becomes active (another Binisoft app may have added or removed the key), e.g. in the
//     `becameActive` observer of `startConnectedApps` or in RootView's `.onChange(of: scenePhase)` for `.active`:
//         app.ai.reload()
//   - `openSettings(page:)`: "ki" → iPhone/iPad `sheet = .settingsPage(.ai)`; Mac `MacSettingsTab.select(.ai)` (the
//     `MacSettingsTab(rawValue:)` lookup already covers it once the case exists). `app.openAISettings()` (ThaliaAI.swift)
//     routes there; the AI screens pass it to `AIErrorCard(openSettings:)`.
//   - `applyLaunchOptions()`: `case "settings-ai": sheet = .settingsPage(.ai)` (iPhone; ci.env SCREENSHOT_SCREENS).
//     The demo service is already ready (checked key, "Modell A", consent, usage) – no further hook needed.
//
// SettingsView.swift
//   - `SettingsPage`: `case ai` (outside the `#if os(iOS)` block); `SettingsPageView`: `case .ai: ThaliaAISettingsPage()`
//     (also in the `#else` branch, which today shows only BackupsPage).
//   - a row in `SettingsView.body`, e.g. its own section before „Hilfe“:
//         Section {
//             NavigationLink { ThaliaAISettingsPage() } label: {
//                 Label(ThaliaAI.settingsTitle, systemImage: ThaliaAI.settingsSymbol)
//             }
//         } header: { SectionHeader("Assistent") }
//
// MacSettings.swift
//   - `MacSettingsTab`: `case ai = "ki"`;
//   - a tab: `Tab(ThaliaAI.settingsTitle, systemImage: ThaliaAI.settingsSymbol, value: MacSettingsTab.ai) {
//         NavigationStack { ThaliaAISettingsPage() } }`.
//
// The AI screens (A2, A3)
//   - not ready (`app.ai.readiness(choosing: model) != .ready`): `AISetupView(service: app.ai)` in place;
//   - run: `let conversation = try app.ai.makeConversation(task: .weekPlan, model: id, effort: effort,
//         demoAnswer: ThaliaAIDemo.weekPlanAnswer(for: week))`, then `await conversation.complete(question,
//         context: [AIPromptContext.now()], onEvent: …)`; `.failed(error)` → `app.ai.handle(error)` and
//         `AIErrorCard(error, retry: …, openSettings: { app.openAISettings() })`;
//   - Health: `ThaliaAI.includesHealth` for `store.aiWeekQuestion(… includeHealth:)`.
#endif
