#if os(iOS) || os(macOS)
import Foundation
import AppIntents
import CoreSpotlight
import UniformTypeIdentifiers
import SwiftData
import BinisoftKit
import ThaliaCore

// v18 (WP26): Thalia in Spotlight – the categories ("1.2 Training") and the annual goals as app entities. A tap on a result
// opens Thalia there (`OpenCategoryIntent`, `OpenAnnualGoalIntent`); Shortcuts and Siri offer both as actions, too. The index
// stays on the device. `SpotlightIndexer` fills it from the real store only – never from the demo or the practice page, so no
// sample data lands in Spotlight.

// MARK: Categories

/// A category for Spotlight, Siri and Shortcuts: id = its key ("1.2"), shown as "1.2 Training" with "Ziel 1 · Gesundheit".
struct CategoryEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Kategorie"
    static let defaultQuery = CategoryEntityQuery()

    /// The category key ("1.2").
    let id: String
    let title: String
    let goalKey: String
    let goalTitle: String

    /// "1.2 Training" – the key alone without a title.
    var label: String {
        guard !title.isEmpty else { return id }
        return "\(id) \(title)"
    }

    /// "Ziel 1 · Gesundheit" – "Ziel 1" without the goal's title, empty without a goal.
    var goalLabel: String {
        guard !goalKey.isEmpty else { return "" }
        guard !goalTitle.isEmpty else { return "Ziel \(goalKey)" }
        return "Ziel \(goalKey) · \(goalTitle)"
    }

    var displayRepresentation: DisplayRepresentation {
        let shownTitle: String = label
        let goal: String = goalLabel
        guard !goal.isEmpty else { return DisplayRepresentation(title: "\(shownTitle)") }
        return DisplayRepresentation(title: "\(shownTitle)", subtitle: "\(goal)")
    }

    /// What Spotlight shows and finds: the title, „Kategorie in Thalia“ with the goal, the goal's title as a keyword.
    var attributeSet: CSSearchableItemAttributeSet {
        let attributes: CSSearchableItemAttributeSet = CSSearchableItemAttributeSet(contentType: UTType.content)
        let shownTitle: String = label
        let goal: String = goalLabel
        attributes.title = shownTitle
        attributes.displayName = shownTitle
        if goal.isEmpty {
            attributes.contentDescription = "Kategorie in Thalia"
        } else {
            attributes.contentDescription = "Kategorie in Thalia – \(goal)"
        }
        let words: [String] = [title, goalTitle, "Kategorie", "Thalia"]
        attributes.keywords = words.filter { !$0.isEmpty }
        return attributes
    }

    /// Every live category, one copy per key (the most recently changed one), in plan order ("1.10" after "1.9").
    @MainActor
    static func all(in store: TrackerStore) -> [CategoryEntity] {
        let goals: [String: AnnualGoal] = store.liveGoals().latest(by: \.key, modified: \.modifiedAt)
        let categories: [TrackCategory] = Array(store.liveCategories().latest(by: \.key, modified: \.modifiedAt).values)
            .filter { !$0.key.isEmpty }
            .sorted { SpotlightIndexer.inPlanOrder($0.key, $1.key) }
        return categories.map { (category: TrackCategory) -> CategoryEntity in
            let goalTitle: String = goals[category.goalKey]?.title ?? ""
            return CategoryEntity(id: category.key, title: category.title, goalKey: category.goalKey, goalTitle: goalTitle)
        }
    }
}

/// The categories of the plan for Siri, Shortcuts and a Spotlight result (a saved id finds the category with that key).
struct CategoryEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [CategoryEntity] {
        let all: [CategoryEntity] = CategoryEntity.all(in: intentStore())
        return identifiers.compactMap { (id: String) -> CategoryEntity? in all.first { $0.id == id } }
    }

    @MainActor
    func suggestedEntities() async throws -> [CategoryEntity] {
        CategoryEntity.all(in: intentStore())
    }

    @MainActor
    func entities(matching string: String) async throws -> [CategoryEntity] {
        let needle: String = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let all: [CategoryEntity] = CategoryEntity.all(in: intentStore())
        guard !needle.isEmpty else { return all }
        return all.filter { (entity: CategoryEntity) -> Bool in
            entity.id == needle || entity.title.lowercased().contains(needle) || entity.goalTitle.lowercased().contains(needle)
        }
    }
}

// MARK: Annual goals

/// An annual goal for Spotlight, Siri and Shortcuts: id = its key ("1" … "10"), shown as its title with
/// "Jahresziel 1 · 3 Kategorien".
struct AnnualGoalEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Jahresziel"
    static let defaultQuery = AnnualGoalEntityQuery()

    /// The goal key ("1").
    let id: String
    let title: String
    /// The goal's categories ("1.1 Ernährung", "1.2 Training" …) – Spotlight finds the goal by them, too.
    let categoryLabels: [String]

    /// The goal's title – "Ziel 1" without one.
    var label: String {
        guard !title.isEmpty else { return "Ziel \(id)" }
        return title
    }

    /// "Jahresziel 1 · 3 Kategorien".
    var detail: String {
        let head: String = "Jahresziel \(id)"
        let count: Int = categoryLabels.count
        if count == 0 { return head }
        if count == 1 { return head + " · 1 Kategorie" }
        return head + " · \(count) Kategorien"
    }

    var displayRepresentation: DisplayRepresentation {
        let shownTitle: String = label
        let shownDetail: String = detail
        return DisplayRepresentation(title: "\(shownTitle)", subtitle: "\(shownDetail)")
    }

    /// What Spotlight shows and finds: the title, „Jahresziel in Thalia“ with the number, the categories as keywords.
    var attributeSet: CSSearchableItemAttributeSet {
        let attributes: CSSearchableItemAttributeSet = CSSearchableItemAttributeSet(contentType: UTType.content)
        let shownTitle: String = label
        attributes.title = shownTitle
        attributes.displayName = shownTitle
        attributes.contentDescription = "Jahresziel in Thalia – \(detail)"
        let words: [String] = ["Ziel \(id)", "Jahresziel", "Thalia"] + categoryLabels
        attributes.keywords = words.filter { !$0.isEmpty }
        return attributes
    }

    /// Every live annual goal, one copy per key (the most recently changed one), in order ("10" after "9"), with the
    /// labels of its categories from `categories`.
    @MainActor
    static func all(in store: TrackerStore, categories: [CategoryEntity]) -> [AnnualGoalEntity] {
        let goals: [AnnualGoal] = Array(store.liveGoals().latest(by: \.key, modified: \.modifiedAt).values)
            .filter { !$0.key.isEmpty }
            .sorted { SpotlightIndexer.inPlanOrder($0.key, $1.key) }
        return goals.map { (goal: AnnualGoal) -> AnnualGoalEntity in
            let labels: [String] = categories.filter { $0.goalKey == goal.key }.map { $0.label }
            return AnnualGoalEntity(id: goal.key, title: goal.title, categoryLabels: labels)
        }
    }

    @MainActor
    static func all(in store: TrackerStore) -> [AnnualGoalEntity] {
        all(in: store, categories: CategoryEntity.all(in: store))
    }
}

/// The annual goals for Siri, Shortcuts and a Spotlight result (a saved id finds the goal with that key).
struct AnnualGoalEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [AnnualGoalEntity] {
        let all: [AnnualGoalEntity] = AnnualGoalEntity.all(in: intentStore())
        return identifiers.compactMap { (id: String) -> AnnualGoalEntity? in all.first { $0.id == id } }
    }

    @MainActor
    func suggestedEntities() async throws -> [AnnualGoalEntity] {
        AnnualGoalEntity.all(in: intentStore())
    }

    @MainActor
    func entities(matching string: String) async throws -> [AnnualGoalEntity] {
        let needle: String = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let all: [AnnualGoalEntity] = AnnualGoalEntity.all(in: intentStore())
        guard !needle.isEmpty else { return all }
        return all.filter { (entity: AnnualGoalEntity) -> Bool in
            entity.id == needle || entity.title.lowercased().contains(needle)
        }
    }
}

// MARK: Opening

/// Opens Thalia on „Heute“ at a category – a tap on a Spotlight result, or the Shortcuts action „Kategorie öffnen“.
/// The destination is "category:<key>" (`destination(for:)`); `AppModel.route` shows Heute for it.
struct OpenCategoryIntent: OpenIntent {
    static let title: LocalizedStringResource = "Kategorie öffnen"
    static let description: IntentDescription? = IntentDescription("Öffnet Thalia bei einer Kategorie auf „Heute“.")
    static let openAppWhenRun = true

    @Parameter(title: "Kategorie")
    var target: CategoryEntity

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$target) öffnen")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingRoute.open(OpenCategoryIntent.destination(for: target.id))
        return .result()
    }

    /// "category:1.2" – the route name for a category's page on Heute.
    static func destination(for key: String) -> String {
        "category:" + key
    }
}

/// Opens the page of an annual goal in Ziele – a tap on a Spotlight result, or the Shortcuts action „Jahresziel öffnen“
/// (the same route as thalia://goal/3).
struct OpenAnnualGoalIntent: OpenIntent {
    static let title: LocalizedStringResource = "Jahresziel öffnen"
    static let description: IntentDescription? = IntentDescription("Öffnet die Seite eines Jahresziels in Thalia.")
    static let openAppWhenRun = true

    @Parameter(title: "Jahresziel")
    var target: AnnualGoalEntity

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$target) öffnen")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let route: ThaliaRoute = ThaliaRoute.goal(target.id)
        PendingRoute.open(route.destination)
        return .result()
    }
}

// MARK: Indexing

/// Puts the categories and annual goals into Spotlight. `requestUpdate(store:)` is the one entry point (after launch,
/// after a plan import, after a sync): it waits 30 seconds for things to settle, then indexes – only when something
/// changed since the last run (a fingerprint in UserDefaults) or the last run is a week old. Never for the demo, the practice
/// page or an empty plan (a new device before its first sync keeps what is indexed). A failure is logged and tried again
/// next time – no toast.
enum SpotlightIndexer {
    static let hashKey = "spotlight.hash"
    static let dateKey = "spotlight.date"
    static let categoryIDsKey = "spotlight.categories"
    static let goalIDsKey = "spotlight.goals"
    /// Raise when what an entity shows in Spotlight changes, so the next run indexes everything again.
    static let formatVersion = "1"
    static let delay: Duration = .seconds(30)
    /// Indexes again after a week even without a change: a restored backup brings the fingerprint back, not the index.
    static let refreshAge: TimeInterval = 7 * 24 * 3600

    @MainActor private static var pending: Task<Void, Never>?
    @MainActor private static var isUpdating = false
    @MainActor private static var updateAgain = false

    /// Indexes in 30 seconds – a later request starts the wait anew.
    @MainActor
    static func requestUpdate(store: TrackerStore) {
        guard SpotlightIndexer.isAllowed(store) else { return }
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(for: SpotlightIndexer.delay)
            guard !Task.isCancelled else { return }
            await SpotlightIndexer.update(store: store)
        }
    }

    /// Indexes now when something changed; a request during a run makes one more run.
    @MainActor
    static func update(store: TrackerStore) async {
        guard SpotlightIndexer.isAllowed(store) else { return }
        if isUpdating {
            updateAgain = true
            return
        }
        isUpdating = true
        var again: Bool = true
        while again {
            updateAgain = false
            await SpotlightIndexer.indexIfChanged(store: store)
            again = updateAgain
        }
        isUpdating = false
    }

    /// Only the real store: not with `-Demo`, not the tour's practice page (both in memory).
    @MainActor
    static func isAllowed(_ store: TrackerStore) -> Bool {
        !LaunchOptions.current.isDemo && !store.isInMemory
    }

    @MainActor
    private static func indexIfChanged(store: TrackerStore) async {
        let categories: [CategoryEntity] = CategoryEntity.all(in: store)
        let goals: [AnnualGoalEntity] = AnnualGoalEntity.all(in: store, categories: categories)
        // An empty plan leaves the index as it is.
        guard !categories.isEmpty || !goals.isEmpty else { return }
        let hash: String = SpotlightIndexer.fingerprint(categories: categories, goals: goals)
        let defaults: UserDefaults = UserDefaults.standard
        let lastRun: Date? = defaults.object(forKey: dateKey) as? Date
        let age: TimeInterval = lastRun.map { (date: Date) -> TimeInterval in Date().timeIntervalSince(date) } ?? .infinity
        let isFresh: Bool = age >= 0 && age < SpotlightIndexer.refreshAge
        guard defaults.string(forKey: hashKey) != hash || !isFresh else { return }
        let categoryIDs: [String] = categories.map { $0.id }
        let goalIDs: [String] = goals.map { $0.id }
        let removedCategories: [String] = SpotlightIndexer.removed(previous: defaults.stringArray(forKey: categoryIDsKey),
                                                                   current: categoryIDs)
        let removedGoals: [String] = SpotlightIndexer.removed(previous: defaults.stringArray(forKey: goalIDsKey),
                                                              current: goalIDs)
        let index: CSSearchableIndex = CSSearchableIndex.default()
        do {
            if !categories.isEmpty {
                try await index.indexAppEntities(categories)
            }
            if !goals.isEmpty {
                try await index.indexAppEntities(goals)
            }
            if !removedCategories.isEmpty {
                try await index.deleteAppEntities(identifiedBy: removedCategories, ofType: CategoryEntity.self)
            }
            if !removedGoals.isEmpty {
                try await index.deleteAppEntities(identifiedBy: removedGoals, ofType: AnnualGoalEntity.self)
            }
        } catch {
            AppLog.warning("Spotlight indexing failed: \(error.localizedDescription)", category: "spotlight")
            return
        }
        defaults.set(hash, forKey: hashKey)
        defaults.set(Date(), forKey: dateKey)
        defaults.set(categoryIDs, forKey: categoryIDsKey)
        defaults.set(goalIDs, forKey: goalIDsKey)
        AppLog.info("Spotlight: \(categories.count) categories, \(goals.count) goals indexed, "
                    + "\(removedCategories.count + removedGoals.count) removed", category: "spotlight")
    }

    /// Plan order ("1.10" after "1.9"); keys with the same numbers by their text, so the order – and the fingerprint – is
    /// the same in every launch.
    static func inPlanOrder(_ first: String, _ second: String) -> Bool {
        let left: [Int] = CategoryRecord.sortKey(first)
        let right: [Int] = CategoryRecord.sortKey(second)
        if left != right { return left.lexicographicallyPrecedes(right) }
        return first < second
    }

    /// The ids indexed last time that are gone now.
    static func removed(previous: [String]?, current: [String]) -> [String] {
        let kept: Set<String> = Set(current)
        return (previous ?? []).filter { !kept.contains($0) }
    }

    /// A stable fingerprint (FNV-1a, the same in every launch – unlike `hashValue`) of everything Spotlight shows.
    static func fingerprint(categories: [CategoryEntity], goals: [AnnualGoalEntity]) -> String {
        let separator: String = "\u{1F}"
        var lines: [String] = ["v" + formatVersion]
        for category in categories {
            let fields: [String] = ["c", category.id, category.title, category.goalKey, category.goalTitle]
            lines.append(fields.joined(separator: separator))
        }
        for goal in goals {
            let fields: [String] = ["g", goal.id, goal.title] + goal.categoryLabels
            lines.append(fields.joined(separator: separator))
        }
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in lines.joined(separator: "\n").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }
}
#endif
