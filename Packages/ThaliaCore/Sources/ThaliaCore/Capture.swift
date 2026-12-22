import Foundation

// v13 §1.3, "Werte nur aus den Apps": power-hours come from Theo, spending is recorded in Finn – Thalia stops
// asking for them once the apps deliver. Two synced plain settings (`capture.work`, `capture.spending`), each
// "auto" (the default), "an" or "aus"; the decision itself is a pure function of the inbox.

/// What a capture switch is about: power-hours (`capture.work`) or spending (`capture.spending`).
public enum CaptureSetting: String, CaseIterable, Sendable {
    case work, spending

    /// "capture.work", "capture.spending" – synced plain settings (backed up as `record` rows).
    public var settingKey: String { SettingKeys.capturePrefix + rawValue }

    /// Every capture setting's key.
    public static let keys: [String] = allCases.map(\.settingKey)

    /// "Power-Hours aus Theo", "Ausgaben in Finn"
    public var title: String {
        switch self {
        case .work: return "Power-Hours aus Theo"
        case .spending: return "Ausgaben in Finn"
        }
    }
}

/// A capture switch's position: "auto" (decided by what the apps delivered), "an", "aus".
public enum CaptureMode: String, CaseIterable, Sendable {
    case auto, on = "an", off = "aus"

    /// A stored value ("auto", "an", "aus", any case, spaces ignored); anything else – also nothing – is auto.
    public init(stored: String?) {
        let text = (stored ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self = CaptureMode(rawValue: text) ?? .auto
    }

    /// "Automatisch", "An", "Aus"
    public var title: String {
        switch self {
        case .auto: return "Automatisch"
        case .on: return "An"
        case .off: return "Aus"
        }
    }
}

/// The capture decisions (v13 §1.3.1–1.3.2), pure functions of the switch and the inbox.
public enum CaptureDecision {
    /// "auto" looks at the facts of this many days up to today.
    public static let window = 30
    /// Finn's source id.
    public static let finnSource = "finn"
    /// The `ref` of Finn's `habit.done` "heute eingetragen" (a booking recorded by hand that day, no amounts).
    public static let loggedRef = "logged"
    /// "app:finn:habit=logged" – the link of an item "In Finn eingetragen".
    public static let finnLoggedLink = AppSource(source: finnSource, kind: "habit", ref: loggedRef).raw

    /// The `window` days up to `today`, oldest first.
    public static func windowDays(today: DayKey) -> [DayKey] {
        (0..<window).map { today.adding(days: -(window - 1 - $0)) }
    }

    /// The inbox days a week reads: its own days and, for a week next to today (the previous, the current or the
    /// next week) or with `always` (a screen showing any week, `WeekReader`), also the `window` days up to `today` – so
    /// "auto" decides by what the apps delivered lately, whatever week is shown. Loops over many weeks leave `always`
    /// off.
    public static func inboxDays(week: WeekKey, today: DayKey, always: Bool = false) -> [DayKey] {
        var days = week.days
        guard always || (week.sunday >= today.adding(days: -7) && week.monday <= today.adding(days: 7)) else { return days }
        for day in windowDays(today: today) where !week.contains(day) { days.append(day) }
        return days
    }

    /// Power-hours from the apps: "an"; "auto" once any source delivered a `ph` fact (app origin) in the `window`
    /// days up to `today`; never with "aus".
    public static func workFromApps(mode: CaptureMode, inbox: [ExchangeDayFile], today: DayKey) -> Bool {
        switch mode {
        case .on: return true
        case .off: return false
        case .auto: return recentFacts(inbox, today: today).contains { $0.fact.knownKind == .powerHours }
        }
    }

    /// Spending in Finn: "an"; "auto" once Finn delivered any fact (app origin) in the `window` days up to `today`;
    /// never with "aus".
    public static func spendingInFinn(mode: CaptureMode, inbox: [ExchangeDayFile], today: DayKey) -> Bool {
        switch mode {
        case .on: return true
        case .off: return false
        case .auto: return recentFacts(inbox, today: today).contains { $0.source == finnSource }
        }
    }

    /// Whether Finn's "heute eingetragen" (`habit.done`, ref `logged`) arrived for `day`; nil when Finn never
    /// delivered one in `inbox` (an older Finn – nothing to show).
    public static func finnLogged(on day: DayKey, inbox: [ExchangeDayFile]) -> Bool? {
        var seen = false
        var onDay = false
        for file in ExchangeDerivation.latest(inbox) where BinisoftExchange.sourceID(file.source) == finnSource {
            guard file.facts.contains(where: isLogged) else { continue }
            seen = true
            if file.day == day.string { onDay = true }
        }
        return seen ? onDay : nil
    }

    /// A Finn fact "heute eingetragen": `habit.done` with ref `logged` (or `logged-…`), recorded in the app.
    static func isLogged(_ fact: ExchangeFact) -> Bool {
        fact.isFromApp && fact.knownKind == .habitDone && AppSource.isInFamily(fact.ref, of: loggedRef)
    }

    /// The usable facts (app origin) of the `window` days up to `today`, with their source id.
    static func recentFacts(_ inbox: [ExchangeDayFile], today: DayKey) -> [(source: String, fact: ExchangeFact)] {
        let first = today.adding(days: -(window - 1))
        var result: [(source: String, fact: ExchangeFact)] = []
        for file in ExchangeDerivation.latest(inbox) {
            guard let day = DayKey(file.day), day >= first, day <= today else { continue }
            let source = BinisoftExchange.sourceID(file.source)
            for fact in file.facts where fact.isFromApp { result.append((source, fact)) }
        }
        return result
    }
}

// v18: "Erfassen" knows what is due now – in the evening closing the day comes first, in the morning yesterday's open
// points, otherwise the day's open points, its empty values, a note.

/// What the capture sheet puts first.
public enum CaptureFocus: Equatable, Sendable {
    /// Evening, the day not closed: „Tag abschließen“.
    case closeDay
    /// Morning, yesterday still has open points: „Gestern nachtragen“.
    case catchUpYesterday
    /// The day has open points.
    case item
    /// The day has values still to enter.
    case measure
    /// Nothing open: a note.
    case note
}

/// The capture sheet's first suggestion – a pure function of the clock and what is open.
public enum CaptureNow {
    /// The evening starts this many minutes before the evening reminder.
    public static let eveningLead = 90
    /// Without an evening reminder the evening starts at 20:00.
    public static let eveningFallback = 20 * 60
    /// Yesterday is offered until 11:00.
    public static let catchUpUntil = 11 * 60

    /// When the evening starts: 90 minutes before the evening reminder; 20:00 without one or for a reminder before noon
    /// (one after midnight belongs to the night, not to the day's evening).
    public static func eveningStart(reminderMinutes: Int?) -> Int {
        guard let reminderMinutes, reminderMinutes >= 12 * 60 else { return eveningFallback }
        return reminderMinutes - eveningLead
    }

    /// The focus at `minutesNow` (minutes since midnight): `closeDay` in the evening while the day is open,
    /// `catchUpYesterday` before 11:00 while yesterday has open points, `item` with open points today, `measure` with
    /// values still to enter, else `note`.
    public static func focus(minutesNow: Int, eveningReminderMinutes: Int?, isDayClosed: Bool, yesterdayOpen: Int,
                             openCount: Int, missingValues: Int = 0) -> CaptureFocus {
        if !isDayClosed, minutesNow >= eveningStart(reminderMinutes: eveningReminderMinutes) { return .closeDay }
        if minutesNow < catchUpUntil, yesterdayOpen > 0 { return .catchUpYesterday }
        if openCount > 0 { return .item }
        if missingValues > 0 { return .measure }
        return .note
    }

    /// The quick chips below the suggestion: open points and empty values, at most `limit`; values first when the
    /// focus is on them, else points first.
    public static func chipOrder<Element>(focus: CaptureFocus, items: [Element], values: [Element], limit: Int = 5) -> [Element] {
        let ordered: [Element] = focus == .measure ? values + items : items + values
        return Array(ordered.prefix(max(0, limit)))
    }
}
