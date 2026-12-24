import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 3: the sheets the routing and the launch screens open (`AppSheet.sharing`, `.shareInvite`, `.acceptInvite`,
// `.sharePartner`, `.shareFeedback`) – each a navigation stack around its screen (A7), closed with the sheet's own
// dismiss, so the same views also work as local sheets inside Einstellungen. German, "du" form.

/// „Teilen und Rechenschaft“ as a sheet (`AppSheet.sharing`: the Mac's Ablage menu and its settings tab „Ziele“,
/// `-DemoScreen share-settings` on the Mac).
struct SharingPageSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SharingPage()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton { dismiss() }
                    }
                }
        }
        .thaliaSheetFrame(width: 640, height: 820)
    }
}

/// The week a followed person shares (`AppSheet.sharePartner`, by the share's id = its token: the Mac sidebar, Today's
/// ⋯, `-DemoScreen share-partner`).
struct PartnerWeekSheet: View {
    let incomingID: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PartnerWeekView(incomingID: incomingID)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton { dismiss() }
                    }
                }
        }
        .thaliaSheetFrame(width: 640, height: 820)
    }
}

/// „Rückmeldung geben“ for a followed person's week (`AppSheet.shareFeedback`, `-DemoScreen share-feedback`).
struct ShareFeedbackSheet: View {
    let incomingID: String
    let week: WeekKey
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ShareFeedbackForm(incomingID: incomingID, week: week)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton { dismiss() }
                    }
                }
        }
        .thaliaSheetFrame(width: 600, height: 800)
    }
}

/// One of this person's shares as a sheet (`AppSheet.shareDetail`, `-DemoScreen share-detail`).
struct ShareDetailSheet: View {
    let shareID: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ShareDetailView(shareID: shareID)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton { dismiss() }
                    }
                }
        }
        .thaliaSheetFrame(width: 640, height: 820)
    }
}

/// „Einladung annehmen“ (`AppSheet.acceptInvite` from a thalia://teilen link, or a local sheet after „Einladung
/// einsetzen“): whose invite it is, that the shared data stays on this device, the name feedback is signed with,
/// „Annehmen“ / „Abbrechen“. `opensWeek`: after „Annehmen“ the person's week opens (the app's sheet; a local sheet
/// returns to its page, which lists the person).
struct AcceptInviteSheet: View {
    let invite: ShareInvite
    var opensWeek: Bool = false
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var myName: String = ""
    @State private var preparedName = false

    var body: some View {
        if app.isSandbox {
            PracticeUnavailableView()
        } else {
            NavigationStack {
                SharingScroll {
                    VStack(alignment: .leading, spacing: Space.l) {
                        head
                        if check == .own {
                            ownPreview
                        } else if !app.sharing.isAvailable {
                            // A store without iCloud in this launch: following can't fetch anything (no endless spinner).
                            SharingEmptyCard(symbol: "icloud.slash", title: ShareCloudError.unavailable.title,
                                             text: "Folgen braucht iCloud. Prüf, ob dieses Gerät bei iCloud angemeldet ist, und öffne den Link dann noch einmal.")
                        } else {
                            nameCard
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    actions
                }
                .navigationTitle("Einladung annehmen")
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Abbrechen") { dismiss() }
                    }
                }
            }
            .thaliaSheetFrame(width: 520, height: 580)
            .onAppear { prepareName() }
        }
    }

    private var check: ShareInviteCheck { app.sharing.check(invite) }

    private var head: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Image(systemName: check == .own ? "person.crop.circle.badge.exclamationmark" : "person.2.fill")
                .font(.largeTitle)
                .foregroundStyle(Brand.accent)
                .accessibilityHidden(true)
            Text(check == .own ? "Deine eigene Einladung" : ShareTexts.inviteTitle(invite.name))
                .font(.displayTitle)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(explanation)
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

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

    /// One's own link (one Apple ID on iPhone and Mac): what the other person sees, as a preview.
    @ViewBuilder
    private var ownPreview: some View {
        if let own = app.sharing.ownShare(token: invite.token), own.isActive, own.mode == .live {
            NavigationLink {
                SharePreviewView(shareID: own.id)
            } label: {
                Label("Vorschau ansehen", systemImage: "eye")
            }
            .thaliaSecondaryAction()
        }
    }

    private var nameCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Dein Name für Rückmeldungen")
                .font(.eyebrow)
                .foregroundStyle(Color.textSecondary)
            TextField("Name (optional)", text: $myName, prompt: Text("z. B. Sam"))
                .font(.rowTitle)
                .textFieldStyle(.plain)
                .frame(minHeight: 32)
                .accessibilityLabel("Dein Name für Rückmeldungen")
            Text("Steht bei deinen Rückmeldungen. Leer: „Jemand“.")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private var actions: some View {
        Group {
            if check == .own {
                Button("Schließen") { dismiss() }
                    .thaliaSecondaryAction()
                    .controlSize(.large)
            } else {
                Button(action: accept) {
                    Text("Annehmen")
                        .frame(maxWidth: .infinity)
                }
                .thaliaPrimaryAction()
                .keyboardShortcut(.defaultAction)
                .disabled(!app.sharing.isAvailable)
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity)
        .background(.bar)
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
        guard let added else {
            dismiss()
            return
        }
        app.toasts.show("\(ShareTexts.displayName(invite.name)) hinzugefügt", symbol: "person.2")
        if opensWeek {
            // Replaces this sheet: the person's week right away.
            app.sheet = .sharePartner(added.id)
        } else {
            dismiss()
        }
    }
}
