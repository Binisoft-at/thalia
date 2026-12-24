// Copy of BinisoftKit v1.2 AI (handbook main 80eda4e), app side – delete when Vendor/BinisoftKit is synced to v1.2
// Thalia changes (propose them for the kit): German texts, Thalia's section heads and colours, the lists default to
// Thalia's, the help with the Claude Console steps (`AIKeyHelpSection`) and the page „Was gesendet wird“.
#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKit
import ThaliaCore

/// Settings → KI (Claude): the key, the model, the depth, the consent switch and this month's usage.
///
///     Form {
///         AISettingsSection(service: app.ai) { Toggle(…) }
///     }
///
/// The app adds its own rows (Thalia: „Apple-Health-Werte mitsenden“) with `extraRows`: a section of their own, shown
/// with or without a key.
struct AISettingsSection<ExtraRows: View>: View {
    private let service: AIService
    private let appName: String
    private let sent: [String]
    private let notSent: [String]
    private let extraRows: ExtraRows

    @State private var askConsent = false
    @State private var confirmRemove = false

    init(service: AIService, appName: String = ThaliaAI.appName, sent: [String] = ThaliaAI.sent,
         notSent: [String] = ThaliaAI.notSent, @ViewBuilder extraRows: () -> ExtraRows) {
        self.service = service
        self.appName = appName
        self.sent = sent
        self.notSent = notSent
        self.extraRows = extraRows()
    }

    var body: some View {
        keySection
        if service.hasKey {
            choicesSection
        }
        extraSection
        if service.hasKey {
            AIUsageSection(service: service)
        }
    }

    /// The app's own rows (Thalia: „Apple-Health-Werte mitsenden“) – also before a key is saved, so the consent's
    /// "außer du schaltest sie … ein" always has its switch.
    @ViewBuilder
    private var extraSection: some View {
        if ExtraRows.self != EmptyView.self {
            Section {
                extraRows
            } header: {
                SectionHeader("Mitsenden")
            }
        }
    }

    // MARK: Key

    private var keySection: some View {
        Section {
            if service.hasKey {
                savedKeyRows
            } else {
                AIKeyField(service: service)
                Link(destination: AIConsoleLinks.apiKeys) {
                    Label("Schlüssel in der Claude Console erstellen", systemImage: "arrow.up.right.square")
                }
            }
        } header: {
            SectionHeader("API-Schlüssel von Anthropic")
        } footer: {
            Text(keyFooter)
                .foregroundStyle(Color.textSecondary)
        }
    }

    @ViewBuilder
    private var savedKeyRows: some View {
        LabeledContent("API-Schlüssel") {
            Text(service.keyHint ?? "")
                .monospaced()
                .accessibilityLabel(Self.spokenHint(service.keyHint))
        }
        keyStatusRow
        Button("Schlüssel prüfen") {
            Task { await service.validateKey() }
        }
        .disabled(service.keyStatus == .checking)
        Button("Schlüssel entfernen", role: .destructive) {
            confirmRemove = true
        }
        .confirmationDialog("API-Schlüssel entfernen?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) { service.removeKey() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Die KI funktioniert dann in keiner Binisoft-App auf deinen Geräten, bis du wieder einen Schlüssel einfügst. Der Schlüssel selbst bleibt in der Claude Console gültig.")
        }
    }

    private var keyFooter: String {
        if service.hasKey {
            return "Der Schlüssel liegt in deinem iCloud-Schlüsselbund und gilt für alle Binisoft-Apps. Anthropic rechnet über dein Konto in der Claude Console ab."
        }
        return "Die Antworten kommen von Claude, der KI von Anthropic, und laufen über dein eigenes Konto in der Claude Console. Erstell dort einen API-Schlüssel und füge ihn hier ein – einmal für alle Binisoft-Apps."
    }

    @ViewBuilder
    private var keyStatusRow: some View {
        switch service.keyStatus {
        case .unchecked:
            EmptyView()
        case .checking:
            HStack(spacing: Space.s) {
                ProgressView()
                Text("Thalia prüft bei Anthropic …")
                    .foregroundStyle(Color.textSecondary)
            }
            .accessibilityElement(children: .combine)
        case .valid:
            Label("Der Schlüssel funktioniert", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.statusGreen)
        case .failed(let error):
            failedRows(error)
        }
    }

    @ViewBuilder
    private func failedRows(_ error: AIError) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label(error.title, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.statusOrange)
            Text(error.message)
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if error.action == .openConsole {
                Link("Billing in der Claude Console öffnen", destination: AIConsoleLinks.billing)
                    .font(.hint)
            }
        }
        .accessibilityElement(children: .combine)
        if error == .invalidKey {
            AIKeyField(service: service)
        }
    }

    /// „Schlüssel endet auf x y z 4“ – spelled out for VoiceOver.
    static func spokenHint(_ hint: String?) -> String {
        guard let hint else { return "Kein Schlüssel" }
        let tail: String = hint.suffix(4).map { String($0) }.joined(separator: " ")
        return "Schlüssel endet auf \(tail)"
    }

    // MARK: Choices

    private var consentBinding: Binding<Bool> {
        Binding(
            get: { service.hasConsent },
            set: { on in
                if on { askConsent = true } else { service.withdrawConsent() }
            }
        )
    }

    private var choicesSection: some View {
        Section {
            AIModelPicker(service: service)
            AIEffortPicker(service: service)
            Toggle("Daten an Anthropic senden", isOn: consentBinding)
                .accessibilityHint("Zeigt zuerst, was gesendet wird.")
                .sheet(isPresented: $askConsent) {
                    AIConsentSheet(appName: appName, sent: sent, notSent: notSent) {
                        service.giveConsent()
                    }
                }
        } header: {
            SectionHeader("Assistent")
        } footer: {
            Text(choicesFooter)
                .foregroundStyle(Color.textSecondary)
        }
    }

    private var choicesFooter: String {
        if service.hasConsent {
            return "Schalte „Daten an Anthropic senden“ aus, um alle KI-Funktionen in \(appName) zu stoppen. Solange es aus ist, wird nichts gesendet."
        }
        return "Aus \(appName) wird nichts gesendet, bis du „Daten an Anthropic senden“ einschaltest."
    }
}

extension AISettingsSection where ExtraRows == EmptyView {
    init(service: AIService, appName: String = ThaliaAI.appName, sent: [String] = ThaliaAI.sent,
         notSent: [String] = ThaliaAI.notSent) {
        self.init(service: service, appName: appName, sent: sent, notSent: notSent) { EmptyView() }
    }
}

// MARK: - Usage

/// Tokens used this month in this app, on this device, with links to the exact costs.
struct AIUsageSection: View {
    private let service: AIService

    init(service: AIService) {
        self.service = service
    }

    var body: some View {
        let lines: [AIUsage.Line] = service.usage.lines()
        let total: AIUsage.Tally = service.usage.total()
        Section {
            if lines.isEmpty {
                Text("In diesem Monat noch nichts verbraucht.")
                    .foregroundStyle(Color.textSecondary)
            } else {
                LabeledContent("Dieser Monat") {
                    Text(Self.totalLine(total))
                }
                .accessibilityElement(children: .combine)
                ForEach(lines) { line in
                    usageRow(line)
                }
            }
            Link(destination: AIConsoleLinks.usage) {
                Label("Verbrauch und Kosten in der Claude Console", systemImage: "arrow.up.right.square")
            }
            Link(destination: AIConsoleLinks.spendLimits) {
                Label("Monatliches Ausgabenlimit setzen", systemImage: "gauge.with.dots.needle.33percent")
            }
        } header: {
            SectionHeader("Verbrauch")
        } footer: {
            Text("Auf diesem Gerät für \(service.appName) gezählt. Die genauen Kosten für alle Apps und Geräte zeigt die Claude Console.")
                .foregroundStyle(Color.textSecondary)
        }
    }

    private func usageRow(_ line: AIUsage.Line) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(service.displayName(for: line.model))
            Text(Self.detail(line.tally))
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// „120 Tsd. Tokens · 6 Anfragen“
    static func totalLine(_ total: AIUsage.Tally) -> String {
        let requests: String = total.requests == 1 ? "1 Anfrage" : "\(total.requests) Anfragen"
        return tokens(total.tokens.total) + " Tokens · " + requests
    }

    /// A count in short German form ("12 Tsd.", "1,2 Mio.").
    static func tokens(_ count: Int) -> String {
        count.formatted(.number.notation(.compactName).locale(Locale(identifier: "de_AT")))
    }

    /// „38 Tsd. Eingabe · 5 Tsd. Ausgabe · 70 % aus dem Cache“
    static func detail(_ tally: AIUsage.Tally) -> String {
        var text: String = tokens(tally.tokens.totalInput) + " Eingabe · " + tokens(tally.tokens.output) + " Ausgabe"
        if tally.tokens.cacheRead > 0 {
            let share = Int((tally.cacheReadShare * 100).rounded())
            text += " · \(share) % aus dem Cache"
        }
        return text
    }
}

// MARK: - How to get a key

/// „So bekommst du einen Schlüssel“: the Claude Console steps with their links – open right away while there's no key,
/// folded once there is one.
struct AIKeyHelpSection: View {
    private let collapsible: Bool
    @State private var expanded: Bool

    init(expanded: Bool, collapsible: Bool = true) {
        self.collapsible = collapsible
        _expanded = State(initialValue: expanded)
    }

    var body: some View {
        Section {
            if collapsible {
                DisclosureGroup(isExpanded: $expanded) {
                    steps
                } label: {
                    Label("So bekommst du einen Schlüssel", systemImage: "key")
                }
            } else {
                steps
            }
        } header: {
            if !collapsible {
                SectionHeader("So bekommst du einen Schlüssel")
            }
        } footer: {
            Text("Einmal für alle Binisoft-Apps, etwa zehn Minuten. Anthropic rechnet nach Tokens ab; die genauen Beträge stehen in der Claude Console – Thalia zeigt keine Preise.")
                .foregroundStyle(Color.textSecondary)
        }
    }

    @ViewBuilder
    private var steps: some View {
        AIKeyHelpStep(number: 1, title: "Konto in der Claude Console",
                      text: "Melde dich an oder leg ein Konto an. Die Console ist getrennt von einem Chat-Abo bei Claude – das Abo bezahlt die API nicht.",
                      linkTitle: "Claude Console öffnen", link: AIConsoleLinks.home)
        AIKeyHelpStep(number: 2, title: "Guthaben aufladen",
                      text: "Die API wird im Voraus bezahlt. Ohne automatisches Aufladen ist Schluss, wenn das Guthaben aufgebraucht ist.",
                      linkTitle: "Billing öffnen", link: AIConsoleLinks.billing)
        AIKeyHelpStep(number: 3, title: "Monatslimit setzen (freiwillig)",
                      text: "Ist es erreicht, pausiert die KI bis zum nächsten Monat oder bis du es erhöhst.",
                      linkTitle: "Ausgabenlimit öffnen", link: AIConsoleLinks.spendLimits)
        AIKeyHelpStep(number: 4, title: "Schlüssel erstellen",
                      text: "Unter API Keys: Create Key, als Namen zum Beispiel „Binisoft-Apps“, Create, dann Copy. Die Console zeigt den Schlüssel nur einmal.",
                      linkTitle: "API Keys öffnen", link: AIConsoleLinks.apiKeys)
        AIKeyHelpStep(number: 5, title: "Hier einfügen",
                      text: "Unter „API-Schlüssel von Anthropic“: Einfügen, dann „Prüfen und sichern“. Danach „Daten an Anthropic senden“ einschalten und ein Modell wählen.",
                      linkTitle: nil, link: nil)
    }
}

/// One step of `AIKeyHelpSection`: number, title, a sentence or two and its Console link.
private struct AIKeyHelpStep: View {
    let number: Int
    let title: String
    let text: String
    let linkTitle: String?
    let link: URL?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text("\(number)")
                .font(.metricInline)
                .foregroundStyle(Brand.accent)
                .frame(minWidth: 18, alignment: .leading)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title)
                    .font(.rowTitle.weight(.medium))
                Text(text)
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let linkTitle, let link {
                    Link(destination: link) {
                        Label(linkTitle, systemImage: "arrow.up.right.square")
                    }
                    .font(.rowDetail)
                }
            }
        }
        .padding(.vertical, Space.xxs)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Schritt \(number): \(title)")
    }
}

// MARK: - What is sent

/// „Was gesendet wird“: the consent sheet's lists as a page, with Anthropic's privacy policy.
struct AISharingInfoView: View {
    var sent: [String] = ThaliaAI.sent
    var notSent: [String] = ThaliaAI.notSent

    var body: some View {
        Form {
            Section {
                ForEach(sent, id: \.self) { item in
                    Label(item, systemImage: "arrow.up.circle.fill")
                }
            } header: {
                SectionHeader("Was gesendet wird")
            } footer: {
                Text("Nur wenn du eine KI-Aufgabe startest, nur an Anthropic und nur mit deinem eigenen Schlüssel.")
                    .foregroundStyle(Color.textSecondary)
            }
            Section {
                ForEach(notSent, id: \.self) { item in
                    Label(item, systemImage: "xmark.circle.fill")
                }
            } header: {
                SectionHeader("Was nie gesendet wird")
            } footer: {
                Text("Vorschläge der KI ändern nichts, bis du sie in der Vorschau bestätigst.")
                    .foregroundStyle(Color.textSecondary)
            }
            Section {
                Link(destination: ThaliaAI.privacyPolicy) {
                    Label("Datenschutzerklärung von Anthropic", systemImage: "arrow.up.right.square")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Was gesendet wird")
        .inlineNavigationTitle()
    }
}
#endif
