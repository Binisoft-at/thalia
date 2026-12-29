import SwiftUI
import SwiftData
import CoreData
import CloudKit
import BinisoftKit
import ThaliaCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum AppTab: Hashable {
    case today, week, goals, review
}

/// A page of the Today pager: one category, or the day itself (notes, closing).
enum TodayPage: Hashable {
    case category(String)
    case day
}

/// What a work sheet starts with.
struct WorkDraft: Identifiable {
    let id = UUID()
    var block: WorkBlock?
    var day: DayKey
    /// Empty from the global "+": the area is chosen on purpose (K1).
    var categoryKey: String = ""
    var powerHours: Double = 1
}

enum Explainer: String, Identifiable {
    case scoring, powerHours, marks, suggestions
    var id: String { rawValue }
}

/// Every sheet the app can show. One place, so any screen (and the tour) can open any sheet.
enum AppSheet: Identifiable {
    case create
    case importPlan(prompt: Bool)
    case closeDay(DayKey)
    case closeWeek(WeekKey)
    case work(WorkDraft)
    case measure(code: String, day: DayKey)
    case note(DayNote?, DayKey)
    case item(PlanItem, DayKey)
    /// Kv11: "Notiz…" from a long press – only the text field.
    case quickNote(QuickNoteTarget)
    case newItem(WeekKey, categoryKey: String?)
    case editMeasure(MeasureDefinition?, WeekKey, categoryKey: String?)
    case dayOverview(DayKey)
    case conditionals(DayKey)
    case archive
    case pdf(PDFKind)
    /// Focus for a day (R22).
    case focus(DayKey)
    case expenses(DayKey)
    case dayInfo(DayKey)
    case weekInfo(WeekKey)
    case report(WeekKey)
    case explainer(Explainer)
    case trash
    case settings
    /// All weekly targets with their pace (R16).
    case weeklyGoals(WeekKey)
    /// Plan exactly this week: import with the prompt (R56).
    case planWeek(WeekKey)
    /// Repeat a week's plan for another one, through the normal preview (R92).
    case repeatPlan(from: WeekKey, to: WeekKey)
    /// The item editor straight away (R63).
    case editItem(PlanItem)
    /// Prepare the goal review (R95).
    case goalReview
    /// v8: enter a past week (plan, CSV from documents, or just its score); nil lets the window choose.
    case importPast(WeekKey?)
    /// v8: several weeks as one PDF report.
    case rangePDF
    /// v10 (§1.2.6): "Jahresziel eintragen" for a day – abhaken, +1 or a value (nil lets the sheet choose the result).
    case goalEntry(DayKey, resultID: String?)
    /// v10 (§1.3): "Lesen" – "bis Seite" / "+ Seiten" for a day (nil lets the sheet choose the book).
    case reading(DayKey, itemID: String?)
    /// v10: the book window (nil: a new book).
    case book(ListItem?)
    /// v10: the reading list in a sheet of its own (the tour's practice page).
    case readingList
    /// v10 (§1.4.2): "Neuen Abschnitt beginnen…".
    case beginSegment
    /// v10: a result of an annual goal (nil: a new one for `goalKey`).
    case resultEditor(GoalResult?, goalKey: String)
    /// v10 (§1.5.5): Einstellungen → "Verbundene Apps" as a sheet (screenshots, the tour).
    case connectedApps
    /// v11 (§1.8.2): Einstellungen with one of its pages open on top (`-DemoScreen backup`: "Sicherungen").
    case settingsPage(SettingsPage)
    /// v12 (§1.1.4): the Planbasis as a sheet of its own (the tour's card, `-DemoScreen plan-basis`).
    case planBasis
    /// v18 (WP25): „Punkt finden…“ (⌘K) – an item, a category or a page by typing (`QuickFindSheet`).
    case quickFind
    /// Kv12: „Woche mit Thalia planen“ – the planning steps for this week (the planned one), Claude writes the plan
    /// (`WeekPlanningView`); the result goes through the import's preview.
    case planWithAI(WeekKey)
    /// Kv12: „Ziele prüfen lassen“ – a document against the goals and the plan (`AIDocumentCheckView`).
    case aiCheck
    /// Kv13: „Thalia fragen“ – the chat with Claude about the goals and weeks (`AIChatView`); proposed changes go
    /// through the import's preview.
    case aiChat
    /// Kv12 wave 3: „Teilen und Rechenschaft“ as a sheet (`SharingPageSheet`; the Mac's Ablage menu, `-DemoScreen
    /// share-settings`).
    case sharing
    /// Kv12 wave 3: „Person einladen“ – nil a new invite (scope, way, consent), a share's id its invite (QR code, link).
    case shareInvite(String?)
    /// Kv12 wave 3: „Einladung annehmen“ – a thalia://teilen link (`open(_:)`, before every other rule) or pasted text.
    case acceptInvite(ShareInvite)
    /// Kv12 wave 3: the week a followed person shares (`IncomingShare.id`, the invite's token).
    case sharePartner(String)
    /// Kv12 wave 3: „Rückmeldung geben“ for a followed person's week.
    case shareFeedback(String, WeekKey)
    /// Kv12 wave 3: one of this person's shares (`OutgoingShare.id`) as a sheet – `-DemoScreen share-detail`.
    case shareDetail(String)
    /// Kv13: what a person answered for a week (`OutgoingShare.id`) – after an answer link, `-DemoScreen feedback-answers`.
    case feedbackAnswers(String, WeekKey)
    /// Kv14: „Testnotiz“ as the app's sheet – only the demo (`-DemoScreen test-note`); in use `TestNoteCenter` shows it.
    case testNote(TestNoteEditor)
    /// Kv14: „Testnotizen“ – the list with its ways out, as the app's sheet only in the demo (`-DemoScreen test-notes`).
    case testNotes

    var id: String {
        switch self {
        case .create: "create"
        case .importPlan(let prompt): "import-\(prompt)"
        case .closeDay(let day): "close-" + day.string
        case .closeWeek(let week): "close-week-" + week.string
        case .work(let draft): "work-" + draft.id.uuidString
        case .measure(let code, let day): "measure-\(code)-\(day.string)"
        case .note(let note, let day): "note-\(note?.uuid.uuidString ?? "new")-\(day.string)"
        case .item(let item, let day): "item-\(item.uuid.uuidString)-\(day.string)"
        case .quickNote(let target): target.id
        case .newItem(let week, let category): "new-item-\(week.string)-\(category ?? "")"
        case .editMeasure(let measure, let week, _): "edit-measure-\(measure?.uuid.uuidString ?? "new")-\(week.string)"
        case .dayOverview(let day): "overview-" + day.string
        case .conditionals(let day): "conditionals-" + day.string
        case .archive: "archive"
        case .pdf(let kind): "pdf-" + kind.id
        case .focus(let day): "focus-" + day.string
        case .expenses(let day): "expenses-" + day.string
        case .dayInfo(let day): "day-" + day.string
        case .weekInfo(let week): "week-" + week.string
        case .report(let week): "report-" + week.string
        case .explainer(let explainer): "explainer-" + explainer.rawValue
        case .trash: "trash"
        case .settings: "settings"
        case .weeklyGoals(let week): "weekly-goals-" + week.string
        case .planWeek(let week): "plan-" + week.string
        case .repeatPlan(let from, let to): "repeat-\(from.string)-\(to.string)"
        case .editItem(let item): "edit-item-" + item.uuid.uuidString
        case .goalReview: "goal-review"
        case .importPast(let week): "import-past-" + (week?.string ?? "any")
        case .rangePDF: "range-pdf"
        case .goalEntry(let day, let resultID): "goal-entry-\(day.string)-\(resultID ?? "any")"
        case .reading(let day, let itemID): "reading-\(day.string)-\(itemID ?? "any")"
        case .book(let item): "book-" + (item?.id ?? "new")
        case .readingList: "reading-list"
        case .beginSegment: "begin-segment"
        case .resultEditor(let result, let goalKey): "result-editor-\(result?.id ?? "new")-\(goalKey)"
        case .connectedApps: "connected-apps"
        case .settingsPage(let page): "settings-" + page.rawValue
        case .planBasis: "plan-basis"
        case .quickFind: "quick-find"
        case .planWithAI(let week): "plan-ai-" + week.string
        case .aiCheck: "ai-check"
        case .aiChat: "ai-chat"
        // Kv12 wave 3: never a whole token in an id.
        case .sharing: "sharing"
        case .shareInvite(let shareID): "share-invite-" + (shareID ?? "new")
        case .acceptInvite(let invite): "accept-invite-" + String(invite.token.prefix(8))
        case .sharePartner(let id): "share-partner-" + String(id.prefix(8))
        case .shareFeedback(let id, let week): "share-feedback-\(id.prefix(8))-\(week.string)"
        case .shareDetail(let id): "share-detail-" + String(id.prefix(8))
        case .feedbackAnswers(let id, let week): "feedback-answers-\(id.prefix(8))-\(week.string)"
        case .testNote: "test-note"
        case .testNotes: "test-notes"
        }
    }
}

/// v11 P2.9: the last save that failed on this device – when, and the system's text.
struct SaveFailure: Equatable {
    let date: Date
    let message: String
}

/// v11 P4.18: a lasting reason why Thalia doesn't sync (or doesn't save) – worth a line on the main screen. Never
/// a short network error or an account still being checked (`SyncGerman.isPersistentProblem`).
struct SyncProblem: Equatable {
    enum Kind: Equatable {
        /// The store couldn't be opened: nothing is saved.
        case memory
        /// iCloud is off: only this device.
        case local
        case noAccount
        case quotaFull
    }

    let kind: Kind

    var text: String {
        switch kind {
        case .memory: "Thalia kann gerade nicht speichern – Einträge gehen beim Beenden verloren."
        case .local: "Nur auf diesem Gerät – iCloud-Abgleich ist aus."
        case .noAccount: "Nicht bei iCloud angemeldet – Thalia gleicht nicht ab."
        case .quotaFull: "iCloud voll – Thalia gleicht nicht mehr ab."
        }
    }

    /// Red and not to be dismissed (data is lost); the others are orange and can be hidden until the next launch.
    var isCritical: Bool { kind == .memory }

    var symbol: String {
        switch kind {
        case .memory: "exclamationmark.triangle.fill"
        case .local: "icloud.slash"
        case .noAccount: "person.crop.circle.badge.exclamationmark"
        case .quotaFull: "exclamationmark.icloud"
        }
    }
}

struct TourRequest: Identifiable {
    let id = UUID()
    let steps: [TourStep<ThaliaTourSnapshot>]
    /// v18: the index in `steps` the tour opens at („Tour fortsetzen“); 0 is the first step.
    var startAt: Int = 0
}

/// App-wide UI state shared by all windows. The tour's practice page gets its own instance on
/// its own in-memory store (`isSandbox`), so nothing done there touches real data.
@MainActor
@Observable
final class AppModel {
    let container: ModelContainer
    let mode: StorageMode
    let sync: SyncMonitor
    let toasts: ToastCenter
    let launch: LaunchOptions
    /// v18: the text size of an accessibility screenshot (`-Demo -DemoScreen today-ax` → AX3); nil everywhere else.
    let demoTypeSize: DynamicTypeSize?
    let isSandbox: Bool

    var tab: AppTab = .today
    var sidebar: AppTab? = .today
    var sheet: AppSheet?
    var tour: TourRequest?
    /// Kv12 wave 2: „Thalia einrichten“ while it is open (`OnboardingPresenter` in RootView: full screen on iPhone, a sheet
    /// on iPad and the Mac). Never on the tour's practice page (`openOnboarding`).
    var onboarding: OnboardingRequest?
    /// Kv12 wave 3: an invite opened while „Thalia einrichten“ was open – „Einladung annehmen“ follows when it closes.
    @ObservationIgnored var pendingInvite: ShareInvite?
    /// The day the Today screen records (today unless you look back).
    var selectedDay: DayKey = .today()
    /// The page Today shows (nil: the first category with something open).
    var todayPage: TodayPage?
    /// Audit v12: the day `todayPage` was picked for together with a change of day ("Heute im Blick" of another
    /// day) – Today keeps that page instead of starting the new day at its first open page.
    @ObservationIgnored var todayPageDay: DayKey?
    /// The week the Week screen shows.
    var selectedWeek: WeekKey = DayKey.today().week
    /// The practice page's model while the tour is open: menu commands act there.
    var tourModel: AppModel?
    /// A CSV opened from Files / "Open in" – the import sheet picks it up.
    var pendingImport: URL?
    /// v18 (WP20): a goal page asked for by a link (thalia://goal/3) – Ziele opens it and sets this back to nil.
    var pendingGoalKey: String?
    /// v18 (WP30): the annual goal whose page Ziele shows (its key) – for Handoff (`handoffRoute`); the goal's page sets it
    /// while it is on screen. Nil: Ziele itself.
    var shownGoalKey: String?
    /// v18 (WP20, Mac): a link asked for the settings window (thalia://settings) – RootView opens it and sets this back.
    var settingsWindowRequested = false
    /// v18 (WP25): the item (its code) „Punkt finden…“ opened – Today's category page selects it once its list has the
    /// keys (`CategoryPage.takeFocusIfAsked`), so 1–4 mark it right away, and sets this back to nil.
    var pendingItemSelection: String?
    /// v18 (WP25): the text „Punkt finden…“ starts with – set only for its screenshot (`-DemoScreen quick-find`); the sheet
    /// takes it once.
    @ObservationIgnored var quickFindStartQuery: String = ""
    /// Today's date; follows the system day (midnight, time zone change, back in the app) (R1).
    var today: DayKey = .today()
    /// Today's pages in order, set by the Today pager; ⌥⌘↓ / ⌥⌘↑ move through them (R35).
    var todayPageOrder: [TodayPage] = []
    /// An open sheet holds typed input that isn't saved yet (R14), set by `unsavedInput(_:in:)`.
    var hasUnsavedInput = false
    /// +1 for ⌘↩ / ⇧⌘↩ while the matching closing sheet is open: it closes instead of reopening (R39).
    var closeRequest = 0
    /// Number of toast layers (main window, sheets on top) – only the topmost shows the toast (R13).
    var toastLevel = 0
    /// The toast layers in the order they appeared; the last one is on top (R13).
    private(set) var toastHosts: [UUID] = []
    /// Height of the Mac main window, so sheets fit into it (R15).
    var mainWindowHeight: CGFloat = 800
    /// v11 P4.1: width of the Mac main window, measured by MacRoot next to its height.
    var mainWindowWidth: CGFloat {
        get { mainWindowWidthStorage }
        set {
            let previous: CGFloat = roomWidth
            mainWindowWidthStorage = newValue
            updateInspectorFits(previousWidth: previous)
        }
    }
    private var mainWindowWidthStorage: CGFloat = 1180
    /// v11 P4.1: width of the Mac main window's detail column, measured in MacRoot's detail closure – the same
    /// whether an inspector takes room in it or not (the sidebar can be dragged). It decides whether the
    /// inspectors fit (`fitsGlanceInspector`, `fitsWeekSummary`). Never measured on iPhone and iPad.
    var detailWidth: CGFloat {
        get { detailWidthStorage }
        set {
            let previous: CGFloat = roomWidth
            detailWidthStorage = newValue
            updateInspectorFits(previousWidth: previous)
        }
    }
    private var detailWidthStorage: CGFloat = 950
    /// v11 P4.1: the Mac sidebar's width (0 until measured) and whether it shows (hidden through Darstellung →
    /// Seitenleiste ausblenden) – MacRoot sets both.
    var sidebarWidth: CGFloat {
        get { sidebarWidthStorage }
        set {
            let previous: CGFloat = roomWidth
            sidebarWidthStorage = newValue
            updateInspectorFits(previousWidth: previous)
        }
    }
    private var sidebarWidthStorage: CGFloat = 0
    var showsSidebar: Bool {
        get { showsSidebarStorage }
        set {
            let previous: CGFloat = roomWidth
            showsSidebarStorage = newValue
            updateInspectorFits(previousWidth: previous)
        }
    }
    private var showsSidebarStorage = true

    /// v11 P4.1: the room next to the sidebar for the page and an inspector together – the window without the
    /// sidebar. It is the same whether an inspector sits inside the detail column or in a column of its own next
    /// to it, so an inspector coming or going never changes whether it fits. The measured detail only counts
    /// before the sidebar is measured, and never wider than the window: content wider than its column makes the
    /// detail overflow the window (CI run 38: detail 1117 in a 1024 window), and that width must not make an
    /// inspector "fit".
    var roomWidth: CGFloat {
        guard sidebarWidthStorage > 0 || !showsSidebarStorage else {
            return min(detailWidthStorage, mainWindowWidthStorage)
        }
        let sidebar: CGFloat = showsSidebarStorage ? sidebarWidthStorage + 1 : 0
        return mainWindowWidthStorage - sidebar
    }
    /// v11 P4.1: "Heute im Blick" fits as the right column next to Today's page (v18: the list is in the sidebar) – the room is at least
    /// `glanceInspectorWidth` wide (on from 20 pt above, off from 20 pt below: no flicker while dragging). The
    /// stored choice (`showsGlanceInspector`) stays; while the column doesn't fit, ⌘0, the toolbar button, the day
    /// ring and the sidebar card open the sheet (`showDayOverview`). Always true on iPhone and iPad.
    private(set) var fitsGlanceInspector = true
    /// v11 P4.1: the week table's "Wochenübersicht" column fits next to the table (`weekSummaryWidth`, same
    /// margin). Always true on iPhone and iPad.
    private(set) var fitsWeekSummary = true
    /// v11 P5.12: Today's selectable list on the Mac takes the keyboard focus – set by ⌥⌘↓ / ⌥⌘↑ (`moveTodayPage`),
    /// the "Weiter" buttons, ⌘1 and the main window becoming key on Today; the category page sets it back to false
    /// once its list has the focus.
    var focusTodayPage = false
    /// v11 P2.9: the last save that failed (from `TrackerStore.saveFailed`); nil while all went well.
    var lastSaveError: SaveFailure?
    /// v11 P4.13: when CloudKit last sent this device's changes (a successful export) and last received changes
    /// (a successful import) – per device in UserDefaults, observable. Nil: not seen yet on this device.
    private(set) var lastSent: Date? = UserDefaults.standard.object(forKey: AppModel.lastSentKey) as? Date
    private(set) var lastReceived: Date? = UserDefaults.standard.object(forKey: AppModel.lastReceivedKey) as? Date
    /// v11 P4.9: a full backup ready to be saved – the Mac main window's file exporter shows it while set.
    var backupFile: CSVFile?
    /// v11 P4.9: Ablage → "Sicherung erstellen…" is building the backup (the command waits, no second one).
    private(set) var isMakingBackup = false
    /// v11 P4.13: when this device last saved a change that goes to iCloud (device only) – compared with
    /// `lastSent` for "Letzte Änderung noch nicht an iCloud gesendet".
    private(set) var lastSyncedChange: Date? = UserDefaults.standard.object(forKey: AppModel.lastChangeKey) as? Date
    /// v11 P4.18: CloudKit reported a full iCloud storage – until the next successful export.
    private(set) var quotaExceeded = false
    /// v11 P4.18: the orange sync line was closed – hidden until the next launch (the red one stays).
    var syncProblemDismissed = false
    /// Mac menu bar label: "73 %", "7,5" once closed, "" without a plan (R96).
    var menuBarTitle = ""
    /// +1 whenever Thalia comes to the front (and at midnight): Apple Health values are read again.
    private(set) var activationTick = 0
    /// +1 after every import from iCloud: lists loaded once (menu bar panel, devices) reload.
    private(set) var syncTick = 0
    @ObservationIgnored private var pendingSync: Task<Void, Never>?
    /// v18: when `afterSync` last ran its heavy part, and for which day (`heavySyncIsDue`).
    @ObservationIgnored private var lastHeavySync: Date?
    @ObservationIgnored private var lastHeavySyncDay: DayKey?
    /// v18: the heavy part that waits for the end of the 10 minutes (one at a time).
    @ObservationIgnored private var pendingHeavySync: Task<Void, Never>?
    /// v18: the heavy part of `afterSync` at most this often.
    static let heavySyncInterval: TimeInterval = 10 * 60
    /// v18: the tour step where the tour was paused with × (its id, device only) – Einstellungen → Hilfe offers
    /// „Tour fortsetzen“ while it is set; finishing the tour removes it.
    static let tourResumeKey = "tour.resumeStep"
    private(set) var tourResumeStepID: String? = UserDefaults.standard.string(forKey: AppModel.tourResumeKey)
    /// Mac: Thalia in the menu bar (R96). Kept here and written to UserDefaults only on a real
    /// change – an `@AppStorage` on the App struct bound to `MenuBarExtra(isInserted:)` left the
    /// main thread hanging at launch, before the main window was built (CI runs 21–23).
    private var menuBarStorage: Bool = UserDefaults.standard.object(forKey: MenuBarSettings.enabledKey) as? Bool ?? true

    static let inspectorKey = "today.inspector"
    private var inspectorStorage: Bool = UserDefaults.standard.bool(forKey: AppModel.inspectorKey)
    /// v11 P4.6: the week table's "Wochenübersicht" column (the key `@AppStorage` used before, on by default).
    static let weekSummaryKey = "week.summary"
    private var weekSummaryStorage: Bool = UserDefaults.standard.object(forKey: AppModel.weekSummaryKey) as? Bool ?? true
    /// v11 P4.13: device-only, when CloudKit last finished an export / an import successfully.
    static let lastSentKey = "sync.lastSent"
    static let lastReceivedKey = "sync.lastReceived"
    /// v11 P4.13: device-only, when this device last saved a change for iCloud.
    static let lastChangeKey = "sync.lastChange"
    /// v11 P4.13: a change not sent after this long is worth the orange line.
    static let unsentWarningAfter: TimeInterval = 15 * 60
    /// v11 P2.9: the toast about a failed save at most this often.
    static let saveErrorToastInterval: TimeInterval = 10 * 60
    @ObservationIgnored private var lastSaveErrorToast: Date?
    @ObservationIgnored private var pendingMenuBarTitle: Task<Void, Never>?
    /// v18: `scheduleReminders` ran since launch (`scheduleRemindersAfterLaunch` then plans nothing more).
    @ObservationIgnored private var remindersPlannedSinceLaunch = false
    /// v11 P4.17: closed weeks whose weekly reminder was already taken away after a sync.
    @ObservationIgnored private var closedReminderWeeks: Set<WeekKey> = []
    /// v11 P3.13: the weekly automatic backup is being written.
    @ObservationIgnored private var isWritingBackup = false
    #if DEBUG
    /// v11 P4.18: `-FakeSyncProblem local|memory|quota` (debug builds): shows that line without the real state.
    private let fakeSyncProblem: String? = UserDefaults.standard.string(forKey: "FakeSyncProblem")
    #endif
    /// v11 P4.1 (Mac): Today's category list beside the page, and the page's least width. v18: the list only on the
    /// tour's practice page – the main window lists the categories in its sidebar (`MacSidebar`).
    static let todayListWidth: CGFloat = 250
    static let todayPageMinWidth: CGFloat = 400
    /// v11 P4.1: the room each inspector needs next to the sidebar (`roomWidth`) – and the margin on either side of it.
    /// Below that the column opens as a sheet. v18: Today has no list column of its own any more (`MacSidebar`) –
    /// page about 420 + column 300 + divider and slack (before: list 250 + page 400 + column 300, 980; the column
    /// never fitted at the default window size); week: the table at `WeekTableColumns.minWidth` (470) + 40 padding +
    /// column 270 + divider and slack (before 1000, from the table's 748 pt in CI runs 38/39, before
    /// `weekTableWindowMinWidth` capped its ideal width).
    static let glanceInspectorWidth: CGFloat = 740
    static let weekSummaryWidth: CGFloat = 840
    static let inspectorMargin: CGFloat = 20
    /// When an inspector last came or went (P4.1): a jump of the width right after it doesn't switch it back.
    @ObservationIgnored private var lastInspectorFitChange: Date = .distantPast
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var widgetPublisher: WidgetPublisher?
    /// v10 (§1.5.1): looks into the shared App Group for the connected apps' day files – the real
    /// store only (never `-Demo`, the practice page or an in-memory store); nil otherwise.
    @ObservationIgnored private(set) var exchangeMonitor: ExchangeMonitor?
    // HEALTHSHARE: "Health-Werte mit Mac und Watch teilen" (TestFlight only, §1.4) – the switch, the writer and the gate as
    // the views show them.
    let healthShare: HealthShareController
    /// Kv12: the AI features (key, model, consent, usage) – `ThaliaAISettingsPage`, the AI sheets. The demo and the
    /// practice page get a demo service: no Keychain, no network.
    let ai: AIService
    /// Kv13: „Thalia-Analyse“ – the last analysis (kept on this device only) and the running one (`AIAnalysisModel`).
    let analysis: AIAnalysisModel
    /// Kv12 wave 3: „Teilen und Rechenschaft“ – the shares this person started and follows, publishing, feedback
    /// (`ShareService`). The demo and the practice page get canned shares in memory (`DemoShareCloud`): nothing is
    /// published, nothing goes online.
    let sharing: ShareService
    /// Kv14: „Testnotizen“ – on this device only (Application Support, no sync, no backup, never in a prompt). The demo
    /// has three made-up notes in memory, the practice page an empty list in memory.
    let testNotes: TestNoteStore

    init(container: ModelContainer, mode: StorageMode, launch: LaunchOptions = .current, isSandbox: Bool = false) {
        self.container = container
        self.mode = mode
        // v18: a demo screen ending in "-ax" ("today-ax") opens the screen without it at the accessibility text size
        // AX3 – every check of `launch.screen` sees the plain name. Only with `-Demo` (its own in-memory store).
        var options: LaunchOptions = launch
        var typeSize: DynamicTypeSize? = nil
        if options.isDemo, let screen = options.screen, screen.hasSuffix("-ax") {
            options.screen = String(screen.dropLast(3))
            typeSize = .accessibility3
        }
        self.launch = options
        self.demoTypeSize = typeSize
        self.isSandbox = isSandbox
        self.sync = SyncMonitor(mode: isSandbox ? .demo : mode, appName: AppInfo.name)
        self.toasts = ToastCenter()
        // HEALTHSHARE: the demo and the practice page show the switch but never write.
        self.healthShare = HealthShareController(isDemo: launch.isDemo, isSandbox: isSandbox)
        self.ai = AIService(appName: ThaliaAI.appName, consentVersion: ThaliaAI.consentVersion, isDemo: launch.isDemo || isSandbox)
        self.analysis = AIAnalysisModel(isDemo: launch.isDemo || isSandbox)
        // Kv12 wave 3: never published from the demo or the practice page (their own canned shares, in memory).
        let sharingKind: ShareService.Kind = isSandbox ? .practice : (launch.isDemo ? .demo : .live)
        self.sharing = ShareService(container: container, mode: mode, kind: sharingKind)
        // Kv14: never the real notes in the demo or on the practice page.
        self.testNotes = launch.isDemo ? TestNoteStore.demo() : TestNoteStore(kind: isSandbox ? .memory : .device)
        guard !isSandbox else { return }
        // v8: no evening reminder on sick and holiday days, whoever plans the reminders.
        ReminderScheduler.skipsDay = { [weak self] day in self?.isDayExcused(day) ?? false }
        // v11 P4.17: no "Wochenabschluss" for a closed week; "Nächste Woche planen" when the next one has no plan.
        ReminderScheduler.isWeekClosed = { [weak self] week in self?.store.plan(week)?.isClosed ?? false }
        ReminderScheduler.weekHasPlan = { [weak self] week in !(self?.store.items(week).isEmpty ?? true) }
        // v16 (TASKS-v16 §5): the reminders say how much is still open.
        ReminderScheduler.dayCounts = { [weak self] start in self?.reminderCounts(from: start) ?? [:] }
        applyLaunchOptions()
        startDayWatch()
        startWindowWatch()
        // v11 P4.18: the iCloud account from the start – "Nicht bei iCloud angemeldet" shouldn't wait for Einstellungen.
        if mode.isSynced {
            Task { @MainActor [weak self] in await self?.sync.refreshAccount() }
        }
        if !launch.isDemo {
            // v11 P2.13: merging and emptying the trash run off the first frame, in `maintenance` (8 s after launch).
            let publisher = WidgetPublisher(container: container)
            publisher.start()
            widgetPublisher = publisher
            startConnectedApps()
            startBackupWatch()
            // Kv12 wave 3: publishing when Thalia goes away, feedback when it comes back.
            startSharing()
            // v18 (WP26): categories and annual goals in Spotlight (skips demo and in-memory stores, 30 s debounce).
            SpotlightIndexer.requestUpdate(store: store)
        }
        // HEALTHSHARE: the gate from the cache at once, checked again off the start; the clean-up (§1.4.3, §1.4.6).
        startHealthShare()
        // v18: the menu bar's title off the first frame (it builds the week).
        #if os(macOS)
        updateMenuBarTitleSoon()
        #endif
    }

    // MARK: HEALTHSHARE – sharing Health values with Mac and watch (TestFlight only, §1.4, P9.2)

    // HEALTHSHARE: views redraw when the gate changes (`syncTick` – a static value isn't observed). Off the first frame the
    // app transaction is checked: a freshly confirmed `.denied` (an App Store build) deletes every `hshare.` record – this
    // clean-up stays when the sharing goes (§1.4.12 (b)); `.unknown` (offline, not verified) deletes nothing. Then the writer's
    // first run. Never in `-Demo`.
    private func startHealthShare() {
        // HEALTHSHARE
        observers.append(NotificationCenter.default.addObserver(forName: HealthShareGate.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.healthShareGateChanged() }
        })
        guard !launch.isDemo else { return }
        Task { @MainActor [weak self] in
            // HEALTHSHARE
            let fresh: HealthShareGate.State = await HealthShareGate.resolve()
            guard let self else { return }
            // HEALTHSHARE
            self.store.cleanUpHealthShare(gate: fresh, today: self.today)
            self.healthShare.gateChanged()
            self.healthShare.activate(store: self.store, today: self.today)
        }
    }

    // HEALTHSHARE: the gate changed – the switch, the shared values and the texts follow.
    private func healthShareGateChanged() {
        healthShare.gateChanged()
        syncTick += 1
    }

    // HEALTHSHARE: a save held an Apple Health value – the writer shares the changed days (§1.4.5).
    private func healthValuesSaved() {
        guard !launch.isDemo else { return }
        healthShare.healthValuesSaved(store: store, today: today)
    }

    // MARK: v10 – connected apps and the one-time backfill

    /// The exchange with the other Binisoft apps (§1.5.1): the monitor reads at start (a few seconds
    /// later), whenever Thalia comes to the front, every 5 minutes while it is active, after its own
    /// iCloud import, at the day change and on the Darwin notification of another app. v11 P4.12: the Mac
    /// keeps the 5-minute look while another app is in front (as long as Thalia runs; App Nap may stretch it).
    /// Also, off the first frame (8 s): maintenance – merging duplicates, emptying the trash (P2.13) –, the
    /// iPhone's work on the rescore requests (P2.1), the one-time category week scores (§1.2.3), all without
    /// Undo (P2.4), and, in debug builds, the check that prefix queries work on this device (§1.1.2).
    private func startConnectedApps() {
        let monitor = ExchangeMonitor(container: container, isDemo: launch.isDemo)
        if monitor.isEnabled {
            monitor.start()
            exchangeMonitor = monitor
            let center = NotificationCenter.default
            #if os(iOS)
            let becameActive: Notification.Name = UIApplication.didBecomeActiveNotification
            let wentAway: Notification.Name = UIApplication.didEnterBackgroundNotification
            observers.append(center.addObserver(forName: wentAway, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.exchangeMonitor?.setActive(false) }
            })
            #else
            let becameActive: Notification.Name = NSApplication.didBecomeActiveNotification
            monitor.setActive(true)
            #endif
            observers.append(center.addObserver(forName: becameActive, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.exchangeMonitor?.setActive(true) }
            })
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self, !self.isSandbox, !self.launch.isDemo else { return }
            let store = self.store
            let today: DayKey = self.today
            #if DEBUG
            store.verifyPrefixQuery()
            #endif
            let kept: [WeekKey] = store.withoutUndo { () -> [WeekKey] in
                store.maintenance(today: today)
                let kept: [WeekKey] = store.processRescoreRequests()
                store.backfillCategoryScores(today: today)
                return kept
            }
            self.showKeptScores(kept)
        }
    }

    /// v11 P2.2: weeks the iPhone was asked to score with `force` but keeps – they ended before this install and
    /// read Apple Health, whose values of then aren't here.
    private func showKeptScores(_ weeks: [WeekKey]) {
        guard !weeks.isEmpty else { return }
        let labels: String = weeks.map(\.label).joined(separator: ", ")
        toasts.show("\(labels): Auf diesem iPhone fehlen die Health-Werte von damals – die Wertung bleibt.", symbol: "heart.text.square")
    }

    /// "Jetzt nachsehen" in Einstellungen → "Verbundene Apps".
    func refreshConnectedApps() {
        exchangeMonitor?.refreshNow()
    }

    var store: TrackerStore { TrackerStore(context: container.mainContext) }

    /// Where menu commands act: the practice page during the tour, otherwise this model.
    var commandTarget: AppModel { tourModel ?? self }

    /// The day every capture sheet starts with (R41).
    var captureDay: DayKey { selectedDay }

    /// v18: today's week as the capture decisions see it (`workFromApps`, `spendingInFinn` look at today, not at the
    /// day shown), without the goal year.
    func captureContext() -> WeekContext {
        store.weekContext(for: today.week, today: today, goalYear: false)
    }

    /// v18: "Power-Hours erfassen" (⌘N) – Fokus for `day` when the power-hours come from Theo, else the work sheet.
    func powerHoursSheet(day: DayKey) -> AppSheet {
        if captureContext().workFromApps { return .focus(day) }
        return .work(WorkDraft(day: day))
    }

    /// Menu commands that open a sheet do nothing while a sheet holds unsaved input (R14). v11 P4.5: also a
    /// window opened locally (Ziele, a goal's page, the reading list) – `hasUnsavedInput` is set only by
    /// `unsavedInput(_:in:)` and goes back to false when that window closes.
    /// Kv12 wave 2: also while „Thalia einrichten“ is open – no second sheet over it.
    var blocksSheetCommands: Bool { hasUnsavedInput || onboarding != nil }

    /// Mac: "Heute im Blick" as the right column next to Today; the choice survives a restart (R59).
    var showsGlanceInspector: Bool {
        get { inspectorStorage }
        set {
            inspectorStorage = newValue
            if !isSandbox { UserDefaults.standard.set(newValue, forKey: AppModel.inspectorKey) }
        }
    }

    /// v11 P4.6: Mac and the wide iPad – "Wochenübersicht" as the right column of the week table; on by default,
    /// the choice survives a restart. The practice page never writes it.
    var showsWeekSummary: Bool {
        get { weekSummaryStorage }
        set {
            weekSummaryStorage = newValue
            if !isSandbox { UserDefaults.standard.set(newValue, forKey: AppModel.weekSummaryKey) }
        }
    }

    /// v11 P4.1: "Heute im Blick" is on screen as the column – chosen and fitting. For the inspector's binding:
    /// `Binding(get: { app.showsGlanceColumn }, set: { app.showsGlanceInspector = $0 })`.
    var showsGlanceColumn: Bool { showsGlanceInspector && fitsGlanceInspector }

    /// v11 P4.1: the "Wochenübersicht" column is on screen – chosen and fitting.
    var showsWeekSummaryColumn: Bool { showsWeekSummary && fitsWeekSummary }

    /// v11 P4.1 (KR2-3): "Heute im Blick" for `day` – the one way for ⌘0, the toolbar button, the day ring and the
    /// sidebar card. Mac: while the column fits, it shows or hides next to Today (as ⌘0 always did); when the
    /// window is too narrow for it, the sheet opens. iPhone and iPad: the sheet (the iPad's split keeps its own
    /// column button).
    func showDayOverview(_ day: DayKey) {
        #if os(macOS)
        if fitsGlanceInspector {
            // Audit v12: the column shows the day Today shows – another day (the sidebar card is always today's)
            // switches Today to it and shows the column instead of hiding it.
            let sameDay: Bool = selectedDay == day
            let shown: Bool = (sidebar ?? .today) == .today && sameDay && showsGlanceInspector
            if !sameDay {
                selectedDay = day
                selectedWeek = day.week
            }
            sidebar = .today
            tab = .today
            showsGlanceInspector = !shown
            return
        }
        #endif
        sheet = .dayOverview(day)
    }

    /// v11 P4.6: Gehe zu → "Wochenübersicht" (⌥⌘0) – the week table's right column, shown or hidden like ⌘0 does
    /// for Today. While it doesn't fit, it is switched on afresh, so the week table shows it as a sheet (P6).
    func toggleWeekSummary() {
        #if os(macOS)
        let onWeek: Bool = (sidebar ?? .today) == .week
        #else
        let onWeek: Bool = tab == .week
        #endif
        sidebar = .week
        tab = .week
        guard fitsWeekSummary else {
            // Off now, on again after the next frame: the week table sees the change to "on" (both in one frame
            // would read as no change), and coming from another page it is on screen by then. The column doesn't
            // show meanwhile – it doesn't fit.
            showsWeekSummary = false
            // `Swift.Duration`: on the Mac AppKit brings MacTypes' C typedef `Duration` (SInt32) into scope.
            let wait: Swift.Duration = onWeek ? .milliseconds(100) : .milliseconds(350)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: wait)
                self?.showsWeekSummary = true
            }
            return
        }
        showsWeekSummary = !(onWeek && showsWeekSummary)
    }

    /// v11 P4.1: whether a column that needs `width` fits in `detail` – from `width + margin` on while it is off,
    /// until below `width − margin` while it is on.
    static func fits(_ fitsNow: Bool, detail: CGFloat, width: CGFloat) -> Bool {
        fitsNow ? detail >= width - inspectorMargin : detail >= width + inspectorMargin
    }

    /// After a new width: the inspectors fit or not (`roomWidth`). Should the room ever be measured without the
    /// inspector, its own coming or going changes the width in one jump – that never switches it right back.
    private func updateInspectorFits(previousWidth: CGFloat) {
        let width: CGFloat = roomWidth
        guard width != previousWidth else { return }
        let glance: Bool = AppModel.fits(fitsGlanceInspector, detail: width, width: AppModel.glanceInspectorWidth)
        let week: Bool = AppModel.fits(fitsWeekSummary, detail: width, width: AppModel.weekSummaryWidth)
        guard glance != fitsGlanceInspector || week != fitsWeekSummary else { return }
        let now = Date()
        if abs(width - previousWidth) >= 200 && now.timeIntervalSince(lastInspectorFitChange) < 0.5 {
            diagNote("inspector fit kept at detail \(Int(width)) (jump from \(Int(previousWidth)))")
            return
        }
        lastInspectorFitChange = now
        if glance != fitsGlanceInspector { fitsGlanceInspector = glance }
        if week != fitsWeekSummary { fitsWeekSummary = week }
        diagNote("inspector fits at room \(Int(width)) (detail \(Int(detailWidth))): glance \(glance), week summary \(week)")
    }

    var menuBarEnabled: Bool {
        get { menuBarStorage }
        set {
            guard newValue != menuBarStorage else { return }
            menuBarStorage = newValue
            if !isSandbox { UserDefaults.standard.set(newValue, forKey: MenuBarSettings.enabledKey) }
            // v11 P4.10: the title is built only while the menu bar shows Thalia – once now, when switched on.
            if newValue { updateMenuBarTitle() }
        }
    }

    // MARK: The day (R1, R6, R7, R18)

    /// Watches the system day: midnight, time changes (iPhone) and the app becoming active (Mac).
    private func startDayWatch() {
        let center = NotificationCenter.default
        var names: [Notification.Name] = [.NSCalendarDayChanged]
        #if os(iOS)
        names.append(UIApplication.significantTimeChangeNotification)
        #elseif os(macOS)
        names.append(NSApplication.didBecomeActiveNotification)
        #endif
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshToday() }
            })
        }
        // Delivered on the posting thread and handed to the main actor afterwards: a save on a
        // background context never waits for the main thread here. Mac: the menu bar title (P4.10, at most
        // every 300 ms); everywhere: when this device last saved a change for iCloud (P4.13).
        observers.append(center.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { [weak self] note in
            let changes: AppModel.SavedChanges = AppModel.SavedChanges(note)
            // HEALTHSHARE: an adopted, removed or undone Apple Health value (§1.4.5, KR1-12).
            let health: Bool = changes.entities.contains("HealthValue")
            Task { @MainActor in
                #if os(macOS)
                self?.updateMenuBarTitleSoon()
                #endif
                self?.noteSaved(changes)
                // HEALTHSHARE
                if health { self?.healthValuesSaved() }
            }
        })
        // v8: a day became sick / holiday (or back): its evening reminder goes away or comes back.
        observers.append(center.addObserver(forName: TrackerStore.dayInfoChanged, object: nil, queue: nil) { [weak self] note in
            let key: String? = note.userInfo?["day"] as? String
            Task { @MainActor in self?.dayInfoChanged(key.flatMap { DayKey($0) }) }
        })
        // Changes from other devices: a finished import from iCloud. Here and not in a view, so it
        // also works on the Mac with only the menu bar open (no main window). v11 P4.13: a finished
        // export or import also notes when this device last sent or received changes.
        observers.append(center.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: nil
        ) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event,
                  let ended: Date = event.endDate else { return }
            let isImport: Bool = event.type == .import
            let isExport: Bool = event.type == .export
            let succeeded: Bool = event.succeeded
            // v11 P4.18: "iCloud voll" from CloudKit's error code (the kit keeps only an English text).
            let quota: Bool = AppModel.isQuotaExceeded(event.error)
            Task { @MainActor in
                self?.syncEventEnded(isImport: isImport, isExport: isExport, succeeded: succeeded, quota: quota, at: ended)
            }
        })
        #if os(macOS)
        // v11 P3.2: the Mac's first iCloud sync (`SyncProgress.firstImportDone`) – on iPhone and Watch the widget
        // publisher notes it, which doesn't run on the Mac. Every import event, its start and its end.
        let container: ModelContainer = self.container
        observers.append(center.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
            MainActor.assumeIsolated { SyncProgress.noteImport(event, container: container) }
        })
        #endif
        // v11 P2.9: a save that failed (the store posts it; the text is the system's).
        observers.append(center.addObserver(forName: TrackerStore.saveFailed, object: nil, queue: nil) { [weak self] note in
            let message: String = note.userInfo?[TrackerStore.saveFailedMessageKey] as? String ?? ""
            Task { @MainActor in self?.saveFailed(message) }
        })
    }

    /// v11 P4.2, P5.12 (Mac): a destination asked for while the main window is closed (a Shortcut, a control)
    /// opens it – `PendingRoute` keeps the destination and RootView routes it once the window is there; the
    /// main window becoming the main window on Today gives the category list the keys 1–4.
    private func startWindowWatch() {
        #if os(macOS)
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .thaliaRoute, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                if MainWindow.existing == nil { MainWindow.showWithoutEnvironment() }
            }
        })
        observers.append(center.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { [weak self] note in
            let window: NSWindow? = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self, window?.identifier?.rawValue.hasPrefix("main") ?? false,
                      (self.sidebar ?? .today) == .today else { return }
                self.focusTodayPage = true
            }
        })
        #endif
    }

    /// A CloudKit export or import ended (P4.13): the times for Einstellungen → iCloud und Daten; after an
    /// import `afterSync` follows as before. P4.11: the evening reminders of days closed elsewhere go at once
    /// (`afterSync` repeats it with the merged data), and the iPhone gets background time for `afterSync`.
    /// P4.18: a full iCloud storage is noted until the next successful export.
    private func syncEventEnded(isImport: Bool, isExport: Bool, succeeded: Bool, quota: Bool, at ended: Date) {
        if succeeded && isExport {
            lastSent = ended
            UserDefaults.standard.set(ended, forKey: AppModel.lastSentKey)
            if quotaExceeded { quotaExceeded = false }
        }
        if quota && !quotaExceeded {
            quotaExceeded = true
            AppLog.warning("iCloud storage is full", category: "sync")
        }
        if succeeded && isImport {
            lastReceived = ended
            UserDefaults.standard.set(ended, forKey: AppModel.lastReceivedKey)
        }
        if isImport {
            clearRemindersOfClosedDays()
            afterSyncSoon()
        }
    }

    /// v11 P4.18: CloudKit's "quota exceeded" – on the error itself, among the per-record errors
    /// (`partialErrorsByItemID`) or underneath Core Data's error.
    nonisolated static func isQuotaExceeded(_ error: Error?) -> Bool {
        guard let error else { return false }
        let ns = error as NSError
        if ns.domain == CKErrorDomain && ns.code == CKError.Code.quotaExceeded.rawValue { return true }
        if let partial = ns.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: Error],
           partial.values.contains(where: { isQuotaExceeded($0) }) { return true }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error, underlying as NSError !== ns {
            return isQuotaExceeded(underlying)
        }
        return false
    }

    /// v11 P2.9: a save failed – the line in Einstellungen → iCloud und Daten, and a toast at most every 10 minutes.
    private func saveFailed(_ message: String) {
        let now = Date()
        lastSaveError = SaveFailure(date: now, message: message)
        guard !isSandbox else { return }
        if let last = lastSaveErrorToast, now.timeIntervalSince(last) < AppModel.saveErrorToastInterval { return }
        lastSaveErrorToast = now
        toasts.show("Konnte nicht speichern – Details unter Einstellungen → iCloud und Daten", symbol: "exclamationmark.triangle.fill")
    }

    /// What one save changed, read from `ModelContext.didSave` on the posting thread (P4.13): the entities, and
    /// the settings it inserted or changed (to tell a device's own "seen" note from data).
    struct SavedChanges: Sendable {
        var entities: [String] = []
        var settings: [PersistentIdentifier] = []

        init(_ note: Notification) {
            for value in (note.userInfo ?? [:]).values {
                guard let ids = value as? [PersistentIdentifier] else { continue }
                for id in ids {
                    entities.append(id.entityName)
                    if id.entityName == "AppSetting" { settings.append(id) }
                }
            }
        }
    }

    /// v11 P4.13: a save of synced data – not the device-only Health values, not only this device's own
    /// "Geräte im Abgleich" note – is a change iCloud should get. Kept per device.
    private func noteSaved(_ changes: SavedChanges) {
        guard !isSandbox, mode.isSynced else { return }
        let context = container.mainContext
        let counts: Bool = changes.entities.contains { name in name != "HealthValue" && name != "AppSetting" }
            || changes.settings.contains { id in
                guard let setting: AppSetting = context.registeredModel(for: id) else { return true }
                return !(setting.key.hasPrefix(SyncDevice.keyPrefix) || setting.key.hasPrefix(SettingKeys.buildPrefix))
            }
        guard counts else { return }
        let now = Date()
        lastSyncedChange = now
        UserDefaults.standard.set(now, forKey: AppModel.lastChangeKey)
    }

    /// v11 P4.13: the last change is older than 15 minutes and no export has succeeded since, while the iCloud
    /// account is there – "Letzte Änderung noch nicht an iCloud gesendet".
    func hasUnsentChange(now: Date = Date()) -> Bool {
        guard mode.isSynced, sync.state.account == .available, let change = lastSyncedChange,
              now.timeIntervalSince(change) >= AppModel.unsentWarningAfter else { return false }
        guard let sent = lastSent else { return true }
        return sent < change
    }

    /// v8: after `setDayInfo` – no evening reminder on a sick or holiday day; the others planned anew.
    private func dayInfoChanged(_ day: DayKey?) {
        guard !isSandbox, !launch.isDemo else { return }
        if let day, isDayExcused(day) { ReminderScheduler.dayClosed(day) }
        scheduleReminders()
        widgetPublisher?.publishNow()
        updateMenuBarTitle()
    }

    /// After an import: give the main context a moment to merge, then `afterSync`. v11 P4.11: with background
    /// time on the iPhone (one at a time), ended by the task that really ran `afterSync` – never by a cancelled one.
    private func afterSyncSoon() {
        pendingSync?.cancel()
        BackgroundGrace.beginAfterSync()
        pendingSync = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.afterSync()
            BackgroundGrace.endAfterSync()
        }
    }

    /// A new day: the selected day and week move along when they were "today" (a day picked on
    /// purpose stays), Today picks its start page anew, the widget gets the new day.
    func refreshToday() {
        followSystemDay()
        activationTick += 1
        updateMenuBarTitle()
        // v11 P4.15: "Geräte im Abgleich" – also a Mac used only through the menu bar notes itself (every time
        // Thalia comes to the front; the store writes at most every 10 minutes). Never from `afterSync`.
        recordDeviceSeen()
        // HEALTHSHARE: every activation and the new day – the daily clean-up and the writer (§1.4.5, §1.4.6).
        if !isSandbox, !launch.isDemo { healthShare.activate(store: store, today: today) }
    }

    /// The day part of `refreshToday`: on a new day the selected day and week move along when they were "today", Today
    /// picks its start page anew, the widget gets the new day. v18 (WP20): also the background refresh's first step – without
    /// what belongs to opening Thalia (Health values, "Geräte im Abgleich").
    func followSystemDay() {
        let now = DayKey.today()
        guard now != today else { return }
        let previous = today
        if selectedDay == previous {
            selectedDay = now
            todayPage = nil
        }
        if selectedWeek == previous.week { selectedWeek = now.week }
        today = now
        widgetPublisher?.publishNow()
        AppLog.info("New day", category: "app")
    }

    /// v18 (WP20): this device saved a change for iCloud at or after `date` (`noteSaved`) – the background refresh then
    /// waits a little for the export, so the other devices get it.
    func hasSyncedChange(since date: Date) -> Bool {
        guard let change = lastSyncedChange else { return false }
        return change >= date
    }

    /// Back to today: Today tab / sidebar, today's day and week (R7).
    func goToToday() {
        refreshToday()
        selectedDay = today
        selectedWeek = today.week
        tab = .today
        sidebar = .today
    }

    func isDayClosed(_ day: DayKey) -> Bool {
        store.planDay(day)?.isClosed ?? false
    }

    /// v8: a sick or holiday day ("Krank", "Urlaub"): it doesn't count, so it gets no evening
    /// reminder and no "gestern offen".
    func isDayExcused(_ day: DayKey) -> Bool {
        store.isExcused(day)
    }

    /// v8: no evening reminder for this day – closed, or sick / on holiday.
    func skipsEveningReminder(_ day: DayKey) -> Bool {
        isDayClosed(day) || isDayExcused(day)
    }

    /// v16 (TASKS-v16 §5): due and open points of every day the reminders can be about – the week before `start` to two
    /// weeks after it; a closed, sick or holiday day has nothing open. Weeks without a plan have no entry.
    func reminderCounts(from start: DayKey) -> [DayKey: ReminderDayCount] {
        var counts: [DayKey: ReminderDayCount] = [:]
        for offset in -1...2 {
            let week: WeekKey = start.week.adding(weeks: offset)
            guard !store.items(week).isEmpty else { continue }
            let context: WeekContext = store.weekContext(for: week, today: today, goalYear: false)
            for day in week.days {
                let due: Int = context.score.days[day]?.due ?? 0
                let open: Int = context.isClosed(day) ? 0 : context.openCount(on: day)
                counts[day] = ReminderDayCount(due: due, open: open)
            }
        }
        return counts
    }

    /// v8: sets only the day's type (the quick choice in Today's title menu, the week, closing the day).
    func setDayType(_ type: String, day: DayKey) {
        store.setDayType(day, type: type)
        widgetPublisher?.publishNow()
        updateMenuBarTitle()
    }

    /// The day "Tag abschließen" is about (R18): an earlier day that is on screen, else before 4:00 the day
    /// before while it is still open, else today. v11 P5.17: a day in the future (looked at ahead) is never
    /// closed – today then.
    func dayToClose(showing day: DayKey? = nil) -> DayKey {
        if let day, day < today { return day }
        let store = self.store
        // v8: a sick or holiday day before 4:00 needs no closing – today then.
        return DayKey.closingDay(isClosed: { (store.planDay($0)?.isClosed ?? false) || store.isExcused($0) })
    }

    /// v11 P4.16: the week "Wochenabschluss" without a week is about – on Sunday this week; on other days the week
    /// before while it is open and has a plan or archive data, else this week (a holiday week without a plan isn't
    /// offered).
    func weekToCloseNow() -> WeekKey {
        let store = self.store
        return WeekKey.toClose(
            on: dayToClose(),
            isClosed: { store.plan($0)?.isClosed ?? false },
            hasData: { week in
                !store.items(week).isEmpty || store.archiveGrades(week) != nil || store.plan(week)?.recordedScore != nil
            }
        )
    }

    /// Kv12: the week „Woche mit Thalia planen“ is about when none is given (the Mac menu, a link) – the import's choice:
    /// at the weekend next week; during the week this week while it has no plan, else the next one.
    func weekToPlan() -> WeekKey {
        let day: DayKey = today
        if day.weekday == .saturday || day.weekday == .sunday { return day.week.adding(weeks: 1) }
        return store.items(day.week).isEmpty ? day.week : day.week.adding(weeks: 1)
    }

    /// The next / previous page of Today (R35).
    func moveTodayPage(by offset: Int) {
        let order = todayPageOrder
        guard !order.isEmpty, offset != 0 else { return }
        let current: Int? = todayPage.flatMap { order.firstIndex(of: $0) }
        let start: Int = current ?? (offset > 0 ? -1 : order.count)
        let next: Int = min(max(start + offset, 0), order.count - 1)
        todayPage = order[next]
        // v11 P5.12: the page's list takes the keys 1–4 right away.
        focusTodayPage = true
    }

    // MARK: Widget, sync, menu bar (R4, R28, R87, R96)

    /// Writes the widget snapshot now (leaving the app). The Mac and in-memory stores never write.
    func publishWidgetNow() {
        widgetPublisher?.publishNow()
    }

    /// After an iCloud sync, all as maintenance without Undo (P2.4): merge duplicates of the last weeks (the whole
    /// store once a day, P2.13), work through the rescore requests and score the last closed weeks again (iPhone,
    /// P2.1), fill in category week scores, clean up values a backup brought twice (P3.2); then reminders, widget,
    /// menu bar.
    ///
    /// v18 – why not everything every time: iCloud reports a sync after every small change made on another device,
    /// often every few seconds while you use Thalia there. The light part runs every time, so this device shows the
    /// change at once: rescore requests, the reminder of a week closed elsewhere, widget, menu bar, Health sharing.
    /// The heavy part looks through many weeks (merging copies made on two devices, scoring the last closed weeks
    /// again, category scores, values a backup brought twice, once more the evening reminders of days closed
    /// elsewhere) – it runs at most every 10 minutes, always on the first sync after launch and on a new day, and a sync
    /// skipped in between is caught up when the 10 minutes are over. Two copies of a mark or a day show as one anyway
    /// (the newest counts); only values or power-hours a backup brought twice can count double for up to 10 minutes.
    func afterSync() {
        guard !isSandbox, !launch.isDemo else { return }
        let store = self.store
        let today: DayKey = self.today
        let now = Date()
        let heavy: Bool = heavySyncIsDue(now: now)
        let kept: [WeekKey] = store.withoutUndo { () -> [WeekKey] in
            if heavy { store.mergeDuplicates(since: today.week.adding(weeks: -3)) }
            let kept: [WeekKey] = store.processRescoreRequests()
            if heavy {
                // A week closed or edited on the Mac, Watch or iPad gets its score with Health values (iPhone).
                store.rescoreRecentClosedWeeks(through: today.week)
                // v10 (§1.2.3): closed weeks that arrived only now (a freshly set-up device) get their category
                // week scores – each week is looked at once per device, so this costs nothing afterwards.
                store.backfillCategoryScores(today: today)
                store.cleanRestoreDuplicates()
            }
            return kept
        }
        if heavy {
            noteHeavySync(now: now, day: today)
            // `syncEventEnded` already did this for the import itself; here again with the merged days.
            clearRemindersOfClosedDays()
        } else {
            heavySyncLater(now: now)
        }
        showKeptScores(kept)
        clearRemindersOfClosedWeeks()
        widgetPublisher?.publishNow()
        updateMenuBarTitle()
        // HEALTHSHARE: an App Store build (verified this launch) deletes shared records that arrived with this sync and writes
        // the state off – the TestFlight iPhone stops at its next sync, not only after this device's next launch (§1.4.3;
        // stays with the clean-up).
        if HealthShareGate.isConfirmedDenied { store.cleanUpHealthShare(gate: .denied, today: today) }
        // HEALTHSHARE: a sharing state from another device – the writer check and the privacy texts follow (§1.4.5, §1.4.10).
        healthShare.syncArrived(store: store)
        // Kv12 wave 3: a share started, changed or ended on another device.
        sharing.reload()
        syncTick += 1
        SpotlightIndexer.requestUpdate(store: store)
    }

    /// v18: the heavy part of `afterSync` is due – never ran since launch, ran on another day, or 10 minutes ago.
    private func heavySyncIsDue(now: Date) -> Bool {
        guard let last = lastHeavySync, lastHeavySyncDay == today else { return true }
        return now.timeIntervalSince(last) >= AppModel.heavySyncInterval
    }

    private func noteHeavySync(now: Date, day: DayKey) {
        lastHeavySync = now
        lastHeavySyncDay = day
        pendingHeavySync?.cancel()
        pendingHeavySync = nil
    }

    /// v18: a sync arrived within the 10 minutes – `afterSync` runs again once they are over, with its heavy part.
    private func heavySyncLater(now: Date) {
        guard pendingHeavySync == nil, let last = lastHeavySync else { return }
        let wait: Double = max(1, AppModel.heavySyncInterval - now.timeIntervalSince(last))
        pendingHeavySync = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.pendingHeavySync = nil
            self.afterSync()
        }
    }

    /// v11 P4.17: a week closed on another device – its "Wochenabschluss" reminder goes, and the reminders are
    /// planned anew once ("Nächste Woche planen" when the next week has no plan yet).
    private func clearRemindersOfClosedWeeks() {
        let store = self.store
        var changed = false
        for week in [today.week.adding(weeks: -1), today.week] {
            guard store.plan(week)?.isClosed ?? false else {
                closedReminderWeeks.remove(week)
                continue
            }
            guard closedReminderWeeks.insert(week).inserted else { continue }
            ReminderScheduler.weekClosed(week)
            changed = true
        }
        if changed { scheduleReminders() }
    }

    /// Days closed on another device: their evening reminder (planned, snoozed or shown) goes away.
    func clearRemindersOfClosedDays() {
        guard !isSandbox, !launch.isDemo else { return }
        for offset in -1..<7 {
            let day = today.adding(days: offset)
            if skipsEveningReminder(day) { ReminderScheduler.dayClosed(day) }
        }
    }

    /// "Geräte im Abgleich": this device opened Thalia (at most every 10 minutes).
    func recordDeviceSeen() {
        guard !isSandbox, !launch.isDemo else { return }
        store.recordDeviceSeen(kind: SyncDeviceKind.current)
    }

    /// ✓ from the widget (R87): only when the item is still open on that day.
    func applyWidgetAction(_ action: WidgetMarkAction) {
        guard let week = WeekKey(action.weekKey), let day = DayKey(action.dayKey) else { return }
        let store = self.store
        guard let item = store.items(week).first(where: { $0.code == action.itemCode }) else { return }
        let context = store.weekContext(for: week, today: today, goalYear: false)
        guard context.mark(item, on: day) == nil else { return }
        // v18 (WP28): whether an own mark (also one without a value) was there – „Rückgängig“ puts exactly that back.
        let existed: Bool = context.marks[WeekData.markKey(item.code, day)] != nil
        let saveDate = Date()
        store.setMark(.done, item: item, day: day)
        WidgetBridge.noteMarkApplied(itemKey: action.itemKey, dayKey: action.dayKey, existed: existed)
        // v11 P4.14: the iPhone stays awake until the tick has gone to iCloud (at most 20 s).
        BackgroundGrace.holdForExport(after: saveDate)
        widgetPublisher?.publishNow()
        AppLog.info("Widget tick applied", category: "widget")
    }

    /// Ticks the widget queued while the app wasn't reachable (R87). v18 (WP28): then „+“ and „Rückgängig“ from
    /// `pending-actions.json`, oldest first.
    func drainWidgetActions() {
        #if os(iOS)
        guard !isSandbox, !launch.isDemo else { return }
        for action in WidgetBridge.drainPending() { applyWidgetAction(action) }
        for action in WidgetBridge.drainActions() { applyWidgetQueuedAction(action) }
        #endif
    }

    // MARK: „+“ and „Rückgängig“ from the widget (v18, WP28)

    /// One action from `pending-actions.json`.
    private func applyWidgetQueuedAction(_ action: WidgetQueuedAction) {
        if action.kind == WidgetQueuedAction.kindCounter {
            applyWidgetCounter(action)
        } else if action.kind == WidgetQueuedAction.kindUndo, let last = action.undo {
            undoWidgetAction(last)
        }
    }

    /// „+“ on a counter chip: one step more for the day – the store call `LogMeasureIntent` makes, only for a plain
    /// daily counter of that week (the widget offers „+“ only there; never power-hours or spending).
    func applyWidgetCounter(_ action: WidgetQueuedAction) {
        guard !isSandbox, !launch.isDemo else { return }
        guard let code = action.code, let step = action.step, step.isFinite, step > 0,
              let day = DayKey(action.dayKey) else { return }
        let store = self.store
        let definitions: [MeasureDefinition] = store.measures(day.week).filter { $0.code == code }
        guard let definition = definitions.max(by: { $0.modifiedAt < $1.modifiedAt }),
              let record = definition.record, TrackerStore.isWidgetCounter(record) else {
            // Not a plain counter (any more): the widget's optimistic amount and its „Rückgängig“ go again.
            WidgetBridge.clearLastAction(id: action.id)
            WidgetBridge.forgetWritten()
            widgetPublisher?.publishNow()
            return
        }
        let saveDate = Date()
        let entry: MeasureEntry = store.addEntry(code: definition.code, day: day, value: step)
        WidgetBridge.noteCounterEntry(actionID: action.id, entryID: entry.uuid.uuidString)
        // v11 P4.14: the iPhone stays awake until the entry has gone to iCloud (at most 20 s).
        BackgroundGrace.holdForExport(after: saveDate)
        widgetPublisher?.publishNow()
        AppLog.info("Widget counter applied", category: "widget")
    }

    /// „Rückgängig“ after a widget action: a ✓ goes only while it is still the widget's ✓ (an own mark that wasn't there
    /// before goes again, so a connected app's ✓ isn't hidden); a „+“ trashes the entry it created. The widget's
    /// optimistic state is replaced by the real one either way.
    func undoWidgetAction(_ last: WidgetLastAction) {
        guard !isSandbox, !launch.isDemo else { return }
        guard let day = DayKey(last.dayKey) else { return }
        let saveDate = Date()
        var changed: Bool = false
        if last.isMark {
            changed = undoWidgetMark(last, day: day)
        } else if last.isCounter {
            changed = undoWidgetCounter(last, day: day)
        }
        if changed {
            BackgroundGrace.holdForExport(after: saveDate)
            AppLog.info("Widget action undone", category: "widget")
        }
        WidgetBridge.forgetWritten()
        widgetPublisher?.publishNow()
    }

    private func undoWidgetMark(_ last: WidgetLastAction, day: DayKey) -> Bool {
        // Only a ✓ the app wrote for the widget (it noted whether a mark was there before).
        guard let itemKey = last.itemKey, let existed = last.markExisted else { return false }
        let action = WidgetMarkAction(itemKey: itemKey, dayKey: last.dayKey)
        guard let week = WeekKey(action.weekKey) else { return false }
        let store = self.store
        guard let item = store.items(week).first(where: { $0.code == action.itemCode }) else { return false }
        let context = store.weekContext(for: week, today: today, goalYear: false)
        // Still the ✓ the widget set – changed in the app since, it stays.
        guard context.recordedMark(item, on: day) == .done else { return false }
        store.restoreMarks([MarkSnapshot(item: item, day: day, mark: nil, existed: existed)])
        return true
    }

    /// Only the entry the app created for the widget's „+“ (it noted its id) – never another one of that day.
    private func undoWidgetCounter(_ last: WidgetLastAction, day: DayKey) -> Bool {
        guard let code = last.code, let entryID = last.entryID else { return false }
        let store = self.store
        let entries: [MeasureEntry] = store.entries(code: code, day: day)
        guard let target = entries.first(where: { $0.uuid.uuidString == entryID }) else { return false }
        store.trash([target])
        return true
    }

    /// v11 P4.10: only while Thalia is in the menu bar, without the goal year (the title needs only the day).
    private func updateMenuBarTitle() {
        #if os(macOS)
        guard !isSandbox, menuBarEnabled else { return }
        pendingMenuBarTitle?.cancel()
        pendingMenuBarTitle = nil
        let context = store.weekContext(for: today.week, today: today, goalYear: false)
        let title: String = context.hasPlan ? context.dayStatusText(today) : ""
        if title != menuBarTitle { menuBarTitle = title }
        #endif
    }

    /// After a save: the title once the saves have settled (300 ms) – a burst of saves builds the week once.
    private func updateMenuBarTitleSoon() {
        guard !isSandbox, menuBarEnabled else { return }
        pendingMenuBarTitle?.cancel()
        pendingMenuBarTitle = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.updateMenuBarTitle()
        }
    }

    // MARK: Toast layers (R13)

    func registerToastHost(_ id: UUID) {
        toastHosts.removeAll { $0 == id }
        toastHosts.append(id)
        toastLevel = toastHosts.count
    }

    func unregisterToastHost(_ id: UUID) {
        toastHosts.removeAll { $0 == id }
        toastLevel = toastHosts.count
    }

    /// 1 for the first layer (the window), 2 for a sheet on it …; 0 when not registered.
    func toastLayer(of id: UUID) -> Int {
        (toastHosts.firstIndex(of: id) ?? -1) + 1
    }

    // MARK: Reminders (R80)

    /// Plans the reminders again (every time the app becomes active, 7 evenings ahead).
    func scheduleReminders(authorize: Bool = false) {
        guard !isSandbox, !launch.isDemo else { return }
        remindersPlannedSinceLaunch = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            _ = await ReminderScheduler.apply(ReminderScheduler.load(), authorize: authorize, isClosed: { self.skipsEveningReminder($0) })
        }
    }

    /// v18: the launch's plan off the first frame (no longer in `ThaliaApp.init`) – only when no scene change has
    /// planned yet (the first `.active` usually does).
    func scheduleRemindersAfterLaunch() {
        guard !remindersPlannedSinceLaunch else { return }
        scheduleReminders()
    }

    // MARK: Actions with Undo and feedback

    func setMark(_ mark: Mark?, item: PlanItem, day: DayKey) {
        store.setMark(mark, item: item, day: day)
        donateMark(mark, item: item, day: day)
    }

    /// v18: tells Siri that a point of today was marked („Punkt abhaken“), so Siri Suggestions and Spotlight can offer it
    /// at the right time. Real data only (never the demo or the practice page), off the tap.
    private func donateMark(_ mark: Mark?, item: PlanItem, day: DayKey) {
        guard !isSandbox, !launch.isDemo, let mark, day == today else { return }
        let id: String = TodayItemEntity.makeID(weekKey: item.weekKey, code: item.code, day: day)
        let title: String = item.title
        let categoryKey: String = item.categoryKey
        Task { @MainActor [weak self] in
            guard let self else { return }
            let entity: TodayItemEntity = TodayItemEntity(id: id, title: title, categoryTitle: self.categoryTitle(categoryKey))
            await MarkItemIntent.donateMark(item: entity, mark: mark)
        }
    }

    func cycleMark(_ current: Mark?, item: PlanItem, day: DayKey) {
        setMark(Mark.cycle(current), item: item, day: day)
    }

    /// v13 (TASKS-v13 §1.1.2): "✓" in "Woche abschließen → Noch offen diese Woche" – Erledigt on the latest free day of
    /// the week that fits the item (up to today, in a past week up to Sunday; `WeekContext.dayToMark`). A toast with
    /// Undo; a mark that wasn't there goes again (no empty own mark hides a connected app's ✓, v11 P2.5).
    func markOpenWeeklyItem(_ item: ItemRecord, week context: WeekContext) {
        guard let day = context.dayToMark(item, today: context.today),
              let planItem = context.items.first(where: { $0.code == item.code }) else { return }
        let previous: [MarkSnapshot] = store.setMarks(.done, items: [planItem], day: day)
        toasts.show("✓ \(item.title) · \(day.weekday.short)", symbol: "checkmark.circle.fill") { [weak self] in
            self?.store.restoreMarks(previous)
        }
    }

    /// Power-hours always with an area and what they were for (K1); a toast with Undo (R13).
    func addPowerHours(_ powerHours: Double, categoryKey: String, task: String, day: DayKey,
                       result: String = "", nextStep: String = "") {
        let what: String = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !categoryKey.isEmpty, !what.isEmpty else { return }
        let block = store.addWork(day: day, categoryKey: categoryKey, task: what, powerHours: powerHours,
                                  result: result.trimmingCharacters(in: .whitespacesAndNewlines),
                                  nextStep: nextStep.trimmingCharacters(in: .whitespacesAndNewlines))
        toasts.show("\(Format.powerHours(powerHours)) · \(what)", symbol: "bolt.fill") { [weak self] in
            self?.store.trash([block])
        }
    }

    func trash(_ blocks: [WorkBlock]) {
        guard !blocks.isEmpty else { return }
        let trashed = store.trash(blocks)
        toasts.show(trashed.count == 1 ? "Power-Hours gelöscht" : "\(trashed.count) PH-Einträge gelöscht", symbol: "trash.fill") { [weak self] in
            self?.store.restore(trashed)
        }
    }

    func trash(_ notes: [DayNote]) {
        guard !notes.isEmpty else { return }
        let trashed = store.trash(notes)
        toasts.show("Notiz gelöscht", symbol: "trash.fill") { [weak self] in
            self?.store.restore(trashed)
        }
    }

    func trash(_ entries: [MeasureEntry]) {
        guard !entries.isEmpty else { return }
        let trashed = store.trash(entries)
        toasts.show("Eintrag gelöscht", symbol: "trash.fill") { [weak self] in
            self?.store.restore(trashed)
        }
    }

    func trash(_ items: [PlanItem], carryOver: Bool = true) {
        guard !items.isEmpty else { return }
        let trashed = store.trash(items, carryOver: carryOver)
        toasts.show(trashed.count == 1 ? "Punkt gelöscht" : "\(trashed.count) Punkte gelöscht", symbol: "trash.fill") { [weak self] in
            self?.store.restore(trashed)
        }
    }

    func trash(_ measures: [MeasureDefinition], carryOver: Bool = true) {
        guard !measures.isEmpty else { return }
        let trashed = store.trash(measures, carryOver: carryOver)
        toasts.show("Messwert gelöscht", symbol: "trash.fill") { [weak self] in
            self?.store.restore(trashed)
        }
    }

    /// One tap for many items (V4), with Undo.
    func setAll(_ mark: Mark?, items: [PlanItem], day: DayKey, scope: String) {
        guard !items.isEmpty else { return }
        let previous = store.setMarks(mark, items: items, day: day)
        let what = mark.map { "\($0.symbol) \($0.label)" } ?? "geleert"
        toasts.show("\(items.count) \(items.count == 1 ? "Punkt" : "Punkte") · \(what)", symbol: "checklist") { [weak self] in
            // v11 P2.5: a mark that wasn't there goes again (no empty own mark hides a ✓ from a connected app).
            self?.store.restoreMarks(previous)
        }
    }

    /// One spending with what it was for (K2); Undo removes it again.
    func addExpense(_ amount: Double, what: String, measure: MeasureDefinition, day: DayKey) {
        let rounded: Double = (amount * 100).rounded() / 100
        let note: String = what.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = store.addEntry(code: measure.code, day: day, value: rounded, note: note)
        toasts.show("\(Format.measure(rounded, unit: "€")) · \(note)", symbol: "eurosign.circle.fill") { [weak self] in
            self?.store.trash([entry])
        }
    }

    /// Sets a measurement's day value (typed into the tile). Existing entries are changed, what
    /// falls away goes to the trash; Undo puts every entry back exactly (R2).
    func setValue(_ value: Double?, for measure: MeasureDefinition, day: DayKey, toast: Bool = true) {
        let change = store.setDayValue(code: measure.code, day: day, value: value)
        guard toast, !change.isEmpty else { return }
        let shown: String = value.map { Format.measure($0, unit: measure.unit) } ?? "geleert"
        toasts.show("\(measure.title): \(shown)", symbol: "checkmark.circle.fill") { [weak self] in
            self?.store.undo(change)
        }
    }

    /// Takes over suggestions from measurements (R12), with Undo.
    func applySuggestions(_ suggestions: [MarkSuggestion], day: DayKey) {
        guard !suggestions.isEmpty else { return }
        let previous = store.apply(suggestions: suggestions.map { ($0.item, $0.mark) }, day: day)
        let count: String = Format.count(suggestions.count, "Vorschlag", "Vorschläge")
        toasts.show("\(count) übernommen", symbol: "wand.and.stars") { [weak self] in
            self?.store.restoreMarks(previous)
        }
    }

    /// Changes a spending (R46): amount, what for, day; Undo restores it exactly.
    func updateExpense(_ entry: MeasureEntry, amount: Double, what: String, day: DayKey) {
        guard amount > 0, amount.isFinite else { return }
        let before = store.editExpense(entry, amount: amount, what: what, day: day)
        toasts.show("Ausgabe geändert", symbol: "eurosign.circle.fill") { [weak self] in
            self?.store.restore(before)
        }
    }

    /// Closes the day; its evening reminder is no longer needed (R80).
    func closeDay(_ day: DayKey) {
        store.closeDay(day)
        if !isSandbox, !launch.isDemo {
            ReminderScheduler.dayClosed(day)
            // Kv12 wave 3: the shares show the closed day at once (no 10-minute wait).
            sharing.publishAllSoon(forced: true)
        }
        widgetPublisher?.publishNow()
        updateMenuBarTitle()
    }

    /// Opens the day again; its evening reminder is planned again (R80).
    func reopenDay(_ day: DayKey) {
        store.reopenDay(day)
        if !isSandbox, !launch.isDemo {
            Task { @MainActor [weak self] in
                guard let self else { return }
                await ReminderScheduler.dayReopened(day, isClosed: { self.skipsEveningReminder($0) })
            }
        }
        widgetPublisher?.publishNow()
        updateMenuBarTitle()
    }

    /// Closes the week (its score is kept) with a short confirmation. v11 P4.17: its "Wochenabschluss" reminder
    /// goes (pending or shown); the reminders are planned anew ("Nächste Woche planen" without a next plan).
    func closeWeek(_ week: WeekKey) {
        store.closeWeek(week)
        toasts.show("\(week.label) abgeschlossen", symbol: "checkmark.seal.fill")
        guard !isSandbox, !launch.isDemo else { return }
        ReminderScheduler.weekClosed(week)
        closedReminderWeeks.insert(week)
        weekStateChanged()
        // Kv12 wave 3: the shares get the closed week (its record, too) and the running one.
        sharing.publishAllSoon(forced: true, closedWeek: week)
        // Kv13: „Thalia-Analyse“ in the background when switched on – closing never waits for it.
        analysis.weekClosed(app: self)
    }

    /// v11 P6.8: opens a closed week again. What it stored is kept first, so "Widerrufen" brings back the closed
    /// state, the final score, the goal scores and the category week scores exactly – without scoring. The
    /// reminders are planned anew (P4.17). The question for a frozen week is the caller's (CloseWeekView).
    func reopenWeek(_ week: WeekKey) {
        let store = self.store
        let snapshot: ClosedWeekSnapshot? = store.closedWeekSnapshot(week)
        store.reopenWeek(week)
        closedReminderWeeks.remove(week)
        weekStateChanged()
        guard let snapshot, snapshot.closedAt != nil else { return }
        toasts.show("\(week.label) wieder geöffnet", symbol: "lock.open") { [weak self] in
            guard let self else { return }
            self.store.restore(snapshot)
            self.weekStateChanged()
        }
    }

    /// A week was opened again or restored: reminders, widget and menu bar follow.
    private func weekStateChanged() {
        scheduleReminders()
        widgetPublisher?.publishNow()
        updateMenuBarTitle()
    }

    /// Adds `step` to a measurement (the + on a tile). Undo removes the entry again.
    func add(_ value: Double, to measure: MeasureDefinition, day: DayKey) {
        let entry = store.addEntry(code: measure.code, day: day, value: value)
        let shown = Format.measure(value, unit: measure.unit)
        toasts.show("\(measure.title) +\(shown)", symbol: "plus.circle.fill") { [weak self] in
            self?.store.trash([entry])
        }
    }

    /// v11 P3.16: the newest copy of a category (two devices that set up the structure before they synced).
    func categoryTitle(_ key: String) -> String {
        store.liveCategories().latest(by: \.key, modified: \.modifiedAt)[key]?.title ?? key
    }

    // MARK: Tour

    /// v11 (§1.8.1, P1.19): the tour's steps – Tour 11 with "Sicherung" and "Genauer gerechnet". The one place
    /// that picks the catalog: P9 passes whether sharing Health values is allowed (the step "health-share", after
    /// waiting at most 2 s for the gate in `offerTourIfNeeded`); until then the tour without that step.
    var tourCatalog: TourCatalog<ThaliaTourSnapshot> {
        // HEALTHSHARE: the step "health-share" only where sharing Health values is allowed (TestFlight, debug builds).
        ThaliaTour.catalog(healthShare: HealthShareGate.isAllowed)
    }

    /// Opens the tour once after install, and the "Neu in Thalia" steps after an update that added some.
    func offerTourIfNeeded() {
        // Kv12 wave 2: not while „Thalia einrichten“ is open – it offers the tour when it closes (`OnboardingFinish`).
        guard !isSandbox, !launch.isDemo, tour == nil, onboarding == nil else { return }
        Task { @MainActor [weak self] in
            // HEALTHSHARE: at most 2 s for the gate – otherwise Tour 11 would be marked seen without "health-share".
            _ = await HealthShareGate.resolve(timeout: .seconds(2))
            guard let self, self.tour == nil, self.onboarding == nil else { return }
            let catalog = self.tourCatalog
            let steps = TourSchedule().stepsToOffer(catalog)
            guard !steps.isEmpty else { return }
            AppLog.info("Tour offered (\(steps.count) steps)", category: "tour")
            self.tour = TourRequest(steps: steps)
        }
    }

    /// Replay from Settings or Help → Thalia-Tour. A sheet has to close first.
    func startTour() {
        openTour(TourRequest(steps: tourCatalog.allSteps))
    }

    /// v18: Einstellungen → „Tour fortsetzen“ – the whole tour, opened at the step where × paused it.
    func resumeTour() {
        let steps: [TourStep<ThaliaTourSnapshot>] = tourCatalog.allSteps
        let index: Int = tourResumeIndex() ?? 0
        openTour(TourRequest(steps: steps, startAt: min(max(index, 0), max(steps.count - 1, 0))))
    }

    /// Kv12 wave 2: „Thalia einrichten“ – the empty Today and Ziele, Einstellungen → Jahresziele, thalia://onboarding and
    /// (`.firstRun`, RootView) the first launch of an empty Thalia. Never on the tour's practice page or over the tour; an
    /// open sheet closes first, as for the tour. Mac: the main window comes to the front (the button may sit in the
    /// settings window).
    func openOnboarding(entry: OnboardingEntry = .manual) {
        guard !isSandbox, tour == nil, onboarding == nil else { return }
        // Kv12 wave 3: someone who installed Thalia to follow a person (an invite or their week open, or following anyone)
        // doesn't get it by itself – it would close what they came for. The empty Today keeps „Thalia einrichten“.
        if entry == .firstRun && (sharing.followsAnyone || sheet?.isFollowing == true) { return }
        #if os(macOS)
        // The first run waits in the main window as it is (the person may have switched to another app meanwhile).
        if entry == .manual { MainWindow.showWithoutEnvironment() }
        #endif
        let request = OnboardingRequest(entry: entry)
        guard sheet != nil else {
            onboarding = request
            return
        }
        sheet = nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, self.tour == nil, self.onboarding == nil else { return }
            self.onboarding = request
        }
    }

    /// A sheet has to close before the tour opens. Kv12 wave 2: not over „Thalia einrichten“ (it offers the tour itself).
    private func openTour(_ request: TourRequest) {
        guard onboarding == nil else { return }
        guard sheet != nil else {
            tour = request
            return
        }
        sheet = nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            self?.tour = request
        }
    }

    /// v18: where „Tour fortsetzen“ starts – the paused step's index in the whole tour; nil without a paused step.
    func tourResumeIndex() -> Int? {
        guard let id = tourResumeStepID else { return nil }
        return tourCatalog.allSteps.firstIndex { $0.id == id }
    }

    /// v18: the tour closed (TourView). `stepID`: × before the last step – that step is kept for „Tour fortsetzen“ and a
    /// toast says where it goes on. nil: the tour was finished – a paused step is forgotten (after the whole tour; a
    /// short „Neu in Thalia“ leaves it). Closing on the first card keeps nothing. The demo keeps the step in memory only.
    func tourStopped(at stepID: String?) {
        guard !isSandbox else { return }
        let all: [TourStep<ThaliaTourSnapshot>] = tourCatalog.allSteps
        guard let stepID else {
            let wasWholeTour: Bool = tour?.steps.first?.id == all.first?.id
            if wasWholeTour { forgetTourResume() }
            return
        }
        guard let index = all.firstIndex(where: { $0.id == stepID }), index > 0, index < all.count - 1 else { return }
        tourResumeStepID = stepID
        if !launch.isDemo { UserDefaults.standard.set(stepID, forKey: AppModel.tourResumeKey) }
        // After the tour's cover has gone, so the toast shows on the main window.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            self?.toasts.show("Tour pausiert – in Einstellungen fortsetzen", symbol: "pause.circle")
        }
    }

    private func forgetTourResume() {
        tourResumeStepID = nil
        if !launch.isDemo { UserDefaults.standard.removeObject(forKey: AppModel.tourResumeKey) }
    }

    /// After the tour Thalia asks for permission to send reminders (R80).
    func finishTour() {
        TourSchedule().markSeen(tourCatalog)
        tour = nil
        tourModel = nil
        scheduleReminders(authorize: true)
    }

    // MARK: v11 – backup (P4.9, P3.13)

    /// Ablage → "Sicherung erstellen…" (Mac): the whole backup, built off the main thread from the real store (never
    /// the tour's practice store); the main window's file exporter then offers to save it (`backupFile`).
    func makeBackup() {
        guard !isSandbox, !isMakingBackup else { return }
        isMakingBackup = true
        let store = self.store
        Task { @MainActor [weak self] in
            let text = await BackupWriter.exportText(store: store)
            guard let self else { return }
            self.isMakingBackup = false
            self.backupFile = CSVFile(text: text)
        }
    }

    /// The file exporter of `backupFile` finished: saved → `backup.last` (on every device "… am Mac") and
    /// "Sicherung gespeichert"; otherwise the reason. Cancelling says nothing.
    func backupSaved(_ result: Result<URL, Error>) {
        backupFile = nil
        switch result {
        case .success:
            BackupWriter.stamp(store: store)
            toasts.show(BackupWriter.savedToast, symbol: "externaldrive.badge.checkmark")
        case .failure(let error):
            if (error as NSError).code == NSUserCancelledError { return }
            toasts.show("Sicherung nicht gespeichert: \(error.localizedDescription)", symbol: "exclamationmark.triangle")
        }
    }

    /// v11 P3.13 step 2: when Thalia goes to the background (iPhone, with a little background time) or another app
    /// comes to the front (Mac), the weekly automatic backup is written if it is due – never from `-Demo` or the
    /// practice page, never while a closing sheet is open. `BackupWriter` checks iCloud or local mode, the first
    /// sync and the 7 days.
    private func startBackupWatch() {
        #if os(iOS)
        let wentAway: Notification.Name = UIApplication.didEnterBackgroundNotification
        #else
        let wentAway: Notification.Name = NSApplication.didResignActiveNotification
        #endif
        observers.append(NotificationCenter.default.addObserver(forName: wentAway, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.writeWeeklyBackupIfDue() }
        })
    }

    /// Kv12 wave 3: when Thalia goes to the background (iPhone, with a little background time) or another app comes to the
    /// front (Mac), every live share publishes (at most every 10 minutes, `SharePublishPlan`); when it comes to the front
    /// (also at launch), the other people's feedback is fetched (at most every 30 minutes). The real store only – never
    /// `-Demo` or the practice page (`ShareService.canPublish`).
    private func startSharing() {
        guard sharing.kind == .live else { return }
        #if os(iOS)
        let wentAway: Notification.Name = UIApplication.didEnterBackgroundNotification
        let cameBack: Notification.Name = UIApplication.didBecomeActiveNotification
        #else
        let wentAway: Notification.Name = NSApplication.didResignActiveNotification
        let cameBack: Notification.Name = NSApplication.didBecomeActiveNotification
        #endif
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: wentAway, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sharing.publishWhenLeaving() }
        })
        observers.append(center.addObserver(forName: cameBack, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sharing.fetchFeedbackSoon() }
        })
    }

    private func writeWeeklyBackupIfDue() {
        guard !isSandbox, !launch.isDemo, !isWritingBackup, !isClosingSheetOpen,
              BackupWriter.isDue(today: today, lastAuto: BackupWriter.lastAuto) else { return }
        isWritingBackup = true
        let store = self.store
        let today: DayKey = self.today
        let mode: StorageMode = self.mode
        BackgroundGrace.run("Thalia Sicherung") { [weak self] in
            await BackupWriter.writeWeeklyIfDue(store: store, today: today, mode: mode)
            self?.isWritingBackup = false
        }
    }

    /// "Tag abschließen" or "Woche abschließen" is open – no automatic backup meanwhile ("nie im Abschluss-Fenster").
    private var isClosingSheetOpen: Bool {
        switch sheet {
        case .closeDay?, .closeWeek?: return true
        default: return false
        }
    }

    // MARK: v11 – sync state (P4.15, P4.18)

    /// v11 P4.18: the lasting sync problem to show on the main screen (iPhone above the content, Mac at the foot of
    /// the sidebar and in the menu bar window) – never in the demo or on the practice page, never for short errors.
    var syncProblem: SyncProblem? {
        guard !isSandbox else { return nil }
        let state: SyncState = syncProblemState
        guard SyncGerman.isPersistentProblem(mode: state.mode, account: state.account, quotaExceeded: quotaExceededShown) else {
            return nil
        }
        switch state.mode {
        case .memory: return SyncProblem(kind: .memory)
        case .local: return SyncProblem(kind: .local)
        case .iCloud: return SyncProblem(kind: state.account == .noAccount ? .noAccount : .quotaFull)
        case .demo: return nil
        }
    }

    /// The sync state the line looks at – debug builds can fake one (`-FakeSyncProblem local|memory|quota`).
    private var syncProblemState: SyncState {
        #if DEBUG
        switch fakeSyncProblem {
        case "local": return SyncState(mode: .local(reason: nil))
        case "memory": return SyncState(mode: .memory(reason: nil))
        case "quota": return SyncState(mode: .iCloud(container: ""), account: .available)
        default: break
        }
        #endif
        return sync.state
    }

    private var quotaExceededShown: Bool {
        #if DEBUG
        if fakeSyncProblem == "quota" { return true }
        #endif
        return quotaExceeded
    }

    /// The line as it shows: an orange one closed for this launch is gone, the red one never.
    var visibleSyncProblem: SyncProblem? {
        guard let problem = syncProblem else { return nil }
        return syncProblemDismissed && !problem.isCritical ? nil : problem
    }

    /// v11 P4.15: Einstellungen → "Geräte im Abgleich" → "Entfernen" for an old installation – its entry and its
    /// version go (an active device notes itself again); "Widerrufen" writes them back.
    func forgetDevice(_ device: SyncDevice, label: String) {
        guard !isSandbox else { return }
        let store = self.store
        let buildKey: String = SyncBuild.key(installID: device.installID)
        let seenValue: String? = store.setting(device.key)
        let buildValue: String? = store.setting(buildKey)
        writeDevice(seen: nil, build: nil, device: device)
        AppLog.info("Device removed from the sync list", category: "sync")
        toasts.show("„\(label)“ entfernt", symbol: "trash") { [weak self] in
            self?.writeDevice(seen: seenValue, build: buildValue, device: device)
        }
    }

    private func writeDevice(seen: String?, build: String?, device: SyncDevice) {
        let store = self.store
        let now = Date()
        store.withoutUndo {
            var change = RecordChange()
            store.writeSetting(device.key, seen, now: now, change: &change)
            store.writeSetting(SyncBuild.key(installID: device.installID), build, now: now, change: &change)
            if !change.isEmpty { store.commit(change, origin: .maintenance) }
        }
        syncTick += 1
    }

    // MARK: Opening things

    /// A CSV opened from Files or another app, or a deep link (thalia://close-day …). v18 (WP20): links with an argument
    /// (thalia://day/2026-12-21, thalia://week/2026-W52, thalia://goal/3, thalia://capture/note …) through `ThaliaRoute`;
    /// a link it can't read goes by its name as before.
    func open(_ url: URL) {
        // Kv13: an answer link (thalia://antwort?t=…&d=…, from the answer page) – never logged either.
        if FeedbackLink.isAnswerURL(url) {
            openFeedbackAnswer(FeedbackLink.findAnswer(in: url.absoluteString))
            return
        }
        // Kv12 wave 3: an invite (thalia://teilen?t=…&k=…&n=…) before every other rule – never logged, it holds the key.
        if ShareInvite.isInviteURL(url) {
            openInvite(ShareInvite(url: url))
            return
        }
        if (url.scheme ?? "").lowercased() == AppInfo.urlScheme {
            let link: ThaliaRoute = ThaliaRoute(url: url) ?? .legacy(url.host() ?? url.lastPathComponent)
            route(link.destination)
            return
        }
        AppLog.info("Opened \(url.lastPathComponent)", category: "import")
        pendingImport = url
        sheet = .importPlan(prompt: false)
    }

    /// Kv12 wave 3: „Einladung annehmen“ for an invite – from a link (`open(_:)`) or from pasted text
    /// (`ShareInvite.find(in:)`, „Einladung einsetzen“). Nil: the link was broken, a note says so. An open sheet with typed
    /// input stays (as for every route).
    func openInvite(_ invite: ShareInvite?) {
        #if os(macOS)
        if !isSandbox && tour == nil { MainWindow.showWithoutEnvironment() }
        #endif
        guard let invite else {
            toasts.show("\(ShareError.invalidInvite.message) – \(ShareError.invalidInvite.hint)", symbol: "link")
            return
        }
        if onboarding != nil {
            // „Thalia einrichten“ is open: the invite follows when it closes (`openPendingInvite`).
            pendingInvite = invite
            toasts.show("Nach „Thalia einrichten“ öffnet Thalia die Einladung.", symbol: "person.2")
            return
        }
        if blocksSheetCommands {
            toasts.show("Erst sichern oder verwerfen – dann öffnet Thalia die Einladung.", symbol: "square.and.pencil")
            return
        }
        // Someone followed already (the link in „Rückmeldung anfragen“): their week at once – the name and key the link
        // carries are taken over quietly.
        if case .following(let share) = sharing.check(invite) {
            let updated: IncomingShare = sharing.addInvite(invite, myName: share.myName) ?? share
            sheet = .sharePartner(updated.id)
            return
        }
        sheet = .acceptInvite(invite)
    }

    /// Kv13: an answer of „Rückmeldung per Link“ – from the answer page's link (`open(_:)`). The answers are taken at once
    /// (also while a sheet is open); what was taken opens unless a sheet with typed input is open.
    func openFeedbackAnswer(_ answer: FeedbackLink.Answer?) {
        #if os(macOS)
        if !isSandbox && tour == nil { MainWindow.showWithoutEnvironment() }
        #endif
        guard let answer else {
            toasts.show(FeedbackLinkImport.damaged.message, symbol: FeedbackLinkImport.damaged.symbol)
            return
        }
        let result: FeedbackLinkImport = sharing.importAnswer(answer)
        toasts.show(result.message, symbol: result.symbol)
        guard let shown = result.shown, onboarding == nil, !blocksSheetCommands else { return }
        if case .offered = result {
            // „Übernehmen?“ waits on the person's page.
            sheet = .shareDetail(shown.shareID)
        } else {
            sheet = .feedbackAnswers(shown.shareID, shown.week)
        }
    }

    /// Kv12 wave 3: the invite opened during „Thalia einrichten“, now that it closed (`OnboardingFinish`). True when one
    /// was waiting (the tour waits then).
    @discardableResult
    func openPendingInvite() -> Bool {
        guard let invite = pendingInvite else { return false }
        pendingInvite = nil
        openInvite(invite)
        return true
    }

    /// Widget, notification and Shortcut destinations. "close-day:2026-11-16" and
    /// "close-week:2026-W47" carry their day / week (R18, R40). v11 P4.2: on the Mac the main window comes to the
    /// front first – or opens when it was closed (never from the practice page or the tour).
    func route(_ destination: String) {
        #if os(macOS)
        if !isSandbox && tour == nil { MainWindow.showWithoutEnvironment() }
        #endif
        refreshToday()
        let parts: [String] = destination.split(separator: ":", maxSplits: 1).map(String.init)
        let name: String = parts.first ?? destination
        let argument: String? = parts.count > 1 ? parts[1] : nil
        // Audit v12: a reminder, widget, control or Shortcut never throws away an open sheet with unsaved input
        // (the menu commands already wait, R14) – the sheet stays, a note says why.
        var opensSheet: Bool = !AppModel.routesWithoutSheet.contains(name)
        #if os(macOS)
        if name == "glance", fitsGlanceInspector { opensSheet = false }
        // v18 (WP20): the Mac's settings are a window of their own – an open sheet with input stays as it is.
        if name == "settings" { opensSheet = false }
        #endif
        if opensSheet, blocksSheetCommands {
            toasts.show("Erst sichern oder verwerfen – dann öffnet Thalia das Ziel.", symbol: "square.and.pencil")
            return
        }
        switch name {
        case "close-day", "catch-up":
            // v18 (WP20): "catch-up[:<day>]" – "Gestern nachtragen" on the morning reminder, like Erfassen's „Gestern
            // nachtragen“ (`CaptureNow`): the closing of yesterday, to fill in what is still open.
            let fallback: DayKey = name == "catch-up" ? today.adding(days: -1) : dayToClose()
            let day: DayKey = argument.flatMap { DayKey($0) } ?? fallback
            tab = .today
            sidebar = .today
            selectedDay = day
            selectedWeek = day.week
            sheet = .closeDay(day)
        case "close-week":
            let week: WeekKey = argument.flatMap { WeekKey($0) } ?? weekToCloseNow()
            tab = .week
            sidebar = .week
            selectedWeek = week
            sheet = .closeWeek(week)
        case "week":
            tab = .week
            sidebar = .week
            // v18 (WP20): "week:2026-W52" (thalia://week/2026-W52) shows that week.
            selectedWeek = argument.flatMap { WeekKey($0) } ?? today.week
        case "goals":
            tab = .goals
            sidebar = .goals
        case "day":
            // v18 (WP20): "day:2026-12-21" (thalia://day/…) – Heute on that day.
            showDay(argument.flatMap { DayKey($0) } ?? today)
        case "category":
            // v18 (WP26): "category:1.2" (Spotlight, „Kategorie öffnen“) – Heute today, on that category's page.
            // v18 (WP30): "category:1.2/2026-12-21" (Handoff, thalia://category/1.2/2026-12-21) – on that day.
            var key: String = argument ?? ""
            var day: DayKey = today
            if let slash = key.lastIndex(of: "/"), let given = DayKey(String(key[key.index(after: slash)...])) {
                day = given
                key = String(key[..<slash])
            }
            if !key.isEmpty {
                showCategory(key, on: day)
            } else {
                goToToday()
            }
        case "review":
            // v18 (WP30): thalia://review (Handoff) – Rückblick.
            closeSheetForPage()
            tab = .review
            sidebar = .review
        case "goal":
            // v18 (WP20): "goal:3" (thalia://goal/3) – Ziele opens the goal's page (`GoalsContent`).
            closeSheetForPage()
            tab = .goals
            sidebar = .goals
            pendingGoalKey = argument
        case "capture":
            // v18 (WP20): thalia://capture/expense|note|measure|work.
            openCapture(argument ?? "")
        case "settings":
            // v18 (WP20): thalia://settings, thalia://settings/widgets.
            openSettings(page: argument)
        case "import":
            sheet = .importPlan(prompt: true)
        case "work":
            openWork()
        case "create":
            tab = .today
            sidebar = .today
            sheet = .create
        case "expense":
            openExpense()
        case "focus":
            sheet = .focus(today)
        case "glance":
            #if os(macOS)
            // The Mac shows "Heute im Blick" as the right column next to Today (R59) – as a sheet while the
            // window is too narrow for it (P4.1).
            tab = .today
            sidebar = .today
            if fitsGlanceInspector {
                showsGlanceInspector = true
            } else {
                sheet = .dayOverview(today)
            }
            #else
            sheet = .dayOverview(today)
            #endif
        case "goal-review":
            sheet = .goalReview
        case "weekly-goals":
            sheet = .weeklyGoals(today.week)
        case "past-import":
            sheet = .importPast(argument.flatMap { WeekKey($0) })
        case "range-pdf":
            sheet = .rangePDF
        case "connected-apps":
            sheet = .connectedApps
        case "plan-ai":
            // Kv12: "plan-ai[:2026-W52]" – „Woche mit Thalia planen“ for that week (else the week to plan now).
            sheet = .planWithAI(argument.flatMap { WeekKey($0) } ?? weekToPlan())
        case "ai-check":
            // Kv12: „Ziele prüfen lassen“.
            sheet = .aiCheck
        case "ai-chat":
            // Kv13: „Thalia fragen“.
            sheet = .aiChat
        case "onboarding":
            // Kv12 wave 2: „Thalia einrichten“ (thalia://onboarding).
            openOnboarding()
        case "reading":
            sheet = .reading(today, itemID: nil)
        case "goal-entry":
            sheet = .goalEntry(today, resultID: nil)
        default:
            tab = .today
            sidebar = .today
            selectedDay = today
        }
    }

    /// Routes that only switch the tab and open no sheet.
    static let routesWithoutSheet: Set<String> = ["week", "goals", "today", "", "day", "goal", "review"]

    /// "work": the work sheet for today – v18: Fokus when the power-hours come from Theo (they are entered there).
    private func openWork() {
        tab = .today
        sidebar = .today
        if captureContext().workFromApps {
            sheet = .focus(selectedDay)
            toasts.show("Power-Hours kommen aus Theo", symbol: "arrow.left.arrow.right")
        } else {
            sheet = .work(WorkDraft(day: today))
        }
    }

    /// "expense": today's spending – v18: from Finn the list of the day shown (read-only), with a note why there is no
    /// new entry.
    private func openExpense() {
        if captureContext().spendingInFinn {
            sheet = .expenses(captureDay)
            toasts.show("Ausgaben kommen aus Finn", symbol: "arrow.left.arrow.right")
        } else {
            sheet = .expenses(today)
        }
    }

    /// v18 (WP20): thalia://capture/<kind> – one of Erfassen's sheets for today; without a kind (or another one) Erfassen.
    private func openCapture(_ kind: String) {
        switch kind {
        case "work":
            openWork()
        case "expense":
            openExpense()
        case "note":
            tab = .today
            sidebar = .today
            sheet = .note(nil, today)
        case "measure":
            tab = .today
            sidebar = .today
            sheet = .measure(code: "", day: today)
        default:
            tab = .today
            sidebar = .today
            sheet = .create
        }
    }

    /// v18 (WP20): Heute on `day` – a link (thalia://day/…).
    private func showDay(_ day: DayKey) {
        closeSheetForPage()
        tab = .today
        sidebar = .today
        selectedDay = day
        selectedWeek = day.week
        todayPage = nil
    }

    /// v18 (WP26, WP30): Heute on `day` at a category's page – Spotlight („Kategorie öffnen“, today) and Handoff (the day
    /// the other device showed). The page stays when the day changes (`todayPageDay`, as „Heute im Blick“ does).
    private func showCategory(_ key: String, on day: DayKey) {
        closeSheetForPage()
        if selectedDay != day {
            todayPageDay = day
            selectedDay = day
        }
        selectedWeek = day.week
        openFoundCategory(key)
    }

    /// v18 (WP20): a link to a page (a day, a goal) shows that page – an open sheet without typed input closes; one with
    /// input stays (Audit v12).
    private func closeSheetForPage() {
        guard sheet != nil, !blocksSheetCommands else { return }
        sheet = nil
    }

    /// v18 (WP20): thalia://settings[/<page>]. iPhone and iPad: Einstellungen as the sheet – "widgets" (Widgets und
    /// Kontrollzentrum), "backups" (Sicherungen), "health" (Apple Health), (Kv12) "ki" / "ai" (KI (Claude)) or (Kv12 wave 2)
    /// "tracking" (Mein Tracking) on top. Mac: the settings window (RootView opens it), on the tab the page names ("daten",
    /// "hilfe", "ki" …; "backups" → Daten, "tracking" → Allgemein).
    private func openSettings(page: String?) {
        let name: String = page ?? ""
        #if os(macOS)
        if name == SettingsPage.sharing.rawValue || name == "teilen" {
            // Kv12 wave 3: „Teilen und Rechenschaft“ has no tab – its sheet on the main window.
            if blocksSheetCommands {
                toasts.show("Erst sichern oder verwerfen – dann öffnet Thalia „Teilen und Rechenschaft“.", symbol: "square.and.pencil")
            } else {
                sheet = .sharing
            }
            return
        }
        if let tab = MacSettingsTab(rawValue: name) {
            MacSettingsTab.select(tab)
        } else if name == "backups" {
            MacSettingsTab.select(.data)
        } else if name == "ai" {
            // Kv12: "ki" is the tab's own name; "ai" works too.
            MacSettingsTab.select(.ai)
        } else if name == SettingsPage.tracking.rawValue || name == "mein-tracking" {
            // Kv12 wave 2: „Mein Tracking“ sits in Allgemein (its Erfassen section).
            MacSettingsTab.select(.general)
        }
        settingsWindowRequested = true
        #else
        switch name {
        case "widgets":
            sheet = .settingsPage(.widgets)
        case "backups":
            sheet = .settingsPage(.backups)
        case "health":
            sheet = .settingsPage(.health)
        case ThaliaAI.settingsPage, "ai":
            // Kv12: Einstellungen → KI (Claude) (`openAISettings`, thalia://settings/ki).
            sheet = .settingsPage(.ai)
        case SettingsPage.tracking.rawValue, "mein-tracking":
            // Kv12 wave 2: Einstellungen → „Mein Tracking“ (thalia://settings/tracking).
            sheet = .settingsPage(.tracking)
        case SettingsPage.sharing.rawValue, "teilen":
            // Kv12 wave 3: Einstellungen → „Teilen und Rechenschaft“ (thalia://settings/teilen).
            sheet = .settingsPage(.sharing)
        default:
            sheet = .settings
        }
        #endif
    }

    // MARK: v18 (WP30) – Handoff

    /// The place the main window shows, for Handoff to the other devices (`ThaliaActivity`, RootView): Heute on today
    /// (`.today`) or another day, at a category's page; the week shown; Ziele or a goal's page (`shownGoalKey`); Rückblick.
    /// Nil in the demo, on the tour's practice page and while the tour is open – nothing of theirs ever travels.
    var handoffRoute: ThaliaRoute? {
        guard !isSandbox, !launch.isDemo, tour == nil, tourModel == nil else { return nil }
        #if os(macOS)
        let shown: AppTab = sidebar ?? .today
        #else
        let shown: AppTab = tab
        #endif
        switch shown {
        case .today:
            let otherDay: DayKey? = selectedDay == today ? nil : selectedDay
            if case .category(let key)? = todayPage {
                let page: ThaliaRoute = ThaliaRoute.category(key, otherDay)
                if AppModel.readsBack(page) { return page }
            }
            guard let otherDay else { return ThaliaRoute.today }
            return ThaliaRoute.day(otherDay)
        case .week:
            return ThaliaRoute.week(selectedWeek)
        case .goals:
            if let key = shownGoalKey {
                let page: ThaliaRoute = ThaliaRoute.goal(key)
                if AppModel.readsBack(page) { return page }
            }
            return ThaliaRoute.legacy("goals")
        case .review:
            return ThaliaRoute.review
        }
    }

    /// v18 (WP30): a route whose link reads back as the same route – a key a link can't carry (a space, an umlaut) doesn't
    /// travel; Handoff then carries the page around it.
    private static func readsBack(_ route: ThaliaRoute) -> Bool {
        guard let url = route.url else { return false }
        return ThaliaRoute(url: url) == route
    }

    // MARK: v18 (WP25) – „Punkt finden…“

    /// The word the screenshot `-DemoScreen quick-find` finds (neutral demo text).
    static let quickFindDemoQuery = "Wasser"

    /// An item of the day shown: Today on its category page with the item selected – on the Mac and the iPad its list
    /// has the keys, so 1–4 mark it at once. The iPhone shows the page.
    func openFoundItem(code: String, categoryKey: String) {
        sheet = nil
        tab = .today
        sidebar = .today
        todayPage = .category(categoryKey)
        pendingItemSelection = code
        focusTodayPage = true
        repeatFocusAfterSheet()
    }

    /// A category of the day shown: its page on Today, the first open item selected (as "Weiter" does).
    func openFoundCategory(_ key: String) {
        sheet = nil
        tab = .today
        sidebar = .today
        todayPage = .category(key)
        // No item left over from an earlier search – the page selects its first open item.
        pendingItemSelection = nil
        focusTodayPage = true
        repeatFocusAfterSheet()
    }

    /// A page: Heute like ⌘1, Woche the week of the day shown, Ziele, Rückblick; Leseliste and Planbasis as their sheets,
    /// Einstellungen as the settings window (Mac) or sheet.
    func openFoundPage(_ page: QuickFindPage) {
        sheet = nil
        switch page {
        case .today:
            tab = .today
            sidebar = .today
            pendingItemSelection = nil
            focusTodayPage = true
            repeatFocusAfterSheet()
        case .week:
            route("week:" + selectedDay.week.string)
        case .goals:
            route("goals")
        case .review:
            tab = .review
            sidebar = .review
        case .readingList:
            sheet = .readingList
        case .planBasis:
            sheet = .planBasis
        case .settings:
            route("settings")
        }
    }

    /// The sheet slides away while Today's list is asked for the keys – a focus set meanwhile can get lost, so the
    /// request comes once more after it (the selection stays).
    private func repeatFocusAfterSheet() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, self.sheet == nil, (self.sidebar ?? .today) == .today, self.tab == .today else { return }
            self.focusTodayPage = true
        }
    }

    // MARK: Launch arguments (screenshots in CI)

    /// `-Demo -DemoScreen <name>` opens a screen; `-Tour` / `-TourStep <id>` open the tour.
    private func applyLaunchOptions() {
        if launch.resetTour { TourSchedule().reset() }
        // v15: the folded hints only for their screenshot – the simulator keeps device settings between launches.
        if launch.isDemo, !isSandbox {
            UserDefaults.standard.set(launch.screen == "today-hints-collapsed", forKey: TodaySettings.hintsCollapsedKey)
            // v18: no paused tour from an earlier launch in a demo screenshot (only "settings" shows one, below).
            tourResumeStepID = nil
        }
        switch launch.screen {
        case "week":
            tab = .week
            sidebar = .week
        case "goals":
            tab = .goals
            sidebar = .goals
        case "review":
            tab = .review
            sidebar = .review
        case "create":
            sheet = .create
        case "day-info":
            // v17 (TASKS-v17 §1): the day's type and note – a short form at half height over Today.
            tab = .today
            sidebar = .today
            selectedDay = today
            sheet = .dayInfo(today)
        case "close-day":
            sheet = .closeDay(today)
        case "close-day-done":
            // v19: the closing right after „Abschließen“ – Thalia confirms it (BuddyCard).
            CloseDayForm.demoClosesOnAppear = true
            sheet = .closeDay(today)
        case "close-week":
            tab = .week
            sidebar = .week
            selectedWeek = today.week.adding(weeks: -1)
            sheet = .closeWeek(today.week.adding(weeks: -1))
        case "close-week-feedback", "close-week-days", "catch-up-day":
            // v13 (TASKS-v13 §1.1.2): the running week's closing, scrolled to "Rückmeldung" and "Noch offen diese
            // Woche" (`CloseWeekForm`); v15 (TASKS-v15 §2): scrolled to "Tage nachtragen", or its first open day pushed.
            tab = .week
            sidebar = .week
            selectedWeek = today.week
            sheet = .closeWeek(today.week)
        case "today-hints-collapsed":
            // v15 (TASKS-v15 §1): Today with the hints folded to one line.
            tab = .today
            sidebar = .today
        case "today-end":
            // v16 (TASKS-v16 §1): Today's first page scrolled to its end – it runs on beneath the bars (CategoryPage).
            tab = .today
            sidebar = .today
            selectedDay = today
        case "today-done":
            // v16 (TASKS-v16 §3): a finished category – its head offers "Weiter" (the demo's 1.2 is complete).
            tab = .today
            sidebar = .today
            selectedDay = today
            todayPageDay = today
            todayPage = .category("1.2")
        case "app-day":
            // v14 (TASKS-v14 §1.1): Today's last page with "Aus den Apps".
            tab = .today
            sidebar = .today
            selectedDay = today
            todayPageDay = today
            todayPage = .day
        case "import":
            sheet = .importPlan(prompt: true)
        case "work":
            sheet = .work(WorkDraft(day: today))
        case "overview":
            sheet = .dayOverview(today)
        case "focus":
            sheet = .focus(today)
        case "expenses":
            sheet = .expenses(today)
        case "weekly-goals":
            sheet = .weeklyGoals(today.week)
        case "goal-review":
            sheet = .goalReview
        case "trash":
            sheet = .trash
        case "pdf-week":
            sheet = .pdf(.week(today.week.adding(weeks: -1)))
        case "pdf-day":
            sheet = .pdf(.day(today))
        case "past-import":
            sheet = .importPast(nil)
        case "range-pdf":
            sheet = .rangePDF
        case "archive":
            // v9: the demo's archive week with its "Archiv" card (grades, a holiday, "Ohne Zuordnung").
            tab = .week
            sidebar = .week
            selectedWeek = Demo.archiveWeek(today: today)
        case "report":
            sheet = .report(today.week.adding(weeks: -1))
        case "explainer":
            sheet = .explainer(.scoring)
        case "settings":
            sheet = .settings
            // v18: „Tour fortsetzen (Schritt 12 von …)“ in Hilfe for the screenshot – in memory only.
            let steps: [TourStep<ThaliaTourSnapshot>] = tourCatalog.allSteps
            if steps.count > 12 { tourResumeStepID = steps[11].id }
        case "widgets":
            // v18: Einstellungen → „Widgets und Kontrollzentrum“ (iPhone).
            #if os(iOS)
            sheet = .settingsPage(.widgets)
            #else
            break
            #endif
        case "widgets-more":
            // v18: the same page scrolled to „Zustände“ (open, closed, new morning).
            #if os(iOS)
            sheet = .settingsPage(.widgetsStates)
            #else
            break
            #endif
        case "widgets-category":
            // v18 (WP31): the gallery at the „Bereich“ widget (one category as a checklist).
            #if os(iOS)
            sheet = .settingsPage(.widgetsCategory)
            #else
            break
            #endif
        case "backup":
            // v11 (§1.8.2): Einstellungen → Deine Daten → "Sicherungen".
            sheet = .settingsPage(.backups)
        case "health":
            // HEALTHSHARE: Einstellungen → Apple Health with "Health-Werte mit Mac und Watch teilen" (iPhone; the gate is
            // open in debug builds, the demo shows the switch on).
            #if os(iOS)
            sheet = .settingsPage(.health)
            #else
            break
            #endif
        case "goal-detail", "reading":
            // v10: the Ziele page opens the books goal's page or the reading list by itself (once per launch).
            tab = .goals
            sidebar = .goals
        case "connected-apps":
            // v10: the demo's sample source "Demo" from its records – the App Group is never touched.
            sheet = .connectedApps
        case "plan-basis":
            // v12 (§1.1.4): the Planbasis with the demo's neutral sections and rule (`DemoData`).
            sheet = .planBasis
        case "ai-plan", "ai-plan-run", "ai-plan-work":
            // Kv12: „Woche mit Thalia planen“ for next week – step 4 with sample values ("ai-plan") or step 5 with a canned
            // recommendation and a finished plan ("ai-plan-run"); the sheet sets itself up (`WeekPlanningModel.applyDemo`),
            // in memory only, never online.
            sheet = .planWithAI(today.week.adding(weeks: 1))
        case "ai-check":
            // Kv12: „Ziele prüfen lassen“ with the canned result (the demo service never goes online).
            AIDocumentCheckView.demoShowsResult = true
            sheet = .aiCheck
        case "settings-ai":
            // Kv12: Einstellungen → KI (Claude) with the demo's checked key, „Modell A“ and the consent given.
            sheet = .settingsPage(.ai)
        case "ai-chat":
            // Kv13: „Thalia fragen“ with the canned question, answer and proposal card (in memory, never online).
            AIChatView.demoShowsChat = true
            sheet = .aiChat
        case "ai-analysis":
            // Kv13: Rückblick with the canned „Thalia-Analyse“ (in memory, never online).
            analysis.showDemo(week: today.week.adding(weeks: -1))
            tab = .review
            sidebar = .review
        case "onboarding", "onboarding-goals", "onboarding-trackers", "onboarding-summary", "onboarding-ai":
            // Kv12 wave 2: „Thalia einrichten“ – the flow reads the screen itself and opens its step with a canned draft
            // (`OnboardingModel.applyDemo`: Willkommen, Ziele, a goal's page, the summary, or "onboarding-ai" the description
            // with the canned answer); in the demo nothing is saved or created.
            onboarding = OnboardingRequest(entry: .manual)
        case "settings-tracking":
            // Kv12 wave 2: Einstellungen → „Mein Tracking“ with the demo's values (no profile record: today's values).
            sheet = .settingsPage(.tracking)
        case "share-settings":
            // Kv12 wave 3: „Teilen und Rechenschaft“ with the demo's canned shares (`ShareDemo`: with Sam, from Alex) – in
            // memory, never online.
            // iPhone and iPad: Einstellungen with the page on top; the Mac: the page's own sheet.
            #if os(iOS)
            if launch.isDemo { sheet = .settingsPage(.sharing) }
            #else
            if launch.isDemo { sheet = .sharing }
            #endif
        case "feedback-auto":
            // Kv14: „Teilen und Rechenschaft“ with „Antworten automatisch empfangen“ open (`FeedbackLinkCard`).
            FeedbackLinkCard.demoShowsAutomatic = true
            #if os(iOS)
            if launch.isDemo { sheet = .settingsPage(.sharing) }
            #else
            if launch.isDemo { sheet = .sharing }
            #endif
        case "share-invite":
            // Kv12 wave 3: „Person einladen“ at its invite step (QR code, link) of the demo's share with Sam.
            if launch.isDemo, let share = sharing.demoOutgoing { sheet = .shareInvite(share.id) }
        case "share-partner":
            // Kv12 wave 3: the week the demo's Alex shares (built from the demo store's week, `DemoShareCloud`).
            if launch.isDemo, let share = sharing.demoIncoming { sheet = .sharePartner(share.id) }
        case "share-feedback":
            // Kv12 wave 3: „Rückmeldung geben“ for Alex's running week.
            if launch.isDemo, let share = sharing.demoIncoming { sheet = .shareFeedback(share.id, today.week) }
        case "share-detail":
            // Kv12 wave 3 review: the demo's share with Sam – Sam's feedback, the scope in two lists, „So sieht es Sam“.
            if launch.isDemo, let share = sharing.demoOutgoing { sheet = .shareDetail(share.id) }
        case "feedback-answers":
            // Kv13: what Sam answered (as after an answer link) – with „Zählt für …“ when the questionnaire counts.
            if launch.isDemo, let share = sharing.demoOutgoing, let feedback = sharing.receivedFeedback(share).first {
                sheet = .feedbackAnswers(share.id, feedback.week)
            }
        case "test-notes":
            // Kv14: „Testnotizen“ with three made-up notes and generated pictures (in memory); the floating button shows.
            if launch.isDemo { sheet = .testNotes }
        case "test-notes-github":
            // Kv14: „An Claude senden“ einrichten over the list (the shared test-notes repository; nothing is sent).
            if launch.isDemo {
                TestNotesListView.demoShowsSetup = true
                sheet = .testNotes
            }
        case "test-note":
            // Kv14: a note being written – a sample text and a generated picture of the screen (in memory).
            if launch.isDemo { sheet = .testNote(TestNoteEditor.demo()) }
        case "ai-plan-feedback":
            // Kv12 wave 3 review: this week's planning at step „Rückmeldung“ with Sam's feedback for last week („Von Sam
            // erhalten“, `WeekPlanningModel.applyDemo`) – in memory only.
            if launch.isDemo { sheet = .planWithAI(today.week) }
        case "quick-find":
            // v18 (WP25): „Punkt finden…“ over Today with a word typed – the demo's „Genug Wasser“ and its category.
            tab = .today
            sidebar = .today
            selectedDay = today
            quickFindStartQuery = AppModel.quickFindDemoQuery
            sheet = .quickFind
        case "no-plan":
            // v18: Today on a day of next week – the demo plans only this week and the last, so it has no plan.
            tab = .today
            sidebar = .today
            selectedDay = today.adding(days: 7)
        case "today-glance":
            // v18 (Mac): Today with "Heute im Blick" as the right column – in memory only (the stored choice stays).
            tab = .today
            sidebar = .today
            selectedDay = today
            inspectorStorage = true
        case "week-summary":
            // v18 (Mac): the week table with its "Wochenübersicht" column – in memory only.
            tab = .week
            sidebar = .week
            selectedWeek = today.week
            weekSummaryStorage = true
        case "week-cursor":
            // v18 (Mac): the week table – it shows its keyboard cursor for this screen by itself (WeekTable).
            tab = .week
            sidebar = .week
            selectedWeek = today.week
        case "perf":
            // v18 (Mac): Today, then ten marks set and taken back as taps would, and the probe's numbers in the log.
            tab = .today
            sidebar = .today
            selectedDay = today
            #if os(macOS)
            startPerfRun()
            #endif
        default:
            // "menubar" and "settings-window" open their windows in ThaliaApp.
            break
        }
        if launch.startTour { startTour() }
    }

    #if os(macOS)
    /// v18 (`-Demo -DemoScreen perf`, Mac): once the window is built, sets a mark on up to 10 open items of today and
    /// takes it back (300 ms apart, like taps through `setMark`) and writes `PerfProbe.dump()` to the log after each
    /// item – the numbers of the CI run's Mac log (week builds, cache hits, times), even when CI ends the app (about
    /// 12 s after the launch) before the last item. Demo data only (its own in-memory store).
    private func startPerfRun() {
        guard launch.isDemo, !isSandbox else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self else { return }
            let day: DayKey = self.today
            let context: WeekContext = self.store.weekContext(for: day.week, today: day, goalYear: false)
            let openItems: [PlanItem] = Array(context.openToDo(on: day).prefix(10))
            self.logPerf("start, \(openItems.count) open items")
            var done: Int = 0
            for item in openItems {
                guard let mark = context.options(item, on: day).first else { continue }
                self.setMark(mark, item: item, day: day)
                try? await Task.sleep(for: .milliseconds(300))
                self.setMark(nil, item: item, day: day)
                try? await Task.sleep(for: .milliseconds(300))
                done += 1
                self.logPerf("item \(done)/\(openItems.count)")
            }
        }
    }

    /// v18: one line of the perf run – "perf: run, item 3/10 · context builds 4, cache hits 31, …". As a notice, like
    /// LaunchDiagnostics' own perf lines: `log show` (CI's mac-log.txt) leaves info lines out without `--info`.
    private func logPerf(_ step: String) {
        let line: String = "run, \(step) · \(PerfProbe.dump())"
        AppLog.notice(line, category: "perf")
    }
    #endif
}

extension AppSheet {
    /// Kv12 wave 3: a sheet of following someone (their invite, their week, the feedback to them) – the first run's
    /// „Thalia einrichten“ doesn't close it (`AppModel.openOnboarding`).
    var isFollowing: Bool {
        switch self {
        case .acceptInvite, .sharePartner, .shareFeedback: return true
        default: return false
        }
    }
}
