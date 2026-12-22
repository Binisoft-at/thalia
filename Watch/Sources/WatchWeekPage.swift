import SwiftUI
import BinisoftKit
import ThaliaCore

/// v18 "Woche": the vertical page after "Als Nächstes" – the week's ring, Mo–So as small rings (today outlined), the
/// week's power-hours against their target ("14,5 von 28 PH", only with a target) and up to six weekly targets, each
/// with a bar in the colour of its pace. Read only.
struct WatchWeekPage: View {
    let context: WeekContext

    /// At most this many weekly targets – the page stays a glance.
    static let maxTargets = 6

    var body: some View {
        let targets: [WeeklyTarget] = Array(context.weeklyTargets.prefix(WatchWeekPage.maxTargets))
        let work: String? = WatchWeekPage.workText(context)
        let workShare: Double = WatchWeekPage.workProgress(context)
        List {
            Section {
                WatchWeekHeader(context: context)
                    .listRowBackground(Color.clear)
                WatchWeekStrip(context: context)
                    .listRowBackground(Color.clear)
            }
            if let work {
                Section {
                    WatchWeekWorkRow(text: work, progress: workShare)
                } header: {
                    Text("Power-Hours")
                }
            }
            if !targets.isEmpty {
                Section {
                    ForEach(targets) { target in
                        WatchWeekTargetRow(target: target)
                    }
                } header: {
                    Text("Wochenziele")
                }
            }
        }
        .navigationTitle(context.week.label)
    }

    // MARK: Rules

    /// "14,5 von 28 PH" – only when the week has a power-hours target.
    static func workText(_ context: WeekContext) -> String? {
        guard let target = context.workTarget, target > 0 else { return nil }
        let done: Double = context.workTotals().powerHours
        return "\(Format.number(done, decimals: 2)) von \(Format.number(target, decimals: 2)) PH"
    }

    /// The week's power-hours against the target (0…1); 0 without a target.
    static func workProgress(_ context: WeekContext) -> Double {
        guard let target = context.workTarget, target > 0 else { return 0 }
        return min(1, context.workTotals().powerHours / target)
    }

    /// The days that count for the week's fill so far: up to today, not sick or on holiday, something due.
    static func countedDays(_ context: WeekContext) -> [DayKey] {
        context.week.days.filter { day in
            day <= context.today && !context.isExcused(day) && (context.score.days[day]?.due ?? 0) > 0
        }
    }

    /// The week's score once there is one, else the average fill of the days so far.
    static func ringProgress(_ context: WeekContext) -> Double {
        guard context.hasPlan else { return 0 }
        if let overall = context.score.overall { return overall / 10 }
        let days: [DayKey] = countedDays(context)
        guard !days.isEmpty else { return 0 }
        let total: Double = days.reduce(0) { $0 + (context.score.days[$1]?.coverage ?? 0) }
        return total / Double(days.count)
    }

    /// "7,25" (the week's score) or "62" (the fill in %); "–" without a plan.
    static func ringLabel(_ context: WeekContext) -> String {
        guard context.hasPlan else { return "–" }
        if let overall = context.score.overall { return Format.score(overall) }
        guard !countedDays(context).isEmpty else { return "–" }
        return "\(Int((ringProgress(context) * 100).rounded()))"
    }

    /// "Woche" under the score, "%" under the fill.
    static func ringCaption(_ context: WeekContext) -> String? {
        guard context.hasPlan else { return nil }
        if context.score.overall != nil { return "Woche" }
        return countedDays(context).isEmpty ? nil : "%"
    }

    /// A day's small ring: the score once closed, the fill on an open day up to today, an empty track for the days to
    /// come; nil on a sick or holiday day ("–").
    static func dayProgress(_ context: WeekContext, day: DayKey) -> Double? {
        if context.isExcused(day) { return nil }
        guard context.hasPlan, day <= context.today else { return 0 }
        let overall: DayOverall? = context.score.days[day]
        if context.isClosed(day) { return (overall?.score ?? 0) / 10 }
        guard (overall?.due ?? 0) > 0 else { return 0 }
        return overall?.coverage ?? 0
    }

    /// The colour of a weekly target's pace: reached green, behind or open orange, missed red; nil otherwise.
    static func paceColor(_ status: PaceStatus) -> Color? {
        switch status {
        case .reached, .withinLimit: return Color.green
        case .behind, .open: return Color.orange
        case .missed, .overLimit: return Color.red
        case .onPlan: return nil
        }
    }

    /// "6/8 PH", "3/5 Stk." – the value and the scaled target as screens show them (P1.7).
    static func targetText(_ target: WeeklyTarget) -> String {
        let value: String = Format.amount(target.value, unit: target.unit)
        let goal: String = Format.amount(target: target.target, unit: target.unit)
        let text: String = "\(value)/\(goal) \(target.unit)"
        return text.trimmingCharacters(in: .whitespaces)
    }
}

/// The week's ring – its score, or the fill of the days so far.
private struct WatchWeekHeader: View {
    let context: WeekContext

    static let ringSize: CGFloat = 64

    var body: some View {
        let progress: Double = WatchWeekPage.ringProgress(context)
        let label: String = WatchWeekPage.ringLabel(context)
        let caption: String? = WatchWeekPage.ringCaption(context)
        let spoken: String = caption == "%" ? "\(label) Prozent erfasst" : "Wertung \(label)"
        WatchRing(progress: progress, label: label, lineWidth: 7, tint: Brand.accent, caption: caption)
            .frame(width: WatchWeekHeader.ringSize, height: WatchWeekHeader.ringSize)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(context.week.label), \(spoken)")
    }
}

/// Mo–So as small rings, today outlined.
private struct WatchWeekStrip: View {
    let context: WeekContext

    var body: some View {
        HStack(spacing: 1) {
            ForEach(context.week.days, id: \.self) { day in
                WatchWeekDay(context: context, day: day)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

/// One day: "Mo" over its ring ("–" on a sick or holiday day); VoiceOver says how the day stands.
private struct WatchWeekDay: View {
    let context: WeekContext
    let day: DayKey

    /// Small enough for seven in a row on a 40-mm face (with the outline 18 pt each).
    static let ringSize: CGFloat = 14
    static let markSize: CGFloat = 18

    var body: some View {
        let isToday: Bool = day == context.today
        let progress: Double? = WatchWeekPage.dayProgress(context, day: day)
        VStack(spacing: 3) {
            Text(day.weekday.short)
                .font(.caption2.weight(isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Color.primary : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            WatchWeekDayMark(progress: progress, isToday: isToday)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(context.dayStatusAccessibility(day))
        .accessibilityAddTraits(isToday ? .isSelected : [])
    }
}

/// The day's small ring with a white outline for today, or "–".
private struct WatchWeekDayMark: View {
    let progress: Double?
    let isToday: Bool

    var body: some View {
        ZStack {
            if let progress {
                WatchMiniRing(progress: progress, tint: Brand.accent, size: WatchWeekDay.ringSize, lineWidth: 2.5)
            } else {
                Text("–")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if isToday {
                Circle()
                    .stroke(Color.white, lineWidth: 1.5)
                    .frame(width: WatchWeekDay.markSize, height: WatchWeekDay.markSize)
            }
        }
        .frame(width: WatchWeekDay.markSize, height: WatchWeekDay.markSize)
    }
}

/// "14,5 von 28 PH" with a bar.
private struct WatchWeekWorkRow: View {
    let text: String
    let progress: Double

    var body: some View {
        let tint: Color = progress >= 1 ? Color.green : Brand.accent
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            WatchCapsuleBar(progress: progress, tint: tint)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power-Hours: \(text)")
    }
}

/// A weekly target: its title, "6/8 PH" and a bar, coloured by its pace.
private struct WatchWeekTargetRow: View {
    let target: WeeklyTarget

    var body: some View {
        let status: PaceStatus = PaceStatus.of(target: target.target, value: target.value, pace: target.pace)
        let paceTint: Color? = WatchWeekPage.paceColor(status)
        let textTint: Color = paceTint ?? Color.secondary
        let barTint: Color = paceTint ?? Brand.accent
        let scale: Double = target.target.scaleMax
        let share: Double = scale > 0 ? target.value / scale : 0
        let amount: String = WatchWeekPage.targetText(target)
        let title: String = target.item?.title ?? target.measure.title
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(title)
                    .font(.footnote)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Text(amount)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(textTint)
                    .lineLimit(1)
            }
            WatchCapsuleBar(progress: share, tint: barTint)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(amount), \(status.label)")
    }
}

/// A thin bar: the track in the tint at 20 %, the filled part in the tint.
private struct WatchCapsuleBar: View {
    let progress: Double
    var tint: Color = Color.accentColor
    var height: CGFloat = 5

    var body: some View {
        let value: Double = min(1, max(0, progress.isFinite ? progress : 0))
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(tint.opacity(0.2))
                if value > 0 {
                    Capsule()
                        .fill(tint)
                        .frame(width: max(height, proxy.size.width * CGFloat(value)))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
