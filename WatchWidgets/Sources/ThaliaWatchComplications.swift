import WidgetKit
import SwiftUI
import ThaliaCore

// v18 (WP22): three more complications from the same snapshot, in the same widget extension (no new target): „Power-
// Hours“ (the week against its target), „Als Nächstes“ (the next open items) and „Woche“ (the week's score and the ten
// goals). Each reuses `ComplicationProvider` with its own relevance and opens its page (thalia://watch/…).

/// „Power-Hours“: thalia://watch/power-hours opens the power-hours picker (the week while they come from the apps).
struct PowerHoursComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ThaliaWatchPowerHours", provider: ComplicationProvider(focus: .powerHours)) { entry in
            ComplicationEntryView(entry: entry, focus: .powerHours)
        }
        .configurationDisplayName("Power-Hours")
        .description("Die Power-Hours der Woche gegen das Wochenziel – ein Tipp öffnet die Erfassung.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

/// „Als Nächstes“: thalia://watch/next opens the page with every open item of today.
struct NextComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ThaliaWatchNext", provider: ComplicationProvider(focus: .next)) { entry in
            ComplicationEntryView(entry: entry, focus: .next)
        }
        .configurationDisplayName("Als Nächstes")
        .description("Die nächsten offenen Punkte von heute – ein Tipp öffnet „Als Nächstes“.")
        .supportedFamilies([.accessoryRectangular])
    }
}

/// „Woche“: thalia://watch/week opens the week page.
struct WeekComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ThaliaWatchWeek", provider: ComplicationProvider(focus: .week)) { entry in
            ComplicationEntryView(entry: entry, focus: .week)
        }
        .configurationDisplayName("Woche")
        .description("Die Wertung der Woche und die zehn Ziele – ein Tipp öffnet die Woche.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}
