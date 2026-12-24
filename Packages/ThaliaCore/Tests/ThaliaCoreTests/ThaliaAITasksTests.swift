import Foundation
import Testing
@testable import ThaliaCore

// Kv12 C3: the AI tasks' texts and readers (`ThaliaAITask`, `ThaliaAIPrompts`, `DocumentCheckResult`), the report
// without Apple Health values and the demo's canned answers. Made-up sample text and models only.

enum AITasksFixture {
    static let week = WeekKey(year: 2027, week: 5)
    static let target = WeekKey(year: 2027, week: 6)
    static let goals = [GoalRecord(key: "1", title: "Fitness", details: "Fit bleiben."), GoalRecord(key: "2", title: "Lesen")]
    static let categories = [CategoryRecord(key: "1.1", goalKey: "1", title: "Bewegung"),
                             CategoryRecord(key: "2.1", goalKey: "2", title: "Bücher")]
    static var knownCategories: [String: String] {
        Dictionary(uniqueKeysWithValues: categories.map { ($0.key, $0.title) })
    }

    static let sleep = MeasureRecord(week: week, code: "schlaf", categoryKey: "1.1", position: 1, title: "Schlaf", unit: "h",
                                     target: Target.parse(">=7"), source: .health(.sleep))
    static let steps = MeasureRecord(week: week, code: "schritte", categoryKey: "1.1", position: 2, title: "Schritte", unit: "Stück",
                                     target: Target.parse(">=50000"), period: .week, source: .health(.steps))
    static let pages = MeasureRecord(week: week, code: "seiten", categoryKey: "2.1", position: 3, title: "Lesen", unit: "Seiten",
                                     target: Target.parse(">=100"), period: .week)
    static let walk = ItemRecord(week: week, code: "1.1-01", categoryKey: "1.1", position: 1, title: "Gegangen", schedule: .progress,
                                 measure: "schritte")
    static let read = ItemRecord(week: week, code: "2.1-01", categoryKey: "2.1", position: 1, title: "Gelesen", schedule: .progress,
                                 measure: "seiten")

    /// A closed week with two Health measures (sleep every day, steps short of the target) and pages read.
    static func reportInput(withoutHealth: Bool = false) -> WeekReportInput {
        var entries: [EntryRecord] = []
        for day in week.days {
            entries.append(EntryRecord(code: "schlaf", day: day, value: 7.5))
            entries.append(EntryRecord(code: "schritte", day: day, value: 4_000))
        }
        entries.append(EntryRecord(code: "seiten", day: week.monday, value: 30))
        entries.append(EntryRecord(code: "seiten", day: week.day(.wednesday), value: 30))
        return WeekReportInput(week: WeekRecord(week: week), goals: goals, categories: categories, items: [walk, read],
                               measures: [sleep, steps, pages], marks: [], entries: entries, isClosed: true,
                               today: week.sunday.adding(days: 1), withoutHealth: withoutHealth)
    }

    static func line(_ prefix: String, in text: String) -> String? {
        text.components(separatedBy: "\n").first { $0.hasPrefix(prefix) }
    }

    /// Every object schema: all keys required in order, `additionalProperties: false`; no numeric or length limits.
    static func schemaProblems(_ schema: AIJSON, path: String = "$") -> [String] {
        var problems: [String] = []
        let forbidden = ["minimum", "maximum", "exclusiveMinimum", "exclusiveMaximum", "multipleOf", "minLength", "maxLength",
                         "minItems", "maxItems", "pattern", "format"]
        for key in schema.keys where forbidden.contains(key) { problems.append("\(path): \(key)") }
        if schema["type"]?.stringValue == "object" {
            let properties = schema["properties"]?.keys ?? []
            let required = (schema["required"]?.arrayValue ?? []).compactMap(\.stringValue)
            if properties.isEmpty { problems.append("\(path): no properties") }
            if required != properties { problems.append("\(path): required \(required) vs \(properties)") }
            if schema["additionalProperties"] != AIJSON.bool(false) { problems.append("\(path): additionalProperties") }
            for member in schema["properties"]?.members ?? [] {
                problems.append(contentsOf: schemaProblems(member.value, path: path + "." + member.key))
            }
        }
        if let items = schema["items"] { problems.append(contentsOf: schemaProblems(items, path: path + "[]")) }
        return problems
    }
}

@Suite("Kv12 AI tasks")
struct ThaliaAITaskTests {
    @Test func tasksHaveGermanTitlesAndFormats() {
        #expect(ThaliaAITask.allCases.map(\.title) == ["Wochenplan", "Dokument prüfen", "Modellempfehlung"])
        #expect(ThaliaAITask.weekPlan.outputFormat == nil, "the plan is CSV text")
        #expect(ThaliaAITask.documentCheck.outputFormat == ThaliaAIPrompts.checkSchema)
        #expect(ThaliaAITask.modelAdvice.outputFormat == AIModelAdvisor.adviceSchema)
        #expect(ThaliaAITask(rawValue: "weekPlan") == .weekPlan)
    }

    @Test func systemPromptsAreStableAndProposeOnly() {
        for task in ThaliaAITask.allCases {
            let text = task.system.joined(separator: "\n")
            #expect(!text.isEmpty)
            #expect(task.system == task.system)
            // Byte-stable: no dates, no counts.
            // (The rule word „0“ is no count.)
            let hasDigits: Bool = text.replacingOccurrences(of: "„0“", with: "").contains { $0.isNumber }
            #expect(!hasDigits, "\(task)")
        }
        let plan = ThaliaAIPrompts.weekPlanSystem.joined(separator: " ")
        #expect(plan.hasPrefix("Du bist Thalia"))
        #expect(plan.contains("CSV-Format aus Abschnitt A") && plan.contains("nur Vorschläge") && plan.contains("Vorschau"))
        let check = ThaliaAIPrompts.checkSystem.joined(separator: " ")
        #expect(check.contains(PlanCSV.header) && check.contains("nur Vorschläge") && check.contains("„fehler“"))
    }

    @Test func settingsCarrySystemFormatAndModelLimits() {
        let small = AIModelInfo(id: "model-b", displayName: "Modell B", maxOutputTokens: 16_000, supportsAdaptiveThinking: false,
                                supportsEffort: true, supportedEfforts: [.low, .medium, .high])
        let settings = ThaliaAITask.documentCheck.settings(model: "model-b", effort: .xhigh, info: small)
        #expect(settings.model == "model-b")
        #expect(settings.system == ThaliaAIPrompts.checkSystem)
        #expect(settings.outputFormat == ThaliaAIPrompts.checkSchema)
        #expect(settings.maxTokens == 16_000)
        #expect(settings.effort == .high, "lowered to what the model supports")
        #expect(settings.thinkingDisplay == nil)
        #expect(ThaliaAITask.weekPlan.settings(model: "model-a", effort: .high).maxTokens == AIAPI.chatMaxTokens)
        let large = AIModelInfo(id: "model-a", displayName: "Modell A", maxOutputTokens: 128_000)
        #expect(ThaliaAITask.weekPlan.maxTokens(for: large) == 64_000)
        #expect(ThaliaAITask.modelAdvice.maxTokens(for: large) == 8_000)
    }
}

@Suite("Kv12 AI week plan texts")
struct ThaliaAIWeekPlanTextTests {
    @Test func weekQuestionIsThePromptPlusTheRule() {
        let question = ThaliaAIPrompts.weekQuestion(prompt: "## F. Meine Angaben für KW6\n### Mein Rückblick und Plan für KW6:\nLauftreff Dienstag\n\n")
        #expect(question == "## F. Meine Angaben für KW6\n### Mein Rückblick und Plan für KW6:\nLauftreff Dienstag\n\n"
            + "Antworte mit genau einem ```csv-Block nach Abschnitt A, danach höchstens 5 Zeilen Annahmen.")
    }

    @Test func extractPlanReadsTheBlockAndTheNotes() {
        let answer = """
        Hier ist der Plan:

        ```csv
        type,id,parent,title
        week,2027-W06,,Ruhig
        ```

        **Annahmen:**
        - Lauftreff Dienstag bleibt.
        * fehlt: Budget für Ausgaben
        2. Samstag frei.
        """
        let plan = ThaliaAIPrompts.extractPlan(from: answer)
        #expect(plan.csv == "type,id,parent,title\nweek,2027-W06,,Ruhig")
        // "Hier ist der Plan:" and "Annahmen:" are labels, not assumptions.
        #expect(plan.notes == ["Lauftreff Dienstag bleibt.", "fehlt: Budget für Ausgaben", "Samstag frei."])
    }

    @Test func extractPlanTakesTheBlockWithAHeader() {
        let answer = "```text\nNur ein Hinweis\n```\n```csv\ntype,id,title\nweek,2027-W06,Ruhig\n```\nAnnahme: nichts gesteigert."
        let plan = ThaliaAIPrompts.extractPlan(from: answer)
        #expect(plan.csv == "type,id,title\nweek,2027-W06,Ruhig")
        #expect(plan.notes == ["Annahme: nichts gesteigert."])
    }

    @Test func extractPlanReadsABareCSVAndNothingElse() {
        let bare = ThaliaAIPrompts.extractPlan(from: "type,id,parent,title\r\nweek,2027-W06,,Ruhig\r\n\r\nAnnahme: wie die Vorwoche.")
        #expect(bare.csv == "type,id,parent,title\nweek,2027-W06,,Ruhig")
        #expect(bare.notes == ["Annahme: wie die Vorwoche."])
        let none = ThaliaAIPrompts.extractPlan(from: "Ich brauche noch das Budget für die Woche.")
        #expect(none.csv == nil)
        #expect(none.notes == ["Ich brauche noch das Budget für die Woche."])
        let fenceWithoutHeader = ThaliaAIPrompts.extractPlan(from: "```\nOffen: Budget\n```")
        #expect(fenceWithoutHeader.csv == nil)
    }

    @Test func repairQuestionListsEachProblemOnce() {
        let question = ThaliaAIPrompts.repairQuestion(problems: ["Zeile 4: unbekannter Typ „wek“", " Zeile 4: unbekannter Typ „wek“ ", "", "KW6 1.1-02: verknüpfter Messwert „x“ fehlt"])
        #expect(question == """
        Thalias Vorschau hat beim Lesen deines Plans Folgendes gefunden:
        - Zeile 4: unbekannter Typ „wek“
        - KW6 1.1-02: verknüpfter Messwert „x“ fehlt

        Korrigiere diese Punkte und schick den vollständigen Wochenplan noch einmal, ohne etwas anderes zu ändern. Antworte mit genau einem ```csv-Block nach Abschnitt A, danach höchstens 5 Zeilen Annahmen.
        """)
        let many = ThaliaAIPrompts.repairQuestion(problems: (1...25).map { "Problem \($0)" })
        #expect(many.contains("- Problem 20\n- … und 5 weitere\n"))
        #expect(!many.contains("Problem 21"))
    }

    @Test func repairProblemsComeFromThePreview() {
        let target = AITasksFixture.target
        let good = "```csv\n\(PlanCSV.header)\nweek,\(target.string),,Ruhig,,,,,,,,,,,\nitem,1.1-01,1.1,Gegangen,,,,,,,,,,,\n```"
        let goodDoc = PlanCSV.parse(good, knownCategories: AITasksFixture.knownCategories)
        #expect(ThaliaAIPrompts.repairProblems(answer: good, document: goodDoc, target: target) == [])

        #expect(ThaliaAIPrompts.repairProblems(answer: "Keine Tabelle.", document: PlanCSV.Document(), target: target)
            == [ThaliaAIPrompts.noCSVProblem])

        let unknown = "```csv\n\(PlanCSV.header)\nweek,\(target.string),,Ruhig,,,,,,,,,,,\nitem,9.9-01,9.9,Fremd,,,,,,,,,,,\nitem,1.1-01,1.1,Gegangen,,,,,,,,,,,\n```"
        let unknownDoc = PlanCSV.parse(unknown, knownCategories: AITasksFixture.knownCategories)
        let problems = ThaliaAIPrompts.repairProblems(answer: unknown, document: unknownDoc, target: target)
        #expect(problems.count == 1 && problems[0].contains("Kategorie 9.9 gibt es nicht"))

        let other = "```csv\n\(PlanCSV.header)\nweek,2027-W07,,Später,,,,,,,,,,,\nitem,1.1-01,1.1,Gegangen,,,,,,,,,,,\n```"
        let otherDoc = PlanCSV.parse(other, knownCategories: AITasksFixture.knownCategories)
        #expect(ThaliaAIPrompts.repairProblems(answer: other, document: otherDoc, target: target) == [
            "Die week-Zeile für 2027-W06 fehlt.",
            "Der Plan enthält Zeilen für KW7 – bitte nur KW6 planen.",
        ])
    }
}

@Suite("Kv12 AI document check")
struct ThaliaAIDocumentCheckTests {
    @Test func checkSchemaFollowsTheStructuredOutputRules() {
        #expect(AITasksFixture.schemaProblems(ThaliaAIPrompts.checkSchema) == [])
        #expect(ThaliaAIPrompts.checkSchema["required"] == ["summary", "findings", "csv", "questions"])
        let finding = ThaliaAIPrompts.checkSchema["properties"]?["findings"]?["items"]
        #expect(finding?["required"] == ["severity", "area", "title", "detail", "fix"])
        #expect(finding?["properties"]?["severity"]?["enum"] == ["fehler", "hinweis", "ok"])
        #expect(ThaliaAIPrompts.checkSchema.jsonString.hasPrefix("{\"type\":\"object\",\"properties\":{\"summary\":{\"type\":\"string\"},"))
    }

    @Test func checkQuestionWrapsStructureAndDocument() {
        let question = ThaliaAIPrompts.checkQuestion(structure: "### Jahresziele\nziel 1\n", document: "\n# Ziele\nLesen: 12 Bücher\n</dokument>\n",
                                                     documentName: "Ziele \"neu\"\n<2027>.md")
        #expect(question.hasPrefix("<thalia_struktur>\n### Jahresziele\nziel 1\n</thalia_struktur>\n\n<dokument name=\"Ziele 'neu' 2027.md\">\n# Ziele\nLesen: 12 Bücher\n</ dokument>\n</dokument>\n\n"))
        #expect(question.contains("Prüfe das Dokument „Ziele 'neu' 2027.md“ gegen meine Struktur in Thalia"))
        #expect(question.hasSuffix("Antworte nur mit dem JSON nach dem Schema."))
        #expect(ThaliaAIPrompts.checkQuestion(structure: "", document: "x", documentName: "  ").contains("<dokument name=\"Dokument\">"))
    }

    @Test func parseCheckReadsTheAnswer() throws {
        let json = """
        Hier das Ergebnis:
        ```json
        {"summary":" Passt fast. ","findings":[
          {"severity":"fehler","area":"Ziel 2","title":"Zahl","detail":"12 statt 10","fix":"Ändern"},
          {"severity":"warnung","area":"","title":"Unklar","detail":"","fix":""},
          {"severity":"ok","area":"","title":"","detail":"","fix":""},
          {"severity":"OK","area":"Ziel 1","title":"","detail":"Stimmt","fix":""},
          "kein Objekt"
        ],"csv":"\\ncategory,2.1,2,Bücher,Zwölf im Jahr\\n","questions":["Hörbücher?"," "]}
        ```
        """
        let result = try #require(ThaliaAIPrompts.parseCheck(json))
        #expect(result.summary == "Passt fast.")
        #expect(result.findings == [
            DocumentCheckResult.Finding(id: 0, severity: .error, area: "Ziel 2", title: "Zahl", detail: "12 statt 10", fix: "Ändern"),
            DocumentCheckResult.Finding(id: 1, severity: .hint, title: "Unklar"),
            DocumentCheckResult.Finding(id: 2, severity: .ok, area: "Ziel 1", title: "Stimmt"),
        ])
        #expect(result.severities == [.error, .hint, .ok])
        #expect(result.findings(.hint).map(\.title) == ["Unklar"])
        #expect(result.questions == ["Hörbücher?"])
        #expect(result.csv == "category,2.1,2,Bücher,Zwölf im Jahr")
        #expect(result.importText == PlanCSV.header + "\ncategory,2.1,2,Bücher,Zwölf im Jahr")
        #expect(result.hasChanges)
    }

    @Test func parseCheckRejectsWhatIsNoAnswer() {
        #expect(ThaliaAIPrompts.parseCheck("Leider kann ich das nicht prüfen.") == nil)
        #expect(ThaliaAIPrompts.parseCheck("{\"foo\": 1}") == nil)
        #expect(ThaliaAIPrompts.parseCheck("[1, 2]") == nil)
        let empty = ThaliaAIPrompts.parseCheck("{\"summary\":\"Alles stimmt.\"}")
        #expect(empty == DocumentCheckResult(summary: "Alles stimmt."))
        #expect(empty?.importText == nil && empty?.hasChanges == false && empty?.severities == [])
    }

    @Test func importTextTakesAFencedCSVAsItIs() {
        let result = DocumentCheckResult(summary: "", csv: "```csv\n\(PlanCSV.header)\ngoal,1,,Fitness\n```")
        #expect(result.importText == PlanCSV.header + "\ngoal,1,,Fitness")
        #expect(DocumentCheckResult.Severity(token: "Problem") == .error)
        #expect(DocumentCheckResult.Severity(token: "irgendwas") == .hint)
    }

    @Test func structureTextUsesTheExistingFormats() throws {
        let week = AITasksFixture.week
        var plan = PlanCSV.Document()
        plan.weeks = [WeekRecord(week: week, title: "Ruhig")]
        plan.measures = [AITasksFixture.pages]
        plan.items = [AITasksFixture.read]
        plan.entries = [EntryRecord(code: "seiten", day: week.monday, value: 30)]
        let results = [GoalResultLine(goalKey: "2", goalTitle: "Lesen", title: "Bücher gelesen", text: "3 von 10", status: "auf Kurs")]
        let text = ThaliaAIPrompts.structureText(goals: AITasksFixture.goals.reversed(), categories: AITasksFixture.categories,
                                                 results: results, plan: plan, planWeek: week)
        var structure = PlanCSV.Document()
        structure.goals = AITasksFixture.goals
        structure.categories = AITasksFixture.categories
        #expect(text.hasPrefix("### Jahresziele und Kategorien (ids genau so verwenden)\n```csv\n"
            + PlanCSV.export(structure).trimmingCharacters(in: .whitespacesAndNewlines) + "\n```\n"))
        #expect(text.contains("### \(GoalResultLine.heading)\n- 2 Lesen · Bücher gelesen: 3 von 10 · auf Kurs\n"))
        let planCSV = PlanCSV.export(plan.planOnly(week: week)).trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(text.contains("### Plan von KW5 (Messwerte mit Quelle und Punkte; ids genau so verwenden)\n```csv\n" + planCSV + "\n```\n"))
        #expect(!planCSV.contains("entry"), "no values, only the plan")

        let empty = ThaliaAIPrompts.structureText(goals: [], categories: [])
        #expect(empty == "### Jahresziele und Kategorien (ids genau so verwenden)\nNoch keine Jahresziele in Thalia.\n\n### Plan der aktuellen Woche\nNoch kein Wochenplan in Thalia.\n")
    }
}

@Suite("Kv12 report without Apple Health")
struct ThaliaAIHealthFilterTests {
    @Test func healthMeasuresAreNotSent() throws {
        let with = WeekReport.markdown(AITasksFixture.reportInput())
        let without = WeekReport.markdown(AITasksFixture.reportInput(withoutHealth: true))
        // The default report is unchanged: the values are there.
        #expect(try #require(AITasksFixture.line("- Schlaf:", in: with)).hasPrefix("- Schlaf: Ø 7,5 h"))
        #expect(try #require(AITasksFixture.line("- Schritte:", in: with)).contains("28.000"))
        #expect(with.contains("Gegangen: Wochenziel zu 56 % erreicht"))
        // Without Health: the measures stay (the plan keeps them), their values and shares don't.
        #expect(AITasksFixture.line("- Schlaf:", in: without) == "- Schlaf: aus Apple Health – nicht mitgesendet")
        #expect(AITasksFixture.line("- Schritte:", in: without) == "- Schritte: aus Apple Health – nicht mitgesendet")
        #expect(without.contains("Gegangen: Wochenziel nicht erreicht (Wert aus Apple Health – nicht mitgesendet)"))
        #expect(!without.contains("Ø 7,5 h") && !without.contains("28.000") && !without.contains("56 %"))
        // Everything else reads the same – the score included.
        #expect(AITasksFixture.line("- Lesen:", in: without) == AITasksFixture.line("- Lesen:", in: with))
        #expect(without.contains("Gelesen: Wochenziel zu 60 % erreicht"))
        #expect(AITasksFixture.line("**Wochenwertung", in: without) == AITasksFixture.line("**Wochenwertung", in: with))
        #expect(AITasksFixture.line("Noch keine Wertung", in: without) == AITasksFixture.line("Noch keine Wertung", in: with))
        #expect(WeekReport.healthNotSent == "aus Apple Health – nicht mitgesendet")
    }

    @Test func thePromptCarriesTheFilteredReport() {
        let target = AITasksFixture.target
        let report = WeekReport.markdown(AITasksFixture.reportInput(withoutHealth: true))
        let prompt = PlanPrompt.text(for: target, goals: AITasksFixture.goals, categories: AITasksFixture.categories,
                                     measures: [AITasksFixture.sleep], lastWeekReport: report)
        #expect(prompt.contains("- Schlaf: aus Apple Health – nicht mitgesendet"))
        #expect(prompt.components(separatedBy: "\n").filter { $0.hasPrefix("## ") }
            == PlanPrompt.headings(for: target).filter { $0 != "## E. Zeitraum-Regeln" })
        let question = ThaliaAIPrompts.weekQuestion(prompt: prompt)
        #expect(question.hasSuffix("### Mein Rückblick und Plan für KW6:\n\n" + ThaliaAIPrompts.weekAnswerRule))
        #expect(ThaliaAIPrompts.includeHealthKey == "ai.includeHealth")
    }
}

@Suite("Kv12 AI demo texts")
struct ThaliaAIDemoTests {
    @Test func cannedPlanPreviewsCleanly() throws {
        let target = WeekKey(year: 2027, week: 3)
        let answer = ThaliaAIDemo.weekPlanAnswer(for: target)
        let plan = ThaliaAIPrompts.extractPlan(from: answer)
        _ = try #require(plan.csv)
        #expect(plan.notes == ThaliaAIDemo.weekPlanNotes)
        let known = Dictionary(uniqueKeysWithValues: Template.categories.map { ($0.key, $0.title) })
        let doc = PlanCSV.parse(answer, knownCategories: known)
        #expect(doc.skipped == [])
        #expect(doc.warnings == [])
        #expect(doc.weeks.map(\.week) == [target])
        #expect(doc.weeks.first?.title == "Ruhig starten, Rhythmus halten")
        #expect(doc.items.count == Template.week(target).items.count && !doc.items.isEmpty)
        #expect(doc.measures.count == Template.week(target).measures.count)
        #expect(doc.days.count == 7)
        #expect(ThaliaAIPrompts.repairProblems(answer: answer, document: doc, target: target) == [])
    }

    @Test func cannedCheckRoundTripsAndPreviews() throws {
        let result = ThaliaAIDemo.checkResult
        #expect(ThaliaAIPrompts.parseCheck(ThaliaAIDemo.checkJSON) == result)
        #expect(result.severities == [.error, .hint, .ok])
        #expect(!result.questions.isEmpty)
        let text = try #require(result.importText)
        let known = Dictionary(uniqueKeysWithValues: Template.categories.map { ($0.key, $0.title) })
        let doc = PlanCSV.parse(text, knownCategories: known)
        #expect(doc.skipped == [] && doc.warnings == [])
        #expect(doc.categories.count == 1 && doc.categories.first?.key == "5")
        #expect(doc.goals.isEmpty && doc.items.isEmpty, "no week is replaced")
        #expect(!ThaliaAIDemo.documentText.isEmpty && ThaliaAIDemo.documentName.hasSuffix(".md"))
    }

    @Test func cannedModelsAndAdvice() {
        let models = ThaliaAIDemo.models
        #expect(models.map(\.id) == ["model-a", "model-b"])
        #expect(AIModelsAPI.newestFirst(models).first?.id == ThaliaAIDemo.newestModelID)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for task in ThaliaAITask.allCases {
            let recommendation = ThaliaAIDemo.recommendation(task: task, now: now)
            let model = recommendation.model(in: models)
            #expect(model != nil)
            #expect(model.map { AIModelAdvisor.supportedEffort(recommendation.effort, for: $0) } == recommendation.effort)
            #expect(recommendation.createdAt == now)
            let profile = ThaliaAIDemo.profile(task: task)
            #expect(AIModelAdvisor.localPick(models: models, profile: profile, now: now)?.modelID == ThaliaAIDemo.newestModelID)
        }
        #expect(ThaliaAIDemo.recommendation(task: .weekPlan).headline(models: models) == "Empfohlen: Modell A · Gründlich")
        #expect(ThaliaAIDemo.profile(task: .weekPlan).effort == .xhigh)
    }
}
