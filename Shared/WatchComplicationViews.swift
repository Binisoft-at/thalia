#if os(watchOS)
import SwiftUI
import WidgetKit
import ThaliaCore

// v18 (WP22): the watch complications' views – „Heute“, „Power-Hours“, „Als Nächstes“ and „Woche“ – here in Shared, so
// the watch app can draw them too (the CI gallery, `-DemoScreen complications`). Compiled into the watch app and the
// watch widget extension (project.yml); the iPhone and Mac apps compile an empty file. Everything used here lives in
// ThaliaCore, WidgetBridge (`isExcusedDay`) or GoalPalette. Every view takes its `family` explicitly.

/// The complications' tint and colours.
enum ComplicationStyle {
    static var accent: Color { Color("AccentColor") }

    /// The day's ring: green once everything is filled in – only in full colour; tinted faces take the accent group.
    static func dayTint(complete: Bool, fullColor: Bool) -> Color {
        if complete && fullColor { return GoalPalette.statusGreenText }
        return accent
    }

    /// The power-hours gauge: green once the week's target is met (full colour only).
    static func powerHoursTint(met: Bool, fullColor: Bool) -> Color {
        if met && fullColor { return GoalPalette.statusGreenText }
        return accent
    }
}

/// The snapshot as the complications' words see it – the words themselves live in ThaliaCore (`ComplicationWords`,
/// tested there).
enum ComplicationText {
    static func day(_ summary: TodaySummary) -> ComplicationDay {
        ComplicationDay(isNewDay: summary.isNewDay == true,
                        hasPlan: summary.hasPlan != false,
                        excusedName: summary.isExcusedDay ? summary.excusedName : nil,
                        isClosed: summary.isClosed,
                        dayScore: summary.dayScore,
                        fill: summary.fill,
                        openCount: summary.openCount,
                        weeklyOpenCount: summary.weeklyOpenCount ?? 0,
                        powerHours: summary.powerHours,
                        nextItem: summary.open.first)
    }

    static func progress(_ summary: TodaySummary) -> Double { ComplicationWords.progress(day(summary)) }
    static func isComplete(_ summary: TodaySummary) -> Bool { ComplicationWords.isComplete(day(summary)) }
    static func ringLabel(_ summary: TodaySummary) -> String { ComplicationWords.ringLabel(day(summary)) }
    static func powerHours(_ summary: TodaySummary) -> String { ComplicationWords.powerHours(summary.powerHours) }
    static func title(_ summary: TodaySummary) -> String { ComplicationWords.title(day(summary)) }
    static func line(_ summary: TodaySummary) -> String { ComplicationWords.line(day(summary)) }
    static func nextLine(_ summary: TodaySummary) -> String { ComplicationWords.nextLine(day(summary)) }
    static func inline(_ summary: TodaySummary) -> String { ComplicationWords.inline(day(summary)) }
    static func corner(_ summary: TodaySummary) -> String { ComplicationWords.corner(day(summary)) }
    static func accessibility(_ summary: TodaySummary) -> String { ComplicationWords.accessibility(day(summary)) }

    // MARK: Als Nächstes

    /// The open items shown („Als Nächstes“): none on a day without something open.
    static func nextItems(_ summary: TodaySummary, limit: Int) -> [ComplicationItemRow] {
        let state: ComplicationDay = day(summary)
        guard !state.isNewDay, state.hasPlan, !state.isExcused, !state.isClosed, state.openCount > 0 else { return [] }
        let texts: [String] = Array(summary.open.prefix(max(0, limit)))
        var rows: [ComplicationItemRow] = []
        for (index, text) in texts.enumerated() {
            let split = ComplicationWords.splitItem(text)
            rows.append(ComplicationItemRow(index: index, key: split.key, title: split.title))
        }
        return rows
    }

    static func emptyNext(_ summary: TodaySummary) -> String { ComplicationWords.emptyNext(day(summary)) }
    static func nextInline(_ summary: TodaySummary) -> String { ComplicationWords.nextInline(day(summary)) }

    static func nextAccessibility(_ summary: TodaySummary) -> String {
        let shown: [String] = Array(summary.open.prefix(2))
        return ComplicationWords.nextAccessibility(day(summary), items: shown)
    }

    // MARK: Power-Hours

    static func powerHoursProgress(_ summary: TodaySummary) -> Double {
        ComplicationWords.powerHoursProgress(week: summary.powerHoursWeek, target: summary.powerHoursTarget)
    }

    static func powerHoursMet(_ summary: TodaySummary) -> Bool {
        ComplicationWords.powerHoursMet(week: summary.powerHoursWeek, target: summary.powerHoursTarget)
    }

    static func powerHoursCenter(_ summary: TodaySummary) -> String {
        ComplicationWords.powerHoursCenter(today: summary.powerHours, week: summary.powerHoursWeek, target: summary.powerHoursTarget)
    }

    static func powerHoursShort(_ summary: TodaySummary) -> String {
        ComplicationWords.powerHoursShort(today: summary.powerHours, week: summary.powerHoursWeek, target: summary.powerHoursTarget)
    }

    static func powerHoursLine(_ summary: TodaySummary) -> String {
        ComplicationWords.powerHoursLine(today: summary.powerHours, week: summary.powerHoursWeek, target: summary.powerHoursTarget)
    }

    static func powerHoursInline(_ summary: TodaySummary) -> String {
        ComplicationWords.powerHoursInline(today: summary.powerHours, week: summary.powerHoursWeek, target: summary.powerHoursTarget)
    }

    static func powerHoursAccessibility(_ summary: TodaySummary) -> String {
        ComplicationWords.powerHoursAccessibility(today: summary.powerHours, week: summary.powerHoursWeek,
                                                  target: summary.powerHoursTarget)
    }

    static func hasPowerHoursTarget(_ summary: TodaySummary) -> Bool {
        (summary.powerHoursTarget ?? 0) > 0
    }
}

/// One open item on „Als Nächstes“: its key („2.1“, for the goal colour) and its title.
struct ComplicationItemRow: Identifiable {
    let index: Int
    let key: String?
    let title: String
    var id: Int { index }
}

/// Behind every complication in the Smart Stack (watch faces drop it): a soft accent gradient – in full colour only.
struct ComplicationBackground: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if renderingMode == .fullColor {
            LinearGradient(colors: [ComplicationStyle.accent.opacity(0.5), ComplicationStyle.accent.opacity(0.12)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            Color.clear
        }
    }
}

// MARK: Heute

/// R86 „Heute“: the day's ring, what is open and today's power-hours – circular, rectangular (three lines), corner and
/// inline.
struct ComplicationView: View {
    let summary: TodaySummary
    let family: WidgetFamily

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var tint: Color {
        ComplicationStyle.dayTint(complete: ComplicationText.isComplete(summary), fullColor: renderingMode == .fullColor)
    }

    var body: some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ComplicationText.accessibility(summary))
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryRectangular:
            ComplicationTodayRectangular(summary: summary, tint: tint)
        case .accessoryInline:
            Text(ComplicationText.inline(summary))
        case .accessoryCorner:
            ComplicationRing(summary: summary, tint: tint)
                .widgetLabel {
                    Text(ComplicationText.corner(summary))
                }
        default:
            ComplicationRing(summary: summary, tint: tint)
        }
    }
}

/// The day as a ring: how much is filled in, the score once closed, empty for a new day.
struct ComplicationRing: View {
    let summary: TodaySummary
    let tint: Color

    var body: some View {
        Gauge(value: ComplicationText.progress(summary), in: 0...1) {
            Image(systemName: "checklist")
        } currentValueLabel: {
            Text(ComplicationText.ringLabel(summary))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(tint)
        .widgetAccentable()
    }
}

/// Three lines: „Heute 62 %“ with today's power-hours, „7 offen · Atemübung“ and the day as a bar.
private struct ComplicationTodayRectangular: View {
    let summary: TodaySummary
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(ComplicationText.title(summary))
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .widgetAccentable()
                Spacer(minLength: 2)
                Text(ComplicationText.powerHours(summary))
                    .font(.caption)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Text(ComplicationText.nextLine(summary))
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .privacySensitive()
            Gauge(value: ComplicationText.progress(summary), in: 0...1) {
                EmptyView()
            }
            .gaugeStyle(.accessoryLinearCapacity)
            .tint(tint)
            .widgetAccentable()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Power-Hours

/// „Power-Hours“: the week's power-hours against the weekly target – circular and corner as a gauge, rectangular with the
/// line „14,5 von 28 PH · heute 3,5“, inline „14,5/28 PH · heute 3,5“. Without a target, today's power-hours.
struct PowerHoursComplicationView: View {
    let summary: TodaySummary
    let family: WidgetFamily

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var tint: Color {
        ComplicationStyle.powerHoursTint(met: ComplicationText.powerHoursMet(summary), fullColor: renderingMode == .fullColor)
    }

    var body: some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ComplicationText.powerHoursAccessibility(summary))
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryRectangular:
            ComplicationPowerHoursRectangular(summary: summary, tint: tint)
        case .accessoryInline:
            Label(ComplicationText.powerHoursInline(summary), systemImage: "bolt.fill")
        case .accessoryCorner:
            ComplicationPowerHoursGauge(summary: summary, tint: tint)
                .widgetLabel {
                    Text(ComplicationText.powerHoursShort(summary))
                }
        default:
            ComplicationPowerHoursGauge(summary: summary, tint: tint)
        }
    }
}

/// The week's power-hours as a filling ring with a bolt and the number.
struct ComplicationPowerHoursGauge: View {
    let summary: TodaySummary
    let tint: Color

    var body: some View {
        Gauge(value: ComplicationText.powerHoursProgress(summary), in: 0...1) {
            Image(systemName: "bolt.fill")
        } currentValueLabel: {
            ComplicationPowerHoursCenter(text: ComplicationText.powerHoursCenter(summary))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(tint)
        .widgetAccentable()
    }
}

/// The bolt over the number in the gauge.
private struct ComplicationPowerHoursCenter: View {
    let text: String

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 9, weight: .bold))
            Text(text)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

/// „Power-Hours“, the week against its target with today, and the week as a bar (only with a target).
private struct ComplicationPowerHoursRectangular: View {
    let summary: TodaySummary
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "bolt.fill")
                    .font(.headline)
                    .widgetAccentable()
                Text(ComplicationWords.powerHoursTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .widgetAccentable()
            }
            Text(ComplicationText.powerHoursLine(summary))
                .font(.caption)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if ComplicationText.hasPowerHoursTarget(summary) {
                Gauge(value: ComplicationText.powerHoursProgress(summary), in: 0...1) {
                    EmptyView()
                }
                .gaugeStyle(.accessoryLinearCapacity)
                .tint(tint)
                .widgetAccentable()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Als Nächstes

/// „Als Nächstes“ (rectangular): the head with „7 offen“, then the next two open items with their key in the goal's
/// colour – or the state without one („Alles erfasst“, „Diese Woche noch 2“, „Tag abgeschlossen“ …).
struct NextComplicationView: View {
    let summary: TodaySummary
    let family: WidgetFamily

    var body: some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ComplicationText.nextAccessibility(summary))
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryInline:
            Label(ComplicationText.nextInline(summary), systemImage: "list.bullet")
        default:
            ComplicationNextRectangular(summary: summary)
        }
    }
}

private struct ComplicationNextRectangular: View {
    let summary: TodaySummary

    var body: some View {
        let rows: [ComplicationItemRow] = ComplicationText.nextItems(summary, limit: 2)
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(ComplicationWords.nextTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .widgetAccentable()
                Spacer(minLength: 2)
                if !rows.isEmpty {
                    Text(ComplicationWords.open(summary.openCount))
                        .font(.caption)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            if rows.isEmpty {
                Text(ComplicationText.emptyNext(summary))
                    .font(.caption)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            } else {
                ForEach(rows) { row in
                    ComplicationNextLine(row: row)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// „2.1 Atemübung“: the key in the goal's colour (full colour) or the accent group (tinted faces), then the title.
private struct ComplicationNextLine: View {
    let row: ComplicationItemRow

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        HStack(spacing: 4) {
            if let key = row.key {
                Text(key)
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(keyColor(key))
                    .widgetAccentable()
            }
            Text(row.title)
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .privacySensitive()
        }
    }

    private func keyColor(_ key: String) -> Color {
        if renderingMode == .fullColor { return GoalPalette.ink(goal: key) }
        return Color.primary
    }
}

// MARK: Woche

/// „Woche“: the week's score – circular as a gauge with „KW51“ below, rectangular with the ten goals as small bars.
struct WeekComplicationView: View {
    let summary: TodaySummary
    let family: WidgetFamily

    var body: some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ComplicationWords.weekAccessibility(score: summary.weekScore, weekLabel: summary.weekLabel))
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryRectangular:
            ComplicationWeekRectangular(summary: summary)
        case .accessoryInline:
            Label(ComplicationWords.weekInline(score: summary.weekScore, weekLabel: summary.weekLabel),
                  systemImage: "calendar")
        case .accessoryCorner:
            ComplicationWeekGauge(summary: summary)
                .widgetLabel {
                    Text(ComplicationWords.week(summary.weekScore))
                }
        default:
            ComplicationWeekGauge(summary: summary)
        }
    }
}

/// The week's score on an open ring (0–10), the score in the middle and the week below.
struct ComplicationWeekGauge: View {
    let summary: TodaySummary

    var body: some View {
        Gauge(value: ComplicationWords.weekProgress(summary.weekScore), in: 0...1) {
            Text(summary.weekLabel)
        } currentValueLabel: {
            Text(ComplicationWords.weekScore(summary.weekScore))
        }
        .gaugeStyle(.accessoryCircular)
        .tint(ComplicationStyle.accent)
        .widgetAccentable()
    }
}

/// „Woche 7,1“ with the week's label, and the ten goals' scores as bars in their colours.
private struct ComplicationWeekRectangular: View {
    let summary: TodaySummary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(ComplicationWords.week(summary.weekScore))
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .widgetAccentable()
                Spacer(minLength: 2)
                Text(summary.weekLabel)
                    .font(.caption)
                    .lineLimit(1)
            }
            ComplicationGoalBars(scores: summary.goalScores, height: 22)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Up to ten bars, one per annual goal: its week score as height, a short stub while it has none.
private struct ComplicationGoalBars: View {
    let scores: [Double?]
    let height: CGFloat

    var body: some View {
        let count: Int = min(10, scores.count)
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<count, id: \.self) { index in
                ComplicationGoalBar(goal: index + 1, score: scores[index], height: height)
            }
        }
        .frame(height: height, alignment: .bottom)
    }
}

private struct ComplicationGoalBar: View {
    /// 1…10.
    let goal: Int
    let score: Double?
    let height: CGFloat

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var color: Color {
        if renderingMode == .fullColor { return GoalPalette.color(goal: String(goal)) }
        return Color.primary
    }

    var body: some View {
        let share: CGFloat = CGFloat(ComplicationWords.goalBarShare(score))
        let fillColor: Color = score == nil ? color.opacity(0.35) : color
        RoundedRectangle(cornerRadius: 1.5)
            .fill(fillColor)
            .frame(maxWidth: .infinity)
            .frame(height: max(2, height * share))
            .widgetAccentable()
    }
}
#endif
