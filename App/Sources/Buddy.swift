import SwiftUI
import BinisoftKit
import ThaliaCore

// v19 – Unison Buddy Design System 1.0 („Ruhige Klarheit, persönliche Begleitung“): Thalia, „Your Tracker Buddy“, a
// golden five-point star with a coral flag on viewer-right and one low step. ThaliaBuddy, ThaliaBuddyCheer and
// ThaliaBuddyRest are drawn after the approved family reference (row 2, column 1; scripts/design/thalia_buddy.py) – a
// produced cut-out master can replace the PNGs one to one. ThaliaAvatar and the app icon are the approved original
// (Unison App Icons, Original Look 1.0; scripts/design/thalia_app_icons.py).
//
// Rules from the handoff, kept here so every screen follows them:
// - One visible buddy per screen, only at transitions: an empty week, closing a day or a week, the tour. Never during
//   typing, never over numbers, never as a floating button.
// - Decorative: hidden from VoiceOver; what it "says" is plain text next to it.
// - A celebration only after a confirmed save, once, at most ~900 ms, never with „Bewegung reduzieren“.
// - „Ruhig“ removes the figure and its sentences; the functions stay as they are.

/// How present the buddy is (Einstellungen → Darstellung → Thalia). Stored per device.
enum BuddyPresence: String, CaseIterable, Identifiable, Sendable {
    /// Larger figures where they help (empty week, closing).
    case full
    /// Small figures and short sentences – the default.
    case compact
    /// No figure and no buddy sentences.
    case quiet

    static let storageKey = "buddy.presence"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .full: "Voll"
        case .compact: "Kompakt"
        case .quiet: "Ruhig"
        }
    }

    var showsBuddy: Bool { self != .quiet }

    /// The figure's height in a card: 96 pt full, 64 pt compact (the handoff's 80–120 pt shrink on data screens).
    var cardFigure: CGFloat {
        switch self {
        case .full: 96
        case .compact, .quiet: 64
        }
    }
}

/// The poses Thalia has: holding the flag (start, invitation), the flag raised (a confirmed result) and the flag
/// lowered with calm eyes (reflection, a pause).
enum BuddyPose: String, Sendable {
    case idle, cheer, rest

    var asset: String {
        switch self {
        case .idle: "ThaliaBuddy"
        case .cheer: "ThaliaBuddyCheer"
        case .rest: "ThaliaBuddyRest"
        }
    }
}

/// The figure itself – decorative. `gesture`: one short lift of the whole figure when it appears (a confirmed
/// result), skipped with „Bewegung reduzieren“.
struct BuddyFigure: View {
    var pose: BuddyPose = .idle
    var size: CGFloat = 64
    var gesture = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lifted = false

    var body: some View {
        Image(pose.asset)
            .renderingMode(.original)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .scaleEffect(lifted ? 1.07 : 1, anchor: .bottom)
            .rotationEffect(.degrees(lifted ? -4 : 0), anchor: .bottom)
            .accessibilityHidden(true)
            .task {
                guard gesture, !reduceMotion, !Motion.isReduced else { return }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.55)) { lifted = true }
                try? await Task.sleep(for: .milliseconds(420))
                withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { lifted = false }
            }
    }
}

/// Thalia's app icon as a small rounded tile – 24 to 48 pt where a full figure is too much (the presence picker).
struct BuddyAvatar: View {
    var size: CGFloat = 32

    var body: some View {
        Image("ThaliaAvatar")
            .renderingMode(.original)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The handoff's BuddyCard: the figure beside a short title, one or two sentences and at most one action. The text
/// grows freely; at the accessibility text sizes the figure shrinks to 48 pt. Nothing at all with „Ruhig“.
struct BuddyCard<Actions: View>: View {
    var pose: BuddyPose = .idle
    let title: String
    let message: String
    var gesture = false
    var onDismiss: (() -> Void)? = nil
    @ViewBuilder var actions: () -> Actions

    @AppStorage(BuddyPresence.storageKey) private var presence: BuddyPresence = .compact
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if presence.showsBuddy {
            HStack(alignment: .top, spacing: Space.m) {
                BuddyFigure(pose: pose, size: typeSize.isAccessibilitySize ? 48 : presence.cardFigure, gesture: gesture)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(title)
                        .font(.cardTitle)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(message)
                        .font(.rowDetail)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    actions()
                        .padding(.top, Space.xxs)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let onDismiss {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, -Space.m)
                    .padding(.trailing, -Space.m)
                    .accessibilityLabel("Hinweis ausblenden")
                }
            }
            .accessibilityElement(children: .contain)
        }
    }
}

extension BuddyCard where Actions == EmptyView {
    init(pose: BuddyPose = .idle, title: String, message: String, gesture: Bool = false,
         onDismiss: (() -> Void)? = nil) {
        self.init(pose: pose, title: title, message: message, gesture: gesture, onDismiss: onDismiss) { EmptyView() }
    }
}

/// The buddy's sentences (handoff „07_MICROCOPY_DE“): du, short, concrete; no praise for its own sake, no word that
/// makes an unfinished week a failure, a gap stays a gap (never a zero).
enum BuddyText {
    /// An empty week, nothing planned before.
    static let firstWeek = "Wähle ein Ziel und einen kleinen Schritt für diese Woche."
    /// An empty week after a pause (the last plan is more than a week ago).
    static let reentry = "Deine Ziele bleiben da. Wir können die nächste Woche passend planen."
    /// An empty week right after a planned one.
    static let nextWeek = "Wir können den Wochenumfang mit deinen verfügbaren Tagen abgleichen."
    /// A day that was just closed – a confirmed save.
    static let dayClosedTitle = "Dein Tag ist abgeschlossen."
    static let dayClosedGood = "Dein Fortschritt ist erfasst."
    static let dayClosedOpen = "Dein Fortschritt ist erfasst. Was offen blieb, zählt nicht gegen dich."
    /// The week's reflection.
    static let weekTitle = "Was war diese Woche möglich?"
    static let weekMessage = "Was hat geholfen, was willst du anpassen? Überspringen geht auch."
    /// Settings.
    static let settingsFooter = "Thalia begleitet dich bei leeren Wochen, beim Abschließen und in der Tour. „Ruhig“ blendet die Figur und ihre Sätze aus – alle Funktionen bleiben."

    /// The sentence for an empty week: first plan, after a pause (the last plan is older than the week before the
    /// shown one – or before this one, for a week ahead), or the next week.
    static func emptyWeek(week: WeekKey, lastPlanned: WeekKey?, today: WeekKey) -> String {
        guard let lastPlanned else { return firstWeek }
        return lastPlanned < min(week, today).adding(weeks: -1) ? reentry : nextWeek
    }
}

/// „Thalia“ in Einstellungen → Darstellung: Voll / Kompakt / Ruhig.
struct BuddyPresencePicker: View {
    @AppStorage(BuddyPresence.storageKey) private var presence: BuddyPresence = .compact

    var body: some View {
        Picker(selection: $presence) {
            ForEach(BuddyPresence.allCases) { option in
                Text(option.title).tag(option)
            }
        } label: {
            Label {
                Text("Thalia")
            } icon: {
                BuddyAvatar(size: 24)
            }
        }
    }
}
