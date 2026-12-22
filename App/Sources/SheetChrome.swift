import SwiftUI
import Accessibility
import BinisoftKit
import ThaliaCore

// Window chrome shared by every sheet: toasts on the topmost layer (R13), sheet sizes that fit the
// Mac main window (R15), unsaved input that blocks menu commands (R14) and the close button (R73).
// v18: unsaved input also blocks the swipe down, and „Abbrechen“ asks before it throws typed text away.
// The kit's `.toasts()` and `.sheetFrame()` stay unused in the app (kit unchanged, handbook 22/23).

extension View {
    /// Shows the app's toast on this layer – only while it is the topmost one (window, sheet,
    /// sheet on a sheet …), so a toast never hides behind an open sheet (R13).
    func toastHost(_ app: AppModel) -> some View {
        modifier(ToastHostModifier(app: app))
    }

    /// Mac: a sheet as tall as `height`, but never taller than the main window allows; it scrolls
    /// instead (R15). iPhone/iPad: unchanged.
    func thaliaSheetFrame(width: CGFloat, height: CGFloat) -> some View {
        modifier(ThaliaSheetFrameModifier(width: width, height: height))
    }

    /// Tells the app that this sheet holds typed input that isn't saved yet: menu commands that
    /// open another sheet are disabled meanwhile (R14). v18: the sheet can't be swiped away meanwhile either –
    /// `guardsDismiss: false` where the sheet keeps its own draft when it closes (closing the day or week, an
    /// item's note).
    func unsavedInput(_ isDirty: Bool, in app: AppModel, guardsDismiss: Bool = true) -> some View {
        modifier(UnsavedInputModifier(isDirty: isDirty, guardsDismiss: guardsDismiss, app: app))
    }
}

/// × to close a sheet that confirms nothing; VoiceOver says "Schließen" (R73). v12 (F3): the Mac shows the word
/// „Schließen“ instead of a grey ×. v18: closing a day or a week says „Später“ (`title`) – on the Mac as the word
/// (not to be confused with „Abschließen“ next to it), for VoiceOver everywhere; the iPhone keeps the ×.
struct SheetCloseButton: View {
    var symbolOnly = false
    /// What the Mac shows and VoiceOver says.
    var title: String = "Schließen"
    let action: () -> Void

    init(symbolOnly: Bool = false, action: @escaping () -> Void) {
        self.symbolOnly = symbolOnly
        self.action = action
    }

    init(title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            label
        }
        .accessibilityLabel(title)
        .help(title)
    }

    @ViewBuilder
    private var label: some View {
        #if os(macOS)
        if symbolOnly {
            Image(systemName: "xmark")
        } else {
            Text(title)
        }
        #else
        Image(systemName: "xmark")
        #endif
    }
}

/// v18: „Abbrechen“ of a sheet with typed input. While something typed isn't saved (`isDirty`, the same value the
/// sheet gives `unsavedInput`), it asks first – „Verwerfen“ runs `action`, „Weiterschreiben“ stays. Esc (Mac,
/// iPad keyboard) asks the same way.
struct SheetCancelButton: View {
    let isDirty: Bool
    let action: () -> Void
    @State private var confirming = false

    init(isDirty: Bool, action: @escaping () -> Void) {
        self.isDirty = isDirty
        self.action = action
    }

    var body: some View {
        Button("Abbrechen") {
            if isDirty {
                confirming = true
            } else {
                action()
            }
        }
        .keyboardShortcut(.cancelAction)
        .confirmationDialog("Eingabe verwerfen?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Verwerfen", role: .destructive, action: action)
            Button("Weiterschreiben", role: .cancel) { }
        } message: {
            Text("Was du getippt hast, geht verloren.")
        }
        // Only when the question comes up, not again when it goes.
        .sensoryFeedback(.warning, trigger: confirming) { _, asks in asks }
    }
}

/// v11 P4.19: what the tour's practice page shows instead of a sheet that would reach real things (import,
/// backup, past weeks, the PDF report, the trash, the archive, settings with the real reminders).
struct PracticeUnavailableView: View {
    static let text = "In der Übung nicht verfügbar – nach der Tour mit deinen eigenen Daten."

    /// Nil: the sheet's own dismiss.
    var onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    init(onClose: (() -> Void)? = nil) {
        self.onClose = onClose
    }

    var body: some View {
        // v13: the app's spacing and its secondary capsule (closing is no primary action).
        VStack(spacing: Space.l) {
            Image(systemName: "graduationcap")
                .font(.largeTitle)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Brand.accent)
                .accessibilityHidden(true)
            Text(PracticeUnavailableView.text)
                .font(.rowTitle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Schließen") { close() }
                .thaliaSecondaryAction()
        }
        .padding(Space.xxl)
        .frame(maxWidth: 420)
        .thaliaSheetFrame(width: 420, height: 360)
    }

    private func close() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }
}

// MARK: Toasts (R13)

private struct ToastHostModifier: ViewModifier {
    let app: AppModel
    @State private var id = UUID()
    /// v18: with Reduce Motion the toast fades in instead of sliding up.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast = visibleToast {
                    ThaliaToastView(toast: toast) { app.toasts.performUndo() }
                        .padding(.bottom, bottomPadding)
                        .transition(toastTransition)
                        .id(toast.id)
                }
            }
            .onAppear { app.registerToastHost(id) }
            .onDisappear { app.unregisterToastHost(id) }
    }

    /// The current toast, if this layer is the topmost one.
    private var visibleToast: Toast? {
        guard app.toastLevel > 0, app.toastLayer(of: id) == app.toastLevel else { return nil }
        return app.toasts.current
    }

    private var toastTransition: AnyTransition {
        if reduceMotion { return AnyTransition.opacity }
        return AnyTransition.move(edge: .bottom).combined(with: .opacity)
    }

    /// Above the tab bar on the window, close to the edge on sheets.
    private var bottomPadding: CGFloat {
        app.toastLayer(of: id) <= 1 ? 72 : 16
    }
}

/// The kit's toast, with a German Undo button. v18: an error toast warns instead of ticking like a success, and
/// VoiceOver reads every toast when it appears (with „Widerrufen möglich“), „Widerrufen“ first in reach.
private struct ThaliaToastView: View {
    let toast: Toast
    let onUndo: () -> Void
    /// True right after the toast appeared. The host gives every toast a fresh view (`.id(toast.id)`), so a haptic
    /// keyed to `toast.id` never saw a change and never played; this value changes once per toast.
    @State private var appeared = false

    /// A failure ("Konnte nicht speichern …", the Health warning) shows an exclamation mark.
    static func isWarning(_ symbol: String) -> Bool {
        symbol.contains("exclamationmark")
    }

    private static func feedback(for symbol: String) -> SensoryFeedback? {
        let feedback: SensoryFeedback = isWarning(symbol) ? .warning : .success
        return feedback
    }

    /// What VoiceOver says when the toast appears.
    private var spokenText: String {
        toast.undo == nil ? toast.message : toast.message + " – Widerrufen möglich"
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.symbol)
                .foregroundStyle(Brand.accent)
            Text(toast.message)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
            if toast.undo != nil {
                Spacer(minLength: 8)
                Button("Widerrufen", action: onUndo)
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .floatingGlass(cornerRadius: 24)
        .padding(.horizontal, 16)
        .frame(maxWidth: 520)
        .accessibilityElement(children: .contain)
        .accessibilitySortPriority(1)
        .sensoryFeedback(trigger: appeared) { _, isOn in
            isOn ? ThaliaToastView.feedback(for: toast.symbol) : nil
        }
        .onAppear {
            appeared = true
            AccessibilityNotification.Announcement(spokenText).post()
        }
    }
}

// MARK: Sheet size (R15)

private struct ThaliaSheetFrameModifier: ViewModifier {
    let width: CGFloat
    let height: CGFloat
    @Environment(AppModel.self) private var app: AppModel?

    func body(content: Content) -> some View {
        #if os(macOS)
        content.frame(minWidth: width, idealWidth: width + 40, maxWidth: .infinity,
                      minHeight: 360, idealHeight: fittingHeight, maxHeight: fittingHeight)
        #else
        content
        #endif
    }

    /// The asked height, at most the main window's height minus a margin (at least 360).
    private var fittingHeight: CGFloat {
        let window: CGFloat = app?.mainWindowHeight ?? 800
        return min(height, max(360, window - 80))
    }
}

// MARK: Unsaved input (R14)

private struct UnsavedInputModifier: ViewModifier {
    let isDirty: Bool
    /// v18: false where the sheet keeps its own draft when it closes – swiping it away loses nothing.
    let guardsDismiss: Bool
    let app: AppModel

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(isDirty && guardsDismiss)
            .onAppear { app.hasUnsavedInput = isDirty }
            .onChange(of: isDirty) { _, dirty in app.hasUnsavedInput = dirty }
            .onDisappear { app.hasUnsavedInput = false }
    }
}
