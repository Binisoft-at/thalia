#if os(iOS)
import Foundation
import BackgroundTasks
import BinisoftKit
import ThaliaCore

/// v18 (WP20): Thalia on the iPhone looks into the App Group also while it is closed. iOS wakes it now and then (it learns
/// when Thalia is used; never in Low Power Mode or with Hintergrundaktualisierung off) – then Serena's night, Finn's
/// spending and Theo's power-hours go into the synced inbox and so to the Mac, the watch and the widget without Thalia
/// being opened, and the reminders are planned again with the open points as they stand (they no longer end about 7
/// days after the last opening).
///
/// The identifier is in Config/iOS/Info.plist (`BGTaskSchedulerPermittedIdentifiers`, `$(PRODUCT_BUNDLE_IDENTIFIER).refresh`)
/// with the background mode `fetch` – plain Info.plist keys, no entitlement. ThaliaApp hands the task to `run`
/// (`.backgroundTask(.appRefresh(_:))`); RootView asks for the next one when Thalia goes to the background, `run` at its end.
enum BackgroundRefresh {
    /// "<bundle id>.refresh" – the same as in Info.plist.
    static var identifier: String { (Bundle.main.bundleIdentifier ?? "thalia") + ".refresh" }

    /// The morning look, before the morning reminder: 06:30 (minutes after midnight).
    static let morningMinutes: Double = 6 * 60 + 30

    /// Device only: when the last background look ended (for Einstellungen → Verbundene Apps).
    static let lastRunKey = "exchange.background.last"

    /// The look waits at most this long for the App Group, and afterwards for iCloud to send what it stored – together
    /// well inside the about 30 s iOS gives.
    static let readLimit: TimeInterval = 10
    static let exportLimit: Swift.Duration = .seconds(12)

    /// Asks iOS for the next look: in an hour at the earliest, at 06:30 when that comes first. One request at a time – a
    /// new one replaces the last. iOS decides when it really runs.
    static func schedule(now: Date = Date()) {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = earliestBegin(now: now)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // The simulator and Hintergrundaktualisierung off say no – nothing to do then.
            AppLog.info("Background refresh not scheduled: \(error.localizedDescription)", category: "sync")
        }
    }

    /// min(now + 1 h, the next 06:30).
    static func earliestBegin(now: Date) -> Date {
        let inAnHour: Date = now.addingTimeInterval(3600)
        let today: DayKey = DayKey(date: now)
        let morningToday: Date = today.date(minutes: morningMinutes)
        let nextMorning: Date = morningToday > now ? morningToday : today.adding(days: 1).date(minutes: morningMinutes)
        return min(inAnHour, nextMorning)
    }

    /// One background look (iOS woke Thalia), within about 25 s: a new day moves along, the App Group is read into the
    /// synced inbox, the widget and the reminders follow, what was stored goes to iCloud, the next look is asked for.
    /// No scoring or merging – that stays with real syncs. Nothing in `-Demo` or on the practice page.
    @MainActor
    static func run(model: AppModel) async {
        guard !model.isSandbox, !model.launch.isDemo else { return }
        let started = Date()
        model.followSystemDay()
        await model.exchangeMonitor?.refreshAndWait(timeout: readLimit)
        model.publishWidgetNow()
        model.clearRemindersOfClosedDays()
        _ = await ReminderScheduler.apply(ReminderScheduler.load(), authorize: false,
                                          isClosed: { model.skipsEveningReminder($0) })
        if model.hasSyncedChange(since: started) {
            await BackgroundGrace.waitForExport(after: started, timeout: exportLimit)
        }
        schedule()
        UserDefaults.standard.set(Date(), forKey: lastRunKey)
        let seconds: Int = Int(Date().timeIntervalSince(started).rounded())
        AppLog.info("Background refresh done in \(seconds) s", category: "sync")
    }
}
#endif
