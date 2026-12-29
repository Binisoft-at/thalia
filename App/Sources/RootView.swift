import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import BinisoftKit
import ThaliaCore
#if os(macOS)
import AppKit
#endif

/// iPhone/iPad: tab bar (a sidebar on iPad) with a bottom accessory. Mac: split view.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(HealthService.self) private var health
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let _ = diagBody("RootView")
        navigation
            .modifier(AppChrome(app: app, health: health))
            .modifier(TourPresenter(app: app, health: health))
            // Kv12 wave 2: „Thalia einrichten“ – full screen on iPhone, a sheet on iPad and the Mac.
            .modifier(OnboardingHost(app: app))
            // v18 (WP20, Mac): thalia://settings opens the settings window.
            .modifier(SettingsWindowOpener(app: app))
            .onOpenURL { url in app.open(url) }
            // v18 (WP30): Handoff – advertises the place shown, opens a place from another device (as a link does).
            .modifier(HandoffActivity(app: app))
            .onReceive(NotificationCenter.default.publisher(for: .thaliaRoute)) { note in
                if let destination = note.object as? String { app.route(destination) }
                PendingRoute.destination = nil
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:
                    app.refreshToday()
                    // Kv12: another Binisoft app may have added or removed the Claude key meanwhile.
                    app.ai.reload()
                    app.drainWidgetActions()
                    app.scheduleReminders()
                    app.clearRemindersOfClosedDays()
                case .background:
                    app.publishWidgetNow()
                    // v16 (TASKS-v16 §5): the reminders carry the open points as they stand when Thalia goes away.
                    app.scheduleReminders()
                    #if os(iOS)
                    // v18 (WP20): iOS may wake Thalia in the background to read the connected apps' files.
                    if !app.launch.isDemo { BackgroundRefresh.schedule() }
                    #endif
                case .inactive:
                    // v18: no widget write here – Control Center or the app switcher passing by builds no week; leaving
                    // the app (.background) writes.
                    break
                @unknown default:
                    break
                }
            }
            .task {
                if let destination = PendingRoute.destination {
                    PendingRoute.destination = nil
                    app.route(destination)
                }
                // The tour opens by itself once after install (and as "Neu in Thalia" after updates).
                try? await Task.sleep(for: .milliseconds(800))
                // v18: the launch's reminder plan, off the first frame – unless the first `.active` already planned.
                app.scheduleRemindersAfterLaunch()
                // Kv12 wave 2: an empty Thalia on a real launch gets „Thalia einrichten“ first – once iCloud had its chance
                // (while iCloud is busy, at most 90 s; 6 s when no sync begins; data or another device of the account that
                // shows up meanwhile mean no onboarding, `OnboardingGate`). The
                // tour follows when it closes (`OnboardingFinish`). Every store with goals: the tour as before.
                if await OnboardingGate.shouldOffer(app) {
                    app.openOnboarding(entry: .firstRun)
                } else {
                    app.offerTourIfNeeded()
                }
            }
    }

    @ViewBuilder
    private var navigation: some View {
        #if os(macOS)
        MacRoot()
        #else
        PhoneRoot()
        #endif
    }
}

/// v18 (WP20): on the Mac a link to the settings (thalia://settings, `AppModel.openSettings`) opens the settings window –
/// at once, or when the main window appears (the link opened it). iPhone and iPad show Einstellungen as a sheet instead.
private struct SettingsWindowOpener: ViewModifier {
    let app: AppModel
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .onChange(of: app.settingsWindowRequested) { _, requested in
                if requested { open() }
            }
            .onAppear {
                if app.settingsWindowRequested { open() }
            }
        #else
        content
        #endif
    }

    #if os(macOS)
    private func open() {
        app.settingsWindowRequested = false
        openSettings()
        NSApp.activate()
    }
    #endif
}

#if os(iOS)
private struct PhoneRoot: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        TabView(selection: tabSelection) {
            Tab("Heute", systemImage: "sun.max", value: AppTab.today) {
                NavigationStack { TodayView() }
            }
            Tab("Woche", systemImage: "tablecells", value: AppTab.week) {
                NavigationStack { WeekView() }
            }
            Tab("Ziele", systemImage: "target", value: AppTab.goals) {
                NavigationStack { GoalsView() }
            }
            Tab("Rückblick", systemImage: "chart.bar.xaxis", value: AppTab.review) {
                NavigationStack { ReviewView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .minimizingTabBar()
        .tabViewBottomAccessory {
            TodayAccessory()
        }
        // v11 P4.18: a lasting sync problem above the content.
        .safeAreaInset(edge: .top, spacing: 0) {
            SyncProblemBar()
        }
    }

    /// Tapping "Heute" again while it is shown goes back to today (R7).
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { app.tab },
            set: { newTab in
                if newTab == .today && app.tab == .today {
                    app.goToToday()
                } else {
                    app.tab = newTab
                }
            }
        )
    }
}

/// The bottom accessory, right under the thumb (U10): the selected day's fill (R7), "+" to capture,
/// closing the day, and "Zu heute" when another day is shown.
private struct TodayAccessory: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// v13: the bar's numbers roll to their new value – not with "Bewegung reduzieren".
    private var numberAnimation: Animation? { reduceMotion ? nil : Motion.tap }

    /// v18: the widths `ViewThatFits` measures the full form's texts with – they shorten or wrap in the bar, so a long
    /// line ("Mo · abgeschlossen") keeps "Zu heute" and the moon at the normal text size; they grow with the text size,
    /// so the short form takes over at large sizes.
    @ScaledMetric(relativeTo: .subheadline) private var statusIdealWidth: CGFloat = 90
    @ScaledMetric(relativeTo: .subheadline) private var noPlanIdealWidth: CGFloat = 120

    var body: some View {
        let day: DayKey = app.selectedDay
        // v11 P2.14: the day's line needs no goal year.
        WeekReader(week: day.week, today: app.today, goalYear: false) { context in
            // v18: the full bar where it fits; beside the minimized tab bar (inline, about half as wide) or at large text
            // sizes the short form – ring, percentage and "+".
            ViewThatFits(in: .horizontal) {
                fullBar(context, day: day)
                compactBar(context, day: day)
            }
        }
    }

    /// Ring and status, "Zu heute" when another day is shown, closing the day and "+".
    private func fullBar(_ context: WeekContext, day: DayKey) -> some View {
        HStack(spacing: 12) {
            if context.hasPlan {
                statusButton(context, day: day)
            } else {
                noPlanButton(day: day)
            }
            Spacer(minLength: 4)
            if day != app.today {
                Button {
                    app.goToToday()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.title3)
                        .frame(width: 40, height: 40)
                        .foregroundStyle(Brand.accent)
                }
                .buttonStyle(.thaliaPress(scale: 0.9))
                .accessibilityLabel("Zu heute")
            }
            Button {
                app.sheet = .closeDay(app.dayToClose(showing: app.selectedDay))
            } label: {
                // v13: the moon turns into the seal once the day is closed.
                Image(systemName: context.isClosed(day) ? "checkmark.seal.fill" : "moon.stars")
                    .font(.title3)
                    // v17: two tones – the stars and the check a step lighter than the moon and the seal.
                    .symbolRenderingMode(.hierarchical)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 40, height: 40)
                    .foregroundStyle(Brand.accent)
            }
            .buttonStyle(.thaliaPress(scale: 0.9))
            // v11 P5.6: says what the button does on a closed day.
            .accessibilityLabel(context.isClosed(day) ? "Tagesabschluss ansehen" : "Tag abschließen")
            captureButton(context)
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
    }

    /// v18: the short form – the ring with the day's percentage (or the excused day's name) and "+"; without a plan
    /// "Kein Plan" and "+".
    private func compactBar(_ context: WeekContext, day: DayKey) -> some View {
        HStack(spacing: 8) {
            if context.hasPlan {
                compactStatusButton(context, day: day)
            } else {
                compactNoPlanButton(day: day)
            }
            Spacer(minLength: 4)
            captureButton(context)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
    }

    /// "+" opens "Erfassen" – in both forms. v18 (WP20): a long press goes straight to one sheet for the day shown –
    /// Power-Hours (not while they come from Theo), Ausgabe (not while Finn records the spending), Messwert, Notiz.
    private func captureButton(_ context: WeekContext) -> some View {
        Button {
            app.sheet = .create
        } label: {
            Image(systemName: "plus")
                .font(.title3.weight(.bold))
                .frame(width: 40, height: 40)
                .foregroundStyle(.white)
                .background(Color.accentFill, in: .circle)
        }
        .buttonStyle(.thaliaPress(scale: 0.9))
        .contextMenu {
            CaptureShortcutMenu(workFromApps: context.workFromApps, spendingInFinn: context.spendingInFinn)
        }
        .accessibilityLabel("Erfassen")
    }

    /// v18: the short form's ring and "78 %"; VoiceOver reads the full form's line ("Heute 78 %").
    private func compactStatusButton(_ context: WeekContext, day: DayKey) -> some View {
        let overall: DayOverall? = context.score.days[day]
        let shownScore: Double? = context.isClosed(day) ? overall?.score : nil
        let short: String = compactText(context, day: day)
        let spoken: String = title(context, day: day)
        return Button {
            app.sheet = .dayOverview(day)
        } label: {
            HStack(spacing: 8) {
                FillRing(fill: overall?.coverage ?? 0, score: shownScore, size: 24, lineWidth: 3,
                         excusedSymbol: excusedSymbol(context, day: day))
                Text(short)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .thaliaNumber()
                    .animation(numberAnimation, value: short)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.thaliaPress(scale: 0.98))
        .accessibilityLabel(spoken)
        .accessibilityHint("Öffnet „Heute im Blick“")
    }

    /// v18: "Kein Plan" – a tap plans the week, as in the full form.
    private func compactNoPlanButton(day: DayKey) -> some View {
        Button {
            app.sheet = .planWeek(day.week)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "square.and.arrow.down")
                    .font(.body)
                    .foregroundStyle(Brand.accent)
                    .frame(width: 24, height: 24)
                Text("Kein Plan")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.thaliaPress(scale: 0.98))
        .accessibilityLabel("Kein Plan – Wochenplan importieren")
    }

    /// v18: "78 %", "Mo · 78 %" for another day, "✓" once the day is closed (the ring shows the score), the day type
    /// on a sick or holiday day.
    private func compactText(_ context: WeekContext, day: DayKey) -> String {
        let prefix: String = day == app.today ? "" : "\(day.weekday.short) · "
        if context.isExcused(day) { return prefix + context.excusedName(day) }
        if context.isClosed(day) { return prefix + "✓" }
        let coverage: String = context.score.days[day]?.coverageText ?? "0 %"
        return prefix + coverage
    }

    /// Ring and status of the selected day; a tap opens "Heute im Blick".
    private func statusButton(_ context: WeekContext, day: DayKey) -> some View {
        let overall: DayOverall? = context.score.days[day]
        let closed: Bool = context.isClosed(day)
        let shownScore: Double? = closed ? overall?.score : nil
        let heading: String = title(context, day: day)
        let detail: String = subtitle(context, day: day)
        return Button {
            app.sheet = .dayOverview(day)
        } label: {
            HStack(spacing: 10) {
                // v13: `FillRing` draws the signature `ProgressRing`.
                FillRing(fill: overall?.coverage ?? 0, score: shownScore, size: 28, lineWidth: 3.5,
                         excusedSymbol: excusedSymbol(context, day: day))
                VStack(alignment: .leading, spacing: 0) {
                    // v13: "Heute 73 %" and "11 offen" roll to their new value.
                    Text(heading)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .thaliaNumber()
                        .animation(numberAnimation, value: heading)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.rowMeta)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .thaliaNumber()
                            .animation(numberAnimation, value: detail)
                    }
                }
                // v18: measured at this width (the real bar gives it the room that is left, as before).
                .frame(idealWidth: statusIdealWidth, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.thaliaPress(scale: 0.98))
        .accessibilityHint("Öffnet „Heute im Blick“")
    }

    /// Without a plan: straight to planning the week (R5). The bar follows the selected day (R7),
    /// so it plans the week that has no plan – today's week whenever today is selected.
    private func noPlanButton(day: DayKey) -> some View {
        Button {
            app.sheet = .planWeek(day.week)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down")
                    .font(.title3)
                    .foregroundStyle(Brand.accent)
                    .frame(width: 28, height: 28)
                Text("Kein Plan – Wochenplan importieren")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    // v18: wraps to two lines in the bar – measured that way, so the full form fits the normal bar.
                    .frame(idealWidth: noPlanIdealWidth, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.thaliaPress(scale: 0.98))
    }

    /// "Heute 73 %" · "So · 80 %" · "Tag abgeschlossen" · "Alles erfasst" (R5, R7).
    private func title(_ context: WeekContext, day: DayKey) -> String {
        let isToday: Bool = day == app.today
        let prefix: String = isToday ? "" : "\(day.weekday.short) · "
        // v8: a sick or holiday day has nothing open – it just doesn't count.
        if context.isExcused(day) { return prefix + context.excusedName(day) + " – zählt nicht" }
        if context.isClosed(day) { return isToday ? "Tag abgeschlossen" : prefix + "abgeschlossen" }
        if context.openCount(on: day) == 0 { return isToday ? "Alles erfasst" : prefix + "alles erfasst" }
        let coverage: String = context.score.days[day]?.coverageText ?? "0 %"
        return isToday ? "Heute \(coverage)" : prefix + coverage
    }

    /// v8: the day type's symbol on a sick or holiday day (the ring shows no progress then).
    private func excusedSymbol(_ context: WeekContext, day: DayKey) -> String? {
        context.isExcused(day) ? DayTypes.symbol(for: context.dayType(day)) : nil
    }

    /// "11 offen · 4 PH" – the open count is the ring's (R5).
    private func subtitle(_ context: WeekContext, day: DayKey) -> String {
        let totals = context.workTotals(on: day)
        let open: Int = context.openCount(on: day)
        var parts: [String] = []
        if open > 0 && !context.isClosed(day) { parts.append("\(open) offen") }
        if !totals.isEmpty { parts.append(totals.shortText) }
        return parts.joined(separator: " · ")
    }
}

/// v18 (WP20): the long-press menu of the accessory's "+" – the day shown (`captureDay`).
private struct CaptureShortcutMenu: View {
    let workFromApps: Bool
    let spendingInFinn: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        // Kv12 wave 2: no power-hours when the tracking profile switched them off (legacy: always on).
        if !workFromApps && app.store.trackingRules.usesPowerHours {
            Button("Power-Hours…", systemImage: "bolt.fill") {
                app.sheet = .work(WorkDraft(day: app.captureDay))
            }
        }
        if !spendingInFinn {
            Button("Ausgabe…", systemImage: "eurosign.circle.fill") {
                app.sheet = .expenses(app.captureDay)
            }
        }
        Button("Messwert…", systemImage: "ruler.fill") {
            app.sheet = .measure(code: "", day: app.captureDay)
        }
        Button("Notiz…", systemImage: "note.text") {
            app.sheet = .note(nil, app.captureDay)
        }
    }
}
#endif

#if os(macOS)
private struct MacRoot: View {
    @Environment(AppModel.self) private var app
    /// v11 P4.1: whether the sidebar shows (Darstellung → Seitenleiste ausblenden, P4.6) – for the room the
    /// inspectors have.
    @State private var columns: NavigationSplitViewVisibility = .automatic

    var body: some View {
        let _ = diagBody("MacRoot")
        NavigationSplitView(columnVisibility: $columns) {
            // v18: the day's categories stand in the sidebar (`MacSidebar`, 220–340 pt) – Today shows only its page and
            // "Heute im Blick" (three columns instead of four). v11 P4.4: the selection never becomes nil.
            MacSidebar()
                .diagWidth("sidebar")
                // v11 P4.1: the sidebar's width (the room for page and inspector is the window without it).
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { width in
                    if abs(app.sidebarWidth - width) >= 1 { app.sidebarWidth = width }
                }
                // Outermost on the column, as before v18 (on the reader inside, the split view kept 140 pt – CI run 80).
                .navigationSplitViewColumnWidth(min: MacSidebar.minWidth, ideal: MacSidebar.idealWidth,
                                                max: MacSidebar.maxWidth)
        } detail: {
            NavigationStack {
                switch app.sidebar ?? .today {
                case .today: TodayView()
                case .week: WeekView()
                case .goals: GoalsView()
                case .review: ReviewView()
                }
            }
            // v11 P4.1: the detail as a whole; with the window and the sidebar it gives the room the inspectors
            // have (`AppModel.roomWidth`) – the same whether an inspector sits inside the detail or next to it.
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                diagMeasure("detail", width)
                if abs(app.detailWidth - width) >= 1 { app.detailWidth = width }
            }
        }
        // One window with a minimum size; sheets are sized to fit into it (R15).
        .frame(minWidth: 900, minHeight: 620)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            diagNote("main window \(Int(size.width)) × \(Int(size.height))")
            diagMeasure("window", size.width)
            if abs(app.mainWindowHeight - size.height) >= 1 { app.mainWindowHeight = size.height }
            if abs(app.mainWindowWidth - size.width) >= 1 { app.mainWindowWidth = size.width }
        }
        .onChange(of: columns) { _, visibility in
            app.showsSidebar = visibility != .detailOnly
        }
        // v11 P4.9: Ablage → "Sicherung erstellen…" – the save panel, on a view of its own (other windows and
        // sheets keep their own file exporters).
        .background {
            BackupExporter(app: app)
        }
        // v18: a weekly plan CSV dragged from the Finder onto the window opens the import, like the Dock icon.
        .modifier(CSVDropTarget(app: app))
        .onAppear { diagNote("MacRoot appeared") }
    }
}

/// v18: the Mac window takes a weekly plan CSV dragged from the Finder – the first CSV of the drop goes to the import
/// (`AppModel.open`, as from the Dock icon), not while a sheet holds unsaved input or the tour is open. A dashed frame
/// shows while a file is over the window.
private struct CSVDropTarget: ViewModifier {
    let app: AppModel
    @State private var dropping = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if dropping {
                    CSVDropHint()
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                accept(urls)
            } isTargeted: { targeted in
                dropping = targeted
            }
    }

    private func accept(_ urls: [URL]) -> Bool {
        guard let url = urls.first(where: { $0.pathExtension.lowercased() == "csv" }),
              !app.blocksSheetCommands, app.tour == nil else { return false }
        app.open(url)
        return true
    }
}

/// v18: the frame while a file is dragged over the Mac window.
private struct CSVDropHint: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Brand.accent.opacity(0.08))
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Brand.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            Label("Wochenplan hier ablegen", systemImage: "tray.and.arrow.down")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Brand.accent)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.regularMaterial, in: .capsule)
        }
        .padding(12)
        .allowsHitTesting(false)
    }
}

/// v11 P4.9: saves the backup Ablage → "Sicherung erstellen…" built (`AppModel.backupFile`): "Thalia Sicherung
/// 2026-11-23.csv", then `backup.last` and "Sicherung gespeichert" (`AppModel.backupSaved`).
private struct BackupExporter: View {
    let app: AppModel

    var body: some View {
        Color.clear
            .fileExporter(isPresented: isExporting, document: app.backupFile, contentType: .commaSeparatedText,
                          defaultFilename: BackupWriter.exportName(today: app.today)) { result in
                app.backupSaved(result)
            }
    }

    private var isExporting: Binding<Bool> {
        let model: AppModel = app
        return Binding(get: { model.backupFile != nil }, set: { if !$0 { model.backupFile = nil } })
    }
}
#endif

/// v11 P4.18: one calm line for a lasting sync problem – the store couldn't be opened (red, stays), iCloud off, no
/// iCloud account, iCloud full (orange, closed until the next launch). A tap opens Einstellungen (iCloud und Daten).
/// Nothing in the demo, on the practice page or for short network errors (`AppModel.syncProblem`).
struct SyncProblemBar: View {
    var compact = false
    @Environment(AppModel.self) private var app
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

    var body: some View {
        if let problem = app.visibleSyncProblem {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Button {
                    openSyncSettings()
                } label: {
                    Label(problem.text, systemImage: problem.symbol)
                        .font(textFont)
                        .foregroundStyle(tint(problem))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Öffnet Einstellungen – iCloud und Daten")
                if !problem.isCritical {
                    Button {
                        app.syncProblemDismissed = true
                    } label: {
                        Image(systemName: "xmark")
                            .font(Font.thaliaCaption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hinweis ausblenden")
                    .help("Bis zum nächsten Start ausblenden")
                }
            }
            .padding(.horizontal, compact ? 10 : 16)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private var textFont: Font {
        // v18: the 11-pt roles – on the Mac `.caption` and `.footnote` would be 10 pt.
        compact ? Font.thaliaCaption : Font.thaliaFootnote.weight(.medium)
    }

    /// Red when nothing is saved (the marks' readable red, R44), else orange.
    private func tint(_ problem: SyncProblem) -> Color {
        problem.isCritical ? Color("MarkMissedText") : Color.orange
    }

    private func openSyncSettings() {
        #if os(macOS)
        MacSettingsTab.select(.data)
        openSettings()
        NSApp.activate()
        #else
        guard !app.blocksSheetCommands else { return }
        app.sheet = .settings
        #endif
    }
}

extension AppSheet {
    /// v18: also a point's details (ⓘ on Today).
    /// v17: the short forms (day type, week context, conditional items) open at half height – the page stays in view
    /// behind them – and pull up to full height. Everything else opens at full height as before; iPad and Mac
    /// ignore detents.
    var detents: Set<PresentationDetent> {
        switch self {
        case .dayInfo, .weekInfo, .conditionals, .item, .quickNote: [.medium, .large]
        default: [.large]
        }
    }
}

/// The sheets any screen can open, toasts and undo. Shared by the window and the tour's practice page.
struct AppChrome: ViewModifier {
    @Bindable var app: AppModel
    let health: HealthService

    func body(content: Content) -> some View {
        content
            .sheet(item: $app.sheet) { sheet in
                SheetContent(sheet: sheet)
                    .presentationDetents(sheet.detents)
                    // v18: the accessibility screenshots' text size in every sheet, too.
                    .modifier(DemoTypeSize(size: app.demoTypeSize))
                    .environment(app)
                    .environment(health)
                    .modelContainer(app.container)
            }
            .toastHost(app)
            .undoableChanges(in: app.container.mainContext)
    }
}

private struct SheetContent: View {
    let sheet: AppSheet
    @Environment(AppModel.self) private var app

    var body: some View {
        shown
            .toastHost(app)
    }

    /// v11 P4.19: the tour's practice page offers nothing that reaches real things (import, past weeks, the PDF
    /// report, the trash, the archive, settings with the real reminders, Kv12: the AI sheets) – it says so instead.
    @ViewBuilder
    private var shown: some View {
        if app.isSandbox && isUnavailableInPractice {
            PracticeUnavailableView { app.sheet = nil }
        } else {
            content
        }
    }

    private var isUnavailableInPractice: Bool {
        switch sheet {
        case .importPlan, .importPast, .planWeek, .rangePDF, .trash, .archive, .settings, .settingsPage: return true
        // Kv12: the practice page reaches neither Claude nor the import.
        case .planWithAI, .aiCheck: return true
        // Kv13: nor „Thalia fragen“.
        case .aiChat: return true
        // Kv12 wave 3: the practice page neither starts nor accepts a share (its canned ones can be looked at).
        case .shareInvite, .acceptInvite: return true
        default: return false
        }
    }

    @ViewBuilder
    private var content: some View {
        switch sheet {
        case .create:
            ThaliaCreateSheet()
        case .importPlan(let prompt):
            ImportView(showPrompt: prompt)
        case .closeDay(let day):
            CloseDayView(day: day)
        case .closeWeek(let week):
            CloseWeekView(week: week)
        case .work(let draft):
            WorkEditor(draft: draft)
        case .measure(let code, let day):
            MeasureSheet(code: code, day: day)
        case .note(let note, let day):
            NoteEditor(note: note, day: day)
        case .item(let item, let day):
            ItemDetailView(item: item, day: day)
        case .quickNote(let target):
            QuickNoteSheet(target: target)
        case .newItem(let week, let category):
            ItemEditor(week: week, item: nil, presetCategory: category)
        case .editMeasure(let measure, let week, let category):
            MeasureDefinitionEditor(week: week, measure: measure, presetCategory: category)
        case .dayOverview(let day):
            GlanceSheet(day: day)
        case .conditionals(let day):
            ConditionalsSheet(day: day)
        case .focus(let day):
            FocusSheet(day: day)
        case .expenses(let day):
            ExpensesSheet(day: day)
        case .pdf(let kind):
            WeekReader(week: kind.week, today: app.today) { context in
                PDFPreviewSheet(kind: kind, context: context)
            }
        case .archive:
            NavigationStack {
                ArchiveView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            SheetCloseButton { app.sheet = nil }
                        }
                    }
            }
            .thaliaSheetFrame(width: 520, height: 680)
        case .dayInfo(let day):
            DayInfoEditor(day: day)
        case .weekInfo(let week):
            WeekInfoEditor(week: week)
        case .report(let week):
            ReportView(week: week)
        case .explainer(let explainer):
            ExplainerSheet(explainer: explainer)
        case .trash:
            TrashView()
        case .settings:
            NavigationStack {
                SettingsView()
            }
            .thaliaSheetFrame(width: 540, height: 760)
        case .settingsPage(let page):
            NavigationStack {
                SettingsView(initialPage: page)
            }
            .thaliaSheetFrame(width: 540, height: 760)
        case .weeklyGoals(let week):
            WeeklyGoalsSheet(week: week)
        case .planWeek(let week):
            ImportView(showPrompt: true, week: week)
        case .repeatPlan(let source, let target):
            ImportView(showPrompt: false, week: target, repeatFrom: source)
        case .editItem(let item):
            ItemEditor(week: WeekKey(item.weekKey) ?? app.selectedWeek, item: item)
        case .goalReview:
            GoalReviewView()
        case .importPast(let week):
            PastWeekImportView(week: week)
        case .rangePDF:
            RangePDFSheet()
        case .goalEntry(let day, let resultID):
            GoalEntrySheet(day: day, resultID: resultID)
        case .reading(let day, let itemID):
            ReadingProgressSheet(day: day, itemID: itemID)
        case .book(let item):
            BookEditor(item: item)
        case .readingList:
            ReadingListSheet()
        case .beginSegment:
            SegmentWizard()
        case .resultEditor(let result, let goalKey):
            ResultEditor(result: result, goalKey: goalKey)
        case .connectedApps:
            ConnectedAppsSheet()
        case .planBasis:
            PlanBasisPageSheet()
        case .quickFind:
            // v18 (WP25): „Punkt finden…“ – also on the tour's practice page (it only moves between its pages).
            QuickFindSheet()
        case .planWithAI(let week):
            // Kv12: „Woche mit Thalia planen“.
            WeekPlanningView(week: week)
        case .aiCheck:
            // Kv12: „Ziele prüfen lassen“.
            AIDocumentCheckView()
        case .aiChat:
            // Kv13: „Thalia fragen“.
            AIChatView()
        case .sharing:
            // Kv12 wave 3: „Teilen und Rechenschaft“ (the practice page has its own canned shares, nothing goes online).
            SharingPageSheet()
        case .shareInvite(let shareID):
            ShareInviteSheet(shareID: shareID)
        case .acceptInvite(let invite):
            AcceptInviteSheet(invite: invite, opensWeek: true)
        case .sharePartner(let id):
            PartnerWeekSheet(incomingID: id)
        case .shareFeedback(let id, let week):
            ShareFeedbackSheet(incomingID: id, week: week)
        case .shareDetail(let id):
            ShareDetailSheet(shareID: id)
        case .feedbackAnswers(let id, let week):
            // Kv13: what the person answered (after an answer link).
            FeedbackAnswersSheet(shareID: id, week: week)
        case .testNote(let editor):
            // Kv14: a test note (the demo's; in use `TestNoteCenter` shows it over everything).
            TestNoteSheet(store: app.testNotes, editor: editor) { app.sheet = nil }
        case .testNotes:
            // Kv14: „Testnotizen“ (the demo's made-up notes).
            NavigationStack {
                TestNotesListView(store: app.testNotes) { app.sheet = nil }
            }
            .thaliaSheetFrame(width: 560, height: 720)
        }
    }
}

/// Kv12 wave 2: „Thalia einrichten“ (`AppModel.onboarding`) – the presenter (`OnboardingPresenter`) needs a binding; the
/// practice page never sets it (`AppModel.openOnboarding`), so it opens only over the main window.
private struct OnboardingHost: ViewModifier {
    @Bindable var app: AppModel

    func body(content: Content) -> some View {
        content.modifier(OnboardingPresenter(request: $app.onboarding, app: app))
    }
}

/// Full screen on iPhone/iPad, a large sheet on the Mac.
struct TourPresenter: ViewModifier {
    @Bindable var app: AppModel
    let health: HealthService

    func body(content: Content) -> some View {
        #if os(iOS)
        content.fullScreenCover(item: $app.tour) { request in
            TourView(steps: request.steps, host: app) { app.finishTour() }
                .toastHost(app)
                .appearanceFromSettings()
        }
        #else
        content.sheet(item: $app.tour) { request in
            TourView(steps: request.steps, host: app) { app.finishTour() }
                .toastHost(app)
                .thaliaSheetFrame(width: 760, height: 800)
        }
        #endif
    }
}
