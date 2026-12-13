import Foundation
import Testing
import BinisoftKitCore
@testable import ThaliaCore

// TASKS-v14: "Aus den Apps" – a day's values from every connected app in plain lines – and Finn's spending counting for
// the week's own expense measure. Made-up groups, workouts and values only.

/// Week 2 of 2027: Monday 11 – Sunday 17 Jan.
enum V14 {
    static let week = WeekKey(year: 2027, week: 2)
    static func day(_ day: Int) -> DayKey { DayKey(year: 2027, month: 1, day: day) }

    static func fact(_ id: String, _ kind: ExchangeKind, ref: String = "", refTitle: String = "", title: String? = nil,
                     metric: String? = nil, value: Double? = nil, unit: String? = nil, at: String? = nil,
                     origin: ExchangeOrigin = .app) -> ExchangeFact {
        ExchangeFact(id: id, kind: kind.rawValue, ref: ref, refTitle: refTitle, title: title, value: value, unit: unit, metric: metric,
                     currency: kind == .spending ? "EUR" : nil, at: at, origin: origin)
    }

    static func file(_ source: String, _ day: DayKey, _ facts: [ExchangeFact], at time: String = "20:00:00") -> ExchangeDayFile {
        ExchangeDayFile(source: source, day: day.string, generatedAt: "\(day.string)T\(time)+01:00", facts: facts)
    }

    static let monday = day(11)
    static let tuesday = day(12)

    /// Monday from all five apps, Tuesday only Finn with one group.
    static var inbox: [ExchangeDayFile] {
        [file("maria", monday, [
            fact("s1", .habitDone, ref: "kind-break", refTitle: "Pause", at: "2027-01-11T10:00:00+01:00"),
            fact("s2", .habitDone, ref: "kind-meditation", refTitle: "Meditation", at: "2027-01-11T07:00:00+01:00"),
            fact("s3", .habitDone, ref: "kind-break", refTitle: "Pause", at: "2027-01-11T15:00:00+01:00"),
            fact("m1", .value, ref: "mindful_min", metric: "mindful_min", value: 10, unit: "min"),
            fact("m2", .value, ref: "mindful_min", metric: "mindful_min", value: 5, unit: "min"),
         ]),
         file("finn", monday, [
            fact("sp-a", .spending, ref: "grp-a", refTitle: "Lebensmittel", value: 23.4),
            fact("sp-b", .spending, ref: "grp-b", refTitle: "Freizeit", value: 18.9),
            fact("sp-c", .spending, ref: "grp-c", refTitle: "Haushalt", value: 18.9),
            fact("logged-2027-01-11", .habitDone, ref: "logged", refTitle: "In Finn eingetragen"),
            fact("nw", .value, ref: "net_worth", metric: "net_worth", value: 12_000),
         ]),
         file("theo", monday, [
            fact("t1", .taskDone, ref: "grp-1", refTitle: "Kunden", title: "Angebot schreiben"),
            fact("t2", .taskDone, ref: "grp-1", refTitle: "Kunden", title: "Rückruf"),
            fact("p1", .powerHours, ref: "grp-1", refTitle: "Kunden", value: 1.5, unit: "PH"),
            fact("p2", .powerHours, ref: "grp-2", refTitle: "Büro", value: 50, unit: "min"),
            fact("p3", .powerHours, ref: "grp-2", refTitle: "Büro", value: 3, unit: "PH", origin: .health),
         ]),
         file("george", monday, [
            fact("w1", .workoutDone, ref: "tpl-1", refTitle: "Oberkörper", title: "Oberkörper", value: 45, unit: "min",
                 at: "2027-01-11T07:40:00+01:00"),
            fact("c1", .cardioDone, ref: "tpl-1", refTitle: "Oberkörper", title: "Rudern", at: "2027-01-11T08:30:00+01:00"),
            fact("tm", .value, ref: "training_min", metric: "training_min", value: 45, unit: "min"),
            fact("x1", .value, ref: "steps", metric: "steps", value: 9000),
         ]),
         file("nina", monday, [
            fact("k1", .value, ref: "kcal", metric: "kcal", value: 650, unit: "kcal"),
            fact("k2", .value, ref: "kcal", metric: "kcal", value: 1200, unit: "kcal"),
            fact("pr", .value, ref: "protein_g", metric: "protein_g", value: 120, unit: "g"),
            fact("wa", .value, ref: "water_ml", metric: "water_ml", value: 2100, unit: "ml"),
            fact("bw1", .value, ref: "body_weight_kg", metric: "body_weight_kg", value: 79, unit: "kg", at: "2027-01-11T07:00:00+01:00"),
            fact("bw2", .value, ref: "body_weight_kg", metric: "body_weight_kg", value: 78.4, unit: "kg", at: "2027-01-11T21:00:00+01:00"),
            fact("ok", .habitDone, ref: "protein-goal", refTitle: "Protein-Ziel erreicht"),
            fact("hk", .value, ref: "kcal", metric: "kcal", value: 300, unit: "kcal", origin: .health),
         ]),
         file("finn", tuesday, [fact("sp-a2", .spending, ref: "grp-a", refTitle: "Lebensmittel", value: 12)]),
         file("timer", monday, [fact("h", .value, ref: "kcal", metric: "kcal", value: 1, origin: .health)]),
        ]
    }
}

@Suite("v14 Aus den Apps")
struct V14DigestTests {
    func digest(_ day: DayKey) -> [AppDayDigest] { AppDayDigest.day(day, inbox: V14.inbox) }

    func texts(_ source: AppDayDigest?) -> [String] {
        (source?.lines ?? []).map { line in [line.title, line.value, line.detail].compactMap { $0 }.joined(separator: " · ") }
    }

    @Test func orderAndHealthLeftOut() {
        // Theo, Finn, Nina, George, Maria – a source with only Health facts has no line.
        #expect(digest(V14.monday).map(\.source) == ["theo", "finn", "nina", "george", "maria"])
        #expect(digest(V14.monday).map(\.name) == ["Theo", "Finn", "Nina", "George", "Maria"])
        #expect(AppDayDigest.day(V14.monday, inbox: V14.inbox, sourceNames: ["theo": "Theo Notes"]).first?.name == "Theo Notes")
        #expect(digest(V14.day(13)).isEmpty)
    }

    @Test func theoPowerHoursAndTasks() {
        let theo = digest(V14.monday).first { $0.source == "theo" }
        // 1,5 PH + 50 min (= 1 PH); the Health fact doesn't count.
        #expect(texts(theo) == ["Power-Hours · 2,5 PH", "Aufgaben erledigt · 2"])
        #expect(theo?.powerHours == 2.5)
    }

    @Test func finnSpendingByGroup() throws {
        let finn = try #require(digest(V14.monday).first { $0.source == "finn" })
        // Largest first, a tie in file order; net worth is a year-goal figure and stays out.
        #expect(texts(finn) == ["Ausgaben · 61,20 €", "Lebensmittel · 23,40 €", "Freizeit · 18,90 €", "Haushalt · 18,90 €",
                                "In Finn eingetragen"])
        #expect(abs((finn.spending ?? 0) - 61.2) < 1e-9)
        #expect(finn.spendingGroups.map(\.title) == ["Lebensmittel", "Freizeit", "Haushalt"])
        // One group: no group lines, its name as the detail.
        let tuesday = try #require(digest(V14.tuesday).first)
        #expect(texts(tuesday) == ["Ausgaben · 12 € · Lebensmittel"])
        #expect(tuesday.spendingGroups.map(\.title) == ["Lebensmittel"])
    }

    @Test func ninaGeorgeMaria() {
        let day = digest(V14.monday)
        // Sums, the last weight of the day, water in litres; the Health kcal stay out.
        #expect(texts(day.first { $0.source == "nina" }) == ["Kalorien · 1.850 kcal", "Protein · 120 g", "Wasser · 2,1 l",
                                                             "Gewicht · 78,4 kg", "Protein-Ziel erreicht"])
        // A workout with minutes, its cardio part, the training minutes; an unknown metric stays out.
        #expect(texts(day.first { $0.source == "george" }) == ["Oberkörper · 45 min", "Rudern · Cardio", "Trainingsminuten · 45 min"])
        // Sessions once per kind, in time order.
        #expect(texts(day.first { $0.source == "maria" }) == ["Achtsame Minuten · 15 min", "Meditation", "Pause"])
    }

    @Test func theNewestCopyOfAFileCounts() {
        let older = V14.file("finn", V14.tuesday, [V14.fact("old", .spending, ref: "grp-a", refTitle: "Lebensmittel", value: 99)],
                             at: "08:00:00")
        let finn = AppDayDigest.day(V14.tuesday, inbox: [older] + V14.inbox).first
        #expect(finn?.spending == 12)
    }
}

@Suite("v14 Finn feeds the expense measure")
struct V14SpendingFeedTests {
    let week = V14.week

    func expense(_ code: String, source: String = "", unit: String = "€") -> MeasureRecord {
        MeasureRecord(week: week, code: code, categoryKey: "8", title: "Ausgaben", unit: unit, target: Target.parse("<50"),
                      source: MeasureSource(raw: source))
    }

    var item: ItemRecord {
        ItemRecord(week: week, code: "8-01", categoryKey: "8", title: "Unter 50 € ausgegeben", measure: "ausgaben")
    }

    @Test func whichMeasure() {
        #expect(SpendingFeed.fedCode(measures: [expense("ausgaben")], items: [item]) == "ausgaben")
        // Spelled "ausgabe…" without €, too (`isExpense`).
        #expect(SpendingFeed.fedCode(measures: [expense("ausgaben_tag", unit: "")], items: []) == "ausgaben_tag")
        // Several own expense measures: the planning links the right one.
        #expect(SpendingFeed.fedCode(measures: [expense("ausgaben"), expense("essen_aus")], items: []) == nil)
        // The week links Finn's spending itself – a measure or an item.
        #expect(SpendingFeed.fedCode(measures: [expense("ausgaben"), expense("finn", source: "app:finn:spending=grp-a")], items: []) == nil)
        let linked = ItemRecord(week: week, code: "8-02", categoryKey: "8", title: "Finn", measure: "app:finn:spending")
        #expect(SpendingFeed.fedCode(measures: [expense("ausgaben")], items: [linked]) == nil)
        // A measure with another source or none in € doesn't count.
        #expect(SpendingFeed.fedCode(measures: [expense("kontostand", source: "app:finn:account_balance=acc-1")], items: []) == nil)
        #expect(SpendingFeed.fedCode(measures: [], items: []) == nil)
        let applied = SpendingFeed.applied([expense("ausgaben"), MeasureRecord(week: week, code: "kcal", title: "Kalorien", unit: "kcal")],
                                           items: [item])
        #expect(applied.map(\.source) == [.app(SpendingFeed.source), .manual])
        #expect(SpendingFeed.source.raw == "app:finn:spending")
    }

    @Test func finnDeliversSpending() {
        #expect(SpendingFeed.finnDelivers(inbox: V14.inbox, today: V14.day(14)))
        // 30 days later it's too old; "eingetragen" alone or another app's spending isn't Finn's spending.
        #expect(!SpendingFeed.finnDelivers(inbox: V14.inbox, today: V14.tuesday.adding(days: 30)))
        let logged = [V14.file("finn", V14.monday, [V14.fact("l", .habitDone, ref: "logged")]),
                      V14.file("bank", V14.monday, [V14.fact("s", .spending, ref: "grp", value: 3)])]
        #expect(!SpendingFeed.finnDelivers(inbox: logged, today: V14.day(14)))
    }

    @Test func countsLikeALinkAndTicks() throws {
        let measure = expense("ausgaben")
        let own = [EntryRecord(code: "ausgaben", day: V14.tuesday, value: 5)]
        func extras(feeds: Bool) -> WeekExtras {
            WeekExtras.compute(WeekExtras.Input(week: week, items: [item], measures: [measure], ownEntries: own,
                                                inbox: V14.inbox, feedsSpending: feeds))
        }
        let fed = extras(feeds: true)
        // Monday: Finn's 61,20 € – over 50, no tick; Tuesday: 12 € + an own 5 € – under 50, ticked from Finn.
        #expect(abs((Measures.dayValue(measure, on: V14.monday, entries: fed.entries) ?? 0) - 61.2) < 1e-9)
        #expect(Measures.dayValue(measure, on: V14.tuesday, entries: fed.entries) == 17)
        #expect(fed.marks["8-01|2027-01-11"] == nil)
        #expect(fed.marks["8-01|2027-01-12"] == .done && fed.isDerived("8-01", on: V14.tuesday))
        #expect(fed.effect.entrySources["ausgaben|2027-01-11"] == "Finn")
        // The rows "aus Finn" carry each group's amount and name.
        let monday = try #require(fed.effect.entries.first { $0.code == "ausgaben" && $0.day == V14.monday })
        #expect(monday.parts.map(\.note) == ["Lebensmittel", "Freizeit", "Haushalt"])
        // Switched off ("aus"): only the own spending.
        let off = extras(feeds: false)
        #expect(Measures.dayValue(measure, on: V14.monday, entries: off.entries) == nil)
        #expect(Measures.dayValue(measure, on: V14.tuesday, entries: off.entries) == 5)
        #expect(off.marks.isEmpty)
    }
}

@Suite("v14 tour")
struct V14TourTests {
    @Test func tourFourteen() throws {
        #expect(ThaliaTour.version >= 14)
        let steps = Dictionary(uniqueKeysWithValues: ThaliaTour.catalog.allSteps.map { ($0.id, $0) })
        let day = try #require(steps["app-day"])
        #expect(day.since == 14 && day.title == "Aus den Apps")
        for text in [day.body, day.macBody] {
            for word in ["„Aus den Apps“", "Theo", "Finn", "Nina", "George", "Maria", "„Heute im Blick“"] { #expect(text.contains(word), "\(word)") }
            #expect(!text.contains(" du ") && !text.contains("deine") && !text.contains("Du "))
        }
        // Finn's amounts, not only "eingetragen".
        for id in ["measure", "app-values"] {
            let step = try #require(steps[id])
            for text in [step.body, step.macBody] { #expect(text.contains("Finns Beträge") && !text.contains("nur „Finn: heute eingetragen“"), "\(id)") }
        }
        let ids = ThaliaTour.catalog.allSteps.map(\.id)
        #expect(ids.firstIndex(of: "app-day") == (ids.firstIndex(of: "app-values") ?? 0) + 1)
        #expect(ThaliaTour.catalog.allSteps.filter { $0.since == 14 }.map(\.id) == ["app-day"])
    }

    @Test func promptAsksForOneExpenseMeasure() {
        let text = PlanPrompt.principles.joined(separator: "\n")
        #expect(text.contains("genau ein measure „Ausgaben“ in €") && text.contains("app:finn:habit=logged"))
        #expect(!text.contains("Ausgaben ohne Beträge"))
    }
}

@Suite("v14 demo")
struct V14DemoTests {
    @Test func demoShowsFinnAmounts() throws {
        let today = DayKey(year: 2027, month: 1, day: 14)
        let inbox = Demo.content(today: today).records.inbox
        #expect(SpendingFeed.finnDelivers(inbox: inbox, today: today))
        let finn = try #require(AppDayDigest.day(today, inbox: inbox).first { $0.source == "finn" })
        #expect(finn.spending == 35.4 && finn.spendingGroups.map(\.title) == ["Lebensmittel", "Freizeit"])
        #expect(CaptureDecision.finnLogged(on: today, inbox: inbox) == true)
    }
}
