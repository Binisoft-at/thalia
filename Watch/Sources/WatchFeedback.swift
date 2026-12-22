import SwiftUI
import Observation

/// v18: one short message at the bottom of the watch – "✓ Atemübung", "+1 PH · stammloop" – with "Widerrufen"
/// while an undo is offered. It goes after four seconds; a newer message replaces it (and its undo).
/// WatchHomeView owns it and hands it down with `.environment(feedback)`.
@Observable
@MainActor
final class WatchFeedback {
    var message: String?
    var undo: (() -> Void)?
    /// Counts the messages, so an older timer never hides a newer one.
    @ObservationIgnored private var generation = 0

    /// Four seconds – long enough to tap "Widerrufen" (v11 P8.7).
    static let duration: UInt64 = 4_000_000_000

    func show(_ message: String, undo: (() -> Void)?) {
        self.message = message
        self.undo = undo
        generation += 1
        let shown = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: WatchFeedback.duration)
            guard let self, self.generation == shown else { return }
            self.message = nil
            self.undo = nil
        }
    }

    /// "Widerrufen": the banner goes, then the undo runs (it may show a message of its own).
    func performUndo() {
        let action = undo
        message = nil
        undo = nil
        action?()
    }
}

/// v18: the banner over every page, at the bottom. Always-On hides it (no bright surface with the wrist down);
/// Reduce Motion fades it instead of sliding it in.
struct WatchFeedbackBanner: View {
    let feedback: WatchFeedback
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var undoAction: (() -> Void)? {
        guard feedback.undo != nil else { return nil }
        let model: WatchFeedback = feedback
        return { model.performUndo() }
    }

    private var transition: AnyTransition {
        reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .bottom).combined(with: .opacity)
    }

    private var bannerAnimation: Animation {
        reduceMotion ? Animation.linear(duration: 0.15) : Animation.easeOut(duration: 0.25)
    }

    var body: some View {
        let message: String? = dimmed ? nil : feedback.message
        ZStack {
            if let message {
                WatchBanner(text: message, onUndo: undoAction)
                    .transition(transition)
            }
        }
        .padding(.bottom, 2)
        .animation(bannerAnimation, value: message)
    }
}

/// "✓ Atemübung" or "+1 PH · stammloop" with "Widerrufen" below (a button while `onUndo` is set). v18: black on
/// the full green (≈ 7.6:1 instead of white on 85 % green, 2.78:1), at least 44 pt high.
struct WatchBanner: View {
    let text: String
    var onUndo: (() -> Void)? = nil

    var body: some View {
        if let onUndo {
            Button(action: onUndo) {
                label(showsUndo: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(text). Widerrufen")
            .accessibilityHint("Nimmt das zurück")
        } else {
            label(showsUndo: false)
                .accessibilityElement(children: .combine)
        }
    }

    private func label(showsUndo: Bool) -> some View {
        VStack(spacing: 1) {
            Text(text)
                .font(.footnote.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
            if showsUndo {
                Label("Widerrufen", systemImage: "arrow.uturn.backward")
                    .font(.caption2.weight(.bold))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(Color.black)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .frame(minHeight: WatchTokens.rowHeight)
        .background(Color.green, in: RoundedRectangle(cornerRadius: WatchTokens.corner, style: .continuous))
        .padding(.horizontal, 8)
    }
}
