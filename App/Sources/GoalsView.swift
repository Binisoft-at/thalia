import SwiftUI
import SwiftData
import Charts
import BinisoftKit
import ThaliaCore

/// "Ziele": the annual goals – the permanent foundation. Each counts equally in the week, however
/// many categories it has. A behaviour score is not an outcome: it doesn't prove the yearly outcome itself.
struct GoalsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WeekReader(week: app.today.week, today: app.today) { context in
            GoalsContent(context: context)
        }
        .navigationTitle("Ziele")
        // v18 (WP08): the toolbar is `GoalsContent`'s – on iPhone and iPad its one ⋯ holds the year's entries too.
        // v18: the paper canvas when it is turned on; otherwise the grouped background as before.
        .thaliaCanvas()
        .background(Color.surfaceBackground)
    }
}

struct GoalsContent: View {
    let context: WeekContext
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    /// v18 (WP08): compact width (iPhone) shows the goals as two columns of tiles.
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// v18 (WP08): a tile zooms into its goal page.
    @Namespace private var goalZoom
    #endif
    /// Observed so the cards refresh when a week is closed or scored again (R11).
    @Query(filter: #Predicate<WeekPlan> { $0.deletedAt == nil }, sort: \WeekPlan.weekKey) private var plans: [WeekPlan]

    /// v11 P7.10: the week's goal year (read once by the reader), not a store fetch per use.
    private var period: GoalPeriod { context.goalPeriod }

    /// v10: the year card's menu and the capture sheets opened from here.
    @State private var sheet: GoalsSheet?
    /// v10: "Leseliste" and "Jahresziele bearbeiten" from the year card's menu (and the CI screens).
    @State private var showsReadingList = false
    @State private var showsGoalSettings = false
    @State private var launchGoal: String?
    /// v10 (§1.2.4): the measures of the latest week with definitions, when this week has none.
    @State private var fallbackMeasures: [MeasureRecord] = []
    /// v12 (§1.4.5): the period rules (`plan.rule.`), live; their status is computed in a task.
    @Query private var ruleRecords: [AppSetting]
    @State private var ruleLines: [PeriodRuleLine] = []
    /// v8: past weeks that were all sick or holiday days. v18 (WP08): computed in a task (`excusedKey`), no longer in
    /// every body.
    @State private var excusedWeeks: Set<WeekKey> = []

    init(context: WeekContext) {
        self.context = context
        let prefix = SettingKeys.periodRule
        _ruleRecords = Query(filter: #Predicate<AppSetting> { $0.key.starts(with: prefix) })
    }

    var body: some View {
        let excused: Set<WeekKey> = excusedWeeks
        let scores: [String: [WeekScorePoint]] = goalScores
        let rules: [PeriodRule] = PeriodRuleBoard.rules(ruleRecords, week: context.week)
        ResultSeriesReader(results: context.activeResults, context: context) { table in
            page(table, excused: excused, scores: scores)
        }
        .task(id: PeriodRuleBoard.key(rules, context: context, tick: app.syncTick)) { loadRuleLines(rules) }
        .task(id: excusedKey) { loadExcusedWeeks() }
        .goalsTitleLine(GoalsContent.subtitle(context), shown: showsSecondTitleLine)
        .toolbar { goalsToolbar }
        .navigationDestination(isPresented: $showsReadingList) { ReadingListView() }
        .navigationDestination(isPresented: $showsGoalSettings) { GoalYearSettingsView() }
        .navigationDestination(item: $launchGoal) { key in GoalDetailView(goalKey: key) }
        .sheet(item: $sheet) { sheet in
            GoalsSheetContent(sheet: sheet)
                .thaliaLocalSheet(app)
        }
        .task(id: context.measures.isEmpty) { loadFallbackMeasures() }
        // v11 P7.12: the CI screens open a moment after the page is there (an immediate push was lost on the Mac).
        .task { await openLaunchScreenSoon() }
        // v18 (WP20): a link to a goal (thalia://goal/3) – at once while Ziele shows, a moment after it appeared otherwise.
        .onChange(of: app.pendingGoalKey) { _, _ in openPendingGoal() }
        .task { await openPendingGoalSoon() }
    }

    /// v18 (WP20): the page appeared with a goal link waiting – pushed a moment later (an immediate push was lost on the
    /// Mac, P7.12).
    private func openPendingGoalSoon() async {
        guard app.pendingGoalKey != nil else { return }
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled else { return }
        openPendingGoal()
    }

    /// v18 (WP20): opens the goal page a link asked for (`AppModel.pendingGoalKey`) with the same navigation as the CI
    /// screens; a key without a goal this year only shows Ziele. The request is used up either way.
    private func openPendingGoal() {
        guard let key = app.pendingGoalKey else { return }
        app.pendingGoalKey = nil
        guard context.goals.contains(where: { $0.key == key }) else { return }
        launchGoal = key
    }

    /// v12 (K1): the title's second line – "Woche 5 von 53", with several segments "Woche 5 von 53 · Abschnitt 2".
    static func subtitle(_ context: WeekContext) -> String {
        let period: GoalPeriod = context.goalPeriod
        let week: String = "Woche \(max(1, period.weekNumber(of: context.week))) von \(period.totalWeeks)"
        guard context.segments.hasSeveral, let segment = context.currentSegment else { return week }
        return "\(week) · \(segment.title)"
    }

    /// v18 (WP08): the iPhone drops the second title line – the year card's head already says "Woche 29 von 53".
    /// iPad (wide) and the Mac keep it.
    private var showsSecondTitleLine: Bool {
        #if os(iOS)
        return sizeClass != .compact
        #else
        return true
        #endif
    }

    /// v18 (WP08, "Ein ⋯ pro Bildschirm, immer ganz außen"): on iPhone and iPad one ⋯ – the year's entries, then the
    /// data menu (`MoreMenuDataItems`). In the practice the year's entries stay (they work on the practice week, as
    /// the year card's menu did); the data entries are left out there, like in `MainToolbar` and Heute's ⋯. The Mac
    /// keeps `MainToolbar` and the year card's own menu.
    @ToolbarContentBuilder
    private var goalsToolbar: some ToolbarContent {
        #if os(iOS)
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                yearMenuItems
                if !app.isSandbox {
                    Divider()
                    MoreMenuDataItems()
                }
            } label: {
                Label("Mehr", systemImage: "ellipsis")
            }
        }
        #else
        MainToolbar()
        #endif
    }

    /// v11 P7.10: the closed weeks' goal scores, once per body from the observed plans (newest copy per week, up to
    /// last week) – by goal, oldest first, the same rule as `TrackerStore.goalScoreHistory`.
    private var goalScores: [String: [WeekScorePoint]] {
        GoalsContent.goalScores(plans, through: context.week.adding(weeks: -1))
    }

    static func goalScores(_ plans: [WeekPlan], through last: WeekKey) -> [String: [WeekScorePoint]] {
        var result: [String: [WeekScorePoint]] = [:]
        for plan in plans.filter({ $0.deletedAt == nil }).latest(by: \.weekKey, modified: \.modifiedAt).values {
            guard let week = plan.week, week <= last else { continue }
            for (goalKey, score) in plan.finalGoalScoreMap {
                result[goalKey, default: []].append(WeekScorePoint(week: week, score: score))
            }
        }
        for key in result.keys {
            result[key]?.sort { $0.week < $1.week }
        }
        return result
    }

    /// The page: the year card, "Gerade dabei", the goal cards, earlier segments, the weighting (v10: a
    /// function of its own, so the reader's closure stays small for the type checker).
    private func page(_ table: ResultProgressTable, excused: Set<WeekKey>, scores: [String: [WeekScorePoint]]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                yearCard
                if context.goals.isEmpty {
                    goalsEmptyState
                } else {
                    if !context.listItems.isEmpty {
                        // v10 (§1.3.4): the books being read – a tap enters the progress.
                        CurrentlyReadingCard(context: context)
                    }
                    goalGrid(table, excused: excused, scores: scores)
                    if !context.segments.earlier(today: context.today).isEmpty {
                        // v10 (§1.4.3): earlier segments apart, below the current one.
                        EarlierSegmentsCard(context: context)
                    }
                    weightingCard
                }
            }
            .padding()
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
    }

    /// v18 (WP08): Thalia's own empty state, German throughout (the kit's said "Import my data"). Kv12 wave 2: „Thalia
    /// einrichten“ (the onboarding) first, then the import; the fixed structure only for the legacy profile. The tour's
    /// practice page (always with goals) keeps the old one.
    @ViewBuilder
    private var goalsEmptyState: some View {
        if app.isSandbox {
            ThaliaEmptyState(symbol: "target", title: "Noch keine Jahresziele",
                             message: "Richte deine Struktur ein oder importiere einen Wochenplan.",
                             primaryTitle: "Meine Struktur einrichten",
                             primary: { _ = app.store.seedStructure() },
                             secondaryTitle: "Wochenplan importieren",
                             secondary: { app.sheet = .importPlan(prompt: true) })
        } else {
            ThaliaEmptyState(symbol: "target", title: "Noch keine Jahresziele",
                             message: "Richte deine Struktur ein oder importiere einen Wochenplan.",
                             primaryTitle: OnboardingText.entryTitle,
                             primary: { app.openOnboarding() },
                             secondaryTitle: "Wochenplan importieren",
                             secondary: { app.sheet = .importPlan(prompt: true) },
                             tertiaryTitle: structureTitle,
                             tertiary: { _ = app.store.seedStructure() })
        }
    }

    /// Kv12 wave 2: „Meine Struktur einrichten“ only for the legacy profile (no profile record, or one saved in Einstellungen).
    private var structureTitle: String? {
        app.store.trackingRules.isLegacy ? "Meine Struktur einrichten" : nil
    }

    /// The goals – read only, each opens its goal page. v18 (WP08): on the iPhone two columns of tiles that zoom into
    /// their goal; iPad (wide) and the Mac keep the cards.
    @ViewBuilder
    private func goalGrid(_ table: ResultProgressTable, excused: Set<WeekKey>, scores: [String: [WeekScorePoint]]) -> some View {
        #if os(iOS)
        if sizeClass == .compact {
            tileGrid(excused: excused, scores: scores)
        } else {
            cardGrid(table, excused: excused, scores: scores)
        }
        #else
        cardGrid(table, excused: excused, scores: scores)
        #endif
    }

    /// The goal cards (iPad wide, Mac).
    private func cardGrid(_ table: ResultProgressTable, excused: Set<WeekKey>, scores: [String: [WeekScorePoint]]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
            ForEach(context.goals) { goal in
                cardLink(goal, table: table, excused: excused, scores: scores)
            }
        }
    }

    private func cardLink(_ goal: AnnualGoal, table: ResultProgressTable, excused: Set<WeekKey>,
                          scores: [String: [WeekScorePoint]]) -> some View {
        let closed: [WeekScorePoint] = scores[goal.key] ?? []
        return NavigationLink {
            GoalDetailView(goalKey: goal.key)
        } label: {
            GoalCard(goal: goal, context: context, history: history(for: goal.key, excused: excused, closed: closed),
                     recentAverage: recentAverage(for: goal.key, closed: closed), resultLine: table.cardLine(goal),
                     measureTitles: measureTitles(goal), ruleLines: goalRuleLines(goal))
        }
        // v16: a big card gives only a little under the finger. v18 (WP08): on the Mac it answers the pointer.
        .buttonStyle(.thaliaPress(scale: PressScale.wide, corner: Radius.card))
        #if os(iOS)
        // The long-press preview keeps the card's round corners (as the week's hero does).
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        #endif
        .contextMenu { goalMenu(goal) }
        .goalsScrollSettle(reduceMotion)
    }

    #if os(iOS)
    /// v18 (WP08): the iPhone's two columns of goal tiles (the cards were about 370 pt each).
    private func tileGrid(excused: Set<WeekKey>, scores: [String: [WeekScorePoint]]) -> some View {
        let columns: [GridItem] = [GridItem(.flexible(), spacing: 12, alignment: .top),
                                   GridItem(.flexible(), spacing: 12, alignment: .top)]
        return LazyVGrid(columns: columns, spacing: 12) {
            ForEach(context.goals) { goal in
                tileLink(goal, excused: excused, scores: scores)
            }
        }
    }

    /// A tile opens the same goal page as a card, zooming out of the tile.
    private func tileLink(_ goal: AnnualGoal, excused: Set<WeekKey>, scores: [String: [WeekScorePoint]]) -> some View {
        let closed: [WeekScorePoint] = scores[goal.key] ?? []
        return NavigationLink {
            GoalDetailView(goalKey: goal.key)
                .navigationTransition(.zoom(sourceID: goal.key, in: goalZoom))
        } label: {
            GoalGridTile(goal: goal, context: context, history: history(for: goal.key, excused: excused, closed: closed),
                         recentAverage: recentAverage(for: goal.key, closed: closed))
                .matchedTransitionSource(id: goal.key, in: goalZoom)
        }
        .buttonStyle(.thaliaPress(scale: PressScale.regular, corner: Radius.card))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .contextMenu { goalMenu(goal) }
        .goalsScrollSettle(reduceMotion)
    }
    #endif

    /// v18 (WP08): a long press (on the Mac a right click) on a goal – enter something for it: its first result that
    /// takes entries, else the sheet lets you choose.
    @ViewBuilder
    private func goalMenu(_ goal: AnnualGoal) -> some View {
        Button("Jahresziel eintragen…", systemImage: "plus") {
            let result: GoalResult? = context.results(of: goal).first { ResultTexts.takesEntries($0) }
            app.sheet = .goalEntry(app.captureDay, resultID: result?.id)
        }
        // Kv11: a quick note on every goal – a day note "Titel: …".
        Button("Notiz…", systemImage: "note.text") { app.sheet = .quickNote(.topic(title: goal.title, day: app.captureDay)) }
    }

    /// v12 (§1.4.5): the period rules of the goal's categories.
    private func goalRuleLines(_ goal: AnnualGoal) -> [PeriodRuleLine] {
        guard !ruleLines.isEmpty else { return [] }
        return PeriodRuleBoard.lines(ruleLines, categories: context.categories(of: goal).map(\.key))
    }

    /// v12 (§1.4.5): status and period score of the rules touching this week, from the stored category week scores.
    private func loadRuleLines(_ rules: [PeriodRule]) {
        ruleLines = app.store.periodRuleLines(rules, today: context.today, categoryWeeks: context.storedCategoryWeeks)
    }

    /// v10 (§1.2.4): "Gewicht · Protein · Schritte" – the goal's measures (this week's, else the latest week's).
    private func measureTitles(_ goal: AnnualGoal) -> [String] {
        if !context.measures.isEmpty { return context.goalMeasures(goal).map(\.title) }
        return GoalResult.measures(of: goal.key, categories: context.data.categories, measures: fallbackMeasures,
                                   results: context.activeResults).map(\.title)
    }

    private func loadFallbackMeasures() {
        guard context.measures.isEmpty else {
            fallbackMeasures = []
            return
        }
        fallbackMeasures = app.store.latestMeasureRecords(through: context.week)
    }

    /// CI screenshots (`-DemoScreen goal-detail` / `reading`): the goal page of the books result, the reading list.
    /// v11 P7.12: 1,5 s after the page appeared (pushed at once, the Mac lost it and showed the Ziele page); the screen
    /// counts as handled only once its page appeared (`GoalsLaunch.handled` in GoalDetailView / ReadingListView).
    private func openLaunchScreenSoon() async {
        guard app.launch.isDemo, !app.isSandbox, !GoalsLaunch.handled,
              app.launch.screen == "goal-detail" || app.launch.screen == "reading" else { return }
        try? await Task.sleep(for: .seconds(1.5))
        guard !Task.isCancelled else { return }
        openLaunchScreen()
    }

    private func openLaunchScreen() {
        guard app.launch.isDemo, !app.isSandbox, !GoalsLaunch.handled else { return }
        switch app.launch.screen {
        case "goal-detail":
            let books: GoalResult? = context.results.first { ResultSourceType($0.resultSource) == .list }
            launchGoal = books?.goalKey ?? context.results.first?.goalKey ?? context.goals.first?.key
        case "reading":
            showsReadingList = true
        default:
            break
        }
    }

    /// v8: past weeks (last half year – the cards show 12 points) that were all sick or holiday days
    /// (no score on purpose).
    /// v11 P7.10: the candidates come from the observed plans (the rule of `TrackerStore.excusedWeeks`), so the body
    /// no longer fetches all weeks; only an unscored week in the window is read to see whether it was excused.
    /// v18 (WP08): in a task – again when the week, the day, the plans, a closed score or another device's data change
    /// (`excusedKey`), and each time the page appears.
    private func loadExcusedWeeks() {
        guard !plans.isEmpty else {
            excusedWeeks = []
            return
        }
        let store: TrackerStore = app.store
        let today: DayKey = app.today
        excusedWeeks = GoalsContent.excusedWeeks(plans, from: context.week.adding(weeks: -26), through: context.week.adding(weeks: -1)) { week in
            store.weekContext(for: week, today: today, goalYear: false).score.isExcused
        }
    }

    /// What the excused weeks depend on: the week, today, the plans and how many of them have a score, iCloud imports.
    private var excusedKey: String {
        let scored: Int = plans.filter { $0.historyScore != nil }.count
        return "\(context.week.string)|\(app.today.string)|\(plans.count)|\(scored)|\(app.syncTick)"
    }

    /// The weeks from `first` through `last` whose newest plan has no score and that `isExcused` says were all sick or
    /// holiday days – `TrackerStore.excusedWeeks` on plans already read.
    static func excusedWeeks(_ plans: [WeekPlan], from first: WeekKey, through last: WeekKey,
                             isExcused: (WeekKey) -> Bool) -> Set<WeekKey> {
        var result: Set<WeekKey> = []
        for plan in plans.filter({ $0.deletedAt == nil }).latest(by: \.weekKey, modified: \.modifiedAt).values {
            guard let week = plan.week, week >= first, week <= last, plan.historyScore == nil else { continue }
            if isExcused(week) { result.insert(week) }
        }
        return result
    }

    /// Closed weeks' scores for one goal, oldest first, plus this week live – one point per week (R11).
    /// v8: a week of only sick or holiday days is a point marked "entschuldigt", not a gap.
    /// v11 P7.10: `closed` comes from the plans read once per body (`goalScores`), not a fetch of all weeks per card.
    /// v11 P7.3: this week's point is live (`isLive`) – the line draws it paler.
    private func history(for goalKey: String, excused: Set<WeekKey>, closed: [WeekScorePoint]) -> [ScorePoint] {
        guard !plans.isEmpty else { return [] }
        var points: [ScorePoint] = closed.map { ScorePoint(week: $0.week, score: $0.score) }
        let scored: Set<WeekKey> = Set(points.map(\.week))
        for week in excused where !scored.contains(week) {
            points.append(ScorePoint(week: week, score: 10, isExcused: true))
        }
        if let live = context.score.goalWeek[goalKey]?.score {
            points.append(ScorePoint(week: context.week, score: live, isLive: true))
        } else if context.score.isExcused {
            points.append(ScorePoint(week: context.week, score: 10, isExcused: true))
        }
        // v10 (§1.4.3): weeks of an earlier segment stay visible, greyed like "vor KW42".
        if context.segments.hasSeveral, let start = context.currentSegment?.startWeek {
            for index in points.indices where points[index].week < start { points[index].isEarlierSegment = true }
        }
        return Array(points.sorted { $0.week < $1.week }.suffix(12))
    }

    /// R93: "Ø 4 Wo." – the mean of the goal's last four closed weeks, while this week has no score yet.
    /// v10 (§1.4.3): the cards count in the current segment – its weeks only, when there are several.
    /// v11 P7.10: `closed` as in `history(for:excused:closed:)`.
    private func recentAverage(for goalKey: String, closed all: [WeekScorePoint]) -> Double? {
        guard !plans.isEmpty, context.score.goalWeek[goalKey]?.score == nil else { return nil }
        var closed: [WeekScorePoint] = all
        if context.segments.hasSeveral, let start = context.currentSegment?.startWeek {
            closed = closed.filter { $0.week >= start }
        }
        let lastFour: [Double] = closed.suffix(4).map(\.score)
        guard !lastFour.isEmpty else { return nil }
        return lastFour.reduce(0, +) / Double(lastFour.count)
    }

    /// v13 (Z1): the year card – "Woche 27 von 53" as the screen's display title, the date range in one line, the year
    /// as a capsule bar with a gap where each later segment begins, and "Zielüberprüfung vorbereiten" as the only
    /// primary action; the motto closes the card calmly.
    private var yearCard: some View {
        let weekNumber: Int = period.weekNumber(of: context.week)
        let weeksToReview: Int = period.weekNumber(of: period.reviewWeek) - weekNumber
        return VStack(alignment: .leading, spacing: Space.m) {
            yearHead(weekNumber)
            yearProgress
            if !context.goals.isEmpty {
                // v18 (WP08): every goal's week at a glance, right under the year bar (was at the foot of the page).
                GoalBars(scores: context.goals.map { context.score.goalWeek[$0.key]?.score }, height: 36,
                         keys: context.goals.map(\.key))
            }
            reviewLine(weeksToReview)
            if (0...3).contains(weeksToReview) {
                // R95: from three weeks before the review week until its end.
                Button {
                    app.sheet = .goalReview
                } label: {
                    Label("Zielüberprüfung vorbereiten", systemImage: "checklist")
                }
                .thaliaPrimaryAction()
            }
            if !period.motto.isEmpty {
                Text(period.motto)
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Space.xxs)
            }
        }
        .thaliaCard()
    }

    /// "Woche 27 von 53" over "1. Juni 2026 – 31. Mai 2027" (one line, never broken), "•••" top right on the Mac
    /// (v18: iPhone and iPad have these entries in the title bar's ⋯).
    private func yearHead(_ weekNumber: Int) -> some View {
        HStack(alignment: .top, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Woche \(max(1, weekNumber)) von \(period.totalWeeks)")
                    .font(.displayTitle)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(verbatim: periodText)
                    .font(.rowMeta)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: Space.s)
            #if os(macOS)
            yearMenu
            #endif
        }
    }

    /// v10 (§1.4.3): "Abschnitt 2 · seit KW50 · Woche 3" – the current segment, no head of its own – over the year bar.
    private var yearProgress: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if context.segments.hasSeveral {
                Label(context.segmentHeadline, systemImage: "flag.2.crossed")
                    .font(.rowDetail.weight(.semibold))
                    .foregroundStyle(Brand.accent)
            }
            GoalsCapsuleBar(progress: period.progress(on: context.today), height: 8,
                            marks: GoalsContent.segmentMarks(context.segments, period: period), spokenLabel: "Zieljahr")
        }
    }

    /// The review week ahead ("in 3 Wochen" with its promise underneath) or "Diese Woche: …".
    @ViewBuilder
    private func reviewLine(_ weeksToReview: Int) -> some View {
        if weeksToReview > 0 {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Image(systemName: "flag")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(GoalsContent.reviewText(period, weeks: weeksToReview))
                    Text("Bis dahin werden Ziele nicht automatisch schwerer.")
                        .font(.rowMeta)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.rowDetail)
            .accessibilityElement(children: .combine)
        } else if weeksToReview == 0 {
            Label("Diese Woche: Zielüberprüfung zur Halbzeit.", systemImage: "flag.fill")
                .font(.rowDetail.weight(.semibold))
                .foregroundStyle(Brand.accent)
        }
    }

    /// "Zielüberprüfung KW49 (30. Nov. – 6. Dez.) – in 3 Wochen".
    static func reviewText(_ period: GoalPeriod, weeks: Int) -> String {
        let unit: String = weeks == 1 ? "Woche" : "Wochen"
        return "Zielüberprüfung \(period.reviewWeek.label) (\(period.reviewWeek.rangeLabel)) – in \(weeks) \(unit)"
    }

    /// v13 (Z1): where each later segment begins on the year bar – by day, like the bar itself; none with one segment.
    static func segmentMarks(_ segments: Segments, period: GoalPeriod) -> [Double] {
        guard segments.hasSeveral else { return [] }
        let total: Double = Double(max(1, period.totalDays))
        return segments.spans.dropFirst().map { span -> Double in
            Double(span.startDay.ordinal - period.start.ordinal) / total
        }
    }

    /// "1. Juni 2026 – 31. Mai 2027".
    private var periodText: String {
        let start: String = "\(period.start.day). \(DayKey.monthShort(period.start.month)) \(period.start.year)"
        let end: String = "\(period.end.day). \(DayKey.monthShort(period.end.month)) \(period.end.year)"
        return start + " – " + end
    }

    /// v13: title, one calm sentence, the week's coverage as a line of its own, the explainer link. v18 (WP08): the
    /// bars moved up into the year card.
    private var weightingCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Label("Gleich gewichtet", systemImage: "scalemass")
                .font(.cardTitle)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Jedes Jahresziel zählt gleich viel – Fit Body mit zwei Kategorien genauso viel wie Schlaf mit einer.")
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Diese Woche: \(context.score.coverageText)")
                    .font(.rowMeta)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Button("Wie wird gerechnet?") { app.sheet = .explainer(.scoring) }
                .font(.rowDetail)
                .buttonStyle(.borderless)
                .tint(Brand.accent)
        }
        .thaliaCard()
    }

    /// v10: "Neuen Abschnitt beginnen…" (§1.4.2), the capture options for results and reading, the reading
    /// list and the goal settings. v18 (WP08): in the title bar's ⋯ on iPhone and iPad, in the year card's menu on
    /// the Mac.
    @ViewBuilder
    private var yearMenuItems: some View {
        Button("Jahresziel eintragen…", systemImage: "trophy") { sheet = .entry(app.captureDay) }
        Button("Lesen…", systemImage: "bookmark") { sheet = .reading(app.captureDay) }
        Divider()
        Button("Leseliste", systemImage: "books.vertical") { showsReadingList = true }
        Button("Jahresziele bearbeiten", systemImage: "pencil") { showsGoalSettings = true }
        if !app.isSandbox {
            // Kv12: a goals document (PDF, text, CSV) checked by Claude against the goals and the plan – its corrections go
            // through the import's preview.
            Button("Ziele prüfen lassen…", systemImage: "checklist") { app.sheet = .aiCheck }
        }
        Divider()
        Button("Neuen Abschnitt beginnen…", systemImage: "flag.2.crossed") { sheet = .segment }
    }

    #if os(macOS)
    /// The year card's menu (the Mac).
    private var yearMenu: some View {
        Menu {
            yearMenuItems
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .foregroundStyle(Brand.accent)
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Jahresziele – mehr")
    }
    #endif
}

private extension View {
    /// v18 (WP08): the screen's second title line (`screenSubtitle`) – or, where it is left out (iPhone), only the
    /// inline title as before.
    @ViewBuilder
    func goalsTitleLine(_ text: String, shown: Bool) -> some View {
        if shown {
            screenSubtitle(text)
        } else {
            inlineNavigationTitle()
        }
    }

    /// v17: cards and tiles settle in as they scroll in from an edge, following the finger (not with "Bewegung
    /// reduzieren").
    func goalsScrollSettle(_ reduceMotion: Bool) -> some View {
        scrollTransition { content, phase in
            content
                .opacity(reduceMotion ? 1 : 1 - 0.25 * abs(phase.value))
                .scaleEffect(reduceMotion ? 1 : 1 - 0.03 * abs(phase.value))
        }
    }
}

/// v10: the sheets the Ziele page opens itself.
enum GoalsSheet: Identifiable {
    case segment
    case entry(DayKey)
    case reading(DayKey)

    var id: String {
        switch self {
        case .segment: "segment"
        case .entry(let day): "entry-" + day.string
        case .reading(let day): "reading-" + day.string
        }
    }
}

struct GoalsSheetContent: View {
    let sheet: GoalsSheet

    var body: some View {
        switch sheet {
        case .segment:
            SegmentWizard()
        case .entry(let day):
            GoalEntrySheet(day: day)
        case .reading(let day):
            ReadingProgressSheet(day: day)
        }
    }
}

/// The CI screens of the Ziele page open once per launch.
@MainActor
enum GoalsLaunch {
    static var handled = false
}

/// One annual goal: this week's score, its categories, the last weeks – in the goal's colour (R68).
struct GoalCard: View {
    let goal: AnnualGoal
    let context: WeekContext
    let history: [ScorePoint]
    /// R93: mean of the last four closed weeks, shown while this week is "–".
    var recentAverage: Double? = nil
    /// v10 (§1.2): "Bücher 3/10 · Website ✓" – the goal's results in the current segment.
    var resultLine: String? = nil
    /// v10 (§1.2.4): the goal's measures – up to three chips, "+2".
    var measureTitles: [String] = []
    /// v12 (§1.4.5): the period rules of its categories touching this week – badge and period score.
    var ruleLines: [PeriodRuleLine] = []

    private var chips: (shown: [String], more: Int) { GoalResult.chips(measureTitles) }

    /// v10 (§1.2.3): "Wochen ab 8: 1.1 9/12 · 1.2 7/12" in the current segment.
    private var trackLine: String? { context.goalTrackLine(goal) }

    /// A week without a score yet shows how many categories are scored, with a thin arc (R68).
    private var pending: GoalWeek? {
        guard let week = context.score.goalWeek[goal.key], week.score == nil, week.categoriesTotal > 0 else { return nil }
        return week
    }

    /// v13 (Z2): the goal's ring on the left is the card's signature; title in `cardTitle`, the categories as rows
    /// with a mini bar in the goal colour, the last weeks as a line over a soft area.
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            head
            categoryRows
            notes
            if history.count > 1 {
                GoalScoreSparkline(points: history, tint: goal.color)
            }
        }
        .thaliaCard()
        .contentShape(.rect)
    }

    private var head: some View {
        HStack(alignment: .center, spacing: Space.m) {
            ring
            VStack(alignment: .leading, spacing: Space.xxs) {
                // v12 (A3, Z2): the goal's ink – readable in both modes, the ring keeps the full colour.
                Text("Ziel \(goal.key)")
                    .font(.eyebrow)
                    .foregroundStyle(GoalPalette.ink(goal: goal.key))
                Text(goal.title)
                    .font(.cardTitle)
                    .lineLimit(2)
                if !goal.details.isEmpty {
                    Text(goal.details)
                        .font(.rowMeta)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                weekState
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.rowMeta.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
    }

    /// This week's score in the goal colour; a thin arc while its categories are still being scored (R68).
    @ViewBuilder
    private var ring: some View {
        if let pending {
            CategoriesArc(scored: pending.categoriesScored, total: pending.categoriesTotal, tint: goal.color, size: 60)
        } else {
            ScoreRing(score: context.score.goalWeek[goal.key]?.score, size: 60, lineWidth: 7, tint: goal.color)
        }
    }

    /// "1 von 2 Kategorien bewertet" · "Diese Woche entschuldigt" · "Ø 4 Wo. 7,9".
    @ViewBuilder
    private var weekState: some View {
        if let pending {
            Text(CategoriesArc.text(scored: pending.categoriesScored, total: pending.categoriesTotal))
                .font(.rowMeta.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.top, Space.xxs)
        } else if context.isGoalExcused(goal) {
            // v8: everything planned fell on sick or holiday days.
            Text("Diese Woche \(WeekScore.excusedLabel) (krank/Urlaub)")
                .font(.rowMeta.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.top, Space.xxs)
        }
        // Kv13: the other person's feedback counts in this week („Rückmeldung 7,5/10 · zählt 50 %“).
        if let rating = context.score.goalWeek[goal.key]?.rating {
            Label(FeedbackScore.line(rating), systemImage: "text.bubble")
                .font(.rowMeta.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.top, Space.xxs)
        }
        if let recentAverage {
            Text("Ø 4 Wo. \(Format.score(recentAverage))")
                .font(.rowMeta.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(GoalPalette.ink(goal: goal.key))
        }
    }

    private var categoryRows: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(context.categories(of: goal)) { category in
                categoryRow(category)
            }
            ForEach(ruleLines) { line in
                PeriodRuleCardLine(line: line)
            }
        }
    }

    /// Key, name (two lines, so "✓ ab 8" doesn't cut it – v11 P6.6), a mini bar of score/10 and the value.
    private func categoryRow(_ category: TrackCategory) -> some View {
        let score: Double? = context.score.categoryWeek[category.key]
        return HStack(spacing: Space.s) {
            KeyBadge(key: category.key)
            Text(category.title)
                .font(.rowMeta)
                .lineLimit(2)
                .layoutPriority(1)
            if context.isGood(category) {
                // v10 (§1.2.3): this week's score is above 8 (live).
                GoodWeekBadge()
            }
            Spacer(minLength: Space.xs)
            GoalsCapsuleBar(progress: (score ?? 0) / 10, tint: goal.color, height: 5, spokenLabel: nil)
                .frame(width: 40)
            Text(Format.score(score, outOf: false))
                .font(.metricInline)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 34, alignment: .trailing)
        }
    }

    /// "Wochen ab 8: …", the results, the measures.
    @ViewBuilder
    private var notes: some View {
        if let trackLine {
            Text(trackLine)
                .font(.rowMeta)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        if let resultLine {
            Label(resultLine, systemImage: "trophy")
                .font(.rowMeta.weight(.medium))
                .lineLimit(2)
                .foregroundStyle(GoalPalette.ink(goal: goal.key))
        }
        if !chips.shown.isEmpty {
            MeasureChips(titles: chips.shown, more: chips.more)
        }
    }
}

/// v10 (§1.2.4): "Gewicht · Protein · Schritte" and "+2" – the measures in a goal, read only.
struct MeasureChips: View {
    let titles: [String]
    let more: Int

    var body: some View {
        WrapLayout(spacing: 4) {
            ForEach(titles, id: \.self) { title in
                chip(title)
            }
            if more > 0 {
                chip("+\(more)")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Messwerte: " + titles.joined(separator: ", "))
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.badgeLabel)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(.secondary)
            .background(Color.secondary.opacity(0.12), in: .capsule)
    }
}

/// R11: a goal's last weeks as a small line. v8: a week of only sick or holiday days is a pale
/// column ("entschuldigt") instead of a gap, as in the review. v11 P7.3: the step to this week's live point is dashed
/// and paler.
struct GoalScoreSparkline: View {
    let points: [ScorePoint]
    let tint: Color
    /// v18 (WP08): 58 pt on a card, 28 pt on the iPhone's goal tile.
    var height: CGFloat = 58
    /// v18 (WP08): the week numbers under the line – off on the small tile, where they would crowd the line.
    var showsWeekAxis = true

    private var scored: [ScorePoint] { points.filter { !$0.isExcused } }
    private var excused: [ScorePoint] { points.filter(\.isExcused) }
    /// The weeks in order – two series would otherwise put the pale columns at the end.
    private var labels: [String] { points.map(\.label) }

    /// v10: earlier segments' weeks grey, like "vor KW42". v11 P7.3: this week's live point paler, like "laufend" in
    /// the review – it isn't a closed week yet.
    private func dotTint(_ point: ScorePoint) -> Color {
        if point.isEarlierSegment { return Color.secondary }
        return point.isLive ? tint.opacity(0.45) : tint
    }

    /// v11 P7.3: the closed weeks' line, solid – this week's live point is reached by a dashed step instead.
    private var closedLine: [ScorePoint] { scored.filter { !$0.isLive } }

    /// v13 (Z2): the goal colour fading out towards the baseline.
    private var areaStyle: LinearGradient {
        LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom)
    }
    private var liveStep: [ScorePoint] { GoalScoreSparkline.liveStep(points) }

    /// The last closed week and this week's live point – the dashed, paler last segment; empty without both.
    static func liveStep(_ points: [ScorePoint]) -> [ScorePoint] {
        let scored: [ScorePoint] = points.filter { !$0.isExcused }
        guard let live = scored.last, live.isLive, let previous = scored.dropLast().last else { return [] }
        return [previous, live]
    }

    var body: some View {
        Chart {
            // v10 (§1.2.3): the line at 8 – weeks at or above it have filled points.
            RuleMark(y: .value("Wertung", GoalTrack.threshold))
                .foregroundStyle(Color.secondary.opacity(0.4))
                .lineStyle(StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
            ForEach(excused) { point in
                BarMark(x: .value("Woche", point.label), y: .value("Wertung", 10.0))
                    .cornerRadius(Radius.cell)
                    .foregroundStyle(Color.secondary.opacity(0.16))
            }
            // v13 (Z2): a soft area in the goal colour under the closed weeks' line.
            ForEach(closedLine) { point in
                AreaMark(x: .value("Woche", point.label), y: .value("Wertung", point.score))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(areaStyle)
            }
            ForEach(closedLine) { point in
                LineMark(x: .value("Woche", point.label), y: .value("Wertung", point.score), series: .value("Verlauf", "abgeschlossen"))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            ForEach(liveStep) { point in
                LineMark(x: .value("Woche", point.label), y: .value("Wertung", point.score), series: .value("Verlauf", "laufend"))
                    .foregroundStyle(tint.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [3, 3]))
            }
            ForEach(scored) { point in
                PointMark(x: .value("Woche", point.label), y: .value("Wertung", point.score))
                    .symbol {
                        SparkDot(filled: GoalTrack.isGood(point.score), tint: dotTint(point))
                    }
            }
        }
        .chartXScale(domain: labels)
        .chartYScale(domain: 0...10)
        .chartYAxis(.hidden)
        .chartXAxis {
            // v12 (Z3): week numbers in a text style – "45" instead of "KW45" at 8 pt, so up to 12 weeks fit a card.
            AxisMarks { value in
                AxisValueLabel {
                    if let label = value.as(String.self) { Text(GoalScoreSparkline.axisWeek(label)) }
                }
                .font(.hint)
            }
        }
        .chartXAxis(showsWeekAxis ? Visibility.automatic : Visibility.hidden)
        .frame(height: height)
        .accessibilityLabel(spokenText)
    }

    /// The axis label of a week: "KW45" → "45" (the chart's title says the axis is weeks; VoiceOver keeps "KW45").
    static func axisWeek(_ label: String) -> String {
        label.hasPrefix("KW") ? String(label.dropFirst(2)) : label
    }

    /// "KW45 7,2, KW46 entschuldigt, KW47 laufend 6,8".
    private var spokenText: String {
        GoalScoreSparkline.spokenText(points)
    }

    static func spokenText(_ points: [ScorePoint]) -> String {
        points.map { point in
            let value: String = point.isExcused ? WeekScore.excusedLabel : Format.score(point.score)
            let live: String = point.isLive && !point.isExcused ? " laufend" : ""
            return "\(point.label)\(live) \(value)"
        }.joined(separator: ", ")
    }
}

/// v10: a point of the goal's line – filled at or above 8, a ring below.
struct SparkDot: View {
    let filled: Bool
    let tint: Color

    var body: some View {
        ZStack {
            Circle()
                .fill(filled ? tint : Color.clear)
            Circle()
                .strokeBorder(tint, lineWidth: 1.2)
        }
        .frame(width: 5, height: 5)
    }
}

/// A goal in detail: intent, categories with this week's items, related measurements.
struct GoalDetailView: View {
    let goalKey: String
    @Environment(AppModel.self) private var app

    var body: some View {
        WeekReader(week: app.today.week, today: app.today) { context in
            if let goal = context.goals.first(where: { $0.key == goalKey }) {
                GoalDetailContent(goal: goal, context: context)
            } else {
                ContentUnavailableView("Ziel nicht gefunden", systemImage: "target")
            }
        }
        .onAppear {
            // v11 P7.12: the CI screen `goal-detail` is shown – the Ziele page doesn't push it again.
            if app.launch.isDemo { GoalsLaunch.handled = true }
            // v18 (WP30): Handoff carries this goal's page (thalia://goal/<n>) while it shows.
            app.shownGoalKey = goalKey
        }
        .onDisappear {
            if app.shownGoalKey == goalKey { app.shownGoalKey = nil }
        }
    }
}

struct GoalDetailContent: View {
    let goal: AnnualGoal
    let context: WeekContext
    @Environment(AppModel.self) private var app
    @State private var editing = false
    @State private var title = ""
    @State private var details = ""
    @State private var range: HistoryRange = .twelveWeeks
    /// v10: the result editor and "Eintrag mit Datum…".
    @State private var resultSheet: ResultSheet?
    /// v10 (§1.2.4): the latest week's measures when this week has none.
    @State private var fallbackMeasures: [MeasureRecord] = []
    /// v10 (§1.4.3): the goal in each earlier segment.
    @State private var earlier: [SegmentPageData.GoalHistoryLine] = []
    /// v12 (§1.4.5): the period rules (`plan.rule.`), live; status and period score computed in a task.
    @Query private var ruleRecords: [AppSetting]
    @State private var ruleLines: [PeriodRuleLine] = []
    /// Audit v12: the week's day cells grow with the text size (13 pt at the standard size).
    @ScaledMetric(relativeTo: .caption) private var dayCellWidth: CGFloat = 13

    init(goal: AnnualGoal, context: WeekContext) {
        self.goal = goal
        self.context = context
        let prefix = SettingKeys.periodRule
        _ruleRecords = Query(filter: #Predicate<AppSetting> { $0.key.starts(with: prefix) })
    }

    /// v10 (§1.2.4): this week's measures of the goal – those of its categories, then those feeding one of
    /// its results.
    private var goalMeasures: [MeasureDefinition] {
        let codes: [String] = context.goalMeasures(goal).map(\.code)
        return codes.compactMap { code in context.measures.first { $0.code == code } }
    }

    var body: some View {
        let categories: [TrackCategory] = context.categories(of: goal)
        let measures: [MeasureDefinition] = goalMeasures
        let rules: [PeriodRule] = PeriodRuleBoard.rules(ruleRecords, week: context.week, categories: categories.map(\.key))
        ResultSeriesReader(results: context.results(of: goal), context: context) { table in
            List {
                headerSection
                // v10 (§1.2.6): results with anlegen, abhaken, +1, Wert and their dated entries.
                GoalResultsSection(goal: goal, context: context, table: table) { sheet in resultSheet = sheet }
                periodRulesSection
                weeksAboveEightSection(categories)
                measuresSection(measures, table: table)
                historySection(measures)
                ForEach(categories) { category in
                    categorySection(category)
                }
                if !earlier.isEmpty {
                    earlierSection
                }
            }
            // v18: the paper canvas when it is turned on (nothing changes otherwise).
            .thaliaCanvas()
        }
        .task(id: context.measures.isEmpty) {
            fallbackMeasures = context.measures.isEmpty ? app.store.latestMeasureRecords(through: context.week) : []
        }
        .task(id: earlierKey) {
            earlier = SegmentPageData.goalHistory(goal.key, context: context, store: app.store)
        }
        .task(id: PeriodRuleBoard.key(rules, context: context, tick: app.syncTick)) {
            ruleLines = app.store.periodRuleLines(rules, today: context.today, categoryWeeks: context.storedCategoryWeeks)
        }
        .sheet(item: $resultSheet) { sheet in
            ResultSheetContent(sheet: sheet)
                .thaliaLocalSheet(app)
        }
        // v18 (WP08): "Ziel 5" in the bar – "5 Bücher" read like "five books" and was cut off; the hero carries the
        // name. Inline on iPhone and iPad (`inlineNavigationTitle`).
        .navigationTitle("Ziel \(goal.key)")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Bearbeiten") {
                    title = goal.title
                    details = goal.details
                    editing = true
                }
            }
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                Form {
                    TextField("Titel", text: $title)
                    TextField("Absicht und Ergebnisziel", text: $details, axis: .vertical)
                        .lineLimit(3...10)
                }
                .formStyle(.grouped)
                .navigationTitle("Jahresziel \(goal.key)")
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { editing = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Sichern") {
                            app.store.update(goal, title: title, details: details)
                            editing = false
                        }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .thaliaSheetFrame(width: 460, height: 320)
            .unsavedInput(title != goal.title || details != goal.details, in: app)
            .environment(app)
            .toastHost(app)
        }
    }

    // MARK: Sections

    /// v13 (Z3): the head as a hero – the goal's ring with this week's score, the title in `displayTitle`, the intent
    /// underneath in `rowDetail`.
    private var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(alignment: .center, spacing: Space.l) {
                    ScoreRing(score: context.score.goalWeek[goal.key]?.score, size: 84, lineWidth: 9, caption: context.week.label,
                              tint: goal.color)
                    heroTitle
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(goal.details.isEmpty ? "Keine Beschreibung" : goal.details)
                        .font(.rowDetail)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Die Wertung misst Verhalten, nicht das Jahresergebnis.")
                        .font(.hint)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, Space.xs)
            if context.segments.hasSeveral {
                Label(context.segmentHeadline, systemImage: "flag.2.crossed")
                    .font(.rowMeta.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// "Ziel 5" in the goal's ink over the title; "gut dabei" when every category is at 8 or more.
    private var heroTitle: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text("Ziel \(goal.key)")
                .font(.eyebrow)
                .foregroundStyle(GoalPalette.ink(goal: goal.key))
            Text(goal.title)
                .font(.displayTitle)
                .thaliaLineLimit(2)
                .minimumScaleFactor(0.8)
            if context.goalIsGood(goal) == true {
                Label("Diese Woche gut dabei – jede Kategorie ab 8", systemImage: "checkmark.seal")
                    .font(.rowMeta.weight(.semibold))
                    .foregroundStyle(Color("MarkDoneText"))
                    // CI run 60: wraps instead of ending in "jed…".
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Space.xxs)
            }
        }
    }

    /// This week's measures with "zählt für"; without any, the latest week's names.
    @ViewBuilder
    private func measuresSection(_ measures: [MeasureDefinition], table: ResultProgressTable) -> some View {
        if !measures.isEmpty {
            Section {
                ForEach(measures) { measure in
                    measureRow(measure, table: table)
                }
            } header: {
                SectionHeader("Messwerte diese Woche")
            }
        } else if !fallbackMeasures.isEmpty {
            Section {
                ForEach(fallbackMeasures, id: \.code) { record in
                    Text(record.title)
                }
            } header: {
                SectionHeader("Messwerte")
            } footer: {
                Text("Diese Woche hat noch keine Messwerte – die Liste stammt aus der letzten Woche mit Plan.")
                    .font(.hint)
            }
        }
    }

    private func historySection(_ measures: [MeasureDefinition]) -> some View {
        Section {
            Picker("Zeitraum", selection: $range) {
                ForEach(HistoryRange.choices(hasSegments: context.segments.hasSeveral)) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            GoalHistoryCharts(goal: goal, measures: measures, range: range, context: context)
        } header: {
            SectionHeader("Verlauf")
        }
    }

    /// "Punkte dieser Woche" of one category, Mo–So.
    private func categorySection(_ category: TrackCategory) -> some View {
        let items: [PlanItem] = context.items(in: category)
        return Section {
            if !items.isEmpty {
                weekdayHeader
            }
            ForEach(items) { item in
                HStack {
                    Text(item.title)
                        .font(.rowDetail)
                    Spacer()
                    HStack(spacing: 2) {
                        ForEach(context.week.days, id: \.self) { day in
                            markCell(item, day: day)
                        }
                    }
                }
                .contentShape(.rect)
                .onTapGesture { app.sheet = .item(item, context.today) }
                // v11 P5.6: VoiceOver says the row opens something.
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Öffnet den Punkt")
            }
        } header: {
            // v13: one head form – key, title, pill, the value in the number role.
            HStack(spacing: Space.s) {
                KeyBadge(key: category.key)
                Text(category.title)
                    .font(.sectionTitle)
                    // v18: a list head dims `.secondary` once more – the plain secondary label colour instead.
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(2)
                if context.isGood(category) {
                    GoodWeekBadge()
                }
                Spacer(minLength: Space.s)
                Text(Format.score(context.score.categoryWeek[category.key], outOf: false))
                    .font(.metricInline)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize()
            }
            .textCase(nil)
        }
    }

    // MARK: v12 – period rules (§1.4.5)

    /// "Zeitraum-Regeln": the rules of the goal's categories touching this week – badge, period score, status.
    @ViewBuilder
    private var periodRulesSection: some View {
        if !ruleLines.isEmpty {
            Section {
                ForEach(ruleLines) { line in
                    PeriodRuleDetailRow(line: line)
                }
            } header: {
                SectionHeader("Zeitraum-Regeln")
            } footer: {
                // v13 (D15): one line, the rest behind "Mehr".
                InfoNote("Eine ausgelöste Regel setzt nur die Zeitraum-Wertung der Kategorie auf 0.",
                         detail: "Tages- und Wochennoten bleiben. Bearbeiten: Einstellungen → Jahresziele → Planbasis.")
            }
        }
    }

    // MARK: v10 – weeks above 8, measures, earlier segments

    /// "Wochen ab 8" (§1.2.3): per category this week's badge and its tally in the current segment.
    private func weeksAboveEightSection(_ categories: [TrackCategory]) -> some View {
        Section {
            ForEach(categories) { category in
                HStack(spacing: Space.s) {
                    KeyBadge(key: category.key)
                    Text(category.title)
                        .font(.rowDetail)
                        .lineLimit(1)
                    if context.isGood(category) {
                        GoodWeekBadge()
                    }
                    Spacer(minLength: Space.xs)
                    Text(GoalDetailContent.tallyText(context.tally(category)))
                        .font(.metricInline)
                        .fixedSize()
                }
            }
        } header: {
            SectionHeader("Wochen ab 8")
        } footer: {
            weeksFooterNote(first: categories.first.flatMap { context.tally($0) })
        }
    }

    /// v13 (D15): the numbers of the first line in one line, where they come from behind "Mehr".
    private func weeksFooterNote(first tally: GoalTrack.Tally?) -> some View {
        let parts: (counted: String, scope: String) = GoalDetailContent.weeksFooterParts(tally, scope: weeksScope)
        return InfoNote(parts.counted + ".", detail: parts.scope)
    }

    /// "9/12" – weeks above 8 of the scored ones; "–" without any.
    static func tallyText(_ tally: GoalTrack.Tally?) -> String {
        guard let tally else { return "–" }
        return "\(tally.good)/\(tally.scored)"
    }

    /// "in Abschnitt 2" with several segments, else "im Zieljahr".
    private var weeksScope: String {
        guard context.segments.hasSeveral else { return "im Zieljahr" }
        let title: String = context.currentSegment?.title ?? "diesem Abschnitt"
        return "in \(title)"
    }

    /// v11 P7.8 (KR2-26): the numbers of the first line explained. v13: in two halves for an `InfoNote` – "1/5 = Wochen
    /// ab 8,00 von 5 gewerteten" and "Aus bis zu 12 abgeschlossenen Wochen in Abschnitt 2. Krank- und Urlaubswochen
    /// zählen nicht."
    static func weeksFooterParts(_ tally: GoalTrack.Tally?, scope: String) -> (counted: String, scope: String) {
        let counted: String
        if let tally {
            counted = "\(tally.good)/\(tally.scored) = Wochen ab 8,00 von \(tally.scored) gewerteten"
        } else {
            counted = "Je Kategorie: Wochen ab 8,00 von den gewerteten"
        }
        let source: String = "Aus bis zu \(GoalTrack.recentWeeks) abgeschlossenen Wochen \(scope). Krank- und Urlaubswochen zählen nicht."
        return (counted: counted, scope: source)
    }

    /// A measure with its week value and, below, the results it feeds ("zählt für Ziel 5 · Bücher 3/10").
    private func measureRow(_ measure: MeasureDefinition, table: ResultProgressTable) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            LabeledContent(measure.title) {
                Text(GoalDetailContent.weekValueText(measure, context: context))
                    .font(.metricInline)
            }
            ForEach(table.countsFor(measure), id: \.self) { line in
                Label(line, systemImage: "trophy")
                    .font(.rowMeta)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// "Ø 86,4 kg · Ziel ≤ 85", "12 Seiten" (a sum), "–" (§1.2.4: week value and target).
    static func weekValueText(_ measure: MeasureDefinition, context: WeekContext) -> String {
        let target: String = measure.record?.target.map { " · Ziel \($0.label)" } ?? ""
        guard let value = context.weekValue(measure) else { return "–" + target }
        let prefix: String = measure.record?.aggregation == .sum ? "" : "Ø "
        return prefix + Format.measure(value, unit: measure.unit) + target
    }

    /// "Frühere Abschnitte" (§1.4.3): the goal in each earlier segment – greyed, never hidden.
    private var earlierSection: some View {
        Section {
            ForEach(earlier) { line in
                NavigationLink {
                    SegmentPage(spanID: line.span.id)
                } label: {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(GoalDetailContent.earlierTitle(line, goal: goal))
                            .font(.rowDetail.weight(.semibold))
                        Text(line.line)
                            .font(.rowMeta)
                            .monospacedDigit()
                    }
                    .foregroundStyle(.secondary)
                }
            }
        } header: {
            SectionHeader("Frühere Abschnitte")
        }
    }

    /// "Abschnitt 1 · KW45–KW49", with the goal's title then when it was different.
    static func earlierTitle(_ line: SegmentPageData.GoalHistoryLine, goal: AnnualGoal) -> String {
        let base: String = "\(line.span.title) · \(line.span.weeksLabel)"
        guard !line.title.isEmpty, line.title != goal.title else { return base }
        return base + " · damals „\(line.title)“"
    }

    private var earlierKey: String {
        let spans: String = context.segments.spans.map(\.id).joined(separator: ",")
        return "\(spans)|\(context.today.string)|\(context.storedCategoryWeeks.count)"
    }

    // MARK: Days (R69)

    /// "M D M D F S S" above the marks, today highlighted.
    private var weekdayHeader: some View {
        HStack {
            Spacer()
            HStack(spacing: 2) {
                ForEach(context.week.days, id: \.self) { day in
                    Text(day.weekday.letter)
                        .font(.system(.caption2, design: .rounded).weight(day == context.today ? .heavy : .semibold))
                        .foregroundStyle(day == context.today ? GoalPalette.ink(goal: goal.key) : Color.secondary)
                        .frame(width: dayCellWidth)
                        .background(todayBackground(day), in: .rect(cornerRadius: 3, style: .continuous))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func markCell(_ item: PlanItem, day: DayKey) -> some View {
        let mark: Mark? = context.mark(item, on: day)
        return Text(cellSymbol(mark, item: item, day: day))
            .font(.system(.caption, design: .rounded).weight(.bold))
            .foregroundStyle(mark.textColor)
            .frame(width: dayCellWidth)
            .background(todayBackground(day), in: .rect(cornerRadius: 3, style: .continuous))
            .accessibilityLabel(cellDescription(mark, item: item, day: day))
    }

    private func cellSymbol(_ mark: Mark?, item: PlanItem, day: DayKey) -> String {
        if let mark { return mark.symbol }
        return item.days.contains(day.weekday) ? "·" : " "
    }

    /// "Mittwoch: Erledigt" · "Mittwoch: nicht erfasst" · "Mittwoch: nicht fällig".
    /// v8: "Freitag: Krank, zählt nicht".
    private func cellDescription(_ mark: Mark?, item: PlanItem, day: DayKey) -> String {
        if context.isExcused(day) { return "\(day.weekday.name): \(context.excusedName(day)), zählt nicht" }
        let state: String
        if let mark {
            state = mark.label(progress: item.schedule == .progress)
        } else if context.applies(item, on: day) {
            state = "nicht erfasst"
        } else {
            state = "nicht fällig"
        }
        return "\(day.weekday.name): \(state)"
    }

    /// Today in the goal's colour; v8: sick and holiday days grey (they don't count).
    private func todayBackground(_ day: DayKey) -> Color {
        if day == context.today { return goal.color.opacity(0.14) }
        return context.isExcused(day) ? Color.secondary.opacity(0.14) : Color.clear
    }
}

// MARK: Goal review (R95)

/// R95: "Zielüberprüfung vorbereiten" – the goal year so far per goal, the most missed items,
/// power-hours per area, measurements then and now, the parked ideas – and a report for ChatGPT.
struct GoalReviewView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var report: PeriodReport?
    @State private var copied = false
    /// v10 (§1.4.3): the review covers the current segment or the whole goal year.
    @State private var scope: GoalReviewScope?
    @State private var segments: Segments?
    /// v10 (§1.2.5): the results of the current segment (no Health values) – v11 P7.5: only for "Bericht kopieren".
    @State private var results: [GoalResultLine] = []
    /// v11 P7.5: the results on screen – with the Health values where this device reads them (the weight on the
    /// iPhone); on the Mac a hidden value says where it is (`WeekContext.healthElsewhereHint`).
    @State private var screenResults: [GoalResultLine] = []
    @State private var showsSegmentWizard = false
    /// v12 (§1.4.5): the period rules touching the reviewed span, with status and period score.
    @State private var ruleLines: [PeriodRuleLine] = []

    init() {}

    /// The current segment while the review covers it; nil for the goal year.
    private var segment: SegmentSpan? {
        guard scope == .segment, let segments, segments.hasSeveral else { return nil }
        return segments.current(today: app.today)
    }

    private var scopeBinding: Binding<GoalReviewScope> {
        Binding(get: { scope ?? .goalYear }, set: { scope = $0 })
    }

    var body: some View {
        // v11 P7.10: the goal year read once per body.
        let period: GoalPeriod = app.store.goalPeriod
        NavigationStack {
            Group {
                if let report {
                    content(report, period: period)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("Zielüberprüfung \(period.reviewWeek.label)")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(action: copyReport) {
                        Label(copied ? "Kopiert" : "Bericht kopieren", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .disabled(report == nil)
                }
            }
            .task(id: scope) { load() }
        }
        .sheet(isPresented: $showsSegmentWizard) {
            SegmentWizard()
                .thaliaLocalSheet(app)
        }
        .thaliaSheetFrame(width: 620, height: 760)
    }

    /// The first look picks the current segment when the goal year has several (the focus), else the year.
    private func load() {
        let store: TrackerStore = app.store
        if segments == nil { segments = store.segments() }
        if scope == nil {
            scope = (segments?.hasSeveral ?? false) ? .segment : .goalYear
            return
        }
        report = store.periodReport(period: store.goalPeriod, through: app.today.week, from: segment?.startWeek)
        results = store.resultLines(today: app.today)
        // HEALTHSHARE: with the iPhone's values shared here, the screen shows them like the goal card (§3.4.2).
        let showsHealth: Bool = HealthDevice.readsHealth || store.healthShareCovers(app.today.week, today: app.today)
        screenResults = store.resultLines(today: app.today, hidesHealth: !showsHealth,
                                          hiddenText: showsHealth ? nil : WeekContext.healthElsewhereHint)
        if let loaded = report, loaded.start <= loaded.end {
            ruleLines = store.periodRuleLines(touching: loaded.start...loaded.end, today: app.today)
        } else {
            ruleLines = []
        }
        copied = false
    }

    private func copyReport() {
        guard let loaded = report else { return }
        let store: TrackerStore = app.store
        // HEALTHSHARE: the copy is for the goal-review conversation – without the values another device shares (§1.4.7).
        let shown: PeriodReport = store.readHealthShareState == nil ? loaded
            : store.periodReport(period: store.goalPeriod, through: app.today.week, from: segment?.startWeek, sharedHealth: false)
        // v12 (§1.4.5): the period rules of the span, with their period score.
        let rules: String = PeriodRuleBoard.markdown(ruleLines)
        let text: String = shown.markdown(period: store.goalPeriod, segment: segment, results: results)
        Clipboard.copy(rules.isEmpty ? text : text + "\n\n" + rules)
        copied = true
    }

    /// v13: the review in sections of their own (smaller pieces for the type checker), heads in one form, long
    /// explanations folded.
    private func content(_ report: PeriodReport, period: GoalPeriod) -> some View {
        Form {
            scopeSection
            spanSection(report, period: period)
            resultsSection
            periodRulesSection
            goalsSection(report)
            missedSection(report)
            workSection(report)
            measureChangesSection(report)
            ideasSection(report)
            // v10 (§1.4.2): after the review, the goals for the next segment.
            segmentStartSection
        }
        .formStyle(.grouped)
    }

    /// v13: what the review covers as the sheet's head, the motto calm underneath.
    private func spanSection(_ report: PeriodReport, period: GoalPeriod) -> some View {
        Section {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(spanText(report, period: period))
                    .font(.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                if !period.motto.isEmpty {
                    Text(period.motto)
                        .font(.rowDetail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, Space.xxs)
        } footer: {
            InfoNote("Die Wertungen messen Verhalten, nicht Ergebnisse.",
                     detail: "„Bericht kopieren“ nimmt alles mit – für das Gespräch zur Zielüberprüfung.")
        }
    }

    private func goalsSection(_ report: PeriodReport) -> some View {
        Section {
            if report.goals.isEmpty {
                Text("Noch keine geplanten Wochen im Zieljahr.")
                    .foregroundStyle(.secondary)
            }
            ForEach(report.goals, id: \.key) { line in
                goalRow(line)
            }
        } header: {
            SectionHeader("Jahresziele · Ø seit Start und Trend")
        }
    }

    @ViewBuilder
    private func missedSection(_ report: PeriodReport) -> some View {
        if !report.missed.isEmpty {
            Section {
                ForEach(report.missed, id: \.title) { item in
                    HStack(spacing: Space.s) {
                        KeyBadge(key: item.categoryKey)
                        Text(item.title)
                            .font(.rowDetail)
                            .lineLimit(2)
                        Spacer(minLength: Space.s)
                        Text("\(item.count)×")
                            .font(.metricInline)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                SectionHeader("Am häufigsten verpasst")
            }
        }
    }

    @ViewBuilder
    private func workSection(_ report: PeriodReport) -> some View {
        if !report.work.isEmpty {
            Section {
                ForEach(report.work, id: \.categoryKey) { line in
                    HStack(spacing: Space.s) {
                        KeyBadge(key: line.categoryKey)
                        Text(line.title)
                            .font(.rowDetail)
                            .lineLimit(1)
                        Spacer(minLength: Space.s)
                        Text(Format.powerHours(line.powerHours))
                            .font(.metricInline)
                    }
                }
            } header: {
                SectionHeader("Power-Hours je Bereich")
            }
        }
    }

    @ViewBuilder
    private func measureChangesSection(_ report: PeriodReport) -> some View {
        if !report.measures.isEmpty {
            Section {
                ForEach(report.measures, id: \.code) { change in
                    LabeledContent(change.title) {
                        Text(GoalReviewView.changeText(change))
                            .font(.metricInline)
                    }
                }
            } header: {
                SectionHeader("Messwerte · Anfang → jetzt")
            }
        }
    }

    private func ideasSection(_ report: PeriodReport) -> some View {
        Section {
            if report.ideas.isEmpty {
                Text("Noch keine geparkten Ideen.")
                    .foregroundStyle(.secondary)
            }
            ForEach(report.ideas, id: \.id) { idea in
                HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                    Text(idea.day.shortLabel)
                        .font(.rowMeta.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 90, alignment: .leading)
                    Text(idea.text)
                        .font(.rowDetail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } header: {
            SectionHeader("Geparkte Ideen")
        }
    }

    /// v10 (§1.4.3): "Abschnitt 2 · Zieljahr" when the goal year has several segments.
    @ViewBuilder
    private var scopeSection: some View {
        if let segments, segments.hasSeveral {
            Section {
                Picker("Zeitraum", selection: scopeBinding) {
                    ForEach(GoalReviewScope.allCases) { choice in
                        Text(choice.title(segments.current(today: app.today))).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    /// v10 (§1.2.5): the results with their state. v11 P7.5: on screen with the Health values this device reads.
    @ViewBuilder
    private var resultsSection: some View {
        if !screenResults.isEmpty {
            Section {
                ForEach(screenResults, id: \.markdown) { line in
                    GoalReviewView.resultRow(line)
                }
            } header: {
                SectionHeader("Ergebnisse")
            }
        }
    }

    /// v12 (§1.4.5): the period rules touching the reviewed span – badge, period score ("Ø 8,4 → 0 …"), status.
    @ViewBuilder
    private var periodRulesSection: some View {
        if !ruleLines.isEmpty {
            Section {
                ForEach(ruleLines) { line in
                    PeriodRuleDetailRow(line: line)
                }
            } header: {
                SectionHeader("Zeitraum-Regeln")
            } footer: {
                InfoNote("Die Zeitraum-Wertung ist der Ø der Wochennoten der Kategorie im Zeitraum.",
                         detail: "Sie wird 0, sobald die Regel ausgelöst ist.")
            }
        }
    }

    /// v11 P7.2: the status word in its colour (`StatusTint`) – "im Rückstand" orange, "erreicht" green.
    static func resultRow(_ line: GoalResultLine) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text("\(line.goalKey) · \(line.title)")
                    .font(.cardTitle)
                Spacer(minLength: Space.s)
                // v12 (Z3): the status word as a pill, like the review rows and the archive.
                StatusPill(line.status, tint: StatusTint(line.statusKind))
            }
            Text(line.text)
                .font(.rowMeta)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, Space.xxs)
    }

    private var segmentStartSection: some View {
        Section {
            Button {
                showsSegmentWizard = true
            } label: {
                Label("Neuen Abschnitt beginnen…", systemImage: "flag.2.crossed")
            }
        } footer: {
            Text("Ziele aktualisieren und für den nächsten Abschnitt neu festlegen – was bisher geleistet wurde, bleibt erhalten.")
                .font(.hint)
        }
    }

    /// "Zieljahr seit Montag, 2. November 2026 · ausgewertet KW45 bis KW47"; v10: "Abschnitt 2 seit KW50 · …".
    private func spanText(_ report: PeriodReport, period: GoalPeriod) -> String {
        let base: String = segment.map { "\($0.title) seit \($0.startWeek.longLabel)" } ?? "Zieljahr seit \(period.start.longLabel)"
        guard report.weekCount > 0, !report.goals.isEmpty || !report.work.isEmpty else { return base }
        return "\(base) · ausgewertet \(report.start.label) bis \(report.end.label)"
    }

    /// v13: the goal's ring (its Ø of 10) with the key in its ink in the middle – the signature instead of a filled
    /// badge; the number in `.primary` (the ring carries the colour).
    private func goalRow(_ line: PeriodReport.GoalLine) -> some View {
        let progress: Double = (line.average ?? 0) / 10
        return HStack(spacing: Space.m) {
            ProgressRing(progress: progress, tint: GoalPalette.color(goal: line.key), lineWidth: 4) {
                Text(line.key)
                    .font(.system(.caption2, design: .rounded, weight: .bold))
                    .foregroundStyle(GoalPalette.ink(goal: line.key))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(line.title)
                    .font(.rowDetail.weight(.semibold))
                    .lineLimit(1)
                    .accessibilityLabel("Ziel \(line.key) \(line.title)")
                Text(GoalReviewView.trendText(line))
                    .font(.rowMeta)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: Space.s)
            Text(Format.score(line.average, outOf: false))
                .font(.metricValue)
            Image(systemName: GoalReviewView.trendSymbol(line))
                .font(.rowDetail.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityLabel(GoalReviewView.trendWord(line))
        }
        .accessibilityElement(children: .combine)
    }

    /// The same rule as the report: the last k against the first k weeks (k = `window`, up to four, no overlap,
    /// from 4 scored weeks on – v11 P1.17), ± 0,25.
    static func trend(_ line: PeriodReport.GoalLine) -> Int? {
        guard let first = line.firstFour, let last = line.lastFour else { return nil }
        if last - first > 0.25 { return 1 }
        if first - last > 0.25 { return -1 }
        return 0
    }

    static func trendSymbol(_ line: PeriodReport.GoalLine) -> String {
        switch trend(line) {
        case .some(1): return "arrow.up.right"
        case .some(-1): return "arrow.down.right"
        case .some: return "arrow.right"
        case .none: return "minus"
        }
    }

    static func trendWord(_ line: PeriodReport.GoalLine) -> String {
        switch trend(line) {
        case .some(1): return "steigend"
        case .some(-1): return "fallend"
        case .some: return "gleichbleibend"
        case .none: return "noch kein Trend"
        }
    }

    /// "erste 4 Wo. 6,8 → letzte 4 Wo. 7,5" – v11 P1.17: with the windows' size ("erste 2 Wo. …"); fewer than 4
    /// scored weeks: "noch zu wenige Wochen für einen Trend".
    static func trendText(_ line: PeriodReport.GoalLine) -> String {
        guard let first = line.firstFour, let last = line.lastFour, line.window > 0 else { return "noch zu wenige Wochen für einen Trend" }
        let k: Int = line.window
        return "erste \(k) Wo. \(Format.score(first)) → letzte \(k) Wo. \(Format.score(last))"
    }

    /// "12 Seiten → 15 Seiten", "–" for a missing end.
    static func changeText(_ change: PeriodReport.MeasureChange) -> String {
        let first: String = change.first.map { Format.measure($0, unit: change.unit) } ?? "–"
        let last: String = change.last.map { Format.measure($0, unit: change.unit) } ?? "–"
        return "\(first) → \(last)"
    }
}

/// v10 (§1.4.3): "Abschnitt 2" or "Zieljahr" in the goal review.
enum GoalReviewScope: String, CaseIterable, Identifiable {
    case segment, goalYear

    var id: String { rawValue }

    func title(_ current: SegmentSpan?) -> String {
        switch self {
        case .segment: current?.title ?? "Abschnitt"
        case .goalYear: "Zieljahr"
        }
    }
}

// MARK: History (R93)

/// "12 Wochen · Halbjahr · Abschnitt · Zieljahr".
enum HistoryRange: String, CaseIterable, Identifiable {
    case twelveWeeks, halfYear, segment, goalYear

    var id: String { rawValue }

    var title: String {
        switch self {
        case .twelveWeeks: "12 Wochen"
        case .halfYear: "Halbjahr"
        case .segment: "Abschnitt"
        case .goalYear: "Zieljahr"
        }
    }

    /// v10 (§1.4.3): "Abschnitt" only when the goal year has more than one.
    static func choices(hasSegments: Bool) -> [HistoryRange] {
        hasSegments ? allCases : allCases.filter { $0 != .segment }
    }

    /// The first week shown, up to `week`; `segment` is the current one (v10).
    func firstWeek(through week: WeekKey, period: GoalPeriod, segment: SegmentSpan? = nil) -> WeekKey {
        switch self {
        case .twelveWeeks:
            return week.adding(weeks: -11)
        case .halfYear:
            return week.adding(weeks: -25)
        case .segment:
            let start: WeekKey = segment?.startWeek ?? period.start.week
            return start < week ? start : week
        case .goalYear:
            let start: WeekKey = period.start.week
            return start < week ? start : week
        }
    }
}

/// v10 (§1.4.3): a segment's start in a chart – a line with its name.
struct SegmentBoundary: Identifiable {
    let date: Date
    let title: String
    var id: String { title + "|" + String(date.timeIntervalSince1970) }

    /// The starts of the segments after the first one, from `first` through `last`.
    static func boundaries(_ segments: Segments, from first: WeekKey, through last: WeekKey) -> [SegmentBoundary] {
        segments.spans.dropFirst().filter { $0.startWeek > first && $0.startWeek <= last }.map { span in
            SegmentBoundary(date: span.startWeek.monday.date(minutes: 0), title: span.title)
        }
    }
}

/// One value in a history chart.
struct HistoryValue: Identifiable {
    let date: Date
    let value: Double
    var id: Date { date }
}

/// One measurement over the range: day or week values as a line, spending as monthly bars.
struct MeasureHistory: Identifiable {
    let code: String
    let title: String
    let unit: String
    let period: TargetPeriod
    let isTime: Bool
    let isMonthly: Bool
    /// Drawn dashed where it fits the values (not on monthly spending).
    let target: Target?
    let values: [HistoryValue]
    var id: String { code }
}

/// R93: the goal's weekly score and each of its measurements over the chosen range.
struct GoalHistoryCharts: View {
    let goal: AnnualGoal
    let measures: [MeasureDefinition]
    let range: HistoryRange
    let context: WeekContext
    @Environment(AppModel.self) private var app
    @State private var scores: [HistoryValue] = []
    /// v8: weeks of only sick or holiday days – a pale column ("entschuldigt") instead of a gap.
    @State private var excusedScores: [HistoryValue] = []
    @State private var histories: [MeasureHistory] = []
    /// v10 (§1.4.3): the starts of later segments in the range – a line with the segment's name.
    @State private var boundaries: [SegmentBoundary] = []
    @State private var loaded = false

    /// v11 P7.11: also after an iCloud import (`syncTick`) – a value of another week changed on another device.
    private var loadKey: String {
        "\(range.rawValue)|\(context.week.string)|\(measures.map(\.code).joined(separator: ","))|\(app.syncTick)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            scoreChart
            ForEach(histories) { history in
                measureChart(history)
            }
        }
        .padding(.vertical, 6)
        .task(id: loadKey) { load() }
    }

    private var scoreChart: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Wochenwertung")
                .font(.rowDetail.weight(.semibold))
            if scores.isEmpty && excusedScores.isEmpty {
                Text(loaded ? "Noch keine abgeschlossene Woche in diesem Zeitraum." : "")
                    .font(.rowMeta)
                    .foregroundStyle(.secondary)
            } else {
                scoreChartBody
                    .chartYScale(domain: 0...10)
                    .chartXAxis { GoalHistoryCharts.dateAxis }
                    .chartYAxis {
                        AxisMarks(values: [0.0, 5.0, 10.0]) { _ in
                            AxisGridLine()
                            AxisValueLabel()
                                .font(.hint)
                        }
                    }
                    .frame(height: 132)
                    .accessibilityLabel("Wochenwertung von Ziel \(goal.key)")
                if !excusedScores.isEmpty {
                    Label(excusedLegend, systemImage: "cross.case")
                        .font(.hint)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// v13 (Z3): the weekly score as a smooth line over a soft area in the goal colour, sick/holiday weeks as pale
    /// rounded columns, later segments as a dashed line with their name.
    private var scoreChartBody: some View {
        Chart {
            ForEach(excusedScores) { point in
                BarMark(x: .value("Woche", point.date, unit: .weekOfYear), y: .value("Wertung", point.value))
                    .cornerRadius(Radius.cell)
                    .foregroundStyle(Color.secondary.opacity(0.16))
            }
            ForEach(scores) { point in
                AreaMark(x: .value("Woche", point.date), y: .value("Wertung", point.value))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(areaStyle)
            }
            ForEach(scores) { point in
                LineMark(x: .value("Woche", point.date), y: .value("Wertung", point.value))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(goal.color)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Woche", point.date), y: .value("Wertung", point.value))
                    .symbolSize(18)
                    .foregroundStyle(goal.color)
            }
            // CI run 56: the segment's name stays inside the chart – above it, it ran into the "Wochenwertung" title.
            ForEach(boundaries) { boundary in
                RuleMark(x: .value("Woche", boundary.date))
                    .foregroundStyle(Color.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .annotation(position: .top, alignment: .leading, spacing: 2,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Text(boundary.title)
                            .font(.hint)
                            .foregroundStyle(.secondary)
                    }
            }
        }
    }

    /// v13: the goal colour fading out towards the baseline – under a line, never on its own.
    private var areaStyle: LinearGradient {
        LinearGradient(colors: [goal.color.opacity(0.26), goal.color.opacity(0.02)], startPoint: .top, endPoint: .bottom)
    }

    /// v13: monthly columns in the goal colour, lighter at the base.
    private var columnStyle: LinearGradient {
        let base: Color = goal.color.mix(with: .white, by: 0.28)
        return LinearGradient(colors: [base, goal.color], startPoint: .bottom, endPoint: .top)
    }

    /// v13: the dates under a chart in the hint role – about four labels, so they never crowd.
    static var dateAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { _ in
            AxisGridLine()
            AxisValueLabel()
                .font(.hint)
        }
    }

    /// v8: "Grau = entschuldigt (krank/Urlaub): 2 Wochen".
    private var excusedLegend: String {
        let count: Int = excusedScores.count
        let weeks: String = count == 1 ? "1 Woche" : "\(count) Wochen"
        return "Grau = \(WeekScore.excusedLabel) (krank/Urlaub): \(weeks)"
    }

    private func measureChart(_ history: MeasureHistory) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(history.title)
                    .font(.rowDetail.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: Space.s)
                Text(GoalHistoryCharts.caption(history))
                    .font(.rowMeta)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if history.values.isEmpty {
                Text("Keine Werte in diesem Zeitraum.")
                    .font(.rowMeta)
                    .foregroundStyle(.secondary)
            } else if history.isMonthly {
                monthlyChart(history)
            } else {
                lineChart(history)
            }
        }
    }

    /// Spending per month as rounded columns.
    private func monthlyChart(_ history: MeasureHistory) -> some View {
        Chart(history.values) { point in
            BarMark(x: .value("Monat", point.date, unit: .month), y: .value("Betrag", point.value))
                .cornerRadius(Radius.cell)
                .foregroundStyle(columnStyle)
        }
        .chartXAxis { GoalHistoryCharts.dateAxis }
        .chartYAxis {
            AxisMarks { _ in
                AxisGridLine()
                AxisValueLabel()
                    .font(.hint)
            }
        }
        .frame(height: 120)
    }

    /// Day or week values as a smooth line over a soft area that starts at the lowest value shown (the scale doesn't
    /// start at zero – a weight of 86 kg would be a flat line at the top), the target dashed.
    private func lineChart(_ history: MeasureHistory) -> some View {
        let base: Double = GoalHistoryCharts.areaFloor(history)
        return Chart {
            ForEach(history.values) { point in
                AreaMark(x: .value("Tag", point.date), yStart: .value("Wert", base), yEnd: .value("Wert", point.value))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(areaStyle)
            }
            ForEach(history.values) { point in
                LineMark(x: .value("Tag", point.date), y: .value("Wert", point.value))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(goal.color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Tag", point.date), y: .value("Wert", point.value))
                    .symbolSize(12)
                    .foregroundStyle(goal.color)
            }
            ForEach(GoalHistoryCharts.targetLines(history), id: \.self) { line in
                RuleMark(y: .value("Ziel", line))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis { GoalHistoryCharts.dateAxis }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(GoalHistoryCharts.axisLabel(number, isTime: history.isTime))
                    }
                }
                .font(.hint)
            }
        }
        .frame(height: 120)
    }

    /// v13: the bottom of a line chart's area – the lowest value or target shown.
    static func areaFloor(_ history: MeasureHistory) -> Double {
        let lows: [Double] = history.values.map(\.value) + targetLines(history)
        return lows.min() ?? 0
    }

    private func load() {
        let period: GoalPeriod = app.store.goalPeriod
        let first: WeekKey = range.firstWeek(through: context.week, period: period, segment: context.currentSegment)
        boundaries = SegmentBoundary.boundaries(context.segments, from: first, through: context.week)
        scores = app.store.goalScoreHistory(goalKey: goal.key, through: context.week)
            .filter { $0.week >= first }
            .map { HistoryValue(date: $0.week.monday.date(minutes: 720), value: $0.score) }
        let scored: Set<Date> = Set(scores.map(\.date))
        excusedScores = app.store.excusedWeeks(from: first, through: context.week, today: context.today)
            .sorted()
            .map { HistoryValue(date: $0.monday.date(minutes: 720), value: 10) }
            .filter { !scored.contains($0.date) }
        let start: DayKey = first.monday
        let end: DayKey = context.today
        histories = measures.compactMap { measure -> MeasureHistory? in
            guard let record = measure.record, !record.isText else { return nil }
            let series: [SeriesPoint] = app.store.measureSeries(code: measure.code, from: start, through: end)
            return GoalHistoryCharts.history(record, series: series)
        }
        loaded = true
    }

    /// "Summe je Monat" · "Erfüllt bei ≤ 23:00 pro Tag" · the unit.
    static func caption(_ history: MeasureHistory) -> String {
        if history.isMonthly { return "Summe je Monat" }
        if let target = history.target { return target.sentence(period: history.period, unit: history.unit) }
        return Units.display(history.unit)
    }

    /// The dashed target line(s): one value, or both ends of a range. v11 P1.2: a night target on the night scale of
    /// its values (00:30 → 24:30).
    static func targetLines(_ history: MeasureHistory) -> [Double] {
        guard let target = history.target, !history.isMonthly else { return [] }
        let ends: [Double] = target.comparison == .range ? [target.value, target.upper ?? target.value] : [target.value]
        guard history.isTime, target.isNight else { return ends }
        return ends.map { Target.nightMinutes($0) }
    }

    /// v11 P1.2: times count on the night scale (before 12:00 = the next day, `Target.nightMinutes`) like
    /// `Measures.weekValue` – a night target (≥ 12:00 or < 04:00, "≤ 00:30") or none (bedtimes by default); a morning
    /// target ("≤ 06:30") as is.
    static func isNight(_ record: MeasureRecord) -> Bool {
        guard record.isTime else { return false }
        return record.target.map { $0.isNight || (!$0.isTime && $0.value >= 12 * 60) } ?? true
    }

    static func axisLabel(_ value: Double, isTime: Bool) -> String {
        isTime ? Format.clock(value) : Format.number(value, decimals: 1)
    }

    /// Day values as they are; week targets on week values; spending summed per month.
    static func history(_ record: MeasureRecord, series: [SeriesPoint]) -> MeasureHistory {
        if record.isExpense {
            var months: [String: HistoryValue] = [:]
            for point in series {
                let monthStart: DayKey = point.day.adding(days: 1 - point.day.day)
                let total: Double = (months[monthStart.string]?.value ?? 0) + point.value
                months[monthStart.string] = HistoryValue(date: monthStart.date(minutes: 720), value: total)
            }
            let values: [HistoryValue] = months.values.sorted { $0.date < $1.date }
            return MeasureHistory(code: record.code, title: record.title, unit: record.unit, period: record.period,
                                  isTime: false, isMonthly: true, target: nil, values: values)
        }
        let isTime: Bool = record.isTime
        let night: Bool = isNight(record)
        func shown(_ value: Double) -> Double {
            night ? Target.nightMinutes(value) : value
        }
        var values: [HistoryValue] = []
        if record.period == .week {
            var weeks: [String: (date: Date, values: [Double])] = [:]
            for point in series {
                let monday: DayKey = point.day.week.monday
                var group = weeks[monday.string] ?? (date: monday.date(minutes: 720), values: [])
                group.values.append(shown(point.value))
                weeks[monday.string] = group
            }
            values = weeks.values.sorted { $0.date < $1.date }.compactMap { group -> HistoryValue? in
                guard let combined = combine(group.values, record.aggregation) else { return nil }
                return HistoryValue(date: group.date, value: combined)
            }
        } else {
            values = series.map { HistoryValue(date: $0.day.date(minutes: 720), value: shown($0.value)) }
        }
        return MeasureHistory(code: record.code, title: record.title, unit: record.unit, period: record.period,
                              isTime: isTime, isMonthly: false, target: record.target, values: values)
    }

    static func combine(_ values: [Double], _ aggregation: Aggregation) -> Double? {
        guard !values.isEmpty else { return nil }
        switch aggregation {
        case .sum: return values.reduce(0, +)
        case .last: return values.last
        case .average: return values.reduce(0, +) / Double(values.count)
        case .maximum: return values.max()
        case .minimum: return values.min()
        }
    }
}

/// R68: a thin arc for a goal whose week isn't scored yet – how many of its categories are.
struct CategoriesArc: View {
    let scored: Int
    let total: Int
    let tint: Color
    var size: CGFloat = 58

    /// "1 von 4 Kategorien bewertet".
    static func text(scored: Int, total: Int) -> String {
        "\(scored) von \(total) \(total == 1 ? "Kategorie" : "Kategorien") bewertet"
    }

    private var fraction: Double {
        total > 0 ? Double(scored) / Double(total) : 0
    }

    var body: some View {
        // v13 (H5): the signature ring, thin – how many of the goal's categories are scored so far.
        ProgressRing(progress: fraction, tint: tint, lineWidth: 3) {
            Text("\(scored)/\(total)")
                .font(.system(size: size * 0.24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(2)
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CategoriesArc.text(scored: scored, total: total))
    }
}

/// One week's score in a chart.
struct ScorePoint: Identifiable {
    let week: WeekKey
    let score: Double
    var isOld = false
    var isLive = false
    /// R70: a past week that was never closed (its running score).
    var isUnclosed = false
    /// v8: a week that was all sick or holiday days – no score on purpose ("entschuldigt", not a gap).
    var isExcused = false
    /// v10 (§1.4.3): a week before the current segment – shown greyed, not hidden.
    var isEarlierSegment = false
    var id: String { week.string }
    var label: String { week.label }

    /// The chart series in the review.
    var series: String {
        if isExcused { return WeekScore.excusedLabel }
        if isUnclosed { return "nicht abgeschlossen" }
        if isOld { return "vor KW42" }
        return isLive ? "laufend" : "gleich gewichtet"
    }
}

extension DayKey {
    static func monthShort(_ month: Int) -> String {
        ["Jän.", "Feb.", "März", "Apr.", "Mai", "Juni", "Juli", "Aug.", "Sep.", "Okt.", "Nov.", "Dez."][max(0, min(11, month - 1))]
    }
}
