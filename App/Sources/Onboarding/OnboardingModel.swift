import SwiftUI
import Observation
import BinisoftKit
import ThaliaCore

// Kv12 wave 2 (App 1): "Thalia einrichten" – the onboarding for people who start with an empty Thalia. Seven calm steps:
//   1. Willkommen – what Thalia does, "Kein Konto nötig – deine Daten bleiben in deinem iCloud.", "Los geht's",
//      "Ich nutze Thalia schon auf einem anderen Gerät" (explains the iCloud wait, closes), "Später"
//   2. Über dich – name (optional), the goal year (start, end, review week), motto (optional)
//   3. Ziele – starter goal cards (`StarterLibrary`), own goals, "In eigenen Worten beschreiben (mit Claude)" (wave 1's AI),
//      at most 12
//   4. Kategorien und Tracking – one page per goal: its categories with the suggested trackers as toggles and
//      "Eigener Punkt" (`TrackerBuilder`)
//   5. Deine Woche – work days, which categories are work, power-hours, spending, fixed weekly rules
//   6. Planen – with Claude (own key), a prompt for a chat app (ChatGPT, Claude, another one), by hand
//   7. Zusammenfassung – what will be created; "Thalia einrichten" applies it through the import (preview, apply) and
//      writes the profile, the goal year and the rules (Shared/TrackerStore+Onboarding.swift)
// The draft (`OnboardingDraft`, Core) lives on this device only (UserDefaults, saved a moment after every change and when
// the step changes or the flow closes) – nothing syncs and nothing is written before step 7. The texts, the rules of the
// draft and the plan it builds are Core's (Onboarding/, AI/OnboardingAI.swift), tested there.
//
// Integration (for the integration agent – the files of this folder and Shared/TrackerStore+Onboarding.swift change
// nothing outside them):
//   - AppModel: a property next to `tour`:
//         /// Kv12 wave 2: "Thalia einrichten" while it is open (`OnboardingPresenter`).
//         var onboarding: OnboardingRequest?
//     and, for the empty states, Settings and the route: `app.onboarding = OnboardingRequest(entry: .manual)` (close an
//     open sheet first, as `openTour` does).
//   - RootView.body: `.modifier(OnboardingPresenter(request: $app.onboarding, app: app))` next to `TourPresenter`
//     (full screen on iPhone, a sheet on iPad and the Mac; it offers the tour when the onboarding closes).
//   - RootView `.task` – the first-run rule, before the tour (the tour comes after the onboarding):
//         if await OnboardingGate.shouldOffer(app) {
//             app.onboarding = OnboardingRequest(entry: .firstRun)
//         } else {
//             app.offerTourIfNeeded()
//         }
//     (`shouldOffer`: not demo, sandbox or screenshots; no goals, categories or items; not postponed with "Später";
//     no other device of the account known; waits while iCloud is busy (at most 90 s, 6 s when no sync begins) – data that
//     arrives meanwhile means no onboarding.) Goals, categories or items that arrive while it is open close it with "Deine
//     Daten aus iCloud sind da." and nothing is written (the view watches them itself; "Thalia einrichten" checks again).
//   - The tour's practice page: add the onboarding to what it doesn't offer (`isUnavailableInPractice`) – or simply
//     never set `onboarding` on the sandbox model.
//   - Empty Today (`NoPlanView`) and Ziele (`ThaliaEmptyState`): "Thalia einrichten" (`OnboardingText.entryTitle`,
//     `OnboardingText.entrySymbol`) next to the existing buttons; Einstellungen → Jahresziele: "Thalia einrichten …"
//     (`OnboardingText.settingsTitle`) instead of "Meine Struktur einrichten" for a non-legacy profile.
//   - Route "onboarding" (`route(_:)`, `thalia://onboarding` if wanted): `app.onboarding = OnboardingRequest(entry: .manual)`.
//   - Screenshots (`applyLaunchOptions()`): `case "onboarding", "onboarding-goals", "onboarding-trackers",
//     "onboarding-summary", "onboarding-ai": onboarding = OnboardingRequest(entry: .manual)` – the flow reads
//     `launch.screen` itself and opens the matching step with a canned draft (`OnboardingDraft.sample`; "onboarding-ai" the
//     description sheet with the canned answer), in memory only: in the demo nothing is saved or created. ci.env:
//     `onboarding`, `onboarding-goals`, `onboarding-trackers`, `onboarding-summary` on the iPhone, `onboarding` on the Mac.

// MARK: - Entry, request, outcome

/// What opened the onboarding.
enum OnboardingEntry: String, Sendable {
    /// Offered by itself at the first launch (an empty store, iCloud had its chance).
    case firstRun
    /// "Thalia einrichten" from an empty screen, Einstellungen or a link.
    case manual
}

/// The onboarding while it is open (`AppModel.onboarding`, `OnboardingPresenter`).
struct OnboardingRequest: Identifiable, Equatable {
    let id = UUID()
    var entry: OnboardingEntry = .manual

    init(entry: OnboardingEntry = .manual) {
        self.entry = entry
    }
}

/// How the onboarding ended.
enum OnboardingOutcome {
    /// "Thalia einrichten" – what was created (for "Widerrufen") and the draft it came from (kept again after an undo).
    case created(OnboardingApplied, OnboardingDraft)
    /// "Später" (or ×): the app stays empty; the draft is kept for the next time.
    case postponed
    /// "Ich nutze Thalia schon auf einem anderen Gerät".
    case otherDevice
    /// Goals came from iCloud while it was open – nothing was written.
    case dataArrived
    /// The demo or the practice page: nothing was saved or created.
    case demo
}

// MARK: - Steps

/// The seven steps.
enum OnboardingStep: Int, CaseIterable, Identifiable {
    case welcome
    case about
    case goals
    case trackers
    case week
    case planning
    case summary

    var id: Int { rawValue }

    /// The navigation title.
    var title: String {
        switch self {
        case .welcome: return "Willkommen"
        case .about: return "Über dich"
        case .goals: return "Ziele"
        case .trackers: return "Kategorien und Tracking"
        case .week: return "Deine Woche"
        case .planning: return "Planen"
        case .summary: return "Zusammenfassung"
        }
    }

    /// The word of the progress dots (VoiceOver, the Mac's tooltip).
    var shortTitle: String {
        switch self {
        case .trackers: return "Tracking"
        default: return title
        }
    }

    var next: OnboardingStep? { OnboardingStep(rawValue: rawValue + 1) }
    var previous: OnboardingStep? { OnboardingStep(rawValue: rawValue - 1) }

    /// Needs at least one goal (the goal pages, the summary).
    var needsGoals: Bool {
        self == .trackers || self == .summary
    }
}

// MARK: - Texts

/// The onboarding's words that other screens use too (entry points) and the longer sentences.
enum OnboardingText {
    /// The entry points (empty Today and Ziele, the route).
    static let entryTitle = "Thalia einrichten"
    /// Einstellungen → Jahresziele with a non-legacy profile.
    static let settingsTitle = "Thalia einrichten …"
    static let entrySymbol = "sparkles"

    static let welcomeTitle = "Willkommen bei Thalia"
    static let welcomeBuddy = "Ich helfe dir, deine Ziele in kleine Schritte für jede Woche zu teilen."
    static let welcomeLines: [String] = [
        "Du legst fest, was dir dieses Jahr wichtig ist, und hakst jeden Tag ab, was du geschafft hast.",
        "Am Ende der Woche siehst du, wie nah du deinen Zielen gekommen bist – und planst die nächste.",
    ]
    static let iCloudLine = "Kein Konto nötig – deine Daten bleiben in deinem iCloud."
    static let otherDeviceTitle = "Ich nutze Thalia schon auf einem anderen Gerät"
    static let otherDeviceAlertTitle = "Deine Daten kommen aus iCloud"
    static let otherDeviceMessage = "Bleib mit demselben Apple-Account angemeldet und lass Thalia eine Weile offen – deine Ziele und Wochen erscheinen nach und nach, oft in wenigen Minuten. Hier wird nichts eingerichtet."
    static let laterHint = "Thalia bleibt leer, bis du loslegst – „Thalia einrichten“ findest du in Heute und Ziele."

    /// The toast when goals arrived from iCloud while the onboarding was open.
    static let dataArrived = "Deine Daten aus iCloud sind da."
    /// The summary's note and the question before "Thalia einrichten" while iCloud may still bring data (`OnboardingGate`).
    static let syncWaitTitle = "iCloud lädt vielleicht noch Daten"
    static let syncWaitMessage = "Nutzt du Thalia schon auf einem anderen Gerät, warte, bis deine Ziele hier sind – sonst ersetzt die Einrichtung sie auf allen Geräten."
    static let syncWaitNote = "iCloud lädt vielleicht noch Daten von einem anderen Gerät. Nutzt du Thalia dort schon, warte, bis deine Ziele hier sind."
    /// The toast after "Später".
    static let postponedToast = "Später einrichten: „Thalia einrichten“ in Heute oder Ziele"
    /// The toast in the demo.
    static let demoToast = "Demo – es wurde nichts angelegt."

    static let trackerHint = "Ein Punkt ist eine Ja/Nein-Frage über dein eigenes Verhalten – „30 Minuten gelesen“, „Vor 23:00 im Bett“."
    static let trackerDetail = "Schalte die Vorschläge ein, die zu dir passen, oder leg mit „Eigener Punkt“ etwas Eigenes an: abhaken an festen Tagen, so oft pro Woche, eine Menge, eine Grenze, eine Uhrzeit, Werte aus Apple Health, eine Liste oder ein Ergebnis fürs ganze Zieljahr."
    static let finalNote = "Nichts ist endgültig: Ziele, Kategorien und Punkte änderst du jederzeit. Danach zeigt dir die Tour die wichtigsten Handgriffe."
}

// MARK: - Device storage

/// The draft and the "Später" mark – on this device only (UserDefaults), never synced.
enum OnboardingStorage {
    static let draftKey = "onboarding.draft"
    static let postponedKey = "onboarding.postponed"
    /// The text of "In eigenen Worten beschreiben".
    static let descriptionKey = "onboarding.description"

    static func draft(in defaults: UserDefaults = .standard) -> OnboardingDraft? {
        guard let data = defaults.data(forKey: draftKey) else { return nil }
        return OnboardingDraft(data: data)
    }

    static func save(_ draft: OnboardingDraft, in defaults: UserDefaults = .standard) {
        guard let data = draft.data else { return }
        defaults.set(data, forKey: draftKey)
    }

    /// After "Thalia einrichten": the draft and the description go.
    static func clear(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: draftKey)
        defaults.removeObject(forKey: descriptionKey)
        defaults.removeObject(forKey: postponedKey)
    }

    /// "Später" or "anderes Gerät" was chosen – the onboarding doesn't open by itself again.
    static func isPostponed(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: postponedKey)
    }

    static func setPostponed(_ postponed: Bool, in defaults: UserDefaults = .standard) {
        if postponed {
            defaults.set(true, forKey: postponedKey)
        } else {
            defaults.removeObject(forKey: postponedKey)
        }
    }
}

// MARK: - First run

/// The first-run rule: an empty store on a real launch, after iCloud had its chance.
@MainActor
enum OnboardingGate {
    /// When no iCloud sync begins at all (offline, no account yet), the first launch waits this long before it offers the
    /// onboarding.
    static let iCloudWait: TimeInterval = 6
    /// While iCloud is busy it waits at most this long (a new device's first sync can take a while).
    static let syncWait: TimeInterval = 90
    /// After a sync ended, this long without a new one before the store counts as empty (the next import often follows).
    static let quietTime: TimeInterval = 4

    /// An empty store (no goals, categories or items) outside the demo, the screenshots and the practice page – and only in
    /// a store that keeps its data (not the temporary one when the store couldn't be opened: its banner stays in view).
    static func isFirstRun(_ app: AppModel) -> Bool {
        guard !app.isSandbox, !app.launch.isDemo else { return false }
        switch app.mode {
        case .memory, .demo:
            return false
        case .iCloud, .local:
            return app.store.isEmptyForOnboarding
        }
    }

    /// Another device of this iCloud account has noted itself (`sync.seen.`): its data is on the way, or Thalia was set up
    /// (or put off) there – no onboarding by itself.
    static func hasOtherDevice(_ store: TrackerStore) -> Bool {
        let own: String = TrackerStore.installID
        return store.syncDevices().contains { $0.installID != own }
    }

    /// iCloud may still bring data from another device (the summary says so and asks before it sets up): iCloud is on, this
    /// device's first sync isn't done, and iCloud is busy or another device of the account is known.
    static func iCloudMayStillLoad(_ app: AppModel) -> Bool {
        guard app.mode.isSynced, !app.isSandbox, !app.launch.isDemo, !SyncProgress.firstImportDone else { return false }
        return app.sync.state.isSyncing || hasOtherDevice(app.store)
    }

    /// Whether to open the onboarding by itself now: a first run that wasn't postponed and knows no other device. With
    /// iCloud it waits while iCloud is busy (at most `syncWait`), then `quietTime` after the last sync; when no sync begins at
    /// all, `iCloudWait`. Goals, categories, items or another device that arrive meanwhile mean no onboarding.
    static func shouldOffer(_ app: AppModel) async -> Bool {
        guard isFirstRun(app), !OnboardingStorage.isPostponed(), !hasOtherDevice(app.store) else { return false }
        if app.mode.isSynced {
            let started = Date()
            var sawSync = false
            var quietSince: Date?
            while true {
                let now = Date()
                let waited: TimeInterval = now.timeIntervalSince(started)
                if waited >= syncWait { break }
                let state = app.sync.state
                if state.isSyncing {
                    sawSync = true
                    quietSince = nil
                } else if state.account == .noAccount || state.account == .restricted {
                    // Nothing will come from iCloud.
                    break
                } else if state.lastSync != nil || state.lastError != nil {
                    // A sync ended (in this launch): a short quiet time – the next import may follow.
                    sawSync = true
                    let since: Date = quietSince ?? now
                    quietSince = since
                    if now.timeIntervalSince(since) >= quietTime { break }
                } else if !sawSync && waited >= iCloudWait {
                    // No sync began at all: offline, or no account yet.
                    break
                }
                try? await Task.sleep(for: .milliseconds(500))
                if Task.isCancelled { return false }
                if !app.store.isEmptyForOnboarding || hasOtherDevice(app.store) { return false }
            }
        }
        return isFirstRun(app) && !hasOtherDevice(app.store)
    }
}

// MARK: - Model

/// The flow's state: the draft (saved on this device), the step, the summary's check and the set-up. One per flow.
@MainActor
@Observable
final class OnboardingModel {
    let entry: OnboardingEntry
    private(set) var draft: OnboardingDraft
    private(set) var step: OnboardingStep = .welcome
    /// The goal page of step 4 (index into `pageGoals`).
    private(set) var goalPage = 0
    private(set) var loaded = false
    /// The demo or the practice page: nothing is saved, nothing is created.
    private(set) var isDemo = false
    /// The store had no goals, categories or items when the flow opened – what arrives now came from iCloud.
    private(set) var startedEmpty = true
    /// The goal keys the store holds already (the summary warns that the same numbers are written over).
    private(set) var existingGoalKeys: [String] = []
    /// Finn is connected (the spending card mentions it).
    private(set) var hasFinn = false
    /// `-DemoScreen onboarding-ai`: the description sheet opens with the canned answer.
    var showsDescribe = false
    /// The description sheet shows the canned answer once (`onboarding-ai`).
    @ObservationIgnored var demoShowsAIResult = false

    // The summary
    var firstWeek: WeekKey
    private(set) var today: DayKey
    private(set) var summary: OnboardingSummary?
    private(set) var preview: ImportPreview?
    private(set) var isChecking = false
    private(set) var isApplying = false
    private(set) var didApply = false

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var isDirty = false
    @ObservationIgnored private var previewRun = 0
    @ObservationIgnored private let defaults: UserDefaults

    init(entry: OnboardingEntry, today: DayKey = DayKey.today(), defaults: UserDefaults = .standard) {
        self.entry = entry
        self.today = today
        self.defaults = defaults
        draft = OnboardingDraft(today: today)
        firstWeek = OnboardingModel.defaultFirstWeek(today: today)
    }

    /// The first week: this one from Monday to Thursday, else the next (a week that is almost over would start with
    /// missed weekly quotas).
    static func defaultFirstWeek(today: DayKey) -> WeekKey {
        today.weekday.rawValue <= Weekday.thursday.rawValue ? today.week : today.week.adding(weeks: 1)
    }

    /// The weeks the summary offers: this one and the next.
    var firstWeekChoices: [WeekKey] { [today.week, today.week.adding(weeks: 1)] }

    // MARK: Loading

    func load(_ app: AppModel) {
        guard !loaded else { return }
        let store: TrackerStore = app.store
        today = app.today
        firstWeek = OnboardingModel.defaultFirstWeek(today: app.today)
        isDemo = app.launch.isDemo || app.isSandbox
        existingGoalKeys = store.onboardingGoalKeys()
        startedEmpty = existingGoalKeys.isEmpty && store.isEmptyForOnboarding
        hasFinn = store.exchangeSources().ids.contains(CaptureDecision.finnSource)
        if isDemo {
            applyDemo(screen: app.launch.screen ?? "")
        } else if let saved = OnboardingStorage.draft(in: defaults) {
            draft = saved
            step = OnboardingStep(rawValue: saved.step) ?? .welcome
        } else {
            draft = OnboardingDraft(today: app.today)
        }
        if step.needsGoals && draft.liveGoals.isEmpty { step = .goals }
        loaded = true
    }

    // MARK: Editing (every change is saved a moment later)

    /// Changes the draft and saves it soon.
    func edit(_ change: (inout OnboardingDraft) -> Void) {
        var copy: OnboardingDraft = draft
        change(&copy)
        guard copy != draft else { return }
        draft = copy
        scheduleSave()
    }

    /// A binding to one field of the draft that saves through `edit`.
    func binding<Value>(_ path: WritableKeyPath<OnboardingDraft, Value>) -> Binding<Value> {
        Binding(
            get: { self.draft[keyPath: path] },
            set: { value in self.edit { $0[keyPath: path] = value } }
        )
    }

    /// The goal year's start; the review week follows when it was the default.
    func setGoalYearStart(_ day: DayKey) {
        edit { draft in
            draft.goalYearStart = day
            if draft.reviewWeek < day.week { draft.reviewWeek = draft.goalYearEnd.week.adding(weeks: -3) }
        }
    }

    /// The goal year's end; a review week that was 3 weeks before the old end moves with it.
    func setGoalYearEnd(_ day: DayKey) {
        edit { draft in
            let wasDefault: Bool = draft.reviewWeek == draft.goalYearEnd.week.adding(weeks: -3)
            draft.goalYearEnd = day
            if wasDefault || draft.reviewWeek > day.week { draft.reviewWeek = day.week.adding(weeks: -3) }
        }
    }

    /// The weeks the review can be in (the goal year's).
    var reviewChoices: [WeekKey] {
        let start: WeekKey = min(draft.goalYearStart, draft.goalYearEnd).week
        let end: WeekKey = max(draft.goalYearStart, draft.goalYearEnd).week
        var weeks: [WeekKey] = []
        var week: WeekKey = start
        while week <= end, weeks.count < 60 {
            weeks.append(week)
            week = week.adding(weeks: 1)
        }
        if !weeks.contains(draft.reviewWeek) { weeks.append(draft.reviewWeek) }
        return weeks.sorted()
    }

    // MARK: Goals

    /// The goal with this id.
    func goal(_ id: String) -> OnboardingDraft.Goal? {
        draft.goals.first { $0.id == id }
    }

    /// The goal made from `starter`, if it was chosen.
    func goal(from starter: StarterGoal) -> OnboardingDraft.Goal? {
        draft.goals.first { $0.starterID == starter.id }
    }

    /// A starter card was tapped: chosen ↔ not chosen. False when 12 goals are there already.
    @discardableResult
    func toggle(_ starter: StarterGoal) -> Bool {
        var fitted = true
        edit { fitted = $0.toggle(starter) }
        return fitted
    }

    /// "Eigenes Ziel".
    func addGoal(title: String) {
        let trimmed: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        edit { _ = $0.addGoal(title: trimmed) }
    }

    func renameGoal(_ id: String, to title: String) {
        let trimmed: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        editGoal(id) { $0.title = trimmed }
    }

    func setIntent(_ id: String, _ text: String) {
        editGoal(id) { $0.intent = text }
    }

    /// The goal's title while it is typed (an empty one is kept until the page is left).
    func setGoalTitle(_ id: String, _ text: String) {
        editGoal(id) { $0.title = text }
    }

    func removeGoal(_ id: String) {
        edit { $0.removeGoal(id: id) }
        if goalPage >= pageGoals.count { goalPage = max(0, pageGoals.count - 1) }
    }

    /// Moves a goal up or down in the list (its number follows the order).
    func moveGoal(_ id: String, by offset: Int) {
        edit { draft in
            guard let index = draft.goals.firstIndex(where: { $0.id == id }) else { return }
            let target: Int = index + offset
            guard draft.goals.indices.contains(target) else { return }
            draft.goals.swapAt(index, target)
        }
    }

    private func editGoal(_ id: String, _ change: (inout OnboardingDraft.Goal) -> Void) {
        edit { draft in
            guard let index = draft.goals.firstIndex(where: { $0.id == id }) else { return }
            change(&draft.goals[index])
        }
    }

    /// The draft Claude wrote ("Entwurf übernehmen") – its goals replace the chosen ones; the person edits them in the
    /// next steps.
    func adopt(_ proposed: OnboardingDraft) {
        edit { draft in
            var merged: OnboardingDraft = proposed
            merged.id = draft.id
            merged.step = OnboardingStep.goals.rawValue
            draft = merged
        }
        step = .goals
        goalPage = 0
    }

    // MARK: Categories and trackers

    private func editCategory(goalID: String, categoryID: String, _ change: (inout OnboardingDraft.Category) -> Void) {
        edit { draft in
            guard let goal = draft.goals.firstIndex(where: { $0.id == goalID }),
                  let category = draft.goals[goal].categories.firstIndex(where: { $0.id == categoryID }) else { return }
            change(&draft.goals[goal].categories[category])
        }
    }

    func addCategory(goalID: String, title: String) {
        let trimmed: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        editGoal(goalID) { $0.categories.append(OnboardingDraft.Category(title: trimmed)) }
    }

    func setCategoryTitle(goalID: String, categoryID: String, _ title: String) {
        editCategory(goalID: goalID, categoryID: categoryID) { $0.title = title }
    }

    func removeCategory(goalID: String, categoryID: String) {
        editGoal(goalID) { goal in goal.categories.removeAll { $0.id == categoryID } }
    }

    func setTracker(_ isOn: Bool, goalID: String, categoryID: String, trackerID: String) {
        editCategory(goalID: goalID, categoryID: categoryID) { category in
            guard let index = category.trackers.firstIndex(where: { $0.id == trackerID }) else { return }
            category.trackers[index].isOn = isOn
        }
    }

    /// A tracker from `TrackerBuilder`: replaces the one with its id, else is added (chosen).
    func saveTracker(_ tracker: TrackerDraft, goalID: String, categoryID: String) {
        editCategory(goalID: goalID, categoryID: categoryID) { category in
            if let index = category.trackers.firstIndex(where: { $0.id == tracker.id }) {
                category.trackers[index] = tracker
            } else {
                var added: TrackerDraft = tracker
                added.isOn = true
                category.trackers.append(added)
            }
        }
    }

    func removeTracker(goalID: String, categoryID: String, trackerID: String) {
        editCategory(goalID: goalID, categoryID: categoryID) { category in
            category.trackers.removeAll { $0.id == trackerID }
        }
    }

    // MARK: The week

    func setWork(_ isWork: Bool, goalID: String, categoryID: String) {
        editCategory(goalID: goalID, categoryID: categoryID) { $0.isWork = isWork }
    }

    func setPowerHoursPerWeek(_ hours: Double?, goalID: String, categoryID: String) {
        var kept: Double? = nil
        if let hours, hours.isFinite, hours > 0, hours < 1000 { kept = hours }
        editCategory(goalID: goalID, categoryID: categoryID) { $0.powerHoursPerWeek = kept }
    }

    /// Every category of the goals that are built, with its goal (step 5's lists).
    var categoryRows: [OnboardingCategoryRow] {
        var rows: [OnboardingCategoryRow] = []
        for goal in draft.liveGoals {
            for category in goal.categories where !category.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                rows.append(OnboardingCategoryRow(goalID: goal.id, goalTitle: goal.title, category: category))
            }
        }
        return rows
    }

    /// "Ausgaben verfolgen": on picks the finance goal (or the first one), off clears it.
    func setTracksSpending(_ on: Bool) {
        edit { draft in
            guard on else {
                draft.spendingGoalID = nil
                return
            }
            guard draft.spendingGoalID == nil else { return }
            let goals: [OnboardingDraft.Goal] = draft.liveGoals
            draft.spendingGoalID = (goals.first { $0.starterID == "finanzen" } ?? goals.first)?.id
        }
    }

    func addRule() {
        edit { $0.weeklyRules.append("") }
    }

    func setRule(_ index: Int, _ text: String) {
        edit { draft in
            guard draft.weeklyRules.indices.contains(index) else { return }
            draft.weeklyRules[index] = text
        }
    }

    func removeRule(_ index: Int) {
        edit { draft in
            guard draft.weeklyRules.indices.contains(index) else { return }
            draft.weeklyRules.remove(at: index)
        }
    }

    // MARK: Moving

    /// The goals of step 4's pages – every goal, also one whose title is being retyped (it stays on its page; only goals
    /// with a title are built).
    var pageGoals: [OnboardingDraft.Goal] {
        Array(draft.goals.prefix(OnboardingDraft.maxGoals))
    }

    /// The goal shown on step 4.
    var pageGoal: OnboardingDraft.Goal? {
        let goals: [OnboardingDraft.Goal] = pageGoals
        guard goals.indices.contains(goalPage) else { return goals.first }
        return goals[goalPage]
    }

    var canGoBack: Bool { step != .welcome }

    /// "Weiter" is possible (step 3 needs a goal).
    var canAdvance: Bool {
        switch step {
        case .goals: return !draft.liveGoals.isEmpty
        case .summary: return false
        default: return true
        }
    }

    /// "Weiter": the next goal page on step 4, else the next step.
    func advance() {
        if step == .trackers, goalPage + 1 < pageGoals.count {
            goalPage += 1
            return
        }
        guard canAdvance, let next = step.next else { return }
        go(to: next)
    }

    /// "Zurück": the previous goal page on step 4, else the previous step (step 5 back to the last goal page).
    func back() {
        if step == .trackers, goalPage > 0 {
            goalPage -= 1
            return
        }
        guard let previous = step.previous else { return }
        go(to: previous)
        if previous == .trackers { goalPage = max(0, pageGoals.count - 1) }
    }

    /// Jumps to a step (the progress dots); the goal pages and the summary need a goal – without one it is step 3.
    func go(to target: OnboardingStep) {
        var destination: OnboardingStep = target
        if destination.needsGoals && draft.liveGoals.isEmpty { destination = .goals }
        if destination == .trackers && step != .trackers { goalPage = 0 }
        if goalPage >= pageGoals.count { goalPage = max(0, pageGoals.count - 1) }
        step = destination
        edit { $0.step = destination.rawValue }
        flush()
    }

    /// Where the goal pages stand ("Ziel 2 von 4").
    var goalPageLabel: String {
        "Ziel \(min(goalPage + 1, max(1, pageGoals.count))) von \(pageGoals.count)"
    }

    // MARK: Saving

    private func scheduleSave() {
        guard !isDemo else { return }
        isDirty = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Saves the draft now (the step changed, the flow closes).
    func flush() {
        saveTask?.cancel()
        saveTask = nil
        guard !isDemo, !didApply, isDirty else { return }
        isDirty = false
        OnboardingStorage.save(draft, in: defaults)
    }

    /// "Später" or "anderes Gerät": the draft stays, the onboarding doesn't open by itself again.
    func postpone() {
        flush()
        guard !isDemo else { return }
        OnboardingStorage.setPostponed(true, in: defaults)
    }

    // MARK: The summary

    /// The counts and lines of step 7 and the import's reading of the plan file (warnings, notices).
    func prepareSummary(store: TrackerStore) {
        let current: OnboardingDraft = draft
        let week: WeekKey = firstWeek
        summary = OnboardingBuilder.summary(current, firstWeek: week)
        previewRun += 1
        let run: Int = previewRun
        let text: String = OnboardingBuilder.document(current, firstWeek: week)
        isChecking = true
        Task { [weak self] in
            let read: ImportPreview = await store.onboardingPreview(text)
            guard let self, self.previewRun == run else { return }
            self.preview = read
            self.isChecking = false
        }
    }

    /// What the import's reading found – skipped rows, warnings, notices (normally none).
    var previewProblems: [String] {
        guard let preview else { return [] }
        return Array((preview.document.skipped + preview.document.warnings + preview.notices).prefix(6))
    }

    /// "Thalia einrichten" is possible.
    var canCreate: Bool {
        !draft.liveGoals.isEmpty && !isApplying && !didApply
    }

    /// "Thalia einrichten": the plan file through the import (read again right before), then the records. `done` gets the
    /// result once it is saved. The demo creates nothing.
    func create(app: AppModel, done: @escaping (OnboardingOutcome) -> Void) {
        guard canCreate else { return }
        flush()
        if isDemo {
            didApply = true
            done(.demo)
            return
        }
        isApplying = true
        let store: TrackerStore = app.store
        let current: OnboardingDraft = draft
        let week: WeekKey = firstWeek
        let text: String = OnboardingBuilder.document(current, firstWeek: week)
        let defaults: UserDefaults = self.defaults
        Task { @MainActor [weak self] in
            // The button's progress is drawn before the import's one save.
            try? await Task.sleep(for: .milliseconds(50))
            let fresh: ImportPreview = await store.onboardingPreview(text)
            // Data from iCloud arrived meanwhile (the view only watches while nothing is being set up): nothing is written –
            // the plan file's goals "1" … "n" would replace the arriving ones on every device.
            if let self, self.startedEmpty, !store.isEmptyForOnboarding {
                AppLog.info("Onboarding not applied: data arrived from iCloud", category: "store")
                self.isApplying = false
                done(.dataArrived)
                return
            }
            if !fresh.document.skipped.isEmpty || !fresh.document.warnings.isEmpty {
                AppLog.notice("Onboarding: the plan file read with \(fresh.document.skipped.count) skipped rows and \(fresh.document.warnings.count) warnings", category: "store")
            }
            let applied: OnboardingApplied = store.applyOnboarding(current, preview: fresh, firstWeek: week)
            self?.didApply = true
            self?.isApplying = false
            OnboardingStorage.clear(in: defaults)
            done(.created(applied, current))
        }
    }

    // MARK: Demo (`-DemoScreen onboarding`, `onboarding-goals`, `onboarding-trackers`, `onboarding-summary`, `onboarding-ai`)

    /// The screenshots: a canned draft on the screen's step – in memory only.
    func applyDemo(screen: String) {
        let name: String = screen.hasSuffix("-ax") ? String(screen.dropLast(3)) : screen
        draft = OnboardingDraft.sample(today: today)
        switch name {
        case "onboarding-goals":
            step = .goals
        case "onboarding-trackers":
            step = .trackers
            goalPage = 0
        case "onboarding-summary":
            step = .summary
        case "onboarding-ai":
            step = .goals
            showsDescribe = true
            demoShowsAIResult = true
        default:
            step = .welcome
        }
    }
}

/// A category with its goal (step 5's lists of work categories and power-hours).
struct OnboardingCategoryRow: Identifiable {
    let goalID: String
    let goalTitle: String
    let category: OnboardingDraft.Category

    var id: String { category.id }
}
