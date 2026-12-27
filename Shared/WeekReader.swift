import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore

/// Reads one week live (SwiftData queries, so changes from other devices show up by themselves)
/// and hands the scored `WeekContext` to its content.
/// v11 P2.14: `goalYear` false reads the goal year's period only – no results, segments, entries or
/// category week scores, like the widget snapshot (the week's score is the same); the reading list, the
/// mappings, the sources, the archive grades and the inbox stay (the reading list feeds values).
struct WeekReader<Content: View>: View {
    let week: WeekKey
    let today: DayKey
    let goalYear: Bool
    let content: (WeekContext) -> Content

    /// v18 (perf): the context the queries read from – part of the shared cache's key (`WeekContextCache`).
    @Environment(\.modelContext) private var modelContext
    @Query private var plans: [WeekPlan]
    @Query private var goals: [AnnualGoal]
    @Query private var categories: [TrackCategory]
    @Query private var items: [PlanItem]
    @Query private var measures: [MeasureDefinition]
    @Query private var marks: [ItemMark]
    @Query private var days: [PlanDay]
    @Query private var entries: [MeasureEntry]
    @Query private var health: [HealthValue]
    @Query private var work: [WorkBlock]
    @Query private var notes: [DayNote]
    @Query private var overrides: [ScoreOverride]
    @Query private var reflections: [Reflection]
    @Query private var changes: [PlanChange]
    /// v9: the week's archive grades (setting `archive.<week>`); v10: the known sources (`x.sources`).
    // HEALTHSHARE: v11 also `hshare.state` and the week's `hshare.<day>` records.
    @Query private var settings: [AppSetting]
    /// v10: the goal year with its segments, results and entries (`goal.`), the reading list (`list.`),
    /// the mappings (`link.rule.`) and the stored category week scores (`score.`) – prefix queries.
    @Query private var goalRecords: [AppSetting]
    @Query private var listRecords: [AppSetting]
    @Query private var linkRecords: [AppSetting]
    @Query private var scoreRecords: [AppSetting]

    init(week: WeekKey, today: DayKey, goalYear: Bool = true, @ViewBuilder content: @escaping (WeekContext) -> Content) {
        self.week = week
        self.today = today
        self.goalYear = goalYear
        self.content = content
        let key = week.string
        let dayKeys = week.days.map(\.string)
        _plans = Query(filter: #Predicate<WeekPlan> { $0.weekKey == key })
        _goals = Query(filter: #Predicate<AnnualGoal> { $0.deletedAt == nil })
        _categories = Query(filter: #Predicate<TrackCategory> { $0.deletedAt == nil })
        _items = Query(filter: #Predicate<PlanItem> { $0.weekKey == key && $0.deletedAt == nil })
        _measures = Query(filter: #Predicate<MeasureDefinition> { $0.weekKey == key && $0.deletedAt == nil })
        _marks = Query(filter: #Predicate<ItemMark> { $0.weekKey == key })
        _days = Query(filter: #Predicate<PlanDay> { dayKeys.contains($0.dayKey) })
        _entries = Query(filter: #Predicate<MeasureEntry> { dayKeys.contains($0.dayKey) && $0.deletedAt == nil })
        _health = Query(filter: #Predicate<HealthValue> { dayKeys.contains($0.dayKey) })
        _work = Query(filter: #Predicate<WorkBlock> { dayKeys.contains($0.dayKey) && $0.deletedAt == nil })
        _notes = Query(filter: #Predicate<DayNote> { dayKeys.contains($0.dayKey) && $0.deletedAt == nil })
        _overrides = Query(filter: #Predicate<ScoreOverride> { dayKeys.contains($0.dayKey) && $0.deletedAt == nil })
        _reflections = Query(filter: #Predicate<Reflection> { $0.scope == key || dayKeys.contains($0.scope) })
        _changes = Query(filter: #Predicate<PlanChange> { $0.weekKey == key })
        // HEALTHSHARE: the sharing's state and the week's shared days (counted only where the gate allows, `HealthShareWeek`).
        // v13: the capture switches (`capture.work`, `capture.spending`). Kv12 wave 2: the tracking profile (`profile.main`) –
        // live, so a profile changed on another device shows here by itself.
        let keys = [ArchiveWeek.settingKey(week), ExchangeInbox.sourcesKey, HealthShare.stateKey] + HealthShare.keys(week: week)
            + CaptureSetting.keys + [ThaliaProfile.mainKey] + FeedbackScore.settingKeys(week: week)
        _settings = Query(filter: #Predicate<AppSetting> { keys.contains($0.key) })
        let goalPrefix = "goal."
        let listPrefix = "list."
        let linkPrefix = LinkRule.prefix
        let scorePrefix = GoalTrack.settingPrefix
        if goalYear {
            _goalRecords = Query(filter: #Predicate<AppSetting> { $0.key.starts(with: goalPrefix) })
            _scoreRecords = Query(filter: #Predicate<AppSetting> { $0.key.starts(with: scorePrefix) })
        } else {
            // The goal year's period only (an IN query); `allSettings` leaves the second copy out.
            let periodKeys: [String] = TrackerStore.goalPeriodKeys
            _goalRecords = Query(filter: #Predicate<AppSetting> { periodKeys.contains($0.key) })
            _scoreRecords = Query(filter: #Predicate<AppSetting> { periodKeys.contains($0.key) })
        }
        _listRecords = Query(filter: #Predicate<AppSetting> { $0.key.starts(with: listPrefix) })
        _linkRecords = Query(filter: #Predicate<AppSetting> { $0.key.starts(with: linkPrefix) })
    }

    /// The sources seen – their day files of the week are read by the inner reader.
    private var sourceIDs: [String] {
        // Every copy of `x.sources` counts (two devices may each have written one before they synced).
        ExchangeSourceList.merged(settings.filter { $0.key == ExchangeInbox.sourcesKey }.map(\.value)).ids
    }

    var body: some View {
        // v13: also the 30 days up to today, whatever week is shown – the capture decisions (`workFromApps` …) look at
        // today, not at the shown week (`CaptureDecision.inboxDays`).
        // v18: the model context read here, in this view's body, and handed to the inner reader's content.
        let reading: ModelContext = modelContext
        WeekInboxReader(keys: ExchangeInbox.keys(sources: sourceIDs,
                                                 days: CaptureDecision.inboxDays(week: week, today: today, always: true))) { inbox in
            content(weekContext(inbox, in: reading))
        }
    }

    /// v18 (perf): the week from the shared cache – every reader of the same week, day and goal year gets the same
    /// instance while nothing changed (so `WeekContext ==` lets the children skip), built anew after a save, an import, a
    /// new day or whenever a query looks different (`signature`); with unsaved changes always built fresh.
    private func weekContext(_ inbox: [AppSetting], in reading: ModelContext) -> WeekContext {
        WeekContextCache.shared.context(in: reading, week: week, today: today, goalYear: goalYear,
                                        signature: { signature(inbox) }, build: { build(inbox) })
    }

    /// The week, built from the queries (as before v18).
    private func build(_ inbox: [AppSetting]) -> WeekContext {
        WeekContext(
            week: week, today: today, plans: plans, goals: goals, categories: categories, items: items, measures: measures,
            marks: marks, days: days, entries: entries, health: health, work: work, notes: notes, overrides: overrides,
            reflections: reflections, changes: changes, settings: allSettings(inbox)
        )
    }

    /// v18 (perf): what the queries hold right now – per query the count and the sum of the change dates (Health values:
    /// the times recorded and the values), the inbox, and the Health sharing gate, which `WeekContext` reads too. Any
    /// insert, delete or edit changes it, so a kept week is never handed out for other data.
    private func signature(_ inbox: [AppSetting]) -> String {
        var parts: [String] = []
        parts.append(WeekContextCache.fingerprint(plans, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(goals, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(categories, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(items, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(measures, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(marks, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(days, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(entries, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(health, \.recordedAt))
        var healthValues: UInt64 = 0
        for value in health { healthValues = healthValues &+ value.value.bitPattern }
        parts.append(String(healthValues))
        parts.append(WeekContextCache.fingerprint(work, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(notes, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(overrides, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(reflections, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(changes, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(settings, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(goalRecords, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(listRecords, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(linkRecords, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(scoreRecords, \.modifiedAt))
        parts.append(WeekContextCache.fingerprint(inbox, \.modifiedAt))
        parts.append(HealthShareGate.state.rawValue)
        // The install id `HealthShareWeek` compares with the writer's (created once, early – listed so it can't go stale).
        parts.append(HealthShareGate.thisDevice ?? "")
        return parts.joined(separator: "|")
    }

    /// Every setting the week reads, in one list (`WeekContext` picks them by key).
    private func allSettings(_ inbox: [AppSetting]) -> [AppSetting] {
        var result: [AppSetting] = settings
        result.append(contentsOf: goalRecords)
        result.append(contentsOf: listRecords)
        result.append(contentsOf: linkRecords)
        if goalYear { result.append(contentsOf: scoreRecords) }
        result.append(contentsOf: inbox)
        return result
    }
}

/// v10: the week's day files in the synced inbox (`x.<source>.<day>`, an IN query over the known
/// sources × the week's days; v13 also the 30 days up to today), read live – a file another device stored shows up by
/// itself.
struct WeekInboxReader<Content: View>: View {
    let content: ([AppSetting]) -> Content
    @Query private var inbox: [AppSetting]

    init(keys: [String], @ViewBuilder content: @escaping ([AppSetting]) -> Content) {
        self.content = content
        _inbox = Query(filter: #Predicate<AppSetting> { keys.contains($0.key) })
    }

    var body: some View {
        content(inbox)
    }
}
