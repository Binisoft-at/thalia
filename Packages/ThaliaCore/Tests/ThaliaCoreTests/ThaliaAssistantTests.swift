import Foundation
import Testing
@testable import ThaliaCore

// Kv13: „Thalia fragen“ (`ThaliaChat`, `ThaliaChatTranscript`, `ImportPreview.changeCount`) and „Thalia-Analyse“
// (`ThaliaAnalysis`, `ThaliaAnalysisResult`), the per-task choice (`ThaliaAITaskChoice`) and the demo's canned answers.
// Made-up sample text and models only.

enum ChatAIFixture {
    static let week = WeekKey(year: 2027, week: 6)
    static let last = WeekKey(year: 2027, week: 5)

    static let modelA = AIModelInfo(id: "model-a", displayName: "Modell A", maxOutputTokens: 128_000, supportsEffort: true,
                                    supportedEfforts: [.low, .medium, .high, .xhigh, .max])
    static let modelB = AIModelInfo(id: "model-b", displayName: "Modell B", maxOutputTokens: 64_000, supportsEffort: true,
                                    supportedEfforts: [.low, .medium, .high])

    static func context(includesHealth: Bool = false, lastWeek: Bool = true) -> ThaliaChat.Context {
        ThaliaChat.Context(
            structure: "### Jahresziele und Kategorien\n```csv\ntype,id\n```\n",
            currentWeek: week,
            currentReport: "# Wochenbericht KW6\nBewegung: 4 von 5",
            lastWeek: lastWeek ? last : nil,
            lastReport: lastWeek ? "# Wochenbericht KW5\nBewegung: 5 von 5" : nil,
            scores: ["KW4: Wertung 7,2", "KW5: Wertung 7,8"],
            includesHealth: includesHealth
        )
    }

    /// What the app holds of the template's structure (goals and categories only).
    static var templateStructure: ExistingState {
        var state = ExistingState()
        for goal in Template.goals { state.goals[goal.key] = goal }
        for category in Template.categories { state.categories[category.key] = category }
        return state
    }
}

@Suite("Kv13 Thalia fragen – task and texts")
struct ChatAITaskTests {
    @Test func tasksHaveTitlesSchemasAndStableProposeOnlyPrompts() {
        #expect(ThaliaAITask.chat.title == "Thalia fragen")
        #expect(ThaliaAITask.analysis.title == "Thalia-Analyse")
        #expect(ThaliaAITask.chat.outputFormat == ThaliaChat.schema)
        #expect(ThaliaAITask.analysis.outputFormat == ThaliaAnalysis.schema)
        #expect(ThaliaAITask(rawValue: "chat") == .chat)
        #expect(ThaliaAITask.ownChoiceTasks == [.chat, .analysis])
        #expect(!ThaliaAITask.allCases.contains(.chat) && !ThaliaAITask.allCases.contains(.analysis))
        for task in ThaliaAITask.ownChoiceTasks {
            let text = task.system.joined(separator: "\n")
            #expect(text.hasPrefix("Du bist Thalia"))
            #expect(!text.contains { $0.isNumber }, "byte-stable: no dates, no counts (\(task))")
            #expect(text.contains("nach dem Schema"))
            #expect(AITasksFixture.schemaProblems(task.outputFormat ?? .null).isEmpty, "\(task)")
        }
        let chat = ThaliaChat.system.joined(separator: " ")
        #expect(chat.contains(PlanCSV.header) && chat.contains("nur Vorschläge") && chat.contains("Vorschau"))
        #expect(chat.contains("<thalia_stand>"))
        #expect(ThaliaChat.schema["properties"]?.keys == ["answer", "csv", "change_summary"], "answer streams first")
        #expect(ThaliaAnalysis.schema["properties"]?.keys == ["summary", "wins", "slips", "trends", "hints"])
    }

    @Test func budgetsFollowTheModel() {
        #expect(ThaliaAITask.chat.maxTokens(for: ChatAIFixture.modelA) == 64_000)
        #expect(ThaliaAITask.analysis.maxTokens(for: ChatAIFixture.modelA) == 32_000)
        #expect(ThaliaAITask.analysis.maxTokens(for: ChatAIFixture.modelB) == 32_000)
        #expect(ThaliaAITask.chat.maxTokens(for: nil) == AIAPI.chatMaxTokens)
        let settings = ThaliaAITask.chat.settings(model: "model-b", effort: .xhigh, info: ChatAIFixture.modelB)
        #expect(settings.system == ThaliaChat.system)
        #expect(settings.outputFormat == ThaliaChat.schema)
        #expect(settings.effort == .high, "lowered to what the model supports")
    }

    @Test func preflightAndAdviceKnowTheNewTasks() {
        let chat = AIPreflight.analyze(task: .chat, inputCharacters: 20_000, sections: 10, rules: 4)
        #expect(chat.expectedOutputTokens == 3_000 + 350 * 10)
        #expect(chat.effort == .high || chat.effort == .xhigh)
        #expect(!chat.reasons.isEmpty)
        let analysis = AIPreflight.analyze(task: .analysis, inputCharacters: 10_000, sections: 10)
        #expect(analysis.effort == .high)
        #expect(analysis.reasons == ["Rückblick über die letzten Wochen"])
        #expect(AIModelAdvisor.taskDescription(.chat).contains("Plan-CSV"))
        #expect(ThaliaAIDemo.recommendation(task: .chat).modelID == ThaliaAIDemo.newestModelID)
        #expect(ThaliaAIDemo.profile(task: .analysis).task == .analysis)
    }

    @Test func contextBlockCarriesStructureWeeksScoresAndTheHealthLine() {
        let text = ThaliaChat.contextText(ChatAIFixture.context())
        #expect(text.hasPrefix("<thalia_stand>\n### Jahresziele und Kategorien"))
        #expect(text.hasSuffix("</thalia_stand>"))
        #expect(text.contains("### Aktuelle Woche KW6 ("))
        #expect(text.contains("#### Wochenbericht KW6"), "the report's heading sits under the block's")
        #expect(text.contains("### Letzte Woche KW5 ("))
        #expect(text.contains("- KW4: Wertung 7,2\n- KW5: Wertung 7,8"))
        #expect(text.contains("Apple-Health-Werte sind nicht mitgesendet"))
        let withHealth = ThaliaChat.contextText(ChatAIFixture.context(includesHealth: true, lastWeek: false))
        #expect(!withHealth.contains("nicht mitgesendet"))
        #expect(!withHealth.contains("Letzte Woche"))
        var empty = ChatAIFixture.context()
        empty.currentReport = nil
        empty.scores = []
        let bare = ThaliaChat.contextText(empty)
        #expect(bare.contains("Noch kein Plan für diese Woche."))
        #expect(bare.contains("### Wertungen der letzten Wochen\nNoch keine."))
    }

    @Test func messageSendsTheStateOnlyWhenGiven() {
        #expect(ThaliaChat.message("  Wie lief KW5?  ", context: nil) == "Wie lief KW5?")
        #expect(ThaliaChat.message("Wie lief KW5?", context: "<thalia_stand>\nx\n</thalia_stand>")
            == "<thalia_stand>\nx\n</thalia_stand>\n\nWie lief KW5?")
        #expect(ThaliaChat.message("Hallo", context: "") == "Hallo")
    }

    @Test func digestIsStableFNV() {
        #expect(ThaliaChat.digest("") == "cbf29ce484222325")
        #expect(ThaliaChat.digest("a") == "af63dc4c8601ec8c")
        let state = ThaliaChat.contextText(ChatAIFixture.context())
        #expect(ThaliaChat.digest(state) == ThaliaChat.digest(state))
        #expect(ThaliaChat.digest(state) != ThaliaChat.digest(state + " "))
        #expect(ThaliaChat.digest(state).count == 16)
    }

    @Test func repairQuestionListsEachProblemOnce() {
        let question = ThaliaChat.repairQuestion(problems: ["Zeile 3: unbekannte Kategorie 9.9", "Zeile 3: unbekannte Kategorie 9.9", " "])
        #expect(question.hasPrefix("Thalias Vorschau hat beim Lesen deiner CSV in csv Folgendes gefunden:\n- Zeile 3: unbekannte Kategorie 9.9\n\n"))
        #expect(question.hasSuffix("Antworte nur mit dem JSON nach dem Schema."))
        let many: [String] = (1...25).map { "Problem \($0)" }
        let long = ThaliaChat.repairQuestion(problems: many)
        #expect(long.contains("- Problem 20\n- … und 5 weitere"))
        #expect(!long.contains("Problem 21"))
    }
}

@Suite("Kv13 Thalia fragen – answers")
struct ChatAIAnswerTests {
    @Test func readsTheJSONAnswerLeniently() {
        let json = #"{"answer":"Gern – hier ist der Vorschlag.","csv":"category,5,5,Lesen","change_summary":"Lesen bekommt eine Beschreibung."}"#
        let answer = ThaliaChat.parseAnswer(json)
        #expect(answer?.answer == "Gern – hier ist der Vorschlag.")
        #expect(answer?.changeSummary == "Lesen bekommt eine Beschreibung.")
        #expect(answer?.importText == PlanCSV.header + "\ncategory,5,5,Lesen", "the header goes in front")
        let fenced = ThaliaChat.parseAnswer("Hier:\n```json\n{\"answer\":\"Nur eine Antwort.\",\"csv\":\"\",\"change_summary\":\"\"}\n```")
        #expect(fenced?.answer == "Nur eine Antwort.")
        #expect(fenced?.importText == nil)
        #expect(ThaliaChat.parseAnswer(#"{"other":"x"}"#) == nil)
        #expect(ThaliaChat.parseAnswer(#"{"answer":"","csv":"","change_summary":""}"#) == nil)
        #expect(ThaliaChat.parseAnswer("   ") == nil)
    }

    @Test func plainTextIsAnAnswerAndItsCSVBlockTheRows() {
        #expect(ThaliaChat.parseAnswer("Deine Woche war ruhig.") == ThaliaChatAnswer(answer: "Deine Woche war ruhig."))
        let text = "Hier ist die Änderung:\n```csv\ntype,id,parent,title\ncategory,2.1,2,Bücher\n```\nSchau sie dir an."
        let answer = ThaliaChat.parseAnswer(text)
        #expect(answer?.csv == "type,id,parent,title\ncategory,2.1,2,Bücher")
        #expect(answer?.answer == "Hier ist die Änderung:\nSchau sie dir an.")
    }

    @Test func shownTextFallsBackToTheSummary() {
        #expect(ThaliaChatAnswer(answer: "", csv: "x", changeSummary: "Ein neuer Messwert.").shownText == "Ein neuer Messwert.")
        #expect(ThaliaChatAnswer(answer: "Antwort", changeSummary: "Zusammenfassung").shownText == "Antwort")
    }

    @Test func streamingAnswerUnescapesAsFarAsItCame() {
        #expect(ThaliaChat.streamingAnswer("") == "")
        #expect(ThaliaChat.streamingAnswer(#"{"ans"#) == "")
        #expect(ThaliaChat.streamingAnswer(#"{"answer": "#) == "")
        #expect(ThaliaChat.streamingAnswer(#"{"answer":"Hallo\nWe"#) == "Hallo\nWe")
        #expect(ThaliaChat.streamingAnswer(#"{"answer":"Sag \"Ja\" und "#) == "Sag \"Ja\" und ")
        #expect(ThaliaChat.streamingAnswer(#"{"answer":"gr\u00fc"#) == "grü")
        #expect(ThaliaChat.streamingAnswer(#"{"answer":"gr\u00"#) == "gr", "an escape that isn't complete waits")
        #expect(ThaliaChat.streamingAnswer(#"{"answer":"a\"#) == "a")
        #expect(ThaliaChat.streamingAnswer(#"{"answer":"Fertig.","csv":"type"#) == "Fertig.")
        #expect(ThaliaChat.streamingAnswer(#"{"answer":"\ud83d\ude00 gut"}"#) == "😀 gut")
    }
}

@Suite("Kv13 Thalia fragen – transcript and proposals")
struct ChatAITranscriptTests {
    @Test func entriesGetIdsAndCanBeTakenBack() {
        var transcript = ThaliaChatTranscript()
        #expect(transcript.isEmpty)
        let first = transcript.add(.person, "Wie lief KW5?")
        let second = transcript.add(.thalia, "Gut.")
        #expect(first == 0 && second == 1)
        transcript.remove(id: first)
        #expect(transcript.entries.map(\.id) == [1])
        #expect(transcript.add(.person, "Und KW6?") == 2)
    }

    @Test func roundTripsAsAFileAndRefusesNewerVersions() throws {
        var transcript = ThaliaChatTranscript()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        transcript.add(.person, "Setz Laufen auf 3× pro Woche", date: date)
        let proposal = ThaliaChatTranscript.Proposal(csv: PlanCSV.header + "\ncategory,1.1,1,Bewegung", summary: "Laufen dreimal.",
                                                     changeCount: 3, headline: "1 Zeile", openProblems: ["Hinweis"])
        transcript.add(.thalia, "Hier ist der Vorschlag.", proposal: proposal, date: date)
        transcript.messages = [AIMessage.user("Frage"), AIMessage(role: .assistant, content: [AIBlock.text("{\"answer\":\"x\"}")])]
        transcript.contextDigest = ThaliaChat.digest("stand")
        let data = try #require(transcript.encoded)
        let read = try #require(ThaliaChatTranscript.decoded(from: data))
        #expect(read == transcript)
        #expect(read.entries[1].proposal?.title == "Vorschlag · 3 Änderungen")
        var newer = transcript
        newer.version = ThaliaChatTranscript.currentVersion + 1
        let newerData = try #require(newer.encoded)
        #expect(ThaliaChatTranscript.decoded(from: newerData) == nil)
        #expect(ThaliaChatTranscript.decoded(from: Data("kein json".utf8)) == nil)
    }

    @Test func proposalTitleCountsChanges() {
        #expect(ThaliaChatTranscript.Proposal(csv: "x", changeCount: 1).title == "Vorschlag · 1 Änderung")
        #expect(ThaliaChatTranscript.Proposal(csv: "x", changeCount: 4).title == "Vorschlag · 4 Änderungen")
    }

    @Test func longHistorySuggestsANewChat() {
        var transcript = ThaliaChatTranscript()
        #expect(!transcript.isLong)
        transcript.messages = [AIMessage.user(String(repeating: "a", count: ThaliaChatTranscript.longCharacters))]
        #expect(transcript.isLong)
    }

    @Test func changeCountCountsWhatTheImportWouldDo() {
        let existing = ChatAIFixture.templateStructure
        let changed = ImportPreview(text: ThaliaAIDemo.chatCSV, existing: existing)
        #expect(changed.document.skipped.isEmpty && changed.document.warnings.isEmpty, "\(changed.document.skipped) \(changed.document.warnings)")
        #expect(changed.changeCount == 2, "categories 4 and 5 get new descriptions")
        #expect(changed.hasChanges)
        var same = PlanCSV.Document()
        same.categories = Array(Template.categories.prefix(2))
        let unchanged = ImportPreview(text: PlanCSV.export(same), existing: existing)
        #expect(unchanged.changeCount == 0)
        #expect(!unchanged.hasChanges)
        let fresh = ImportPreview(text: ThaliaAIDemo.chatCSV, existing: ExistingState())
        #expect(fresh.changeCount == 2, "created counts too")
    }

    @Test func repairLeavesTheGoalCountNoteToThePreview() {
        var doc = PlanCSV.Document()
        if var goal = Template.goals.first { goal.details = "Neu beschrieben."; doc.goals = [goal] }
        let rows = PlanCSV.export(doc)
        let preview = ImportPreview(text: rows, existing: ChatAIFixture.templateStructure)
        let legacy = PlanCSV.goalCountWarning(fileGoals: 1, goalCount: nil) ?? ""
        #expect(preview.document.warnings.contains(legacy), "the preview still shows it")
        #expect(ThaliaChat.repairProblems(rows: rows, document: preview.document).isEmpty)
        #expect(ThaliaChat.isGoalCountWarning(PlanCSV.goalCountWarning(fileGoals: 2, goalCount: 4) ?? ""))
        #expect(!ThaliaChat.isGoalCountWarning("Kategorie 9.1 gehört zu Jahresziel 9, das in der Datei fehlt."))
        #expect(ThaliaChat.repairProblems(rows: "kein csv", document: PlanCSV.Document()) == [ThaliaAIPrompts.noCSVProblem])
    }

    @Test func demoChatIsAValidProposal() throws {
        let answer = try #require(ThaliaChat.parseAnswer(ThaliaAIDemo.chatJSON))
        #expect(answer == ThaliaAIDemo.chatAnswer)
        let rows = try #require(answer.importText)
        #expect(rows.hasPrefix(PlanCSV.header))
        let preview = ImportPreview(text: rows, existing: ChatAIFixture.templateStructure)
        let problems = ThaliaChat.repairProblems(rows: rows, document: preview.document)
        #expect(problems.isEmpty, "\(problems)")
        #expect(preview.document.warnings.isEmpty, "\(preview.document.warnings)")
        #expect(!ThaliaAIDemo.chatQuestion.isEmpty && ThaliaChat.examples.count == 3)
    }
}

enum AnalysisAIFixture {
    static let period = GoalPeriod(start: DayKey(year: 2027, month: 1, day: 4), end: DayKey(year: 2027, month: 12, day: 31),
                                   reviewWeek: WeekKey(year: 2027, week: 26), motto: "Ruhig bleiben.")

    static var report: PeriodReport {
        PeriodReport(weeks: [AITasksFixture.reportInput()], goalScores: [AITasksFixture.week: ["1": 7.0, "2": 6.0]], ideas: [])
    }
}

@Suite("Kv13 Thalia-Analyse")
struct AnalysisAITests {
    @Test func reviewDropsTheRequestAndHidesHealthMeasures() {
        let full = AnalysisAIFixture.report.markdown(period: AnalysisAIFixture.period)
        #expect(full.contains("## Bitte"))
        let shown = ThaliaAnalysis.reviewText(AnalysisAIFixture.report, period: AnalysisAIFixture.period,
                                              hiddenHealthCodes: ["schlaf", "schritte"])
        #expect(!shown.contains("## Bitte") && !shown.contains("Hilf mir bei der Zielüberprüfung"))
        #expect(shown.contains("## Jahresziele"))
        let sleepLines = shown.components(separatedBy: "\n").filter { $0.hasPrefix("- Schlaf:") }
        #expect(sleepLines == ["- Schlaf: \(WeekReport.healthNotSent)"])
        #expect(shown.contains("- Schritte: \(WeekReport.healthNotSent)"))
        #expect(shown.contains("- Lesen:"), "other measures keep their values")
        let withHealth = ThaliaAnalysis.reviewText(AnalysisAIFixture.report, period: AnalysisAIFixture.period)
        #expect(!withHealth.contains(WeekReport.healthNotSent))
        #expect(!withHealth.contains("## Bitte"))
    }

    @Test func withoutRequestKeepsLaterSectionsAndLeavesOtherTextAlone() {
        #expect(ThaliaAnalysis.withoutRequest("# A\n\n## Bitte\nHilf mir.\n\n## Danach\nText\n") == "# A\n\n## Danach\nText")
        #expect(ThaliaAnalysis.withoutRequest("# A\nText\n") == "# A\nText")
    }

    @Test func questionCarriesReviewLastWeekAndTheRequest() {
        let question = ThaliaAnalysis.question(review: "# Zielüberprüfung\nTabelle", lastWeek: ChatAIFixture.last,
                                               lastWeekReport: "# Wochenbericht KW5\n")
        #expect(question.hasPrefix("<rueckblick>\n# Zielüberprüfung\nTabelle\n</rueckblick>\n\n<letzte_woche name=\"KW5\">\n# Wochenbericht KW5\n</letzte_woche>"))
        #expect(question.contains("genau 3 konkrete Hinweise"))
        #expect(question.hasSuffix("Antworte nur mit dem JSON nach dem Schema."))
        let alone = ThaliaAnalysis.question(review: "R")
        #expect(!alone.contains("<letzte_woche"))
    }

    @Test func parsesLenientlyAndKeepsThreeHints() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let json = #"""
        Hier ist sie:
        ```json
        {"summary":"Stabil.","wins":["- Bewegung jeden Tag"," "],"slips":"1. Abends müde\n2. Wenig PH","trends":[{"text":"Lesen steigt"}],
         "hints":["Eins","Zwei","Drei","Vier"]}
        ```
        """#
        let result = ThaliaAnalysis.parse(json, createdAt: date, week: ChatAIFixture.last)
        #expect(result?.summary == "Stabil.")
        #expect(result?.wins == ["Bewegung jeden Tag"])
        #expect(result?.slips == ["Abends müde", "Wenig PH"])
        #expect(result?.trends == ["Lesen steigt"])
        #expect(result?.hints == ["Eins", "Zwei", "Drei"])
        #expect(result?.createdAt == date && result?.week == ChatAIFixture.last)
        #expect(ThaliaAnalysis.parse(#"{"other":1}"#) == nil)
        #expect(ThaliaAnalysis.parse(#"{"summary":"","wins":[],"slips":[],"trends":[],"hints":[]}"#) == nil)
        #expect(ThaliaAnalysis.parse("keine Antwort") == nil)
    }

    @Test func resultRoundTripsAsAFile() throws {
        let result = ThaliaAIDemo.analysisResult(now: Date(timeIntervalSince1970: 1_800_000_000), week: ChatAIFixture.last)
        let data = try #require(result.encoded)
        let read = try #require(ThaliaAnalysisResult.decoded(from: data))
        #expect(read == result)
        #expect(read.hints.count == ThaliaAnalysis.hintCount)
    }

    @Test func demoJSONReadsAsTheDemoResult() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let read = try #require(ThaliaAnalysis.parse(ThaliaAIDemo.analysisJSON, createdAt: date))
        #expect(read == ThaliaAIDemo.analysisResult(now: date))
    }

    @Test func autoRunOnlyWhenSwitchedOnAndReady() {
        #expect(ThaliaAnalysis.shouldAutoRun(enabled: true, hasKey: true, hasConsent: true, hasModel: true, isDemo: false,
                                             isSandbox: false, isRunning: false))
        #expect(!ThaliaAnalysis.shouldAutoRun(enabled: false, hasKey: true, hasConsent: true, hasModel: true, isDemo: false,
                                              isSandbox: false, isRunning: false), "off by default")
        #expect(!ThaliaAnalysis.shouldAutoRun(enabled: true, hasKey: false, hasConsent: true, hasModel: true, isDemo: false,
                                              isSandbox: false, isRunning: false))
        #expect(!ThaliaAnalysis.shouldAutoRun(enabled: true, hasKey: true, hasConsent: false, hasModel: true, isDemo: false,
                                              isSandbox: false, isRunning: false))
        #expect(!ThaliaAnalysis.shouldAutoRun(enabled: true, hasKey: true, hasConsent: true, hasModel: false, isDemo: false,
                                              isSandbox: false, isRunning: false))
        #expect(!ThaliaAnalysis.shouldAutoRun(enabled: true, hasKey: true, hasConsent: true, hasModel: true, isDemo: true,
                                              isSandbox: false, isRunning: false))
        #expect(!ThaliaAnalysis.shouldAutoRun(enabled: true, hasKey: true, hasConsent: true, hasModel: true, isDemo: false,
                                              isSandbox: true, isRunning: false))
        #expect(!ThaliaAnalysis.shouldAutoRun(enabled: true, hasKey: true, hasConsent: true, hasModel: true, isDemo: false,
                                              isSandbox: false, isRunning: true))
    }

    @Test func lastClosedWeekIsTheNewestUpToTheWeek() {
        let weeks = [WeekKey(year: 2027, week: 3), WeekKey(year: 2027, week: 5), WeekKey(year: 2027, week: 9)]
        #expect(ThaliaAnalysis.lastClosedWeek(weeks, upTo: ChatAIFixture.week) == WeekKey(year: 2027, week: 5))
        #expect(ThaliaAnalysis.lastClosedWeek([], upTo: ChatAIFixture.week) == nil)
    }
}

@Suite("Kv13 own model and depth per task")
struct ChatAITaskChoiceTests {
    let models: [AIModelInfo] = [ChatAIFixture.modelA, ChatAIFixture.modelB]

    @Test func defaultUsesTheChoiceAbove() {
        let choice = ThaliaAITaskChoice()
        #expect(choice.isDefault)
        let run = choice.resolved(selectedModelID: "model-b", effort: .xhigh, models: models)
        #expect(run.modelID == "model-b")
        #expect(run.effort == .high, "fitted to the model")
        let none = choice.resolved(selectedModelID: nil, effort: .high, models: models)
        #expect(none.modelID == nil && none.effort == .high)
    }

    @Test func ownModelAndDepthWinWhileListed() {
        let own = ThaliaAITaskChoice(modelID: "model-a", depth: .gruendlich)
        let run = own.resolved(selectedModelID: "model-b", effort: .medium, models: models)
        #expect(run.modelID == "model-a" && run.effort == .xhigh)
        let gone = ThaliaAITaskChoice(modelID: "model-z", depth: .schnell)
        let fallback = gone.resolved(selectedModelID: "model-b", effort: .high, models: models)
        #expect(fallback.modelID == "model-b" && fallback.effort == .medium)
    }

    @Test func storesAsJSON() {
        let choice = ThaliaAITaskChoice(modelID: "model-a", depth: .standard)
        #expect(ThaliaAITaskChoice.decoded(from: choice.encoded) == choice)
        #expect(ThaliaAITaskChoice.decoded(from: nil).isDefault)
        #expect(ThaliaAITaskChoice.decoded(from: Data("x".utf8)).isDefault)
        #expect(ThaliaAITaskChoice.key(for: .chat) == "ai.task.chat")
        #expect(ThaliaAITaskChoice.key(for: .analysis) == "ai.task.analysis")
    }
}
