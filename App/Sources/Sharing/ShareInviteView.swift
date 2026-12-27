import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import BinisoftKit
import ThaliaCore

// Kv12 wave 3 (A7): „Person einladen“ (`AppSheet.shareInvite`, or a sheet on the sharing page) in three steps:
//   1. who (a label only), the name the other person sees, what is shared (`ShareScopeEditor`: every goal or a
//      selection by goal key, item names, notes, measures, PH totals) and the way (live in Thalia / week report);
//   2. consent: what is shared and the promises (`ShareTexts.consent`) – only „Teilen starten“ creates anything
//      (`ShareService.startShare`, the one way a share comes into being);
//   3. the invite: the QR code (CoreImage), the link with a short text through the share sheet, „Link kopieren“ – for a
//      week report „Wochenbericht senden“ instead. A share's id opens this step right away (`-DemoScreen share-invite`).
// Never on the tour's practice page (`PracticeUnavailableView`).

/// „Person einladen“: nil a new invite, a share's id its invite (QR code, link).
struct ShareInviteSheet: View {
    let shareID: String?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if app.isSandbox {
            PracticeUnavailableView()
        } else {
            NavigationStack {
                ShareInviteFlow(shareID: shareID) { dismiss() }
            }
            .thaliaSheetFrame(width: 600, height: 800)
        }
    }
}

/// Where „Person einladen“ stands.
private enum ShareInviteStep: Equatable {
    case setup
    case consent
    /// The share's id.
    case invite(String)
}

/// The three steps of „Person einladen“.
struct ShareInviteFlow: View {
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @State private var step: ShareInviteStep
    @State private var partner = ""
    @State private var ownerName = ""
    @State private var scope = ShareScope()
    @State private var mode: OutgoingShare.Mode = .live
    @State private var goals: [GoalRecord] = []
    @State private var prepared = false
    @FocusState private var focusedField: String?

    init(shareID: String?, close: @escaping () -> Void) {
        self.close = close
        let first: ShareInviteStep = shareID.map { (id: String) -> ShareInviteStep in ShareInviteStep.invite(id) } ?? ShareInviteStep.setup
        _step = State(initialValue: first)
    }

    var body: some View {
        SharingScroll {
            content
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            bar
        }
        .navigationTitle(title)
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if isInviteStep {
                    SheetCloseButton { close() }
                } else {
                    SheetCancelButton(isDirty: isDirty) { close() }
                }
            }
        }
        .onAppear(perform: prepare)
        .unsavedInput(isDirty, in: app)
    }

    private var isInviteStep: Bool {
        if case .invite = step { return true }
        return false
    }

    /// Typed before the share exists.
    private var isDirty: Bool {
        !isInviteStep && !partner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var title: String {
        switch step {
        case .setup: return "Person einladen"
        case .consent: return "Bevor du teilst"
        case .invite: return "Einladung"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .setup:
            setupStep
        case .consent:
            ShareConsentStep(partner: partner, scope: scope, mode: mode, goals: goals)
        case .invite(let id):
            ShareInviteResult(shareID: id)
        }
    }

    // MARK: Step 1

    private var setupStep: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            whoCard
            nameCard
            VStack(alignment: .leading, spacing: Space.m) {
                SharingCardHead("Was geteilt wird", detail: "Alles Persönliche ist zuerst aus.")
                ShareScopeEditor(scope: $scope, goals: goals)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .thaliaCard()
            ShareModeChoice(mode: $mode, liveAvailable: app.sharing.isAvailable)
        }
    }

    private var whoCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Mit wem?")
                .font(.eyebrow)
                .foregroundStyle(Color.textSecondary)
            TextField("Name der Person", text: $partner, prompt: Text("z. B. Sam"))
                .font(.rowTitle)
                .textFieldStyle(.plain)
                .focused($focusedField, equals: "partner")
                .submitLabel(.next)
                .frame(minHeight: 32)
            Text("Nur für dich, damit du die Einladungen auseinanderhältst – wird nirgends gesendet.")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private var nameCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Dein Name")
                .font(.eyebrow)
                .foregroundStyle(Color.textSecondary)
            TextField("Dein Name", text: $ownerName, prompt: Text("z. B. Kim"))
                .font(.rowTitle)
                .textFieldStyle(.plain)
                .focused($focusedField, equals: "owner")
                .submitLabel(.done)
                .frame(minHeight: 32)
            Text("So sieht dich die andere Person (höchstens \(ShareInvite.nameLimit) Zeichen).")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    // MARK: The bar

    @ViewBuilder
    private var bar: some View {
        switch step {
        case .setup:
            barFrame {
                Button {
                    go(to: .consent)
                } label: {
                    Text("Weiter")
                        .frame(maxWidth: .infinity)
                }
                .thaliaPrimaryAction()
                .disabled(!canContinue)
                .keyboardShortcut(focusedField == nil ? KeyboardShortcut.defaultAction : nil)
            }
        case .consent:
            barFrame {
                HStack(spacing: Space.m) {
                    Button {
                        go(to: .setup)
                    } label: {
                        Label("Zurück", systemImage: "chevron.left")
                    }
                    .thaliaSecondaryAction()
                    .controlSize(.large)
                    Button(action: start) {
                        Text("Teilen starten")
                            .frame(maxWidth: .infinity)
                    }
                    .thaliaPrimaryAction()
                    .keyboardShortcut(.defaultAction)
                }
            }
        case .invite:
            EmptyView()
        }
    }

    private func barFrame<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: Space.s) {
            if step == .setup, let reason = blockedReason {
                Text(reason)
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private var canContinue: Bool { blockedReason == nil }

    /// Why „Weiter“ waits: no name for the other person or for this person (both go into sentences – „Mit Sam teilen?“,
    /// „Kim möchte Ziele mit dir teilen“), no goal chosen, or live sharing without iCloud.
    private var blockedReason: String? {
        if ShareNames.clean(partner).isEmpty { return "Gib einen Namen für die Person ein." }
        if ShareInvite.cleanName(ownerName).isEmpty { return "Gib deinen Namen ein – so sieht dich die andere Person." }
        if scope.sharesNothing { return "Wähl mindestens ein Ziel aus." }
        if mode == .live && !app.sharing.isAvailable { return ShareCloudError.unavailable.hint }
        return nil
    }

    // MARK: Moving

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        goals = app.sharing.goals().sortedByNumber()
        ownerName = app.sharing.defaultOwnerName()
        if !app.sharing.isAvailable { mode = .report }
    }

    private func go(to next: ShareInviteStep) {
        focusedField = nil
        withMotion(Motion.page) {
            step = next
        }
    }

    /// „Teilen starten“ – the consent: only now the share is created (a live one publishes right away).
    private func start() {
        let share: OutgoingShare = app.sharing.startShare(partnerLabel: partner, ownerName: ownerName, scope: scope, mode: mode)
        withMotion(Motion.page) {
            step = .invite(share.id)
        }
    }
}

// MARK: - The way

/// „Live in Thalia“ or „Wochenbericht per Nachricht“ as two choices with what each means.
private struct ShareModeChoice: View {
    @Binding var mode: OutgoingShare.Mode
    let liveAvailable: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SharingCardHead("Wie die Person es sieht")
            choice(.live, symbol: "iphone.radiowaves.left.and.right",
                   text: "Die Person öffnet deinen Link in ihrem Thalia und sieht die laufende Woche. Sie kann dir eine Rückmeldung schicken.")
                .disabled(!liveAvailable)
            choice(.report, symbol: "envelope",
                   text: "Kein Thalia nötig: Du schickst am Wochenende einen Bericht als Text oder PDF – über das Teilen-Menü.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private func choice(_ value: OutgoingShare.Mode, symbol: String, text: String) -> some View {
        let selected: Bool = mode == value
        let fill: Color = selected ? Brand.accent.soft() : Color.surfaceInset
        return Button {
            withMotion(Motion.tap) { mode = value }
        } label: {
            HStack(alignment: .top, spacing: Space.m) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Brand.accent : Color.textSecondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Label(value.label, systemImage: symbol)
                        .font(.rowTitle.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(text)
                        .font(.rowDetail)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: .rect(cornerRadius: Radius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - What is shared

/// Every goal or a selection (by goal key), item names, measures, PH totals, notes – and what is never shared.
struct ShareScopeEditor: View {
    @Binding var scope: ShareScope
    let goals: [GoalRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Toggle("Alle Jahresziele", isOn: $scope.allGoals)
                .toggleStyle(.switch)
            if !scope.allGoals {
                goalList
            }
            Divider()
            toggle("Namen der Punkte", isOn: $scope.itemNames, hint: "Aus: „Punkt 1“, „Punkt 2“ … – nur die Zahlen.")
            toggle("Messwerte mit Ziel und Ist", isOn: $scope.measures, hint: "Werte aus Apple Health nie – dort steht „nicht geteilt“.")
            toggle("Power-Hours als Summe", isOn: $scope.workTotals, hint: "Nur die Summe der Woche, keine einzelnen Blöcke.")
            toggle("Notizen", isOn: $scope.notes, hint: "Motto, Notizen zum Tag und zu den Punkten.")
            Label(ShareTexts.neverShared, systemImage: "lock.fill")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var goalList: some View {
        if goals.isEmpty {
            Text("Noch keine Jahresziele – leg sie unter Einstellungen → Jahresziele an.")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(goals, id: \.key) { (goal: GoalRecord) in
                    goalRow(goal)
                }
            }
            .padding(.leading, Space.s)
        }
    }

    private func goalRow(_ goal: GoalRecord) -> some View {
        let on: Bool = scope.goalKeys.contains(goal.key)
        let title: String = ShareNames.clean(goal.title)
        let name: String = title.isEmpty ? "Ziel \(goal.key)" : title
        return Button {
            setGoal(goal.key, on: !on)
        } label: {
            HStack(spacing: Space.m) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(on ? GoalPalette.color(goal: goal.key) : Color.textSecondary)
                    .accessibilityHidden(true)
                Text("\(goal.key) \(name)")
                    .font(.rowTitle)
                    .foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func toggle(_ title: String, isOn: Binding<Bool>, hint: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
            Text(hint)
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Adds or removes a goal key, in the goals' order.
    private func setGoal(_ key: String, on: Bool) {
        var keys: [String] = scope.goalKeys.filter { $0 != key }
        if on { keys.append(key) }
        let order: [String] = goals.map(\.key)
        keys.sort { (a: String, b: String) -> Bool in
            (order.firstIndex(of: a) ?? Int.max) < (order.firstIndex(of: b) ?? Int.max)
        }
        withMotion(Motion.tap) {
            scope.goalKeys = keys
        }
    }
}

// MARK: - Step 2: consent

/// What is shared and the promises – before „Teilen starten“.
private struct ShareConsentStep: View {
    let partner: String
    let scope: ShareScope
    let mode: OutgoingShare.Mode
    let goals: [GoalRecord]

    private var name: String { ShareTexts.displayName(partner) }

    private var promises: [String] {
        switch mode {
        case .live:
            return ShareTexts.consent
        case .report:
            return ["Nichts wird hochgeladen – du schickst den Bericht selbst über das Teilen-Menü.",
                    "Der Bericht zeigt nur, was oben steht."]
        case .feedback:
            // Kv13: never chosen here („Person hinzufügen“ of „Rückmeldung per Link“ starts these).
            return ["Nichts wird geteilt – die Person sieht nur deine Fragen."]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.s) {
                Image(systemName: mode == .live ? "person.2.fill" : "envelope.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Brand.accent)
                    .accessibilityHidden(true)
                Text(mode == .live ? "Mit \(name) teilen?" : "Wochenbericht für \(name)?")
                    .font(.displayTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(mode.label)
                    .font(.rowTitle)
                    .foregroundStyle(Color.textSecondary)
            }
            ShareScopeLineList(lines: scope.consentLines(goals: goals, live: mode == .live), shownTitle: "Was \(name) sieht")
                .thaliaCard()
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(promises, id: \.self) { (promise: String) in
                    Label(promise, systemImage: "checkmark.shield.fill")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.rowDetail)
            .foregroundStyle(Color.textSecondary)
        }
    }
}

// MARK: - Step 3: the invite

/// The invite of a share: a live share's QR code, its link through the share sheet and „Link kopieren“; a week report's
/// „Wochenbericht senden“.
struct ShareInviteResult: View {
    let shareID: String
    @Environment(AppModel.self) private var app

    var body: some View {
        if let share = app.sharing.outgoingShare(id: shareID) {
            if let invite = share.invite, share.isActive {
                ShareInviteLinkCard(share: share, invite: invite)
            } else if share.isActive {
                reportContent(share)
            } else {
                SharingEmptyCard(symbol: "person.crop.circle.badge.xmark", title: "Beendet",
                                 text: "Diese Freigabe ist beendet – es gibt keine Einladung mehr.")
            }
        } else {
            SharingEmptyCard(symbol: "questionmark.circle", title: "Nicht mehr da",
                             text: "Diese Freigabe gibt es nicht mehr.")
        }
    }

    private func reportContent(_ share: OutgoingShare) -> some View {
        VStack(alignment: .leading, spacing: Space.l) {
            SharingCardHead("Wochenbericht für \(ShareTexts.displayName(share.partnerLabel))",
                            detail: "Beim Wochenabschluss erinnert Thalia dich daran. Du kannst ihn auch jetzt schon senden – er zeigt nur, was du teilst.")
            ShareReportActions(share: share, week: app.today.week, style: .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }
}

/// A live share's invite: the QR code, „Link senden“ (the share sheet, with a short text), „Link kopieren“, the state of
/// its first publishing.
private struct ShareInviteLinkCard: View {
    let share: OutgoingShare
    let invite: ShareInvite
    @Environment(AppModel.self) private var app
    @State private var copied = false

    private var name: String { ShareTexts.displayName(share.partnerLabel) }

    var body: some View {
        let status: ShareStatus = app.sharing.status(of: share)
        // Until the first upload worked, the other person would see nothing: say so above the code.
        let notUploaded: Bool = status.lastUpdate == nil || status.problem != nil
        VStack(alignment: .leading, spacing: Space.l) {
            SharingCardHead("Lad \(name) ein",
                            detail: "\(name) öffnet den Link auf einem Gerät mit Thalia – oder scannt den Code mit der Kamera.")
            if notUploaded {
                uploadState(status)
            }
            VStack(spacing: Space.s) {
                ShareQRCodeView(text: invite.link)
                Text("Mit der Kamera scannen öffnet Thalia.")
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            ShareLink(item: ShareInviteMessage.text(invite), subject: Text(ShareInviteMessage.subject)) {
                Label("Link senden", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
            Button {
                Clipboard.copy(invite.link)
                copied = true
                app.toasts.show("Link kopiert", symbol: "doc.on.doc")
            } label: {
                Label(copied ? "Link kopiert" : "Link kopieren", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .thaliaSecondaryAction()
            if !notUploaded {
                SharingStatusLine(status: status, working: "Thalia legt die verschlüsselten Daten in iCloud ab …")
            }
            InfoNote("Wer den Link hat, kann mitlesen – schick ihn nur an \(name).",
                     detail: "Wer den Link hat, kann mitlesen – schick ihn nur an \(name). „Teilen beenden“ löscht alles wieder, dann zeigt der Link nichts mehr.",
                     symbol: "lock")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    /// The first upload is running or failed: its state, and that the other person sees something only after it.
    @ViewBuilder
    private func uploadState(_ status: ShareStatus) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let problem = status.problem {
                SharingProblemCard(problem) {
                    Task { await app.sharing.publish(share, forced: true) }
                }
            } else {
                SharingStatusLine(status: status, working: "Thalia legt die verschlüsselten Daten in iCloud ab …")
            }
            Label("\(name) sieht erst etwas, wenn das Hochladen geklappt hat.", systemImage: "icloud.and.arrow.up")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The QR code of a link, big and sharp (CoreImage's generator, drawn without smoothing) on white.
struct ShareQRCodeView: View {
    let text: String
    @State private var image: CGImage?
    @State private var madeFor: String?

    var body: some View {
        ZStack {
            Color.white
            if let image {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(Space.m)
            } else {
                ProgressView()
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 280)
        .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Color.hairline, lineWidth: 0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("QR-Code der Einladung")
        .onAppear(perform: make)
        .onChange(of: text) { _, _ in make() }
    }

    private func make() {
        guard madeFor != text else { return }
        madeFor = text
        image = ShareQRCode.image(for: text)
    }
}

/// A QR code as a picture: CoreImage's `CIQRCodeGenerator`, scaled up by whole pixels.
enum ShareQRCode {
    static func image(for text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output: CIImage = filter.outputImage else { return nil }
        let scaled: CIImage = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        let context = CIContext(options: nil)
        return context.createCGImage(scaled, from: scaled.extent)
    }
}

// MARK: - Changing a share

/// „Ändern“ on a share's page: the label and what is shared; „Sichern“ republishes a live share.
struct ShareScopeSheet: View {
    let share: OutgoingShare
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var partner = ""
    @State private var ownerName = ""
    @State private var scope = ShareScope()
    @State private var goals: [GoalRecord] = []
    @State private var prepared = false

    var body: some View {
        NavigationStack {
            SharingScroll {
                VStack(alignment: .leading, spacing: Space.l) {
                    labelCard
                    ownerCard
                    VStack(alignment: .leading, spacing: Space.m) {
                        SharingCardHead("Was geteilt wird", detail: footer)
                        ShareScopeEditor(scope: $scope, goals: goals)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .thaliaCard()
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Freigabe ändern")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: isDirty) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", action: save)
                        .disabled(scope.sharesNothing || ShareNames.clean(partner).isEmpty || ShareInvite.cleanName(ownerName).isEmpty)
                }
            }
        }
        .thaliaSheetFrame(width: 560, height: 760)
        .onAppear(perform: prepare)
        .unsavedInput(isDirty, in: app)
    }

    private var footer: String {
        share.publishes ? "„Sichern“ aktualisiert gleich, was \(ShareTexts.displayName(partner)) sieht." : "Gilt für den nächsten Wochenbericht."
    }

    private var isDirty: Bool {
        prepared && (scope != share.scope || ShareNames.clean(partner) != share.partnerLabel
            || ShareInvite.cleanName(ownerName) != ShareInvite.cleanName(share.ownerName))
    }

    private var labelCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Mit wem?")
                .font(.eyebrow)
                .foregroundStyle(Color.textSecondary)
            TextField("Name der Person", text: $partner)
                .font(.rowTitle)
                .textFieldStyle(.plain)
                .frame(minHeight: 32)
            Text("Nur für dich – wird nirgends gesendet.")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    /// The name the other person sees – it goes out with the next update (a week report: in the next report).
    private var ownerCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Dein Name")
                .font(.eyebrow)
                .foregroundStyle(Color.textSecondary)
            TextField("Dein Name", text: $ownerName, prompt: Text("z. B. Kim"))
                .font(.rowTitle)
                .textFieldStyle(.plain)
                .frame(minHeight: 32)
            Text("So sieht dich \(ShareTexts.displayName(partner)) (höchstens \(ShareInvite.nameLimit) Zeichen).")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private func prepare() {
        guard !prepared else { return }
        partner = share.partnerLabel
        ownerName = share.ownerName
        scope = share.scope
        goals = app.sharing.goals().sortedByNumber()
        prepared = true
    }

    private func save() {
        var copy: OutgoingShare = share
        copy.partnerLabel = ShareNames.clean(partner)
        copy.ownerName = ShareInvite.cleanName(ownerName)
        copy.scope = scope
        copy.modifiedAt = Date()
        app.sharing.update(copy)
        app.toasts.show(share.publishes ? "Gesichert – wird aktualisiert" : "Gesichert", symbol: "checkmark.circle.fill")
        dismiss()
    }
}
