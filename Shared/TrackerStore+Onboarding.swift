import Foundation
import SwiftData
import BinisoftKit
import ThaliaCore

// Kv12 wave 2 (App 1, "Thalia einrichten"): the store side of the onboarding. The summary step builds the plan file from the
// draft (`OnboardingBuilder.document`), reads it like the import sheet does (`onboardingPreview` – without the "10 goals"
// warning, the person chose how many goals they have) and applies it through the import's own apply path
// (`apply(_:)`: goals, categories, the first week with its day types, measures and items, the goal results as `record`
// rows). Then the records the file doesn't carry are written in one change: the profile (`profile.main`), the goal year
// (`goal.start/end/review/motto` – with the default motto, so the store never falls back to a built-in one) and the weekly
// rules as plan basis sections ("regel", noted in the plan basis's log like a change in the app).
//
// "Widerrufen" takes everything back when the store was empty before (the first run): the goals, categories, the first
// week's plan, items and measures it made are deleted, the day types go back, the results and the records go. On a store
// that already had goals the import's own rules apply (a re-planned week went to the archive) and nothing is offered.
// Nothing here runs on the watch's screens, but Shared compiles there too: Foundation and SwiftData only. Logs carry counts.

/// What "Thalia einrichten" changed – `TrackerStore.undoOnboarding(_:)` takes it back.
struct OnboardingApplied {
    /// The import of the plan file.
    var importResult: TrackerStore.ImportResult
    /// The records written after it (profile, goal year, plan basis sections and their log), with their values before.
    var change = RecordChange()
    /// The store had no goals, categories or items before – "Widerrufen" can take everything back.
    var startedEmpty: Bool
    /// The first week.
    var week: WeekKey
    /// What the import made that wasn't there before (keys; items and measures by their code in `week`).
    var goalKeys: Set<String> = []
    var categoryKeys: Set<String> = []
    var itemCodes: Set<String> = []
    var measureCodes: Set<String> = []
    /// The first week's row was made by the import.
    var madePlan = false
    /// The goal results' keys (`goal.result.<id>`) that weren't stored before.
    var resultKeys: [String] = []
    /// Counted for the toast.
    var goals = 0
    var categories = 0
    var items = 0
    var measures = 0

    /// The whole set-up can be taken back.
    var canUndo: Bool { startedEmpty }

    /// "Thalia ist eingerichtet: 4 Jahresziele · 9 Kategorien" (the toast).
    var toastText: String {
        "Thalia ist eingerichtet: " + Format.count(goals, "Jahresziel", "Jahresziele") + " · "
            + Format.count(categories, "Kategorie", "Kategorien")
    }
}

extension TrackerStore {
    // MARK: First run

    /// Nothing to work with yet: no goals, no categories, no week items (the onboarding's first-run rule – the owner's
    /// store, and any store with a structure, never counts).
    var isEmptyForOnboarding: Bool {
        liveGoals().isEmpty && liveCategories().isEmpty && !hasLiveItems()
    }

    /// Any planned item in any week (one fetched at most).
    func hasLiveItems() -> Bool {
        var descriptor = FetchDescriptor<PlanItem>(predicate: #Predicate<PlanItem> { $0.deletedAt == nil })
        descriptor.fetchLimit = 1
        return !fetch(descriptor).isEmpty
    }

    /// The goal keys the store holds (the summary warns that the same numbers are written over).
    func onboardingGoalKeys() -> [String] {
        let keys: [String] = Array(Set(liveGoals().map(\.key)))
        return keys.sorted { a, b in
            let left: Int = Int(a) ?? Int.max
            let right: Int = Int(b) ?? Int.max
            return left == right ? a < b : left < right
        }
    }

    // MARK: Preview

    /// The plan file read as the import sheet reads it (`backgroundPreview`), off the main thread – without the check
    /// for "10 goals": the onboarding has as many goals as the person chose (`goalCount: 0`).
    func onboardingPreview(_ text: String) async -> ImportPreview {
        let structure: ExistingState = existingState(weeks: [], includeRecords: false, includeWork: false)
        let probe: PlanCSV.Document = await Task.detached(priority: .userInitiated) {
            PlanCSV.parse(text, knownCategories: structure.categoryTitles, knownMeasures: structure.measureCodes,
                          knownGoals: Set(structure.goals.keys), goalCount: 0)
        }.value
        let existing: ExistingState = existingState(for: probe)
        return await Task.detached(priority: .userInitiated) {
            TrackerStore.preview(text, probe: probe, existing: existing, goalCount: 0)
        }.value
    }

    // MARK: Applying

    /// "Thalia einrichten": the previewed plan file through the import, then the profile, the goal year and the weekly
    /// rules (`OnboardingBuilder.records`). The goal results come with the file (`record` rows) and are not written again.
    @discardableResult
    func applyOnboarding(_ draft: OnboardingDraft, preview: ImportPreview, firstWeek: WeekKey, now: Date = Date()) -> OnboardingApplied {
        let goalsBefore: Set<String> = Set(liveGoals().map(\.key))
        let categoriesBefore: Set<String> = Set(liveCategories().map(\.key))
        let itemsBefore: Set<String> = Set(items(firstWeek).map(\.code))
        let measuresBefore: Set<String> = Set(measures(firstWeek).map(\.code))
        let hadPlan: Bool = plan(firstWeek) != nil
        let empty: Bool = goalsBefore.isEmpty && categoriesBefore.isEmpty && !hasLiveItems()
        let resultKeys: [String] = preview.document.records.map(\.key)
        let storedResults: Set<String> = Set(settings(keys: resultKeys).map(\.key))

        let result: ImportResult = apply(preview)

        var applied = OnboardingApplied(importResult: result, startedEmpty: empty, week: firstWeek)
        let goalsAfter: Set<String> = Set(liveGoals().map(\.key))
        let categoriesAfter: Set<String> = Set(liveCategories().map(\.key))
        applied.goalKeys = goalsAfter.subtracting(goalsBefore)
        applied.categoryKeys = categoriesAfter.subtracting(categoriesBefore)
        applied.itemCodes = Set(items(firstWeek).map(\.code)).subtracting(itemsBefore)
        applied.measureCodes = Set(measures(firstWeek).map(\.code)).subtracting(measuresBefore)
        applied.madePlan = !hadPlan && plan(firstWeek) != nil
        applied.resultKeys = resultKeys.filter { !storedResults.contains($0) }
        applied.goals = preview.document.goals.count
        applied.categories = preview.document.categories.count
        applied.items = preview.document.items.count
        applied.measures = preview.document.measures.count

        // The records besides the file: the profile and the goal year in one change …
        let records: OnboardingRecords = OnboardingBuilder.records(draft, now: now)
        var change = RecordChange()
        write(records.profile, now: now, change: &change)
        for row in records.settings {
            writeSetting(row.key, row.value, now: now, change: &change)
        }
        commit(change)
        // … then each weekly rule as a plan basis section (noted in its log, as when it is added in the app).
        for entry in records.planBasis {
            change.merge(savePlanBasisEntry(entry))
        }
        applied.change = change
        AppLog.info("Onboarding applied: \(applied.goals) goals, \(applied.categories) categories, \(applied.items) items, \(applied.measures) measures, \(applied.resultKeys.count) results, \(records.planBasis.count) rules", category: "store")
        return applied
    }

    /// "Widerrufen" after "Thalia einrichten" on a store that was empty: what it made is deleted (not moved to "Zuletzt
    /// gelöscht" – it is the set-up itself), the day types go back, the results and records go (profile, goal year, rules).
    func undoOnboarding(_ applied: OnboardingApplied) {
        guard applied.canUndo else { return }
        for item in items(applied.week) where applied.itemCodes.contains(item.code) {
            context.delete(item)
        }
        for measure in measures(applied.week) where applied.measureCodes.contains(measure.code) {
            context.delete(measure)
        }
        if applied.madePlan {
            let key: String = applied.week.string
            for plan in allPlans() where plan.weekKey == key && plan.deletedAt == nil {
                context.delete(plan)
            }
        }
        for category in liveCategories() where applied.categoryKeys.contains(category.key) {
            context.delete(category)
        }
        for goal in liveGoals() where applied.goalKeys.contains(goal.key) {
            context.delete(goal)
        }
        var removed = RecordChange()
        let now = Date()
        for key in applied.resultKeys {
            writeSetting(key, nil, now: now, change: &removed)
        }
        commit(removed)
        // The days' types as they were.
        undoImport(applied.importResult)
        undo(applied.change)
        AppLog.info("Onboarding undone: \(applied.goalKeys.count) goals, \(applied.itemCodes.count) items, \(applied.resultKeys.count) results removed", category: "store")
    }
}
