// Copy of BinisoftKit v1.2 AI (handbook main 80eda4e), app side – delete when Vendor/BinisoftKit is synced to v1.2
// Thalia changes (propose them for the kit): German texts, Thalia's cards, buttons and sheet size; the lists default
// to Thalia's (`ThaliaAI.sent` / `.notSent`).
#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKit
import ThaliaCore

/// Asks before anything is sent to the AI (App Review 5.1.2(i)): what is sent, to whom, what is never sent, and that it
/// can be turned off any time.
///
///     .sheet(isPresented: $askConsent) {
///         AIConsentSheet { app.ai.giveConsent() }
///     }
struct AIConsentSheet: View {
    private let appName: String
    private let sent: [String]
    private let notSent: [String]
    private let onAgree: () -> Void
    private let onDecline: () -> Void

    @Environment(\.dismiss) private var dismiss

    init(appName: String = ThaliaAI.appName, sent: [String] = ThaliaAI.sent, notSent: [String] = ThaliaAI.notSent,
         onDecline: @escaping () -> Void = {}, onAgree: @escaping () -> Void) {
        self.appName = appName
        self.sent = sent
        self.notSent = notSent
        self.onAgree = onAgree
        self.onDecline = onDecline
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .padding(Space.l)
                    .frame(maxWidth: 560, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            // The paper canvas when it is turned on; otherwise the grouped background (as GoalsView).
            .thaliaCanvas()
            .background(Color.surfaceBackground)
            .safeAreaInset(edge: .bottom) { choiceBar }
            .navigationTitle(ThaliaAI.settingsTitle)
            .inlineNavigationTitle()
        }
        .thaliaSheetFrame(width: 540, height: 720)
        .interactiveDismissDisabled()
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            intro
            AIConsentList(title: "Was gesendet wird", symbol: "arrow.up.circle.fill", items: sent, tint: Brand.accent)
            AIConsentList(title: "Was nie gesendet wird", symbol: "xmark.circle.fill", items: notSent, tint: Color.textSecondary)
            promises
            Link("Datenschutzerklärung von Anthropic", destination: ThaliaAI.privacyPolicy)
                .font(.rowDetail)
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Image(systemName: ThaliaAI.settingsSymbol)
                .font(.largeTitle)
                .foregroundStyle(Brand.accent)
                .accessibilityHidden(true)
            Text("KI in \(appName) nutzen?")
                .font(.displayTitle)
                .accessibilityAddTraits(.isHeader)
            Text("Damit Claude dir helfen kann, schickt \(appName) mit deinem eigenen API-Schlüssel, was die Aufgabe braucht, an **Anthropic**, die Firma hinter Claude. Anthropic nutzt es, um dir zu antworten.")
                .font(.rowTitle)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var promises: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label("Nichts wird gesendet, bevor du zustimmst.", systemImage: "hand.raised.fill")
            Label("Ausschalten kannst du es jederzeit unter Einstellungen → \(ThaliaAI.settingsTitle).", systemImage: "switch.2")
            Label("Vorschläge der KI ändern nichts, bis du sie bestätigst.", systemImage: "checkmark.shield.fill")
        }
        .font(.rowDetail)
        .foregroundStyle(Color.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var choiceBar: some View {
        VStack(spacing: Space.s) {
            Button {
                onAgree()
                dismiss()
            } label: {
                Text("Zustimmen")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
            .keyboardShortcut(.defaultAction)

            Button("Jetzt nicht") {
                onDecline()
                dismiss()
            }
            .controlSize(.large)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .background(.bar)
    }
}

/// One list of the consent sheet (and of „Was gesendet wird“ in Settings): a title and a row per item.
struct AIConsentList: View {
    let title: String
    let symbol: String
    let items: [String]
    let tint: Color

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
                Text(title)
                    .font(.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        Image(systemName: symbol)
                            .foregroundStyle(tint)
                            .accessibilityHidden(true)
                        Text(item)
                            .font(.rowDetail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .thaliaCard()
        }
    }
}
#endif
