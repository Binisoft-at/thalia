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
        /// v18 (WP31): the category's items of the day for the „Bereich“ widget – at most `itemLimit`, in plan order, open
        /// ones kept first (`cappedItems`). nil in a file of an older app version: the widget then shows the counts only.
        public var items: [ItemLine]?

        public init(key: String, title: String? = nil, open: Int? = nil, total: Int? = nil, goalKey: String? = nil,
                    items: [ItemLine]? = nil) {
            self.key = key
            self.title = title
            self.open = open
            self.total = total
            self.goalKey = goalKey
            self.items = items
        }
    }

    /// v18 (WP31): one item of a category on the day ("Atemübung", still open) – titles only, like the snapshot's rows.
    public struct ItemLine: Codable, Equatable, Sendable, Identifiable {
        /// The item's key as ✓ in the widget takes it (`MarkDoneFromWidgetIntent`): "2026-W47|2.1-03".
        public var id: String
        public var title: String
        /// No mark yet on the day.
        public var isOpen: Bool
        /// A „Nebensache“: it counts only once it is filled in (nil: a required item).
        public var isSecondary: Bool?

        public init(id: String, title: String, isOpen: Bool, isSecondary: Bool? = nil) {
            self.id = id
            self.title = title
            self.isOpen = isOpen
            self.isSecondary = isSecondary
        }

        /// A required item (not a „Nebensache“).
        public var isRequired: Bool { isSecondary != true }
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

// MARK: The „Bereich“ widget (v18, WP31)

extension TodayDetails.CategoryLine {
    /// At most this many items per category in the file (the medium widget shows five).
    public static let itemLimit: Int = 8

    /// At most `limit` items, in plan order – the open required items are kept first, then the open „Nebensachen“, and
    /// done ones fill what is left.
    public static func cappedItems(_ items: [TodayDetails.ItemLine], limit: Int = itemLimit) -> [TodayDetails.ItemLine] {
        guard limit > 0 else { return [] }
        guard items.count > limit else { return items }
        var kept: Set<Int> = []
        for (index, item) in items.enumerated() where item.isOpen && item.isRequired && kept.count < limit {
            kept.insert(index)
        }
        for (index, item) in items.enumerated() where item.isOpen && !item.isRequired && kept.count < limit {
            kept.insert(index)
        }
        for (index, item) in items.enumerated() where !item.isOpen && kept.count < limit {
            kept.insert(index)
        }
        var result: [TodayDetails.ItemLine] = []
        for (index, item) in items.enumerated() where kept.contains(index) {
            result.append(item)
        }
        return result
    }

    /// "2.1 Morgenroutine" – the key alone without a title.
    public var label: String {
        let shown: String = (title ?? "").trimmingCharacters(in: .whitespaces)
        return shown.isEmpty ? key : "\(key) \(shown)"
    }

    /// The items still to tick: the required ones first, then the „Nebensachen“, each in plan order.
    public var openItems: [TodayDetails.ItemLine] {
        let all: [TodayDetails.ItemLine] = items ?? []
        let required: [TodayDetails.ItemLine] = all.filter { $0.isOpen && $0.isRequired }
        let secondary: [TodayDetails.ItemLine] = all.filter { $0.isOpen && !$0.isRequired }
        return required + secondary
    }

    /// Required items filled in today.
    public var doneCount: Int {
        max(0, (total ?? 0) - max(0, open ?? 0))
    }
}

extension TodayDetails {
    /// v18 (WP31): what the „Bereich“ widget shows – one category of the day as a checklist.
    public struct CategoryCard: Equatable, Sendable {
        public enum State: Equatable, Sendable {
            /// Required items to tick.
            case open
            /// Every required item is done: „Alles erledigt“, the ring full (an open „Nebensache“ doesn't keep it open).
            case allDone
            /// The day is closed.
            case closed
            /// A sick or holiday day.
            case excused
            /// The category has nothing due today.
            case notDue
            /// The week has no plan.
            case noPlan
            /// The file is about another day (the app hasn't written today yet).
            case newDay
        }

        /// "2.1" – empty without a category.
        public var key: String
        public var title: String
        /// "2" – empty without a category.
        public var goalKey: String
        /// The day a ✓ goes to ("2026-12-14").
        public var dayKey: String
        public var state: State
        /// Required items filled in today.
        public var done: Int
        /// Required items due today.
        public var total: Int
        /// The items to tick, required ones first (empty unless `state` is `.open`).
        public var items: [TodayDetails.ItemLine]
        /// Required items still open – also the ones the file doesn't list. A „Nebensache“ doesn't count (as on „Heute“,
        /// it counts only once it is filled in), so the ring and „Noch 2 offen“ add up.
        public var openCount: Int

        public init(key: String, title: String, goalKey: String = "", dayKey: String, state: State, done: Int = 0,
                    total: Int = 0, items: [TodayDetails.ItemLine] = [], openCount: Int = 0) {
            self.key = key
            self.title = title
            self.goalKey = goalKey
            self.dayKey = dayKey
            self.state = state
            self.done = done
            self.total = total
            self.items = items
            self.openCount = openCount
        }

        /// "2.1 Morgenroutine" – the key or the title alone when the other is missing.
        public var label: String {
            if key.isEmpty { return title }
            if title.isEmpty { return key }
            return "\(key) \(title)"
        }

        /// The ring's share: done / due, full once everything is done.
        public var fraction: Double {
            if state == .allDone { return 1 }
            guard total > 0 else { return 0 }
            return TodayDetails.clamped(Double(done) / Double(total))
        }

        /// "2/5" in the ring; "–" without due items.
        public var ringText: String {
            total > 0 ? "\(done)/\(total)" : "–"
        }

        /// ✓ works: open items on a known day.
        public var canTick: Bool { state == .open && !dayKey.isEmpty }

        /// "Noch 3 offen" · „Alles erledigt“ · „Tag abgeschlossen“ …
        public var statusText: String {
            switch state {
            case .open: return "Noch \(openCount) offen"
            case .allDone: return "Alles erledigt"
            case .closed: return "Tag abgeschlossen"
            case .excused: return "Zählt heute nicht"
            case .notDue: return "Heute nichts fällig"
            case .noPlan: return "Kein Plan – tippen"
            case .newDay: return "Neuer Tag – tippen"
            }
        }

        /// What VoiceOver says for the head: "2.1 Morgenroutine, 2 von 5 erledigt, Noch 3 offen".
        public var spoken: String {
            let name: String = label.isEmpty ? "Bereich" : label
            let counts: Bool = total > 0 && (state == .open || state == .allDone || state == .closed)
            guard counts else { return "\(name), \(statusText)" }
            return "\(name), \(done) von \(total) erledigt, \(statusText)"
        }
    }

    /// v18 (WP31): the category the „Bereich“ widget shows – the chosen one (nil when it has nothing due today); without a
    /// choice the first with a required item open, else the first of the day.
    public func categoryLine(for key: String?) -> CategoryLine? {
        let lines: [CategoryLine] = categories ?? []
        if let key, !key.isEmpty {
            return lines.first { $0.key == key }
        }
        if let open = lines.first(where: { (line: CategoryLine) -> Bool in
            (line.open ?? 0) > 0 || line.openItems.contains { $0.isRequired }
        }) {
            return open
        }
        return lines.first
    }

    /// v18 (WP31): the „Bereich“ widget's card for `key` (nil or empty: no choice) on `today`. `fallbackTitle` names a
    /// chosen category the file doesn't list today. A file about another day gives „Neuer Tag“ – nothing to tick.
    public func categoryCard(key: String?, fallbackTitle: String? = nil, today: DayKey) -> CategoryCard {
        let chosen: String = (key ?? "").trimmingCharacters(in: .whitespaces)
        let wanted: String? = chosen.isEmpty ? nil : chosen
        let fallback: String = (fallbackTitle ?? "").trimmingCharacters(in: .whitespaces)
        let day: String = today.string
        guard dayKey == day else {
            return CategoryCard(key: chosen, title: fallback, dayKey: day, state: .newDay)
        }
        let dayLine: DayLine? = line(for: today)
        let isExcused: Bool = dayLine?.isExcused == true
        guard let category = categoryLine(for: wanted) else {
            let state: CategoryCard.State
            if isExcused {
                state = .excused
            } else if days == nil {
                // The app writes the week's days only for a week with a plan.
                state = .noPlan
            } else {
                state = .notDue
            }
            return CategoryCard(key: chosen, title: fallback, dayKey: day, state: state)
        }
        let open: [ItemLine] = category.openItems
        // Required items only, like the ring: an open „Nebensache“ shows as a row, but doesn't keep the card open.
        let requiredOpen: Int = open.filter { $0.isRequired }.count
        let openCount: Int = max(max(0, category.open ?? 0), requiredOpen)
        let state: CategoryCard.State
        if isExcused {
            state = .excused
        } else if dayLine?.isClosed == true {
            state = .closed
        } else if openCount > 0 {
            state = .open
        } else {
            state = .allDone
        }
        let title: String = (category.title ?? "").trimmingCharacters(in: .whitespaces)
        return CategoryCard(key: category.key, title: title.isEmpty ? fallback : title,
                            goalKey: category.goalKey ?? "", dayKey: day, state: state, done: category.doneCount,
                            total: max(0, category.total ?? 0), items: state == .open ? open : [], openCount: openCount)
    }

    /// v18 (WP31): the details right after ✓ in a widget, before the app has written new ones – the ticked items of the
    /// details' day are no longer open, and a required one leaves its category's open count. Ticks of another day,
    /// unknown keys and items already done change nothing.
    public func markingDone(_ marks: [WidgetMarkAction]) -> TodayDetails {
        guard let day = dayKey, var lines = categories else { return self }
        let keys: Set<String> = Set(marks.filter { $0.dayKey == day }.map(\.itemKey))
        guard !keys.isEmpty else { return self }
        var changed: Bool = false
        for index in lines.indices {
            guard var items = lines[index].items else { continue }
            var ticked: Int = 0
            for itemIndex in items.indices where items[itemIndex].isOpen && keys.contains(items[itemIndex].id) {
                items[itemIndex].isOpen = false
                if items[itemIndex].isRequired { ticked += 1 }
                changed = true
            }
            lines[index].items = items
            if ticked > 0, let open = lines[index].open {
                lines[index].open = max(0, open - ticked)
            }
        }
        guard changed else { return self }
        var copy = self
        copy.categories = lines
        return copy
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

extension TodayDetails {
    /// v18 (WP31): made-up details for the „Bereich“ widget's previews – `sample(today:)` with two categories of the day
    /// and their items: „Morgenroutine“ 2 of 6 done (four required items and a „Nebensache“ still open), „Bewegung“ all
    /// done.
    public static func categorySample(today: DayKey) -> TodayDetails {
        var details: TodayDetails = sample(today: today)
        let week: String = today.week.string
        let routine: [ItemLine] = [
            ItemLine(id: week + "|2.1-01", title: "Atemübung", isOpen: false),
            ItemLine(id: week + "|2.1-02", title: "Zehn Minuten Ruhe", isOpen: true),
            ItemLine(id: week + "|2.1-03", title: "Glas Wasser", isOpen: true),
            ItemLine(id: week + "|2.1-04", title: "Tagesplan notiert", isOpen: false),
            ItemLine(id: week + "|2.1-05", title: "Dehnen", isOpen: true),
            ItemLine(id: week + "|2.1-06", title: "Journal", isOpen: true),
            ItemLine(id: week + "|2.1-07", title: "Kurz lesen", isOpen: true, isSecondary: true),
        ]
        let movement: [ItemLine] = [
            ItemLine(id: week + "|5.1-01", title: "Spaziergang", isOpen: false),
            ItemLine(id: week + "|5.1-02", title: "Treppe statt Lift", isOpen: false),
        ]
        details.categories = [
            CategoryLine(key: "2.1", title: "Morgenroutine", open: 4, total: 6, goalKey: "2", items: routine),
            CategoryLine(key: "5.1", title: "Bewegung", open: 0, total: 2, goalKey: "5", items: movement),
        ]
        return details
    }
}
