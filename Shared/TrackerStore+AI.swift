import Foundation
import SwiftData
import BinisoftKit
import ThaliaCore

// Kv12 (AI tasks): what the AI reads from the store – the week plan's question (the planning prompt, by default
// without Apple Health values), the document check's structure text and the inputs of the pre-analysis. Reads only:
// nothing here writes, and every answer goes through the existing import preview (`PlanHandoff`). The texts and the
// rules live in ThaliaCore (`ThaliaAIPrompts`, `AIPreflight`), tested there. Logs carry counts only.

extension TrackerStore {
    /// The week plan's question: the planning prompt for `target` with `own` (section F, `WeekPlanningText.own`) and
    /// the answer rule. `includeHealth` false (the default; the setting `ThaliaAIPrompts.includeHealthKey` turns it
    /// on): the source week's Health measures read "aus Apple Health – nicht mitgesendet".
    func aiWeekQuestion(for target: WeekKey, today: DayKey, own: String? = nil, includeHealth: Bool = false) -> String {
        let prompt: String = planningPrompt(for: target, today: today, own: own, includeHealth: includeHealth)
        return ThaliaAIPrompts.weekQuestion(prompt: prompt)
    }

    /// The pre-analysis of a week plan: the question and the system prompt as input, the categories as sections, the
    /// plan basis entries and period rules as rules, `own` as free text.
    func aiWeekProfile(question: String, own: String? = nil) -> AIPreflight.Profile {
        let system: Int = ThaliaAITask.weekPlan.system.reduce(0) { $0 + $1.count }
        return AIPreflight.analyze(task: .weekPlan, inputCharacters: question.count + system, sections: aiCategoryCount(),
                                   rules: aiRuleCount(), freeTextCharacters: own?.count ?? 0)
    }

    /// The document check's view of Thalia: goals and categories (ids), the goals' results (Health values hidden)
    /// and the plan of this week – or of the latest planned week before it – as plan CSV (`ThaliaAIPrompts.structureText`).
    func aiStructureText(today: DayKey) -> String {
        let week: WeekKey? = items(today.week).isEmpty ? latestPlannedWeek(before: today.week) : today.week
        let context = weekContext(for: today.week, today: today, goalYear: false)
        let plan: PlanCSV.Document? = week.map { exportDocument(weeks: [$0]) }
        let goals: [GoalRecord] = context.data.goals
        let categories: [CategoryRecord] = context.data.categories
        AppLog.info("AI structure built (\(goals.count) goals, \(categories.count) categories)", category: "ai")
        return ThaliaAIPrompts.structureText(goals: goals, categories: categories, results: resultLines(today: today),
                                             plan: plan, planWeek: week)
    }

    /// The document check's question for `document` (its text, as read by `PlanBasisFile.read` or pasted).
    func aiCheckQuestion(document: String, documentName: String, today: DayKey) -> String {
        ThaliaAIPrompts.checkQuestion(structure: aiStructureText(today: today), document: document, documentName: documentName)
    }

    /// The pre-analysis of a document check: the question and the system prompt as input, `pages` (a PDF's page count;
    /// nil: estimated from the document's characters), the categories and rules of the structure.
    func aiCheckProfile(question: String, document: String, pages: Int? = nil) -> AIPreflight.Profile {
        let system: Int = ThaliaAITask.documentCheck.system.reduce(0) { $0 + $1.count }
        let documentPages: Int = pages ?? AIPreflight.pages(characters: document.count)
        return AIPreflight.analyze(task: .documentCheck, inputCharacters: question.count + system, sections: aiCategoryCount(),
                                   rules: aiRuleCount(), documentPages: documentPages)
    }

    /// The live categories (one per key).
    private func aiCategoryCount() -> Int {
        Set(liveCategories().map(\.key)).count
    }

    /// The plan basis entries and the period rules (not in the trash).
    private func aiRuleCount() -> Int {
        planBasisEntries().count + periodRules().count
    }
}
