import Foundation

// Kv12 wave 3: one week as the other person sees it – only the shared scope. Built from the same `WeekReportInput` the
// week report uses, with the same scorer (`Scorer.score` on `WeekReportInput.weekData`) and the same measure rules
// (`Measures`, `WeekReport.targetText`, `WeekReport.targetStatus`), so the partner view, the message report and the app
// show the same numbers. Item titles become "Punkt 1", "Punkt 2" … per category when item names are off (and a typed
// measure unit goes with them, only generic units stay); a day type typed by hand only travels with notes; a measure that
// reads Apple Health never carries a number (`notShared`); reflections and answers are never in it.
//
// Mark codes per day: "1" ✓, "0.5" ½, "0" ✗, "na" N/A, null open, "-" not planned that day.

/// The colour of a goal by name ("coral" … "raspberry", `GoalColors.all` in order) – a name says nothing personal and
/// survives a newer palette.
public enum ShareColors {
    public static let names = ["coral", "violet", "teal", "indigo", "amber", "pink", "slate", "green", "orange", "raspberry"]

    /// The name of goal `key`'s colour ("1" → "coral"; category keys work, too).
    public static func name(goal key: String) -> String { names[GoalColors.index(goal: key) % names.count] }

    /// The index into `GoalColors.all` of a colour name; nil for a name this build doesn't know.
    public static func index(name: String) -> Int? { names.firstIndex(of: name.lowercased()) }
}

/// How an item stood on one day in a snapshot.
public enum SharedMarkState: String, Equatable, Sendable, CaseIterable {
    case done, partial, missed, notApplicable, open, notPlanned

    /// The state of a mark code ("1", "0.5", "0", "na", nil, "-"); an unknown code reads as open.
    public init(code: String?) {
        guard let code else {
            self = .open
            return
        }
        if code == SharedItem.notPlannedCode {
            self = .notPlanned
            return
        }
        switch Mark(rawValue: code) {
        case .done: self = .done
        case .partial: self = .partial
        case .missed: self = .missed
        case .notApplicable: self = .notApplicable
        case nil: self = .open
        }
    }

    /// The mark, nil for open and not planned.
    public var mark: Mark? {
        switch self {
        case .done: .done
        case .partial: .partial
        case .missed: .missed
        case .notApplicable: .notApplicable
        case .open, .notPlanned: nil
        }
    }

    /// "✓", "½", "✗", "–", "○", "".
    public var symbol: String {
        switch self {
        case .open: "○"
        case .notPlanned: ""
        default: mark?.symbol ?? ""
        }
    }

    /// "Erledigt", "Teilweise", "Nicht erledigt", "Entfällt", "Offen", "Nicht geplant" – for VoiceOver.
    public var label: String {
        switch self {
        case .open: "Offen"
        case .notPlanned: "Nicht geplant"
        default: mark?.label ?? ""
        }
    }
}

/// An annual goal in a snapshot.
public struct SharedGoal: Codable, Equatable, Sendable {
    public var key: String
    public var name: String
    public var colorName: String
    /// The goal's week score (0–10) as the app shows it; nil while it has none.
    public var score: Double?

    public init(key: String, name: String, colorName: String, score: Double? = nil) {
        self.key = key
        self.name = name
        self.colorName = colorName
        self.score = score
    }

    enum CodingKeys: String, CodingKey { case key, name, colorName, score }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = c.shareText(.key) ?? ""
        name = c.shareText(.name) ?? ""
        colorName = c.shareText(.colorName) ?? ShareColors.name(goal: key)
        score = c.shareNumber(.score)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(key, forKey: .key)
        try c.encode(name, forKey: .name)
        try c.encode(colorName, forKey: .colorName)
        try c.encodeIfPresent(score, forKey: .score)
    }
}

/// A day of the week in a snapshot.
public struct SharedDay: Codable, Equatable, Sendable {
    public var day: DayKey
    /// "Arbeitstag", "Familientag", "Krank" …; nil when none is set.
    public var dayType: String?
    /// "Tag abschließen" was done.
    public var closed: Bool

    public init(day: DayKey, dayType: String? = nil, closed: Bool = false) {
        self.day = day
        self.dayType = dayType
        self.closed = closed
    }

    enum CodingKeys: String, CodingKey { case date, dayType, closed }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let day = c.shareDay(.date) else {
            throw DecodingError.dataCorruptedError(forKey: .date, in: c, debugDescription: "No day")
        }
        self.day = day
        dayType = c.shareText(.dayType).flatMap { $0.isEmpty ? nil : $0 }
        closed = c.shareBool(.closed) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(day.string, forKey: .date)
        try c.encodeIfPresent(dayType, forKey: .dayType)
        try c.encode(closed, forKey: .closed)
    }
}

/// An item of a category in a snapshot: its title (or "Punkt n"), a mark code per day, done and planned.
public struct SharedItem: Codable, Equatable, Sendable {
    /// The code of a day the item isn't planned on.
    public static let notPlannedCode = "-"

    public var title: String
    /// Monday … Sunday: "1", "0.5", "0", "na", nil (open), "-" (not planned that day – also, once the week is over, a
    /// day a "Nebensache", "bedingt" or "optional" item wasn't marked on: it wasn't due).
    public var marks: [String?]
    /// Points of the week's ✓ (1) and ½ (0.5); "n× pro Woche": the days with ✓ or ½, as the app counts them
    /// (`WeekContext.quotaProgress`).
    public var done: Double
    /// What was due, by the scorer's rules: "n× pro Woche": n; a fixed or progress item: the days it counts or is still
    /// open (sick, holiday, free days and N/A left out); a "Nebensache", "bedingt" or "optional" item: only the days it was
    /// marked on (0 for an untouched "Nebensache", which the score skips).
    public var planned: Int
    /// A progress item: share of its weekly target reached (1 = reached); nil for others and for one fed by Apple Health.
    public var progress: Double?
    /// "Nebensache": counts only when filled in.
    public var isSecondary: Bool

    public init(title: String, marks: [String?], done: Double, planned: Int, progress: Double? = nil, isSecondary: Bool = false) {
        self.title = title
        self.marks = marks
        self.done = done
        self.planned = planned
        self.progress = progress
        self.isSecondary = isSecondary
    }

    enum CodingKeys: String, CodingKey { case title, marks, done, planned, progress, secondary }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.shareText(.title) ?? ""
        var marks: [String?] = (c.shareValue(.marks)?.arrayValue ?? []).prefix(7).map { $0.stringValue }
        while marks.count < 7 { marks.append(nil) }
        self.marks = marks
        done = max(0, c.shareNumber(.done) ?? 0)
        planned = max(0, c.shareInt(.planned) ?? 0)
        progress = c.shareNumber(.progress).map { max(0, $0) }
        isSecondary = c.shareBool(.secondary) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        try c.encode(marks, forKey: .marks)
        try c.encode(done, forKey: .done)
        try c.encode(planned, forKey: .planned)
        try c.encodeIfPresent(progress, forKey: .progress)
        if isSecondary { try c.encode(true, forKey: .secondary) }
    }

    /// The state on the day at `index` (0 = Monday).
    public func state(at index: Int) -> SharedMarkState {
        guard marks.indices.contains(index) else { return .notPlanned }
        return SharedMarkState(code: marks[index])
    }

    /// The seven days' states, Monday first.
    public var states: [SharedMarkState] { (0..<7).map { state(at: $0) } }

    /// "4 von 5", "2,5 von 3".
    public var countText: String { "\(Format.number(done, decimals: 1)) von \(planned)" }
}

/// A measure in a snapshot: target and actual as text, as the app shows them – never a number from Apple Health.
public struct SharedMeasure: Codable, Equatable, Sendable {
    public var name: String
    public var unit: String
    /// "tag" or "woche".
    public var period: String
    /// "≥ 8 PH", "≤ 23:00 pro Tag"; nil without a target.
    public var targetText: String?
    /// "6 PH", "Ø 7,5 h"; nil when nothing is recorded.
    public var actualText: String?
    /// "erreicht", "hinter dem Plan", "an 3 von 5 Tagen" …; nil without a target.
    public var statusText: String?
    /// A weekly target reached; nil for daily targets, without a target or a value.
    public var met: Bool?
    /// From Apple Health: no numbers, `ShareTexts.healthNotShared`.
    public var notShared: Bool

    public init(name: String, unit: String, period: String, targetText: String? = nil, actualText: String? = nil, statusText: String? = nil,
                met: Bool? = nil, notShared: Bool = false) {
        self.name = name
        self.unit = unit
        self.period = period
        self.targetText = targetText
        self.actualText = actualText
        self.statusText = statusText
        self.met = met
        self.notShared = notShared
    }

    enum CodingKeys: String, CodingKey { case name, unit, period, target, actual, status, met, notShared }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.shareText(.name) ?? ""
        unit = c.shareText(.unit) ?? ""
        period = c.shareText(.period) ?? TargetPeriod.day.rawValue
        notShared = c.shareBool(.notShared) ?? false
        // A Health measure never shows numbers, whatever a record says.
        targetText = notShared ? nil : c.shareText(.target)
        actualText = notShared ? nil : c.shareText(.actual)
        statusText = notShared ? nil : c.shareText(.status)
        met = notShared ? nil : c.shareBool(.met)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(unit, forKey: .unit)
        try c.encode(period, forKey: .period)
        try c.encodeIfPresent(targetText, forKey: .target)
        try c.encodeIfPresent(actualText, forKey: .actual)
        try c.encodeIfPresent(statusText, forKey: .status)
        try c.encodeIfPresent(met, forKey: .met)
        if notShared { try c.encode(true, forKey: .notShared) }
    }

    /// "6 PH (Ziel ≥ 8 PH – hinter dem Plan)", "aus Apple Health – nicht geteilt", "nicht erfasst".
    public var line: String {
        if notShared { return ShareTexts.healthNotShared }
        var text = actualText ?? "nicht erfasst"
        var details: [String] = []
        if let targetText { details.append("Ziel \(targetText)") }
        if let statusText, !statusText.isEmpty { details.append(statusText) }
        if !details.isEmpty { text += " (" + details.joined(separator: " – ") + ")" }
        return text
    }
}

/// A category in a snapshot.
public struct SharedCategory: Codable, Equatable, Sendable {
    public var key: String
    public var goalKey: String
    public var name: String
    public var colorName: String
    /// The category's week score (0–10); nil while it has none.
    public var score: Double?
    public var items: [SharedItem]
    public var measures: [SharedMeasure]
    /// The notes of the week's marks ("Di · Punkt 2: …"), only when notes are shared.
    public var note: String?

    public init(key: String, goalKey: String, name: String, colorName: String, score: Double? = nil, items: [SharedItem] = [],
                measures: [SharedMeasure] = [], note: String? = nil) {
        self.key = key
        self.goalKey = goalKey
        self.name = name
        self.colorName = colorName
        self.score = score
        self.items = items
        self.measures = measures
        self.note = note
    }

    enum CodingKeys: String, CodingKey { case key, goalKey, name, colorName, score, items, measures, note }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = c.shareText(.key) ?? ""
        goalKey = c.shareText(.goalKey) ?? ""
        name = c.shareText(.name) ?? ""
        colorName = c.shareText(.colorName) ?? ShareColors.name(goal: goalKey)
        score = c.shareNumber(.score)
        items = c.shareList(SharedItem.self, .items)
        measures = c.shareList(SharedMeasure.self, .measures)
        note = c.shareText(.note).flatMap { $0.isEmpty ? nil : $0 }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(key, forKey: .key)
        try c.encode(goalKey, forKey: .goalKey)
        try c.encode(name, forKey: .name)
        try c.encode(colorName, forKey: .colorName)
        try c.encodeIfPresent(score, forKey: .score)
        try c.encode(items, forKey: .items)
        try c.encode(measures, forKey: .measures)
        try c.encodeIfPresent(note, forKey: .note)
    }

    /// "1.2 Training" – the key in front when there is one.
    public var label: String { key.isEmpty ? name : "\(key) \(name)" }
}

/// A day's note in a snapshot.
public struct SharedDayNote: Codable, Equatable, Sendable {
    public var day: DayKey
    public var text: String

    public init(day: DayKey, text: String) {
        self.day = day
        self.text = text
    }

    enum CodingKeys: String, CodingKey { case date, text }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let day = c.shareDay(.date) else {
            throw DecodingError.dataCorruptedError(forKey: .date, in: c, debugDescription: "No day")
        }
        self.day = day
        text = c.shareText(.text) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(day.string, forKey: .date)
        try c.encode(text, forKey: .text)
    }
}

/// One week of a share (`now`, `week-<key>`), payload `v: 1`.
public struct SharedWeekSnapshot: SharePayload, Equatable {
    public static let version = 1

    public var v: Int
    public var ownerName: String
    public var week: WeekKey
    /// "KW52 · 21.–27. Dez."
    public var title: String
    public var generatedAt: Date
    /// The owner's day when it was made – days after it are still to come.
    public var asOf: DayKey
    public var isClosed: Bool
    /// Every planned day was sick or on holiday: no score on purpose.
    public var isExcused: Bool
    /// The week's score (0–10) as the app shows it – of the shared goals when only some are shared; nil while none.
    public var score: Double?
    /// Every annual goal is shared (the score is the app's week score).
    public var allGoals: Bool
    public var goals: [SharedGoal]
    /// Monday … Sunday.
    public var days: [SharedDay]
    public var categories: [SharedCategory]
    /// Measures without a shared category (only when every goal is shared).
    public var measures: [SharedMeasure]
    /// The week's motto (only with notes).
    public var weekNote: String?
    /// The days' notes (only with notes).
    public var dayNotes: [SharedDayNote]?
    /// The week's power-hours in the shared categories (only with PH totals).
    public var workTotal: Double?
    /// Too large for a record: notes and some items were left out.
    public var truncated: Bool

    public init(v: Int = SharedWeekSnapshot.version, ownerName: String, week: WeekKey, title: String? = nil, generatedAt: Date,
                asOf: DayKey? = nil, isClosed: Bool = false, isExcused: Bool = false, score: Double? = nil, allGoals: Bool = true,
                goals: [SharedGoal] = [], days: [SharedDay]? = nil, categories: [SharedCategory] = [], measures: [SharedMeasure] = [],
                weekNote: String? = nil, dayNotes: [SharedDayNote]? = nil, workTotal: Double? = nil, truncated: Bool = false) {
        self.v = v
        self.ownerName = ownerName
        self.week = week
        self.title = title ?? SharedWeekSnapshot.title(week)
        self.generatedAt = generatedAt
        self.asOf = asOf ?? week.sunday
        self.isClosed = isClosed
        self.isExcused = isExcused
        self.score = score
        self.allGoals = allGoals
        self.goals = goals
        self.days = days ?? week.days.map { SharedDay(day: $0) }
        self.categories = categories
        self.measures = measures
        self.weekNote = weekNote
        self.dayNotes = dayNotes
        self.workTotal = workTotal
        self.truncated = truncated
    }

    enum CodingKeys: String, CodingKey {
        case v, ownerName, week, title, generatedAt, asOf, isClosed, isExcused, score, allGoals, goals, days, categories, measures,
             weekNote, dayNotes, workTotal, truncated
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let week = c.shareWeek(.week) else {
            throw DecodingError.dataCorruptedError(forKey: .week, in: c, debugDescription: "No week")
        }
        v = c.shareInt(.v) ?? 1
        self.week = week
        ownerName = c.shareText(.ownerName) ?? ""
        title = c.shareText(.title) ?? SharedWeekSnapshot.title(week)
        generatedAt = c.shareDate(.generatedAt) ?? Date(timeIntervalSince1970: 0)
        asOf = c.shareDay(.asOf) ?? week.sunday
        isClosed = c.shareBool(.isClosed) ?? false
        isExcused = c.shareBool(.isExcused) ?? false
        score = c.shareNumber(.score)
        allGoals = c.shareBool(.allGoals) ?? true
        goals = c.shareList(SharedGoal.self, .goals)
        let read = c.shareList(SharedDay.self, .days).filter { week.contains($0.day) }
        days = week.days.map { day in read.first { $0.day == day } ?? SharedDay(day: day) }
        categories = c.shareList(SharedCategory.self, .categories)
        measures = c.shareList(SharedMeasure.self, .measures)
        weekNote = c.shareText(.weekNote).flatMap { $0.isEmpty ? nil : $0 }
        let notes = c.shareList(SharedDayNote.self, .dayNotes)
        dayNotes = notes.isEmpty ? nil : notes
        workTotal = c.shareNumber(.workTotal)
        truncated = c.shareBool(.truncated) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(SharedWeekSnapshot.version, forKey: .v)
        try c.encode(ownerName, forKey: .ownerName)
        try c.encode(week.string, forKey: .week)
        try c.encode(title, forKey: .title)
        try c.encode(generatedAt, forKey: .generatedAt)
        try c.encode(asOf.string, forKey: .asOf)
        try c.encode(isClosed, forKey: .isClosed)
        try c.encode(isExcused, forKey: .isExcused)
        try c.encodeIfPresent(score, forKey: .score)
        try c.encode(allGoals, forKey: .allGoals)
        try c.encode(goals, forKey: .goals)
        try c.encode(days, forKey: .days)
        try c.encode(categories, forKey: .categories)
        try c.encode(measures, forKey: .measures)
        try c.encodeIfPresent(weekNote, forKey: .weekNote)
        try c.encodeIfPresent(dayNotes, forKey: .dayNotes)
        try c.encodeIfPresent(workTotal, forKey: .workTotal)
        try c.encode(truncated, forKey: .truncated)
    }

    /// "KW52 · 21.–27. Dez."
    public static func title(_ week: WeekKey) -> String { "\(week.label) · \(week.rangeLabel)" }

    /// The categories of goal `key`, in order.
    public func categories(ofGoal key: String) -> [SharedCategory] { categories.filter { $0.goalKey == key } }
}

// MARK: - Building a snapshot

extension SharedWeekSnapshot {
    /// The week as the other person sees it: only the goals of `scope`, the app's scoring, measures without Apple Health
    /// numbers, notes and PH totals only when shared, item (and measure) titles only with `itemNames`.
    /// - Parameters:
    ///   - input: the week's report input – the same the week report and the PDF are built from.
    ///   - storedScore: the stored score of a frozen closed week (`WeekContext.shownScore`); used when every goal is shared.
    ///   - storedGoalScores: the stored goal scores of a frozen closed week; empty: the live ones.
    ///   - maxBytes: the payload's limit – notes, then items, are left out beyond it (`truncated`).
    public static func make(input: WeekReportInput, scope: ShareScope, ownerName: String, now: Date, storedScore: Double? = nil,
                            storedGoalScores: [String: Double] = [:], maxBytes: Int = ShareCodec.maxPayloadBytes) -> SharedWeekSnapshot {
        let week = input.week.week
        let data = input.weekData
        let score = Scorer.score(data)
        let goals = input.goals.sortedByNumber().filter { scope.includes(goal: $0.key) }
        let goalKeys = Set(goals.map(\.key))
        let categories = input.categories.sortedByKey().filter { scope.allGoals || goalKeys.contains($0.goalKey) }
        let categoryKeys = Set(categories.map(\.key))

        // The week's score as the app shows it; for a selection the same scorer over the shared goals only (equally
        // weighted, as in the app). A frozen closed week: what it stored – for a selection the mean of the stored scores
        // of the shared goals, the goal scores this snapshot shows.
        let frozen = !storedGoalScores.isEmpty
        let storedMean: Double? = {
            let stored = goals.compactMap { storedGoalScores[$0.key] }
            return stored.isEmpty ? nil : stored.reduce(0, +) / Double(stored.count)
        }()
        var overall: Double?
        if scope.allGoals {
            overall = storedScore ?? (score.isExcused ? nil : (frozen ? storedMean : score.overall))
        } else if !goals.isEmpty {
            var shared = data
            shared.goals = goals
            let partial = Scorer.score(shared)
            overall = partial.isExcused ? nil : (frozen ? storedMean : partial.overall)
        }

        let healthCodes = Set(input.measures.filter(isHealthBacked).map(\.code))
        let items = input.items.sortedForSheet()
        let measures = input.measures.sorted { ($0.position, $0.code) < ($1.position, $1.code) }
            .filter { scope.measures && (!$0.isWork || scope.workTotals) }

        var sharedCategories: [SharedCategory] = []
        for category in categories {
            let own = items.filter { $0.categoryKey == category.key }
            var titles: [String: String] = [:]
            let sharedItems = own.enumerated().map { index, item -> SharedItem in
                let title = scope.itemNames ? clean(item.title, fallback: "Punkt \(index + 1)") : "Punkt \(index + 1)"
                titles[item.code] = title
                return sharedItem(item, title: title, data: data, healthCodes: healthCodes)
            }
            let ownMeasures = measures.filter { $0.categoryKey == category.key }.enumerated().map { index, measure in
                sharedMeasure(measure, name: scope.itemNames ? clean(measure.title, fallback: "Messwert \(index + 1)") : "Messwert \(index + 1)",
                              unit: sharedUnit(measure.unit, scope: scope), input: input, data: data)
            }
            let note: String? = scope.notes ? markNotes(input, items: own, titles: titles) : nil
            sharedCategories.append(SharedCategory(key: category.key, goalKey: category.goalKey, name: clean(category.title, fallback: category.key),
                                                   colorName: ShareColors.name(goal: category.goalKey.isEmpty ? category.key : category.goalKey),
                                                   score: score.categoryWeek[category.key], items: sharedItems, measures: ownMeasures,
                                                   note: note))
        }

        // Measures of no shared category: only when every goal is shared (a selection never shows them).
        var loose: [SharedMeasure] = []
        if scope.allGoals {
            let looseMeasures = measures.filter { !categoryKeys.contains($0.categoryKey) }
            loose = looseMeasures.enumerated().map { index, measure in
                sharedMeasure(measure, name: scope.itemNames ? clean(measure.title, fallback: "Messwert \(index + 1)") : "Messwert \(index + 1)",
                              unit: sharedUnit(measure.unit, scope: scope), input: input, data: data)
            }
        }

        let sharedGoals = goals.map { goal in
            SharedGoal(key: goal.key, name: clean(goal.title, fallback: "Ziel \(goal.key)"), colorName: ShareColors.name(goal: goal.key),
                       score: storedGoalScores.isEmpty ? score.goalWeek[goal.key]?.score : storedGoalScores[goal.key])
        }

        let days = week.days.map { day -> SharedDay in
            let type = input.days.first { $0.day == day }?.dayType ?? ""
            return SharedDay(day: day, dayType: sharedDayType(type, scope: scope), closed: input.closedDays.contains(day))
        }

        var weekNote: String?
        var dayNotes: [SharedDayNote]?
        if scope.notes {
            let motto = input.week.title.trimmingCharacters(in: .whitespacesAndNewlines)
            weekNote = motto.isEmpty ? nil : ShareClamp.text(motto, limit: 2000)
            let notes = week.days.compactMap { day -> SharedDayNote? in
                let text = input.days.first { $0.day == day }?.note.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return text.isEmpty ? nil : SharedDayNote(day: day, text: ShareClamp.text(text, limit: 2000))
            }
            dayNotes = notes.isEmpty ? nil : notes
        }

        var workTotal: Double?
        if scope.workTotals {
            let blocks = scope.allGoals ? input.work : input.work.filter { categoryKeys.contains($0.categoryKey) }
            workTotal = WorkTotals(blocks).powerHours
        }

        let snapshot = SharedWeekSnapshot(ownerName: ShareInvite.cleanName(ownerName), week: week, generatedAt: now, asOf: input.today,
                                          isClosed: input.isClosed, isExcused: score.isExcused, score: overall, allGoals: scope.allGoals,
                                          goals: sharedGoals, days: days, categories: sharedCategories, measures: loose,
                                          weekNote: weekNote, dayNotes: dayNotes, workTotal: workTotal)
        return snapshot.fitted(maxBytes: maxBytes)
    }

    /// A measure that reads Apple Health (`health:…`, also a kind this build doesn't know yet).
    public static func isHealthBacked(_ measure: MeasureRecord) -> Bool {
        if measure.isHealth { return true }
        let raw = measure.source.raw.lowercased()
        return raw.hasPrefix("health:") || raw.hasPrefix("gesundheit:")
    }

    /// The code of `item` on `day`: the mark that counts (`WeekData.mark` – N/A on sick, holiday and free days, derived for
    /// progress items), nil while open, "-" on a day it isn't planned.
    public static func markCode(_ item: ItemRecord, on day: DayKey, data: WeekData) -> String? {
        if let mark = data.mark(item, on: day) { return mark.rawValue }
        return item.applies(on: day) ? nil : SharedItem.notPlannedCode
    }

    /// The item with its codes and counts by the scorer's rules (`SharedItem.planned`): an untouched "Nebensache" is due
    /// nowhere, a "bedingt" or "optional" item only where it was marked – once the week is over their unmarked days are
    /// "-", not open.
    static func sharedItem(_ item: ItemRecord, title: String, data: WeekData, healthCodes: Set<String>) -> SharedItem {
        let days = data.week.days
        let untouched = Scorer.isUntouchedSecondary(item, data: data)
        // Not due on a day by itself: counts only once marked.
        let onlyWhenMarked = item.secondary || item.schedule == .conditional || item.schedule == .optional
        let notDueWhenBlank = untouched || onlyWhenMarked && item.schedule.weeklyTarget == nil
        let marks = days.map { day -> String? in
            let code = markCode(item, on: day, data: data)
            return code == nil && data.isComplete && notDueWhenBlank ? SharedItem.notPlannedCode : code
        }
        let counted = days.filter { data.mark(item, on: $0)?.counts == true }
        let done: Double
        let planned: Int
        if let target = item.schedule.weeklyTarget {
            // As the app counts a quota (`WeekContext.quotaProgress`): the days with ✓ or ½.
            done = Double(days.filter { data.mark(item, on: $0) == .done || data.mark(item, on: $0) == .partial }.count)
            planned = untouched ? 0 : target
        } else {
            done = counted.reduce(0.0) { sum, day in sum + max(0, data.mark(item, on: day)?.points ?? 0) }
            if onlyWhenMarked {
                planned = counted.count
            } else {
                // Fixed and progress items: the days that count, and the due days still open.
                planned = days.filter { day in
                    data.mark(item, on: day)?.counts == true || data.applies(item, on: day) && data.mark(item, on: day) == nil
                }.count
            }
        }
        var progress: Double?
        if item.schedule == .progress, !healthCodes.contains(item.measure), let ratio = data.progress[item.code], ratio.isFinite {
            progress = max(0, ratio)
        }
        return SharedItem(title: title, marks: marks, done: done, planned: planned, progress: progress, isSecondary: item.secondary)
    }

    /// A measure as the week report shows it (`WeekReport.markdown`'s "Messwerte"): a weekly total with the target as it
    /// counts this week and the same status word; a daily measure's average and on how many days its target was met.
    /// - Parameter unit: the unit as shared (`sharedUnit`) – every text is built with it.
    static func sharedMeasure(_ measure: MeasureRecord, name: String, unit: String, input: WeekReportInput, data: WeekData) -> SharedMeasure {
        let period = measure.period.rawValue
        if isHealthBacked(measure) { return SharedMeasure(name: name, unit: unit, period: period, notShared: true) }
        let week = input.week.week
        let value = Measures.weekValue(measure, days: week.days, entries: input.entries, work: input.work)
        var result = SharedMeasure(name: name, unit: unit, period: period)
        if measure.period == .week || measure.aggregation == .sum && measure.target == nil {
            result.actualText = value.map { Format.measure($0, unit: unit) }
            guard let target = measure.target, measure.period == .week else { return result }
            let share = Measures.targetShare(for: measure, week: week, excused: data.excusedDays, workFree: data.workFreeDays,
                                             workCategories: data.workCategories)
            if share <= 1e-9 {
                result.targetText = withUnit(WeekReport.targetText(target, unit: unit), unit: unit)
                result.statusText = "nicht bewertet – alle Tage krank/Urlaub"
                return result
            }
            let effective = Measures.effectiveTarget(target, share: share)
            result.targetText = withUnit(WeekReport.targetText(effective, unit: unit), unit: unit)
                + (effective == target ? "" : " (anteilig wegen krank/Urlaub)")
            if let value {
                result.statusText = WeekReport.targetStatus(measure, target: effective, value: value, input: input, data: data)
                result.met = effective.isMet(value)
            }
            return result
        }
        let recordedDays = week.days.filter { Measures.dayValue(measure, on: $0, entries: input.entries, work: input.work) != nil }
        if let value {
            let average = measure.aggregation == .sum ? value / Double(max(1, recordedDays.count)) : value
            result.actualText = "Ø " + Format.measure(average, unit: unit)
        }
        if let target = measure.target {
            result.targetText = withUnit(target.label, unit: unit) + " pro Tag"
            let met = recordedDays.filter {
                Measures.isMet(measure, value: Measures.dayValue(measure, on: $0, entries: input.entries, work: input.work)) == true
            }.count
            result.statusText = recordedDays.isEmpty ? nil : "an \(met) von \(Format.count(recordedDays.count, "Tag", "Tagen"))"
        }
        return result
    }

    /// "≥ 8" + " PH"; times and units without a display keep the text as it is.
    static func withUnit(_ text: String, unit: String) -> String {
        guard !Units.isTime(unit) else { return text }
        let shown = Units.display(unit)
        guard !shown.isEmpty, !text.hasSuffix(shown) else { return text }
        return "\(text) \(shown)"
    }

    /// Units that say how something is counted, never what it is ("PH", "h", "kg", "Seiten" …) – by `Units.normalized`.
    public static let genericUnits: Set<String> = ["ph", "h", "min", "uhrzeit", "€", "kg", "g", "l", "ml", "km", "m", "kcal", "stück",
                                                   "seiten", "schritte", "%"]

    /// The unit as shared: as it is with item names; without them only a generic unit (`genericUnits`) – a typed unit
    /// ("Tassen Kaffee") would name what "Messwert 1" is, so it becomes "" and only the numbers show.
    static func sharedUnit(_ unit: String, scope: ShareScope) -> String {
        if scope.itemNames { return unit }
        return genericUnits.contains(Units.normalized(unit)) ? unit.trimmingCharacters(in: .whitespaces) : ""
    }

    /// A day type as shared: with notes the type as typed (at most 40 characters); without notes only a preset
    /// ("Arbeitstag", "Krank" …) – a type typed by hand may name an appointment or a person, so it shows as the preset it
    /// counts as ("Krank", "Urlaub", "Frei") or not at all.
    static func sharedDayType(_ type: String, scope: ShareScope) -> String? {
        let clean = WeekPlanningText.clean(type)
        guard !clean.isEmpty else { return nil }
        if scope.notes { return ShareClamp.text(clean, limit: 40) }
        if let preset = DayTypes.presets.first(where: { $0.lowercased() == clean.lowercased() }) { return preset }
        let lower = clean.lowercased()
        if lower.contains("krank") { return "Krank" }
        if lower.contains("urlaub") { return "Urlaub" }
        if DayTypes.isWorkFree(clean) { return "Frei" }
        return nil
    }

    /// The notes of the category's marks, one line each: "Di · Punkt 2: Knie tat weh".
    static func markNotes(_ input: WeekReportInput, items: [ItemRecord], titles: [String: String]) -> String? {
        let order = Dictionary(items.enumerated().map { ($0.element.code, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let notes = input.marks.filter { order[$0.itemCode] != nil && !$0.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { ($0.day, order[$0.itemCode] ?? 0) < ($1.day, order[$1.itemCode] ?? 0) }
        guard !notes.isEmpty else { return nil }
        let lines = notes.map { mark in
            "\(mark.day.weekday.short) · \(titles[mark.itemCode] ?? "Punkt"): \(WeekPlanningText.clean(mark.note))"
        }
        return ShareClamp.text(lines.joined(separator: "\n"), limit: 4000)
    }

    static func clean(_ text: String, fallback: String) -> String {
        let clean = ShareClamp.text(WeekPlanningText.clean(text), limit: 200)
        return clean.isEmpty ? fallback : clean
    }
}

// MARK: - The size limit

extension SharedWeekSnapshot {
    /// The JSON's size in bytes (`Int.max` when it can't be written).
    public var byteCount: Int { (try? jsonData().count) ?? Int.max }

    /// The snapshot within `maxBytes` of JSON: as it is when it fits; otherwise without notes, then without the last
    /// items of the largest categories, then without the measures (loose ones first, then the categories' from the end),
    /// then without categories and goals from the end – `truncated` set. Every round removes something, so it ends; only
    /// a snapshot whose head alone is too large stays over the limit (`ShareCodec` refuses it then).
    public func fitted(maxBytes: Int = ShareCodec.maxPayloadBytes) -> SharedWeekSnapshot {
        var size = byteCount
        guard size > maxBytes else { return self }
        var copy = self
        copy.truncated = true
        copy.weekNote = nil
        copy.dayNotes = nil
        for index in copy.categories.indices { copy.categories[index].note = nil }
        size = copy.byteCount
        while size > maxBytes {
            // About as many bytes as are too many go per round (each element's own size estimated), at least one element.
            var excess = size - maxBytes
            if copy.categories.contains(where: { !$0.items.isEmpty }) {
                // Items first: always from the category with the most, from its end.
                while excess > 0, let index = copy.categories.indices.max(by: { copy.categories[$0].items.count < copy.categories[$1].items.count }),
                      let last = copy.categories[index].items.last {
                    copy.categories[index].items.removeLast()
                    excess -= SharedWeekSnapshot.size(of: last) + 1
                }
            } else if !copy.measures.isEmpty {
                while excess > 0, let last = copy.measures.last {
                    copy.measures.removeLast()
                    excess -= SharedWeekSnapshot.size(of: last) + 1
                }
            } else if copy.categories.contains(where: { !$0.measures.isEmpty }) {
                while excess > 0, let index = copy.categories.lastIndex(where: { !$0.measures.isEmpty }),
                      let last = copy.categories[index].measures.last {
                    copy.categories[index].measures.removeLast()
                    excess -= SharedWeekSnapshot.size(of: last) + 1
                }
            } else if !copy.categories.isEmpty {
                while excess > 0, let last = copy.categories.last {
                    copy.categories.removeLast()
                    excess -= SharedWeekSnapshot.size(of: last) + 1
                }
            } else if !copy.goals.isEmpty {
                while excess > 0, let last = copy.goals.last {
                    copy.goals.removeLast()
                    excess -= SharedWeekSnapshot.size(of: last) + 1
                }
            } else {
                break
            }
            size = copy.byteCount
        }
        return copy
    }

    static func size<T: Encodable>(of value: T) -> Int {
        (try? SharePayloadJSON.encode(value).count) ?? 0
    }
}
