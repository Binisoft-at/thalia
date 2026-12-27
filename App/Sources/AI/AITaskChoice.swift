// Kv13: Einstellungen → KI (Claude) – „Thalia fragen“ and „Thalia-Analyse“ with their own model and depth
// (`ThaliaAITaskChoice`, „Wie oben“ by default), the link into the chat and „Nach jedem Wochenabschluss automatisch“.
#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKit
import ThaliaCore

extension AIService {
    /// The model and effort a run of `task` uses: its own choice from Einstellungen while the model is listed, else the
    /// ones chosen above (`ThaliaAITaskChoice.resolved`).
    func choice(for task: ThaliaAITask, defaults: UserDefaults = .standard) -> (modelID: String?, effort: AIEffort) {
        let stored: ThaliaAITaskChoice = ThaliaAITaskChoice.decoded(from: defaults.data(forKey: ThaliaAITaskChoice.key(for: task)))
        return stored.resolved(selectedModelID: selectedModelID, effort: effort, models: models)
    }
}

extension AppModel {
    /// „Thalia fragen…“ (the ⋯ menus, the Mac's menu, Einstellungen): the chat as a sheet – through the route, so an
    /// open sheet with unsaved input stays.
    func openAIChat() {
        route("ai-chat")
    }
}

/// The two sections of Einstellungen → KI (Claude) for the chat and the analysis.
struct AIAssistantSettingsSections: View {
    @Environment(AppModel.self) private var app
    let service: AIService
    /// The link „Thalia fragen öffnen“ – not on the settings sheet the chat opens over itself.
    var showsChatLink = true
    @AppStorage(ThaliaAnalysis.autoRunKey) private var autoAnalysis = false

    /// The link opens the chat in place of the sheet that is open – only from Einstellungen itself (on the Mac its
    /// window), not from the AI settings another sheet shows on top of itself (the planning, the check, the setup).
    private var offersChatLink: Bool {
        guard showsChatLink, !app.isSandbox, app.onboarding == nil, app.tour == nil else { return false }
        guard let open = app.sheet?.id else { return true }
        return open == "settings" || open.hasPrefix("settings-")
    }

    var body: some View {
        Section {
            if offersChatLink {
                Button {
                    app.openAIChat()
                } label: {
                    Label("Thalia fragen öffnen", systemImage: "bubble.left.and.text.bubble.right")
                }
            }
            if service.hasKey, !service.models.isEmpty {
                AITaskChoiceRows(service: service, task: .chat)
            }
        } header: {
            SectionHeader(ThaliaAITask.chat.title)
        } footer: {
            Text("Frag nach deinen Zielen und Wochen oder lass dir Änderungen vorschlagen. Gesendet werden deine Nachrichten und dein Stand in Thalia; der Chat bleibt nur auf diesem Gerät.")
                .foregroundStyle(Color.textSecondary)
        }
        Section {
            VStack(alignment: .leading, spacing: Space.xs) {
                Toggle("Nach jedem Wochenabschluss automatisch", isOn: $autoAnalysis)
                Text("Erstellt die Analyse im Hintergrund, wenn du eine Woche abschließt – das Abschließen wartet nicht darauf.")
                    .font(.hint)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .contain)
            if service.hasKey, !service.models.isEmpty {
                AITaskChoiceRows(service: service, task: .analysis)
            }
        } header: {
            SectionHeader(ThaliaAITask.analysis.title)
        } footer: {
            Text("Eine kurze Auswertung der letzten Wochen mit drei Hinweisen, im Rückblick. Gesendet werden dein Rückblick und der Bericht der letzten abgeschlossenen Woche.")
                .foregroundStyle(Color.textSecondary)
        }
    }
}

/// „Modell“ and „Tiefe“ of one task: „Wie oben“ (the choice above) or its own.
struct AITaskChoiceRows: View {
    let service: AIService
    let task: ThaliaAITask
    @State private var choice = ThaliaAITaskChoice()
    @State private var didLoad = false

    private var key: String { ThaliaAITaskChoice.key(for: task) }

    /// „Wie oben (Modell A)“
    private var sameModelTitle: String {
        guard let id = service.selectedModelID else { return "Wie oben" }
        return "Wie oben (\(service.displayName(for: id)))"
    }

    /// „Wie oben (Standard)“
    private var sameDepthTitle: String {
        "Wie oben (\(AIPreflight.Depth(effort: service.effort).title))"
    }

    private var modelSelection: Binding<String> {
        Binding(
            get: { choice.modelID ?? "" },
            set: { value in
                choice.modelID = value.isEmpty ? nil : value
                save()
            }
        )
    }

    private var depthSelection: Binding<String> {
        Binding(
            get: { choice.depth?.rawValue ?? "" },
            set: { value in
                choice.depth = AIPreflight.Depth(rawValue: value)
                save()
            }
        )
    }

    /// The own model when the list no longer has it (shown as „… (nicht verfügbar)“, the run uses the one above).
    private var missingModel: String? {
        guard let id = choice.modelID, service.model(id) == nil else { return nil }
        return id
    }

    var body: some View {
        Group {
            Picker("Modell", selection: modelSelection) {
                Text(sameModelTitle).tag("")
                if let id = missingModel {
                    Text("\(id) (nicht verfügbar)").tag(id)
                }
                ForEach(service.models) { model in
                    Text(model.displayName).tag(model.id)
                }
            }
            .accessibilityHint("Das Modell für \(task.title). „Wie oben“ nimmt das oben gewählte.")
            Picker("Tiefe", selection: depthSelection) {
                Text(sameDepthTitle).tag("")
                ForEach(AIPreflight.Depth.allCases) { depth in
                    Text(depth.title).tag(depth.rawValue)
                }
            }
            .accessibilityHint("Wie lange Claude für \(task.title) nachdenkt.")
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        choice = ThaliaAITaskChoice.decoded(from: UserDefaults.standard.data(forKey: key))
    }

    /// The demo keeps the choice in memory only.
    private func save() {
        guard !service.isDemo else { return }
        if choice.isDefault {
            UserDefaults.standard.removeObject(forKey: key)
        } else if let data = choice.encoded {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
#endif
