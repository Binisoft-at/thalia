import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 2 (Core 2–4): the starter library, the tracking kinds with their parameters, and the onboarding's draft
// (defaults, editing, saving on the device). Neutral sample data only.

enum OnbCoreStarterFixture {
    static let today = DayKey(year: 2026, month: 12, day: 24)

    /// The owner's own labels, read from the template at run time (never written out here): the work areas of goal 3
    /// and the category of goal 7, with their measures.
    static var ownerWords: [String] {
        let keys: Set<String> = ["3.2", "3.3", "3.4", "7"]
        let week = Template.week(WeekKey(year: 2026, week: 52))
        let categories = Template.categories.filter { keys.contains($0.key) }.map(\.title)
        let measures = week.measures.filter { keys.contains($0.categoryKey) }.map(\.title)
        return (categories + measures).map { $0.lowercased() }
    }

    /// Every text of a tracker a person can read.
    static func texts(_ tracker: TrackerDraft) -> [String] {
        [tracker.title, tracker.details, tracker.measureName, tracker.unit, tracker.resultTitle, tracker.resultUnit, tracker.summary]
    }
}

@Suite("Kv12 wave 2: starter library")
struct OnbCoreStarterLibraryTests {
    @Test func templatesAreCompleteAndUnique() {
        let goals = StarterLibrary.goals
        #expect((10...12).contains(goals.count), "\(goals.count)")
        #expect(Set(goals.map(\.id)).count == goals.count)
        #expect(Set(goals.map(\.title)).count == goals.count)
        for goal in goals {
            #expect(!goal.title.isEmpty && !goal.intent.isEmpty && !goal.symbol.isEmpty, "\(goal.id)")
            #expect((1...3).contains(goal.categories.count), "\(goal.id): \(goal.categories.count) categories")
            #expect((2...5).contains(goal.trackers.count), "\(goal.id): \(goal.trackers.count) trackers")
            #expect(goal.trackers.contains { $0.isOn }, "\(goal.id) starts with something chosen")
            #expect(!goal.id.contains(".") && StarterLibrary.goal(id: goal.id) == goal)
            for category in goal.categories {
                #expect(!category.title.isEmpty && !category.trackers.isEmpty, "\(goal.id)")
            }
            for tracker in goal.trackers {
                #expect(!tracker.title.isEmpty && !tracker.symbol.isEmpty && !tracker.summary.isEmpty, "\(tracker.id)")
                #expect(tracker.title.count <= 60, "\(tracker.title)")
            }
        }
        let trackerIDs = goals.flatMap(\.trackers).map(\.id)
        #expect(Set(trackerIDs).count == trackerIDs.count)
        #expect(StarterLibrary.goal(id: "gibt-es-nicht") == nil)
        // Every tracking kind is offered at least once.
        let kinds = Set(goals.flatMap(\.trackers).map(\.kind))
        #expect(kinds == Set(TrackerKind.allCases), "missing: \(Set(TrackerKind.allCases).subtracting(kinds))")
        // Work starts as work only in "Arbeit & Karriere".
        #expect(goals.filter { $0.categories.contains(where: \.isWork) }.map(\.id) == ["arbeit"])
    }

    @Test func templatesCarryNoOwnerContent() {
        let words = OnbCoreStarterFixture.ownerWords
        #expect(words.count >= 4)
        let template = Set(Template.goals.map(\.title) + Template.categories.map(\.title)).subtracting(["Schlaf"])
        for goal in StarterLibrary.goals {
            var texts = [goal.title, goal.intent] + goal.categories.map(\.title)
            texts += goal.trackers.flatMap(OnbCoreStarterFixture.texts)
            for text in texts {
                for word in words { #expect(!text.lowercased().contains(word), "\(goal.id): \(text)") }
            }
            #expect(!template.contains(goal.title), "\(goal.title) is a template goal")
        }
        // The sample draft too.
        let sample = OnboardingDraft.sample(today: OnbCoreStarterFixture.today)
        let sampleTexts = [sample.name, sample.motto] + sample.weeklyRules + sample.goals.map(\.title)
        for text in sampleTexts {
            for word in words { #expect(!text.lowercased().contains(word), "\(text)") }
        }
    }

    @Test func aGoalDraftGetsFreshIDs() {
        let starter = StarterLibrary.goals[0]
        let first = starter.goalDraft()
        let second = starter.goalDraft()
        #expect(first.starterID == starter.id && first.title == starter.title && first.intent == starter.intent)
        #expect(first.id != second.id)
        #expect(first.categories.map(\.title) == starter.categories.map(\.title))
        #expect(first.categories.flatMap(\.trackers).map(\.title) == starter.trackers.map(\.title))
        #expect(Set(first.categories.flatMap(\.trackers).map(\.id)).isDisjoint(with: second.categories.flatMap(\.trackers).map(\.id)))
        #expect(first.categories.flatMap(\.trackers).allSatisfy { UUID(uuidString: $0.id) != nil })
        // Only the ids change.
        var tracker = first.categories[0].trackers[0]
        tracker.id = starter.trackers[0].id
        #expect(tracker == starter.trackers[0])
    }
}

@Suite("Kv12 wave 2: tracking kinds")
struct OnbCoreTrackerKindTests {
    @Test func kindsReadTolerantly() throws {
        for kind in TrackerKind.allCases {
            #expect(TrackerKind(token: kind.rawValue) == kind && TrackerKind(token: kind.rawValue.uppercased()) == kind)
            #expect(!kind.title.isEmpty && !kind.example.isEmpty && !kind.symbol.isEmpty)
        }
        #expect(TrackerKind.allCases.map(\.rawValue) == ["abhaken", "proWoche", "menge", "limit", "uhrzeit", "appleHealth", "liste",
                                                          "jahresergebnis", "optional"])
        #expect(TrackerKind(token: "pro_woche") == .proWoche && TrackerKind(token: "apple-health") == .appleHealth)
        #expect(TrackerKind(token: "weekly") == .proWoche && TrackerKind(token: "result") == .jahresergebnis)
        // Unknown kinds are clamped to abhaken.
        for unknown in ["", "skala", "42", "zaehlen-pro-monat"] { #expect(TrackerKind(token: unknown) == .abhaken, "\(unknown)") }
        let decoded = try JSONDecoder().decode([TrackerKind].self, from: Data(#"["menge","fantasie",7]"#.utf8))
        #expect(decoded == [.menge, .abhaken, .abhaken])
        #expect(String(decoding: try JSONEncoder().encode([TrackerKind.proWoche]), as: UTF8.self) == #"["proWoche"]"#)
        #expect(!TrackerKind.optional.isWeeklyScored && !TrackerKind.jahresergebnis.isWeeklyScored && TrackerKind.menge.isWeeklyScored)
    }

    @Test func everyKindHasDefaults() {
        let menge = TrackerDraft.make(.menge, title: "Gelesen")
        #expect(menge.measureTarget == Target(.atLeast, 10) && menge.period == .day && menge.createsMeasure && menge.createsItem)
        let limit = TrackerDraft.make(.limit)
        #expect(limit.measureTarget == Target(.atMost, 1) && limit.createsItem)
        let time = TrackerDraft.make(.uhrzeit)
        #expect(time.measureTarget == Target(.atMost, 23 * 60, isTime: true) && time.measureUnit == "Uhrzeit")
        let health = TrackerDraft.make(.appleHealth)
        #expect(health.health == .steps && health.measureTarget == Target(.atLeast, 10000) && health.measureUnit == "Schritte")
        #expect(health.measureTitle == "Schritte")
        let list = TrackerDraft.make(.liste)
        #expect(list.resultTargetValue == Target(.atLeast, 12) && list.effectiveResultUnit == "Bücher" && !list.createsMeasure && !list.createsItem)
        #expect(list.createsResult && list.resultKindValue == .count)
        let result = TrackerDraft.make(.jahresergebnis)
        #expect(result.resultKindValue == .count && result.resultTargetValue == nil && result.createsResult && !result.createsItem)
        let weekly = TrackerDraft.make(.proWoche)
        #expect(weekly.effectiveTimesPerWeek == 3 && !weekly.createsMeasure)
        for kind in TrackerKind.allCases {
            let draft = TrackerDraft.make(kind, title: "Test")
            #expect(draft.kind == kind && draft.symbol == kind.symbol && draft.isOn && UUID(uuidString: draft.id) != nil)
        }
        // Switching the kind fills in the new kind's defaults; the title stays.
        var switched = TrackerDraft.make(.abhaken, title: "Schlafenszeit")
        switched.applyDefaults(for: .uhrzeit)
        #expect(switched.title == "Schlafenszeit" && switched.kind == .uhrzeit && switched.time == "23:00" && switched.atMost)
    }

    @Test func healthTypesHaveTheirUnitsAndTargets() {
        var draft = TrackerDraft.make(.appleHealth, title: "Gesund")
        let expected: [(HealthKind, String, Target?)] = [
            (.sleep, "h", Target(.atLeast, 7)), (.bedtime, "Uhrzeit", Target(.atMost, 23 * 60, isTime: true)), (.bodyMass, "kg", nil),
            (.protein, "g", Target(.atLeast, 100)), (.energy, "kcal", nil), (.water, "l", Target(.atLeast, 2)),
            (.exercise, "min", Target(.atLeast, 30)), (.mindful, "min", Target(.atLeast, 10)), (.steps, "Schritte", Target(.atLeast, 10000)),
        ]
        #expect(expected.count == HealthKind.allCases.count)
        for (kind, unit, target) in expected {
            draft.setHealthKind(kind)
            #expect(draft.health == kind && draft.measureUnit == unit && draft.measureTarget == target, "\(kind)")
            #expect(draft.createsItem == (target != nil), "\(kind): an item only with a target")
        }
        // A Health tracker written without `atMost` reads it from its type.
        #expect(TrackerDraft(title: "Schritte", kind: .appleHealth, amount: 8000, healthKind: "steps").measureTarget == Target(.atLeast, 8000))
        #expect(TrackerDraft(title: "Gewicht", kind: .appleHealth, amount: 80, healthKind: "bodyMass").measureTarget == Target(.atMost, 80))
        #expect(TrackerDraft(title: "Vor 23", kind: .uhrzeit, time: "22:30").measureTarget == Target(.atMost, 22 * 60 + 30, isTime: true))
        #expect(TrackerDraft(title: "Früh auf", kind: .uhrzeit, time: "06:30", atMost: false).measureTarget == Target(.atLeast, 390, isTime: true))
    }

    @Test func parametersAreReadSafely() {
        #expect(TrackerDraft(title: "x", kind: .abhaken, days: DayMask(rawValue: 0)).effectiveDays == .everyDay)
        #expect(TrackerDraft(title: "x", kind: .proWoche, timesPerWeek: 0).effectiveTimesPerWeek == 1)
        #expect(TrackerDraft(title: "x", kind: .proWoche, timesPerWeek: 12).effectiveTimesPerWeek == 7)
        #expect(TrackerDraft(title: "x", kind: .menge, amount: 0).measureTarget == nil)
        #expect(TrackerDraft(title: "x", kind: .menge, amount: .nan).measureTarget == nil)
        #expect(TrackerDraft(title: "x", kind: .limit, amount: 0).measureTarget == Target(.atMost, 0), "höchstens 0 = gar nicht")
        #expect(TrackerDraft(title: "x", kind: .uhrzeit, time: "später").measureTarget == nil)
        #expect(TrackerDraft(title: "x", kind: .uhrzeit, time: "24:30").measureTarget == nil)
        #expect(TrackerDraft(title: "x", kind: .appleHealth, healthKind: "unbekannt").health == .steps)
        #expect(TrackerDraft(title: "x", kind: .jahresergebnis, resultKind: "fantasie").resultKindValue == .count)
        #expect(TrackerDraft(title: "x", kind: .jahresergebnis, resultKind: "check", resultTarget: 3).resultTargetValue == nil)
        #expect(TrackerDraft(title: "x", kind: .jahresergebnis, resultKind: "count", resultTarget: 2.6).resultTargetValue == Target(.atLeast, 3))
        #expect(TrackerDraft(title: "x", kind: .jahresergebnis, atMost: true, resultKind: "value", resultTarget: 75).resultTargetValue
            == Target(.atMost, 75))
        // A weekly limit is shown as its measure alone; a weekly amount has the progress item.
        #expect(!TrackerDraft(title: "x", kind: .limit, amount: 100, perWeek: true).createsItem)
        #expect(TrackerDraft(title: "x", kind: .menge, amount: 100, perWeek: true).period == .week)
        #expect(TrackerDraft(title: "x", kind: .uhrzeit, perWeek: true).period == .day, "only amounts and limits are weekly")
        var time = TrackerDraft(title: "x", kind: .uhrzeit)
        time.timeMinutes = 22 * 60 + 15
        #expect(time.time == "22:15" && time.timeMinutes == 1335)
    }

    @Test func summariesSayWhatIsTracked() {
        #expect(TrackerDraft(title: "x", kind: .abhaken, days: DayMask([.monday, .wednesday, .friday])).summary == "Mo, Mi, Fr")
        #expect(TrackerDraft(title: "x", kind: .abhaken).summary == "täglich")
        #expect(TrackerDraft(title: "x", kind: .proWoche, timesPerWeek: 2).summary == "2× pro Woche")
        #expect(TrackerDraft(title: "x", kind: .menge, amount: 20, unit: "Seiten").summary == "≥ 20 Seiten pro Tag")
        #expect(TrackerDraft(title: "x", kind: .menge, amount: 150, unit: "min", perWeek: true).summary == "≥ 150 min pro Woche")
        #expect(TrackerDraft(title: "x", kind: .limit, amount: 2, unit: "Tassen").summary == "≤ 2 Tassen pro Tag")
        #expect(TrackerDraft(title: "x", kind: .limit, amount: 30, unit: "€").summary == "≤ 30 € pro Tag")
        #expect(TrackerDraft(title: "x", kind: .uhrzeit, time: "23:00").summary == "spätestens 23:00")
        #expect(TrackerDraft(title: "x", kind: .uhrzeit, time: "06:30", atMost: false).summary == "frühestens 06:30")
        #expect(TrackerDraft(title: "x", kind: .appleHealth, amount: 10000, healthKind: "steps").summary == "Apple Health · ≥ 10.000 Schritte")
        #expect(TrackerDraft(title: "x", kind: .appleHealth, amount: 7, healthKind: "sleep").summary == "Apple Health · Schlafdauer ≥ 7 h")
        #expect(TrackerDraft(title: "x", kind: .liste, amount: 20, resultTarget: 12).summary == "Liste · 12 Bücher im Zieljahr · ≥ 20 Seiten pro Tag")
        #expect(TrackerDraft(title: "x", kind: .jahresergebnis, resultKind: "check").summary == "Jahresergebnis · abhaken")
        #expect(TrackerDraft(title: "x", kind: .jahresergebnis, resultKind: "count", resultTarget: 3, resultUnit: "Projekte").summary
            == "Jahresergebnis · 3 Projekte")
        #expect(TrackerDraft(title: "x", kind: .jahresergebnis, resultKind: "value", resultTarget: 1000, resultUnit: "€").summary
            == "Jahresergebnis · Zielwert ≥ 1.000 €")
        #expect(TrackerDraft(title: "x", kind: .optional).summary == "ohne Wertung")
    }

    @Test func rowLinesNameTheKindOnce() {
        // The kind's word only where the summary doesn't say it already; "≥" and "≤" keep to their number.
        let space = "\u{00A0}"
        #expect(TrackerDraft(title: "x", kind: .abhaken, days: DayMask([.monday, .wednesday, .friday])).rowLine == "Abhaken · Mo, Mi, Fr")
        #expect(TrackerDraft(title: "x", kind: .proWoche, timesPerWeek: 3).rowLine == "3× pro Woche")
        #expect(TrackerDraft(title: "x", kind: .menge, amount: 150, unit: "min", perWeek: true).rowLine == "Menge · ≥\(space)150 min pro Woche")
        #expect(TrackerDraft(title: "x", kind: .limit, amount: 2, unit: "Tassen").rowLine == "≤\(space)2 Tassen pro Tag")
        #expect(TrackerDraft(title: "x", kind: .uhrzeit, time: "23:00").rowLine == "Uhrzeit · spätestens 23:00")
        #expect(TrackerDraft(title: "x", kind: .uhrzeit, time: "").rowLine == "Uhrzeit")
        #expect(TrackerDraft(title: "x", kind: .appleHealth, amount: 10000, healthKind: "steps").rowLine == "Apple Health · ≥\(space)10.000 Schritte")
        #expect(TrackerDraft(title: "x", kind: .liste, amount: 20, resultTarget: 12).rowLine == "Liste · 12 Bücher im Zieljahr · ≥\(space)20 Seiten pro Tag")
        #expect(TrackerDraft(title: "x", kind: .jahresergebnis, resultKind: "check").rowLine == "Jahresergebnis · abhaken")
        #expect(TrackerDraft(title: "x", kind: .optional).rowLine == "ohne Wertung")
        // Every kind – a new "Eigener Punkt", the starter templates and a few without their parameters: the word once at most.
        var drafts = TrackerKind.allCases.map { TrackerDraft.make($0, title: "Eigener Punkt") }
        drafts += StarterLibrary.goals.flatMap(\.trackers)
        drafts += [TrackerDraft(title: "Menge Wasser", kind: .menge), TrackerDraft(title: "Kaffee", kind: .limit),
                   TrackerDraft(title: "x", kind: .uhrzeit, time: ""), TrackerDraft(title: "x", kind: .appleHealth, amount: nil),
                   TrackerDraft(title: "x", kind: .appleHealth, healthKind: "bedtime"), TrackerDraft(title: "x", kind: .liste),
                   TrackerDraft(title: "x", kind: .jahresergebnis, resultKind: "value"), TrackerDraft(title: "x", kind: .jahresergebnis)]
        for kind in TrackerKind.allCases { #expect(drafts.contains { $0.kind == kind }, "\(kind)") }
        for draft in drafts {
            let line = draft.rowLine.lowercased()
            #expect(line.components(separatedBy: draft.kind.title.lowercased()).count <= 2, "\(draft.kind): \(draft.rowLine)")
            #expect(!line.isEmpty && !line.contains("≥ ") && !line.contains("≤ "), "\(draft.rowLine)")
        }
    }

    @Test func trackerJSONRoundTripsAndReadsLoosely() throws {
        for tracker in StarterLibrary.goals.flatMap(\.trackers) {
            let data = try JSONEncoder().encode(tracker)
            #expect(try JSONDecoder().decode(TrackerDraft.self, from: data) == tracker, "\(tracker.id)")
        }
        let loose = try JSONDecoder().decode(TrackerDraft.self, from: Data(#"{"title":"Gelesen","kind":"menge","amount":"20","days":"Mo,Mi,Fr"}"#.utf8))
        #expect(loose.title == "Gelesen" && loose.kind == .menge && loose.amount == 20 && loose.days == DayMask([.monday, .wednesday, .friday]))
        #expect(loose.isOn && loose.symbol == TrackerKind.menge.symbol && UUID(uuidString: loose.id) != nil)
        let health = try JSONDecoder().decode(TrackerDraft.self, from: Data(#"{"title":"Gewicht","kind":"appleHealth","healthKind":"bodyMass"}"#.utf8))
        #expect(health.atMost && health.health == .bodyMass)
        let odd = try JSONDecoder().decode(TrackerDraft.self, from: Data(#"{"kind":"unbekannt","amount":"viel"}"#.utf8))
        #expect(odd.kind == .abhaken && odd.amount == nil && odd.title.isEmpty)
    }
}

@Suite("Kv12 wave 2: onboarding draft")
struct OnbCoreDraftTests {
    @Test func defaultsFollowToday() {
        let draft = OnboardingDraft(today: OnbCoreStarterFixture.today)
        #expect(draft.goalYearStart == DayKey(year: 2026, month: 12, day: 1))
        #expect(draft.goalYearEnd == DayKey(year: 2027, month: 11, day: 30))
        #expect(draft.reviewWeek == DayKey(year: 2027, month: 11, day: 30).week.adding(weeks: -3))
        #expect(draft.goals.isEmpty && draft.workDays == .workdays && !draft.usesPowerHours && draft.powerHourMinutes == 50)
        #expect(draft.planningMethod == .prompt && draft.chatTarget == .chatGPT && draft.step == 0 && draft.name.isEmpty)
        let spring = OnboardingDraft.defaultGoalYear(today: DayKey(year: 2028, month: 2, day: 29))
        #expect(spring.start == DayKey(year: 2028, month: 2, day: 1) && spring.end == DayKey(year: 2029, month: 1, day: 31))
        let january = OnboardingDraft.defaultGoalYear(today: DayKey(year: 2027, month: 1, day: 5))
        #expect(january.start == DayKey(year: 2027, month: 1, day: 1) && january.end == DayKey(year: 2027, month: 12, day: 31))
        // The goal year as the app keeps it: the default motto when none is given, start and end in order.
        #expect(draft.goalPeriod.motto == OnboardingDraft.defaultMotto)
        var swapped = draft
        swapped.goalYearStart = draft.goalYearEnd
        swapped.goalYearEnd = draft.goalYearStart
        swapped.motto = "  Mehr draußen sein.  "
        #expect(swapped.goalPeriod.start == draft.goalYearStart && swapped.goalPeriod.end == draft.goalYearEnd)
        #expect(swapped.goalPeriod.motto == "Mehr draußen sein.")
    }

    @Test func editingGoals() {
        var draft = OnboardingDraft(today: OnbCoreStarterFixture.today)
        let health = StarterLibrary.goals[0]
        let added = draft.toggle(health)
        #expect(added && draft.contains(health) && draft.goals.count == 1)
        draft.spendingGoalID = draft.goals[0].id
        let removed = draft.toggle(health)
        #expect(removed && !draft.contains(health) && draft.goals.isEmpty)
        #expect(draft.spendingGoalID == nil, "removing the goal clears the spending choice")
        let own = draft.addGoal(title: "  Garten  ", intent: "Ein Beet anlegen.")
        #expect(own?.title == "Garten" && own?.categories.map(\.title) == ["Garten"] && own?.starterID == nil)
        // At most 12 goals.
        for starter in StarterLibrary.goals { draft.add(starter) }
        #expect(draft.goals.count == OnboardingDraft.maxGoals && OnboardingDraft.maxGoals == 12 && !draft.canAddGoal)
        let thirteenth = draft.add(StarterLibrary.goals[0])
        let ownThirteenth = draft.addGoal(title: "Noch eins")
        #expect(!thirteenth && ownThirteenth == nil)
        #expect(draft.goals.count == 12)
        // What is built: goals with a title; chosen trackers only.
        draft.goals[1].title = " "
        #expect(draft.liveGoals.count == 11)
        let chosen = draft.liveGoals.reduce(0) { $0 + $1.chosenTrackers.count }
        #expect(draft.chosenTrackerCount == chosen && chosen > 0)
        draft.weeklyRules = ["Sonntag frei", "  ", "Dienstag Lauftreff"]
        #expect(draft.liveRules == ["Sonntag frei", "Dienstag Lauftreff"])
    }

    @Test func draftIsSavedAndReadBack() throws {
        var draft = OnboardingDraft.sample(today: OnbCoreStarterFixture.today)
        draft.workDays = DayMask([.monday, .tuesday, .thursday])
        draft.spendingGoalID = draft.goals[0].id
        draft.chatTarget = .other
        draft.chatName = "Mein Chat"
        draft.chatURL = "https://chat.example.org"
        draft.usesPowerHours = true
        draft.goals[0].categories[0].isWork = true
        draft.goals[0].categories[0].powerHoursPerWeek = 6
        draft.step = 4
        let data = try #require(draft.data)
        let read = try #require(OnboardingDraft(data: data))
        #expect(read == draft)
        let object = try #require(JSONText.object(String(decoding: data, as: UTF8.self)))
        #expect(object["goalYearStart"] == .string("2026-12-01") && object["reviewWeek"]?.stringValue?.hasPrefix("2027-W") == true)
        // An empty or partial draft reads with defaults; anything else is no draft.
        let empty = try #require(OnboardingDraft(data: Data("{}".utf8)))
        #expect(empty.goals.isEmpty && empty.workDays == .workdays && empty.planningMethod == .prompt && !empty.id.isEmpty)
        let partial = try #require(OnboardingDraft(data: Data(#"{"goals":[{"title":"Garten","categories":[{"title":"Beet"}]}],"workDays":"Mo-Fr","planningMethod":"manuell"}"#.utf8)))
        #expect(partial.goals.first?.title == "Garten" && partial.goals.first?.categories.first?.title == "Beet")
        #expect(partial.workDays == .workdays && partial.planningMethod == .manual)
        #expect(OnboardingDraft(data: Data("[1,2]".utf8)) == nil && OnboardingDraft(data: Data("kein json".utf8)) == nil)
    }

    @Test func sampleIsFixed() {
        let one = OnboardingDraft.sample(today: OnbCoreStarterFixture.today)
        let two = OnboardingDraft.sample(today: OnbCoreStarterFixture.today)
        #expect(one == two && one.goals.count == 3 && one.id == "demo")
        #expect(one.goals.map(\.starterID) == ["gesundheit", "lernen", "freunde"])
    }
}
