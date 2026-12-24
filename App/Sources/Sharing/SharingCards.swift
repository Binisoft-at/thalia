import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 3 (A7): sharing where the week ends and the next one is planned –
//   • „Woche abschließen“: „Geteilt mit Sam: wird beim Abschließen aktualisiert“ and, for a week-report share,
//     „Wochenbericht senden“ (`CloseWeekShareSection`);
//   • „Woche mit Thalia planen“, step „Rückmeldung“: feedback stored from a shared week („Von Sam erhalten“), offers to
//     take over (they replace typed answers only when accepted), „Rückmeldung anfragen“ for each live share
//     (`WeekPlanningSharedFeedback`).

/// The sharing rows of „Woche abschließen“ (a Form section); nothing without shares, on the practice page or for a week
/// older than the shared ones.
struct CloseWeekShareSection: View {
    let week: WeekKey
    let closed: Bool
    @Environment(AppModel.self) private var app

    private var isShown: Bool {
        guard !app.isSandbox else { return false }
        let oldest: WeekKey = app.today.week.adding(weeks: -(SharePublishPlan.keptWeeks - 1))
        return week >= oldest && week <= app.today.week
    }

    var body: some View {
        let sharing: ShareService = app.sharing
        let live: [OutgoingShare] = sharing.liveShares
        let reports: [OutgoingShare] = sharing.reportShares
        if isShown && !(live.isEmpty && reports.isEmpty) {
            Section {
                if !live.isEmpty {
                    liveRow(live)
                }
                ForEach(reports, id: \.id) { (share: OutgoingShare) in
                    ShareReportActions(share: share, week: week, style: .row, version: closed ? "closed" : "open")
                }
            } header: {
                SectionHeader("Geteilt")
            } footer: {
                if !reports.isEmpty {
                    Text("Der Bericht zeigt nur, was du teilst – als Text oder PDF über das Teilen-Menü.")
                }
            }
        }
    }

    private func liveRow(_ shares: [OutgoingShare]) -> some View {
        let names: String = ShareNames.list(shares.map(\.partnerLabel))
        let problem: ShareProblem? = shares.lazy.compactMap { (share: OutgoingShare) -> ShareProblem? in app.sharing.status(of: share).problem }.first
        let working: Bool = shares.contains { (share: OutgoingShare) -> Bool in app.sharing.status(of: share).isWorking }
        return VStack(alignment: .leading, spacing: Space.xxs) {
            Label(closed ? "Geteilt mit \(names)" : "Geteilt mit \(names): wird beim Abschließen aktualisiert",
                  systemImage: "person.2")
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(problem.title + " – " + problem.hint)
                    .font(.rowMeta)
                    .foregroundStyle(Color.statusOrange)
                    .fixedSize(horizontal: false, vertical: true)
            } else if closed, let first = shares.first {
                Text(working ? "Wird aktualisiert …" : app.sharing.status(of: first).updateText())
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Step „Rückmeldung“ of the week planning: feedback received through a share for the week looked back on.
struct WeekPlanningSharedFeedback: View {
    let model: WeekPlanningModel
    @Environment(AppModel.self) private var app

    var body: some View {
        let sharing: ShareService = app.sharing
        let offers: [ShareFeedbackOffer] = sharing.pendingOffers(week: model.source)
        let live: [OutgoingShare] = sharing.liveShares
        VStack(alignment: .leading, spacing: Space.l) {
            if model.feedbackAnswers.source == .shared && model.feedbackAnswers.hasAnswers {
                receivedNote
            }
            ForEach(offers) { (offer: ShareFeedbackOffer) in
                ShareOfferCard(offer: offer, accept: { accept(offer) }, dismiss: { sharing.dismissOffer(offer) })
            }
            if !live.isEmpty && !app.isSandbox {
                requestCard(live)
            }
        }
        .task(id: model.source) {
            await fetch()
        }
    }

    /// „Von Sam erhalten“ – the answers below came through the share.
    private var receivedNote: some View {
        let name: String = ShareTexts.displayName(model.respondent)
        return Label {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(ShareTexts.feedbackReceived(name))
                    .font(.rowTitle.weight(.semibold))
                Text("Die Antworten unten hat \(name) in Thalia geschickt. Du kannst sie ändern.")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } icon: {
            Image(systemName: "tray.and.arrow.down.fill")
                .foregroundStyle(Brand.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard(accent: Brand.accent)
        .accessibilityElement(children: .combine)
    }

    /// „Rückmeldung anfragen“: a short message with the invite link to each person shared with live.
    private func requestCard(_ shares: [OutgoingShare]) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SharingCardHead("Rückmeldung anfragen",
                            detail: "Schick eine kurze Erinnerung – die Antworten kommen dann von selbst hierher.")
            ForEach(shares, id: \.id) { (share: OutgoingShare) in
                if let invite = share.invite {
                    ShareLink(item: ShareInviteMessage.feedbackRequest(invite, week: model.source),
                              subject: Text("Rückmeldung zu \(model.source.label)")) {
                        Label("\(ShareTexts.displayName(share.partnerLabel)) fragen", systemImage: "paperplane")
                    }
                    .thaliaSecondaryAction()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    // MARK: Actions

    /// Feedback that arrived in the meantime; a stored one shows at once (typed input is saved first).
    private func fetch() async {
        let sharing: ShareService = app.sharing
        guard !sharing.liveShares.isEmpty else { return }
        let store: TrackerStore = app.store
        let week: WeekKey = model.source
        let before: Date? = store.planSurveyAnswers(week: week, surveyID: PlanSurvey.feedbackID)?.modifiedAt
        await sharing.fetchFeedback(force: true)
        let after: Date? = store.planSurveyAnswers(week: week, surveyID: PlanSurvey.feedbackID)?.modifiedAt
        if before != after {
            model.reloadAll(store)
        }
    }

    /// „Übernehmen“: what is typed is saved first, so the undo brings it back.
    private func accept(_ offer: ShareFeedbackOffer) {
        let store: TrackerStore = app.store
        model.flush(store)
        app.sharing.acceptOffer(offer)
        model.reloadAll(store)
        app.toasts.show("Rückmeldung von \(offer.fromName) übernommen", symbol: "tray.and.arrow.down")
    }
}
