import WidgetKit
import SwiftUI
import ThaliaCore

/// R86: Thalia on the watch face and in the Smart Stack – ring, what is open and today's power-hours.
/// It shows the snapshot the watch app wrote last (own changes, iCloud imports, opening the app) and
/// turns into "Neuer Tag" at midnight by itself. v18 (WP22): also „Power-Hours“, „Als Nächstes“ and „Woche“
/// (ThaliaWatchComplications.swift); each tap opens its page in the watch app (thalia://watch/…). The views live in
/// Shared/WatchComplicationViews.swift, so the watch app can draw them too.
@main
struct ThaliaWatchWidgets: WidgetBundle {
    var body: some Widget {
        TodayComplication()
        NextComplication()
        PowerHoursComplication()
        WeekComplication()
    }
}

struct ComplicationEntry: TimelineEntry {
    let date: Date
    let summary: TodaySummary
    let relevance: TimelineEntryRelevance?
}

/// v18 (WP22): which complication a timeline is for – its relevance in the Smart Stack and the link a tap opens.
enum ComplicationFocus {
    case today
    case next
    case powerHours
    case week

    var link: ComplicationLink {
        switch self {
        case .today: return .today
        case .next: return .next
        case .powerHours: return .powerHours
        case .week: return .week
        }
    }

    /// The day's entries (07:00, 12:00, 20:00); power-hours where their work hours begin and end; the week at 17:00,
    /// where Sunday's review begins.
    var entryHours: [Int] {
        switch self {
        case .powerHours: return ComplicationRelevance.powerHoursEntryHours
        case .week: return ComplicationRelevance.weekEntryHours
        case .today, .next: return ComplicationRelevance.entryHours
        }
    }
}

struct ComplicationProvider: TimelineProvider {
    var focus: ComplicationFocus = .today

    func placeholder(in context: Context) -> ComplicationEntry {
        ComplicationEntry(date: Date(), summary: .placeholder, relevance: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (ComplicationEntry) -> Void) {
        let now = Date()
        let summary: TodaySummary = context.isPreview ? .placeholder : ComplicationTimeline.stored().resolved(for: DayKey(date: now))
        completion(ComplicationEntry(date: now, summary: summary, relevance: nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ComplicationEntry>) -> Void) {
        let plan = ComplicationTimeline.plan(now: Date(), focus: focus)
        completion(Timeline(entries: plan.entries, policy: .after(plan.refresh)))
    }
}

/// The iPhone widget's timeline (R4) – now, then "Neuer Tag" at midnight – plus, v18 (WP22), entries at 07:00, 12:00 and
/// 20:00 (power-hours: 08:00 and 17:00; the week: 17:00), each with its Smart Stack relevance from ThaliaCore
/// (`ComplicationRelevance`): the morning, midday while something is open, the evening while the day is open the most.
enum ComplicationTimeline {
    static func stored() -> TodaySummary {
        WidgetBridge.read() ?? .placeholder
    }

    static func plan(now: Date, focus: ComplicationFocus = .today,
                     calendar: Calendar = .current) -> (entries: [ComplicationEntry], refresh: Date) {
        let summary = stored()
        let today = DayKey(date: now)
        let tomorrow = today.adding(days: 1)
        let midnight = tomorrow.startDate()
        let current = summary.resolved(for: today)
        let next = summary.resolved(for: tomorrow)
        var dates: [Date] = [now]
        let ahead: [Date] = ComplicationRelevance.entryTimes(from: now, calendar: calendar, hours: focus.entryHours)
        for date in ahead where date < midnight {
            dates.append(date)
        }
        if midnight > now {
            dates.append(midnight)
        }
        var entries: [ComplicationEntry] = []
        for date in dates {
            let shown: TodaySummary = date >= midnight ? next : current
            let score: Double = relevance(shown, focus: focus, at: date, calendar: calendar)
            entries.append(ComplicationEntry(date: date, summary: shown, relevance: TimelineEntryRelevance(score: Float(score))))
        }
        return (entries, midnight.addingTimeInterval(60))
    }

    /// The Smart Stack score of `summary` at `date` for this complication.
    static func relevance(_ summary: TodaySummary, focus: ComplicationFocus, at date: Date, calendar: Calendar) -> Double {
        let hour: Int = calendar.component(.hour, from: date)
        switch focus {
        case .today, .next:
            return ComplicationRelevance.today(hour: hour, day: ComplicationText.day(summary))
        case .powerHours:
            let weekday: Int = calendar.component(.weekday, from: date)
            return ComplicationRelevance.powerHours(hour: hour, weekday: weekday, week: summary.powerHoursWeek,
                                                    target: summary.powerHoursTarget)
        case .week:
            let weekday: Int = calendar.component(.weekday, from: date)
            return ComplicationRelevance.week(hour: hour, weekday: weekday)
        }
    }
}

/// One entry of any complication: its view for the face's family, the Smart Stack background (full colour only) and
/// the link a tap opens.
struct ComplicationEntryView: View {
    let entry: ComplicationEntry
    let focus: ComplicationFocus

    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .containerBackground(for: .widget) {
                ComplicationBackground()
            }
            .widgetURL(focus.link.url)
    }

    @ViewBuilder
    private var content: some View {
        switch focus {
        case .today:
            ComplicationView(summary: entry.summary, family: family)
        case .next:
            NextComplicationView(summary: entry.summary, family: family)
        case .powerHours:
            PowerHoursComplicationView(summary: entry.summary, family: family)
        case .week:
            WeekComplicationView(summary: entry.summary, family: family)
        }
    }
}

struct TodayComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ThaliaWatchToday", provider: ComplicationProvider(focus: .today)) { entry in
            ComplicationEntryView(entry: entry, focus: .today)
        }
        .configurationDisplayName("Heute")
        .description("Ring, Offenes und Power-Hours von heute – ein Tipp öffnet Thalia.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
