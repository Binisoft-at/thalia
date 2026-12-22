import Foundation

/// v18 (WP22): how relevant the watch complications are in the Smart Stack, by time of day – the morning with the day
/// ahead, midday while something is open, the evening while the day is still open (the strongest), a closed, sick or
/// holiday day hardly at all. The widget's timeline has one entry at each of `entryTimes` with these scores
/// (`TimelineEntryRelevance(score:)`).
public enum ComplicationRelevance {
    public static let morningHour = 7
    public static let middayHour = 12
    public static let eveningHour = 20

    public static let morningScore = 0.6
    public static let middayScore = 0.4
    public static let eveningScore = 1.0
    public static let closedScore = 0.05
    public static let baseScore = 0.2
    /// Power-hours: the week's target is met.
    public static let metScore = 0.1

    /// Power-hours: work hours on Monday to Friday (from 8 to 17).
    public static let workStartHour = 8
    public static let workEndHour = 17
    /// „Woche“: Sunday from 17:00, when the week is reviewed.
    public static let weekReviewHour = 17

    /// The day's entries: 07:00, 12:00 and 20:00.
    public static let entryHours: [Int] = [morningHour, middayHour, eveningHour]
    /// „Power-Hours“: 08:00 and 17:00, where its work hours begin and end.
    public static let powerHoursEntryHours: [Int] = [workStartHour, workEndHour]
    /// „Woche“: 17:00, where Sunday's review begins (`week(hour:weekday:)`).
    public static let weekEntryHours: [Int] = [weekReviewHour]

    /// „Heute“ and „Als Nächstes“ at `hour` (0…23): closed, sick, holiday or no plan 0.05; from 20:00 with something
    /// open 1.0; from 12:00 with something open 0.4; from 07:00 with the day ahead 0.6; otherwise 0.2. A new day counts as
    /// open (nothing is written yet).
    public static func today(hour: Int, isNewDay: Bool, hasPlan: Bool, isClosed: Bool, isExcused: Bool,
                             openCount: Int) -> Double {
        if isClosed || isExcused || !hasPlan { return closedScore }
        let hasOpen: Bool = isNewDay || openCount > 0
        guard hasOpen else { return baseScore }
        if hour >= eveningHour { return eveningScore }
        if hour >= middayHour { return middayScore }
        if hour >= morningHour { return morningScore }
        return baseScore
    }

    /// The same from the complications' day.
    public static func today(hour: Int, day: ComplicationDay) -> Double {
        today(hour: hour, isNewDay: day.isNewDay, hasPlan: day.hasPlan, isClosed: day.isClosed, isExcused: day.isExcused,
              openCount: day.openCount)
    }

    /// „Power-Hours“: Monday to Friday from 8 to 17 while below the week's target 0.6, the target met 0.1, otherwise
    /// (evenings, the weekend, no target) 0.2. `weekday` is the calendar's: 1 Sunday, 2 Monday … 7 Saturday.
    public static func powerHours(hour: Int, weekday: Int, week: Double, target: Double?) -> Double {
        guard let target, target > 0 else { return baseScore }
        if week >= target { return metScore }
        let isWorkday: Bool = weekday >= 2 && weekday <= 6
        if isWorkday && hour >= workStartHour && hour < workEndHour { return morningScore }
        return baseScore
    }

    /// „Woche“: Sunday from 17:00 0.6 (the week's review), otherwise 0.1. `weekday` as in `powerHours`.
    public static func week(hour: Int, weekday: Int) -> Double {
        if weekday == 1 && hour >= weekReviewHour { return morningScore }
        return metScore
    }

    /// The entries still ahead of `date` on its day – 07:00, 12:00, 20:00 – and the next midnight (24:00), sorted.
    public static func entryTimes(from date: Date, calendar: Calendar) -> [Date] {
        entryTimes(from: date, calendar: calendar, hours: entryHours)
    }

    /// The same for other hours (power-hours: 08:00 and 17:00).
    public static func entryTimes(from date: Date, calendar: Calendar, hours: [Int]) -> [Date] {
        let start: Date = calendar.startOfDay(for: date)
        var times: [Date] = []
        for hour in Set(hours).sorted() where hour > 0 && hour < 24 {
            guard let time = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start) else { continue }
            if time > date { times.append(time) }
        }
        if let midnight = calendar.date(byAdding: .day, value: 1, to: start), midnight > date {
            times.append(midnight)
        }
        return times.sorted()
    }
}
