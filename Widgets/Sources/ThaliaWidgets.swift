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
        CaptureControl()
        PowerHoursControl()
        ExpenseControl()
    }
}

struct SummaryEntry: TimelineEntry {
    let date: Date
    let summary: TodaySummary
}

struct SummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> SummaryEntry {
        SummaryEntry(date: Date(), summary: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (SummaryEntry) -> Void) {
        let now = Date()
        let summary: TodaySummary = context.isPreview ? .placeholder : SummaryTimeline.stored().resolved(for: DayKey(date: now))
        completion(SummaryEntry(date: now, summary: summary))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SummaryEntry>) -> Void) {
        let plan = SummaryTimeline.plan(now: Date())
        completion(Timeline(entries: plan.entries, policy: .after(plan.refresh)))
    }
}

/// R4: one entry for now and one for midnight. The app writes tomorrow's snapshot ahead; without it the
/// widget turns into a neutral "Neuer Tag" by itself – a stale day never shows as "Heute" or
/// "Abgeschlossen".
enum SummaryTimeline {
    static func stored() -> TodaySummary {
        WidgetBridge.read() ?? .placeholder
    }

    static func plan(now: Date) -> (entries: [SummaryEntry], refresh: Date) {
        let summary = stored()
        let today = DayKey(date: now)
        let tomorrow = today.adding(days: 1)
        let midnight = tomorrow.startDate()
        let entries = [
            SummaryEntry(date: now, summary: summary.resolved(for: today)),
            SummaryEntry(date: midnight, summary: summary.resolved(for: tomorrow)),
        ]
        return (entries, midnight.addingTimeInterval(60))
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
        // v18: the small size ticks the next open item (✓).
        .description("Was heute läuft: der nächste Punkt zum Abhaken, wie viel erfasst ist, Power-Hours, Ausgaben – groß auch die Wochenziele.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// Reads the family WidgetKit sets and hands it to the shared view.
struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SummaryEntry

    var body: some View {
        TodayWidgetContent(summary: entry.summary, family: family, date: entry.date)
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
        .description("Die Woche auf einen Blick: Punkte, Ziele und Power-Hours.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

/// Reads the family WidgetKit sets and hands it to the shared view.
struct WeekWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SummaryEntry

    var body: some View {
        WeekWidgetContent(summary: entry.summary, family: family, date: entry.date)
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
