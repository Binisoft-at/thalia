import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 3 (A6): the sheets the routing and the launch screens open (`AppSheet.sharing`, `.shareInvite`,
// `.acceptInvite`, `.sharePartner`, `.shareFeedback`). Placeholders on top of `ShareService` until the screens package
// (A7) replaces them – only „Einladung annehmen“ already works (a link may arrive any time). German, "du" form.

/// „Teilen und Rechenschaft“ as a sheet (`AppSheet.sharing`; the Mac's Ablage menu, `-DemoScreen share-settings`).
struct SharingPageSheet: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SharingPlaceholder(title: "Teilen und Rechenschaft", lines: lines)
    }

    private var lines: [String] {
        let sharing: ShareService = app.sharing
        let mine: [String] = sharing.outgoing.map { (share: OutgoingShare) -> String in
            "Ich teile mit \(ShareTexts.displayName(share.partnerLabel)) · \(share.mode.label)"
        }
        let theirs: [String] = sharing.incoming.map { (share: IncomingShare) -> String in
            "Geteilt mit mir: \(sharing.ownerName(of: share))"
        }
        return mine + theirs
    }
}

/// „Person einladen“ (`AppSheet.shareInvite`): nil starts a new invite; a share's id shows its invite (QR code, link).
struct ShareInviteSheet: View {
    let shareID: String?
    @Environment(AppModel.self) private var app

    var body: some View {
        SharingPlaceholder(title: "Person einladen", lines: lines)
    }

    private var lines: [String] {
        guard let shareID, let share = app.sharing.outgoingShare(id: shareID) else { return [] }
        return ["Für \(ShareTexts.displayName(share.partnerLabel))"] + app.sharing.summaryLines(share.scope)
    }
}

/// „Einladung annehmen“ (`AppSheet.acceptInvite`, from a thalia://teilen link or pasted text): whose invite it is, that
/// the shared data stays on this device, the name feedback is signed with, „Annehmen“ / „Abbrechen“.
struct AcceptInviteSheet: View {
    let invite: ShareInvite
    @Environment(AppModel.self) private var app
    @State private var myName: String = ""
    @State private var preparedName = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Text(ShareTexts.inviteTitle(invite.name))
                        .font(.displayTitle)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(explanation)
                        .font(.rowDetail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    nameField
                    actions
                }
                .padding(Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Einladung annehmen")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { app.sheet = nil }
                }
            }
        }
        .thaliaSheetFrame(width: 480, height: 520)
        .onAppear { prepareName() }
    }

    private var check: ShareInviteCheck { app.sharing.check(invite) }

    private var explanation: String {
        switch check {
        case .own:
            return "Das ist deine eigene Einladung – schick sie der Person, mit der du teilen möchtest."
        case .following:
            return "Du siehst diese Ziele schon. " + ShareTexts.keptOnDevice
        case .new:
            return "Du siehst dann die geteilten Ziele und die laufende Woche und kannst eine Rückmeldung schicken. "
                + ShareTexts.keptOnDevice
        }
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Dein Name für Rückmeldungen")
                .font(.sectionTitle)
            TextField("Name (optional)", text: $myName)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Dein Name für Rückmeldungen")
        }
        .opacity(check == .own ? 0 : 1)
    }

    @ViewBuilder
    private var actions: some View {
        if check == .own {
            Button("Schließen") { app.sheet = nil }
                .thaliaSecondaryAction()
        } else {
            Button("Annehmen") { accept() }
                .thaliaPrimaryAction()
        }
    }

    private func prepareName() {
        guard !preparedName else { return }
        preparedName = true
        if case .following(let share) = check, !share.myName.isEmpty {
            myName = share.myName
        } else {
            myName = app.sharing.defaultOwnerName()
        }
    }

    private func accept() {
        let added: IncomingShare? = app.sharing.addInvite(invite, myName: myName)
        app.sheet = nil
        if added != nil {
            app.toasts.show("\(ShareTexts.displayName(invite.name)) hinzugefügt", symbol: "person.2")
        }
    }
}

/// The week a followed person shares (`AppSheet.sharePartner`, by the share's id = its token).
struct PartnerWeekSheet: View {
    let incomingID: String
    @Environment(AppModel.self) private var app

    var body: some View {
        SharingPlaceholder(title: title, lines: lines)
            .task {
                guard let share = app.sharing.incomingShare(id: incomingID) else { return }
                await app.sharing.refresh(share)
            }
    }

    private var title: String {
        guard let share = app.sharing.incomingShare(id: incomingID) else { return "Geteilt mit mir" }
        return app.sharing.ownerName(of: share)
    }

    private var lines: [String] {
        guard let share = app.sharing.incomingShare(id: incomingID) else { return [] }
        if app.sharing.isEnded(share) { return [ShareTexts.ended] }
        guard let snapshot = app.sharing.followedShare(share)?.snapshot() else { return [] }
        return [snapshot.title] + snapshot.categories.map { (category: SharedCategory) -> String in category.label }
    }
}

/// „Rückmeldung geben“ for a followed person's week (`AppSheet.shareFeedback`).
struct ShareFeedbackSheet: View {
    let incomingID: String
    let week: WeekKey
    @Environment(AppModel.self) private var app

    var body: some View {
        SharingPlaceholder(title: "Rückmeldung geben", lines: lines)
    }

    private var lines: [String] {
        guard let share = app.sharing.incomingShare(id: incomingID), let survey = app.sharing.survey(of: share) else { return [] }
        return [week.label] + survey.questions.map { (question: SharedSurvey.Question) -> String in question.text }
    }
}

/// The placeholders' frame: a title, a few lines, „Schließen“.
private struct SharingPlaceholder: View {
    let title: String
    let lines: [String]
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    ForEach(lines.indices, id: \.self) { (index: Int) in
                        Text(lines[index])
                            .font(.rowDetail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { app.sheet = nil }
                }
            }
        }
        .thaliaSheetFrame(width: 540, height: 640)
    }
}
