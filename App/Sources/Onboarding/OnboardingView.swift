import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore
#if os(iOS)
import UIKit
#endif

// Kv12 wave 2 (App 1): the onboarding's frame – seven steps in one sheet (full screen on the iPhone), progress dots,
// Zurück and the one primary action at the bottom, "Später" at the top. The steps are in OnboardingSteps.swift and
// OnboardingTrackersStep.swift, the model in OnboardingModel.swift (with the list of what the integration wires).

/// "Thalia einrichten".
struct OnboardingView: View {
    let entry: OnboardingEntry
    let onClose: (OnboardingOutcome) -> Void
    @Environment(AppModel.self) private var app
    @State private var model: OnboardingModel
    /// The text field with the keyboard – "Weiter" takes ⏎ only while none has it.
    @FocusState private var focusedField: String?
    /// Goals, categories or items that arrive while the flow is open came from iCloud (CloudKit brings them in no fixed
    /// order): the flow closes and writes nothing.
    @Query(filter: #Predicate<AnnualGoal> { $0.deletedAt == nil }) private var storedGoals: [AnnualGoal]
    @Query(filter: #Predicate<TrackCategory> { $0.deletedAt == nil }) private var storedCategories: [TrackCategory]
    /// One planned item at most – whether there is any.
    @Query private var storedItems: [PlanItem]
    @State private var showsOtherDevice = false
    /// "Thalia einrichten" while iCloud may still bring data from another device: asked first.
    @State private var confirmsCreate = false
    @State private var closed = false

    init(entry: OnboardingEntry, onClose: @escaping (OnboardingOutcome) -> Void) {
        self.entry = entry
        self.onClose = onClose
        _model = State(initialValue: OnboardingModel(entry: entry))
        var firstItem = FetchDescriptor<PlanItem>(predicate: #Predicate<PlanItem> { $0.deletedAt == nil })
        firstItem.fetchLimit = 1
        _storedItems = Query(firstItem)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                stepContent
                    .padding(Space.l)
                    .frame(maxWidth: 640, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .id(pageID)
            .scrollDismissesKeyboard(.interactively)
            .thaliaCanvas()
            .background(Color.surfaceBackground)
            .safeAreaInset(edge: .bottom) {
                bar
            }
            // The welcome step's own heading already says "Willkommen bei Thalia".
            .navigationTitle(model.step == .welcome ? OnboardingText.entryTitle : model.step.title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if showsToolbarLater {
                        SheetCloseButton(title: "Später") { close(.postponed) }
                            .keyboardShortcut(.cancelAction)
                            .disabled(model.isApplying)
                    }
                }
            }
        }
        .thaliaSheetFrame(width: 640, height: 820)
        .onAppear(perform: appear)
        .onDisappear { model.flush() }
        .onChange(of: storedGoals.count) { _, count in
            dataArrived(count, "goals")
        }
        .onChange(of: storedCategories.count) { _, count in
            dataArrived(count, "categories")
        }
        .onChange(of: storedItems.count) { _, count in
            dataArrived(count, "items")
        }
        .alert(OnboardingText.otherDeviceAlertTitle, isPresented: $showsOtherDevice) {
            Button("Verstanden") { close(.otherDevice) }
            Button("Doch einrichten", role: .cancel) {}
        } message: {
            Text(OnboardingText.otherDeviceMessage)
        }
        .confirmationDialog(OnboardingText.syncWaitTitle, isPresented: $confirmsCreate, titleVisibility: .visible) {
            Button("Trotzdem einrichten") { startCreate() }
            Button("Warten", role: .cancel) {}
        } message: {
            Text(OnboardingText.syncWaitMessage)
        }
        // While it is set up, the sheet doesn't go and menu commands wait.
        .unsavedInput(model.isApplying, in: app)
    }

    /// "Später" in the toolbar: on the iPhone and iPad from step 2 on (the welcome step has its own text button); on the
    /// Mac on every step, so the sheet keeps its bottom button bar like every other Mac sheet.
    private var showsToolbarLater: Bool {
        #if os(macOS)
        return true
        #else
        return model.step != .welcome
        #endif
    }

    /// The scroll view starts at the top on every step and goal page.
    private var pageID: String {
        model.step == .trackers ? "trackers-\(model.goalPage)" : "step-\(model.step.rawValue)"
    }

    @ViewBuilder
    private var stepContent: some View {
        if model.loaded {
            switch model.step {
            case .welcome:
                OnboardingWelcomeStep()
            case .about:
                OnboardingAboutStep(model: model, focus: $focusedField)
            case .goals:
                OnboardingGoalsStep(model: model, focus: $focusedField)
            case .trackers:
                OnboardingTrackersStep(model: model, focus: $focusedField)
            case .week:
                OnboardingWeekStep(model: model, focus: $focusedField)
            case .planning:
                OnboardingPlanningStep(model: model, focus: $focusedField)
            case .summary:
                OnboardingSummaryStep(model: model)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    // MARK: The bar (progress, Zurück, the one primary action)

    private var bar: some View {
        VStack(spacing: Space.s) {
            OnboardingProgress(current: model.step, isLocked: model.isApplying) { step in
                go(to: step)
            }
            if model.step == .welcome {
                welcomeActions
            } else {
                HStack(spacing: Space.m) {
                    Button {
                        back()
                    } label: {
                        Label("Zurück", systemImage: "chevron.left")
                    }
                    .thaliaSecondaryAction()
                    .controlSize(.large)
                    .disabled(model.isApplying)
                    primaryAction
                }
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    /// Step 1: "Los geht's", the other device, "Später" (on the Mac "Später" sits in the toolbar).
    private var welcomeActions: some View {
        VStack(spacing: Space.xs) {
            Button {
                go(to: .about)
            } label: {
                Text("Los geht's")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
            .keyboardShortcut(returnKey)
            // The text buttons: the whole row can be clicked or tapped, on the iPhone and iPad at least 44 pt high.
            Button {
                showsOtherDevice = true
            } label: {
                Text(OnboardingText.otherDeviceTitle)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: textButtonMinHeight)
                    .contentShape(Rectangle())
            }
            .font(.rowDetail)
            .buttonStyle(.borderless)
            .tint(Brand.accent)
            #if os(iOS)
            Button {
                close(.postponed)
            } label: {
                Text("Später")
                    .frame(maxWidth: .infinity, minHeight: textButtonMinHeight)
                    .contentShape(Rectangle())
            }
            .font(.rowDetail)
            .buttonStyle(.borderless)
            .foregroundStyle(Color.textSecondary)
            .keyboardShortcut(.cancelAction)
            #endif
        }
    }

    /// The touch target of the welcome step's text buttons: 44 pt on the iPhone and iPad; on the Mac 28 pt, so the link
    /// keeps some air below „Los geht's“.
    private var textButtonMinHeight: CGFloat? {
        #if os(iOS)
        return 44
        #else
        return 28
        #endif
    }

    /// ⏎ on the Mac (and a hardware keyboard) – only while no text field has the keyboard, so typing never jumps on.
    private var returnKey: KeyboardShortcut? {
        focusedField == nil ? KeyboardShortcut.defaultAction : nil
    }

    @ViewBuilder
    private var primaryAction: some View {
        if model.step == .summary {
            createAction
        } else {
            Button {
                advance()
            } label: {
                Text(nextTitle)
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
            .keyboardShortcut(returnKey)
            .disabled(!model.canAdvance)
        }
    }

    /// "Weiter", on the goal pages "Nächstes Ziel" until the last one.
    private var nextTitle: String {
        let goals: Int = model.pageGoals.count
        if model.step == .trackers && model.goalPage + 1 < goals { return "Nächstes Ziel" }
        return "Weiter"
    }

    @ViewBuilder
    private var createAction: some View {
        if model.isApplying {
            Button {} label: {
                HStack(spacing: Space.s) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Wird eingerichtet …")
                }
                .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
            .disabled(true)
        } else {
            Button {
                create()
            } label: {
                Label(OnboardingText.entryTitle, systemImage: "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
            .keyboardShortcut(returnKey)
            .disabled(!model.canCreate)
        }
    }

    // MARK: Actions

    private func appear() {
        model.load(app)
        if model.step == .summary { model.prepareSummary(store: app.store) }
    }

    private func go(to step: OnboardingStep) {
        focusedField = nil
        withMotion(Motion.page) { model.go(to: step) }
        if model.step == .summary { model.prepareSummary(store: app.store) }
    }

    private func advance() {
        focusedField = nil
        withMotion(Motion.page) { model.advance() }
        if model.step == .summary { model.prepareSummary(store: app.store) }
    }

    private func back() {
        focusedField = nil
        withMotion(Motion.page) { model.back() }
    }

    /// "Thalia einrichten" – asked first while iCloud may still bring data from another device (`OnboardingGate`).
    private func create() {
        focusedField = nil
        if model.startedEmpty && !model.isDemo && OnboardingGate.iCloudMayStillLoad(app) {
            confirmsCreate = true
            return
        }
        startCreate()
    }

    private func startCreate() {
        model.create(app: app) { outcome in
            close(outcome)
        }
    }

    /// Goals, categories or items came from iCloud while the flow was open (not the ones it just made). While it sets up,
    /// `OnboardingModel.create` checks again right before it writes.
    private func dataArrived(_ count: Int, _ kind: String) {
        guard count > 0, model.loaded, model.startedEmpty, !model.isDemo else { return }
        guard !model.isApplying, !model.didApply else { return }
        AppLog.info("Onboarding closed: \(kind) arrived from iCloud (\(count))", category: "app")
        close(.dataArrived)
    }

    private func close(_ outcome: OnboardingOutcome) {
        guard !closed else { return }
        closed = true
        switch outcome {
        case .postponed, .otherDevice:
            model.postpone()
        default:
            model.flush()
        }
        onClose(outcome)
    }
}

// MARK: - Progress

/// Seven dots: the current step as a wide capsule in the accent, the steps before it in a softer accent; a tap jumps there.
struct OnboardingProgress: View {
    let current: OnboardingStep
    /// While it is set up, the steps stay where they are.
    var isLocked = false
    let jump: (OnboardingStep) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(OnboardingStep.allCases) { step in
                Button {
                    jump(step)
                } label: {
                    dot(step)
                }
                .buttonStyle(.thaliaPress(scale: PressScale.small))
                .disabled(isLocked)
                .accessibilityLabel("Schritt \(step.rawValue + 1) von \(OnboardingStep.allCases.count): \(step.shortTitle)")
                .accessibilityAddTraits(step == current ? .isSelected : [])
                .help(step.shortTitle)
            }
        }
    }

    private func dot(_ step: OnboardingStep) -> some View {
        let isCurrent: Bool = step == current
        return Capsule()
            .fill(fill(for: step))
            .frame(width: isCurrent ? 24 : 8, height: 8)
            .frame(width: 36, height: 28)
            .contentShape(Rectangle())
    }

    private func fill(for step: OnboardingStep) -> Color {
        if step == current { return Color.accentFill }
        if step.rawValue < current.rawValue { return Brand.accent.opacity(0.45) }
        return Color.primary.opacity(0.14)
    }
}

// MARK: - Presenter

/// Shows "Thalia einrichten" while `request` is set: full screen on the iPhone, a sheet on the iPad and the Mac. When it
/// closes, the outcome's toast shows (with "Widerrufen" after a set-up) and the tour is offered.
struct OnboardingPresenter: ViewModifier {
    @Binding var request: OnboardingRequest?
    let app: AppModel
    @State private var outcome: OnboardingOutcome?

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            content.fullScreenCover(item: $request, onDismiss: finish) { shown in
                flow(shown)
            }
        } else {
            content.sheet(item: $request, onDismiss: finish) { shown in
                flow(shown)
            }
        }
        #else
        content.sheet(item: $request, onDismiss: finish) { shown in
            flow(shown)
        }
        #endif
    }

    private func flow(_ shown: OnboardingRequest) -> some View {
        OnboardingView(entry: shown.entry) { result in
            outcome = result
            request = nil
        }
        .environment(app)
        .modelContainer(app.container)
        .toastHost(app)
        .appearanceFromSettings()
        .interactiveDismissDisabled()
    }

    private func finish() {
        let result: OnboardingOutcome = outcome ?? .postponed
        outcome = nil
        OnboardingFinish.handle(result, app: app)
    }
}

/// What happens once the flow is gone.
@MainActor
enum OnboardingFinish {
    static func handle(_ outcome: OnboardingOutcome, app: AppModel) {
        switch outcome {
        case .created(let applied, let draft):
            showCreated(applied, draft: draft, app: app)
        case .postponed:
            if !app.store.liveGoals().isEmpty { break }
            app.toasts.show(OnboardingText.postponedToast, symbol: "clock")
        case .otherDevice:
            app.toasts.show("Thalia wartet auf deine Daten aus iCloud.", symbol: "icloud")
        case .dataArrived:
            app.toasts.show(OnboardingText.dataArrived, symbol: "icloud.and.arrow.down")
        case .demo:
            app.toasts.show(OnboardingText.demoToast, symbol: "sparkles")
        }
        offerTour(app)
    }

    /// The toast after "Thalia einrichten" – "Widerrufen" takes everything back on a store that was empty and keeps the
    /// draft for the next try.
    private static func showCreated(_ applied: OnboardingApplied, draft: OnboardingDraft, app: AppModel) {
        app.selectedWeek = applied.week
        app.tab = .today
        app.sidebar = .today
        app.scheduleReminders()
        SpotlightIndexer.requestUpdate(store: app.store)
        guard applied.canUndo else {
            app.toasts.show(applied.toastText, symbol: "checkmark.circle.fill")
            return
        }
        let model: AppModel = app
        app.toasts.show(applied.toastText, symbol: "checkmark.circle.fill") {
            model.store.undoOnboarding(applied)
            var kept: OnboardingDraft = draft
            kept.step = OnboardingStep.summary.rawValue
            OnboardingStorage.save(kept)
            model.scheduleReminders()
            SpotlightIndexer.requestUpdate(store: model.store)
        }
    }

    /// The tour comes after the onboarding (it waits for its own rules: not in the demo, not twice). Kv12 wave 3: an
    /// invite opened meanwhile comes first – the tour waits for the next launch then.
    private static func offerTour(_ app: AppModel) {
        let model: AppModel = app
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            if model.openPendingInvite() { return }
            model.offerTourIfNeeded()
        }
    }
}
