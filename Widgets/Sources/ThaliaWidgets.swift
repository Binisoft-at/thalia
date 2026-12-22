import WidgetKit
import SwiftUI
import AppIntents
import ThaliaCore

/// Widgets read the small snapshot the app writes to the shared App Group (WidgetBridge).
@main
struct ThaliaWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        WeekWidget()
        // v18 (WP31): „Bereich“ – one category of today as a checklist (Widgets/Sources/CategoryWidget.swift).
        CategoryWidget()
        CaptureControl()
        PowerHoursControl()
        ExpenseControl()
        CloseDayControl()
    }
}

/// v18 (WP21): with the details file (the week's days) and the Smart Stack relevance of the moment.
/// v18 (WP28): and the widget's last action while „Rückgängig“ is offered (nil once its 10 minutes are over).
struct SummaryEntry: TimelineEntry {
    let date: Date
    let summary: TodaySummary
    let details: TodayDetails?
    let relevance: TimelineEntryRelevance?
    var lastAction: WidgetLastAction? = nil
}

struct SummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> SummaryEntry {
        let now = Date()
        return SummaryEntry(date: now, summary: .placeholder, details: TodayDetails.sample(today: DayKey(date: now)), relevance: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (SummaryEntry) -> Void) {
        let now = Date()
        if context.isPreview {
            completion(SummaryEntry(date: now, summary: .placeholder, details: TodayDetails.sample(today: DayKey(date: now)), relevance: nil))
            return
        }
        let summary: TodaySummary = SummaryTimeline.stored().resolved(for: DayKey(date: now))
        completion(SummaryEntry(date: now, summary: summary, details: WidgetBridge.readDetails(), relevance: nil,
                                lastAction: SummaryTimeline.shown(WidgetBridge.readLastAction(), at: now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SummaryEntry>) -> Void) {
        let plan = SummaryTimeline.plan(now: Date())
        completion(Timeline(entries: plan.entries, policy: .after(plan.refresh)))
    }
}

/// R4: one entry for now and one for midnight. The app writes tomorrow's snapshot ahead; without it the
/// widget turns into a neutral "Neuer Tag" by itself – a stale day never shows as "Heute" or
/// "Abgeschlossen".
/// v18 (WP21): plus an entry wherever the Smart Stack relevance changes (06:00, 10:00, 14:00 and the evening – 90 minutes
/// before the evening reminder, else 20:00), each with its score (`SmartStackRelevance`).
/// v18 (WP28): after ✓ or „+“ in the widget, the entries carry „Rückgängig“ for 10 minutes; one more entry at its end
/// draws the widget without the line.
enum SummaryTimeline {
    static func stored() -> TodaySummary {
        WidgetBridge.read() ?? .placeholder
    }

    static func plan(now: Date) -> (entries: [SummaryEntry], refresh: Date) {
        let summary = stored()
        let details: TodayDetails? = WidgetBridge.readDetails()
        let evening: Int? = details?.reminderMinutes
        let today = DayKey(date: now)
        let tomorrow = today.adding(days: 1)
        let midnight = tomorrow.startDate()
        let current: TodaySummary = summary.resolved(for: today)
        let last: WidgetLastAction? = WidgetBridge.readLastAction()
        var entries: [SummaryEntry] = [entry(date: now, summary: current, details: details, evening: evening, last: last)]
        for minutes in SmartStackRelevance.changeMinutes(eveningMinutes: evening) {
            let date: Date = today.date(minutes: Double(minutes))
            guard date > now, date < midnight else { continue }
            entries.append(entry(date: date, summary: current, details: details, evening: evening, last: last))
        }
        // v18 (WP28): „Rückgängig“ goes 10 minutes after the widget action.
        if let last {
            let end: Date = last.expiresAt
            if end > now, end < midnight {
                entries.append(entry(date: end, summary: current, details: details, evening: evening, last: last))
            }
        }
        let next: TodaySummary = summary.resolved(for: tomorrow)
        entries.append(entry(date: midnight, summary: next, details: details, evening: evening, last: last))
        entries.sort { $0.date < $1.date }
        return (entries, midnight.addingTimeInterval(60))
    }

    /// One entry with its relevance: a closed, sick or holiday day or a week without a plan stays back.
    /// v18 (WP28): with the last widget action while it is younger than 10 minutes at `date`.
    static func entry(date: Date, summary: TodaySummary, details: TodayDetails?, evening: Int?,
                      last: WidgetLastAction? = nil) -> SummaryEntry {
        let minutes: Int = Int(DayKey.minutes(of: date))
        let quiet: Bool = summary.isClosed || summary.isExcusedDay || summary.hasPlan == false
        let score: Double = SmartStackRelevance.score(minutesNow: minutes, isClosed: quiet, openCount: summary.openCount,
                                                      eveningMinutes: evening)
        return SummaryEntry(date: date, summary: summary, details: details, relevance: TimelineEntryRelevance(score: Float(score)),
                            lastAction: shown(last, at: date))
    }

    /// v18 (WP28): `last` while „Rückgängig“ is still offered at `date`, else nil.
    static func shown(_ last: WidgetLastAction?, at date: Date) -> WidgetLastAction? {
        guard let last, last.isShown(at: date) else { return nil }
        return last
    }
}

// The views of both widgets live in Shared/WidgetViews.swift (v18), so the app's gallery shows them too.

// MARK: Today

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ThaliaToday", provider: SummaryProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBackground() }
                .widgetURL(URL(string: "thalia://glance"))
        }
        .configurationDisplayName("Heute")
        // v18: the small size ticks the next open item (✓). v18 (WP28): „+“ on a counter, „Rückgängig“ after a tap.
        .description("Was heute läuft: der nächste Punkt zum Abhaken, wie viel erfasst ist, Power-Hours, Ausgaben – groß auch die Wochenziele und „+“ für Zähler.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// Reads the family WidgetKit sets and hands it to the shared view.
struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SummaryEntry

    var body: some View {
        // v18 (WP28): the details for the „+“ on a counter chip, the last action for „Rückgängig“.
        TodayWidgetContent(summary: entry.summary, family: family, date: entry.date, details: entry.details,
                           lastAction: entry.lastAction)
    }
}

// MARK: Week

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ThaliaWeek", provider: SummaryProvider()) { entry in
            WeekWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBackground() }
                .widgetURL(URL(string: "thalia://week"))
        }
        .configurationDisplayName("Woche")
        // v11 P6.3: no fixed number of goals or share per goal – a goal can be excused or new.
        // v18: the head carries the week's power-hours, the bars the goal colours.
        // v18 (WP21): the days Mo–So in the head; on the Lock Screen „Woche 6,8“ with the seven days, and the week's ring.
        .description("Die Woche auf einen Blick: Tage, Wertung, Ziele und Power-Hours.")
        .supportedFamilies([.systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular])
    }
}

/// Reads the family WidgetKit sets and hands it to the shared view.
struct WeekWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SummaryEntry

    var body: some View {
        WeekWidgetContent(summary: entry.summary, family: family, date: entry.date, details: entry.details)
    }
}

// MARK: Control Center (U11, F3)

/// "Thalia erfassen": opens the app at "Erfassen" (power-hours, spending, measurement, note …).
struct CaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "at.binisoft.thalia.capture") {
            ControlWidgetButton(action: OpenCaptureIntent()) {
                Label("Thalia erfassen", systemImage: "plus.circle.fill")
            }
        }
        .displayName("Thalia erfassen")
        .description("Öffnet Thalia im Fenster „Erfassen“.")
    }
}

/// "Ausgabe erfassen": opens the app at the spending sheet, amount field ready.
struct ExpenseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "at.binisoft.thalia.expense") {
            ControlWidgetButton(action: OpenExpenseIntent()) {
                Label("Ausgabe", systemImage: "eurosign.circle.fill")
            }
        }
        .displayName("Ausgabe erfassen")
        .description("Öffnet Thalia bei den Ausgaben.")
    }
}

/// "Power-Hours erfassen" in Control Center, on the Lock Screen or the Action button: opens Thalia
/// at the power-hour sheet.
struct PowerHoursControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "at.binisoft.thalia.power-hours") {
            ControlWidgetButton(action: OpenPowerHoursIntent()) {
                Label("Power-Hours", systemImage: "bolt.fill")
            }
        }
        .displayName("Power-Hours erfassen")
        .description("Öffnet Thalia direkt beim Erfassen von Power-Hours.")
    }
}

/// v18 (WP21): „Tag abschließen“ in Control Center, on the Lock Screen or the Action button – opens the evening review.
/// Once today is closed it says so with a seal (the app reloads it with every snapshot that changed).
struct CloseDayControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetBridge.closeDayControlKind, provider: CloseDayValueProvider()) { isClosed in
            ControlWidgetButton(action: OpenCloseDayIntent()) {
                Label(CloseDayControl.title(isClosed: isClosed), systemImage: CloseDayControl.symbol(isClosed: isClosed))
            }
        }
        .displayName("Tag abschließen")
        .description("Öffnet den Tagesabschluss in Thalia.")
    }

    static func title(isClosed: Bool) -> String {
        isClosed ? "Tag abgeschlossen" : "Tag abschließen"
    }

    static func symbol(isClosed: Bool) -> String {
        isClosed ? "checkmark.seal.fill" : "moon"
    }
}

/// Whether today is closed – from the snapshot in the App Group (a stale day counts as open, like the widgets).
struct CloseDayValueProvider: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
        guard let summary = WidgetBridge.read() else { return false }
        return summary.resolved(for: DayKey(date: Date())).isClosed
    }
}
