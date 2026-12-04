import Foundation
import Testing
@testable import ThaliaCore

// George's `cardio.done` (the cardio part of a workout with a strength and a cardio part; George docs/THALIA.md):
// counted 1 per fact like the other `*.done` kinds, read by `app:george:cardio[=<template>]`, a fact id once.
// The strength part of the same appointment stays `workout.done`. Neutral labels only ("Ganzkörper A", "Lauf locker").

@Suite("cardio.done from George")
struct CardioExchangeTests {
    /// The fixture's templates (George writes `UUID.uuidString`, upper case).
    static let templateA = "6B1E2C3D-4F50-4A61-9B72-8C93D4A5B6C7"
    static let templateB = "2F3A4B5C-6D7E-4F80-9A1B-2C3D4E5F6A7B"
    static let session = "9D8C7B6A-5F4E-4D3C-8B2A-1F0E9D8C7B6A"
    let week = WeekKey(year: 2026, week: 47)
    let saturday = V10.day(11, 21)

    func fixture() throws -> ExchangeDayFile {
        try V10.dayFile("George/exchange/days/2026-11-21.json", folder: "George")
    }

    func cardio(id: String = "cardio-" + CardioExchangeTests.session, ref: String = CardioExchangeTests.templateA) -> ExchangeFact {
        ExchangeFact(id: id, kind: "cardio.done", ref: ref, refTitle: ref == CardioExchangeTests.templateA ? "Ganzkörper A" : "Lauf locker",
                     title: "Ganzkörper A · Cardio", at: "2026-11-21T18:40:00+01:00")
    }

    func workout(id: String = "wo-" + CardioExchangeTests.session) -> ExchangeFact {
        ExchangeFact(id: id, kind: "workout.done", ref: CardioExchangeTests.templateA, refTitle: "Ganzkörper A", title: "Ganzkörper A",
                     at: "2026-11-21T18:40:00+01:00")
    }

    func file(_ facts: [ExchangeFact], at time: String = "19:30:00") -> ExchangeDayFile {
        ExchangeDayFile(source: "george", day: saturday.string, generatedAt: "2026-11-21T\(time)+01:00", facts: facts)
    }

    func source(_ raw: String) throws -> AppSource {
        try #require(AppSource(raw: raw))
    }

    @Test func theKindIsKnownAndCountedWithoutValue() throws {
        #expect(ExchangeKind(rawValue: "cardio.done") == .cardioDone)
        let day = try fixture()
        #expect(day.facts.map(\.knownKind) == [.workoutDone, .cardioDone])
        let fact = try #require(day.facts.last)
        #expect(fact.isKnown && fact.isFromApp && fact.value == nil && fact.metric == nil)
        #expect(fact.id == "cardio-" + Self.session && fact.ref == Self.templateA && fact.title == "Ganzkörper A · Cardio")
        // Upper case in the file still reads as the kind.
        #expect(ExchangeFact(id: "c1", kind: "Cardio.Done").knownKind == .cardioDone)
    }

    @Test func eachPartCountsOnItsOwn() throws {
        let facts = try fixture().facts
        func count(_ raw: String) throws -> Double? { try source(raw).dayValue(facts)?.value }
        #expect(try count("app:george:workout") == 1, "the strength part")
        #expect(try count("app:george:workout=\(Self.templateA)") == 1, "a template's existing link keeps counting its strength part")
        #expect(try count("app:george:cardio") == 1)
        #expect(try count("app:george:cardio=\(Self.templateA)") == 1)
        #expect(try count("app:george:cardio=\(Self.templateB)") == nil, "another template's cardio parts: nothing")
        // Cardio only (no strength part): no workout, one cardio unit.
        let cardioOnly = [cardio()]
        #expect(try source("app:george:workout").dayValue(cardioOnly)?.value == nil)
        #expect(try source("app:george:cardio").dayValue(cardioOnly)?.value == 1)
        // A cardio part with a value still counts 1 – `value` is not read for `*.done`.
        var withValue = cardio()
        withValue.value = 42
        #expect(try source("app:george:cardio").dayValue([withValue])?.value == 1)
        // From Apple Health: never.
        var health = cardio()
        health.origin = ExchangeOrigin.health.rawValue
        #expect(try source("app:george:cardio").dayValue([health])?.value == nil)
    }

    @Test func theWeekGetsValuesAndTicks() throws {
        let link = "app:george:cardio=\(Self.templateA)"
        let measures = [
            MeasureRecord(week: week, code: "workouts", categoryKey: "1.2", title: "Workouts", unit: "Stück", source: MeasureSource(raw: "app:george:workout")),
            MeasureRecord(week: week, code: "cardio", categoryKey: "1.2", title: "Cardio", unit: "Stück", source: MeasureSource(raw: "app:george:cardio")),
            MeasureRecord(week: week, code: "cardio_a", categoryKey: "1.2", title: "Cardio A", unit: "Stück", source: MeasureSource(raw: link)),
            MeasureRecord(week: week, code: "cardio_b", categoryKey: "1.2", title: "Cardio B", unit: "Stück",
                          source: MeasureSource(raw: "app:george:cardio=\(Self.templateB)")),
        ]
        let items = [ItemRecord(week: week, code: "1.2-01", categoryKey: "1.2", title: "Cardio nach dem Training", measure: "cardio_a"),
                     ItemRecord(week: week, code: "1.2-02", categoryKey: "1.2", title: "Cardio-Teil", measure: "app:george:cardio")]
        let categories = [CategoryRecord(key: "1.2", goalKey: "1", title: "Sport / Verein")]
        let day = try fixture()
        let effect = ExchangeDerivation.week(week, inbox: [day], items: items, measures: measures, categories: categories)
        func value(_ code: String) -> Double? { effect.entries.first { $0.code == code && $0.day == saturday }?.value }
        #expect(value("workouts") == 1 && value("cardio") == 1 && value("cardio_a") == 1)
        #expect(value("cardio_b") == nil)
        #expect(value("app:george:cardio") == 1, "an item linked to the text directly: its hidden measure")
        #expect(effect.marks.filter { $0.day == saturday }.map(\.itemCode) == ["1.2-01", "1.2-02"])
        #expect(effect.markLabels["1.2-01|2026-11-21"] == "⇄ George · Cardio · Ganzkörper A", "not the strength tick's text")
        #expect(effect.unused.isEmpty && effect.ignored == 0, "no longer „nicht verwendet“")
        // A result counting the cardio parts over the year.
        let result = GoalResult(goalKey: "1", title: "Cardio-Einheiten", kind: .count, source: link)
        #expect(result.appSeries(inbox: [day]) == [saturday: 1])
    }

    @Test func aRepeatedIdCountsOnce() throws {
        // A writer repeating the cardio fact (sync duplicated the workout), and the same file from two devices.
        let repeated = file([workout(), cardio(), cardio()])
        #expect(ExchangeDerivation.latest([repeated, repeated]).first?.facts.map(\.knownKind) == [.workoutDone, .cardioDone])
        let all = try source("app:george:cardio")
        let workouts = try source("app:george:workout")
        let templateB = try source("app:george:cardio=\(Self.templateB)")
        #expect(ExchangeDerivation.series(all, inbox: [repeated, repeated]) == [saturday: 1])
        #expect(ExchangeDerivation.series(workouts, inbox: [repeated]) == [saturday: 1])
        let measures = [MeasureRecord(week: week, code: "cardio", categoryKey: "1.2", title: "Cardio", unit: "Stück", source: .app(all))]
        let effect = ExchangeDerivation.week(week, inbox: [repeated], items: [], measures: measures)
        #expect(effect.entries.first { $0.code == "cardio" }?.value == 1)
        #expect(ExchangeOverview.summaries(inbox: [repeated], today: V10.today).first?.factCount == 2)
        #expect(ExchangeOverview.arrivals(inbox: [repeated], today: V10.today).count == 2)
        // Two cardio parts of two appointments on one day: two.
        let two = file([cardio(), cardio(id: "cardio-other", ref: Self.templateB)])
        #expect(ExchangeDerivation.series(all, inbox: [two]) == [saturday: 2])
        #expect(ExchangeDerivation.series(templateB, inbox: [two]) == [saturday: 1])
    }

    @Test func theLinkRoundTrips() throws {
        // Exactly as George builds it (`ThaliaExport.cardioLink`): George finds the measure by this text.
        let raw = "app:george:cardio=\(Self.templateA)"
        let cardio = try source(raw)
        #expect(cardio.source == "george" && cardio.kind == "cardio" && cardio.ref == Self.templateA && cardio.raw == raw)
        #expect(cardio.countedKind == .cardioDone && cardio.isKnown && cardio.summedKind == nil && cardio.metric == nil)
        #expect(cardio.suggestedUnit == "Stück" && !cardio.requiresRef)
        let all = try source("app:george:cardio")
        #expect(all.raw == "app:george:cardio" && all.ref == nil && all.countedKind == .cardioDone)
        #expect(try source("app:george:cardio.done=\(Self.templateA)") == cardio, "the fact's kind reads as the same source")
        #expect(MeasureSource(raw: raw) == .app(cardio) && MeasureSource(raw: raw).raw == raw)
        #expect(ResultSource(raw: raw) == .app(cardio) && ResultSource(raw: raw).raw == raw)
        // Labels and the editor's choices: the template from George's source.json, no ref kind of its own.
        guard case .success(let info) = ExchangeReader.source(try V10.fixture("George/exchange/source.json"), folder: "George") else {
            Issue.record("George source.json")
            return
        }
        #expect(cardio.kindTitle == "Cardio-Einheiten")
        #expect(cardio.label(refs: info.refs) == "George · Cardio-Einheiten · Ganzkörper A")
        #expect(MeasureSource(raw: "app:george:cardio").label == "George · Cardio-Einheiten")
        #expect(cardio.refChoices(info.refs).map(\.id) == AppSource(source: "george", kind: "workout").refChoices(info.refs).map(\.id))
        #expect(cardio.refChoices(info.refs).contains { $0.id == Self.templateB })
        #expect(AppSource.kindChoices.prefix(2) == ["workout", "cardio"], "offered right after Workouts")
        // Thalia's catalog carries the link unchanged.
        let catalog = ExchangeCatalog.thalia(goals: [], categories: [], measures: [
            MeasureRecord(week: week, code: "cardio", categoryKey: "1.2", title: "Cardio", unit: "Stück", source: MeasureSource(raw: raw)),
        ], results: [], week: week)
        #expect(catalog.measures.map(\.link) == [raw])
    }

    @Test func thePlanCarriesTheLink() throws {
        let raw = "app:george:cardio=\(Self.templateA)"
        let csv = """
        type,id,parent,title,description,days,schedule,unit,target,period,link,flags,date,value,note
        week,\(week.string),,,,,,,,,,,,,
        measure,cardio,1.2,Cardio,,,,Stück,>=2,woche,\(raw),,,,
        item,1.2-01,1.2,Cardio nach dem Training,,täglich,fix,,,,cardio,,,,
        item,1.2-02,1.2,Cardio-Teil,,täglich,fix,,,,app:george:cardio,,,,
        """
        let doc = PlanCSV.parse(csv, knownCategories: ["1.2": "Sport / Verein"])
        #expect(doc.measures.first?.source.raw == raw && doc.measures.first?.isApp == true)
        #expect(doc.items.map(\.measure) == ["cardio", "app:george:cardio"])
        #expect(!doc.warnings.contains { $0.contains("verknüpfter Messwert") }, "a direct app: link needs no measure row")
        #expect(PlanCSV.parse(PlanCSV.export(doc), knownCategories: ["1.2": "Sport / Verein"]).measures.first?.source.raw == raw)
        // The planning prompt names the link.
        let template = Template.week(week)
        let prompt = PlanPrompt.text(for: week, goals: template.goals, categories: template.categories, measures: template.measures,
                                     lastWeekReport: nil)
        #expect(prompt.contains("app:george:cardio=tpl-1 deren Cardio-Teile"))
    }

    @Test func settingsShowWhatArrived() throws {
        let day = try fixture()
        let summary = try #require(ExchangeOverview.summaries(inbox: [day], today: V10.today).first)
        #expect(summary.factCount == 2 && summary.unused == 0 && summary.ignored == 0)
        let arrivals = ExchangeOverview.arrivals(inbox: [day], today: V10.today)
        #expect(arrivals.map(\.detail) == ["Workout · Ganzkörper A", "Cardio · Ganzkörper A"])
        #expect(arrivals.map(\.title) == ["Ganzkörper A", "Ganzkörper A · Cardio"] && arrivals.allSatisfy(\.isUsed))
    }

    @Test func filesWithoutCardioCountAsBefore() throws {
        // The day before cardio parts: two workouts from the app, one from Health – the same counts as ever.
        let before = try V10.dayFile("George/exchange/days/2026-11-22.json", folder: "George")
        #expect(try source("app:george:workout").dayValue(before.facts)?.value == 2)
        #expect(try source("app:george:workout=tpl-1").dayValue(before.facts)?.value == 1)
        #expect(try source("app:george:cardio").dayValue(before.facts)?.value == nil)
        #expect(ExchangeOverview.summaries(inbox: [before], today: V10.today).first?.factCount == 2)
    }
}
