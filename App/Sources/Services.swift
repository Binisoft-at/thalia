import Foundation
import SwiftUI
import UserNotifications
import BinisoftKit
import ThaliaCore
#if os(iOS)
import HealthKit
#endif

// MARK: Reminders

/// Local notifications from `ReminderSettings` (Core): morning start, the evening review (one per
/// day for the next 7 days, closed days left out) and the weekly review. Tapping one opens the
/// right screen; "In 30 Min." on the evening one brings it back later (R80). v11 P4.17: the mornings and
/// the weekly review are planned per day like the evenings (no repeating notifications any more) – no
/// morning on a sick or holiday day, no "Wochenabschluss" for a closed week; like the evenings they end
/// after about 7 days without opening Thalia.
enum ReminderScheduler {
    /// The stored settings; the Mac starts with every reminder off (the iPhone already reminds).
    static func load() -> ReminderSettings {
        guard let data = UserDefaults.standard.data(forKey: ReminderSettings.storageKey),
              let settings = try? JSONDecoder().decode(ReminderSettings.self, from: data) else { return defaults }
        return settings
    }

    static var defaults: ReminderSettings {
        #if os(macOS)
        return .macDefault
        #else
        return ReminderSettings()
        #endif
    }

    static func save(_ settings: ReminderSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: ReminderSettings.storageKey)
        }
    }

    /// Suffix of a snoozed evening reminder ("thalia.evening.2026-11-16.snooze").
    static let snoozeSuffix = ".snooze"

    /// v8: days without an evening reminder whatever the caller passes – sick and holiday days
    /// (set by `AppModel`, so Settings skips them too).
    @MainActor static var skipsDay: ((DayKey) -> Bool)?

    /// v11 P4.17: whether a week is closed and whether it has a plan – the weekly review is left out for a
    /// closed week whose next one is planned (set by `AppModel`, so every caller of `apply` uses them).
    @MainActor static var isWeekClosed: ((WeekKey) -> Bool)?
    @MainActor static var weekHasPlan: ((WeekKey) -> Bool)?

    /// v16 (TASKS-v16 §5): the open points of the days the reminders are about (from `start` minus a week to two weeks
    /// on), so evening, morning and the weekly review say how much is still open (set by `AppModel`).
    @MainActor static var dayCounts: ((DayKey) -> [DayKey: ReminderDayCount])?

    /// v18 (WP20): the buttons on the reminders. "Tag abschließen" on the evening one (next to "In 30 Min."), "Gestern
    /// nachtragen" on a morning while yesterday has something open, "Woche abschließen" on the weekly review – each opens
    /// Thalia at that place (`NotificationRouter`).
    static let closeDayActionID = "thalia.closeDay"
    static let morningCategoryID = "thalia.morning"
    static let catchUpActionID = "thalia.morning.catchup"
    static let weeklyCategoryID = "thalia.weekly"
    static let closeWeekActionID = "thalia.weekly.close"
    /// v18 (WP20): the notification groups – morning and evening together, the weekly review apart.
    static let dayThreadID = "thalia.day"
    static let weekThreadID = "thalia.week"
    /// v18 (WP20): the evening's snoozed copy keeps its place in the summary (`relevanceScore`).
    static let eveningRelevance: Double = 0.9

    /// The actions: "Tag abschließen" and "In 30 Min." on the evening reminder (R80), v18 (WP20) "Gestern nachtragen" on
    /// the morning and "Woche abschließen" on the weekly review.
    static func registerCategories() {
        let closeDay = UNNotificationAction(identifier: closeDayActionID, title: "Tag abschließen", options: [.foreground],
                                            icon: UNNotificationActionIcon(systemImageName: "moon"))
        let snooze = UNNotificationAction(identifier: ReminderSettings.snoozeActionID, title: "In 30 Min.", options: [],
                                          icon: UNNotificationActionIcon(systemImageName: "clock"))
        let evening = UNNotificationCategory(identifier: ReminderSettings.eveningCategoryID, actions: [closeDay, snooze],
                                             intentIdentifiers: [], options: [])
        let catchUp = UNNotificationAction(identifier: catchUpActionID, title: "Gestern nachtragen", options: [.foreground],
                                           icon: UNNotificationActionIcon(systemImageName: "clock.arrow.circlepath"))
        let morning = UNNotificationCategory(identifier: morningCategoryID, actions: [catchUp],
                                             intentIdentifiers: [], options: [])
        let closeWeek = UNNotificationAction(identifier: closeWeekActionID, title: "Woche abschließen", options: [.foreground],
                                             icon: UNNotificationActionIcon(systemImageName: "calendar.badge.checkmark"))
        let weekly = UNNotificationCategory(identifier: weeklyCategoryID, actions: [closeWeek],
                                            intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([evening, morning, weekly])
    }

    /// v18 (WP20): which of the three reminders a request is.
    private enum Kind {
        case morning, evening, weekly
    }

    /// v18 (WP20): the action category of a request – the evening's always; the morning's only while yesterday has
    /// something open ("Gestern nachtragen"); the weekly review's only for "Wochenabschluss" (not "Nächste Woche planen").
    private static func category(_ kind: Kind, request: ReminderSettings.DatedRequest,
                                 counts: [DayKey: ReminderDayCount]) -> String {
        switch kind {
        case .evening:
            return ReminderSettings.eveningCategoryID
        case .morning:
            let open: Int = counts[request.day.adding(days: -1)]?.open ?? 0
            return open > 0 ? morningCategoryID : ""
        case .weekly:
            return request.destination.hasPrefix("close-week") ? weeklyCategoryID : ""
        }
    }

    /// Replaces the planned reminders. Asks for permission only with `authorize` (after the tour,
    /// in Settings); otherwise plans only when notifications are already allowed. Returns a short
    /// status line for Settings.
    @MainActor
    static func apply(_ settings: ReminderSettings, authorize: Bool,
                      isClosed: @escaping (DayKey) -> Bool = { _ in false }) async -> String {
        // Audit v12: one run at a time. Two runs (Settings' .task and a quick toggle, or a sync) interleaved their
        // remove and add steps – the older settings could be planned last and stay.
        let previous: Task<String, Never>? = running
        let task = Task { @MainActor in
            _ = await previous?.value
            return await applyNow(settings, authorize: authorize, isClosed: isClosed)
        }
        running = task
        return await task.value
    }

    /// The run `apply` waits for before it starts its own.
    @MainActor private static var running: Task<String, Never>?

    /// v18: what the last run planned – "id|fire date|title|body|category" per request. A run that would plan the same
    /// again (and finds those requests still pending) changes nothing.
    @MainActor static var lastPlanned: [String] = []

    /// Thalia's pending reminders – also the repeating ones of earlier versions; a snoozed evening stays.
    @MainActor
    private static func pendingThaliaIDs(_ center: UNUserNotificationCenter) async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix("thalia.") && !$0.hasSuffix(snoozeSuffix) }
    }

    /// v18: every pending reminder of Thalia goes; the next run plans afresh.
    @MainActor
    private static func removePlanned(_ center: UNUserNotificationCenter) async {
        let old: [String] = await pendingThaliaIDs(center)
        center.removePendingNotificationRequests(withIdentifiers: old)
        lastPlanned = []
    }

    @MainActor
    private static func applyNow(_ settings: ReminderSettings, authorize: Bool,
                                 isClosed: @escaping (DayKey) -> Bool) async -> String {
        let center = UNUserNotificationCenter.current()
        // v18: every reminder off – nothing to count or plan.
        guard settings.morning || settings.evening || settings.weekly else {
            await removePlanned(center)
            return "Keine Erinnerungen geplant."
        }
        // v18: the permission first – the open points are counted only when the reminders can show.
        let status = await center.notificationSettings().authorizationStatus
        if status != .authorized {
            await removePlanned(center)
            guard authorize else { return "Mitteilungen sind für Thalia noch nicht erlaubt." }
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
                guard granted else { return "Mitteilungen sind für Thalia ausgeschaltet (Systemeinstellungen → Mitteilungen)." }
            } catch {
                AppLog.warning("Notification permission failed: \(error.localizedDescription)", category: "reminders")
                return "Mitteilungen konnten nicht erlaubt werden."
            }
        }
        let skips: ((DayKey) -> Bool)? = skipsDay
        let weekClosed: ((WeekKey) -> Bool)? = isWeekClosed
        let weekPlanned: ((WeekKey) -> Bool)? = weekHasPlan
        let start: DayKey = DayKey.today()
        // v16: the open points as they stand now – Thalia plans again whenever it comes to the front or goes away.
        let counts: [DayKey: ReminderDayCount] = dayCounts?(start) ?? [:]
        let evenings = settings.eveningRequests(from: start, isClosed: { isClosed($0) || (skips?($0) ?? false) }, counts: counts)
        // v11 P4.17: mornings and the weekly review as dated notifications (no morning on a sick or holiday day).
        let mornings = settings.morningRequests(from: start, isSkipped: { skips?($0) ?? false }, counts: counts)
        let weeklies = settings.weeklyRequests(from: start, isClosed: { weekClosed?($0) ?? false },
                                               hasPlan: { weekPlanned?($0) ?? false }, counts: counts)
        let dated: [ReminderSettings.DatedRequest] = mornings + evenings + weeklies
        guard !dated.isEmpty else {
            await removePlanned(center)
            return "Keine Erinnerungen geplant."
        }
        let now = Date()
        // v18 (WP20): which reminder each request is – for its actions, group and place in the summary.
        var kinds: [String: Kind] = [:]
        for request in weeklies { kinds[request.id] = .weekly }
        for request in mornings { kinds[request.id] = .morning }
        for request in evenings { kinds[request.id] = .evening }
        // v18: the same plan as last time, still pending – nothing is removed or added again. v18 (WP20): with the actions.
        let upcoming: [ReminderSettings.DatedRequest] = dated.filter { fireDate(of: $0) > now }
        let plan: [String] = upcoming.map { request in
            let actions: String = category(kinds[request.id] ?? .weekly, request: request, counts: counts)
            return "\(request.id)|\(Int(fireDate(of: request).timeIntervalSince1970))|\(request.title)|\(request.body)|\(actions)"
        }
        // Every pending reminder of Thalia goes first – also the repeating ones of earlier versions.
        let old: [String] = await pendingThaliaIDs(center)
        if !plan.isEmpty, plan == lastPlanned, old.count == plan.count, Set(old) == Set(upcoming.map(\.id)) {
            return "Erinnerungen unverändert – \(Format.count(plan.count, "Erinnerung", "Erinnerungen")) geplant."
        }
        center.removePendingNotificationRequests(withIdentifiers: old)
        lastPlanned = []
        registerCategories()
        var planned = 0
        for request in dated {
            let fires: Date = fireDate(of: request)
            guard fires > now else { continue }
            let kind: Kind = kinds[request.id] ?? .weekly
            let content = UNMutableNotificationContent()
            content.title = request.title
            content.body = request.body
            content.sound = .default
            // Only the evening review has "In 30 Min." (R80). v18 (WP20): the actions of each reminder.
            let actions: String = category(kind, request: request, counts: counts)
            if !actions.isEmpty { content.categoryIdentifier = actions }
            var info: [AnyHashable: Any] = ["destination": request.destination]
            switch kind {
            case .evening:
                content.threadIdentifier = dayThreadID
                content.relevanceScore = eveningRelevance
            case .morning:
                content.threadIdentifier = dayThreadID
                content.relevanceScore = 0.7
                // "Gestern nachtragen": the closing of the day before this morning (route "catch-up").
                info["catchUp"] = "catch-up:" + request.day.adding(days: -1).string
            case .weekly:
                content.threadIdentifier = weekThreadID
                content.relevanceScore = 0.4
            }
            content.userInfo = info
            var components = Calendar.current.dateComponents([.year, .month, .day], from: request.day.startDate())
            components.hour = request.hour
            components.minute = request.minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: request.id, content: content, trigger: trigger))
            planned += 1
        }
        lastPlanned = plan
        AppLog.info("Reminders scheduled: \(planned)", category: "reminders")
        return "\(Format.count(planned, "Erinnerung", "Erinnerungen")) geplant."
    }

    /// When a dated reminder shows.
    private static func fireDate(of request: ReminderSettings.DatedRequest) -> Date {
        request.day.date(minutes: Double(request.hour * 60 + request.minute))
    }

    /// v11 P4.17: the week is closed – its weekly review (pending or already shown) goes away. The next
    /// `apply` plans "Nächste Woche planen" instead when the following week has no plan yet.
    static func weekClosed(_ week: WeekKey) {
        let ids = [ReminderSettings.weeklyID(week)]
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// The day is closed: its evening reminder (pending, shown or snoozed) goes away (R80).
    static func dayClosed(_ day: DayKey) {
        let id = ReminderSettings.eveningID(day)
        let ids = [id, id + snoozeSuffix]
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// The day is open again: plan the evenings anew (no permission prompt).
    @MainActor
    static func dayReopened(_ day: DayKey, isClosed: @escaping (DayKey) -> Bool) async {
        _ = await apply(load(), authorize: false, isClosed: isClosed)
    }
}

/// Opens the screen a notification or a Shortcut points to.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()
    /// Set by `ThaliaApp`; receives "today", "close-day:2026-11-16", "close-week", "week" …
    var route: (@MainActor (String) -> Void)?

    /// v18 (WP20): where a reminder's button leads – "Tag abschließen" to the evening's day, "Gestern nachtragen" to the
    /// closing of yesterday, "Woche abschließen" to the week's closing; a tap on the reminder itself to its `destination`.
    static func target(action: String, destination: String, catchUp: String?) -> String {
        switch action {
        case ReminderScheduler.closeDayActionID:
            return destination.hasPrefix("close-day") ? destination : "close-day"
        case ReminderScheduler.catchUpActionID:
            return catchUp ?? "catch-up"
        case ReminderScheduler.closeWeekActionID:
            return destination.hasPrefix("close-week") ? destination : "close-week"
        default:
            return destination
        }
    }

    // The completion-handler variants on purpose: with the `async` ones the system's completion
    // ran off the main thread, and tapping a reminder crashed the iPhone app (1.5.0). Everything
    // here hands over to the main queue and calls the completion handler there.

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let request = response.notification.request
        let destination = request.content.userInfo["destination"] as? String ?? "today"
        if response.actionIdentifier == ReminderSettings.snoozeActionID {
            // "In 30 Min.": the same reminder once more, half an hour later (R80).
            let content = UNMutableNotificationContent()
            content.title = request.content.title
            content.body = request.content.body
            content.sound = .default
            content.categoryIdentifier = ReminderSettings.eveningCategoryID
            content.userInfo = ["destination": destination]
            // v18 (WP20): in the day's group, high in the summary – like the evening reminder.
            content.threadIdentifier = ReminderScheduler.dayThreadID
            content.relevanceScore = ReminderScheduler.eveningRelevance
            let base = request.identifier.hasSuffix(ReminderScheduler.snoozeSuffix)
                ? String(request.identifier.dropLast(ReminderScheduler.snoozeSuffix.count)) : request.identifier
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(ReminderSettings.snoozeMinutes * 60), repeats: false)
            center.add(UNNotificationRequest(identifier: base + ReminderScheduler.snoozeSuffix, content: content, trigger: trigger)) { _ in
                DispatchQueue.main.async {
                    AppLog.info("Evening reminder snoozed", category: "reminders")
                    completionHandler()
                }
            }
            return
        }
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier else {
            DispatchQueue.main.async(execute: completionHandler)
            return
        }
        let target: String = NotificationRouter.target(action: response.actionIdentifier, destination: destination,
                                                       catchUp: request.content.userInfo["catchUp"] as? String)
        let route = self.route
        DispatchQueue.main.async {
            MainActor.assumeIsolated { route?(target) }
            completionHandler()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        DispatchQueue.main.async { completionHandler([.banner, .sound]) }
    }
}

// MARK: Apple Health

/// Apple Health values as *suggestions* for measurements linked with `health:<kind>`. Read-only;
/// nothing is stored unless the person adopts a value (then device-only, guideline 5.1.3(ii)).
@MainActor
@Observable
final class HealthService {
    static let enabledKey = "thalia.health.enabled"

    var enabledStorage: Bool = UserDefaults.standard.bool(forKey: HealthService.enabledKey)
    var isEnabled: Bool {
        get { enabledStorage }
        set {
            enabledStorage = newValue
            UserDefaults.standard.set(newValue, forKey: HealthService.enabledKey)
        }
    }
    var message: String?
    private(set) var values: [String: Double] = [:]

    func suggestion(code: String, day: DayKey) -> Double? {
        values["\(code)|\(day.string)"]
    }

    #if os(iOS)
    private static let healthStore = HKHealthStore()
    private var store: HKHealthStore { Self.healthStore }

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [
            HKCategoryType(.sleepAnalysis), HKCategoryType(.mindfulSession),
        ]
        for identifier: HKQuantityTypeIdentifier in [.bodyMass, .dietaryProtein, .dietaryEnergyConsumed, .dietaryWater, .appleExerciseTime, .stepCount] {
            types.insert(HKQuantityType(identifier))
        }
        return types
    }

    func requestAccess() async {
        guard isAvailable else {
            message = "Apple Health ist auf diesem Gerät nicht verfügbar."
            return
        }
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
            message = "Freigabe angefragt. Welche Daten Thalia lesen darf, steuerst du in Health → Teilen → Apps → Thalia."
            AppLog.info("Health access requested", category: "health")
        } catch {
            message = "Health-Zugriff fehlgeschlagen: \(error.localizedDescription)"
            AppLog.warning("Health access failed", category: "health")
        }
    }

    /// Reads the suggestions for one day (only for measurements that ask for them).
    func load(day: DayKey, measures: [MeasureRecord]) async {
        guard isEnabled, isAvailable else { return }
        for measure in measures {
            guard case .health(let kind) = measure.source else { continue }
            if let value = try? await read(kind, day: day) {
                values["\(measure.code)|\(day.string)"] = value
            }
        }
    }

    // HEALTHSHARE: what Health has for `days` – each day with the measures of its week (`measures`) – for the sharing's `read`
    // (§1.4.5, TestFlight only). Doesn't touch `values` (the screens' suggestions); asks the stored switch, so any instance
    // can read. Empty without Apple Health or with the suggestions off.
    func readValues(days: [DayKey], measures: [WeekKey: [MeasureRecord]]) async -> [DayKey: [String: Double]] {
        guard UserDefaults.standard.bool(forKey: HealthService.enabledKey), isAvailable else { return [:] }
        var result: [DayKey: [String: Double]] = [:]
        for day in days {
            var found: [String: Double] = [:]
            for measure in measures[day.week] ?? [] {
                guard case .health(let kind) = measure.source else { continue }
                if let value = try? await read(kind, day: day), value.isFinite { found[measure.code] = value }
            }
            result[day] = found
        }
        return result
    }

    private func read(_ kind: HealthKind, day: DayKey) async throws -> Double? {
        let start = day.startDate()
        let end = day.adding(days: 1).startDate()
        switch kind {
        case .bodyMass:
            let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
            let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass), predicate: predicate)],
                                                     sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
            return try await descriptor.result(for: store).first?.quantity.doubleValue(for: .gramUnit(with: .kilo))
        case .protein:
            return try await sum(.dietaryProtein, unit: .gram(), start: start, end: end)
        case .energy:
            return try await sum(.dietaryEnergyConsumed, unit: .kilocalorie(), start: start, end: end)
        case .water:
            return try await sum(.dietaryWater, unit: .liter(), start: start, end: end)
        case .exercise:
            return try await sum(.appleExerciseTime, unit: .minute(), start: start, end: end)
        case .steps:
            return try await sum(.stepCount, unit: .count(), start: start, end: end)
        case .mindful:
            // Audit v12: sessions from several apps overlap and may begin the evening before – counted once, inside the day.
            let samples = try await categorySamples(.mindfulSession, start: start, end: end)
            let minutes = TimeIntervals.coveredSeconds(samples.map { (start: $0.startDate, end: $0.endDate) }, within: (start: start, end: end)) / 60
            return minutes > 0 ? minutes.rounded() : nil
        case .sleep, .bedtime:
            // The night that ends on this day: from 18:00 the evening before until noon.
            let nightStart = start.addingTimeInterval(-6 * 3600)
            let nightEnd = start.addingTimeInterval(12 * 3600)
            let samples = try await categorySamples(.sleepAnalysis, start: nightStart, end: nightEnd)
            let asleep = samples.filter { HKCategoryValueSleepAnalysis.allAsleepValues.contains(HKCategoryValueSleepAnalysis(rawValue: $0.value) ?? .awake) }
            guard !asleep.isEmpty else { return nil }
            if kind == .sleep {
                // Audit v12: Watch and iPhone (or a sleep app) record the same night – the overlap counts once.
                let seconds = TimeIntervals.coveredSeconds(asleep.map { (start: $0.startDate, end: $0.endDate) },
                                                           within: (start: nightStart, end: nightEnd))
                let hours = seconds / 3600
                guard hours > 0 else { return nil }
                return (hours * 10).rounded() / 10
            }
            guard let earliest = asleep.map(\.startDate).min() else { return nil }
            let first: Date = max(earliest, nightStart)
            let parts = Calendar.current.dateComponents([.hour, .minute], from: first)
            return Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
        }
    }

    private func sum(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date) async throws -> Double? {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let descriptor = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(identifier), predicate: predicate),
                                                     options: .cumulativeSum)
        guard let value = try await descriptor.result(for: store)?.sumQuantity()?.doubleValue(for: unit), value > 0 else { return nil }
        return (value * 100).rounded() / 100
    }

    private func categorySamples(_ identifier: HKCategoryTypeIdentifier, start: Date, end: Date) async throws -> [HKCategorySample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let descriptor = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(identifier), predicate: predicate)],
                                                 sortDescriptors: [SortDescriptor(\.startDate)])
        return try await descriptor.result(for: store)
    }
    #else
    var isAvailable: Bool { false }
    func requestAccess() async { message = "Apple Health gibt es auf diesem Gerät nicht." }
    func load(day: DayKey, measures: [MeasureRecord]) async {}
    // HEALTHSHARE: the Mac reads no Health values (it never writes the sharing).
    func readValues(days: [DayKey], measures: [WeekKey: [MeasureRecord]]) async -> [DayKey: [String: Double]] { [:] }
    #endif
}
