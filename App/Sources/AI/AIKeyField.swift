// Copy of BinisoftKit v1.2 AI (handbook main 80eda4e), app side – delete when Vendor/BinisoftKit is synced to v1.2
// Thalia changes (propose them for the kit): German texts, Thalia's buttons and fonts, the announcement through the
// Accessibility framework (no UIKit/AppKit branch).
#if os(iOS) || os(macOS)
import SwiftUI
import Accessibility
import BinisoftKit
import ThaliaCore

/// Paste the Anthropic API key, check it with Anthropic and save it in the Keychain.
///
/// The key is never shown: a secure field, a Paste button (no clipboard prompt on iPhone) and a clear result –
/// „Der Schlüssel funktioniert“, „Gesichert – geprüft, sobald du online bist“ or what's wrong.
struct AIKeyField: View {
    private let service: AIService
    private let onSaved: (() -> Void)?

    @State private var draft = ""
    @State private var isSaving = false
    @State private var problem: String?
    @State private var success: String?

    init(service: AIService, onSaved: (() -> Void)? = nil) {
        self.service = service
        self.onSaved = onSaved
    }

    /// „Prüfen und sichern“ only with something typed or pasted, once at a time.
    private var canSave: Bool {
        !isSaving && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            keyInput
            buttons
            resultLine
        }
        .padding(.vertical, Space.xs)
    }

    private var keyInput: some View {
        SecureField("API-Schlüssel einfügen (sk-ant-…)", text: $draft)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            .privacySensitive()
            .accessibilityLabel("API-Schlüssel von Anthropic")
            .accessibilityHint("Füge den Schlüssel ein, den du in der Claude Console erstellt hast.")
            .onSubmit { save() }
            .onChange(of: draft) { _, text in
                guard !text.isEmpty else { return }
                problem = nil
                success = nil
            }
    }

    private var buttons: some View {
        HStack(spacing: Space.m) {
            PasteButton(payloadType: String.self) { strings in
                guard let text = strings.first else { return }
                Task { @MainActor in draft = AIKey.normalized(text) }
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.capsule)

            Spacer(minLength: 0)

            Button {
                save()
            } label: {
                saveLabel
            }
            .thaliaPrimaryAction(size: .regular)
            .disabled(!canSave)
        }
        #if os(iOS)
        // The separator below starts at the row's inset, not at „Prüfen und sichern“.
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        #endif
    }

    @ViewBuilder
    private var saveLabel: some View {
        if isSaving {
            ProgressView()
                .accessibilityLabel("Der Schlüssel wird geprüft")
        } else {
            Text("Prüfen und sichern")
        }
    }

    @ViewBuilder
    private var resultLine: some View {
        if isSaving {
            Text("Thalia prüft den Schlüssel bei Anthropic …")
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
        } else if let problem {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .font(.hint)
                .foregroundStyle(Color.statusOrange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
        } else if let success {
            Label(success, systemImage: "checkmark.circle.fill")
                .font(.hint)
                .foregroundStyle(Color.statusGreen)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
        }
    }

    private func save() {
        guard !isSaving else { return }
        let key = AIKey.normalized(draft)
        if let format = AIKey.problem(with: key) {
            problem = format
            AIAnnouncement.post(format)
            return
        }
        isSaving = true
        problem = nil
        success = nil
        Task { @MainActor in
            let message: String
            do {
                let status: AIService.KeyStatus = try await service.saveKey(key)
                draft = ""
                message = Self.successText(status: status, location: service.keyLocation)
                success = message
                onSaved?()
            } catch let error as AIKeyFormatError {
                message = error.message
                problem = message
            } catch let error as AIError {
                message = error.message
                problem = message
            } catch let error as AIKeychain.SaveError {
                message = error.message
                problem = message
            } catch {
                message = "Der Schlüssel konnte nicht gesichert werden. Versuch es noch einmal."
                problem = message
            }
            isSaving = false
            AIAnnouncement.post(message)
        }
    }

    /// What saving says: checked or not yet, and where the key lives.
    static func successText(status: AIService.KeyStatus, location: AIKeychain.Location?) -> String {
        guard status == .valid else {
            return "Gesichert. Anthropic war gerade nicht erreichbar – Thalia prüft den Schlüssel später."
        }
        if location == .thisApp {
            return "Der Schlüssel funktioniert. Er liegt im Schlüsselbund, nur für Thalia."
        }
        return "Der Schlüssel funktioniert. Er liegt in deinem iCloud-Schlüsselbund, für alle Binisoft-Apps."
    }
}

/// Reads a result aloud with VoiceOver (checking a key takes a moment).
enum AIAnnouncement {
    @MainActor
    static func post(_ text: String) {
        guard !text.isEmpty else { return }
        AccessibilityNotification.Announcement(text).post()
    }
}
#endif
