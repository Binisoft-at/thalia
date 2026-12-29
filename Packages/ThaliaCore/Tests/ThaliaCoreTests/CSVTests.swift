import Foundation
import Testing
import BinisoftKitCore
@testable import ThaliaCore

@Suite("Plan CSV")
struct PlanCSVTests {
    let week = WeekKey(year: 2026, week: 45)

    /// What the app would hold after importing `doc`.
    func existing(from doc: PlanCSV.Document) -> ExistingState {
        var state = ExistingState()
        for goal in doc.goals { state.goals[goal.key] = goal }
        for category in doc.categories { state.categories[category.key] = category }
        for week in doc.weeks { state.weeks[week.week.string] = week }
        for day in doc.days { state.days[day.day.string] = day }
        for item in doc.items { state.items[item.key] = item }
        for measure in doc.measures { state.measures[measure.key] = measure }
        for mark in doc.marks { state.marks[mark.key] = mark }
        for entry in doc.entries { var e = entry; e.order = 0; state.entries[entry.key] = e }
        for block in doc.work { state.work[block.id] = block }
        for note in doc.notes { state.notes[note.id] = note }
        for review in doc.reviews { state.reviews[review.key] = review }
        for score in doc.scores { state.scores[score.key] = score }
        return state
    }

    @Test func templateHasTenGoalsEighteenCategoriesAndOnlyTheItemsNeeded() {
        let doc = Template.week(week)
        #expect(doc.goals.count == 10)
        #expect(doc.categories.count == 18)
        let counts = Dictionary(grouping: doc.items, by: \.categoryKey).mapValues(\.count)
        #expect(counts.count == 18, "every category has at least one item")
        #expect(counts.values.allSatisfy { (1...6).contains($0) }, "no filler: \(counts)")
        let codes = Set(doc.measures.map(\.code))
        for item in doc.items where !item.measure.isEmpty {
            #expect(codes.contains(item.measure), "\(item.code) links to \(item.measure)")
        }
        for item in doc.items where item.schedule == .progress {
            #expect(doc.measures.first { $0.code == item.measure }?.period == .week, "\(item.code) needs a weekly target")
        }
        #expect(Set(doc.items.map(\.code)).count == doc.items.count)
        #expect(!doc.measures.contains { ["protein", "kalorien", "wasser", "plank", "training"].contains($0.code) }, "food and training are just checked")
    }

    @Test func templateRoundTripsThroughTheCSV() {
        let original = Template.week(week)
        let text = PlanCSV.export(original)
        #expect(text.hasPrefix(PlanCSV.header + "\n"))
        let parsed = PlanCSV.parse(text)
        #expect(parsed.skipped.isEmpty, "\(parsed.skipped)")
        #expect(parsed.warnings.isEmpty, "\(parsed.warnings)")
        #expect(parsed.goals == original.goals)
        #expect(parsed.categories.sortedByKey() == original.categories.sortedByKey())
        #expect(parsed.items.sortedForSheet() == original.items.sortedForSheet())
        #expect(parsed.measures.sorted { $0.position < $1.position } == original.measures.sorted { $0.position < $1.position })
        #expect(parsed.days.sorted { $0.day < $1.day } == original.days.sorted { $0.day < $1.day })
        #expect(parsed.weeks == original.weeks)
    }

    @Test func reimportingTheSameFileChangesNothing() {
        let text = Template.weekCSV(week)
        let first = ImportPreview(text: text, existing: ExistingState())
        #expect(first.items.creates == Template.week(week).items.count)
        #expect(first.hasChanges)
        let second = ImportPreview(text: text, existing: existing(from: first.document))
        #expect(!second.hasChanges, "\(second.lines)")
        #expect(second.items.unchanged == Template.week(week).items.count)
        #expect(second.replacedWeeks.isEmpty, "an unchanged file replaces nothing")
        #expect(second.removedItems.isEmpty)
    }

    @Test func revisedPlanUpdatesAndRemoves() {
        let original = Template.week(week)
        var revised = original
        revised.items.removeAll { $0.code == "1.1-05" }
        if let index = revised.items.firstIndex(where: { $0.code == "1.1-03" }) {
            revised.items[index].details = "160–180 g diese Woche."
        }
        let preview = ImportPreview(text: PlanCSV.export(revised), existing: existing(from: original))
        #expect(preview.items.updates == 1)
        #expect(preview.removedItems == ["2026-W45|1.1-05"])
        #expect(preview.replacedWeeks == [week])
        #expect(preview.lines.contains { $0.hasPrefix("KW45 wird ersetzt – ") && $0.hasSuffix(" gehen ins Archiv.") })
        #expect(!preview.document.warnings.contains { $0.contains("genau 10") }, "no ten-items rule any more")
    }

    @Test func resultsOnlyFileRemovesNothing() {
        let original = Template.week(week)
        let text = """
        type,id,date,value,note
        week,2026-W45,,,
        mark,1.1-01,2026-11-02,1,
        mark,1.1-02,2026-11-02,X,Restaurant
        """
        let preview = ImportPreview(text: text, existing: existing(from: original))
        #expect(preview.removedItems.isEmpty)
        #expect(preview.marks.creates == 2)
        #expect(preview.document.marks.last?.mark == .missed)
        #expect(preview.document.marks.last?.note == "Restaurant")
    }

    @Test func pastedChatGPTAnswerAndGermanHeaders() {
        let answer = """
        Hier ist deine Woche:

        ```csv
        typ,id,eltern,titel,beschreibung,tage,rhythmus,einheit,zielwert,zeitraum,verknüpfung,merkmale,datum,wert,notiz
        woche,KW46 2026,,Ruhige Woche,"Annahme: Mittwoch frei, ersetzt alte Vorgabe",,,,,,,,,,
        tag,Mi,,Frei,Feiertag,,,,,,,,,,
        messwert,protein,1.1,Protein,,,,g,>=150,tag,health:protein,,,,
        punkt,1.1-01,1.1,Protein erfassen,"Menge notieren, Schätzungen kennzeichnen",täglich,fix,,,,protein,,,,
        punkt,1.2-01,1.2,Tennis an der Wand,,"Di,Do,Sa",woche:2,,,,,,,,
        ```

        Annahmen: Mittwoch ist frei.
        """
        let doc = PlanCSV.parse(answer, knownCategories: ["1.1": "Ernährung und Gewicht", "1.2": "Training und Tennis"])
        #expect(doc.skipped.isEmpty, "\(doc.skipped)")
        let w46 = WeekKey(year: 2026, week: 46)
        #expect(doc.weeks.first?.week == w46)
        #expect(doc.weeks.first?.details == "Annahme: Mittwoch frei, ersetzt alte Vorgabe")
        #expect(doc.days.first?.day == w46.day(.wednesday))
        #expect(doc.days.first?.dayType == "Frei")
        #expect(doc.measures.first?.source == .health(.protein))
        #expect(doc.items.count == 2)
        #expect(doc.items[1].schedule == .weekly(2))
        #expect(doc.items[1].days.days == [.tuesday, .thursday, .saturday])
        #expect(doc.items[0].details == "Menge notieren, Schätzungen kennzeichnen")
    }

    @Test func problemsAreExplained() {
        let text = """
        type,id,parent,title,days,target
        item,1.1-01,1.1,Ohne Woche,,
        week,2026-W45,,,,
        item,9.9-01,9.9,Unbekannte Kategorie,,
        item,1.1-02,1.1,Komische Tage,irgendwann,
        item,1.1-03,1.1,Komisches Ziel,,viel
        item,1.1-04,1.1,,,
        quatsch,1,,,,
        """
        let doc = PlanCSV.parse(text, knownCategories: ["1.1": "Ernährung"])
        #expect(doc.skipped.contains { $0.contains("vor der ersten week-Zeile") })
        #expect(doc.skipped.contains { $0.contains("Kategorie 9.9 gibt es nicht") })
        #expect(doc.skipped.contains { $0.contains("Punkt ohne Titel") })
        #expect(doc.skipped.contains { $0.contains("unbekannter Typ") })
        #expect(doc.warnings.contains { $0.contains("Tage") && $0.contains("täglich angenommen") })
        #expect(doc.warnings.contains { $0.contains("Ziel") && $0.contains("ignoriert") })
        #expect(doc.items.count == 2)
    }

    @Test func missingTypeColumn() {
        let doc = PlanCSV.parse("title,notes\nMilk,\n")
        #expect(doc.isEmpty)
        #expect(doc.skipped.first?.contains("type") == true)
    }

    @Test func historyWeeksBeforeKW42UseTheOldModel() {
        let text = """
        type,id,value,flags
        week,2026-W30,6.4,
        week,2026-W43,7.1,
        week,2026-W44,6.9,alt
        """
        let doc = PlanCSV.parse(text)
        #expect(doc.weeks.map(\.isOldScoring) == [true, false, true])
        #expect(doc.weeks.first?.recordedScore == 6.4)
        #expect(ImportPreview(document: doc, existing: ExistingState()).headline.contains("Wertung 6,4"))
    }

    @Test func resultsRoundTrip() {
        var doc = PlanCSV.Document()
        let day = week.monday
        doc.weeks = [WeekRecord(week: week)]
        doc.marks = [MarkRecord(week: week, itemCode: "1.1-01", day: day, mark: .partial, note: "halbe Portion")]
        doc.entries = [EntryRecord(code: "protein", day: day, value: 155, estimate: true),
                       EntryRecord(code: "notiz", day: day, value: nil, text: "Text, mit Komma")]
        doc.work = [WorkRecord(id: "w1", day: day, categoryKey: "3.2", task: "Landingpage", result: "Hero fertig", powerHours: 1, nextStep: "Screenshots"),
                    WorkRecord(id: "w2", day: day, categoryKey: "3.3", task: "Lena – Mathe", powerHours: 0.25)]
        doc.notes = [NoteRecord(id: "n1", day: day, kind: .idea, text: "Newsletter")]
        doc.reviews = [ReviewRecord(scope: day.string, field: "verhalten", text: "Ruhig\nund klar"),
                       ReviewRecord(scope: week.string, field: "wiederholen", text: "Erster Block vor 9")]
        doc.scores = [ScoreRecord(categoryKey: "4", day: day, score: 0, reason: "Persönliche Regel")]
        let parsed = PlanCSV.parse(PlanCSV.export(doc))
        #expect(parsed.skipped.isEmpty, "\(parsed.skipped)")
        #expect(parsed.marks == doc.marks)
        #expect(parsed.entries.sorted { $0.code < $1.code } == doc.entries.sorted { $0.code < $1.code })
        #expect(parsed.work == doc.work)
        #expect(parsed.notes == doc.notes)
        #expect(parsed.reviews.sorted { $0.key < $1.key } == doc.reviews.sorted { $0.key < $1.key })
        #expect(parsed.scores == doc.scores)
    }

    @Test func slugs() {
        #expect(PlanCSV.slug("Zweite Aufschläge") == "zweite_aufschlaege")
        #expect(PlanCSV.slug("Protein (g)") == "protein_g")
    }
}

@Suite("Demo, prompt, report, reminders, tour")
struct ContentTests {
    let today = DayKey(year: 2026, month: 11, day: 4)

    @Test func demoIsDeterministicAndConsistent() {
        let a = Demo.content(today: today)
        let b = Demo.content(today: today)
        #expect(a.document.marks == b.document.marks)
        #expect(a.document.entries == b.document.entries)
        #expect(a.closedDays.contains(today.adding(days: -1)))
        #expect(!a.closedDays.contains(today))
        #expect(a.closedWeeks == [today.week.adding(weeks: -1)])
        #expect(a.document.items.count == 2 * Template.week(today.week).items.count)
        #expect(a.document.weeks.contains { $0.isOldScoring })
        // It survives its own export and re-import.
        let parsed = PlanCSV.parse(PlanCSV.export(a.document))
        #expect(parsed.skipped.isEmpty, "\(parsed.skipped.prefix(3))")
        #expect(parsed.marks.count == a.document.marks.count)
    }

    @Test func demoWeekScoresSensibly() {
        let content = Demo.content(today: today, history: false)
        let doc = content.document
        var marks: [String: Mark] = [:]
        for mark in doc.marks { if let m = mark.mark { marks[WeekData.markKey(mark.itemCode, mark.day)] = m } }
        let score = Scorer.score(WeekData(week: today.week, goals: doc.goals, categories: doc.categories, items: doc.items, marks: marks))
        let overall = score.overall ?? 0
        #expect(overall > 5 && overall < 9.5, "\(overall)")
        // A goal waits while one of its categories has nothing countable and still something blank
        // (U18.1) – mid-week that can be one or two goals.
        #expect(score.goalsScored >= 8)
        #expect((score.days[today]?.blank ?? 0) > 0, "today is still being filled in")
    }

    /// v8: `-Demo` launches show a sick Friday in the current week; the practice page stays normal.
    @Test func demoHasASickFriday() {
        let saturday = DayKey(year: 2026, month: 11, day: 7)
        let week = saturday.week
        let friday = week.day(.friday)
        let content = Demo.content(today: saturday)
        let doc = content.document
        #expect(Demo.sickDay(today: saturday) == friday)
        #expect(doc.days.first { $0.day == friday }?.dayType == "Krank")
        #expect(doc.days.filter { DayTypes.isExcused($0.dayType) && week.contains($0.day) }.map(\.day) == [friday], "only this week's Friday")
        // v9: the other excused day is the archive week's holiday Saturday.
        #expect(doc.days.filter { DayTypes.isExcused($0.dayType) && !week.contains($0.day) }.map(\.day)
                == [Demo.archiveWeek(today: saturday).day(.saturday)])
        #expect(!doc.marks.contains { $0.day == friday }, "nothing is due on a sick day")
        #expect(!doc.work.contains { $0.day == friday })
        #expect(doc.entries.contains { $0.day == friday }, "values can still be entered")
        #expect(content.closedDays.contains(friday))
        #expect(doc.marks.contains { $0.day == friday.adding(days: -7) }, "last week's Friday is a normal day")

        var marks: [String: Mark] = [:]
        for mark in doc.marks where mark.week == week { if let m = mark.mark { marks[WeekData.markKey(mark.itemCode, mark.day)] = m } }
        let types = Dictionary(doc.days.map { ($0.day, $0.dayType) }, uniquingKeysWith: { _, last in last })
        let excused = DayTypes.excusedDays(week.days) { types[$0] ?? "" }
        #expect(excused == [friday])
        let data = WeekData(week: week, goals: doc.goals, categories: doc.categories, items: doc.items.filter { $0.week == week },
                            marks: marks, excusedDays: excused)
        let score = Scorer.score(data)
        #expect(score.days[friday]?.isExcused == true)
        #expect(!score.isExcused, "one sick day doesn't excuse the week")
        #expect(score.overall != nil)
        #expect(score.excusedDays == [friday])

        // The tour's practice page: no sick day, so every step has something to mark.
        let practice = Demo.content(today: friday, history: false)
        #expect(Demo.sickDay(today: friday, history: false) == nil)
        #expect(!practice.document.days.contains { DayTypes.isExcused($0.dayType) })
        #expect(practice.document.marks.contains { $0.day == friday })
        // It survives export and re-import with the day type.
        let parsed = PlanCSV.parse(PlanCSV.export(doc))
        #expect(parsed.days.first { $0.day == friday }?.dayType == "Krank")
    }

    /// v13: on a Friday the sick day moves to Thursday – the Today screenshot shows an ordinary day.
    @Test func demoOnAFridayKeepsTodayOrdinary() {
        let friday = DayKey(year: 2026, month: 12, day: 4)
        let thursday = friday.adding(days: -1)
        #expect(Demo.sickDay(today: friday) == thursday)
        let doc = Demo.content(today: friday).document
        #expect(doc.days.first { $0.day == thursday }?.dayType == "Krank")
        #expect(!DayTypes.isExcused(doc.days.first { $0.day == friday }?.dayType ?? ""), "today is a normal day")
        #expect(!doc.marks.contains { $0.day == thursday }, "nothing is due on the sick day")
    }

    @Test func promptListsManualChanges() {
        let week = WeekKey(year: 2026, week: 46)
        let change = PlanChangeRecord(week: week.adding(weeks: -1), kind: .added, target: .measure, code: "plank", title: "Plank",
                                      detail: "min, ≥3 pro Tag", carryOver: true)
        let temporary = PlanChangeRecord(week: week.adding(weeks: -1), kind: .deleted, target: .item, code: "1.1-02", title: "Essfenster",
                                         carryOver: false)
        let text = PlanPrompt.text(for: week, goals: Template.goals, categories: Template.categories, measures: [], lastWeekReport: nil,
                                   changes: [change, temporary])
        #expect(text.contains("Messwert neu: Plank (plank) – min, ≥3 pro Tag → dauerhaft übernehmen"))
        #expect(text.contains("Punkt gelöscht: Essfenster (1.1-02) → nur diese Woche, nicht übernehmen"))
    }

    @Test func promptDefinesTheFormatAndCarriesTheStructure() {
        let week = WeekKey(year: 2026, week: 46)
        let template = Template.week(week)
        let text = PlanPrompt.text(for: week, goals: template.goals, categories: template.categories, measures: template.measures,
                                   lastWeekReport: "# Wochenbericht KW45")
        #expect(text.contains("\n" + PlanCSV.header + "\n"))
        #expect(text.contains("so viele Punkte wie nötig"))
        #expect(text.contains("schedule fortschritt"))
        #expect(!text.contains("genau 10"))
        #expect(text.contains("- 1 Fit Body: 1.1 Ernährung und Gewicht · 1.2 Training und Tennis"))
        #expect(text.contains("- stammloop_ph: stammloop (PH, >=8 pro Woche, arbeit:3.2)"))
        #expect(text.contains("# Wochenbericht KW45"))
        #expect(text.hasSuffix("## Mein Rückblick und Plan für KW46:\n"))
        // The example in the prompt is valid input.
        let example = PlanCSV.parse(PlanPrompt.exampleCSV(week), knownCategories: ["1.1": "a", "1.2": "b", "2.2": "j", "3.2": "s", "4": "c"])
        #expect(example.skipped.isEmpty, "\(example.skipped)")
        #expect(example.items.count == 6)
        #expect(example.items.contains { $0.secondary } && example.items.contains { $0.dayRule == .workOnly })
        #expect(text.contains("nebensache") && text.contains("„arbeit“"))
    }

    @Test func weekReportShowsScoreAndReality() {
        let content = Demo.content(today: today)
        let doc = content.document
        let previous = today.week.adding(weeks: -1)
        let input = WeekReportInput(
            week: doc.weeks.first { $0.week == previous }!, goals: doc.goals, categories: doc.categories, items: doc.items,
            measures: doc.measures, marks: doc.marks, days: doc.days, entries: doc.entries, work: doc.work, notes: doc.notes,
            reviews: doc.reviews, closedDays: Set(content.closedDays), isClosed: true, today: today
        )
        let text = WeekReport.markdown(input)
        #expect(text.hasPrefix("# Wochenbericht KW44 2026 (26. Okt. – 1. Nov.)"))
        #expect(text.contains("**Wochenwertung: "))
        #expect(text.contains("10/10 Ziele bewertet"))
        #expect(text.contains("| 1 Fit Body |"))
        #expect(text.contains("PH × 50 min"))
        #expect(text.contains("## Wochenreflexion"))
        #expect(text.contains("Wiederholen statt steigern") || text.contains("wiederholen"))
        #expect(text.contains("Verhalten, nicht Ergebnisse"))
    }

    @Test func remindersUseApplesWeekdays() {
        var settings = ReminderSettings()
        // v11 P4.17: no repeating reminders any more – mornings and the weekly review are planned per day.
        #expect(settings.requests().isEmpty)
        let mornings = settings.morningRequests(from: today, isSkipped: { _ in false })
        #expect(mornings.count == 5, "Mon–Fri of the next 7 days")
        #expect(mornings.allSatisfy { $0.destination == "today" && $0.hour == 8 && $0.minute == 15 })
        let weeklies = settings.weeklyRequests(from: today, isClosed: { _ in false }, hasPlan: { _ in false })
        #expect(weeklies.count == 1 && weeklies.first?.day.weekday == .sunday)
        #expect(weeklies.first?.destination == "close-week:\(today.week.string)")
        #expect(DayKey(year: 2026, month: 11, day: 8).weekday.gregorianWeekday == 1, "Apple's weekday: Sunday = 1")
        let evenings = settings.eveningRequests(from: today, isClosed: { _ in false })
        #expect(evenings.first?.hour == 21)
        #expect(evenings.first?.minute == 45)
        #expect(evenings.first?.id == "thalia.evening.2026-11-04")
        settings.morning = false
        settings.weekly = false
        #expect(settings.requests().isEmpty)
    }

    @Test func tourCatalogIsValid() {
        #expect(ThaliaTour.catalog.problems().isEmpty)
        // v12 (TASKS-v12 §1.7): tour version 12 – "Planbasis" after the planning card. v11 (TASKS-v11 P1.19):
        // "Sicherung" and "Genauer gerechnet"; "Health am Mac und auf der Watch" only with
        // `catalog(healthShare: true)` (V11Tests).
        // v13 (TASKS-v13 §2): tour version 13 – "Rückmeldung im Wochenabschluss" after "Planbasis", "Werte kommen aus deinen
        // Apps" after "Verbundene Apps".
        #expect(ThaliaTour.version == 23)
        // Kv14 (tour 23) without the TestFlight step: welcome, 54 steps, finish (tour 22: 55 cards, tour 21: 52, tour 20: 51,
        // 1.19: 50, v18: 49, v17: 48, v16: 31).
        #expect(ThaliaTour.catalog.allSteps.count == 56)
        #expect(ThaliaTour.catalog.steps(newerThan: 0).first?.id == "welcome")
        #expect(ThaliaTour.catalog.steps(newerThan: ThaliaTour.version).isEmpty)
        // v14 took the tour → "Neu in Thalia" with the two v15 cards (V15Tests); v13 → also the v14 card.
        #expect(ThaliaTour.catalog.steps(newerThan: 13).filter { $0.since <= 16 }.map(\.id) == ["whats-new", "day-hints", "today-head", "reminder-counts", "catch-up", "app-day", "finish"])
        // v12 took the tour → "Neu in Thalia" with the two v13 cards and the v14 card.
        let v13 = ThaliaTour.catalog.steps(newerThan: 12).filter { $0.since <= 16 }.map(\.id)
        #expect(v13 == ["whats-new", "day-hints", "today-head", "reminder-counts", "feedback", "catch-up", "app-values", "app-day", "finish"])
        // v11 took the tour → the v12 card and the v13 cards.
        let v12 = ThaliaTour.catalog.steps(newerThan: 11).filter { $0.since <= 16 }.map(\.id)
        #expect(v12 == ["whats-new", "day-hints", "today-head", "reminder-counts", "plan-basis", "feedback", "catch-up", "app-values", "app-day", "finish"])
        // v10 took the tour → the v12 card, the two v11 cards and the v13 cards.
        let v11 = ThaliaTour.catalog.steps(newerThan: 10).filter { $0.since <= 16 }.map(\.id)
        #expect(v11 == ["whats-new", "day-hints", "today-head", "reminder-counts", "plan-basis", "feedback", "catch-up", "app-values", "app-day", "backup", "rules-11", "finish"])
        // v9 took the tour → the four v10 cards and the newer cards.
        let v10 = ThaliaTour.catalog.steps(newerThan: 9).filter { $0.since <= 16 }.map(\.id)
        #expect(v10 == ["whats-new", "day-hints", "today-head", "reminder-counts", "plan-basis", "feedback", "catch-up", "goal-results", "reading", "segments",
                        "connected-apps", "app-values", "app-day", "backup", "rules-11", "finish"])
        // v8 took the tour → the v9 card and the newer cards.
        let v9 = ThaliaTour.catalog.steps(newerThan: 8).filter { $0.since <= 16 }.map(\.id)
        #expect(v9 == ["whats-new", "day-hints", "today-head", "reminder-counts", "plan-basis", "feedback", "catch-up", "archive", "goal-results", "reading", "segments",
                       "connected-apps", "app-values", "app-day", "backup", "rules-11", "finish"])
        // v7 took the tour → the three v8 cards and the newer cards.
        let v8 = ThaliaTour.catalog.steps(newerThan: 7).filter { $0.since <= 16 }.map(\.id)
        #expect(v8 == ["whats-new", "day-hints", "excused", "today-head", "reminder-counts", "plan-basis", "feedback", "catch-up", "past-weeks", "archive", "goal-results",
                       "reading", "segments", "range-pdf", "connected-apps", "app-values", "app-day", "backup", "rules-11", "finish"])
        // v6 took the tour → the eight v7 steps and the newer cards, in tour order.
        let v7 = ThaliaTour.catalog.steps(newerThan: 6).filter { $0.since <= 16 }.map(\.id)
        #expect(v7 == ["whats-new", "day", "day-hints", "excused", "mark", "today-head", "work", "measure", "reminder-counts", "glance", "week", "plan-basis", "feedback",
                       "catch-up", "past-weeks", "archive", "review", "goal-results", "reading", "segments", "range-pdf", "everywhere", "connected-apps", "app-values",
                       "app-day", "backup", "rules-11", "finish"])
        // The new cards name the window's three ways and the sick-day rule in the app's words.
        let steps = Dictionary(uniqueKeysWithValues: ThaliaTour.catalog.allSteps.map { ($0.id, $0) })
        let pastWeeks = steps["past-weeks"]?.body ?? ""
        // v11 P1.18: the switch is called „Vom Plan“.
        for way in ["„Vom Plan“", "„Mit ChatGPT“", "„Nur Wertung“"] {
            #expect(pastWeeks.contains(way), "\(way)")
            #expect(steps["past-weeks"]?.macBody.contains(way) == true, "\(way)")
        }
        #expect(steps["excused"]?.body.contains("„Krank“ oder „Urlaub“") == true)
        #expect(steps["excused"]?.body.contains("zählt halb") == true)
        #expect(steps["range-pdf"]?.macBody.contains("⌥⌘P") == true)
        // v9: the archive card names the two scores and the replace switch in the app's words.
        for text in [steps["archive"]?.body ?? "", steps["archive"]?.macBody ?? ""] {
            for phrase in ["laut Unterlagen", "„Nach heutigen Regeln“", "„Ohne Zuordnung (Archiv)“", "„Archivdaten dieser Wochen ersetzen“"] {
                #expect(text.contains(phrase), "\(phrase)")
            }
        }
        for step in ThaliaTour.catalog.allSteps where step.since >= 8 {
            #expect(!step.body.contains(" du ") && !step.body.contains("deine"), "\(step.id)")
        }
        // v1 took the tour → everything since v2, but not the unchanged undo step.
        let whatsNew = ThaliaTour.catalog.steps(newerThan: 1).map(\.id)
        #expect(whatsNew.first == "whats-new")
        #expect(whatsNew.contains("create") && whatsNew.contains("close") && !whatsNew.contains("undo"))
        // The merged cards are gone.
        let ids = Set(ThaliaTour.catalog.allSteps.map(\.id))
        for removed in ["colours", "described", "weekly-goals", "share", "pdf"] {
            #expect(!ids.contains(removed))
        }
    }

    @Test func tourGlanceTicksOff() {
        var page = ThaliaTourSnapshot()
        var progress = TourProgress(steps: ThaliaTour.catalog.allSteps, start: page, startAt: "glance")
        page.isGlanceOpen = true
        let opened = progress.observe(page)
        #expect(opened)
    }

    @Test func tourStepsTickOff() {
        var page = ThaliaTourSnapshot()
        page.markSummary = "✓ 3"
        var progress = TourProgress(steps: ThaliaTour.catalog.allSteps, start: page, startAt: "mark")
        page.markSummary = "✓ 4"
        let marked = progress.observe(page)
        #expect(marked)

        var undo = TourProgress(steps: ThaliaTour.catalog.allSteps, start: page, startAt: "undo")
        page.trashedWorkCount = 1
        let deleted = undo.observe(page)
        page.trashedWorkCount = 0
        let restored = undo.observe(page)
        #expect(!deleted)
        #expect(restored)
    }

    @Test func todaySummaryComparesContent() throws {
        var a = TodaySummary.placeholder
        var b = a
        b.updatedAt = Date(timeIntervalSince1970: 99)
        #expect(a.hasSameContent(as: b))
        a.powerHours = 3
        #expect(!a.hasSameContent(as: b))
        #expect(!a.hasSameContent(as: nil))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("thalia-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = SnapshotFile<TodaySummary>(folder: folder, name: TodaySummary.fileName)
        try file.write(.placeholder)
        #expect(file.read() == .placeholder)
    }

    /// Runs only with a real export: THALIA_REAL_FILE=/path/to/export.csv swift test
    @Test(.enabled(if: ProcessInfo.processInfo.environment["THALIA_REAL_FILE"] != nil))
    func realFileImports() throws {
        let path = try #require(ProcessInfo.processInfo.environment["THALIA_REAL_FILE"])
        let text = CSV.decode(try Data(contentsOf: URL(fileURLWithPath: path)))
        let preview = ImportPreview(text: text, existing: ExistingState())
        print("Real file: \(preview.headline)\n\(preview.lines.joined(separator: "\n"))\n\(preview.document.warnings.joined(separator: "\n"))")
        #expect(preview.hasChanges)
    }
}
