import Foundation

// Kv12 wave 2 – the tour's practice week for a person with their own profile (spec "App" 6): built like "Thalia
// einrichten" builds a first week – starter goals from `StarterLibrary`, the plan from `OnboardingBuilder` – and filled
// with believable marks, values and power-hours up to today. No owner content; deterministic, so it looks the same on
// every launch. The legacy profile and `-Demo` keep `Demo.content` (the template week) as before.

extension Demo {
    /// The draft id of the neutral practice week (its result ids start with it).
    public static let neutralPracticeID = "practice"
    /// Power-hours per week of the practice week's work category.
    public static let neutralPracticePowerHours: Double = 10

    /// The onboarding draft behind the practice week: Gesundheit & Fitness, Ernährung, Arbeit & Karriere (its focus
    /// category with power-hours), Lernen & Lesen and Finanzen (the spending goal), the suggestions as offered.
    public static func neutralPracticeDraft(today: DayKey) -> OnboardingDraft {
        var counter = 0
        func nextID() -> String {
            counter += 1
            return "\(neutralPracticeID)-\(counter)"
        }
        var draft = OnboardingDraft(today: today, id: neutralPracticeID)
        for id in ["gesundheit", "ernaehrung", "arbeit", "lernen", "finanzen"] {
            if let starter = StarterLibrary.goal(id: id) { draft.goals.append(starter.goalDraft(makeID: nextID)) }
        }
        draft.usesPowerHours = true
        if let goal = draft.goals.firstIndex(where: { $0.starterID == "arbeit" }),
           let category = draft.goals[goal].categories.firstIndex(where: { $0.isWork }) {
            draft.goals[goal].categories[category].powerHoursPerWeek = neutralPracticePowerHours
        }
        draft.spendingGoalID = draft.goals.first { $0.starterID == "finanzen" }?.id
        draft.weeklyRules = ["Sonntag ist frei von Terminen."]
        draft.step = 0
        return draft
    }

    /// The practice week: the draft's plan for `today`'s week, the profile as a `record` row (the practice page counts
    /// work and power-hours as the person's app does), marks, values and work blocks up to today, two notes.
    public static func neutralPractice(today: DayKey) -> Content {
        let draft = neutralPracticeDraft(today: today)
        let stamp = today.startDate()
        let week = today.week
        var doc = OnboardingBuilder.plan(draft, firstWeek: week, now: stamp)
        let built = OnboardingBuilder.records(draft, now: stamp)
        var closedDays: [DayKey] = []
        fillNeutral(&doc, week: week, through: today, tracking: TrackingRules(profile: built.profile), closed: &closedDays)
        doc.records.append(SettingRow(key: built.profile.settingKey, value: built.profile.settingValue))
        doc.records.sort { $0.key < $1.key }
        let records = Records(period: built.goalPeriod, results: built.results, rows: doc.records)
        return Content(document: doc, closedDays: closedDays, closedWeeks: [], records: records)
    }

    /// Neutral tasks of the practice week's power-hours.
    static let neutralWorkTasks: [(String, String)] = [
        ("Konzept", "Gliederung steht"),
        ("Planung", "Wochenplan abgestimmt"),
        ("Projekt A", "Entwurf fertig"),
        ("Abstimmung", "Offene Fragen geklärt"),
        ("Recherche", "Drei Quellen zusammengefasst"),
    ]

    /// Marks, values and work blocks from Monday up to `today` (still open, a third of its items left blank).
    static func fillNeutral(_ doc: inout PlanCSV.Document, week: WeekKey, through today: DayKey, tracking: TrackingRules,
                            closed: inout [DayKey]) {
        let measures = doc.measures.filter { $0.week == week }
        let items = doc.items.filter { $0.week == week }
        let types = Dictionary(doc.days.map { ($0.day, $0.dayType) }, uniquingKeysWith: { _, last in last })
        let free = Set(week.days.filter { DayTypes.isWorkFree(types[$0] ?? "") })
        let data = WeekData(week: week, goals: doc.goals, categories: doc.categories, items: items, workFreeDays: free, tracking: tracking)
        var workAreas: [String] = []
        for measure in measures {
            if case .work(let category) = measure.source, !workAreas.contains(category) { workAreas.append(category) }
        }
        for day in week.days where day <= today {
            let isToday = day == today
            var rng = Random(seed: "\(neutralPracticeID)|\(day.string)")
            for measure in measures where measure.source == .manual {
                guard let value = neutralValue(measure, day: day, rng: &rng) else { continue }
                doc.entries.append(EntryRecord(code: measure.code, day: day, value: value))
            }
            if !free.contains(day) && day.weekday.rawValue <= 5 {
                for (index, area) in workAreas.enumerated() {
                    let task = neutralWorkTasks[(day.ordinal + index) % neutralWorkTasks.count]
                    let hours: Double = day.weekday == .wednesday ? 1 : 2
                    doc.work.append(WorkRecord(id: "\(neutralPracticeID)-\(day.string)-\(index)", day: day, categoryKey: area, task: task.0,
                                               result: isToday ? "" : task.1, powerHours: hours))
                }
            }
            let dayValues: [String: Double?] = Dictionary(uniqueKeysWithValues: measures.map { measure in
                (measure.code, Measures.dayValue(measure, on: day, entries: doc.entries, work: doc.work))
            })
            for (index, item) in items.enumerated() {
                if isToday && index % 3 == 2 { continue }
                guard data.applies(item, on: day) else { continue }
                var itemRng = Random(seed: "\(neutralPracticeID)|\(item.code)|\(day.string)")
                if let mark = mark(for: item, day: day, isToday: isToday, value: dayValues[item.measure] ?? nil, rng: &itemRng) {
                    doc.marks.append(MarkRecord(week: week, itemCode: item.code, day: day, mark: mark))
                }
            }
            if !isToday { closed.append(day) }
        }
        let notes: [(Weekday, NoteKind, String)] = [
            (.monday, .idea, "Am Wochenende eine neue Laufstrecke ausprobieren."),
            (.wednesday, .success, "Fokusblock ohne Unterbrechung geschafft."),
        ]
        for (weekday, kind, text) in notes where week.day(weekday) <= today {
            doc.notes.append(NoteRecord(id: "\(neutralPracticeID)-note-\(week.day(weekday).string)", day: week.day(weekday), kind: kind, text: text))
        }
    }

    /// A believable value of a typed-in measure on `day`: around its target (under a limit most days), a time near
    /// the target time, a few euros without a target; a weekly target spread over four days. nil: no value that day.
    static func neutralValue(_ measure: MeasureRecord, day: DayKey, rng: inout Random) -> Double? {
        guard measure.days.contains(day.weekday) else { return nil }
        guard let target = measure.target else {
            return Units.normalized(measure.unit) == "€" ? 8 + Double(Int(rng.unit() * 30)) : nil
        }
        if target.isTime {
            let minutes = target.value - 40 + Double(Int(rng.unit() * 60))
            return min(max(minutes, 0), 24 * 60 - 1)
        }
        var base = target.value
        if measure.period == .week {
            guard [.monday, .tuesday, .thursday, .saturday].contains(day.weekday) else { return nil }
            base /= 4
        }
        let factor = target.isLimit ? 0.5 + rng.unit() * 0.7 : 0.7 + rng.unit() * 0.5
        let raw = base * factor
        if raw >= 20 || base.rounded() == base { return raw.rounded() }
        return (raw * 10).rounded() / 10
    }
}
