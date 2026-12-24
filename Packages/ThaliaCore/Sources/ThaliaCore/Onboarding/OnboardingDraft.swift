import Foundation

// Kv12 wave 2 – what "Thalia einrichten" collects (spec "Core" 4). Device-only while it is being edited (the app keeps it
// in UserDefaults or a file, saved on every change) – never synced. Nothing is written until the summary step builds the
// plan (`OnboardingBuilder.document`) and the records (`OnboardingBuilder.records`).

/// The onboarding's draft: who, the goal year, goals with categories and trackers, the week's basics, how to plan.
public struct OnboardingDraft: Codable, Equatable, Sendable {
    /// At most this many goals.
    public static let maxGoals = 12
    /// The motto when none is given (without one the app would show its built-in default).
    public static let defaultMotto = "Schritt für Schritt zu meinen Zielen."

    /// A category with its trackers.
    public struct Category: Codable, Equatable, Hashable, Identifiable, Sendable {
        public var id: String
        public var title: String
        /// Its items and power-hours count as work (only on work days).
        public var isWork: Bool
        /// With power-hours on and a work category: a weekly target in PH – a measure from the work blocks with its
        /// progress item ("An Fokus gearbeitet"); nil = none.
        public var powerHoursPerWeek: Double?
        public var trackers: [TrackerDraft]

        public init(id: String = UUID().uuidString, title: String, isWork: Bool = false, powerHoursPerWeek: Double? = nil,
                    trackers: [TrackerDraft] = []) {
            self.id = id
            self.title = title
            self.isWork = isWork
            self.powerHoursPerWeek = powerHoursPerWeek
            self.trackers = trackers
        }

        enum CodingKeys: String, CodingKey { case id, title, isWork, powerHoursPerWeek, trackers }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(id: SettingJSON.text(c, .id).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString, title: SettingJSON.text(c, .title) ?? "")
            isWork = SettingJSON.bool(c, .isWork) ?? false
            powerHoursPerWeek = ((try? c.decodeIfPresent(JSONValue.self, forKey: .powerHoursPerWeek)) ?? nil)?.numberValue
            trackers = (try? c.decodeIfPresent([TrackerDraft].self, forKey: .trackers)) ?? []
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(title, forKey: .title)
            try c.encode(isWork, forKey: .isWork)
            try c.encodeIfPresent(powerHoursPerWeek, forKey: .powerHoursPerWeek)
            try c.encode(trackers, forKey: .trackers)
        }

        /// The trackers that will be created: chosen, with a title.
        public var chosenTrackers: [TrackerDraft] {
            trackers.filter { $0.isOn && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    /// A goal with its categories.
    public struct Goal: Codable, Equatable, Hashable, Identifiable, Sendable {
        public var id: String
        public var title: String
        /// "Absicht und Ergebnisziel" – the goal's description.
        public var intent: String
        /// SF Symbol name.
        public var symbol: String
        /// The starter template it came from (`StarterGoal.id`); nil for an own goal.
        public var starterID: String?
        public var categories: [Category]

        public init(id: String = UUID().uuidString, title: String, intent: String = "", symbol: String = "target", starterID: String? = nil,
                    categories: [Category] = []) {
            self.id = id
            self.title = title
            self.intent = intent
            self.symbol = symbol
            self.starterID = starterID
            self.categories = categories
        }

        enum CodingKeys: String, CodingKey { case id, title, intent, symbol, starterID, categories }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(id: SettingJSON.text(c, .id).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString, title: SettingJSON.text(c, .title) ?? "")
            intent = SettingJSON.text(c, .intent) ?? ""
            symbol = SettingJSON.text(c, .symbol).flatMap { $0.isEmpty ? nil : $0 } ?? "target"
            starterID = SettingJSON.text(c, .starterID).flatMap { $0.isEmpty ? nil : $0 }
            categories = (try? c.decodeIfPresent([Category].self, forKey: .categories)) ?? []
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(title, forKey: .title)
            try c.encode(intent, forKey: .intent)
            try c.encode(symbol, forKey: .symbol)
            try c.encodeIfPresent(starterID, forKey: .starterID)
            try c.encode(categories, forKey: .categories)
        }

        /// Every chosen tracker of its categories.
        public var chosenTrackers: [TrackerDraft] { categories.flatMap(\.chosenTrackers) }
    }

    /// Namespace of the ids the builder derives (results, plan basis sections) – one per draft, so two runs never share one.
    public var id: String
    /// The display name ("Über dich", optional).
    public var name: String
    public var goalYearStart: DayKey
    public var goalYearEnd: DayKey
    public var reviewWeek: WeekKey
    /// Optional; empty → `defaultMotto` when built.
    public var motto: String
    public var goals: [Goal]
    /// The work days ("Deine Woche"); empty = no fixed work days (no day types are set).
    public var workDays: DayMask
    /// Fixed weekly rules in own words – each a plan basis section of kind "regel".
    public var weeklyRules: [String]
    /// "Arbeit in Power-Hours zählen".
    public var usesPowerHours: Bool
    public var powerHourMinutes: Int
    /// The goal (`Goal.id`) whose first category gets the "Ausgaben" measure; nil = no spending tracking.
    public var spendingGoalID: String?
    public var planningMethod: ThaliaProfile.PlanningMethod
    public var chatTarget: ThaliaProfile.ChatTarget
    /// For `chatTarget == .other`.
    public var chatName: String
    public var chatURL: String
    /// The step the person was on (0 = Willkommen), so a reopened onboarding continues there.
    public var step: Int

    public init(id: String = UUID().uuidString, name: String = "", goalYearStart: DayKey, goalYearEnd: DayKey, reviewWeek: WeekKey,
                motto: String = "", goals: [Goal] = [], workDays: DayMask = .workdays, weeklyRules: [String] = [], usesPowerHours: Bool = false,
                powerHourMinutes: Int = PowerHour.minutes, spendingGoalID: String? = nil, planningMethod: ThaliaProfile.PlanningMethod = .prompt,
                chatTarget: ThaliaProfile.ChatTarget = .chatGPT, chatName: String = "", chatURL: String = "", step: Int = 0) {
        self.id = id
        self.name = name
        self.goalYearStart = goalYearStart
        self.goalYearEnd = goalYearEnd
        self.reviewWeek = reviewWeek
        self.motto = motto
        self.goals = goals
        self.workDays = workDays
        self.weeklyRules = weeklyRules
        self.usesPowerHours = usesPowerHours
        self.powerHourMinutes = powerHourMinutes
        self.spendingGoalID = spendingGoalID
        self.planningMethod = planningMethod
        self.chatTarget = chatTarget
        self.chatName = chatName
        self.chatURL = chatURL
        self.step = step
    }

    /// A fresh draft on `today`: the goal year from the first day of this month to one year later minus a day, the review
    /// 3 weeks before the end, work days Mo–Fr, no goals yet.
    public init(today: DayKey, id: String = UUID().uuidString) {
        let year = OnboardingDraft.defaultGoalYear(today: today)
        self.init(id: id, goalYearStart: year.start, goalYearEnd: year.end, reviewWeek: year.review)
    }

    /// The default goal year on `today`: 1st of this month … the day before the same date a year later; review week 3
    /// weeks before the end's week.
    public static func defaultGoalYear(today: DayKey) -> (start: DayKey, end: DayKey, review: WeekKey) {
        let start = DayKey(year: today.year, month: today.month, day: 1)
        let end = DayKey(year: today.year + 1, month: today.month, day: 1).adding(days: -1)
        return (start, end, end.week.adding(weeks: -3))
    }

    // MARK: Editing

    /// Another goal fits (at most 12).
    public var canAddGoal: Bool { goals.count < OnboardingDraft.maxGoals }

    /// A goal from `starter` is in the draft.
    public func contains(_ starter: StarterGoal) -> Bool { goals.contains { $0.starterID == starter.id } }

    /// Adds a goal from the template (its suggestions as they start); false when 12 goals are there already.
    @discardableResult
    public mutating func add(_ starter: StarterGoal) -> Bool {
        guard canAddGoal else { return false }
        goals.append(starter.goalDraft())
        return true
    }

    /// The starter card was tapped: removes its goal(s) when chosen, else adds it (false when it doesn't fit).
    @discardableResult
    public mutating func toggle(_ starter: StarterGoal) -> Bool {
        if contains(starter) {
            for goal in goals where goal.starterID == starter.id { removeGoal(id: goal.id) }
            return true
        }
        return add(starter)
    }

    /// "Eigenes Ziel": a goal with one category of the same title; nil when 12 goals are there already.
    @discardableResult
    public mutating func addGoal(title: String, intent: String = "") -> Goal? {
        guard canAddGoal else { return nil }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let goal = Goal(title: trimmed, intent: intent, categories: [Category(title: trimmed)])
        goals.append(goal)
        return goal
    }

    /// Removes a goal (and the spending choice when it was that goal).
    public mutating func removeGoal(id: String) {
        goals.removeAll { $0.id == id }
        if spendingGoalID == id { spendingGoalID = nil }
    }

    /// The goal year as the app keeps it (start ≤ end; the motto or `defaultMotto`).
    public var goalPeriod: GoalPeriod {
        let start = min(goalYearStart, goalYearEnd)
        let end = max(goalYearStart, goalYearEnd)
        let motto = self.motto.trimmingCharacters(in: .whitespacesAndNewlines)
        return GoalPeriod(start: start, end: end, reviewWeek: reviewWeek, motto: motto.isEmpty ? OnboardingDraft.defaultMotto : motto)
    }

    /// Goals with a title (at most 12) – what is built.
    public var liveGoals: [Goal] {
        Array(goals.filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.prefix(OnboardingDraft.maxGoals))
    }

    /// Chosen trackers of every goal that is built.
    public var chosenTrackerCount: Int { liveGoals.reduce(0) { $0 + $1.chosenTrackers.count } }

    /// Weekly rules with text.
    public var liveRules: [String] {
        weeklyRules.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    // MARK: Saving on the device

    /// The draft as JSON (UserDefaults or a file).
    public var data: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }

    /// A draft from `data`; nil when it isn't one.
    public init?(data: Data) {
        guard let decoded = try? JSONDecoder().decode(OnboardingDraft.self, from: data) else { return nil }
        self = decoded
    }

    // MARK: Codable – dates as text ("2027-01-01", "2027-W45"); missing fields read as defaults.

    enum CodingKeys: String, CodingKey {
        case v, id, name, goalYearStart, goalYearEnd, reviewWeek, motto, goals, workDays, weeklyRules, usesPowerHours, powerHourMinutes,
             spendingGoalID, planningMethod, chatTarget, chatName, chatURL, step
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let year = OnboardingDraft.defaultGoalYear(today: DayKey.today())
        let start = SettingJSON.text(c, .goalYearStart).flatMap { DayKey($0) } ?? year.start
        let end = SettingJSON.text(c, .goalYearEnd).flatMap { DayKey($0) } ?? year.end
        self.init(id: SettingJSON.text(c, .id).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString, goalYearStart: start, goalYearEnd: end,
                  reviewWeek: SettingJSON.text(c, .reviewWeek).flatMap { WeekKey($0) } ?? end.week.adding(weeks: -3))
        name = SettingJSON.text(c, .name) ?? ""
        motto = SettingJSON.text(c, .motto) ?? ""
        goals = (try? c.decodeIfPresent([Goal].self, forKey: .goals)) ?? []
        if let raw = SettingJSON.int(c, .workDays) {
            workDays = DayMask(rawValue: raw)
        } else if let parsed = SettingJSON.text(c, .workDays).flatMap(DayMask.parse) {
            workDays = parsed
        }
        weeklyRules = ((try? c.decodeIfPresent([JSONValue].self, forKey: .weeklyRules)) ?? nil)?.compactMap(\.stringValue) ?? []
        usesPowerHours = SettingJSON.bool(c, .usesPowerHours) ?? false
        powerHourMinutes = SettingJSON.int(c, .powerHourMinutes) ?? PowerHour.minutes
        spendingGoalID = SettingJSON.text(c, .spendingGoalID).flatMap { $0.isEmpty ? nil : $0 }
        planningMethod = ThaliaProfile.PlanningMethod(token: SettingJSON.text(c, .planningMethod) ?? "")
        chatTarget = ThaliaProfile.ChatTarget(token: SettingJSON.text(c, .chatTarget) ?? "")
        chatName = SettingJSON.text(c, .chatName) ?? ""
        chatURL = SettingJSON.text(c, .chatURL) ?? ""
        step = max(0, SettingJSON.int(c, .step) ?? 0)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(1, forKey: .v)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(goalYearStart.string, forKey: .goalYearStart)
        try c.encode(goalYearEnd.string, forKey: .goalYearEnd)
        try c.encode(reviewWeek.string, forKey: .reviewWeek)
        try c.encode(motto, forKey: .motto)
        try c.encode(goals, forKey: .goals)
        try c.encode(workDays.rawValue, forKey: .workDays)
        try c.encode(weeklyRules, forKey: .weeklyRules)
        try c.encode(usesPowerHours, forKey: .usesPowerHours)
        try c.encode(powerHourMinutes, forKey: .powerHourMinutes)
        try c.encodeIfPresent(spendingGoalID, forKey: .spendingGoalID)
        try c.encode(planningMethod.rawValue, forKey: .planningMethod)
        try c.encode(chatTarget.rawValue, forKey: .chatTarget)
        try c.encode(chatName, forKey: .chatName)
        try c.encode(chatURL, forKey: .chatURL)
        try c.encode(step, forKey: .step)
    }

    // MARK: Demo

    /// A canned draft for demo screens and screenshots (never written): three starter goals, a weekly rule, prompt
    /// planning. Ids are fixed, so screenshots stay the same.
    public static func sample(today: DayKey) -> OnboardingDraft {
        var counter = 0
        func nextID() -> String {
            counter += 1
            return "demo-\(counter)"
        }
        var draft = OnboardingDraft(today: today, id: "demo")
        draft.name = "Alex"
        draft.motto = "Gesund, neugierig und mit Zeit für andere."
        for id in ["gesundheit", "lernen", "freunde"] {
            if let starter = StarterLibrary.goal(id: id) { draft.goals.append(starter.goalDraft(makeID: nextID)) }
        }
        draft.weeklyRules = ["Sonntag ist frei von Terminen."]
        draft.step = 0
        return draft
    }
}
