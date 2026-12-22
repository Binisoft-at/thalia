import Foundation

/// v18 (WP21, widgets v8): what the widgets read beside `TodaySummary` – the week's days Mo–So, today's categories, the
/// day's counters and the last power-hour combinations. In a file of its own next to the snapshot
/// (`today-details-v1.json`), so `today-v3.json` stays exactly as older widgets read it.
/// Every field is optional: `{}` is a valid file, and a file written by another version still reads.
/// Privacy: the App Group is readable by every Binisoft app – category titles and "Wofür" texts only (the same class as
/// the open items' titles in the snapshot), never a value from Apple Health.
public struct TodayDetails: Codable, Equatable, Sendable {
    public static let fileName = "today-details-v1.json"
    /// The version the app writes now.
    public static let currentVersion = 1

    /// One day of the week.
    public struct DayLine: Codable, Equatable, Sendable {
        /// "2026-12-14"
        public var day: String
        /// Share of the day's due items filled in (0…1); nil for days still to come.
        public var fill: Double?
        /// The day's score, once it is closed.
        public var score: Double?
        public var isClosed: Bool?
        /// A sick or holiday day: it doesn't count.
        public var isExcused: Bool?
        /// Required items still blank, for a day up to today that isn't closed.
        public var open: Int?

        public init(day: String, fill: Double? = nil, score: Double? = nil, isClosed: Bool? = nil,
                    isExcused: Bool? = nil, open: Int? = nil) {
            self.day = day
            self.fill = fill
            self.score = score
            self.isClosed = isClosed
            self.isExcused = isExcused
            self.open = open
        }

        public var dayKey: DayKey? { DayKey(day) }
    }

    /// One of today's categories with something due ("2.1 Morgenroutine": 3 of 5 still open).
    public struct CategoryLine: Codable, Equatable, Sendable {
        /// "2.1"
        public var key: String
        public var title: String?
        /// Required items still blank today.
        public var open: Int?
        /// Required items due today.
        public var total: Int?
        /// "2"
        public var goalKey: String?

        public init(key: String, title: String? = nil, open: Int? = nil, total: Int? = nil, goalKey: String? = nil) {
            self.key = key
            self.title = title
            self.open = open
            self.total = total
            self.goalKey = goalKey
        }
    }

    /// A plain daily counter of today (water, pages …): its code, today's amount, unit and a useful step.
    public struct MeasureDetail: Codable, Equatable, Sendable {
        public var code: String
        public var title: String?
        /// Today's amount; nil while nothing is recorded.
        public var amount: Double?
        public var unit: String?
        public var step: Double?

        public init(code: String, title: String? = nil, amount: Double? = nil, unit: String? = nil, step: Double? = nil) {
            self.code = code
            self.title = title
            self.amount = amount
            self.unit = unit
            self.step = step
        }
    }

    /// One of the last power-hour combinations: area · what for · amount.
    public struct WorkComboLine: Codable, Equatable, Sendable {
        /// "3.2"
        public var categoryKey: String
        public var task: String?
        public var powerHours: Double?

        public init(categoryKey: String, task: String? = nil, powerHours: Double? = nil) {
            self.categoryKey = categoryKey
            self.task = task
            self.powerHours = powerHours
        }
    }

    public var version: Int?
    /// The day the categories and counters are about ("2026-12-14").
    public var dayKey: String?
    /// The week's days Monday to Sunday (only when the week has a plan).
    public var days: [DayLine]?
    public var categories: [CategoryLine]?
    public var measures: [MeasureDetail]?
    public var workCombos: [WorkComboLine]?
    /// What was done last, in words (for a later "Widerrufen").
    public var lastAction: String?
    /// Whether next week already has a plan.
    public var nextWeekHasPlan: Bool?
    /// The evening reminder in minutes after midnight (21:45 → 1305); nil when it is off.
    public var reminderMinutes: Int?

    public init() {}
}

// MARK: The day strip

extension TodayDetails {
    /// One day in the widgets' strip Mo–So.
    public struct StripDay: Equatable, Sendable, Identifiable {
        public enum State: Equatable, Sendable {
            /// Closed: a small ring filled by its score.
            case closed
            /// A sick or holiday day: „–“.
            case excused
            /// A past day, not closed, with points still open: still to fill in.
            case missed
            /// A past day, not closed, with nothing open.
            case filled
            /// Today, not closed yet.
            case today
            /// A day still to come.
            case upcoming
            /// The file knows nothing about the day (another week, no plan).
            case unknown
        }

        public var day: DayKey
        public var state: State
        public var isToday: Bool
        /// The ring's share: score / 10 once closed, the fill today, full for a filled day, else 0.
        public var fraction: Double
        public var score: Double?
        public var open: Int

        public init(day: DayKey, state: State, isToday: Bool, fraction: Double, score: Double?, open: Int) {
            self.day = day
            self.state = state
            self.isToday = isToday
            self.fraction = fraction
            self.score = score
            self.open = open
        }

        public var id: Int { day.ordinal }

        /// "Mo"
        public var label: String { day.weekday.short }

        /// What VoiceOver says: "Montag, abgeschlossen, Wertung 7,5" · "Mittwoch, noch 3 offen" · "Freitag, kommt noch".
        public var spoken: String {
            let name: String = day.weekday.name
            switch state {
            case .closed:
                guard let score else { return "\(name), abgeschlossen" }
                return "\(name), abgeschlossen, Wertung \(Format.score(score))"
            case .excused:
                return "\(name), zählt nicht"
            case .missed:
                return "\(name), noch \(open) offen"
            case .filled:
                return "\(name), alles erfasst, nicht abgeschlossen"
            case .today:
                let percent: Int = Int((fraction * 100).rounded())
                return "\(name), heute, \(percent) Prozent erfasst"
            case .upcoming:
                return "\(name), kommt noch"
            case .unknown:
                return isToday ? "\(name), heute" : name
            }
        }
    }

    /// The line of `day`, if the file has one.
    public func line(for day: DayKey) -> DayLine? {
        let key: String = day.string
        return days?.first { $0.day == key }
    }

    /// The file has at least one day of `week` (an older file of last week doesn't count).
    public func hasDays(in week: WeekKey) -> Bool {
        guard let days else { return false }
        return days.contains { $0.dayKey?.week == week }
    }

    /// The seven days of `today`'s week, Monday first.
    public func strip(today: DayKey) -> [StripDay] {
        today.week.days.map { stripDay($0, today: today) }
    }

    /// How `day` stands in the strip on `today`.
    public func stripDay(_ day: DayKey, today: DayKey) -> StripDay {
        let line: DayLine? = line(for: day)
        let state: StripDay.State = TodayDetails.state(of: line, day: day, today: today)
        let score: Double? = line?.score
        let fraction: Double
        switch state {
        case .closed: fraction = TodayDetails.clamped((score ?? 0) / 10)
        case .today: fraction = TodayDetails.clamped(line?.fill ?? 0)
        case .filled: fraction = 1
        default: fraction = 0
        }
        return StripDay(day: day, state: state, isToday: day == today, fraction: fraction, score: score,
                        open: max(0, line?.open ?? 0))
    }

    /// Excused and closed first (also today), then today, days to come, and past days by what is still open.
    static func state(of line: DayLine?, day: DayKey, today: DayKey) -> StripDay.State {
        guard let line else { return .unknown }
        if line.isExcused == true { return .excused }
        if line.isClosed == true { return .closed }
        if day == today { return .today }
        if day > today { return .upcoming }
        return (line.open ?? 0) > 0 ? .missed : .filled
    }

    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1, max(0, value))
    }

    /// Past days of `today`'s week, not closed, with points still open.
    public func catchUpCount(today: DayKey) -> Int {
        strip(today: today).filter { $0.state == .missed }.count
    }

    /// "2 Tage nachtragen" · "1 Tag nachtragen"; nil when nothing is to fill in.
    public func catchUpText(today: DayKey) -> String? {
        let count: Int = catchUpCount(today: today)
        if count == 0 { return nil }
        return count == 1 ? "1 Tag nachtragen" : "\(count) Tage nachtragen"
    }
}

// MARK: Sample

extension TodayDetails {
    /// Made-up days for previews (the app's widget gallery, the system's widget picker): the days before `today` closed
    /// with a score – Wednesday still open –, today 58 % filled in, the rest still to come.
    public static func sample(today: DayKey) -> TodayDetails {
        let scores: [Double] = [7.2, 6.8, 7.9, 8.1, 6.5, 7.4, 7.0]
        var lines: [DayLine] = []
        var index: Int = 0
        for day in today.week.days {
            var line = DayLine(day: day.string, isClosed: false, isExcused: false)
            if day < today {
                if index == 2 {
                    line.fill = 0.7
                    line.open = 3
                } else {
                    line.fill = 1
                    line.score = scores[index]
                    line.isClosed = true
                }
            } else if day == today {
                line.fill = 0.58
                line.open = 5
            }
            lines.append(line)
            index += 1
        }
        var details = TodayDetails()
        details.version = currentVersion
        details.dayKey = today.string
        details.days = lines
        details.nextWeekHasPlan = false
        details.reminderMinutes = 21 * 60 + 45
        return details
    }
}
