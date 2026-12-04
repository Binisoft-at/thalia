import Foundation

/// Audit v12: Apple Health keeps one night or one session from several sources (Watch, iPhone, a sleep app),
/// often overlapping, and a sample can begin before the window it was asked for. Summing them counted the
/// overlap twice – 14 h of sleep for a 7 h night. This merges the intervals and clips them to the window.
public enum TimeIntervals {
    /// Seconds covered by `intervals` inside `window`, overlap counted once. Reversed or empty intervals count 0.
    public static func coveredSeconds(_ intervals: [(start: Date, end: Date)], within window: (start: Date, end: Date)) -> TimeInterval {
        let clipped: [(start: Date, end: Date)] = intervals
            .map { (start: max($0.start, window.start), end: min($0.end, window.end)) }
            .filter { $0.end > $0.start }
            .sorted { $0.start < $1.start }
        var total: TimeInterval = 0
        var current: (start: Date, end: Date)?
        for interval in clipped {
            if let open = current, interval.start <= open.end {
                current = (start: open.start, end: max(open.end, interval.end))
            } else {
                if let open = current { total += open.end.timeIntervalSince(open.start) }
                current = interval
            }
        }
        if let open = current { total += open.end.timeIntervalSince(open.start) }
        return total
    }
}
