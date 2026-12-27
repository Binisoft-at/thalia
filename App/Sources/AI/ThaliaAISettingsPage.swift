// Kv12 (A1): Einstellungen → KI (Claude) – the iPhone/iPad settings page (`SettingsPage.ai`) and the Mac's settings tab.
#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKit
import ThaliaCore

/// Einstellungen → KI (Claude): the kit's section (key, model, depth, consent, usage) with Thalia's switch for Apple
/// Health, how to get a key and what is sent. iPhone and iPad push it from Einstellungen; the Mac's settings window
/// shows it in a tab inside a NavigationStack (`NavigationStack { ThaliaAISettingsPage() }`).
struct ThaliaAISettingsPage: View {
    @Environment(AppModel.self) private var app
    /// Kv13: the link „Thalia fragen öffnen“ – not on the settings sheet the chat opens over itself.
    var showsChatLink = true

    var body: some View {
        ThaliaAISettingsForm(service: app.ai, showsChatLink: showsChatLink)
            // Another Binisoft app may have added or removed the key meanwhile.
            .onAppear { app.ai.reload() }
    }
}

/// The page's form for a given service (`ThaliaAISettingsPage` passes `app.ai`).
struct ThaliaAISettingsForm: View {
    let service: AIService
    /// Kv13: the link into „Thalia fragen“ (`AIAssistantSettingsSections`).
    var showsChatLink = true
    /// „Apple-Health-Werte mitsenden“ – off by default; the AI path builds the planning prompt without them.
    @AppStorage(ThaliaAI.includeHealthKey) private var includeHealth = false

    var body: some View {
        Form {
            AISettingsSection(service: service) {
                healthToggle
            }
            // Kv13: „Thalia fragen“ and „Thalia-Analyse“ with their own model and depth.
            AIAssistantSettingsSections(service: service, showsChatLink: showsChatLink)
            AIKeyHelpSection(expanded: !service.hasKey)
            Section {
                NavigationLink {
                    AISharingInfoView()
                } label: {
                    Label("Was gesendet wird", systemImage: "hand.raised")
                }
            } footer: {
                Text("Die KI macht nur Vorschläge: Ein Wochenplan, eine Korrektur oder ein Vorschlag aus dem Chat ändert nichts, bis du ihn in der Vorschau übernimmst.")
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(ThaliaAI.settingsTitle)
        .inlineNavigationTitle()
    }

    private var healthToggle: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Toggle("Apple-Health-Werte mitsenden", isOn: $includeHealth)
            Text(healthNote)
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
    }

    private var healthNote: String {
        if includeHealth {
            return "Werte aus Apple Health (Schlaf, Schritte …) gehen mit dem Plan der Vorwoche an Anthropic."
        }
        return "Aus: Werte aus Apple Health stehen im Prompt als „aus Apple Health – nicht mitgesendet“."
    }
}
#endif
