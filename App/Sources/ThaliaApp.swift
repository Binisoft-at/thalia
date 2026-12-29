import SwiftUI
import SwiftData
import UserNotifications
import BinisoftKit
import ThaliaCore
#if os(macOS)
import AppKit
import CoreServices
#endif

@main
struct ThaliaApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(MainWindowGuard.self) private var windowGuard
    #endif
    @State private var app: AppModel
    @State private var health = HealthService()

    init() {
        AppLog.bootstrap(appName: AppInfo.name)
        #if os(macOS)
        NSWindow.allowsAutomaticWindowTabbing = false
        #if DEBUG
        LaunchDiagnostics.start()
        #endif
        #endif
        BinisoftTips.configure()
        let opened = Persistence.shared
        let model = AppModel(container: opened.container, mode: opened.mode)
        _app = State(initialValue: model)
        // Kv14: „Testnotizen“ – the floating button, shaking and the screenshot prompt (iPhone/iPad), the windows (Mac).
        TestNoteCenter.shared.attach(model)
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        NotificationRouter.shared.route = { destination in model.route(destination) }
        #if os(iOS)
        // ✓ from the widget runs in the app's process when it can (R87).
        WidgetActions.handler = { action in model.applyWidgetAction(action) }
        // v18 (WP28): „+“ on a counter chip and „Rückgängig“ after a widget action, the same way.
        WidgetActions.counterHandler = { action in model.applyWidgetCounter(action) }
        WidgetActions.undoHandler = { last in model.undoWidgetAction(last) }
        #endif
        // v18: no reminder plan here any more – the first `.active` plans (RootView), or RootView's first task when no
        // scene change came. No permission prompt at launch: that comes after the tour or in Settings (R80).
    }

    var body: some Scene {
        let _ = diagBody("App")
        #if os(macOS)
        // One main window (R30): the File menu has no "New Window" (⌘N stays power-hours), tabs
        // are off, and every "open Thalia" goes through MainWindow.show, which brings the existing
        // window to the front. A single `Window` scene did not open at launch next to the menu bar
        // extra – not even after a reopen event – so this stays a WindowGroup.
        WindowGroup(id: "main") {
            mainContent
        }
        .defaultSize(width: 1180, height: 820)
        // v18: a fresh window fills most of its screen (up to 1440 × 940), centred – macOS keeps a size the user chose.
        .defaultWindowPlacement { _, context in
            let visible: CGRect = context.defaultDisplay.visibleRect
            let size: CGSize = MainWindow.idealSize(in: visible)
            let origin: CGPoint = CGPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
            return WindowPlacement(origin, size: size)
        }
        // macOS may otherwise finish launching without the main window (see MainWindowGuard).
        .defaultLaunchBehavior(.presented)
        .commands {
            // v11 P4.6: Darstellung → "Seitenleiste ausblenden".
            SidebarCommands()
            ThaliaCommands(app: app)
        }

        // v18: a settings window with toolbar tabs (`MacSettingsView`) – the iPhone's list stays the sheet's.
        Settings {
            MacSettingsView()
                .modifier(SettingsToastLayer(app: app))
                .environment(app)
                .environment(health)
                .modelContainer(app.container)
                .appearanceFromSettings()
                .frame(minWidth: MacSettingsView.width, minHeight: 640)
        }

        MenuBarExtra(isInserted: menuBarInserted) {
            MenuBarContent()
                .environment(app)
                .environment(health)
                .modelContainer(app.container)
                .appearanceFromSettings()
                .tint(Brand.accent)
        } label: {
            let _ = diagBody("MenuBarLabel")
            MenuBarLabel(title: app.menuBarTitle)
        }
        .menuBarExtraStyle(.window)
        #else
        let model: AppModel = app
        WindowGroup(id: "main") {
            mainContent
        }
        .defaultSize(width: 1180, height: 820)
        .commands {
            ThaliaCommands(app: app)
        }
        // v18 (WP20): iOS wakes Thalia now and then in the background (`BackgroundRefresh`): the connected apps' files
        // into the synced inbox, widget and reminders fresh.
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await BackgroundRefresh.run(model: model)
        }
        #endif
    }

    #if os(macOS)
    /// Thalia in the menu bar (R96), on by default, switch in Settings. Writes only real changes.
    private var menuBarInserted: Binding<Bool> {
        let model: AppModel = app
        return Binding(get: { model.menuBarEnabled }, set: { model.menuBarEnabled = $0 })
    }
    #endif

    private var mainContent: some View {
        MainWindowRoot(demoPanel: demoPanel)
            .environment(app)
            .environment(health)
            .modelContainer(app.container)
            .appearanceFromSettings()
            .tint(Brand.accent)
            .modifier(DemoTypeSize(size: app.demoTypeSize))
    }

    /// v18: the CI screenshots `menubar` and `settings-window` (Mac, `-Demo` only) show that panel in the main window.
    private var demoPanel: String? {
        guard app.launch.isDemo else { return nil }
        return app.launch.screen
    }
}

/// The main window's content: RootView – v18: on the Mac, for the demo screenshots `menubar` and `settings-window`, the
/// menu bar's panel or the settings window's tabs instead (neither is a window CI can capture by itself).
private struct MainWindowRoot: View {
    let demoPanel: String?

    var body: some View {
        #if os(macOS)
        if demoPanel == "menubar" {
            MacDemoPanel(width: 340) {
                MenuBarContent()
            }
        } else if demoPanel == "settings-window" {
            MacDemoPanel(width: MacSettingsView.width) {
                MacSettingsView(inSettingsWindow: false)
                    .frame(minHeight: 560)
            }
        } else {
            RootView()
        }
        #else
        RootView()
        #endif
    }
}

#if os(macOS)
/// v18: a panel on the window's background for the demo screenshots (`MainWindowRoot`).
private struct MacDemoPanel<Content: View>: View {
    let width: CGFloat
    let content: Content

    init(width: CGFloat, @ViewBuilder content: () -> Content) {
        self.width = width
        self.content = content()
    }

    var body: some View {
        content
            .frame(width: width)
            .background(Color.surfaceCard, in: .rect(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Color.hairline)
            }
            .padding(Space.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.surfaceBackground)
    }
}
#endif

/// v18: the accessibility screenshots' text size (`-Demo -DemoScreen today-ax` → AX3, `AppModel.demoTypeSize`); nil keeps
/// the system's size.
struct DemoTypeSize: ViewModifier {
    let size: DynamicTypeSize?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let size {
            content.dynamicTypeSize(size)
        } else {
            content
        }
    }
}

#if os(macOS)
/// The one main window on the Mac (R30): shows the existing window if there is one, and opens a
/// new one only when it was closed.
@MainActor
enum MainWindow {
    /// v18: a fresh window's size – up to 1440 × 940, a little smaller than the screen's free area, never below the
    /// window's minimum (900 × 620, `MacRoot`).
    nonisolated static func idealSize(in visible: CGRect) -> CGSize {
        let width: CGFloat = max(900, min(1440, visible.width - 48))
        let height: CGFloat = max(620, min(940, visible.height - 24))
        return CGSize(width: width, height: height)
    }

    static var existing: NSWindow? {
        NSApp.windows.first { window in
            (window.identifier?.rawValue.hasPrefix("main") ?? false) && (window.isVisible || window.isMiniaturized)
        }
    }

    /// v11 P4.2: the `openWindow` a command, the menu bar window or the Settings window handed over last – for
    /// `showWithoutEnvironment` while another Thalia window shows (a "reopen" event then opens nothing).
    private static var opener: OpenWindowAction?

    /// v11 P4.2: keeps `openWindow` of a view that stays on screen without the main window (the Settings window).
    static func remember(_ openWindow: OpenWindowAction) {
        opener = openWindow
    }

    static func show(_ openWindow: OpenWindowAction) {
        opener = openWindow
        if let window = existing {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
        NSApp.activate()
    }

    /// v11 P4.2: the same where no `openWindow` is at hand (`AppModel.route`, a tapped reminder, a Shortcut):
    /// the existing window comes to the front; when it was closed, Thalia sends itself the "reopen" Apple event a
    /// click on the Dock icon sends, which makes SwiftUI open it (as the kit's MainWindowGuard does at launch –
    /// copied here, the kit stays unchanged).
    static func showWithoutEnvironment() {
        if NSApp.isHidden { NSApp.unhide(nil) }
        if let window = existing {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        NSApp.activate()
        // Einstellungen (or another window) in front: AppKit counts "reopen" as handled then and opens nothing –
        // the remembered `openWindow` opens the main window instead.
        if let opener, NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
            opener(id: "main")
            return
        }
        let target = NSAppleEventDescriptor(processIdentifier: ProcessInfo.processInfo.processIdentifier)
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass),
            eventID: AEEventID(kAEReopenApplication),
            targetDescriptor: target,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        do {
            _ = try event.sendEvent(options: [.noReply], timeout: 2)
        } catch {
            AppLog.warning("Reopen event failed: \(error.localizedDescription)", category: "launch")
        }
    }
}

/// The Mac Settings window is a toast layer while it is in front: import and archive open inside
/// it (R24), so their "Widerrufen" shows there and not behind it on the main window (R13).
/// The host sits on an empty overlay, so the settings content keeps its state when it toggles.
private struct SettingsToastLayer: ViewModifier {
    let app: AppModel
    @Environment(\.controlActiveState) private var activeState

    func body(content: Content) -> some View {
        content.overlay {
            if activeState != .inactive {
                Color.clear.toastHost(app)
            }
        }
    }
}
#endif

/// Menu bar commands and keyboard shortcuts (Mac, iPad with a keyboard). While the tour is open
/// they act on its practice page. A command that opens a sheet is disabled – and does nothing –
/// while a sheet holds unsaved input (R14); ⌘↩ / ⇧⌘↩ in the matching closing sheet close (R39).
/// v11 P4.2: on the Mac every command that shows something brings the main window to the front first – or
/// opens it when it was closed (Einstellungen in front, no window at all).
struct ThaliaCommands: Commands {
    let app: AppModel
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    /// v18: Hilfe → „Tastaturkürzel“ opens the settings window on its tab „Hilfe“.
    @Environment(\.openSettings) private var openSettings
    #endif

    var body: some Commands {
        let _ = diagBody("Commands")
        // Kv12 wave 2: power-hours switched off in „Mein Tracking“ – no power-hours commands.
        let tracksPowerHours: Bool = app.store.trackingRules.usesPowerHours
        CommandGroup(replacing: .newItem) {
            // v18: Fokus instead while the power-hours come from Theo (`AppModel.powerHoursSheet`).
            if tracksPowerHours {
                Button("Power-Hours erfassen…") { present { $0.powerHoursSheet(day: $0.captureDay) } }
                    .keyboardShortcut("n")
                    .disabled(isBlocked)
            }
            Button("Erfassen…") { present { _ in .create } }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(isBlocked)
            Button("Notiz…") { present { .note(nil, $0.captureDay) } }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(isBlocked)
            Button("Messwert eintragen…") { present { .measure(code: "", day: $0.captureDay) } }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(isBlocked)
            // v10: the same as "Erfassen" → "Jahresziel eintragen" / "Lesen", on the day shown; v11 P4.21: ⌥⌘J, ⌥⌘L.
            Button("Jahresziel eintragen…") { present { .goalEntry($0.captureDay, resultID: nil) } }
                .keyboardShortcut("j", modifiers: [.command, .option])
                .disabled(isBlocked)
            Button("Lesen…") { present { .reading($0.captureDay, itemID: nil) } }
                .keyboardShortcut("l", modifiers: [.command, .option])
                .disabled(isBlocked)
            Divider()
            Button("Tag abschließen…") { closeDay() }
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(isBlocked && !isCloseDayOpen)
            Button("Woche abschließen…") { closeWeek() }
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(isBlocked && !isCloseWeekOpen)
            Divider()
            // v11 P4.19: nothing that reaches real data while the tour's practice page is open.
            Button("Wochenplan importieren…") { present { _ in .importPlan(prompt: true) } }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(isBlocked || isTourOpen)
            // Kv12: the planning with Claude (the week the import would pick) and the check of a goals document.
            Button(WeekPlanningEntry.menuTitle) { present { .planWithAI($0.weekToPlan()) } }
                .disabled(isBlocked || isTourOpen)
            Button("Ziele prüfen lassen…") { present { _ in .aiCheck } }
                .disabled(isBlocked || isTourOpen)
            // Kv13: the chat with Claude about the goals and weeks.
            Button("Thalia fragen…") { present { _ in .aiChat } }
                .disabled(isBlocked || isTourOpen)
            // v8: past weeks and several weeks as one PDF.
            Button("Vergangene Woche nachtragen…") { present { _ in .importPast(nil) } }
                .disabled(isBlocked || isTourOpen)
            Button("Zeitraum als PDF…") { present { _ in .rangePDF } }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(isBlocked || isTourOpen)
            // Kv12 wave 3: „Teilen und Rechenschaft“ as a sheet on the main window (the Mac has no settings tab for it).
            Button("Teilen und Rechenschaft…") { present { _ in .sharing } }
                .disabled(isBlocked || isTourOpen)
            #if os(macOS)
            // v11 P4.9: the whole backup (the same as Einstellungen → Deine Daten), always of the real data.
            Divider()
            Button("Sicherung erstellen…") { makeBackup() }
                .disabled(isBlocked || isTourOpen || app.isMakingBackup)
            #endif
        }
        // v18: Ablage → „Woche drucken…“ (⌘P) opens the week's PDF, which prints. Grey while a PDF is open – its own
        // „Drucken“ (⌘P) acts then.
        CommandGroup(replacing: .printItem) {
            Button("Woche drucken…") { printWeek() }
                .keyboardShortcut("p")
                .disabled(isBlocked || isTourOpen || isPDFOpen)
        }
        #if os(macOS)
        // v18: Darstellung – the two right columns as switches with a checkmark (they were in „Gehe zu“).
        CommandGroup(after: .sidebar) {
            Toggle("Heute im Blick", isOn: action(isOn: isGlanceShown) { showGlance() })
                .keyboardShortcut("0")
                .disabled(isGlanceBlocked)
            // v11 P4.6: the week table's right column (the shortcut moved here from its toolbar button).
            Toggle("Wochenübersicht", isOn: action(isOn: isWeekSummaryShown) { toggleWeekSummary() })
                .keyboardShortcut("0", modifiers: [.command, .option])
                .disabled(isBlocked)
        }
        #endif
        CommandMenu("Gehe zu") {
            // v18 (WP25): an item, a category or a page by typing – on the day shown.
            Button("Punkt finden…") { present { _ in .quickFind } }
                .keyboardShortcut("k")
                .disabled(isBlocked)
            Divider()
            // v11 P4.5: a page change would close a local window with typed input (Ziele, a goal's page, the reading
            // list) – grey while one holds some, like the sheet commands.
            Button("Heute") { goTo(.today) }
                .keyboardShortcut("1")
                .disabled(isBlocked)
            Button("Woche") { goTo(.week) }
                .keyboardShortcut("2")
                .disabled(isBlocked)
            Button("Ziele") { goTo(.goals) }
                .keyboardShortcut("3")
                .disabled(isBlocked)
            Button("Rückblick") { goTo(.review) }
                .keyboardShortcut("4")
                .disabled(isBlocked)
            Divider()
            #if os(iOS)
            Button("Heute im Blick") { showGlance() }
                .keyboardShortcut("0")
                .disabled(isGlanceBlocked)
            // v11 P4.6: the week table's right column (the shortcut moved here from its toolbar button).
            Button("Wochenübersicht") { toggleWeekSummary() }
                .keyboardShortcut("0", modifiers: [.command, .option])
                .disabled(isBlocked)
            #endif
            if tracksPowerHours {
                Button("Fokus (Power-Hours)") { present { .focus($0.selectedDay) } }
                    .keyboardShortcut("5")
                    .disabled(isBlocked)
            }
            // v11 P4.3: the day shown, like every other capture command.
            Button("Ausgaben") { present { .expenses($0.captureDay) } }
                .keyboardShortcut("6")
                .disabled(isBlocked)
            Divider()
            Button("Vorheriger Tag") { moveDay(by: -1) }
                .keyboardShortcut("[")
                .disabled(!isOnToday)
            Button("Nächster Tag") { moveDay(by: 1) }
                .keyboardShortcut("]")
                .disabled(!isOnToday)
            // v11 P6.15: one "Zu heute" – on Woche the running week, everywhere else today.
            Button("Zu heute") { goToNow() }
                .keyboardShortcut("t")
                .disabled(isBlocked)
            Divider()
            Button("Vorige Kategorie") { app.commandTarget.moveTodayPage(by: -1) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                .disabled(!isOnToday)
            Button("Nächste Kategorie") { app.commandTarget.moveTodayPage(by: 1) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                .disabled(!isOnToday)
            Divider()
            // v11 P4.3: on Heute a week back or ahead from the day shown, on Woche the week shown.
            Button("Vorige Woche") { moveWeek(by: -1) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
                .disabled(!canMoveWeek)
            Button("Nächste Woche") { moveWeek(by: 1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
                .disabled(!canMoveWeek)
            Divider()
            Button("Zuletzt gelöscht") { present { _ in .trash } }
                .disabled(isBlocked || isTourOpen)
        }
        CommandGroup(replacing: .help) {
            Button("Thalia-Tour") { startTour() }
                .disabled(isBlocked)
            Button("Wie wird gerechnet?") { present { _ in .explainer(.scoring) } }
                .disabled(isBlocked)
            Button("Power-Hours") { present { _ in .explainer(.powerHours) } }
                .disabled(isBlocked)
            #if os(macOS)
            Divider()
            // v18: every shortcut of these menus, in Einstellungen → Hilfe.
            Button("Tastaturkürzel") { showShortcuts() }
            #endif
            Divider()
            // Kv14: „Testnotizen“ – also while a sheet is open (the note takes the screen as it is).
            Button("Testnotiz hinzufügen…") { TestNoteCenter.shared.beginNote() }
                .keyboardShortcut("t", modifiers: [.command, .control])
            Button("Testnotizen…") { TestNoteCenter.shared.showList() }
        }
    }

    // MARK: State

    private var isBlocked: Bool { app.commandTarget.blocksSheetCommands }

    /// v11 P4.19: the tour is open (its practice page has the menu commands).
    private var isTourOpen: Bool { app.tour != nil || app.tourModel != nil }

    private var isCloseDayOpen: Bool {
        if case .closeDay = app.commandTarget.sheet { return true }
        return false
    }

    private var isCloseWeekOpen: Bool {
        if case .closeWeek = app.commandTarget.sheet { return true }
        return false
    }

    /// v18: a PDF is open (a week's or day's, or the range report) – its own ⌘P prints.
    private var isPDFOpen: Bool {
        let sheet: AppSheet? = app.commandTarget.sheet
        if case .pdf = sheet { return true }
        if case .rangePDF = sheet { return true }
        return false
    }

    #if os(macOS)
    /// v18: Darstellung → „Heute im Blick“ has its checkmark while the column shows next to Today.
    private var isGlanceShown: Bool {
        isOnToday && app.commandTarget.showsGlanceColumn
    }

    /// v18: Darstellung → „Wochenübersicht“ has its checkmark while the column shows next to the week table.
    private var isWeekSummaryShown: Bool {
        isOnWeek && app.commandTarget.showsWeekSummaryColumn
    }

    /// v18: a menu switch that shows `isOn` (read with the menu) and runs `run` when chosen – the column commands keep
    /// their own logic (switching to the page, the sheet while the window is too narrow).
    private func action(isOn: Bool, run: @escaping () -> Void) -> Binding<Bool> {
        Binding(get: { isOn }, set: { _ in run() })
    }
    #endif

    /// Day and category commands only act on Today (R35, R62).
    private var isOnToday: Bool { isShowing(.today) }

    /// v11 P4.3, P6.15: the week table is shown.
    private var isOnWeek: Bool { isShowing(.week) }

    /// v11 P4.3: "Vorige/Nächste Woche" on Heute and Woche – not on Ziele and Rückblick.
    private var canMoveWeek: Bool { isOnToday || isOnWeek }

    private func isShowing(_ tab: AppTab) -> Bool {
        let target = app.commandTarget
        #if os(macOS)
        return (target.sidebar ?? .today) == tab
        #else
        return target.tab == tab
        #endif
    }

    /// The Mac toggles a column, so nothing is lost – unless the window is too narrow for it and the sheet opens
    /// (P4.1), or it switches to Heute from another page (a local window with typed input would close, P4.5); iPad
    /// opens a sheet.
    private var isGlanceBlocked: Bool {
        #if os(macOS)
        return isBlocked && (!app.commandTarget.fitsGlanceInspector || !isOnToday)
        #else
        return isBlocked
        #endif
    }

    // MARK: Actions

    /// v11 P4.2: the main window to the front (opened when it was closed). Returns whether it was the main window
    /// already – a closing sheet on it may then close (⌘↩), otherwise it only comes to the front.
    @discardableResult
    private func showMainWindow() -> Bool {
        #if os(macOS)
        let wasMain: Bool = NSApp.isActive && (MainWindow.existing?.isMainWindow ?? false)
        MainWindow.show(openWindow)
        return wasMain
        #else
        return true
        #endif
    }

    /// Opens a sheet on the command target – unless a sheet with unsaved input is open (R14).
    private func present(_ make: (AppModel) -> AppSheet) {
        let target = app.commandTarget
        guard !target.blocksSheetCommands else { return }
        showMainWindow()
        target.sheet = make(target)
    }

    /// ⌘1–⌘4. v11 P5.12: ⌘1 gives Today's list the keys 1–4 right away.
    private func goTo(_ tab: AppTab) {
        guard !isBlocked else { return }
        showMainWindow()
        app.sidebar = tab
        app.tab = tab
        if tab == .today { app.focusTodayPage = true }
    }

    /// ⌘↩: in the open day-closing sheet it closes the day (R39), else it opens the right day (R18).
    private func closeDay() {
        let target = app.commandTarget
        let wasMain: Bool = showMainWindow()
        if case .closeDay = target.sheet {
            if wasMain { target.closeRequest += 1 }
            return
        }
        guard !target.blocksSheetCommands else { return }
        target.sheet = .closeDay(target.dayToClose(showing: target.selectedDay))
    }

    /// ⇧⌘↩: the same for the week (R40). v11 P4.3: on Heute the week of the day shown.
    private func closeWeek() {
        let target = app.commandTarget
        let wasMain: Bool = showMainWindow()
        if case .closeWeek = target.sheet {
            if wasMain { target.closeRequest += 1 }
            return
        }
        guard !target.blocksSheetCommands else { return }
        let week: WeekKey = isOnToday ? target.selectedDay.week : target.selectedWeek
        target.sheet = .closeWeek(week)
    }

    /// ⌘0 – Mac: the right column next to Today (R59), the sheet while the window is too narrow (P4.1);
    /// iPad: the sheet. The day shown.
    private func showGlance() {
        let target = app.commandTarget
        #if os(macOS)
        showMainWindow()
        guard !isGlanceBlocked else { return }
        #else
        guard !target.blocksSheetCommands else { return }
        #endif
        target.showDayOverview(target.captureDay)
    }

    /// ⌘P (v18): the PDF of the week shown – on Heute the week of the day shown. It prints from there.
    private func printWeek() {
        let target = app.commandTarget
        guard !target.blocksSheetCommands, !isTourOpen, !isPDFOpen else { return }
        let week: WeekKey = isOnToday ? target.selectedDay.week : target.selectedWeek
        showMainWindow()
        target.sheet = .pdf(.week(week))
    }

    /// ⌥⌘0 (P4.6).
    private func toggleWeekSummary() {
        guard !isBlocked else { return }
        showMainWindow()
        app.commandTarget.toggleWeekSummary()
    }

    private func moveDay(by offset: Int) {
        guard isOnToday else { return }
        let target = app.commandTarget
        target.selectedDay = target.selectedDay.adding(days: offset)
    }

    /// v11 P4.3: day and week stay independent (R1) – on Heute the day shown moves by a week (like its title
    /// menu), on Woche the week shown.
    private func moveWeek(by offset: Int) {
        let target = app.commandTarget
        if isOnToday {
            target.selectedDay = target.selectedDay.adding(days: 7 * offset)
        } else if isOnWeek {
            target.selectedWeek = target.selectedWeek.adding(weeks: offset)
        }
    }

    /// ⌘T (P6.15): on Woche back to the running week, everywhere else to today.
    private func goToNow() {
        guard !isBlocked else { return }
        showMainWindow()
        let target = app.commandTarget
        if isOnWeek {
            target.refreshToday()
            target.selectedWeek = target.today.week
        } else {
            target.goToToday()
        }
    }

    /// Ablage → "Sicherung erstellen…" (P4.9): the real model, never the practice page.
    private func makeBackup() {
        guard !isTourOpen else { return }
        showMainWindow()
        app.makeBackup()
    }

    private func startTour() {
        guard !app.commandTarget.blocksSheetCommands else { return }
        showMainWindow()
        app.startTour()
    }

    #if os(macOS)
    /// v18: Hilfe → „Tastaturkürzel“: the settings window on its tab „Hilfe“ (an open one switches to it).
    private func showShortcuts() {
        MacSettingsTab.select(.help)
        openSettings()
        NSApp.activate()
    }
    #endif
}
