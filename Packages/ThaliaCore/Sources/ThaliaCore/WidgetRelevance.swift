import Foundation

/// v18 (WP21): how relevant the iPhone widgets are at a time of day, so the Smart Stack brings Thalia forward when it
/// matters – the evening closing while points are open, the start of the day, a little at midday – and hardly once the
/// day is closed. The type is not called `WidgetRelevance`: WidgetKit has a type of that name, and the widget files
/// import both.
public enum SmartStackRelevance {
    /// The evening without a usable reminder time: from 20:00.
    public static let defaultEveningStart: Int = 20 * 60
    /// The evening begins this long before the evening reminder.
    public static let eveningLead: Int = 90
    /// A reminder before 15:00 is no evening reminder (the default evening applies).
    public static let earliestEveningReminder: Int = 15 * 60
    /// Morning 06:00–10:00, midday 10:00–14:00.
    public static let morningStart: Int = 6 * 60
    public static let middayStart: Int = 10 * 60
    public static let middayEnd: Int = 14 * 60

    /// Where the evening begins: 90 minutes before the evening reminder (21:45 → 20:15), else 20:00.
    public static func eveningStart(eveningMinutes: Int?) -> Int {
        guard let minutes = eveningMinutes, minutes >= earliestEveningReminder, minutes < 24 * 60 else {
            return defaultEveningStart
        }
        return minutes - eveningLead
    }

    /// 0…1 for a moment of the day: closed (or nothing to do) 0.05; in the evening 1.0 with points open, 0.8 with
    /// everything filled in but not closed yet; morning 0.6; midday 0.4; otherwise 0.2.
    public static func score(minutesNow: Int, isClosed: Bool, openCount: Int, eveningMinutes: Int?) -> Double {
        if isClosed { return 0.05 }
        if minutesNow >= eveningStart(eveningMinutes: eveningMinutes) {
            return openCount > 0 ? 1.0 : 0.8
        }
        if minutesNow >= morningStart && minutesNow < middayStart { return 0.6 }
        if minutesNow >= middayStart && minutesNow < middayEnd { return 0.4 }
        return 0.2
    }

    /// The minutes of the day where the score can change – the widget's timeline adds an entry at each.
    public static func changeMinutes(eveningMinutes: Int?) -> [Int] {
        let all: Set<Int> = [morningStart, middayStart, middayEnd, eveningStart(eveningMinutes: eveningMinutes)]
        return all.sorted()
    }
}
