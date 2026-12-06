import Foundation
import Testing
import BinisoftKitCore
@testable import ThaliaCore

// TASKS-v13 §3: the weekly question "Rückmeldung von außen", mapping by name, the ref family, the new metrics, the
// `regel` row, the prompt's sources (C), principles (A) and rule ids (E), the capture switches, "Noch offen diese
// Woche", tour 13 and the demo's sources. Made-up labels and values only.

/// Week 2 of 2027: Monday 11 – Sunday 17 Jan.; "today" is Thursday 14 Jan.
enum V13 {
    static let week = WeekKey(year: 2027, week: 2)
    static let today = day(1, 14)
    static func day(_ month: Int, _ day: Int, _ year: Int = 2027) -> DayKey { DayKey(year: year, month: month, day: day) }
    static let stamp = Date(timeIntervalSince1970: 1_798_000_000)

    static func fact(_ id: String, _ kind: ExchangeKind, ref: String = "", refTitle: String = "", value: Double? = nil,
                     metric: String? = nil, origin: ExchangeOrigin = .app, category: String? = nil) -> ExchangeFact {
        ExchangeFact(id: id, kind: kind.rawValue, ref: ref, refTitle: refTitle, value: value, metric: metric, origin: origin,
                     thalia: category.map { ExchangeThaliaHint(category: $0) })
    }

    static func file(_ source: String, _ day: DayKey, _ facts: [ExchangeFact]) -> ExchangeDayFile {
        ExchangeDayFile(source: source, day: day.string, generatedAt: "\(day.string)T20:00:00+01:00", facts: facts)
    }

    static let categories = [
        CategoryRecord(key: "3.2", goalKey: "3", title: "Kunden"),
        CategoryRecord(key: "3.3", goalKey: "3", title: "Büro"),
        CategoryRecord(key: "5", goalKey: "5", title: "Arbeit"),
    ]

    /// A CSV with the 15 columns, one row per dictionary (values without commas).
    static func csv(_ rows: [[String: String]]) -> String {
        ([PlanCSV.header] + rows.map { row in PlanCSV.columns.map { row[$0] ?? "" }.joined(separator: ",") }).joined(separator: "\n")
    }

    static func rule(_ id: String, title: String, from: DayKey, to: DayKey, measure: String? = "m1", threshold: String = PeriodRule.defaultThreshold,
                     item: String? = nil, note: String = "", deleted: Bool = false) -> PeriodRule {
        PeriodRule(id: id, title: title, categoryKey: "1.1", from: from, to: to, measureCode: measure, threshold: threshold, itemCode: item,
                   note: note, createdAt: stamp, deletedAt: deleted ? stamp : nil)
    }
}

/// §1.2.1: a group without a category from the app or from Thalia goes to the one category with its name.
@Suite("v13 mapping by name")
struct V13NameMappingTests {
    let titles = CategoryNameMatch.titles(V13.categories + [CategoryRecord(key: "6.1", goalKey: "6", title: "Ideen"),
                                                            CategoryRecord(key: "6.2", goalKey: "6", title: "Ideen")])

    @Test func uniquePathAndAmbiguous() {
        #expect(CategoryNameMatch.category(named: "kunden", titles: titles) == "3.2")
        // The path's parts from the last to the first: "Kunden" before "Arbeit".
        #expect(CategoryNameMatch.category(named: "Arbeit/Kunden", titles: titles) == "3.2")
        #expect(CategoryNameMatch.category(named: "Arbeit / Kunden / Neu", titles: titles) == "3.2")
        // Umlauts spelled out or dropped, case and spaces don't matter.
        #expect(CategoryNameMatch.category(named: "  BUERO ", titles: titles) == "3.3")
        #expect(CategoryNameMatch.category(named: "Buro", titles: titles) == "3.3")
        #expect(CategoryNameMatch.category(named: "Lesen  und\tLernen", titles: ["5": "Lesen und Lernen"]) == "5")
        #expect(CategoryNameMatch.category(named: "Straße", titles: ["7": "Strasse"]) == "7")
        // Two categories with the name: none – and the next part isn't tried.
        #expect(CategoryNameMatch.category(named: "Ideen", titles: titles) == nil)
        #expect(CategoryNameMatch.category(named: "Arbeit/Ideen", titles: titles) == nil)
        #expect(CategoryNameMatch.category(named: "Unbekannt", titles: titles) == nil)
        #expect(CategoryNameMatch.category(named: "", titles: titles) == nil)
        #expect(CategoryNameMatch.category(named: "Kunden", titles: [:]) == nil)
        // The whole path first.
        #expect(CategoryNameMatch.category(named: "Arbeit/Kunden", titles: ["7": "Arbeit / Kunden", "3.2": "Kunden"]) == "7")
    }

    @Test func appAndThaliaComeFirst() {
        let fact = V13.fact("ph-1", .powerHours, ref: "grp-1", refTitle: "Firma/Kunden", value: 1)
        let titles = CategoryNameMatch.titles(V13.categories)
        let known = Set(V13.categories.map(\.key))
        #expect(ExchangeDerivation.category(of: fact, source: "theo", rules: [], known: known, titles: titles) == "3.2")
        #expect(ExchangeDerivation.categoryAndOrigin(of: fact, source: "theo", rules: [], known: known, titles: titles)?.origin == .byName)
        // Without titles (older callers): no mapping by name.
        #expect(ExchangeDerivation.category(of: fact, source: "theo", rules: [], known: known) == nil)
        // The app's choice wins …
        var chosen = fact
        chosen.thalia = ExchangeThaliaHint(category: "5")
        #expect(ExchangeDerivation.categoryAndOrigin(of: chosen, source: "theo", rules: [], known: known, titles: titles)?.key == "5")
        #expect(ExchangeDerivation.categoryAndOrigin(of: chosen, source: "theo", rules: [], known: known, titles: titles)?.origin == .source)
        // … also for the group (another fact named it) …
        #expect(ExchangeDerivation.category(of: fact, source: "theo", rules: [], known: known, choices: ["grp-1": "5"], titles: titles) == "5")
        // … a category the app doesn't have doesn't count …
        chosen.thalia = ExchangeThaliaHint(category: "9.9")
        #expect(ExchangeDerivation.category(of: chosen, source: "theo", rules: [], known: known, titles: titles) == "3.2")
        // … then Thalia's mapping, also one that ignores the group.
        let rule = LinkRule(source: "theo", ref: "grp-1", categoryKey: "3.3", modifiedAt: V13.stamp)
        #expect(ExchangeDerivation.categoryAndOrigin(of: fact, source: "theo", rules: [rule], known: known, titles: titles)?.key == "3.3")
        #expect(ExchangeDerivation.categoryAndOrigin(of: fact, source: "theo", rules: [rule], known: known, titles: titles)?.origin == .thalia)
        let ignore = LinkRule(source: "theo", ref: "grp-1", categoryKey: "", modifiedAt: V13.stamp)
        #expect(ExchangeDerivation.category(of: fact, source: "theo", rules: [ignore], known: known, titles: titles) == nil)
        // A rule in the trash doesn't count.
        let trashed = LinkRule(source: "theo", ref: "grp-1", categoryKey: "3.3", modifiedAt: V13.stamp, deletedAt: V13.stamp)
        #expect(ExchangeDerivation.category(of: fact, source: "theo", rules: [trashed], known: known, titles: titles) == "3.2")
    }

    @Test func weekSeriesAndOverview() throws {
        let inbox = [V13.file("theo", V13.day(1, 12), [
            V13.fact("ph-1", .powerHours, ref: "grp-1", refTitle: "Firma/Kunden", value: 1.5),
            V13.fact("ph-2", .powerHours, ref: "grp-2", refTitle: "Privat", value: 0.5),
            V13.fact("task-1", .taskDone, ref: "grp-1", refTitle: "Firma/Kunden"),
        ])]
        let effect = ExchangeDerivation.week(V13.week, inbox: inbox, items: [], measures: [], categories: V13.categories)
        #expect(effect.work.map(\.categoryKey) == ["3.2"] && effect.work.first?.powerHours == 1.5)
        #expect(effect.unassignedWork.map(\.powerHours) == [0.5])

        // Tasks of the category (a link without ref) count the group mapped by name.
        let task = try #require(AppSource(raw: "app:theo:task"))
        let titles = CategoryNameMatch.titles(V13.categories)
        #expect(ExchangeDerivation.series(task, inbox: inbox, categoryKey: "3.2", known: Set(titles.keys), titles: titles) == [V13.day(1, 12): 1])
        #expect(ExchangeDerivation.series(task, inbox: inbox, categoryKey: "3.2", known: Set(titles.keys)).isEmpty)

        // "Verbundene Apps": the group mapped by name is no longer "Ohne Zuordnung".
        let summary = try #require(ExchangeOverview.summaries(inbox: inbox, categories: V13.categories, today: V13.today).first)
        #expect(summary.unassigned.map(\.ref) == ["grp-2"])
        let mapping = try #require(summary.mappings.first)
        #expect(summary.mappings.count == 1 && mapping.ref == "grp-1" && mapping.categoryKey == "3.2")
        #expect(mapping.origin == .byName && mapping.originLabel == "Zuordnung nach Namen" && !mapping.needsCheck)
        #expect(ExchangeSourceSummary.Mapping.byNameLabel == "Zuordnung nach Namen")
        // "Was kommt an" names the category.
        let arrivals = ExchangeOverview.arrivals(inbox: inbox, categories: V13.categories, today: V13.today)
        #expect(arrivals.contains { $0.detail == "1,5 PH → 3.2" } && arrivals.contains { $0.detail == "Aufgabe · Firma/Kunden → 3.2" })
    }
}

/// §1.3.3–1.3.4: the ref family, the new metrics, Maria.
@Suite("v13 ref family and metrics")
struct V13RefFamilyTests {
    @Test func refFamily() throws {
        let facts = [
            V13.fact("w1", .workoutDone, ref: "frei-tennis"), V13.fact("w2", .workoutDone, ref: "frei"),
            V13.fact("w3", .workoutDone, ref: "freizeit"), V13.fact("w4", .workoutDone, ref: "tpl2"),
            V13.fact("w5", .workoutDone, ref: "frei-mobility", origin: .health),
        ]
        #expect(try #require(AppSource(raw: "app:george:workout=frei")).dayValue(facts)?.value == 2)
        #expect(try #require(AppSource(raw: "app:george:workout=frei-tennis")).dayValue(facts)?.value == 1)
        #expect(try #require(AppSource(raw: "app:george:workout=tpl")).dayValue(facts) == nil)
        #expect(try #require(AppSource(raw: "app:george:workout=tpl2")).dayValue(facts)?.value == 1)
        #expect(try #require(AppSource(raw: "app:george:workout")).dayValue(facts)?.value == 4)
        #expect(AppSource.isInFamily("frei-tennis", of: "frei") && AppSource.isInFamily("frei", of: "frei"))
        #expect(!AppSource.isInFamily("freizeit", of: "frei") && !AppSource.isInFamily("tpl2", of: "tpl"))
    }

    @Test func newMetricsAndMaria() throws {
        for (id, title) in [("mindful_min", "Achtsame Minuten"), ("training_min", "Trainingsminuten"), ("cardio_min", "Cardio-Minuten")] {
            let metric = try #require(ExchangeMetric.named(id))
            #expect(metric.agg == .sum && metric.unit == "min" && metric.title == title, "\(id)")
            #expect(AppSource.kindChoices.contains(id))
        }
        let source = try #require(AppSource(raw: "app:maria:mindful_min"))
        #expect(source.metric?.id == "mindful_min" && source.suggestedUnit == "min" && source.label == "Maria · Achtsame Minuten")
        let facts = [V13.fact("m1", .value, ref: "mindful_min", value: 10, metric: "mindful_min"),
                     V13.fact("m2", .value, ref: "mindful_min", value: 15, metric: "mindful_min")]
        #expect(source.dayValue(facts)?.value == 25)
        #expect(ExchangeSourceInfo.displayName("maria") == "Maria")
    }
}

/// §1.2.3: the `regel` row.
@Suite("v13 regel rows")
struct V13RuleRowTests {
    let known = ["1.1": "Bewegung"]

    @Test func readsRulesAndDeletions() throws {
        let text = V13.csv([
            ["type": "regel", "id": "r-a", "parent": "1.1", "title": "Regel A", "description": "Eine Beschreibung.",
             "period": "2027-01-04..2027-03-31", "link": "m1;punkt:1.1-02"],
            ["type": "regel", "id": "r-b", "parent": "1.1", "title": "Regel B", "target": "2", "period": "2027-04-01..2027-06-30", "link": "m2"],
            ["type": "regel", "id": "r-c", "flags": "löschen"],
            ["type": "regel", "id": "r-x", "parent": "9.9", "title": "Fremd", "period": "2027-01-04..2027-03-31", "link": "m1"],
            ["type": "regel", "id": "r-y", "parent": "1.1", "title": "Ohne Zeitraum", "period": "irgendwann", "link": "m1"],
            ["type": "regel", "title": "Ohne id", "parent": "1.1", "period": "2027-01-04..2027-03-31"],
            ["type": "Zeitraum-Regel", "id": "r-d", "parent": "1.1", "title": "Regel D", "target": ">= 1.5", "period": "2027-01-04 bis 2027-01-31"],
        ])
        let doc = PlanCSV.parse(text, knownCategories: known)
        #expect(doc.rules.map(\.id) == ["r-a", "r-b", "r-d"])
        let a = try #require(doc.rules.first)
        #expect(a.title == "Regel A" && a.categoryKey == "1.1" && a.note == "Eine Beschreibung.")
        #expect(a.from == V13.day(1, 4) && a.to == V13.day(3, 31) && a.measureCode == "m1" && a.itemCode == "1.1-02")
        #expect(a.threshold == PeriodRule.defaultThreshold && a.target == Target(.above, 0))
        try #require(doc.rules.count == 3)
        #expect(doc.rules[1].threshold == "> 2" && doc.rules[1].target == Target(.above, 2) && doc.rules[1].itemCode == nil)
        #expect(doc.rules[2].target == Target(.atLeast, 1.5) && doc.rules[2].to == V13.day(1, 31))
        #expect(doc.ruleDeletions == ["r-c"])
        #expect(doc.skipped.contains { $0.contains("r-x") && $0.contains("Kategorie 9.9 gibt es nicht") })
        #expect(doc.skipped.contains { $0.contains("r-y") && $0.contains("nicht lesbar") })
        #expect(doc.skipped.contains { $0.contains("Ohne id") })
        // r-d has no trigger: imported, with a warning.
        #expect(doc.warnings.contains { $0.contains("r-d") && $0.contains("ohne Auslöser") })
        #expect(doc.rowCount == 4)
    }

    @Test func theSameIdReplacesAndTheLastRowCounts() {
        let text = V13.csv([
            ["type": "regel", "id": "r-a", "parent": "1.1", "title": "Erst", "period": "2027-01-04..2027-03-31", "link": "m1"],
            ["type": "regel", "id": "r-a", "parent": "1.1", "title": "Dann", "period": "2027-01-04..2027-03-31", "link": "m1"],
        ])
        let doc = PlanCSV.parse(text, knownCategories: known)
        #expect(doc.rules.map(\.title) == ["Dann"] && doc.warnings.contains { $0.contains("regel:r-a") })
    }

    @Test func previewNewChangedDeleted() throws {
        var existing = ExistingState()
        existing.categories = ["1.1": CategoryRecord(key: "1.1", goalKey: "1", title: "Bewegung")]
        let stored = V13.rule("r-a", title: "Regel A", from: V13.day(1, 4), to: V13.day(3, 31), note: "Beschreibung")
        existing.periodRules = [
            "r-a": stored,
            "r-c": V13.rule("r-c", title: "Regel C", from: V13.day(1, 4), to: V13.day(3, 31)),
            "r-t": V13.rule("r-t", title: "Im Papierkorb", from: V13.day(1, 4), to: V13.day(3, 31), deleted: true),
        ]
        // Only new: "Zeitraum-Regeln: 1 neu" (§1.2.3).
        let onlyNew = ImportPreview(text: V13.csv([
            ["type": "regel", "id": "r-b", "parent": "1.1", "title": "Regel B", "period": "2027-04-01..2027-06-30", "link": "m2"],
        ]), existing: existing)
        #expect(onlyNew.periodRules.line == "Zeitraum-Regeln: 1 neu" && onlyNew.lines.contains("Zeitraum-Regeln: 1 neu") && onlyNew.hasChanges)

        // The same content (other stamps, "0" as threshold) is unchanged; a rule in the trash comes back as new.
        var rows: [[String: String]] = [
            ["type": "regel", "id": "r-a", "parent": "1.1", "title": "Regel A", "description": "Beschreibung", "target": "0",
             "period": "2027-01-04..2027-03-31", "link": "m1"],
            ["type": "regel", "id": "r-t", "parent": "1.1", "title": "Wieder da", "period": "2027-01-04..2027-03-31", "link": "m1"],
            ["type": "regel", "id": "r-c", "flags": "löschen"],
            ["type": "regel", "id": "r-z", "flags": "loeschen"],
        ]
        var preview = ImportPreview(text: V13.csv(rows), existing: existing)
        #expect(preview.periodRules.unchanged == ["r-a"] && preview.periodRules.created.map(\.id) == ["r-t"])
        #expect(preview.periodRules.deleted.map(\.id) == ["r-c"] && preview.periodRules.missing == ["r-z"])
        #expect(preview.periodRules.line == "Zeitraum-Regeln: 1 neu, 1 gelöscht")
        #expect(preview.notices.contains("Zeitraum-Regel r-z: nicht vorhanden – nichts zu löschen."))

        // Another title: changed.
        rows[0]["title"] = "Regel A neu"
        preview = ImportPreview(text: V13.csv(Array(rows.prefix(1))), existing: existing)
        #expect(preview.periodRules.changed.map(\.title) == ["Regel A neu"] && preview.periodRules.line == "Zeitraum-Regeln: 1 geändert")
        // Nothing to do: said, but no change.
        let same = ImportPreview(text: V13.csv([rows[0].merging(["title": "Regel A"]) { $1 }]), existing: existing)
        #expect(same.periodRules.line == "Zeitraum-Regeln: 1 unverändert" && !same.periodRules.hasChanges && !same.hasChanges)

        // What the import writes: the stored `createdAt` and unknown fields, stamped now, out of the trash.
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let changed = try #require(preview.periodRules.changed.first)
        let written = PeriodRuleChanges.stamped(changed, existing: stored, now: now)
        #expect(written.createdAt == V13.stamp && written.modifiedAt == now && written.deletedAt == nil && written.title == "Regel A neu")
        #expect(PeriodRuleChanges.stamped(changed, existing: nil, now: now).createdAt == now)
    }

    @Test func exportRoundTrip() throws {
        var doc = PlanCSV.Document()
        doc.rules = [
            V13.rule("r-b", title: "Regel B", from: V13.day(4, 1), to: V13.day(6, 30), measure: "m2", threshold: ">= 1.5", item: "1.1-02"),
            V13.rule("r-a", title: "Regel A", from: V13.day(1, 4), to: V13.day(3, 31), note: "Beschreibung"),
        ]
        doc.ruleDeletions = ["r-z"]
        let text = PlanCSV.export(doc)
        #expect(text.hasPrefix(PlanCSV.header + "\n") && PlanCSV.columns.count == 15)
        #expect(text.contains("regel,r-a,1.1,Regel A,Beschreibung,,,,,2027-01-04..2027-03-31,m1,,,,"))
        #expect(text.contains("regel,r-b,1.1,Regel B,,,,,>= 1.5,2027-04-01..2027-06-30,m2;punkt:1.1-02,,,,"))
        #expect(text.contains("regel,r-z,,,,,,,,,,löschen,,,"))
        let parsed = PlanCSV.parse(text, knownCategories: known)
        #expect(parsed.skipped.isEmpty && parsed.warnings.isEmpty, "\(parsed.skipped) \(parsed.warnings)")
        #expect(parsed.rules.map(\.id) == ["r-a", "r-b"] && parsed.ruleDeletions == ["r-z"])
        for rule in doc.rules {
            let back = try #require(parsed.rules.first { $0.id == rule.id })
            #expect(back.hasSameContent(as: rule), "\(rule.id)")
        }
    }

    @Test func aRecordRowOfTheSameRuleWins() throws {
        let rule = V13.rule("r-a", title: "Regel A", from: V13.day(1, 4), to: V13.day(3, 31))
        var doc = PlanCSV.Document()
        doc.rules = [rule]
        doc.records = [SettingRow(key: rule.settingKey, value: rule.settingValue)]
        let parsed = PlanCSV.parse(PlanCSV.export(doc), knownCategories: known)
        #expect(parsed.rules.isEmpty && parsed.records.map(\.key) == ["plan.rule.r-a"])
    }

    @Test func captureSwitchesAreBackedUp() {
        #expect(PlanCSV.plainSettings.contains("capture.work") && PlanCSV.plainSettings.contains("capture.spending"))
        let text = V13.csv([
            ["type": "record", "id": "capture.work", "note": "an"],
            ["type": "record", "id": "capture.spending", "note": "vielleicht"],
        ])
        let doc = PlanCSV.parse(text)
        #expect(doc.records.map(\.key) == ["capture.work"])
        #expect(doc.skipped.contains { $0.contains("capture.spending") })
        #expect(PlanCSV.isReadableSetting("auto", key: "capture.spending") && PlanCSV.isReadableSetting("AUS", key: "capture.work"))
    }
}

/// §1.2.2: the prompt names the sources (C), says to link them (A) and names the rules' ids (E).
@Suite("v13 prompt")
struct V13PromptTests {
    static var inbox: [ExchangeDayFile] {
        [
            V13.file("george", V13.day(1, 12), [
                V13.fact("g1", .workoutDone, ref: "tpl-1", refTitle: "Push"),
                V13.fact("g2", .cardioDone, ref: "tpl-1", refTitle: "Push"),
                V13.fact("g3", .workoutDone, ref: "frei-tennis", refTitle: "Frei · Tennis"),
            ]),
            V13.file("nina", V13.day(1, 13), [
                V13.fact("n1", .value, ref: "kcal", value: 1800, metric: "kcal"),
                V13.fact("n2", .value, ref: "net_worth", value: 1000, metric: "net_worth"),
            ]),
            V13.file("finn", V13.day(1, 14), [
                V13.fact("f1", .habitDone, ref: "logged", refTitle: "Heute eingetragen"),
                V13.fact("f2", .spending, ref: "grp-a", refTitle: "Lebensmittel", value: 12),
            ]),
            V13.file("theo", V13.day(1, 13), [
                V13.fact("t1", .powerHours, ref: "grp-1", refTitle: "Firma/Kunden", value: 1),
                V13.fact("t2", .powerHours, ref: "grp-2", refTitle: "Privat", value: 0.5),
                V13.fact("t3", .taskDone, ref: "grp-1", refTitle: "Firma/Kunden"),
            ]),
            V13.file("maria", V13.day(1, 14), [
                V13.fact("m1", .habitDone, ref: "kind-break", refTitle: "Pause"),
                V13.fact("m2", .value, ref: "mindful_min", value: 10, metric: "mindful_min"),
                V13.fact("m3", .habitDone, ref: "kind-walk", refTitle: "Gehen", origin: .health),
            ]),
            // Older than 30 days: not offered.
            V13.file("george", V13.day(12, 1, 2026), [V13.fact("g0", .workoutDone, ref: "tpl-alt", refTitle: "Alt")]),
        ]
    }

    @Test func linkOffers() throws {
        let offers = ExchangeOverview.linkOffers(inbox: Self.inbox, categories: V13.categories, today: V13.today)
        let codes = offers.map(\.code)
        for code in ["app:george:workout=tpl-1", "app:george:cardio=tpl-1", "app:george:workout=frei-tennis", "app:nina:kcal",
                     "app:finn:habit=logged", "app:maria:habit=kind-break", "app:maria:mindful_min", "app:theo:task=grp-1", "arbeit:3.2"] {
            #expect(codes.contains(code), "\(code)")
        }
        for code in ["app:finn:spending", "app:nina:net_worth", "app:george:workout=tpl-alt", "app:maria:habit=kind-walk"] {
            #expect(!codes.contains(code), "\(code)")
        }
        #expect(offers.map(\.line).contains("app:george:workout=tpl-1 – George · Workouts · Push"))
        #expect(offers.map(\.line).contains("app:finn:habit=logged – Finn · Gewohnheiten · Heute eingetragen"))
        #expect(offers.map(\.line).contains("arbeit:3.2 – Theo · Power-Hours · Firma/Kunden (Zuordnung nach Namen → 3.2 Kunden)"))
        #expect(offers.map(\.line).contains("Theo · Power-Hours · Privat (ohne Kategorie – zählt nirgends)"))
        // By source, then kind.
        let sources = offers.map { $0.label.components(separatedBy: " · ")[0] }
        #expect(sources == sources.sorted())
        #expect(codes.firstIndex(of: "app:george:workout=tpl-1") ?? 99 < codes.firstIndex(of: "app:george:cardio=tpl-1") ?? 0)
    }

    @Test func sectionsAandC() {
        let offers = ExchangeOverview.linkOffers(inbox: Self.inbox, categories: V13.categories, today: V13.today)
        let goals = [GoalRecord(key: "3", title: "Projekt A")]
        let text = PlanPrompt.text(for: V13.week, goals: goals, categories: V13.categories, measures: [], lastWeekReport: nil, appLinks: offers)
        #expect(text.contains("### Verbundene Apps – Quellen für link\n"))
        #expect(text.contains("\n- app:finn:habit=logged – Finn · Gewohnheiten · Heute eingetragen\n"))
        // C sits between A and D.
        let c = text.range(of: "### Verbundene Apps")?.lowerBound
        let d = text.range(of: "## D. Vorwoche")?.lowerBound
        #expect(c != nil && d != nil && c! < d!)
        for phrase in ["wird verknüpft, nicht von Hand erfasst", "Die Power-Hours kommen aus Theo", "arbeit:<Kategorie>",
                       "„In Finn eingetragen“ mit link app:finn:habit=logged", "als regel-Zeile anlegen", "| regel |",
                       "Bei regel der Zeitraum: 2027-01-01..2027-03-31", "punkt:<Punkt-id>", "=X zählt auch X-…"] {
            #expect(text.contains(phrase), "\(phrase)")
        }
        // Without sources: no block. Nothing personal.
        let plain = PlanPrompt.text(for: V13.week, goals: goals, categories: V13.categories, measures: [], lastWeekReport: nil)
        #expect(!plain.contains("### Verbundene Apps"))
        for word in ["Essfenster", "Fasten", "stammloop", "HAEB", "TEREA", "Nachhilfe", "Fundamentjahr", "Protein"] {
            #expect(!text.contains(word), "\(word)")
        }
        // The example still reads back without a word.
        let example = PlanCSV.parse(PlanPrompt.exampleCSV(V13.week), knownCategories: ["1.1": "a", "1.2": "b", "2.2": "c", "3.2": "d", "4": "e"])
        #expect(example.skipped.isEmpty && example.warnings.isEmpty)
    }

    @Test func sectionEWithIds() throws {
        let touching = V13.rule("r-a", title: "Regel A", from: V13.day(1, 4), to: V13.day(3, 31))
        let later = V13.rule("r-b", title: "Regel B", from: V13.day(4, 1), to: V13.day(6, 30), measure: "m2", threshold: "> 2")
        let trashed = V13.rule("r-t", title: "Weg", from: V13.day(1, 4), to: V13.day(3, 31), deleted: true)
        let lines = PeriodRule.promptLines(for: V13.week, rules: [later, trashed, touching], categoryTitles: ["1.1": "Bewegung"]) { rule in
            PeriodRuleStatus(rule: rule, today: V13.today)
        }
        #expect(lines.count == 2)
        #expect(lines[0].hasPrefix("„Regel A“ (id r-a) · Kategorie 1.1 Bewegung · 04.01.–31.03.2027 · Auslöser: Messwert „m1“ > 0 · ausgelöst: nein"))
        #expect(lines[1] == "„Regel B“ (id r-b) · Kategorie 1.1 Bewegung · 01.04.–30.06.2027 · Auslöser: Messwert „m2“ > 2 · betrifft KW2 nicht")
        #expect(PeriodRule.promptLines(for: V13.week, rules: [trashed]) { PeriodRuleStatus(rule: $0, today: V13.today) }.isEmpty)
        // Without the id the v12 line is unchanged.
        #expect(PeriodRuleStatus(rule: touching, today: V13.today).promptLine(rule: touching).hasPrefix("„Regel A“ · "))
        let text = PlanPrompt.text(for: V13.week, goals: [], categories: [], measures: [], lastWeekReport: nil, ruleLines: lines)
        #expect(text.contains("## E. Zeitraum-Regeln\n") && text.contains("flags löschen entfernt sie") && text.contains("\n- „Regel B“ (id r-b)"))
    }
}

/// §1.1.1: the weekly question "Rückmeldung von außen" – first, in the report, in the backup.
@Suite("v13 Rückmeldung")
struct V13FeedbackTests {
    @Test func firstQuestionInReportAndBackup() throws {
        let first = try #require(ReflectionQuestion.week.first)
        #expect(first.id == "rueckmeldung" && first.id == ReflectionQuestion.feedbackField)
        #expect(first.question == "Rückmeldung von außen" && first.hint == "Was wurde dir rückgemeldet – und was ist dein nächster Schritt?")
        #expect(ReflectionQuestion.question(for: "rueckmeldung") == first && ReflectionQuestion.week.count == 7)

        let reviews = [ReviewRecord(scope: V13.week.string, field: "interpretation", text: "Ruhige Woche."),
                       ReviewRecord(scope: V13.week.string, field: "rueckmeldung", text: "Mehr Pausen. Nächster Schritt: Pausen planen.")]
        let input = WeekReportInput(week: WeekRecord(week: V13.week), goals: [], categories: [], items: [], measures: [], marks: [],
                                    reviews: reviews, today: V13.today)
        let report = WeekReport.markdown(input)
        let feedback = try #require(report.range(of: "- **Rückmeldung von außen** Mehr Pausen. Nächster Schritt: Pausen planen."))
        let meaning = try #require(report.range(of: "- **Meine Deutung der Woche** Ruhige Woche."))
        #expect(feedback.lowerBound < meaning.lowerBound)
        // The report goes into the next prompt's D.
        let prompt = PlanPrompt.text(for: V13.week.adding(weeks: 1), goals: [], categories: [], measures: [], lastWeekReport: report)
        #expect(prompt.contains("- **Rückmeldung von außen** Mehr Pausen."))

        // A `review` row with title `rueckmeldung`, there and back.
        var doc = PlanCSV.Document()
        doc.weeks = [WeekRecord(week: V13.week)]
        doc.reviews = [reviews[1]]
        let text = PlanCSV.export(doc)
        #expect(text.contains("review,2027-W02,,rueckmeldung,"))
        #expect(PlanCSV.parse(text).reviews == [reviews[1]])
    }
}

/// §1.3.1–1.3.2: the capture switches decide from the facts of the last 30 days.
@Suite("v13 capture")
struct V13CaptureTests {
    @Test func modesAndKeys() {
        #expect(CaptureSetting.work.settingKey == "capture.work" && CaptureSetting.spending.settingKey == "capture.spending")
        #expect(CaptureSetting.keys == ["capture.work", "capture.spending"])
        #expect(CaptureMode.on.rawValue == "an" && CaptureMode.off.rawValue == "aus" && CaptureMode.auto.rawValue == "auto")
        #expect(CaptureMode(stored: "an") == .on && CaptureMode(stored: " AUS ") == .off && CaptureMode(stored: nil) == .auto)
        #expect(CaptureMode(stored: "vielleicht") == .auto && CaptureMode(stored: "auto") == .auto)
        #expect(CaptureDecision.finnLoggedLink == "app:finn:habit=logged")
    }

    @Test func workFromAppsLooksAtThirtyDays() {
        let today = V13.today
        func ph(_ daysAgo: Int, origin: ExchangeOrigin = .app) -> [ExchangeDayFile] {
            [V13.file("theo", today.adding(days: -daysAgo), [V13.fact("ph-\(daysAgo)", .powerHours, ref: "grp-1", value: 1, origin: origin)])]
        }
        #expect(CaptureDecision.workFromApps(mode: .auto, inbox: ph(0), today: today))
        #expect(CaptureDecision.workFromApps(mode: .auto, inbox: ph(29), today: today))
        #expect(!CaptureDecision.workFromApps(mode: .auto, inbox: ph(30), today: today))
        #expect(!CaptureDecision.workFromApps(mode: .auto, inbox: ph(-1), today: today), "a day still to come")
        #expect(!CaptureDecision.workFromApps(mode: .auto, inbox: ph(3, origin: .health), today: today))
        #expect(!CaptureDecision.workFromApps(mode: .auto, inbox: [V13.file("theo", today, [V13.fact("t", .taskDone, ref: "g")])], today: today))
        #expect(!CaptureDecision.workFromApps(mode: .off, inbox: ph(0), today: today))
        #expect(CaptureDecision.workFromApps(mode: .on, inbox: [], today: today))
    }

    @Test func spendingInFinnAndLogged() {
        let today = V13.today
        let spending = [V13.file("finn", today.adding(days: -5), [V13.fact("s", .spending, ref: "grp-a", value: 9)])]
        #expect(CaptureDecision.spendingInFinn(mode: .auto, inbox: spending, today: today))
        #expect(!CaptureDecision.spendingInFinn(mode: .auto, inbox: [V13.file("finn", today.adding(days: -31), spending[0].facts)], today: today))
        #expect(!CaptureDecision.spendingInFinn(mode: .auto, inbox: [V13.file("nina", today, [V13.fact("k", .value, ref: "kcal", value: 1, metric: "kcal")])],
                                                today: today))
        // Any fact from Finn counts – a "heute eingetragen" alone too.
        #expect(CaptureDecision.spendingInFinn(mode: .auto, inbox: [V13.file("finn", today, [V13.fact("l", .habitDone, ref: "logged")])], today: today))
        #expect(!CaptureDecision.spendingInFinn(mode: .off, inbox: spending, today: today))
        #expect(CaptureDecision.spendingInFinn(mode: .on, inbox: [], today: today))
        // "heute eingetragen": nil until Finn delivers it at all.
        #expect(CaptureDecision.finnLogged(on: today, inbox: spending) == nil)
        let logged = spending + [V13.file("finn", today, [V13.fact("l", .habitDone, ref: "logged")])]
        #expect(CaptureDecision.finnLogged(on: today, inbox: logged) == true)
        #expect(CaptureDecision.finnLogged(on: today.adding(days: -1), inbox: logged) == false)
        #expect(CaptureDecision.finnLogged(on: today, inbox: [V13.file("finn", today, [V13.fact("l", .habitDone, ref: "logged", origin: .health)])]) == nil)
    }

    @Test func inboxDays() {
        let days = CaptureDecision.inboxDays(week: V13.week, today: V13.today)
        #expect(days.count == 33 && Set(days).count == 33)
        #expect(days.prefix(7) == V13.week.days[...] && days.contains(V13.today.adding(days: -29)) && !days.contains(V13.today.adding(days: -30)))
        let far = WeekKey(year: 2026, week: 40)
        #expect(CaptureDecision.inboxDays(week: far, today: V13.today) == far.days)
        #expect(CaptureDecision.inboxDays(week: far, today: V13.today, always: true).count == 37)
        #expect(CaptureDecision.windowDays(today: V13.today).count == 30 && CaptureDecision.windowDays(today: V13.today).last == V13.today)
    }
}

/// §1.1.2: "Noch offen diese Woche" and the day "✓" marks.
@Suite("v13 open weekly items")
struct V13OpenWeeklyTests {
    let week = V13.week

    func item(_ code: String, _ n: Int, category: String = "1.1", position: Int = 1, days: String = "täglich",
              secondary: Bool = false) -> ItemRecord {
        ItemRecord(week: week, code: code, categoryKey: category, position: position, title: code, days: DayMask.parse(days) ?? .everyDay,
                   schedule: .weekly(n), secondary: secondary)
    }

    func data(_ items: [ItemRecord], marks: [(String, Int, Mark)], excused: Set<DayKey> = []) -> WeekData {
        var values: [String: Mark] = [:]
        for (code, day, mark) in marks { values[WeekData.markKey(code, V13.day(1, day))] = mark }
        return WeekData(week: week, goals: [], categories: [CategoryRecord(key: "1.1", goalKey: "1", title: "A"),
                                                           CategoryRecord(key: "2.1", goalKey: "2", title: "B")],
                        items: items, marks: values, excusedDays: excused)
    }

    @Test func dayToMarkAndOpenItems() throws {
        let q = item("1.1-02", 3, position: 2)
        let met = item("1.1-03", 2, position: 3)
        let s = item("2.1-01", 3, category: "2.1", days: "Mo,Mi,Fr")
        let fixed = ItemRecord(week: week, code: "1.1-01", categoryKey: "1.1", position: 1, title: "fest")
        let thursdayDone = item("1.1-04", 2, position: 4)
        let d = data([s, met, q, fixed, thursdayDone],
                     marks: [("1.1-02", 11, .done), ("1.1-02", 13, .done), ("1.1-03", 11, .done), ("1.1-03", 12, .partial),
                             ("2.1-01", 11, .missed), ("1.1-04", 14, .done)])
        // The latest day up to today without a mark.
        #expect(Scorer.dayToMark(q, today: V13.today, data: d) == V13.day(1, 14))
        #expect(Scorer.dayToMark(s, today: V13.today, data: d) == V13.day(1, 13), "Friday is still to come")
        #expect(Scorer.dayToMark(thursdayDone, today: V13.today, data: d) == V13.day(1, 13))
        // After the week: its Sunday.
        #expect(Scorer.dayToMark(q, today: V13.day(1, 19), data: d) == V13.day(1, 17))
        // Open: short of the quota, with a day to tick – in sheet order.
        #expect(Scorer.openWeeklyItems(today: V13.today, data: d).map(\.code) == ["1.1-02", "1.1-04", "2.1-01"])
        #expect(!Scorer.isOpenWeekly(met, today: V13.today, data: d) && !Scorer.isOpenWeekly(fixed, today: V13.today, data: d))
    }

    @Test func excusedDaysLeaveItOut() {
        // 1× a week on Monday only, Monday sick: nothing to tick, the quota excused.
        let monday = item("1.1-05", 1, days: "Mo")
        let d = data([monday], marks: [], excused: [V13.day(1, 11)])
        #expect(Scorer.dayToMark(monday, today: V13.today, data: d) == nil)
        #expect(Scorer.openWeeklyItems(today: V13.today, data: d).isEmpty)
        // Every day already marked: nothing to tick.
        let full = item("1.1-06", 7)
        let marked = data([full], marks: (11...14).map { ("1.1-06", $0, Mark.missed) })
        #expect(Scorer.dayToMark(full, today: V13.today, data: marked) == nil && !Scorer.isOpenWeekly(full, today: V13.today, data: marked))
    }
}

/// §2: tour 13 and the demo's sources.
@Suite("v13 tour and demo")
struct V13TourDemoTests {
    @Test func tourThirteen() throws {
        #expect(ThaliaTour.version == 13)
        let steps = Dictionary(uniqueKeysWithValues: ThaliaTour.catalog.allSteps.map { ($0.id, $0) })
        let feedback = try #require(steps["feedback"])
        let values = try #require(steps["app-values"])
        #expect(feedback.since == 13 && feedback.title == "Rückmeldung im Wochenabschluss")
        #expect(values.since == 13 && values.title == "Werte kommen aus deinen Apps")
        for text in [feedback.body, feedback.macBody] {
            #expect(text.contains("„Rückmeldung“") && text.contains("„Noch offen diese Woche“") && text.contains("„✓“"))
        }
        for text in [values.body, values.macBody] {
            for word in ["Theo", "Finn", "Maria", "„Zuordnung nach Namen“", "„Verbundene Apps“", "Automatisch, An oder Aus"] {
                #expect(text.contains(word), "\(word)")
            }
        }
        for step in [feedback, values] {
            for text in [step.body, step.macBody] { #expect(!text.contains(" du ") && !text.contains("deine") && !text.contains("Du "), "\(step.id)") }
        }
        #expect(steps["work"]?.body.contains("Theo") == true && steps["work"]?.macBody.contains("Theo") == true)
        #expect(steps["measure"]?.body.contains("Finn") == true && steps["measure"]?.macBody.contains("Finn") == true)
        #expect(steps["connected-apps"]?.body.contains("Maria") == true)
        let ids = ThaliaTour.catalog.allSteps.map(\.id)
        #expect(ids.firstIndex(of: "feedback") == (ids.firstIndex(of: "plan-basis") ?? 0) + 1)
        #expect(ids.firstIndex(of: "app-values") == (ids.firstIndex(of: "connected-apps") ?? 0) + 1)
    }

    @Test func demoHasPowerHoursAndFinn() throws {
        let today = V13.today
        let content = Demo.content(today: today)
        let inbox = content.records.inbox
        #expect(inbox.contains { $0.facts.contains { $0.knownKind == .powerHours } })
        #expect(CaptureDecision.workFromApps(mode: .auto, inbox: inbox, today: today))
        #expect(CaptureDecision.spendingInFinn(mode: .auto, inbox: inbox, today: today))
        #expect(CaptureDecision.finnLogged(on: today, inbox: inbox) == true)
        #expect(content.records.sources.info("finn")?.displayName == "Finn")
        #expect(content.records.rows.contains { $0.key == ExchangeInbox.settingKey(source: "finn", day: today) })
        // `-Demo` stays on "auto"; the practice page turns both off, so its steps find the tiles.
        #expect(!content.records.rows.contains { $0.key.hasPrefix(SettingKeys.capturePrefix) })
        let practice = Demo.content(today: today, history: false).records.rows
        #expect(practice.filter { $0.key.hasPrefix(SettingKeys.capturePrefix) }.map(\.value) == ["aus", "aus"])
        // Last week's reflection has an outside feedback.
        #expect(content.document.reviews.contains { $0.field == ReflectionQuestion.feedbackField && !$0.text.isEmpty })
        // Everything comes back from the demo's own CSV.
        let parsed = PlanCSV.parse(PlanCSV.export(content.document))
        #expect(parsed.skipped.isEmpty && parsed.records.count == content.records.rows.count)
    }
}
