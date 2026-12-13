import Foundation

/// v15 (TASKS-v15 §2): "Tage nachtragen" in "Woche abschließen" – the days of a week that can still be filled in, how
/// each one stands and which one comes next.
public enum CatchUp {
    /// How a day stands for catching up.
    public enum Status: Equatable, Sendable {
        /// Points still without a mark (or a value).
        case open(Int)
        /// Everything due is recorded.
        case complete
        /// A sick or holiday day – nothing is due.
        case excused
        /// The plan has nothing for the day.
        case nothingDue

        /// Only a day with something open or recorded can be opened; an excused or empty one has nothing to fill in.
        public var opens: Bool {
            switch self {
            case .open, .complete: return true
            case .excused, .nothingDue: return false
            }
        }

        /// "6 offen" · "Alles erfasst" · "Zählt nicht" · "Nichts fällig"
        public var label: String {
            switch self {
            case .open(let count): return "\(count) offen"
            case .complete: return "Alles erfasst"
            case .excused: return "Zählt nicht"
            case .nothingDue: return "Nichts fällig"
            }
        }
    }

    /// The week's days from Monday up to today – all seven once the week is over, none before it begins.
    public static func days(of week: WeekKey, today: DayKey) -> [DayKey] {
        week.days.filter { $0 <= today }
    }

    /// A day's status from its overall score (`WeekScore.days`).
    public static func status(_ overall: DayOverall?) -> Status {
        guard let overall else { return .nothingDue }
        if overall.isExcused { return .excused }
        if overall.due == 0 { return .nothingDue }
        return overall.blank > 0 ? .open(overall.blank) : .complete
    }

    /// The days that still have something open.
    public static func openDays(_ days: [DayKey], overall: [DayKey: DayOverall]) -> [DayKey] {
        days.filter { if case .open = status(overall[$0]) { return true } else { return false } }
    }

    /// "Weiter": the next day after `day` with something open, else none (back to the closing).
    public static func next(after day: DayKey, days: [DayKey], overall: [DayKey: DayOverall]) -> DayKey? {
        openDays(days, overall: overall).first { $0 > day }
    }

    /// The section's footer line: "3 Tage mit offenen Punkten" · "1 Tag mit offenen Punkten".
    public static func summary(openDays count: Int) -> String {
        count == 1 ? "1 Tag mit offenen Punkten" : "\(count) Tage mit offenen Punkten"
    }
}
