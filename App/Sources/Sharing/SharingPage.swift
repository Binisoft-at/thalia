import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 3 (A7): Einstellungen → „Teilen und Rechenschaft“ (`SettingsPage.sharing`; the Mac: the row in the settings
// tab „Ziele“, Ablage → „Teilen und Rechenschaft…“ as a sheet, `-DemoScreen share-settings`): „Ich teile mit“ (each
// share: name, way, what is shared, last update, feedback), „Person einladen“, „Geteilt mit mir“ (each followed person)
// and „Einladung einsetzen“ (PasteButton, which the system labels „Einsetzen“). Opening it fetches the other people's
// feedback and refreshes what is followed (at most every 15 minutes; pulling down forces both).

/// The page – pushed from Einstellungen (iPhone, iPad), inside the Mac's settings window, or in `SharingPageSheet`.
struct SharingPage: View {
    static let title = "Teilen und Rechenschaft"
    static let symbol = "person.2"

    @Environment(AppModel.self) private var app
    /// „Person einladen“ – a sheet on this page (never `app.sheet`: that would replace Einstellungen).
    @State private var invites = false
    /// „Einladung einsetzen“: the invite found in the pasted text.
    @State private var pasted: SharePastedInvite?
    /// Kv13: an answer link pasted there – what was taken.
    @State private var pastedAnswer: FeedbackAnswersItem?

    var body: some View {
        let sharing: ShareService = app.sharing
        SharingScroll {
            VStack(alignment: .leading, spacing: Space.xl) {
                intro
                if !sharing.isAvailable {
                    SharingEmptyCard(symbol: "icloud.slash", title: ShareCloudError.unavailable.title,
                                     text: "Live teilen und folgen braucht iCloud. Ein Wochenbericht per Nachricht geht trotzdem.")
                }
                mine(sharing)
                FeedbackLinkCard()
                inviteCard
                theirs(sharing)
                pasteCard
            }
        }
        .navigationTitle(SharingPage.title)
        .inlineNavigationTitle()
        .task { await load(force: false) }
        .refreshable { await load(force: true) }
        #if os(macOS)
        // The Mac has no pull to refresh: „Aktualisieren“ (⌘R).
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                SharingRefreshButton {
                    await load(force: true)
                }
            }
        }
        #endif
        .sheet(isPresented: $invites) {
            ShareInviteSheet(shareID: nil)
                .thaliaLocalSheet(app)
        }
        .sheet(item: $pasted) { (item: SharePastedInvite) in
            AcceptInviteSheet(invite: item.invite)
                .thaliaLocalSheet(app)
        }
        .sheet(item: $pastedAnswer) { (item: FeedbackAnswersItem) in
            FeedbackAnswersSheet(shareID: item.shareID, week: item.week)
                .thaliaLocalSheet(app)
        }
    }

    private var intro: some View {
        InfoNote("Teil deine Ziele mit Menschen, die dich begleiten.",
                 detail: "Teil deine Ziele mit Menschen, die dich begleiten. Sie sehen live in Thalia, was du in der Woche geschafft hast und was nicht – oder bekommen einen Wochenbericht per Nachricht. Was geteilt wird, wählst du für jede Person. Reflexionen, Antworten und Werte aus Apple Health bleiben immer bei dir.",
                 symbol: SharingPage.symbol)
    }

    // MARK: Ich teile mit

    @ViewBuilder
    private func mine(_ sharing: ShareService) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SharingSectionTitle("Ich teile mit")
            if sharing.outgoing.isEmpty {
                SharingEmptyCard(symbol: "person.badge.plus", title: "Noch mit niemandem geteilt",
                                 text: "Lad eine Person ein – sie sieht deine Woche in ihrem Thalia oder bekommt einen Bericht per Nachricht.")
            } else {
                ForEach(sharing.outgoing, id: \.id) { (share: OutgoingShare) in
                    NavigationLink {
                        ShareDetailView(shareID: share.id)
                    } label: {
                        ShareOutgoingRow(share: share)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var inviteCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SharingCardHead("Person einladen",
                            detail: "Du wählst, was die Person sieht. Erst „Teilen starten“ legt etwas an.")
            Button {
                invites = true
            } label: {
                Label("Person einladen", systemImage: "person.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    // MARK: Geteilt mit mir

    @ViewBuilder
    private func theirs(_ sharing: ShareService) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SharingSectionTitle("Geteilt mit mir")
            if sharing.incoming.isEmpty {
                SharingEmptyCard(symbol: "person.2", title: "Noch niemand teilt mit dir",
                                 text: "Schickt dir jemand einen Thalia-Link, tipp ihn an – oder kopier die Nachricht und setz sie unten ein.")
            } else {
                ForEach(sharing.incoming, id: \.id) { (share: IncomingShare) in
                    NavigationLink {
                        PartnerWeekView(incomingID: share.id)
                    } label: {
                        ShareIncomingRow(share: share)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var pasteCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SharingCardHead("Einladung einsetzen",
                            detail: "Kopier die Nachricht mit dem Thalia-Link – eine Einladung oder eine Rückmeldung – und setz sie hier ein. Der Rest stört nicht.")
            PasteButton(payloadType: String.self) { (strings: [String]) in
                let text: String = strings.joined(separator: "\n")
                Task { @MainActor in
                    takePasted(text)
                }
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.capsule)
            .accessibilityLabel("Einladung einsetzen")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    // MARK: Actions

    private func takePasted(_ text: String) {
        // Kv13: an answer of „Rückmeldung per Link“ is taken at once; what was taken opens.
        if let answer = FeedbackLink.findAnswer(in: text) {
            let result: FeedbackLinkImport = app.sharing.importAnswer(answer)
            app.toasts.show(result.message, symbol: result.symbol)
            if let shown = result.shown { pastedAnswer = FeedbackAnswersItem(shareID: shown.shareID, week: shown.week) }
            return
        }
        guard let invite = ShareInvite.find(in: text) else {
            app.toasts.show("Kein gültiger Thalia-Link gefunden – \(ShareError.invalidInvite.hint)", symbol: "link")
            return
        }
        pasted = SharePastedInvite(invite: invite)
    }

    /// The feedback of the people this person shares with (every opening) and what is followed (at most every 15 minutes
    /// unless pulled down).
    private func load(force: Bool) async {
        let sharing: ShareService = app.sharing
        sharing.reload()
        await sharing.fetchFeedback(force: true)
        await sharing.refreshIncoming(force: force)
    }
}

// MARK: - Rows

/// One share this person started: the other person's name, the way, what is shared, the last update, new feedback.
struct ShareOutgoingRow: View {
    let share: OutgoingShare
    @Environment(AppModel.self) private var app

    var body: some View {
        let sharing: ShareService = app.sharing
        let status: ShareStatus = sharing.status(of: share)
        let feedback: Int = sharing.receivedFeedback(share).count
        let offers: Int = sharing.offers.filter { (offer: ShareFeedbackOffer) -> Bool in offer.shareID == share.id }.count
        // Centred and with the filled symbol, as the rows under „Geteilt mit mir“.
        HStack(alignment: .center, spacing: Space.m) {
            Image(systemName: share.isActive ? "person.crop.circle.fill" : "person.crop.circle.badge.xmark")
                .font(.title2)
                .foregroundStyle(share.isActive ? Brand.accent : Color.textSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(ShareTexts.displayName(share.partnerLabel))
                    .font(.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                Text(share.isActive ? share.mode.label : "Beendet")
                    .font(.rowDetail)
                    .foregroundStyle(share.isActive ? Color.primary : Color.textSecondary)
                if share.mode != .feedback {
                    Text(scopeLine(sharing))
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                stateLine(status)
                if feedback + offers > 0 {
                    StatusPill(feedbackText(feedback + offers), tint: StatusTint(kind: .onPlan))
                        .padding(.top, Space.xxs)
                }
            }
            Spacer(minLength: Space.s)
            Image(systemName: "chevron.right")
                .font(.rowMeta.weight(.semibold))
                .foregroundStyle(Color.textTertiary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// "Alle Jahresziele", "Ziele: Gesund leben, Lernen".
    private func scopeLine(_ sharing: ShareService) -> String {
        sharing.summaryLines(share.scope).first ?? ""
    }

    @ViewBuilder
    private func stateLine(_ status: ShareStatus) -> some View {
        if let problem = status.problem {
            Label(problem.title, systemImage: "exclamationmark.icloud")
                .font(.rowMeta)
                .foregroundStyle(Color.statusOrange)
                .fixedSize(horizontal: false, vertical: true)
        } else if share.isActive, share.mode == .live {
            SharingStatusLine(status: status)
        } else if share.isActive {
            Text(share.mode == .feedback ? "Sieht nichts von deiner Woche – nur deine Fragen." : "Du schickst den Bericht selbst.")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
        }
    }

    private func feedbackText(_ count: Int) -> String {
        count == 1 ? "1 Rückmeldung" : "\(count) Rückmeldungen"
    }
}

/// One person this person follows: their name, the running week with its score, the last update – or "Geteilt beendet".
struct ShareIncomingRow: View {
    let share: IncomingShare
    @Environment(AppModel.self) private var app

    var body: some View {
        let sharing: ShareService = app.sharing
        let status: ShareStatus = sharing.status(of: share)
        let snapshot: SharedWeekSnapshot? = sharing.followedShare(share)?.snapshot()
        let ended: Bool = sharing.isEnded(share)
        HStack(alignment: .center, spacing: Space.m) {
            Image(systemName: ended ? "person.crop.circle.badge.xmark" : "person.crop.circle.fill")
                .font(.title2)
                .foregroundStyle(ended ? Color.textSecondary : Brand.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(sharing.ownerName(of: share))
                    .font(.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                if ended {
                    Text(ShareTexts.ended)
                        .font(.rowDetail)
                        .foregroundStyle(Color.textSecondary)
                } else if let snapshot {
                    Text(snapshot.title)
                        .font(.rowDetail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let problem = status.problem {
                    Label(problem.title, systemImage: "exclamationmark.icloud")
                        .font(.rowMeta)
                        .foregroundStyle(Color.statusOrange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !ended, let snapshot {
                    // When the owner uploaded it, not when this device fetched it.
                    PartnerUpdateLine(snapshot: snapshot, status: status)
                } else {
                    SharingStatusLine(status: status)
                }
            }
            Spacer(minLength: Space.s)
            if !ended, let snapshot {
                ScoreRing(score: snapshot.score, size: 52, lineWidth: 5)
            }
            Image(systemName: "chevron.right")
                .font(.rowMeta.weight(.semibold))
                .foregroundStyle(Color.textTertiary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
