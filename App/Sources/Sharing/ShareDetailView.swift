import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 3 (A7): one share this person started – who it is for, the way, the last update („Jetzt aktualisieren“ for
// a live share, the one primary action there; „Wochenbericht senden“ for a report share), the invite again, what is
// shared („Ändern“ republishes), the feedback received per week (each opens its answers), „Wochenbericht senden“ (text
// from `ShareReportText.text`, a PDF drawn only from its sections) and „Teilen beenden“ (asks first; deletes every record).

/// A share's page (pushed from „Teilen und Rechenschaft“).
struct ShareDetailView: View {
    let shareID: String
    @Environment(AppModel.self) private var app

    var body: some View {
        let share: OutgoingShare? = app.sharing.outgoingShare(id: shareID)
        SharingScroll {
            if let share {
                ShareDetailContent(share: share)
            } else {
                SharingEmptyCard(symbol: "questionmark.circle", title: "Nicht mehr da",
                                 text: "Diese Freigabe gibt es nicht mehr – vielleicht wurde sie auf einem anderen Gerät entfernt.")
            }
        }
        .navigationTitle(share.map { (shown: OutgoingShare) -> String in ShareTexts.displayName(shown.partnerLabel) } ?? SharingPage.title)
        .inlineNavigationTitle()
        .refreshable {
            await app.sharing.fetchFeedback(force: true)
        }
        #if os(macOS)
        // The Mac has no pull to refresh: „Aktualisieren“ (⌘R) fetches the feedback.
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                SharingRefreshButton {
                    await app.sharing.fetchFeedback(force: true)
                }
            }
        }
        #endif
    }
}

/// The cards of a share's page.
private struct ShareDetailContent: View {
    let share: OutgoingShare
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var editsScope = false
    @State private var showsInvite = false
    @State private var confirmsEnd = false
    @State private var reportWeek: WeekKey?

    private var name: String { ShareTexts.displayName(share.partnerLabel) }
    private var isLive: Bool { share.mode == .live }
    /// Kv13: „Rückmeldung per Link“ only – nothing of the week is shared.
    private var isFeedbackOnly: Bool { share.mode == .feedback }

    var body: some View {
        let status: ShareStatus = app.sharing.status(of: share)
        VStack(alignment: .leading, spacing: Space.l) {
            head(status)
            if let problem = status.problem {
                SharingProblemCard(problem) { publishNow() }
            }
            if share.isActive && isLive {
                inviteCard
            }
            if !isFeedbackOnly {
                scopeCard
            }
            // An ended share keeps the feedback it got – without the line that more can come.
            if share.isActive || !app.sharing.receivedFeedback(share).isEmpty {
                feedbackCard
            }
            if share.isActive && !isFeedbackOnly {
                reportCard
            }
            endCard
        }
        .sheet(isPresented: $editsScope) {
            ShareScopeSheet(share: share)
                .thaliaLocalSheet(app)
        }
        .sheet(isPresented: $showsInvite) {
            ShareInviteSheet(shareID: share.id)
                .thaliaLocalSheet(app)
        }
        .confirmationDialog("Teilen mit \(name) beenden?", isPresented: $confirmsEnd, titleVisibility: .visible) {
            Button("Teilen beenden", role: .destructive, action: end)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(endMessage)
        }
    }

    // MARK: Head

    private func head(_ status: ShareStatus) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .top, spacing: Space.m) {
                Image(systemName: share.isActive ? "person.crop.circle.fill" : "person.crop.circle.badge.xmark")
                    .font(.largeTitle)
                    .foregroundStyle(share.isActive ? Brand.accent : Color.textSecondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(name)
                        .font(.displayTitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(share.mode.label)
                        .font(.rowDetail)
                    Text(sinceText)
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                    if share.isActive && isLive {
                        SharingStatusLine(status: status)
                    }
                }
                Spacer(minLength: 0)
            }
            if !share.isReadable {
                Label("Mit einer neueren Thalia-Version geändert – hier wird nichts geteilt, bis du Thalia aktualisierst.",
                      systemImage: "exclamationmark.triangle")
                    .font(.rowDetail)
                    .foregroundStyle(Color.statusOrange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if share.isActive && isLive {
                Button(action: publishNow) {
                    Label("Jetzt aktualisieren", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .thaliaPrimaryAction()
                .disabled(status.isWorking || !share.publishes)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    /// "Seit 12. Dez. 2026" – "Beendet am 20. Dez. 2026" once ended.
    private var sinceText: String {
        let style: Date.FormatStyle = .dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "de_AT"))
        if let ended = share.endedAt { return "Beendet am " + ended.formatted(style) }
        return "Seit " + share.createdAt.formatted(style)
    }

    // MARK: Invite

    private var inviteCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SharingCardHead("Einladung", detail: "\(name) hat den Link noch nicht? Zeig den QR-Code oder schick den Link noch einmal.")
            Button {
                showsInvite = true
            } label: {
                Label("Einladung zeigen", systemImage: "qrcode")
            }
            .thaliaSecondaryAction()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    // MARK: Scope

    private var scopeCard: some View {
        let lines: ShareScopeLines = app.sharing.consentLines(share.scope, live: isLive)
        return VStack(alignment: .leading, spacing: Space.m) {
            SharingCardHead("Was geteilt wird")
            ShareScopeLineList(lines: lines)
            HStack(spacing: Space.m) {
                if share.isActive && share.isReadable {
                    Button {
                        editsScope = true
                    } label: {
                        Label("Ändern", systemImage: "slider.horizontal.3")
                    }
                    .thaliaSecondaryAction()
                }
                if share.isActive {
                    // What the other person sees, built here from this week – also with one Apple ID.
                    NavigationLink {
                        SharePreviewView(shareID: share.id)
                    } label: {
                        Label("So sieht es \(name)", systemImage: "eye")
                    }
                    .thaliaSecondaryAction()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    // MARK: Feedback

    private var feedbackCard: some View {
        let received: [ShareFeedback] = app.sharing.receivedFeedback(share)
        let offers: [ShareFeedbackOffer] = app.sharing.offers.filter { (offer: ShareFeedbackOffer) -> Bool in offer.shareID == share.id }
        return VStack(alignment: .leading, spacing: Space.m) {
            SharingCardHead("Rückmeldungen", detail: "Was \(name) dir zu deiner Woche schreibt – es steht auch bei „Woche mit Thalia planen“ im Schritt „Rückmeldung“.")
            if received.isEmpty && offers.isEmpty && share.isActive {
                Text(isLive ? "Noch keine Rückmeldung. \(name) kann sie in Thalia unter „Geteilt mit mir“ geben – oder über den Link unten im Browser."
                     : "Noch keine Rückmeldung. Schick \(name) den Link – die Antwort kommt als Link zurück, Thalia übernimmt sie beim Antippen.")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if share.isActive && share.isReadable {
                // Kv13: the questionnaire link for the week asked about (until Thursday the last one).
                let week: WeekKey = FeedbackLink.suggestedWeek(today: app.today)
                ShareLink(item: app.sharing.feedbackMessage(for: share, week: week), subject: Text("Rückmeldung zu \(week.label)")) {
                    Label("Link für \(week.label) schicken", systemImage: "paperplane")
                }
                .thaliaSecondaryAction()
            }
            ForEach(offers) { (offer: ShareFeedbackOffer) in
                ShareOfferCard(offer: offer, accept: { accept(offer) }, dismiss: { app.sharing.dismissOffer(offer) })
            }
            ForEach(received, id: \.fingerprint) { (feedback: ShareFeedback) in
                NavigationLink {
                    ShareReceivedFeedbackView(feedback: feedback)
                } label: {
                    ShareReceivedRow(feedback: feedback)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private func accept(_ offer: ShareFeedbackOffer) {
        app.sharing.acceptOffer(offer)
        app.toasts.show("Übernommen – steht jetzt bei \(offer.week.label)", symbol: "tray.and.arrow.down")
    }

    // MARK: Week report

    private var reportCard: some View {
        let thisWeek: WeekKey = app.today.week
        let lastWeek: WeekKey = thisWeek.adding(weeks: -1)
        let selection = Binding<WeekKey>(get: { reportWeek ?? thisWeek }, set: { reportWeek = $0 })
        return VStack(alignment: .leading, spacing: Space.m) {
            SharingCardHead("Wochenbericht senden",
                            detail: "Ein Text (und auf Wunsch ein PDF) mit genau dem, was du mit \(name) teilst – über das Teilen-Menü.")
            Picker("Woche", selection: selection) {
                Text("Diese Woche (\(thisWeek.label))").tag(thisWeek)
                Text("Letzte Woche (\(lastWeek.label))").tag(lastWeek)
            }
            .pickerStyle(.segmented)
            ShareReportActions(share: share, week: selection.wrappedValue, style: isLive ? .secondary : .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    // MARK: Ending

    @ViewBuilder
    private var endCard: some View {
        if share.isActive {
            VStack(alignment: .leading, spacing: Space.m) {
                SharingCardHead("Teilen beenden", detail: endMessage)
                Button(role: .destructive) {
                    confirmsEnd = true
                } label: {
                    Label("Teilen beenden", systemImage: "person.crop.circle.badge.xmark")
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .thaliaCard()
        } else {
            let status: ShareStatus = app.sharing.status(of: share)
            let pending: Bool = app.sharing.cleanUpPending(share)
            VStack(alignment: .leading, spacing: Space.m) {
                SharingCardHead("Beendet", detail: endedText(status: status, pending: pending))
                if pending && !status.isWorking && status.problem == nil {
                    // The clean-up hasn't run on this device yet (no problem card above to retry with).
                    Button("Jetzt löschen", action: publishNow)
                        .thaliaSecondaryAction()
                }
                Button {
                    app.sharing.removeEnded(share)
                    dismiss()
                } label: {
                    Label("Aus der Liste entfernen", systemImage: "trash")
                }
                .thaliaSecondaryAction()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .thaliaCard()
        }
    }

    /// What an ended share's card says – only after a clean-up without a problem that the person sees nothing any more.
    private func endedText(status: ShareStatus, pending: Bool) -> String {
        if isFeedbackOnly { return "Thalia übernimmt keine Antworten von \(name) mehr. Du kannst die Person aus der Liste nehmen." }
        guard isLive else { return "Thalia erinnert nicht mehr an den Bericht für \(name). Du kannst die Freigabe aus der Liste nehmen." }
        if status.isWorking {
            return "Thalia löscht gerade, was \(name) von dir gesehen hat."
        }
        if pending {
            return "Thalia löscht die Daten, sobald iCloud wieder erreichbar ist – bis dahin sieht \(name) noch den letzten Stand."
        }
        return "\(name) sieht nichts mehr von dir. Du kannst die Freigabe aus der Liste nehmen."
    }

    private var endMessage: String {
        if isFeedbackOnly {
            return "Antworten von \(name) über den Link übernimmt Thalia danach nicht mehr. Was schon da ist, bleibt."
        }
        if isLive {
            return "\(name) sieht danach nichts mehr. Thalia löscht alles, was dafür verschlüsselt in iCloud liegt."
        }
        return "Thalia erinnert dann beim Wochenabschluss nicht mehr an den Bericht für \(name)."
    }

    // MARK: Actions

    /// „Jetzt aktualisieren“ – no 10-minute wait. The demo and a build without iCloud say why nothing happens.
    private func publishNow() {
        let sharing: ShareService = app.sharing
        guard sharing.canPublish else {
            let demo: String = sharing.kind == .practice ? "In der Übung wird nichts geteilt." : "In der Demo wird nichts geteilt – alles bleibt auf diesem Gerät."
            let text: String = sharing.isDemo ? demo : ShareCloudError.unavailable.title
            app.toasts.show(text, symbol: "info.circle")
            return
        }
        let shown: OutgoingShare = share
        Task { @MainActor in
            await sharing.publish(shown, forced: true)
            guard sharing.status(of: shown).problem == nil else { return }
            if shown.isActive {
                app.toasts.show("Aktualisiert", symbol: "checkmark.icloud")
            } else if !sharing.cleanUpPending(shown) {
                app.toasts.show("Gelöscht – \(ShareTexts.displayName(shown.partnerLabel)) sieht nichts mehr", symbol: "checkmark.icloud")
            }
        }
    }

    private func end() {
        let sharing: ShareService = app.sharing
        let shown: OutgoingShare = share
        let label: String = name
        Task { @MainActor in
            await sharing.endShare(shown)
            // Only a clean-up without a problem means the other person sees nothing any more.
            let stored: OutgoingShare = sharing.outgoingShare(id: shown.id) ?? shown.ended(now: Date())
            if sharing.cleanUpPending(stored) {
                app.toasts.show("Beendet – Thalia löscht die Daten, sobald iCloud erreichbar ist", symbol: "icloud.slash")
            } else {
                app.toasts.show("Teilen mit \(label) beendet", symbol: "person.crop.circle.badge.xmark")
            }
        }
    }
}

// MARK: - Received feedback

/// A week's feedback in the list: the week, who sent it and when, how many answers.
private struct ShareReceivedRow: View {
    let feedback: ShareFeedback

    var body: some View {
        HStack(alignment: .center, spacing: Space.m) {
            Image(systemName: "text.bubble.fill")
                .foregroundStyle(Brand.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("\(feedback.week.label) · \(ShareTexts.displayName(feedback.fromName))")
                    .font(.rowTitle.weight(.semibold))
                Text("Gesendet \(SyncDevice.seenText(feedback.sentAt)) · \(answerCount)")
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
            }
            Spacer(minLength: Space.s)
            Image(systemName: "chevron.right")
                .font(.rowMeta.weight(.semibold))
                .foregroundStyle(Color.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var answerCount: String {
        let count: Int = feedback.answers.count
        return count == 1 ? "1 Antwort" : "\(count) Antworten"
    }
}

/// One week's feedback: every question with its answer (read only).
struct ShareReceivedFeedbackView: View {
    let feedback: ShareFeedback
    @Environment(AppModel.self) private var app

    /// The questions in the order of this person's „Rückmeldung“, others after them.
    private var questionIDs: [String] {
        let order: [String] = app.store.planSurvey(PlanSurvey.feedbackID).questions.map(\.id)
        return feedback.answers.keys.sorted { (a: String, b: String) -> Bool in
            let left: Int = order.firstIndex(of: a) ?? Int.max
            let right: Int = order.firstIndex(of: b) ?? Int.max
            if left != right { return left < right }
            return a < b
        }
    }

    var body: some View {
        SharingScroll {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(ShareTexts.feedbackReceived(feedback.fromName))
                        .font(.displayTitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(feedback.week.label) · gesendet \(SyncDevice.seenText(feedback.sentAt))")
                        .font(.rowDetail)
                        .foregroundStyle(Color.textSecondary)
                }
                // Kv13: waiting for „übernehmen?“ (the week has other answers) – also after an answer link.
                ForEach(offers) { (offer: ShareFeedbackOffer) in
                    ShareOfferCard(offer: offer, accept: {
                        app.sharing.acceptOffer(offer)
                        app.toasts.show("Übernommen – steht jetzt bei \(offer.week.label)", symbol: "tray.and.arrow.down")
                    }, dismiss: { app.sharing.dismissOffer(offer) })
                }
                if let counts = scoreLine {
                    Label(counts, systemImage: "chart.bar.fill")
                        .font(.rowDetail)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .thaliaCard(accent: Brand.accent)
                }
                ForEach(questionIDs, id: \.self) { (id: String) in
                    answerCard(id)
                }
                InfoNote("Steht auch bei „Woche mit Thalia planen“ im Schritt „Rückmeldung“.",
                         detail: "Steht auch bei „Woche mit Thalia planen“ im Schritt „Rückmeldung“. Hattest du für \(feedback.week.label) dort schon selbst etwas eingetragen, fragt Thalia, ob sie es übernehmen soll.",
                         symbol: "sparkles")
            }
        }
        .navigationTitle(feedback.week.label)
        .inlineNavigationTitle()
    }

    /// The offers of exactly this feedback.
    private var offers: [ShareFeedbackOffer] {
        app.sharing.offers.filter { (offer: ShareFeedbackOffer) -> Bool in offer.feedback.fingerprint == feedback.fingerprint }
    }

    /// Kv13: „Zählt für „Familie“: Rückmeldung 7,5/10 · zählt 50 %“ – when the questionnaire counts for a goal and the
    /// answers have a score.
    private var scoreLine: String? {
        let survey: PlanSurvey = app.store.planSurvey(PlanSurvey.feedbackID)
        guard !survey.scoreGoalKey.isEmpty else { return nil }
        var record = PlanSurveyAnswers(week: feedback.week, surveyID: PlanSurvey.feedbackID)
        for (id, answer) in feedback.answers { record.answers[id] = answer.planAnswer }
        guard let rating = FeedbackScore.goalRatings(survey: survey, answers: record)[survey.scoreGoalKey] else { return nil }
        let title: String = app.store.planningGoalRecords().first { $0.key == survey.scoreGoalKey }?.title ?? "Ziel \(survey.scoreGoalKey)"
        return "Zählt für „\(title)“: \(FeedbackScore.line(rating))"
    }

    private func answerCard(_ id: String) -> some View {
        let question: String = feedback.questionTexts[id] ?? id
        let answer: String = feedback.answers[id]?.planAnswer.line ?? ""
        return VStack(alignment: .leading, spacing: Space.s) {
            Text(question)
                .font(.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
            Text(answer)
                .font(.rowTitle)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
        .accessibilityElement(children: .combine)
    }
}
