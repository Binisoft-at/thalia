import Foundation

// v18 (WP22): the words of the watch complications – „Heute“, „Power-Hours“, „Als Nächstes“ and „Woche“ – from plain
// values, so they are tested here. The watch fills `ComplicationDay` from the widget snapshot (`ComplicationText` in
// Shared/WatchComplicationViews.swift); the views only place the strings.

/// One day as the complications see it: plain values from the widget snapshot (`TodaySummary`).
public struct ComplicationDay: Equatable, Sendable {
    /// The app hasn't written today yet („Neuer Tag“).
    public var isNewDay: Bool
    /// false: this week has no plan.
    public var hasPlan: Bool
    /// „Krank“ or „Urlaub“ – nil on a day that counts.
    public var excusedName: String?
    public var isClosed: Bool
    /// Only set once the day is closed.
    public var dayScore: Double?
    /// Share of today's due items filled in (0…1).
    public var fill: Double
    public var openCount: Int
    /// n×-per-week items still missing this week.
    public var weeklyOpenCount: Int
    /// Today's power-hours.
    public var powerHours: Double
    /// The first open item with its key („2.1 Atemübung“); nil when nothing is open.
    public var nextItem: String?

    public init(isNewDay: Bool = false, hasPlan: Bool = true, excusedName: String? = nil, isClosed: Bool = false,
                dayScore: Double? = nil, fill: Double = 0, openCount: Int = 0, weeklyOpenCount: Int = 0,
                powerHours: Double = 0, nextItem: String? = nil) {
        self.isNewDay = isNewDay
        self.hasPlan = hasPlan
        self.excusedName = excusedName
        self.isClosed = isClosed
        self.dayScore = dayScore
        self.fill = fill
        self.openCount = openCount
        self.weeklyOpenCount = weeklyOpenCount
        self.powerHours = powerHours
        self.nextItem = nextItem
    }

    /// A sick or holiday day: nothing is open, the day doesn't count.
    public var isExcused: Bool { excusedName != nil }

    /// Nothing to fill in or score: a new day, no plan, or sick or holiday.
    var isBlank: Bool { isNewDay || !hasPlan || isExcused }
}

/// The complications' words (same rules as the iPhone widget, R4/R5, v8).
public enum ComplicationWords {
    public static let newDay = "Neuer Tag"
    public static let noPlan = "Kein Plan"
    public static let openApp = "Thalia öffnen"
    public static let allDone = "Alles erfasst"
    public static let nextTitle = "Als Nächstes"
    public static let powerHoursTitle = "Power-Hours"

    // MARK: Plain values

    /// „3 offen“.
    public static func open(_ count: Int) -> String {
        "\(max(0, count)) offen"
    }

    /// „62 %“ (0…1; outside clamped).
    public static func fill(_ fill: Double) -> String {
        "\(Int((clamped(fill) * 100).rounded())) %"
    }

    /// „2,5 PH“.
    public static func powerHours(_ value: Double) -> String {
        Format.powerHours(value)
    }

    /// „Woche 6,8“ – one decimal; „Woche –“ while the week has no score.
    public static func week(_ score: Double?) -> String {
        "Woche \(weekScore(score))"
    }

    /// The week's score alone: „6,8“, „10,0“ or „–“.
    public static func weekScore(_ score: Double?) -> String {
        guard let score, score.isFinite else { return "–" }
        return Format.chartScore(score)
    }

    /// The week's score as a share of 10 (0…1); 0 without a score.
    public static func weekProgress(_ score: Double?) -> Double {
        guard let score else { return 0 }
        return clamped(score / 10)
    }

    /// A closed day: „Tag 7,5“ (`outOf`: „Tag 7,5/10“); „Tag ✓“ while its score isn't known.
    public static func closedDay(_ score: Double?, outOf: Bool = false) -> String {
        guard let score, score.isFinite else { return "Tag ✓" }
        return "Tag \(Format.score(score, outOf: outOf))"
    }

    // MARK: Heute

    /// The ring: the score once closed, else the share filled in; 0 for a new day, without a plan, sick or holiday.
    public static func progress(_ day: ComplicationDay) -> Double {
        if day.isBlank { return 0 }
        if let score = day.dayScore { return clamped(score / 10) }
        return clamped(day.fill)
    }

    /// Everything filled in, the day not closed yet (the ring turns green).
    public static func isComplete(_ day: ComplicationDay) -> Bool {
        guard !day.isBlank, day.dayScore == nil else { return false }
        return day.fill >= 1
    }

    /// In the ring: „62“, „7,5“ or „–“ (also on a sick or holiday day, v8).
    public static func ringLabel(_ day: ComplicationDay) -> String {
        if day.isBlank { return "–" }
        if let score = day.dayScore { return Format.score(score) }
        return "\(Int((clamped(day.fill) * 100).rounded()))"
    }

    /// Rectangular, first line: „Heute 62 %“, „Tag 7,5/10“, „Heute Krank“, „Neuer Tag“, „Kein Plan“.
    public static func title(_ day: ComplicationDay) -> String {
        if day.isNewDay { return newDay }
        if !day.hasPlan { return noPlan }
        if let name = day.excusedName { return "Heute \(name)" }
        if day.isClosed { return closedDay(day.dayScore, outOf: true) }
        return "Heute \(fill(day.fill))"
    }

    /// The line under the title: „11 offen · 4 PH“, „Alles erfasst · 4 PH“; v8: „zählt nicht · 0 PH“.
    public static func line(_ day: ComplicationDay) -> String {
        let hours: String = powerHours(day.powerHours)
        if day.isNewDay { return openApp }
        if !day.hasPlan { return hours }
        if day.isExcused { return "zählt nicht · \(hours)" }
        if day.isClosed { return "Abgeschlossen · \(hours)" }
        if day.openCount == 0 { return "\(allDone) · \(hours)" }
        return "\(open(day.openCount)) · \(hours)"
    }

    /// Rectangular, second line: „7 offen · Atemübung“, „Alles erfasst“, „Diese Woche noch 2“, „Abgeschlossen“.
    public static func nextLine(_ day: ComplicationDay) -> String {
        if day.isNewDay { return openApp }
        if !day.hasPlan { return "Plan am iPhone importieren" }
        if day.isExcused { return "zählt nicht" }
        if day.isClosed { return "Abgeschlossen" }
        if day.openCount == 0 { return emptyNext(day) }
        guard let item = day.nextItem else { return open(day.openCount) }
        return "\(open(day.openCount)) · \(splitItem(item).title)"
    }

    /// One line (inline): „62 % · 11 offen · 4 PH“.
    public static func inline(_ day: ComplicationDay) -> String {
        let hours: String = powerHours(day.powerHours)
        if day.isNewDay { return "\(newDay) – \(openApp)" }
        if !day.hasPlan { return "\(noPlan) · \(hours)" }
        if let name = day.excusedName { return "\(name) – zählt nicht · \(hours)" }
        if day.isClosed { return "\(closedDay(day.dayScore)) · \(hours)" }
        if day.openCount == 0 { return "\(fill(day.fill)) · \(allDone) · \(hours)" }
        return "\(fill(day.fill)) · \(open(day.openCount)) · \(hours)"
    }

    /// The curved text in a corner: „7 offen · 4 PH“, „Tag 7,5“.
    public static func corner(_ day: ComplicationDay) -> String {
        if day.isNewDay { return newDay }
        if !day.hasPlan { return noPlan }
        if let name = day.excusedName { return name }
        if day.isClosed { return closedDay(day.dayScore) }
        if day.openCount == 0 { return "\(allDone) · \(powerHours(day.powerHours))" }
        return "\(open(day.openCount)) · \(powerHours(day.powerHours))"
    }

    /// VoiceOver for every family of „Heute“.
    public static func accessibility(_ day: ComplicationDay) -> String {
        let hours: String = powerHours(day.powerHours)
        if day.isNewDay { return "Thalia, neuer Tag" }
        if !day.hasPlan { return "Thalia, kein Plan, \(hours)" }
        if let name = day.excusedName { return "Thalia, \(name), der Tag zählt nicht, \(hours)" }
        if day.isClosed {
            guard let score = day.dayScore else { return "Thalia, Tag abgeschlossen" }
            return "Thalia, Tag abgeschlossen, Wertung \(Format.score(score))"
        }
        return "Thalia, \(fill(day.fill)) erfasst, \(open(day.openCount)), \(hours)"
    }

    // MARK: Als Nächstes

    /// „2.1 Atemübung“ → key „2.1“ and title „Atemübung“; a text without a leading key keeps its whole text as title.
    public static func splitItem(_ text: String) -> (key: String?, title: String) {
        let trimmed: String = text.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard parts.count == 2 else { return (nil, trimmed) }
        let first: String = String(parts[0])
        guard let lead = first.first, lead.isNumber, first.allSatisfy({ $0.isNumber || $0 == "." }) else {
            return (nil, trimmed)
        }
        return (first, String(parts[1]))
    }

    /// „Als Nächstes“ without an open item: „Alles erfasst“, „Diese Woche noch 2“, „Tag abgeschlossen“, „Neuer Tag –
    /// Thalia öffnen“, „Kein Plan“, „Krank – zählt nicht“.
    public static func emptyNext(_ day: ComplicationDay) -> String {
        if day.isNewDay { return "\(newDay) – \(openApp)" }
        if !day.hasPlan { return noPlan }
        if let name = day.excusedName { return "\(name) – zählt nicht" }
        if day.isClosed { return "Tag abgeschlossen" }
        if day.weeklyOpenCount > 0 { return "Diese Woche noch \(day.weeklyOpenCount)" }
        return allDone
    }

    /// One line (inline) for „Als Nächstes“: „Atemübung · 7 offen“ or the empty state.
    public static func nextInline(_ day: ComplicationDay) -> String {
        guard !day.isBlank, !day.isClosed, day.openCount > 0, let item = day.nextItem else { return emptyNext(day) }
        return "\(splitItem(item).title) · \(open(day.openCount))"
    }

    /// VoiceOver for „Als Nächstes“: „Als Nächstes: 2.1 Atemübung, 7 offen“.
    public static func nextAccessibility(_ day: ComplicationDay, items: [String]) -> String {
        guard !day.isBlank, !day.isClosed, day.openCount > 0, !items.isEmpty else {
            return "\(nextTitle): \(emptyNext(day))"
        }
        return "\(nextTitle): \(items.joined(separator: ", ")), \(open(day.openCount))"
    }

    // MARK: Power-Hours

    /// The week's power-hours against the weekly target (0…1); 0 without a target.
    public static func powerHoursProgress(week: Double, target: Double?) -> Double {
        guard let target, target > 0 else { return 0 }
        return clamped(week / target)
    }

    /// In the gauge: the week's power-hours („14,5“); without a target today's.
    public static func powerHoursCenter(today: Double, week: Double, target: Double?) -> String {
        guard let target, target > 0 else { return Format.number(today) }
        return Format.number(week)
    }

    /// Corner: „14,5/28 PH“; without a target „3,5 PH heute“.
    public static func powerHoursShort(today: Double, week: Double, target: Double?) -> String {
        guard let target, target > 0 else { return "\(powerHours(today)) heute" }
        return "\(Format.number(week))/\(Format.number(target)) PH"
    }

    /// Rectangular: „14,5 von 28 PH · heute 3,5“; without a target „heute 3,5 PH · Woche 14,5“.
    public static func powerHoursLine(today: Double, week: Double, target: Double?) -> String {
        guard let target, target > 0 else { return "heute \(powerHours(today)) · Woche \(Format.number(week))" }
        return "\(Format.number(week)) von \(powerHours(target)) · heute \(Format.number(today))"
    }

    /// One line (inline): „14,5/28 PH · heute 3,5“; without a target „3,5 PH heute“.
    public static func powerHoursInline(today: Double, week: Double, target: Double?) -> String {
        guard let target, target > 0 else { return "\(powerHours(today)) heute" }
        return "\(powerHoursShort(today: today, week: week, target: target)) · heute \(Format.number(today))"
    }

    /// The week's target is reached.
    public static func powerHoursMet(week: Double, target: Double?) -> Bool {
        guard let target, target > 0 else { return false }
        return week >= target
    }

    /// VoiceOver: „Power-Hours: 14,5 von 28 diese Woche, heute 3,5“.
    public static func powerHoursAccessibility(today: Double, week: Double, target: Double?) -> String {
        guard let target, target > 0 else {
            return "\(powerHoursTitle): heute \(Format.number(today)), diese Woche \(Format.number(week))"
        }
        return "\(powerHoursTitle): \(Format.number(week)) von \(Format.number(target)) diese Woche, heute \(Format.number(today))"
    }

    // MARK: Woche

    /// One line (inline): „Woche 7,1 · KW51“.
    public static func weekInline(score: Double?, weekLabel: String) -> String {
        weekLabel.isEmpty ? week(score) : "\(week(score)) · \(weekLabel)"
    }

    /// A goal's bar (0…1): its week score as a share of 10, never below a small stub so the bar stays visible.
    public static func goalBarShare(_ score: Double?) -> Double {
        let stub: Double = 0.08
        guard let score else { return stub }
        return max(stub, clamped(score / 10))
    }

    /// VoiceOver: „Woche KW51, Wertung 7,1“ / „Woche KW51, noch keine Wertung“.
    public static func weekAccessibility(score: Double?, weekLabel: String) -> String {
        let head: String = weekLabel.isEmpty ? "Woche" : "Woche \(weekLabel)"
        guard let score, score.isFinite else { return "\(head), noch keine Wertung" }
        return "\(head), Wertung \(Format.chartScore(score))"
    }

    // MARK: Helpers

    /// 0…1; not finite → 0.
    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1, max(0, value))
    }
}

/// v18 (WP22): where a tap on a watch complication leads – thalia://watch/today (the hero), …/next („Als Nächstes“),
/// …/week (the week) and …/power-hours (the power-hours picker).
public enum ComplicationLink: String, CaseIterable, Sendable {
    case today
    case next
    case week
    case powerHours = "power-hours"

    public static let scheme = "thalia"
    public static let host = "watch"

    /// „thalia://watch/power-hours“.
    public var string: String { "\(ComplicationLink.scheme)://\(ComplicationLink.host)/\(rawValue)" }

    public var url: URL? { URL(string: string) }

    /// thalia://watch/<name>; „thalia://watch“ alone is the hero. Other schemes, hosts and names: nil.
    public init?(url: URL) {
        guard url.scheme?.lowercased() == ComplicationLink.scheme,
              url.host?.lowercased() == ComplicationLink.host else { return nil }
        let parts: [String] = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let first = parts.first else {
            self = .today
            return
        }
        guard let link = ComplicationLink(rawValue: first.lowercased()) else { return nil }
        self = link
    }
}
