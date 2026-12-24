// Copy of BinisoftKit v1.2 AI (handbook main 80eda4e), app side – delete when Vendor/BinisoftKit is synced to v1.2
// Thalia changes (propose them for the kit): German button labels from `AIError.Action.title`, Thalia's card with the
// status stripe, a calm line for a turn that ended without an error (`AITurnEnding.message`).
#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKit
import ThaliaCore

/// A calm error card for an AI task that failed, with the one action that helps.
///
///     if let error = result.ending.error {
///         AIErrorCard(error, retry: { run() }, openSettings: { app.openAISettings() })
///     }
struct AIErrorCard: View {
    private let error: AIError
    private let retry: (() -> Void)?
    private let openSettings: (() -> Void)?
    private let newChat: (() -> Void)?

    init(_ error: AIError, retry: (() -> Void)? = nil, openSettings: (() -> Void)? = nil, newChat: (() -> Void)? = nil) {
        self.error = error
        self.retry = retry
        self.openSettings = openSettings
        self.newChat = newChat
    }

    /// The Claude Console page for "kein Guthaben" and "Monatslimit erreicht".
    private var consolePage: URL {
        error == .spendLimitReached ? AIConsoleLinks.spendLimits : AIConsoleLinks.billing
    }

    /// The button's label for the error's action.
    private var actionTitle: String {
        error.action.title ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label(error.title, systemImage: "exclamationmark.bubble.fill")
                .font(.cardTitle)
                .foregroundStyle(Color.statusOrange)
            Text(error.message)
                .font(.rowDetail)
                .fixedSize(horizontal: false, vertical: true)
            actionButton
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard(accent: Color.statusOrange)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var actionButton: some View {
        switch error.action {
        case .retry:
            if let retry {
                Button(actionTitle, action: retry)
                    .thaliaSecondaryAction()
            }
        case .openSettings, .chooseModel:
            if let openSettings {
                Button(actionTitle, action: openSettings)
                    .thaliaSecondaryAction()
            }
        case .openConsole:
            Link(actionTitle, destination: consolePage)
                .font(.rowDetail.weight(.semibold))
        case .newChat:
            if let newChat {
                Button(actionTitle, action: newChat)
                    .thaliaSecondaryAction()
            }
        case .none:
            EmptyView()
        }
    }
}

/// A turn that ended without an error but not completely: cut off, paused after many steps, stopped
/// (`AITurnEnding.message`), with „Weiter“ when the answer can go on.
struct AITurnNote: View {
    private let ending: AITurnEnding
    private let onContinue: (() -> Void)?

    init(_ ending: AITurnEnding, onContinue: (() -> Void)? = nil) {
        self.ending = ending
        self.onContinue = onContinue
    }

    var body: some View {
        if let message = ending.message, ending.error == nil {
            VStack(alignment: .leading, spacing: Space.s) {
                Label(message, systemImage: "pause.circle")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if ending.canContinue, let onContinue {
                    Button("Weiter", action: onContinue)
                        .thaliaSecondaryAction()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
        }
    }
}
#endif
