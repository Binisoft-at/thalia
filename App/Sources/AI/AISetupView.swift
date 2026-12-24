// Copy of BinisoftKit v1.2 AI (handbook main 80eda4e), app side – delete when Vendor/BinisoftKit is synced to v1.2
// Thalia changes (propose them for the kit): German texts, Thalia's card and fonts, the readiness of a task with its
// own model (`model:`), the lists default to Thalia's.
#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKit
import ThaliaCore

/// Shown in an AI screen while something is missing: the next step only (key → consent → model), so the person never
/// has to leave the screen to get started. Nothing shows once the service is ready.
///
///     if app.ai.readiness(choosing: model) != .ready {
///         AISetupView(service: app.ai, model: model)
///     }
struct AISetupView: View {
    private let service: AIService
    /// The model the task would run with (e.g. the recommended one): no model step then.
    private let model: String?
    private let appName: String
    private let sent: [String]
    private let notSent: [String]

    @State private var askConsent = false

    init(service: AIService, model: String? = nil, appName: String = ThaliaAI.appName, sent: [String] = ThaliaAI.sent,
         notSent: [String] = ThaliaAI.notSent) {
        self.service = service
        self.model = model
        self.appName = appName
        self.sent = sent
        self.notSent = notSent
    }

    private var readiness: AIService.Readiness {
        service.readiness(choosing: model)
    }

    var body: some View {
        Group {
            if readiness != .ready {
                VStack(alignment: .leading, spacing: Space.m) {
                    stepContent
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .thaliaCard()
            }
        }
        .sheet(isPresented: $askConsent) {
            AIConsentSheet(appName: appName, sent: sent, notSent: notSent) {
                service.giveConsent()
            }
        }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch readiness {
        case .needsKey:
            step(number: 1, title: "API-Schlüssel von Anthropic hinzufügen",
                 text: "Erstelle in der Claude Console einen Schlüssel und füge ihn hier ein. Er liegt dann in deinem iCloud-Schlüsselbund und gilt für alle Binisoft-Apps.")
            AIKeyField(service: service)
            Link(destination: AIConsoleLinks.apiKeys) {
                Label("Claude Console öffnen", systemImage: "arrow.up.right.square")
            }
            .font(.rowDetail)
            AIKeyHelpLink()
        case .needsConsent:
            step(number: 2, title: "Senden erlauben",
                 text: "\(appName) fragt, bevor etwas an Anthropic geht.")
            Button("Zeigen, was gesendet wird") { askConsent = true }
                .thaliaPrimaryAction(size: .regular)
        case .needsModel:
            step(number: 3, title: "Modell wählen",
                 text: "Neuere Modelle stehen oben. Du kannst es jederzeit unter Einstellungen → \(ThaliaAI.settingsTitle) ändern.")
            AIModelPicker(service: service, style: .list)
        case .ready:
            EmptyView()
        }
    }

    private func step(number: Int, title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Schritt \(number) von 3")
                .font(.eyebrow)
                .foregroundStyle(Brand.accent)
            Text(title)
                .font(.cardTitle)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// „So bekommst du einen Schlüssel“ as a link-styled button that opens the steps in a sheet (from an AI screen, where
/// Settings is out of reach).
struct AIKeyHelpLink: View {
    @State private var showsHelp = false

    var body: some View {
        Button {
            showsHelp = true
        } label: {
            Label("So bekommst du einen Schlüssel", systemImage: "questionmark.circle")
        }
        .buttonStyle(.borderless)
        .tint(Brand.accent)
        .font(.rowDetail)
        .sheet(isPresented: $showsHelp) {
            NavigationStack {
                Form {
                    AIKeyHelpSection(expanded: true, collapsible: false)
                }
                .formStyle(.grouped)
                .navigationTitle("Schlüssel")
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton { showsHelp = false }
                    }
                }
            }
            .thaliaSheetFrame(width: 520, height: 640)
        }
    }
}
#endif
