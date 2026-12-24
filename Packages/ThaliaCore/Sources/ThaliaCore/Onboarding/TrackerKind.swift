import Foundation

// Kv12 wave 2 – the kinds of tracking a person can choose (spec "Core" 3). Each kind maps onto plan rows that exist
// already – no new scoring (`OnboardingBuilder` writes them):
//   abhaken        item, schedule fix, on the chosen weekdays
//   proWoche       item, schedule woche:n
//   menge          measure (≥, pro Tag/Woche) – per day with an item that follows it (fix, same target, link), per week
//                  with the progress item (schedule fortschritt + link), as the prompt's principles describe
//   limit          measure (≤) – per day with an item that follows it; per week the measure alone (im Rahmen/überschritten)
//   uhrzeit        measure unit Uhrzeit (≤ / ≥ a time) with an item that follows it
//   appleHealth    measure with a Health source (the Health switch rules stay as they are) with an item when it has a target
//   liste          a goal result counting finished list entries (list:<kind>), with a daily amount also a measure from the
//                  list (list:<kind>) and an item that follows it
//   jahresergebnis a goal result: check, count or value for the whole goal year
//   optional       item, schedule optional (never scored)

/// A kind of tracking.
public enum TrackerKind: String, CaseIterable, Codable, Sendable {
    case abhaken, proWoche, menge, limit, uhrzeit, appleHealth, liste, jahresergebnis, optional

    /// Reads a stored or proposed kind; an unknown one is `abhaken` (spec: unknown kinds are clamped to abhaken).
    public init(token: String) {
        let t = token.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "")
        if let match = TrackerKind.allCases.first(where: { $0.rawValue.lowercased() == t }) {
            self = match
            return
        }
        switch t {
        case "check", "tick", "haken", "fix", "fest": self = .abhaken
        case "woche", "weekly", "proweek", "perweek", "quote": self = .proWoche
        case "amount", "anzahl", "zahl", "wert": self = .menge
        case "max", "hoechstens", "höchstens", "grenze": self = .limit
        case "zeit", "time", "clock": self = .uhrzeit
        case "health", "gesundheit", "applehealthkit": self = .appleHealth
        case "list", "leseliste", "buch", "buecher", "bücher": self = .liste
        case "ergebnis", "result", "goalresult", "jahresziel": self = .jahresergebnis
        case "ohnewertung", "frei", "freiwillig", "opt": self = .optional
        default: self = .abhaken
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self = TrackerKind(token: (try? container.decode(String.self)) ?? "")
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// The picker's word.
    public var title: String {
        switch self {
        case .abhaken: "Abhaken"
        case .proWoche: "Mal pro Woche"
        case .menge: "Menge"
        case .limit: "Höchstens"
        case .uhrzeit: "Uhrzeit"
        case .appleHealth: "Apple Health"
        case .liste: "Liste"
        case .jahresergebnis: "Jahresergebnis"
        case .optional: "Ohne Wertung"
        }
    }

    /// A short example per kind (the picker in "Eigener Punkt").
    public var example: String {
        switch self {
        case .abhaken: "An festen Tagen abhaken, z. B. „Training gemacht“ Mo, Mi, Fr"
        case .proWoche: "So oft pro Woche, an beliebigen Tagen, z. B. „Freunde getroffen“ 2× pro Woche"
        case .menge: "Eine Zahl erreichen, z. B. „20 Seiten gelesen“ am Tag oder 150 Minuten Bewegung pro Woche"
        case .limit: "Eine Grenze einhalten, z. B. „Höchstens 2 Kaffee“ am Tag"
        case .uhrzeit: "Vor oder nach einer Uhrzeit, z. B. „Vor 23:00 im Bett“"
        case .appleHealth: "Werte aus Apple Health, z. B. Schritte oder Schlafdauer"
        case .liste: "Bücher, Kurse … mit Fortschritt, z. B. 12 Bücher im Zieljahr"
        case .jahresergebnis: "Ein Ergebnis fürs ganze Zieljahr: abhaken, zählen oder einen Zielwert erreichen"
        case .optional: "Nur festhalten – zählt nie in die Wertung"
        }
    }

    /// The SF Symbol of a tracker of this kind without an own one.
    public var symbol: String {
        switch self {
        case .abhaken: "checkmark.circle"
        case .proWoche: "calendar.badge.checkmark"
        case .menge: "chart.bar"
        case .limit: "minus.circle"
        case .uhrzeit: "clock"
        case .appleHealth: "heart"
        case .liste: "books.vertical"
        case .jahresergebnis: "flag.checkered"
        case .optional: "circle.dashed"
        }
    }

    /// It counts in the week's score (an item that is scored); `optional` never does, a year's result is no week's,
    /// a weekly limit is shown but not scored.
    public var isWeeklyScored: Bool {
        switch self {
        case .optional, .jahresergebnis: false
        default: true
        }
    }
}

/// One tracker while it is being set up (`OnboardingDraft`): a title (a yes/no question about one's own behaviour,
/// "30 Minuten gelesen"), its kind and the kind's parameters. A starter template (`StarterLibrary`) is one of these with
/// its defaults. Parameters another kind uses are kept but ignored.
public struct TrackerDraft: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    /// The item's title: a yes/no question about one's own behaviour ("20 Seiten gelesen").
    public var title: String
    /// What counts as done (the item's description).
    public var details: String
    public var kind: TrackerKind
    /// SF Symbol name.
    public var symbol: String
    /// Chosen (the suggestions are toggles); only chosen trackers are created.
    public var isOn: Bool
    /// The weekdays it applies (every kind with an item); empty counts as every day.
    public var days: DayMask
    /// `proWoche`: how many times a week (1…7).
    public var timesPerWeek: Int
    /// `menge` (≥), `limit` (≤), `appleHealth` (the target, nil = none), `liste` (a daily amount, nil = none).
    public var amount: Double?
    /// `menge`, `limit`: the unit ("Seiten", "Tassen", "€", "min").
    public var unit: String
    /// The measure's name ("Seiten", "Kaffee", "Bettzeit"); empty: from the kind (Health type, list unit) or the title.
    public var measureName: String
    /// `menge`, `limit`: the target is for the week, not for the day.
    public var perWeek: Bool
    /// `uhrzeit`, `appleHealth` bedtime: "23:00".
    public var time: String
    /// `uhrzeit`: at the latest ("vor 23:00 im Bett") instead of at the earliest; `appleHealth`: at most; `jahresergebnis`
    /// value: at most (a weight to go down to). Default by kind (`defaultAtMost`).
    public var atMost: Bool
    /// `appleHealth`: the Health type (`HealthKind` raw value, "steps").
    public var healthKind: String
    /// `liste`: the list kind ("Buch", "Kurs").
    public var listKind: String
    /// `jahresergebnis`: "check" | "count" | "value" (`GoalResult.Kind`); `liste` always counts.
    public var resultKind: String
    /// `liste`, `jahresergebnis`: the result's title; empty: the tracker's title.
    public var resultTitle: String
    /// `liste` (entries to finish), `jahresergebnis` count / value: the target for the goal year; nil = none.
    public var resultTarget: Double?
    /// `liste` ("Bücher"), `jahresergebnis` ("Projekte", "€").
    public var resultUnit: String
    /// `jahresergebnis` value: the value at the start.
    public var resultStart: Double?

    public init(id: String = UUID().uuidString, title: String, details: String = "", kind: TrackerKind = .abhaken, symbol: String? = nil,
                isOn: Bool = true, days: DayMask = .everyDay, timesPerWeek: Int = 3, amount: Double? = nil, unit: String = "",
                measureName: String = "", perWeek: Bool = false, time: String = "23:00", atMost: Bool? = nil, healthKind: String = HealthKind.steps.rawValue,
                listKind: String = ListItem.defaultKind, resultKind: String = GoalResult.Kind.count.rawValue, resultTitle: String = "",
                resultTarget: Double? = nil, resultUnit: String = "", resultStart: Double? = nil) {
        self.id = id
        self.title = title
        self.details = details
        self.kind = kind
        self.symbol = symbol ?? kind.symbol
        self.isOn = isOn
        self.days = days
        self.timesPerWeek = timesPerWeek
        self.amount = amount
        self.unit = unit
        self.measureName = measureName
        self.perWeek = perWeek
        self.time = time
        self.atMost = atMost ?? TrackerDraft.defaultAtMost(kind: kind, healthKind: healthKind)
        self.healthKind = healthKind
        self.listKind = listKind
        self.resultKind = resultKind
        self.resultTitle = resultTitle
        self.resultTarget = resultTarget
        self.resultUnit = resultUnit
        self.resultStart = resultStart
    }

    /// A new tracker of `kind` with that kind's defaults ("Eigener Punkt"): 3× a week, ≥ 10 per day, ≤ 1 per day, before
    /// 23:00, 10.000 steps, 12 books, a count.
    public static func make(_ kind: TrackerKind, title: String = "", id: String = UUID().uuidString) -> TrackerDraft {
        var draft = TrackerDraft(id: id, title: title, kind: kind)
        draft.applyDefaults(for: kind)
        return draft
    }

    /// Switches to `kind` and fills in that kind's defaults (a picker change in "Eigener Punkt"); the title stays.
    public mutating func applyDefaults(for kind: TrackerKind) {
        self.kind = kind
        symbol = kind.symbol
        switch kind {
        case .abhaken, .optional:
            break
        case .proWoche:
            timesPerWeek = 3
        case .menge:
            amount = 10
            perWeek = false
        case .limit:
            amount = 1
            perWeek = false
        case .uhrzeit:
            time = "23:00"
            atMost = true
        case .appleHealth:
            setHealthKind(.steps)
        case .liste:
            listKind = ListItem.defaultKind
            resultTarget = 12
            resultUnit = ""
            amount = nil
        case .jahresergebnis:
            resultKind = GoalResult.Kind.count.rawValue
            resultTarget = nil
            resultStart = nil
            atMost = false
        }
    }

    /// Picks a Health type with its usual target (steps ≥ 10.000, sleep ≥ 7 h, bedtime by 23:00, mindful ≥ 10 min …).
    public mutating func setHealthKind(_ health: HealthKind) {
        healthKind = health.rawValue
        let defaults = TrackerDraft.healthDefaults(health)
        amount = defaults.amount
        atMost = defaults.atMost
        if health == .bedtime { time = "23:00" }
    }

    // MARK: Reading the parameters

    /// The Health type (`appleHealth`); steps when unreadable.
    public var health: HealthKind { HealthKind(token: healthKind) ?? .steps }

    /// The result's kind (`jahresergebnis`; `liste` counts).
    public var resultKindValue: GoalResult.Kind {
        kind == .liste ? .count : (GoalResult.Kind(rawValue: resultKind.lowercased()) ?? .count)
    }

    /// The unit of a result: the own one, for a list the plural of its kind ("Bücher", "Kurse"), else "Einträge".
    public var effectiveResultUnit: String {
        let own = resultUnit.trimmingCharacters(in: .whitespaces)
        guard own.isEmpty, kind == .liste else { return own }
        switch ListItem.kindKey(listKind) {
        case "buch": return "Bücher"
        case "hoerbuch": return "Hörbücher"
        case "kurs": return "Kurse"
        case "film": return "Filme"
        case "serie": return "Serien"
        case "podcast": return "Podcasts"
        case "artikel": return "Artikel"
        default: return "Einträge"
        }
    }

    /// The days that count: every day when none is chosen.
    public var effectiveDays: DayMask { days.isEmpty ? .everyDay : days }

    /// 1…7 times a week.
    public var effectiveTimesPerWeek: Int { min(7, max(1, timesPerWeek)) }

    /// `time` in minutes since midnight; nil when it isn't a time ("23:00" → 1380).
    public var timeMinutes: Double? {
        get {
            guard let (value, isTime) = Target.parseNumber(time), isTime else { return nil }
            return value
        }
        set { time = newValue.map(Format.clock) ?? "" }
    }

    /// The measure's period: per week only for `menge` and `limit` with `perWeek`.
    public var period: TargetPeriod { (kind == .menge || kind == .limit) && perWeek ? .week : .day }

    /// A measure belongs to it: an amount, a limit, a time, a Health value, a list with a daily amount.
    public var createsMeasure: Bool {
        switch kind {
        case .menge, .limit, .uhrzeit, .appleHealth: true
        case .liste: (amount ?? 0) > 0
        default: false
        }
    }

    /// A goal result belongs to it (`liste`, `jahresergebnis`).
    public var createsResult: Bool { kind == .liste || kind == .jahresergebnis }

    /// An item belongs to it: every kind that is ticked or follows a measure – not a weekly limit (shown as the measure
    /// alone), not a year's result, not a list without a daily amount.
    public var createsItem: Bool {
        switch kind {
        case .abhaken, .proWoche, .optional, .menge, .uhrzeit: true
        case .limit: !perWeek
        case .appleHealth: measureTarget != nil
        case .liste: createsMeasure
        case .jahresergebnis: false
        }
    }

    /// The measure's unit: the own one (`menge`, `limit`), "Uhrzeit", the Health type's, the list kind's ("Seiten").
    public var measureUnit: String {
        switch kind {
        case .uhrzeit: "Uhrzeit"
        case .appleHealth: TrackerDraft.healthDefaults(health).unit
        case .liste: ListItem.defaultUnit(kind: listKind)
        default: unit.trimmingCharacters(in: .whitespaces)
        }
    }

    /// The measure's name: `measureName`, else the Health type's label, the list unit or the title.
    public var measureTitle: String {
        let own = measureName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty { return own }
        switch kind {
        case .appleHealth: return health.label
        case .liste: return ListItem.defaultUnit(kind: listKind)
        default: return title.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// The measure's (and its item's) target: ≥ amount (`menge`, `liste`), ≤ amount (`limit`), before/after the time
    /// (`uhrzeit`, bedtime), the Health target; nil without one.
    public var measureTarget: Target? {
        func number(_ comparison: Target.Comparison) -> Target? {
            guard let amount, amount.isFinite, amount >= 0, amount < 1e9 else { return nil }
            if comparison == .atLeast, amount <= 0 { return nil }
            return Target(comparison, amount)
        }
        func clock() -> Target? {
            guard let minutes = timeMinutes, minutes < 24 * 60 else { return nil }
            return Target(atMost ? .atMost : .atLeast, minutes, isTime: true)
        }
        switch kind {
        case .menge, .liste: return number(.atLeast)
        case .limit: return number(.atMost)
        case .uhrzeit: return clock()
        case .appleHealth: return health == .bedtime ? clock() : number(atMost ? .atMost : .atLeast)
        default: return nil
        }
    }

    /// The goal result's target: count ≥ n, value ≥ / ≤ the value; nil for check or without a number.
    public var resultTargetValue: Target? {
        guard createsResult, resultKindValue != .check, let value = resultTarget, value.isFinite, abs(value) < 1e12 else { return nil }
        if resultKindValue == .count {
            guard value > 0 else { return nil }
            return Target(.atLeast, value.rounded())
        }
        return Target(atMost ? .atMost : .atLeast, value)
    }

    /// One line for the summary and the tracker row: "Mo, Mi, Fr", "3× pro Woche", "≥ 20 Seiten pro Tag",
    /// "≤ 2 Tassen pro Tag", "spätestens 23:00", "Apple Health · ≥ 10.000 Schritte", "Liste · 12 Bücher im Zieljahr",
    /// "Jahresergebnis · 3 Projekte", "ohne Wertung".
    public var summary: String {
        switch kind {
        case .abhaken:
            return effectiveDays.label
        case .proWoche:
            return "\(effectiveTimesPerWeek)× pro Woche"
        case .menge, .limit:
            guard let target = measureTarget else { return "\(measureTitle) \(period.label)" }
            return [TrackerDraft.label(target, unit: measureUnit), period.label].joined(separator: " ")
        case .uhrzeit:
            guard let target = measureTarget else { return "Uhrzeit" }
            return "\(atMost ? "spätestens" : "frühestens") \(Format.clock(target.value))"
        case .appleHealth:
            guard let target = measureTarget else { return "Apple Health · \(health.label)" }
            // "Schritte ≥ 10.000 Schritte" says it twice.
            let name = health.label == measureUnit ? "" : health.label + " "
            return "Apple Health · \(name)\(TrackerDraft.label(target, unit: measureUnit))"
        case .liste:
            var parts = ["Liste"]
            if let target = resultTargetValue {
                let unit = effectiveResultUnit
                parts.append("\(Format.number(target.value, decimals: 0))\(unit.isEmpty ? "" : " " + unit) im Zieljahr")
            } else {
                parts.append(ListItem.kindTitle(ListItem.kindKey(listKind)))
            }
            if createsMeasure, let target = measureTarget { parts.append("\(TrackerDraft.label(target, unit: measureUnit)) pro Tag") }
            return parts.joined(separator: " · ")
        case .jahresergebnis:
            let unit = resultUnit.trimmingCharacters(in: .whitespaces)
            switch resultKindValue {
            case .check: return "Jahresergebnis · abhaken"
            case .count:
                guard let target = resultTargetValue else { return "Jahresergebnis · zählen" }
                return "Jahresergebnis · \(Format.number(target.value, decimals: 0))\(unit.isEmpty ? "" : " " + unit)"
            case .value:
                guard let target = resultTargetValue else { return "Jahresergebnis · Zielwert" }
                return "Jahresergebnis · Zielwert \(TrackerDraft.label(target, unit: unit))"
            }
        case .optional:
            return "ohne Wertung"
        }
    }

    /// The grey line under a tracker row: the kind's word before `summary` only where the summary doesn't say the
    /// kind already ("Abhaken · Mo, Mi, Fr", "Menge · ≥ 150 min pro Woche", "Uhrzeit · spätestens 23:00"), else the
    /// summary alone ("3× pro Woche", "≤ 2 Tassen pro Tag", "Apple Health · ≥ 10.000 Schritte", "Liste · 12 Bücher im
    /// Zieljahr", "ohne Wertung"). "≥" and "≤" keep to their number (a no-break space), so a wrapped line never ends in one.
    public var rowLine: String {
        var line = summary
        switch kind {
        case .abhaken, .menge, .uhrzeit:
            if line.range(of: kind.title, options: [.caseInsensitive, .diacriticInsensitive]) == nil { line = kind.title + " · " + line }
        case .proWoche, .limit, .appleHealth, .liste, .jahresergebnis, .optional:
            break
        }
        return line.replacingOccurrences(of: "≥ ", with: "≥\u{00A0}").replacingOccurrences(of: "≤ ", with: "≤\u{00A0}")
    }

    /// "≥ 10.000 Schritte", "≤ 2 Tassen", "≤ 30 €", "≥ 7 h", "≤ 23:00".
    static func label(_ target: Target, unit: String) -> String {
        if target.isTime || Units.isTime(unit) { return target.label }
        let shown = Units.normalized(unit) == "€" ? "€" : Units.display(unit)
        return shown.isEmpty ? target.label : "\(target.label) \(shown)"
    }

    /// `atMost` when nothing says otherwise: a time "spätestens", a Health value by its type (bedtime, weight, calories
    /// at most; steps, sleep … at least), everything else "mindestens".
    static func defaultAtMost(kind: TrackerKind, healthKind: String) -> Bool {
        switch kind {
        case .uhrzeit: return true
        case .appleHealth: return healthDefaults(HealthKind(token: healthKind) ?? .steps).atMost
        default: return false
        }
    }

    /// A Health type's unit and usual target.
    static func healthDefaults(_ kind: HealthKind) -> (unit: String, amount: Double?, atMost: Bool) {
        switch kind {
        case .sleep: ("h", 7, false)
        case .bedtime: ("Uhrzeit", nil, true)
        case .bodyMass: ("kg", nil, true)
        case .protein: ("g", 100, false)
        case .energy: ("kcal", nil, true)
        case .water: ("l", 2, false)
        case .exercise: ("min", 30, false)
        case .mindful: ("min", 10, false)
        case .steps: ("Schritte", 10000, false)
        }
    }

    // MARK: Codable – tolerant (a draft from an older build, a proposal of the AI): missing fields get the defaults.

    enum CodingKeys: String, CodingKey {
        case id, title, details, kind, symbol, isOn, days, timesPerWeek, amount, unit, measureName, perWeek, time, atMost, healthKind, listKind,
             resultKind, resultTitle, resultTarget, resultUnit, resultStart
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String? { SettingJSON.text(c, key) }
        func number(_ key: CodingKeys) -> Double? {
            guard let value = ((try? c.decodeIfPresent(JSONValue.self, forKey: key)) ?? nil)?.numberValue, abs(value) < 1e12 else { return nil }
            return value
        }
        let kind = TrackerKind(token: text(.kind) ?? "")
        self.init(id: text(.id).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString, title: text(.title) ?? "", kind: kind)
        details = text(.details) ?? ""
        symbol = text(.symbol).flatMap { $0.isEmpty ? nil : $0 } ?? kind.symbol
        isOn = SettingJSON.bool(c, .isOn) ?? true
        if let raw = SettingJSON.int(c, .days) {
            days = DayMask(rawValue: raw)
        } else if let parsed = text(.days).flatMap(DayMask.parse) {
            days = parsed
        }
        if let times = SettingJSON.int(c, .timesPerWeek) { timesPerWeek = times }
        amount = number(.amount)
        unit = text(.unit) ?? ""
        measureName = text(.measureName) ?? ""
        perWeek = SettingJSON.bool(c, .perWeek) ?? false
        if let time = text(.time) { self.time = time }
        if let health = text(.healthKind) { healthKind = health }
        atMost = SettingJSON.bool(c, .atMost) ?? TrackerDraft.defaultAtMost(kind: kind, healthKind: healthKind)
        if let list = text(.listKind), !list.isEmpty { listKind = list }
        if let result = text(.resultKind) { resultKind = result }
        resultTitle = text(.resultTitle) ?? ""
        resultTarget = number(.resultTarget)
        resultUnit = text(.resultUnit) ?? ""
        resultStart = number(.resultStart)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(details, forKey: .details)
        try c.encode(kind, forKey: .kind)
        try c.encode(symbol, forKey: .symbol)
        try c.encode(isOn, forKey: .isOn)
        try c.encode(days.rawValue, forKey: .days)
        try c.encode(timesPerWeek, forKey: .timesPerWeek)
        try c.encodeIfPresent(amount, forKey: .amount)
        try c.encode(unit, forKey: .unit)
        try c.encode(measureName, forKey: .measureName)
        try c.encode(perWeek, forKey: .perWeek)
        try c.encode(time, forKey: .time)
        try c.encode(atMost, forKey: .atMost)
        try c.encode(healthKind, forKey: .healthKind)
        try c.encode(listKind, forKey: .listKind)
        try c.encode(resultKind, forKey: .resultKind)
        try c.encode(resultTitle, forKey: .resultTitle)
        try c.encodeIfPresent(resultTarget, forKey: .resultTarget)
        try c.encode(resultUnit, forKey: .resultUnit)
        try c.encodeIfPresent(resultStart, forKey: .resultStart)
    }
}
