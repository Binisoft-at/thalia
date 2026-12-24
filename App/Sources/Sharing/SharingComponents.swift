import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 3 (A7): the small pieces every sharing screen uses – the scroll frame (cards on the paper canvas, like the AI
// planning screens), the error card with its one action, the status line, empty states, names in a sentence, the invite's
// message, a goal's colour by name. German, "du" form.

// MARK: - Frame

/// A sharing screen's frame: cards in a scroll view, at most 640 pt wide, on the paper canvas (as `WeekPlanningView`).
struct SharingScroll<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView {
            content
                .padding(Space.l)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .thaliaCanvas()
        .background(Color.surfaceBackground)
    }
}

/// A card's head: a title (a heading for VoiceOver) and an optional line under it.
struct SharingCardHead: View {
    let title: String
    var detail: String?

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(title)
                .font(.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A section's title above its cards ("Ich teile mit", "Geteilt mit mir").
struct SharingSectionTitle: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.sectionTitle)
            .foregroundStyle(Color.textSecondary)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, Space.xs)
    }
}

/// An empty state: a symbol, a short title and what to do.
struct SharingEmptyCard: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Brand.accent)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title)
                    .font(.rowTitle.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(text)
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Status and problems

/// Something that went wrong with a share as a calm card with one action ("Erneut versuchen" when it can help) – the
/// sharing's `AIErrorCard`.
struct SharingProblemCard: View {
    let problem: ShareProblem
    let retry: (() -> Void)?

    init(_ problem: ShareProblem, retry: (() -> Void)? = nil) {
        self.problem = problem
        self.retry = retry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label(problem.title, systemImage: "exclamationmark.icloud.fill")
                .font(.cardTitle)
                .foregroundStyle(Color.statusOrange)
                .fixedSize(horizontal: false, vertical: true)
            Text(problem.hint)
                .font(.rowDetail)
                .fixedSize(horizontal: false, vertical: true)
            if problem.canRetry, let retry {
                Button("Erneut versuchen", action: retry)
                    .thaliaSecondaryAction()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard(accent: Color.statusOrange)
        .accessibilityElement(children: .contain)
    }
}

/// "Zuletzt aktualisiert vor 5 Min." – with a small spinner while a run is going.
struct SharingStatusLine: View {
    let status: ShareStatus
    /// What a run in progress says ("Wird aktualisiert …", "Wird gesendet …").
    var working: String = "Wird aktualisiert …"

    var body: some View {
        HStack(spacing: Space.xs) {
            if status.isWorking {
                ProgressView()
                    .controlSize(.small)
            }
            Text(status.isWorking ? working : status.updateText())
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What a share shows and what stays, as two lists (`ShareScope.consentLines`): what the other person sees (an eye) and
/// „Bleibt bei dir“ (a lock, quieter) – so nothing that stays private reads as if it were visible.
struct ShareScopeLineList: View {
    let lines: ShareScopeLines
    /// "Was Sam sieht"; nil: no heading over the first list (a share's page has its own card head).
    var shownTitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            section(shownTitle, items: lines.shown, symbol: "eye", tint: Brand.accent, text: Color.primary)
            section("Bleibt bei dir", items: lines.kept, symbol: "lock.fill", tint: Color.textSecondary, text: Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func section(_ title: String?, items: [String], symbol: String, tint: Color, text: Color) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                if let title {
                    Text(title)
                        .font(.rowTitle.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(items, id: \.self) { (item: String) in
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Image(systemName: symbol)
                            .foregroundStyle(tint)
                            .accessibilityHidden(true)
                        Text(item)
                            .font(.rowDetail)
                            .foregroundStyle(text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

#if os(macOS)
/// The Mac has no pull to refresh: „Aktualisieren“ (⌘R) in the toolbar of the sharing screens.
struct SharingRefreshButton: View {
    let action: () async -> Void
    @State private var running = false

    var body: some View {
        Button {
            guard !running else { return }
            running = true
            Task { @MainActor in
                await action()
                running = false
            }
        } label: {
            Label("Aktualisieren", systemImage: "arrow.clockwise")
        }
        .keyboardShortcut("r", modifiers: .command)
        .disabled(running)
        .help("Aktualisieren (⌘R)")
    }
}
#endif

// MARK: - Texts

/// Names in a sentence: "Sam", "Sam und Kim", "Sam, Kim und Alex" ("Jemand" for a name left empty).
enum ShareNames {
    /// One line, single spaces (a label or a goal's title).
    static func clean(_ text: String) -> String {
        text.split(whereSeparator: { (character: Character) -> Bool in character.isWhitespace }).joined(separator: " ")
    }

    static func list(_ names: [String]) -> String {
        let shown: [String] = names.map { (name: String) -> String in ShareTexts.displayName(name) }
        guard shown.count > 1, let last = shown.last else { return shown.first ?? "" }
        return shown.dropLast().joined(separator: ", ") + " und " + last
    }
}

/// The texts that go out with an invite or a reminder (the share sheet) – the link inside, so "Einladung einsetzen"
/// finds it in the whole pasted message.
enum ShareInviteMessage {
    /// The share sheet's subject.
    static let subject = "Einladung zu Thalia"

    /// "Öffne den Link auf einem Gerät mit Thalia …" with the link.
    static func text(_ invite: ShareInvite) -> String {
        "Öffne den Link auf einem Gerät mit Thalia, dann siehst du meine Ziele und meine Woche:\n"
            + invite.link
            + "\n\nAntippen klappt nicht? Kopier diese Nachricht und setz sie in Thalia ein: Einstellungen → Teilen und Rechenschaft → Einladung einsetzen."
    }

    /// "Rückmeldung anfragen": a short reminder for `week`, the link at its end (for a person who isn't connected yet).
    static func feedbackRequest(_ invite: ShareInvite, week: WeekKey) -> String {
        let name: String = ShareTexts.displayName(invite.name)
        return "Magst du mir eine Rückmeldung zu \(week.label) geben? In Thalia: Geteilt mit mir → \(name) → Rückmeldung geben.\n\n"
            + "Noch nicht verbunden? Öffne diesen Link auf einem Gerät mit Thalia:\n" + invite.link
    }
}

// MARK: - Colours

/// A goal's colour by the name a snapshot carries (`ShareColors`); a name this build doesn't know takes the goal key's.
enum SharingColor {
    static func color(name: String, goalKey: String) -> Color {
        if let index = ShareColors.index(name: name), GoalPalette.colors.indices.contains(index) {
            return GoalPalette.colors[index]
        }
        return GoalPalette.color(goal: goalKey)
    }
}

/// A pasted or opened invite for `.sheet(item:)`.
struct SharePastedInvite: Identifiable {
    let id = UUID()
    let invite: ShareInvite
}

/// "Von Sam erhalten – übernehmen?": fetched feedback for a week that already has other answers – a preview of the
/// answers, „Übernehmen“ (secondary: the screen's primary action stays its own) and „Nicht übernehmen“.
struct ShareOfferCard: View {
    let offer: ShareFeedbackOffer
    let accept: () -> Void
    let dismiss: () -> Void

    private var lines: [String] {
        let texts: [String: String] = offer.feedback.questionTexts
        let ids: [String] = offer.feedback.answers.keys.sorted()
        return ids.compactMap { (id: String) -> String? in
            guard let answer = offer.feedback.answers[id], !answer.isEmpty else { return nil }
            let question: String = texts[id] ?? id
            return "\(question): \(answer.planAnswer.line)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label(offer.title, systemImage: "tray.and.arrow.down.fill")
                .font(.cardTitle)
                .foregroundStyle(Brand.accent)
                .fixedSize(horizontal: false, vertical: true)
            Text("Für \(offer.week.label) gibt es schon Antworten – „Übernehmen“ ersetzt sie.")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(lines.indices, id: \.self) { (index: Int) in
                Text(lines[index])
                    .font(.rowDetail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Space.m) {
                Button("Übernehmen", action: accept)
                    .thaliaSecondaryAction()
                Button("Nicht übernehmen", action: dismiss)
                    .buttonStyle(.borderless)
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
            }
            .padding(.top, Space.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard(accent: Brand.accent)
        .accessibilityElement(children: .contain)
    }
}
