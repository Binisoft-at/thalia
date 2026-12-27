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

/// Step „Rückmeldung“ of the week planning: feedback received through a share for the week looked back on. Inserted only
/// when it shows something (`hasContent`) – an empty one would add a gap; the fetch runs on the step itself
/// (`WeekPlanningSharedFeedback.fetch`).
struct WeekPlanningSharedFeedback: View {
    let model: WeekPlanningModel
    @Environment(AppModel.self) private var app

    var body: some View {
        let sharing: ShareService = app.sharing
        let offers: [ShareFeedbackOffer] = sharing.pendingOffers(week: model.source)
        let asked: [OutgoingShare] = WeekPlanningSharedFeedback.sharesToAsk(app: app, week: model.source)
        VStack(alignment: .leading, spacing: Space.l) {
            if WeekPlanningSharedFeedback.showsReceived(model) {
                receivedNote
            }
            ForEach(offers) { (offer: ShareFeedbackOffer) in
                ShareOfferCard(offer: offer, accept: { accept(offer) }, dismiss: { sharing.dismissOffer(offer) })
            }
            if !asked.isEmpty {
                requestCard(asked)
            }
        }
    }

    /// Whether anything shows: a received note, an offer, a person to ask.
    static func hasContent(app: AppModel, model: WeekPlanningModel) -> Bool {
        showsReceived(model) || !app.sharing.pendingOffers(week: model.source).isEmpty
            || !sharesToAsk(app: app, week: model.source).isEmpty
    }

    /// The answers in the step came through a share and are unchanged.
    static func showsReceived(_ model: WeekPlanningModel) -> Bool {
        model.feedbackAnswers.source == .shared && model.feedbackAnswers.hasAnswers
    }

    /// The people (live, week report or „Rückmeldung per Link“) who haven't answered for `week` yet – never on the practice
    /// page. Kv13: each gets the questionnaire link (answered in the browser, no app needed).
    static func sharesToAsk(app: AppModel, week: WeekKey) -> [OutgoingShare] {
        guard !app.isSandbox else { return [] }
        let sharing: ShareService = app.sharing
        return sharing.feedbackLinkShares.filter { (share: OutgoingShare) -> Bool in !sharing.hasAnswered(share, week: week) }
    }

    /// „Von Sam erhalten“ – the answers below came through the share.
    private var receivedNote: some View {
        let name: String = ShareTexts.displayName(model.respondent)
        return Label {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(ShareTexts.feedbackReceived(name))
                    .font(.rowTitle.weight(.semibold))
                // As `ShareFeedback.merge`: untouched answers are replaced by newer ones, edited ones only get the offer
                // (`ShareOfferCard`, same wording).
                Text("Die Antworten unten hat \(name) in Thalia geschickt. Neuere Antworten von \(name) ersetzen sie – hast du etwas geändert, fragt Thalia vorher: „\(ShareTexts.feedbackOffer(name))“")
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

    /// „Rückmeldung anfragen“: a short message with the questionnaire link to each person who hasn't answered (Kv13 – the
    /// answer comes back as a link; a live share's person can still answer in Thalia too).
    private func requestCard(_ shares: [OutgoingShare]) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SharingCardHead("Rückmeldung anfragen",
                            detail: "Schick den Link – die Person antwortet im Browser in zwei Minuten. Tippst du ihre Antwort an, steht sie hier.")
            ForEach(shares, id: \.id) { (share: OutgoingShare) in
                ShareLink(item: app.sharing.feedbackMessage(for: share, week: model.source),
                          subject: Text("Rückmeldung zu \(model.source.label)")) {
                    Label("\(ShareTexts.displayName(share.partnerLabel)) fragen", systemImage: "paperplane")
                }
                .thaliaSecondaryAction()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    // MARK: Actions

    /// Feedback that arrived in the meantime; a stored one shows at once (typed input is saved first). Runs on the step
    /// (also while nothing of this view shows).
    static func fetch(app: AppModel, model: WeekPlanningModel) async {
        let sharing: ShareService = app.sharing
        guard !sharing.liveShares.isEmpty else { return }
        // (Answers per link are stored when the link is opened – nothing to fetch for them.)
        let store: TrackerStore = app.store
        let week: WeekKey = model.source
        // Typed answers are saved first (as this person's own, `takeAsOwn`): a feedback arriving now is offered, never
        // stored over them, and the reload below loses nothing.
        model.flush(store)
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
