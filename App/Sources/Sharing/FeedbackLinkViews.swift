import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv13: „Rückmeldung per Link“ – the other person answers this person's „Rückmeldung“ questions in the browser, no app
// and no account (`FeedbackLink`, pages in docs/r and docs/a):
//   • `FeedbackLinkCard` on „Teilen und Rechenschaft“: the week asked about, each person with „beantwortet“ / „noch
//     offen“, „Link schicken“ (a message with the questionnaire link), their answers, „Person hinzufügen“ (a share that
//     shares nothing, `OutgoingShare.Mode.feedback`) and what the answers count for („Zählt für Familie · 50 %“);
//   • `FeedbackAnswersSheet`: what a person answered for a week – it opens after an answer link (`AppModel
//     .openFeedbackAnswer`, `-DemoScreen feedback-answers`);
//   • `FeedbackPersonSheet`: „Person hinzufügen“.

/// The card on „Teilen und Rechenschaft“.
struct FeedbackLinkCard: View {
    @Environment(AppModel.self) private var app
    @State private var addsPerson = false
    @State private var editsQuestions = false
    @State private var chosenWeek: WeekKey?

    private var suggested: WeekKey { FeedbackLink.suggestedWeek(today: app.today) }

    var body: some View {
        let sharing: ShareService = app.sharing
        let shares: [OutgoingShare] = sharing.feedbackLinkShares
        let week: WeekKey = chosenWeek ?? suggested
        VStack(alignment: .leading, spacing: Space.m) {
            SharingCardHead("Rückmeldung per Link",
                            detail: "Die Person beantwortet deine Fragen im Browser – ohne App und ohne Konto. Ihre Antwort kommt als Link zurück: antippen, und Thalia übernimmt sie.")
            weekPicker(week)
            ForEach(shares, id: \.id) { (share: OutgoingShare) in
                FeedbackLinkRow(share: share, week: week)
            }
            if !app.isSandbox {
                Button {
                    addsPerson = true
                } label: {
                    Label("Person hinzufügen", systemImage: "person.badge.plus")
                        .frame(maxWidth: shares.isEmpty ? .infinity : nil)
                }
                .modifier(FeedbackAddButtonStyle(primary: shares.isEmpty))
            }
            scoreLine
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
        .sheet(isPresented: $addsPerson) {
            FeedbackPersonSheet()
                .thaliaLocalSheet(app)
        }
        .sheet(isPresented: $editsQuestions) {
            PlanSurveyEditor(survey: app.store.planSurvey(PlanSurvey.feedbackID), goals: app.store.planningGoalRecords()) { edited in
                app.store.savePlanSurvey(edited)
            }
            .thaliaLocalSheet(app)
        }
    }

    /// „Für KW 2“ – the week just closed until Thursday, from Friday the running one; the other can be picked.
    private func weekPicker(_ week: WeekKey) -> some View {
        let thisWeek: WeekKey = app.today.week
        let lastWeek: WeekKey = thisWeek.adding(weeks: -1)
        let selection = Binding<WeekKey>(get: { week }, set: { chosenWeek = $0 })
        return Picker("Woche", selection: selection) {
            Text("Diese Woche (\(thisWeek.label))").tag(thisWeek)
            Text("Letzte Woche (\(lastWeek.label))").tag(lastWeek)
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Woche, um die es geht")
    }

    /// „Fragen: 7 · zählt zu 50 % für Familie“ with „Fragen bearbeiten“.
    private var scoreLine: some View {
        let survey: PlanSurvey = app.store.planSurvey(PlanSurvey.feedbackID)
        let goal: GoalRecord? = app.store.planningGoalRecords().first { $0.key == survey.scoreGoalKey }
        let counts: String = goal.map { (shown: GoalRecord) -> String in
            "zählt zu \(FeedbackScore.shareText(survey.scoreShare)) in die Wochennote von „\(shown.title)“"
        } ?? "zählt in keine Wochennote"
        return VStack(alignment: .leading, spacing: Space.s) {
            Divider()
            Label {
                Text("\(survey.questions.count == 1 ? "1 Frage" : "\(survey.questions.count) Fragen") · \(counts)")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "list.bullet.rectangle")
                    .foregroundStyle(Brand.accent)
            }
            .font(.rowDetail)
            Button {
                editsQuestions = true
            } label: {
                Label("Fragen und Wertung bearbeiten", systemImage: "slider.horizontal.3")
            }
            .thaliaSecondaryAction()
            .disabled(app.isSandbox)
        }
    }
}

/// „Person hinzufügen“ is the card's main action while nobody is listed.
private struct FeedbackAddButtonStyle: ViewModifier {
    let primary: Bool

    func body(content: Content) -> some View {
        if primary {
            content.thaliaPrimaryAction()
        } else {
            content.thaliaSecondaryAction()
        }
    }
}

/// One person: „KW 2 beantwortet“ / „KW 2 noch offen“, „Link schicken“ and their answers.
struct FeedbackLinkRow: View {
    let share: OutgoingShare
    let week: WeekKey
    @Environment(AppModel.self) private var app
    @State private var showsAnswers = false

    var body: some View {
        let sharing: ShareService = app.sharing
        let name: String = ShareTexts.displayName(share.partnerLabel)
        let answered: Bool = sharing.hasAnswered(share, week: week)
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .center, spacing: Space.m) {
                Image(systemName: answered ? "checkmark.bubble.fill" : "bubble.left")
                    .font(.title3)
                    .foregroundStyle(answered ? StatusTint(kind: .reached).color : Color.textSecondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(name)
                        .font(.rowTitle.weight(.semibold))
                    Text(share.mode.label)
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer(minLength: Space.s)
                StatusPill(answered ? "\(week.label) beantwortet" : "\(week.label) noch offen",
                           tint: StatusTint(kind: answered ? .reached : .behind))
            }
            HStack(spacing: Space.m) {
                ShareLink(item: sharing.feedbackMessage(for: share, week: week),
                          subject: Text("Rückmeldung zu \(week.label)")) {
                    Label(answered ? "Noch einmal schicken" : "Link schicken", systemImage: "paperplane")
                }
                .thaliaSecondaryAction()
                if answered {
                    Button {
                        showsAnswers = true
                    } label: {
                        Label("Antworten", systemImage: "text.bubble")
                    }
                    .thaliaSecondaryAction()
                }
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
        .sheet(isPresented: $showsAnswers) {
            FeedbackAnswersSheet(shareID: share.id, week: week)
                .thaliaLocalSheet(app)
        }
    }
}

/// A week's answers of one person to show (a pasted answer link).
struct FeedbackAnswersItem: Identifiable {
    let shareID: String
    let week: WeekKey

    var id: String { shareID + "." + week.string }
}

/// What a person answered for a week – after an answer link, or from „Antworten“.
struct FeedbackAnswersSheet: View {
    let shareID: String
    let week: WeekKey
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton { dismiss() }
                    }
                }
        }
        .thaliaSheetFrame(width: 600, height: 760)
    }

    @ViewBuilder
    private var content: some View {
        let sharing: ShareService = app.sharing
        if let share = sharing.outgoingShare(id: shareID), let feedback = sharing.feedback(share, week: week) {
            ShareReceivedFeedbackView(feedback: feedback)
        } else {
            SharingScroll {
                SharingEmptyCard(symbol: "text.bubble", title: "Keine Antworten",
                                 text: "Für \(week.label) ist von dieser Person nichts da – vielleicht auf einem anderen Gerät entfernt.")
            }
            .navigationTitle(week.label)
            .inlineNavigationTitle()
        }
    }
}

/// „Person hinzufügen“ of „Rückmeldung per Link“: who answers, and the name the questionnaire greets with.
struct FeedbackPersonSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var partner = ""
    @State private var ownerName = ""

    private var cleanPartner: String { ShareInvite.cleanName(partner) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, z. B. Sam", text: $partner)
                } header: {
                    SectionHeader("Wer gibt dir Rückmeldung?")
                } footer: {
                    Text("So heißt die Person in Thalia. Ihre Antworten stehen unter diesem Namen – den Namen, den sie selbst wählt, übernimmt Thalia nicht.")
                }
                Section {
                    TextField("Dein Name", text: $ownerName)
                } header: {
                    SectionHeader("Dein Name im Fragebogen")
                } footer: {
                    Text("Steht oben im Fragebogen: „Rückmeldung für \(ShareInvite.cleanName(ownerName).isEmpty ? "dich" : ShareInvite.cleanName(ownerName))“.")
                }
                Section {
                    Label("Die Person sieht nur deine Fragen und deinen Namen – nichts von deiner Woche.", systemImage: "eye.slash")
                    Label("Ihre Antworten sind verschlüsselt; nur deine Thalia kann sie lesen.", systemImage: "lock")
                }
                .font(.rowDetail)
            }
            .formStyle(.grouped)
            .navigationTitle("Person hinzufügen")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: !cleanPartner.isEmpty) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hinzufügen", action: add)
                        .disabled(cleanPartner.isEmpty)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .thaliaSheetFrame(width: 520, height: 560)
        .onAppear {
            if ownerName.isEmpty { ownerName = app.sharing.defaultOwnerName() }
        }
    }

    private func add() {
        guard !cleanPartner.isEmpty else { return }
        app.sharing.startFeedbackShare(partnerLabel: cleanPartner, ownerName: ownerName)
        app.toasts.show("\(cleanPartner) hinzugefügt – schick jetzt den Link", symbol: "person.badge.plus")
        dismiss()
    }
}
