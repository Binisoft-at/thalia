import Foundation

// Kv12 wave 2 (spec "Core" 7) – "In eigenen Worten beschreiben (mit Claude)" in the onboarding's step "Ziele": the person
// describes goals, routines and their week in their own words (`onboardingQuestion`), Claude answers with one JSON object
// (`onboardingSchema`, structured output: every object with all keys required and no other keys) that maps onto
// `OnboardingDraft` – goals with categories and trackers (kind and the kind's parameters), work days, weekly rules – and
// `parseOnboarding` reads it leniently (an unknown kind becomes `abhaken`, at most 12 goals). Nothing is applied: the
// person edits the draft in the onboarding's screens, and only the summary step creates anything. The demo answers with
// a canned draft (`ThaliaAIDemo.onboardingJSON`) and never goes online.

extension ThaliaAIPrompts {
    // MARK: Onboarding

    /// The onboarding's system prompt. Byte-stable: no dates, no numbers (the format guide is in the question).
    public static let onboardingSystem: [String] = [
        "Du bist Thalia, der Einrichtungshelfer der Tracking-App „Thalia“. Die Person beschreibt in eigenen Worten ihre Ziele, Routinen und ihre Woche. Du machst daraus einen Entwurf für die Einrichtung: Jahresziele mit Kategorien und Tracking-Punkten, die Arbeitstage und feste Wochenregeln – als JSON nach dem Schema.",
        "Halte dich an das, was die Person schreibt: Erfinde keine Ziele, Termine oder Zahlen. Fehlt eine nötige Zahl, nimm einen vorsichtigen, üblichen Wert und nenne ihn in details. Höchstens zwölf Jahresziele, je Ziel ein bis drei Kategorien, je Kategorie zwei bis fünf Tracking-Punkte – lieber wenige wichtige als viele. Passt ein Ziel zu einer Vorlage aus der Frage, nimm deren id als starterID, sonst einen leeren Text.",
        "Ein Tracking-Punkt ist eine Ja/Nein-Frage über das eigene Verhalten („Training gemacht“, „Vor dem Schlafen gelesen“) – nie über das Verhalten anderer. Wähle die Art (kind), die am besten passt, und fülle ihre Felder; Felder, die eine Art nicht braucht, bekommen die neutralen Werte aus der Frage.",
        "Du machst nur Vorschläge: Die Person prüft und ändert den Entwurf in den nächsten Schritten, bevor Thalia etwas anlegt. Antworte nur mit dem JSON nach dem Schema, auf Deutsch mit richtigen Umlauten, in der du-Form.",
    ]

    /// The last line of the onboarding question.
    public static let onboardingAnswerRule = "Antworte nur mit dem JSON nach dem Schema."

    /// The onboarding's question: today, the starter templates (ids for `starterID`), the kinds with their fields, the
    /// fields' formats, the person's description, then the request.
    public static func onboardingQuestion(text: String, today: DayKey) -> String {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "</beschreibung>", with: "</ beschreibung>")
        var out: [String] = []
        out.append("Heute ist \(today.longLabel) (\(today.week.label)).")
        out.append("")
        out.append("<vorlagen>")
        out.append(contentsOf: StarterLibrary.goals.map { "- \($0.id): \($0.title) – \($0.intent)" })
        out.append("</vorlagen>")
        out.append("")
        out.append("<arten>")
        out.append(contentsOf: TrackerKind.allCases.map { "- \($0.rawValue) (\($0.title)): \($0.example). Felder: \(onboardingFields($0))." })
        out.append("</arten>")
        out.append("")
        out.append("<felder>")
        out.append(contentsOf: onboardingFormats)
        out.append("</felder>")
        out.append("")
        out.append("<beschreibung>")
        out.append(body)
        out.append("</beschreibung>")
        out.append("")
        out.append("Mach aus meiner Beschreibung einen Entwurf für Thalia: Jahresziele mit Kategorien und Tracking-Punkten, die Arbeitstage und feste Wochenregeln. Nimm nur auf, was ich beschreibe. " + onboardingAnswerRule)
        return out.joined(separator: "\n")
    }

    /// The fields a kind uses (the question's list of kinds).
    static func onboardingFields(_ kind: TrackerKind) -> String {
        switch kind {
        case .abhaken, .optional: "days"
        case .proWoche: "days, timesPerWeek (1 bis 7)"
        case .menge: "amount (mindestens), unit, measureName, perWeek (true = Ziel für die Woche), days"
        case .limit: "amount (höchstens), unit, measureName, perWeek (true = Grenze für die Woche), days"
        case .uhrzeit: "time, atMost (true = spätestens, false = frühestens), measureName, days"
        case .appleHealth: "healthKind (\(HealthKind.allCases.map(\.rawValue).joined(separator: ", "))), amount (Ziel, leer = keins), atMost, time (nur bei bedtime), days"
        case .liste: "listKind (Buch, Hörbuch, Kurs, Film, Serie, Podcast, Artikel), resultTarget (Einträge im Zieljahr), amount (Seiten pro Tag, leer = keins), resultTitle"
        case .jahresergebnis: "resultKind (check = einmal erledigt, count = zählen, value = Zielwert), resultTitle, resultTarget, resultUnit, resultStart (Startwert bei value), atMost (true = Zielwert höchstens)"
        }
    }

    /// The fields' formats and neutral values (the question's block "felder").
    static let onboardingFormats: [String] = [
        "- Zahlen als Text, mit Dezimalpunkt und ohne Tausenderpunkt: \"20\", \"2.5\", \"10000\" (nicht \"10.000\"); leer = keine Zahl.",
        "- days: \"täglich\", \"Mo-Fr\", \"Mo,Mi,Fr\", \"Sa,So\". time: \"23:00\".",
        "- Neutrale Werte für Felder, die eine Art nicht braucht: \"\" für Texte und Zahlen, false, timesPerWeek 3, healthKind \"steps\", resultKind \"count\".",
        "- goalYearStart, goalYearEnd: \"JJJJ-MM-TT\", nur wenn ich ein Zieljahr oder einen Zeitraum nenne; sonst leer (dann ab dem Ersten dieses Monats für ein Jahr).",
        "- workDays: meine Arbeitstage (\"Mo-Fr\"), \"keine\" ohne feste Arbeitstage, leer wenn ich nichts dazu sage.",
        "- isWork: die Kategorie ist Arbeit (ihre Punkte zählen nur an Arbeitstagen). powerHoursPerWeek: Fokusstunden pro Woche für eine Arbeitskategorie, leer = keine. usesPowerHours: true nur, wenn ich Arbeits- oder Fokusstunden zählen will.",
        "- tracksSpending: true bei höchstens einem Ziel – dort verfolgt Thalia meine Ausgaben; sonst false.",
        "- weeklyRules: feste Regeln für jede Woche in eigenen Worten (\"Sonntag ist frei von Terminen.\"); [] ohne.",
        "- name und motto nur, wenn ich sie nenne; sonst leer.",
    ]

    /// A tracker's schema: every parameter of every kind (the unused ones neutral).
    static let onboardingTrackerSchema: AIJSON = ThaliaAISchema.object([
        ("title", ThaliaAISchema.text),
        ("details", ThaliaAISchema.text),
        ("kind", ThaliaAISchema.oneOf(TrackerKind.allCases.map(\.rawValue))),
        ("days", ThaliaAISchema.text),
        ("timesPerWeek", ThaliaAISchema.integer),
        ("amount", ThaliaAISchema.text),
        ("unit", ThaliaAISchema.text),
        ("measureName", ThaliaAISchema.text),
        ("perWeek", ThaliaAISchema.boolean),
        ("time", ThaliaAISchema.text),
        ("atMost", ThaliaAISchema.boolean),
        ("healthKind", ThaliaAISchema.oneOf(HealthKind.allCases.map(\.rawValue))),
        ("listKind", ThaliaAISchema.text),
        ("resultKind", ThaliaAISchema.oneOf(GoalResult.Kind.allCases.map(\.rawValue))),
        ("resultTitle", ThaliaAISchema.text),
        ("resultTarget", ThaliaAISchema.text),
        ("resultUnit", ThaliaAISchema.text),
        ("resultStart", ThaliaAISchema.text),
    ])

    /// The answer's JSON Schema: `{name, motto, goalYearStart, goalYearEnd, workDays, usesPowerHours, weeklyRules,
    /// goals: [{title, intent, starterID, tracksSpending, categories: [{title, isWork, powerHoursPerWeek, trackers: […]}]}]}`.
    /// Every object has `additionalProperties: false` and all keys required; no numeric or length limits. Optional
    /// numbers are text ("" = none), so no key needs null.
    public static let onboardingSchema: AIJSON = ThaliaAISchema.object([
        ("name", ThaliaAISchema.text),
        ("motto", ThaliaAISchema.text),
        ("goalYearStart", ThaliaAISchema.text),
        ("goalYearEnd", ThaliaAISchema.text),
        ("workDays", ThaliaAISchema.text),
        ("usesPowerHours", ThaliaAISchema.boolean),
        ("weeklyRules", ThaliaAISchema.array(ThaliaAISchema.text)),
        ("goals", ThaliaAISchema.array(ThaliaAISchema.object([
            ("title", ThaliaAISchema.text),
            ("intent", ThaliaAISchema.text),
            ("starterID", ThaliaAISchema.oneOf([""] + StarterLibrary.goals.map(\.id))),
            ("tracksSpending", ThaliaAISchema.boolean),
            ("categories", ThaliaAISchema.array(ThaliaAISchema.object([
                ("title", ThaliaAISchema.text),
                ("isWork", ThaliaAISchema.boolean),
                ("powerHoursPerWeek", ThaliaAISchema.text),
                ("trackers", ThaliaAISchema.array(onboardingTrackerSchema)),
            ]))),
        ]))),
    ])

    /// Reads the onboarding's answer leniently into a draft: a JSON object (also inside a ```json block or between other
    /// text). Goals without a title are left out, at most 12 are kept; a goal without categories gets one named like it
    /// (as "Eigenes Ziel" does); trackers without a title are left out, an unknown kind is `abhaken`, numbers out of range
    /// are dropped, times per week are kept within 1…7. Every goal, category and tracker gets a fresh id (`makeID`).
    /// nil when there is no object or no goal could be read.
    ///
    /// - Parameters:
    ///   - base: the draft the person is editing – its id, name, motto, goal year, work days, power-hour minutes, planning
    ///     method, chat app and step stay; the goals are replaced by the answer's, its weekly rules are added (each once),
    ///     an empty name or motto is filled, the goal year and work days follow the answer only where it gives them,
    ///     power-hours stay on once on. nil: a fresh draft for `today`.
    ///   - today: the day of a fresh draft's default goal year.
    public static func parseOnboarding(_ json: String, base: OnboardingDraft? = nil, today: DayKey = DayKey.today(),
                                       makeID: () -> String = { UUID().uuidString }) -> OnboardingDraft? {
        guard let object = jsonObject(in: json) else { return nil }
        var draft = base ?? OnboardingDraft(today: today, id: makeID())
        var goals: [OnboardingDraft.Goal] = []
        var spendingGoalID: String?
        for entry in object["goals"]?.arrayValue ?? [] {
            guard entry.isObject, goals.count < OnboardingDraft.maxGoals else { continue }
            let title = text(entry["title"])
            guard !title.isEmpty else { continue }
            let starter: StarterGoal? = StarterLibrary.goal(id: text(entry["starterID"]))
            let goalID = makeID()
            var categories: [OnboardingDraft.Category] = []
            for raw in entry["categories"]?.arrayValue ?? [] {
                guard raw.isObject else { continue }
                let categoryTitle = text(raw["title"])
                guard !categoryTitle.isEmpty else { continue }
                let categoryID = makeID()
                var trackers: [TrackerDraft] = []
                for value in raw["trackers"]?.arrayValue ?? [] {
                    guard value.isObject, !text(value["title"]).isEmpty else { continue }
                    if let tracker = onboardingTracker(value, id: makeID()) { trackers.append(tracker) }
                }
                categories.append(OnboardingDraft.Category(id: categoryID, title: categoryTitle, isWork: raw["isWork"]?.boolValue ?? false,
                                                           powerHoursPerWeek: onboardingNumber(raw["powerHoursPerWeek"]).flatMap { $0 > 0 ? $0 : nil },
                                                           trackers: trackers))
            }
            if categories.isEmpty { categories = [OnboardingDraft.Category(id: makeID(), title: title)] }
            goals.append(OnboardingDraft.Goal(id: goalID, title: title, intent: text(entry["intent"]), symbol: starter?.symbol ?? "target",
                                              starterID: starter?.id, categories: categories))
            if spendingGoalID == nil, entry["tracksSpending"]?.boolValue == true { spendingGoalID = goalID }
        }
        guard !goals.isEmpty else { return nil }

        draft.goals = goals
        draft.spendingGoalID = spendingGoalID
        if draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft.name = text(object["name"]) }
        if draft.motto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft.motto = text(object["motto"]) }
        if let year = onboardingGoalYear(start: text(object["goalYearStart"]), end: text(object["goalYearEnd"])) {
            draft.goalYearStart = year.start
            draft.goalYearEnd = year.end
            draft.reviewWeek = year.end.week.adding(weeks: -3)
        }
        if let workDays = onboardingWorkDays(text(object["workDays"])) { draft.workDays = workDays }
        if object["usesPowerHours"]?.boolValue == true { draft.usesPowerHours = true }
        var rules = draft.weeklyRules
        let known = Set(rules.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        for rule in unique((object["weeklyRules"]?.arrayValue ?? []).map { text($0) }) where !known.contains(rule.lowercased()) {
            rules.append(rule)
        }
        draft.weeklyRules = rules
        return draft
    }

    /// One tracker of the answer: the kind's defaults (`TrackerDraft.make`), then the answer's values where they can be read.
    static func onboardingTracker(_ value: AIJSON, id: String) -> TrackerDraft? {
        let title = text(value["title"])
        guard value.isObject, !title.isEmpty else { return nil }
        let kind = TrackerKind(token: text(value["kind"]))
        var tracker = TrackerDraft.make(kind, title: title, id: id)
        tracker.details = text(value["details"])
        if let days = DayMask.parse(text(value["days"])) { tracker.days = days }
        if let times = value["timesPerWeek"]?.intValue ?? onboardingNumber(value["timesPerWeek"]).map({ Int($0.rounded()) }) {
            tracker.timesPerWeek = min(7, max(1, times))
        }
        if kind == .appleHealth { tracker.setHealthKind(HealthKind(token: text(value["healthKind"])) ?? .steps) }
        tracker.amount = onboardingNumber(value["amount"]).flatMap { $0 >= 0 ? $0 : nil }
        tracker.unit = text(value["unit"])
        tracker.measureName = text(value["measureName"])
        tracker.perWeek = value["perWeek"]?.boolValue ?? false
        let time = text(value["time"])
        if !time.isEmpty, let (minutes, isTime) = Target.parseNumber(time), isTime, minutes < 24 * 60 { tracker.time = Format.clock(minutes) }
        if let atMost = value["atMost"]?.boolValue { tracker.atMost = atMost }
        let listKind = text(value["listKind"])
        if !listKind.isEmpty { tracker.listKind = listKind }
        if let result = GoalResult.Kind(rawValue: text(value["resultKind"]).lowercased()) { tracker.resultKind = result.rawValue }
        tracker.resultTitle = text(value["resultTitle"])
        tracker.resultTarget = onboardingNumber(value["resultTarget"])
        tracker.resultUnit = text(value["resultUnit"])
        tracker.resultStart = onboardingNumber(value["resultStart"])
        return tracker
    }

    /// A number given as text ("20", "2.5", "2,5" – read like the plan file reads numbers) or as a JSON number; nil for "",
    /// a time, anything unreadable or out of range.
    static func onboardingNumber(_ value: AIJSON?) -> Double? {
        if let number = value?.doubleValue { return number.isFinite && abs(number) < 1e9 ? number : nil }
        let raw = text(value).replacingOccurrences(of: " ", with: "")
        guard !raw.isEmpty, !raw.contains(":"), let (number, _) = Target.parseNumber(raw), number.isFinite, abs(number) < 1e9 else { return nil }
        return number
    }

    /// The goal year the answer names: both days (start ≤ end), or the start alone (then a year minus a day); nil without
    /// a readable start.
    static func onboardingGoalYear(start: String, end: String) -> (start: DayKey, end: DayKey)? {
        guard let first = DayKey(start) else { return nil }
        if let last = DayKey(end), first <= last { return (first, last) }
        return (first, DayKey(year: first.year + 1, month: first.month, day: first.day).adding(days: -1))
    }

    /// The work days the answer names: "Mo-Fr" …; "keine" (or "-") = none; nil when it says nothing or can't be read.
    static func onboardingWorkDays(_ text: String) -> DayMask? {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }
        if ["keine", "keiner", "none", "-", "–", "frei"].contains(lower) { return DayMask(rawValue: 0) }
        return DayMask.parse(lower)
    }
}

extension ThaliaAISchema {
    static let boolean: AIJSON = .object([.init("type", "boolean")])
    static let integer: AIJSON = .object([.init("type", "integer")])
}

// MARK: - Demo

extension ThaliaAIDemo {
    /// A made-up description for the demo's text editor.
    public static let onboardingText = """
    Ich möchte fitter werden: dreimal pro Woche laufen oder ins Fitnessstudio und jeden Tag 8.000 Schritte. \
    Außerdem will ich mehr lesen – zwölf Bücher im Jahr, abends 20 Seiten. Ich arbeite Montag bis Freitag und möchte \
    pro Woche 10 Stunden konzentriert an meinem Projekt arbeiten. Höchstens zwei Kaffee am Tag. Der Sonntag bleibt frei von Terminen.
    """

    /// The canned answer to `onboardingText` – JSON as `ThaliaAIPrompts.onboardingSchema` asks for it (every key there).
    public static var onboardingJSON: String { onboardingAnswer.jsonString }

    /// The canned draft (fixed ids "ai-1" …, so screenshots stay the same) for `today`.
    public static func onboardingDraft(today: DayKey) -> OnboardingDraft {
        var counter = 0
        func nextID() -> String {
            counter += 1
            return "ai-\(counter)"
        }
        return ThaliaAIPrompts.parseOnboarding(onboardingJSON, today: today, makeID: nextID) ?? OnboardingDraft(today: today, id: "ai")
    }

    static var onboardingAnswer: AIJSON {
        .object([
            .init("name", ""),
            .init("motto", ""),
            .init("goalYearStart", ""),
            .init("goalYearEnd", ""),
            .init("workDays", "Mo-Fr"),
            .init("usesPowerHours", true),
            .init("weeklyRules", ["Der Sonntag bleibt frei von Terminen."]),
            .init("goals", .array([
                demoGoal("Fitter werden", intent: "Regelmäßig trainieren und mich mehr bewegen.", starter: "gesundheit", categories: [
                    demoCategory("Training", trackers: [
                        demoTracker("Training gemacht", details: "Laufen oder Fitnessstudio.", kind: "proWoche", timesPerWeek: 3),
                        demoTracker("Schritte gegangen", details: "Aus Apple Health.", kind: "appleHealth", amount: "8000", healthKind: "steps"),
                    ]),
                ]),
                demoGoal("Mehr lesen", intent: "Zwölf Bücher im Jahr, jeden Abend ein Stück.", starter: "lernen", categories: [
                    demoCategory("Lesen", trackers: [
                        demoTracker("Gelesen", details: "Abends 20 Seiten.", kind: "liste", amount: "20", listKind: "Buch",
                                    resultTitle: "Bücher gelesen", resultTarget: "12"),
                    ]),
                ]),
                demoGoal("Projekt voranbringen", intent: "Jede Woche konzentriert am eigenen Projekt arbeiten.", starter: "arbeit", categories: [
                    demoCategory("Projekt A", isWork: true, powerHoursPerWeek: "10", trackers: [
                        demoTracker("Nächsten Schritt notiert", details: "Am Ende des Arbeitstags.", kind: "abhaken", days: "Mo-Fr"),
                    ]),
                ]),
                demoGoal("Weniger Kaffee", intent: "Bewusster mit Koffein umgehen.", starter: "gewohnheiten", categories: [
                    demoCategory("Kaffee", trackers: [
                        demoTracker("Höchstens zwei Kaffee", details: "Tassen am Tag.", kind: "limit", amount: "2", unit: "Tassen",
                                    measureName: "Kaffee"),
                    ]),
                ]),
            ])),
        ])
    }

    static func demoGoal(_ title: String, intent: String, starter: String, categories: [AIJSON]) -> AIJSON {
        .object([.init("title", .string(title)), .init("intent", .string(intent)), .init("starterID", .string(starter)),
                 .init("tracksSpending", false), .init("categories", .array(categories))])
    }

    static func demoCategory(_ title: String, isWork: Bool = false, powerHoursPerWeek: String = "", trackers: [AIJSON]) -> AIJSON {
        .object([.init("title", .string(title)), .init("isWork", .bool(isWork)), .init("powerHoursPerWeek", .string(powerHoursPerWeek)),
                 .init("trackers", .array(trackers))])
    }

    static func demoTracker(_ title: String, details: String, kind: String, days: String = "täglich", timesPerWeek: Int = 3,
                            amount: String = "", unit: String = "", measureName: String = "", healthKind: String = "steps",
                            listKind: String = "", resultTitle: String = "", resultTarget: String = "") -> AIJSON {
        .object([
            .init("title", .string(title)), .init("details", .string(details)), .init("kind", .string(kind)), .init("days", .string(days)),
            .init("timesPerWeek", .number(Double(timesPerWeek))), .init("amount", .string(amount)), .init("unit", .string(unit)),
            .init("measureName", .string(measureName)), .init("perWeek", false), .init("time", ""), .init("atMost", false),
            .init("healthKind", .string(healthKind)), .init("listKind", .string(listKind)), .init("resultKind", "count"),
            .init("resultTitle", .string(resultTitle)), .init("resultTarget", .string(resultTarget)), .init("resultUnit", ""),
            .init("resultStart", ""),
        ])
    }
}
