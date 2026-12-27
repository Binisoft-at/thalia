import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore

/// "Woche": the printed weekly tracker as a sheet – every category with its ten items, Mo–So,
/// the week's score with the ten equally weighted goals, the weekly targets, and the weekly closing.
struct WeekView: View {
    @Environment(AppModel.self) private var app
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    /// Mac and iPad (wide): the dense table; iPhone: the list.
    private var usesTable: Bool {
        #if os(macOS)
        true
        #else
        sizeClass == .regular
        #endif
    }

    var body: some View {
        WeekReader(week: app.selectedWeek, today: app.today) { context in
            if usesTable {
                WeekTable(context: context)
            } else {
                WeekSheet(context: context)
            }
        }
        // v18 (WP16): the paper canvas behind the week, when it is turned on (`ThaliaCanvas`).
        .thaliaCanvas()
    }
}

struct WeekSheet: View {
    let context: WeekContext
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showContext = false
    /// v18: the folded categories stay folded – across tabs and launches (their keys, comma-joined; a local
    /// preference, not synced).
    @AppStorage("week.collapsed") private var collapsedRaw = ""
    /// R85: categories whose "Werte" rows are open (folded by default).
    @State private var openValues: Set<String> = []
    /// R55: the weekly targets fold away and stay so.
    @AppStorage("week.goals.expanded") private var goalsExpanded = false
    /// v18: a jump from a goal bar answers with a light tick.
    @State private var jumps = 0

    /// The anchor of a category's first row – a goal bar jumps there.
    static func anchor(_ categoryKey: String) -> String { "week.cat.\(categoryKey)" }

    /// The folded categories' keys.
    private var collapsed: Set<String> {
        get { WeekSheet.keys(collapsedRaw) }
        nonmutating set { collapsedRaw = WeekSheet.raw(newValue) }
    }

    static func keys(_ raw: String) -> Set<String> {
        Set(raw.split(separator: ",").map(String.init))
    }

    static func raw(_ keys: Set<String>) -> String {
        keys.sorted().joined(separator: ",")
    }

    /// Folding and opening move only without "Bewegung reduzieren".
    private var foldAnimation: Animation? { reduceMotion ? nil : Animation.snappy }

    var body: some View {
        ScrollViewReader { proxy in
            weekList(proxy)
        }
        .sensoryFeedback(.selection, trigger: jumps)
    }

    private func weekList(_ proxy: ScrollViewProxy) -> some View {
        List {
            Section {
                header(proxy)
            }
            .listRowBackground(Color.clear)
            // v18: the hero and the week card on the same edge as the category cards below (they have their own
            // padding).
            .listRowInsets(EdgeInsets())

            if context.isClosed && context.isFrozen {
                // v10 (Grundregel 2): a closed week before the current segment – "Neu berechnen".
                Section {
                    FrozenWeekNote(context: context)
                }
            }

            targetsSection

            if context.isArchiveWeek {
                // v9: a week from old records – the two scores and the grades instead of "Noch kein Plan".
                archiveSection
            }

            if context.hasPlan {
                ForEach(context.goals) { goal in
                    ForEach(context.categories(of: goal)) { category in
                        categorySection(category)
                    }
                }
                if context.showsArchive {
                    archiveSection
                }
                Section {
                    Button {
                        app.sheet = .newItem(context.week, categoryKey: nil)
                    } label: {
                        Label("Punkt anlegen", systemImage: "plus")
                    }
                } footer: {
                    Text("So viele Punkte pro Kategorie wie nötig. Messwerte sind keine Punkte – sie schlagen nur einen Haken vor.")
                }
            } else if !context.isArchiveWeek || context.week >= app.today.week {
                // v9: a week that isn't over keeps the way to its plan, even with grades.
                Section { NoPlanView(week: context.week) }
            }
        }
        .compactListSections()
        .navigationTitle(context.week.label)
        .inlineNavigationTitle()
        .toolbar { WeekSheetToolbar(context: context, app: app, reduceMotion: reduceMotion) }
    }

    /// v18: a tap on a goal's bar opens its first category if folded and scrolls there.
    private func goalJump(_ proxy: ScrollViewProxy) -> ((String) -> Void)? {
        guard context.hasPlan else { return nil }
        return { key in
            jump(toGoal: key, proxy: proxy)
        }
    }

    private func jump(toGoal key: String, proxy: ScrollViewProxy) {
        guard let goal = context.goals.first(where: { $0.key == key }),
              let first = context.categories(of: goal).first else { return }
        let id: String = WeekSheet.anchor(first.key)
        let animation: Animation? = reduceMotion ? nil : Motion.page
        jumps += 1
        guard collapsed.contains(first.key) else {
            withAnimation(animation) { proxy.scrollTo(id, anchor: .top) }
            return
        }
        // A folded category has no row to scroll to: open it, then scroll once the list has its rows.
        collapsed.remove(first.key)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(animation) { proxy.scrollTo(id, anchor: .top) }
        }
    }

    /// R65: the day the title and "Details…" open.
    private var detailDay: DayKey {
        weekDetailDay(context.week, selected: app.selectedDay, today: app.today)
    }

    // MARK: Header

    /// R55: the week and its arrows sit in the title bar, closing and planning in the bar and the …-menu.
    /// v12 (W1): the calm hero, then one card with the goal bars, the days and the week's context – divided by
    /// lines instead of three cards of their own.
    /// v13: the hero at full size – the ring carries the card, the title in `displayTitle` (DESIGN-v13 §1 "Oura").
    private func header(_ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            // v18: the week's own title on the hero (the bar already names the dates); "Bearbeiten…" on the hero.
            HeroCard(title: heroTitle, subtitle: heroSubtitle,
                     value: Format.score(context.heroScore, outOf: false), caption: "Woche",
                     progress: heroProgress, facts: heroFacts)
                #if os(iOS)
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                #endif
                .contextMenu {
                    Button("Bearbeiten…", systemImage: "pencil") { app.sheet = .weekInfo(context.week) }
                }
            if lacksHealthValues {
                // v11 P6.14 (3): an iPad in a narrow window – the running week reads Apple Health, which only the
                // iPhone has (never on the iPhone itself).
                Label(WeekContext.lacksHealthHint, systemImage: "heart.text.square")
                    .font(.rowMeta)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            weekCard(proxy)
        }
    }

    private func weekCard(_ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            goalBars(proxy)
            // v18: a week from old records has no days to show.
            if !context.isArchiveWeek {
                Divider()
                dayStrip
            }
            if contextDetails != nil {
                Divider()
                contextLine
            }
        }
        .thaliaCard(padding: Space.m)
    }

    /// v18: the plan's title, else the week's dates ("14.–20. Dez.").
    private var heroTitle: String {
        let title: String = context.plan?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? context.week.rangeLabel : title
    }

    /// v18: the week's details for the line under the days – the title is the hero's; nil without details.
    private var contextDetails: String? {
        let details: String = context.plan?.details.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return details.isEmpty ? nil : details
    }

    /// v8: a week of only sick or holiday days says "Woche zählt nicht (krank/Urlaub)".
    /// v9: a week without items names its number ("Archiv · Wertung laut Unterlagen").
    private var heroSubtitle: String {
        if let label = context.heroScoreLabel { return "Archiv · " + label }
        return context.isArchiveWeek ? "Archiv" : context.coverageLine
    }

    private var heroProgress: Double {
        let value: Double = context.heroScore ?? 0
        return value / 10
    }

    /// v11 P6.14 (3): only where this device doesn't score Health weeks (iPad) and the running week misses such a value.
    private var lacksHealthValues: Bool {
        !HealthDevice.scoresHealth && context.lacksHealthValues
    }

    private var heroFacts: [(String, String)] {
        // v9: an archive week has no focus or closed days to show – the other score and the grades.
        if context.isArchiveWeek { return context.archiveHeroFacts }
        let totals: WorkTotals = context.workTotals()
        let focus: String = totals.isEmpty ? "–" : totals.shortText
        // v8: sick and holiday days don't need closing ("3/5 · 2 krank").
        return [("Fokus", focus), ("Tage abgeschlossen", context.closedDaysText)]
    }

    /// The goals in their colours (R68), with the scoring explainer. v11 P6.1: a frozen closed week shows the
    /// goal scores it stored. v18: a tap on a bar jumps to the goal's categories.
    private func goalBars(_ proxy: ScrollViewProxy) -> some View {
        HStack(alignment: .center, spacing: 10) {
            GoalBars(scores: context.shownGoalScores(context.goals), height: 28,
                     keys: context.goals.map(\.key), onSelect: goalJump(proxy))
            Button {
                app.sheet = .explainer(.scoring)
            } label: {
                Image(systemName: "questionmark.circle")
                    .font(.body)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Brand.accent)
            .accessibilityLabel("Ziele gleich gewichtet – wie wird gerechnet?")
        }
    }

    /// R8/R42/R90: Mo–So with status, a tap opens the day in Today.
    private var dayStrip: some View {
        HStack(spacing: 4) {
            ForEach(context.week.days, id: \.self) { day in
                WeekDayHeader(context: context, day: day)
            }
        }
    }

    /// R55: the week's context in one line; a tap shows all of it. v18: only the details – the title is the hero's.
    @ViewBuilder
    private var contextLine: some View {
        if let details = contextDetails {
            Button {
                withAnimation(foldAnimation) { showContext.toggle() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "text.alignleft")
                        .foregroundStyle(.secondary)
                    Text(details)
                        .font(.subheadline)
                        .lineLimit(showContext ? nil : 1)
                    Spacer(minLength: 4)
                    Image(systemName: showContext ? "chevron.up" : "chevron.down")
                        .font(.thaliaCaption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Wochenkontext: \(details)")
            .accessibilityHint(showContext ? "Klappt den Wochenkontext zu" : "Zeigt den ganzen Wochenkontext")
        }
    }

    // MARK: Archive (v9)

    /// The "Archiv" card (decision 9): both scores, the grades; for a past week the way to import it again.
    private var archiveSection: some View {
        Section {
            // v18: an archive week's two scores are the hero's facts already – not a second time in the card.
            ArchiveCard(context: context, showsScores: !context.isArchiveWeek)
                .padding(.vertical, 4)
            if context.week < app.today.week {
                Button {
                    app.sheet = .importPast(context.week)
                } label: {
                    Label("Vergangene Woche nachtragen…", systemImage: "clock.arrow.circlepath")
                }
            }
        } header: {
            Label("Archiv", systemImage: "archivebox")
        } footer: {
            // v13: the explanation folds – one line, the rest behind "Mehr" (DESIGN-v13 §1.3).
            InfoNote(archiveFooterSummary, detail: archiveFooterDetail)
        }
    }

    private var archiveFooterSummary: String {
        guard context.isArchiveWeek else { return "Die Wertung laut Unterlagen bleibt, wie sie war, und zählt im Rückblick." }
        return "Die Wertung laut Unterlagen bleibt, wie sie war."
    }

    private var archiveFooterDetail: String {
        guard context.isArchiveWeek else { return "Nach heutigen Regeln rechnet Thalia aus den Punkten dieser Woche." }
        return "Nach heutigen Regeln rechnet Thalia aus den Kategoriennoten – ohne Krank- und Urlaubstage. Fehlende Einzelhaken, Arbeitszeiten und Messwerte bleiben unbekannt."
    }

    // MARK: Weekly targets

    /// R16/R55: the one weekly-target list, folded away on request (remembered).
    @ViewBuilder
    private var targetsSection: some View {
        let targets: [WeeklyTarget] = context.weeklyTargets
        let totals: WorkTotals = context.workTotals()
        if !targets.isEmpty || !totals.isEmpty {
            Section {
                if goalsExpanded {
                    if !targets.isEmpty {
                        WeeklyTargetsList(context: context, onOpen: weekTargetOpener(context: context, app: app))
                    }
                    if !totals.isEmpty {
                        Button {
                            app.sheet = .explainer(.powerHours)
                        } label: {
                            Label(totals.explanation, systemImage: "equal.circle")
                                .font(.subheadline)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Button {
                    withAnimation(foldAnimation) { goalsExpanded.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Label("Wochenziele", systemImage: "target")
                            .thaliaLineLimit(1)
                        Spacer(minLength: Space.s)
                        if !targets.isEmpty {
                            // v13 (W1): a head's value never wraps.
                            // v18: a colour, not the hierarchical style – that dims twice in a list's header.
                            Text("\(context.weeklyTargetsMet) von \(targets.count) erreicht")
                                .monospacedDigit()
                                .lineLimit(1)
                                .fixedSize()
                                .foregroundStyle(Color.textSecondary)
                        }
                        Image(systemName: goalsExpanded ? "chevron.down" : "chevron.right")
                            .font(.thaliaCaption.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                    }
                    .font(.subheadline.weight(.semibold))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(goalsExpanded ? "Klappt die Wochenziele zu" : "Zeigt die Wochenziele")
            } footer: {
                if goalsExpanded && !targets.isEmpty {
                    Text("Der Strich zeigt ein gleichmäßiges Tempo über die geplanten Tage – keine Aufforderung, mehr zu machen.")
                }
            }
        }
    }

    // MARK: The sheet

    private func categorySection(_ category: TrackCategory) -> some View {
        let items: [PlanItem] = context.items(in: category)
        let values: [MeasureDefinition] = WeekValues.measures(in: category, context: context)
        let isCollapsed: Bool = collapsed.contains(category.key)
        let showsValues: Bool = openValues.contains(category.key)
        let day: DayKey = detailDay
        let anchor: String = WeekSheet.anchor(category.key)
        return Section {
            // v18: the first row carries the category's anchor – a goal bar jumps there.
            if !isCollapsed && !items.isEmpty {
                DayHeaderRow(context: context, categoryKey: category.key)
                    .id(anchor)
                ForEach(items) { item in
                    WeekItemRow(context: context, item: item, detailDay: day)
                }
            } else if items.isEmpty {
                Text("Keine Punkte in dieser Woche")
                    .foregroundStyle(.secondary)
                    .id(anchor)
            }
            if !isCollapsed && !values.isEmpty {
                valuesToggle(category, count: values.count, isOpen: showsValues)
                if showsValues {
                    if items.isEmpty {
                        DayHeaderRow(context: context, categoryKey: category.key)
                    }
                    ForEach(values) { measure in
                        WeekValueRow(context: context, measure: measure)
                    }
                }
            }
        } header: {
            Button {
                withAnimation(foldAnimation) {
                    if isCollapsed { collapsed.remove(category.key) } else { collapsed.insert(category.key) }
                }
            } label: {
                WeekCategoryHead(context: context, category: category, isCollapsed: isCollapsed)
            }
            .buttonStyle(.plain)
            // v18: VoiceOver's headings rotor steps from category to category.
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint(isCollapsed ? "Zeigt die Punkte" : "Klappt die Punkte zu")
        }
    }

    /// R85: "Werte" – folded rows with the category's daily values Mo–So.
    private func valuesToggle(_ category: TrackCategory, count: Int, isOpen: Bool) -> some View {
        Button {
            withAnimation(foldAnimation) {
                if isOpen { openValues.remove(category.key) } else { openValues.insert(category.key) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .foregroundStyle(.secondary)
                Text("Werte")
                    .lineLimit(1)
                Text("\(count)")
                    .monospacedDigit()
                    .fixedSize()
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                    .font(.thaliaCaption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Werte, \(count)")
        .accessibilityHint(isOpen ? "Klappt die Tageswerte zu" : "Zeigt die Tageswerte von Montag bis Sonntag")
    }
}

/// v13 (W1): a category's head in the iPhone week – key, title and "✓ ab 8" on the left, the week's value on the
/// right. The value never wraps (CI run 57: "8,2⏎5"); the title takes two lines before anything else gives.
private struct WeekCategoryHead: View {
    let context: WeekContext
    let category: TrackCategory
    let isCollapsed: Bool

    private var value: String {
        Format.score(context.score.categoryWeek[category.key], outOf: false)
    }

    private var chevron: String { isCollapsed ? "chevron.right" : "chevron.down" }

    var body: some View {
        HStack(alignment: .center, spacing: Space.s) {
            // v18: one key width, so the category names line up.
            KeyBadge(key: category.key, aligned: true)
            // v11 P6.6: two lines before "✓ ab 8" cuts the name off.
            Text(context.title(of: category))
                .lineLimit(2)
                .layoutPriority(1)
            if context.isGood(category) {
                // v10 (§1.2.3): the category's week score is above 8.
                GoodWeekBadge()
            }
            Spacer(minLength: Space.s)
            Text(value)
                .font(.metricInline)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .fixedSize()
                .thaliaNumber()
            Image(systemName: chevron)
                .font(.thaliaCaption.weight(.semibold))
                .foregroundStyle(Color.textSecondary)
        }
        .font(.subheadline.weight(.semibold))
        .contentShape(.rect)
    }
}

/// R55: the iPhone week's bar – arrows, "KW47" with the last weeks, closing the week, the …-menu.
struct WeekSheetToolbar: ToolbarContent {
    let context: WeekContext
    let app: AppModel
    /// v18: "Bewegung reduzieren" – the week changes without animation.
    var reduceMotion = false

    private var weekAnimation: Animation? { reduceMotion ? nil : Animation.snappy }

    private var closeTitle: String { context.isClosed ? "Abgeschlossen" : "Woche abschließen" }
    private var closeSymbol: String { context.isClosed ? "checkmark.seal.fill" : "flag.checkered" }

    var body: some ToolbarContent {
        #if os(iOS)
        ToolbarItemGroup(placement: .topBarLeading) {
            Button {
                withAnimation(weekAnimation) { app.selectedWeek = context.week.adding(weeks: -1) }
            } label: {
                Label("Vorige Woche", systemImage: "chevron.left")
            }
            .keyboardShortcut("[", modifiers: [.command, .shift])
            Button {
                withAnimation(weekAnimation) { app.selectedWeek = context.week.adding(weeks: 1) }
            } label: {
                Label("Nächste Woche", systemImage: "chevron.right")
            }
            .keyboardShortcut("]", modifiers: [.command, .shift])
        }
        ToolbarItem(placement: .principal) {
            WeekTitleMenu(context: context, app: app)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                app.sheet = .closeWeek(context.week)
            } label: {
                Label(closeTitle, systemImage: closeSymbol)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            WeekMoreMenu(context: context, app: app)
        }
        #else
        MainToolbar()
        #endif
    }
}

/// R55: "KW47" in the title bar – a menu with the last 8 weeks and "Zur aktuellen Woche".
private struct WeekTitleMenu: View {
    let context: WeekContext
    let app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var weekAnimation: Animation? { reduceMotion ? nil : Animation.snappy }

    private var recentWeeks: [WeekKey] {
        (0..<8).map { app.today.week.adding(weeks: -$0) }
    }

    private func title(_ week: WeekKey) -> String {
        "\(week.label) · \(week.rangeLabel)"
    }

    var body: some View {
        Menu {
            ForEach(recentWeeks, id: \.self) { week in
                Button {
                    withAnimation(weekAnimation) { app.selectedWeek = week }
                } label: {
                    if week == context.week {
                        Label(title(week), systemImage: "checkmark")
                    } else {
                        Text(title(week))
                    }
                }
            }
            Divider()
            Button("Zur aktuellen Woche", systemImage: "calendar") {
                withAnimation(weekAnimation) { app.selectedWeek = app.today.week }
            }
            .disabled(context.week == app.today.week)
        } label: {
            // v17: label colours as colours, like Today's title (TASKS-v16 §2) – the hierarchical `.primary`/
            // `.secondary` took the menu's tint and "KW51" read teal like a link.
            VStack(spacing: 0) {
                HStack(spacing: 3) {
                    Text(context.week.label)
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                    Image(systemName: "chevron.down")
                        .font(.thaliaCaption2.weight(.bold))
                        .foregroundStyle(Color.textSecondary)
                }
                Text(context.week.rangeLabel)
                    .font(.thaliaCaption2)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .tint(Color.primary)
        .accessibilityLabel("\(context.week.label), \(context.week.rangeLabel)")
        .accessibilityHint("Andere Woche wählen")
    }
}

/// R55/R56: the …-menu of the iPhone week – planning the next week, the report, then the usual entries.
private struct WeekMoreMenu: View {
    let context: WeekContext
    let app: AppModel
    /// v18: the same folding `WeekSheet` remembers.
    @AppStorage("week.collapsed") private var collapsedRaw = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The keys of the week's categories, in the sheet's order.
    private var categoryKeys: [String] {
        context.goals.flatMap { context.categories(of: $0) }.map(\.key)
    }

    private var foldedCount: Int {
        let folded: Set<String> = WeekSheet.keys(collapsedRaw)
        return categoryKeys.filter { folded.contains($0) }.count
    }

    /// v18: folds all categories or opens them all again.
    private func foldAll(_ folds: Bool) {
        let keys: Set<String> = Set(categoryKeys)
        var folded: Set<String> = WeekSheet.keys(collapsedRaw)
        if folds {
            folded.formUnion(keys)
        } else {
            folded.subtract(keys)
        }
        let raw: String = WeekSheet.raw(folded)
        withAnimation(reduceMotion ? nil : Animation.snappy) { collapsedRaw = raw }
    }

    var body: some View {
        let next: WeekKey = context.week.adding(weeks: 1)
        let total: Int = categoryKeys.count
        let folded: Int = foldedCount
        Menu {
            Button("\(next.label) planen", systemImage: "sparkles") { app.sheet = .planWeek(next) }
            // Kv12: the planning steps with Claude for the same week (the practice page has neither).
            if !app.isSandbox {
                Button(WeekPlanningEntry.title(next), systemImage: "wand.and.sparkles") { app.sheet = .planWithAI(next) }
                // Kv13: the chat with Claude about the goals and weeks.
                Button("Thalia fragen…", systemImage: "bubble.left.and.text.bubble.right") { app.sheet = .aiChat }
            }
            Button("Bericht", systemImage: "doc.text") { app.sheet = .report(context.week) }
            Button("Wochenkontext bearbeiten…", systemImage: "pencil") { app.sheet = .weekInfo(context.week) }
            if context.hasPlan && total > 0 {
                Divider()
                Button("Alle Kategorien zuklappen", systemImage: "rectangle.compress.vertical") { foldAll(true) }
                    .disabled(folded == total)
                Button("Alle aufklappen", systemImage: "rectangle.expand.vertical") { foldAll(false) }
                    .disabled(folded == 0)
            }
            Divider()
            // v8: past weeks and several weeks as one PDF.
            Button("Vergangene Woche nachtragen…", systemImage: "clock.arrow.circlepath") { app.sheet = .importPast(pastWeek) }
            Button("Mehrere Wochen als PDF…", systemImage: "doc.richtext") { app.sheet = .rangePDF }
            Divider()
            Button("Zuletzt gelöscht", systemImage: "trash") { app.sheet = .trash }
            Divider()
            if !app.isSandbox {
                Button("Thalia-Tour", systemImage: "graduationcap") { app.startTour() }
            }
            Button("Einstellungen", systemImage: "gearshape") { app.sheet = .settings }
        } label: {
            Label("Mehr", systemImage: "ellipsis")
        }
    }

    /// v8: the week shown when it lies in the past, else nil (the window chooses).
    private var pastWeek: WeekKey? {
        context.week < app.today.week ? context.week : nil
    }
}

/// R65: the day an item's title and "Details…" open – the chosen day if it is in this week, else
/// today if it is, else Monday.
func weekDetailDay(_ week: WeekKey, selected: DayKey, today: DayKey) -> DayKey {
    if week.contains(selected) { return selected }
    if week.contains(today) { return today }
    return week.monday
}

/// R16: a tap on a weekly target records for today – only in the current week.
@MainActor
func weekTargetOpener(context: WeekContext, app: AppModel) -> ((MeasureDefinition) -> Void)? {
    guard context.week.contains(context.today) else { return nil }
    let day: DayKey = context.today
    return { measure in
        app.sheet = MarkCell.valueSheet(for: measure, context: context, day: day)
    }
}

/// R8/R42/R90: one weekday above the week – day type (or a small ring once closed), status ("62 %",
/// the score once closed, "–" to come), "5 offen" for past open days and a dot for the day's note.
/// A tap opens the day in Today; the context menu closes it or edits type and note.
/// v13 (W3): today's name in an accent capsule; a closed day shows its score as a small ring (the signature) instead
/// of the seal, the score below it in `metricInline`.
struct WeekDayHeader: View {
    let context: WeekContext
    let day: DayKey
    /// Fixed column width (Mac table); nil fills the strip (iPhone).
    var width: CGFloat?
    @Environment(AppModel.self) private var app
    /// v13: the day's ring grows with the text size like the symbol it replaces.
    @ScaledMetric(relativeTo: .caption) private var ringSize: CGFloat = 18

    private var isToday: Bool { day == context.today }
    private var isClosed: Bool { context.isClosed(day) }
    /// v8: a sick or holiday day – the column is dimmed and shows the type's symbol.
    private var isExcused: Bool { context.isExcused(day) }

    private var note: String {
        context.dayNote(day).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Past days with a plan that are still open and have blank required items.
    private var openCount: Int? {
        guard context.hasPlan, day < context.today, !isClosed, !isExcused else { return nil }
        let count: Int = context.openCount(on: day)
        return count > 0 ? count : nil
    }

    /// v13 (W3): a closed day that counts shows its ring; sick and holiday days keep their type's symbol.
    private var showsRing: Bool { isClosed && !isExcused }

    /// The day's score as a share of the ring (empty without a score).
    private var dayProgress: Double {
        let score: Double = context.score.days[day]?.score ?? 0
        return score / 10
    }

    /// The ring: 18 pt in the iPhone strip, at most 16 pt in the Mac's narrow column.
    private var ringDiameter: CGFloat {
        width == nil ? ringSize : min(ringSize, 16)
    }

    private var symbol: String { DayTypes.symbol(for: context.dayType(day)) }

    private var title: String {
        width == nil ? day.weekday.short : "\(day.weekday.short) \(day.day)."
    }

    /// v18 (WP16): 11 pt on the Mac (`thaliaCaption`), the system sizes on iPhone and iPad.
    private var titleFont: Font {
        width == nil ? Font.badgeLabel : Font.thaliaCaption.weight(.semibold)
    }

    /// v13 (W3): white on the accent capsule today (≥ 5.7:1, `accentFill`).
    private var titleColor: Color {
        if isToday { return Color.white }
        return width == nil ? Color.textSecondary : Color.primary
    }

    private var titleFill: Color { isToday ? Color.accentFill : Color.clear }

    private var titlePadding: CGFloat { isToday ? Space.xs + 1 : 0 }

    /// v13 (W3): the closed day's score as a number (`metricInline`), every other state small and grey.
    private var statusFont: Font { showsRing ? .metricInline : .badgeLabel }

    private var statusColor: Color { showsRing ? Color.primary : Color.textSecondary }

    private var maxWidth: CGFloat? {
        width == nil ? .infinity : nil
    }

    /// v12 (W2): a sick or holiday day on the inset surface. v13 (W3): today is the accent capsule on its name.
    private var cellFill: Color {
        isExcused ? Color.surfaceInset : Color.clear
    }

    private var spokenText: String {
        var parts: [String] = [context.dayStatusAccessibility(day)]
        let type: String = context.dayType(day)
        if !type.isEmpty && !isExcused { parts.append(type) }
        if let openCount { parts.append("\(openCount) offen") }
        if !note.isEmpty { parts.append("Besonderheit: \(note)") }
        return parts.joined(separator: ", ")
    }

    private var tooltip: String {
        var base: String = "\(day.longLabel) in Heute öffnen"
        if isExcused { base += "\n" + DayTypes.excusedHint }
        return note.isEmpty ? base : "\(base)\nBesonderheit: \(note)"
    }

    private var closeTitle: String {
        isClosed ? "Abschluss ansehen…" : "Tag abschließen…"
    }

    var body: some View {
        Button(action: openInToday) {
            label
        }
        // v17: a day gives a little under the finger.
        .buttonStyle(.thaliaPress(scale: 0.92))
        .help(tooltip)
        .contextMenu {
            if day <= context.today {
                Button(closeTitle, systemImage: "moon.stars") { app.sheet = .closeDay(day) }
            }
            DayTypeMenu(app: app, day: day, current: context.dayType(day))
            Button("Tagestyp und Besonderheit…", systemImage: "calendar") { app.sheet = .dayInfo(day) }
            // Kv11: a note for the day right from the week.
            Button("Notiz zum Tag…", systemImage: "note.text") { app.sheet = .note(nil, day) }
        }
        .accessibilityLabel(spokenText)
        .accessibilityHint("Öffnet den Tag in Heute")
    }

    /// R42: the day in Today.
    private func openInToday() {
        app.selectedDay = day
        app.tab = .today
        app.sidebar = .today
    }

    private var label: some View {
        VStack(spacing: 2) {
            Text(title)
                .font(titleFont)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(titleColor)
                .padding(.horizontal, titlePadding)
                .padding(.vertical, Space.xxs)
                .background(titleFill, in: .capsule)
            indicator
                .frame(height: ringDiameter)
            Text(context.dayStatusText(day))
                .font(statusFont)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(statusColor)
                .thaliaNumber()
            if let openCount {
                Text("\(openCount) offen")
                    .font(.badgeLabel)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(StatusTint(kind: .behind).color)
            }
        }
        .frame(maxWidth: maxWidth)
        .frame(width: width)
        .padding(.vertical, 5)
        .background(cellFill, in: .rect(cornerRadius: Radius.control, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if !note.isEmpty {
                Circle()
                    .fill(Brand.accent)
                    .frame(width: 5, height: 5)
                    .padding(4)
            }
        }
        .contentShape(.rect)
    }

    /// v13 (W3): the closed day's ring in the accent, else the day type's symbol.
    @ViewBuilder
    private var indicator: some View {
        if showsRing {
            ProgressRing(progress: dayProgress, tint: Brand.accent, lineWidth: 2.5)
                .frame(width: ringDiameter, height: ringDiameter)
        } else {
            Image(systemName: symbol)
                .font(.thaliaCaption)
                .foregroundStyle(Color.textSecondary)
        }
    }
}

/// R85: the daily measurements of a category that have a number or a time (no texts).
enum WeekValues {
    static func measures(in category: TrackCategory, context: WeekContext) -> [MeasureDefinition] {
        context.measures.filter { measure in
            guard measure.categoryKey == category.key, let record = measure.record else { return false }
            return record.period == .day && !record.isText
        }
    }

    /// "70,5 kg", "23:10", "·" without a value.
    static func text(_ value: Double?, measure: MeasureDefinition) -> String {
        guard let value else { return "·" }
        return Format.measure(value, unit: measure.unit)
    }

    /// Green met, red missed; without a target plain, without a value grey.
    static func color(_ value: Double?, measure: MeasureDefinition) -> Color {
        guard value != nil else { return .secondary }
        guard let record = measure.record, let met = Measures.isMet(record, value: value) else { return .primary }
        return met ? Color.statusGreen : Color.statusRed
    }

    static func spoken(_ value: Double?, measure: MeasureDefinition) -> String {
        guard let value else { return "kein Wert" }
        let shown: String = Format.measure(value, unit: measure.unit)
        guard let record = measure.record, let met = Measures.isMet(record, value: value) else { return shown }
        return met ? "\(shown), erfüllt" : "\(shown), nicht erreicht"
    }
}

/// v18 (WP16): a stable key for the sheet a cell opens – its `id`, except a power-hour draft, which gets a new id each
/// time. Two cells with the same key open the same thing.
enum WeekCellSheetKey {
    static func of(_ sheet: AppSheet?) -> String? {
        guard let sheet else { return nil }
        if case .work(let draft) = sheet {
            return "work-\(draft.day.string)-\(draft.categoryKey)"
        }
        return sheet.id
    }
}

/// v18 (WP16): what one value cell shows – plain values the row reads from the week, so after a change only the cells
/// whose values changed draw again (`.equatable()`).
struct WeekValueCellState: Equatable {
    /// "70,5 kg", "23:10", "·".
    var text: String
    /// Green met, red missed, plain without a target, grey without a value.
    var tint: Color
    /// The measurement is due that day – the cell sits on the card surface.
    var applies: Bool
    /// The tooltip ("Gewicht · Mo, 16. Nov.").
    var help: String
    /// What VoiceOver reads.
    var spoken: String
    /// Which sheet a tap opens (`WeekCellSheetKey`).
    var sheetKey: String
}

/// R85: one day's value of a measurement; a tap records it for that day. v18 (WP16): only plain values (`state`), never
/// the week – equal cells are skipped when the week changes.
struct WeekValueCell: View, Equatable {
    let state: WeekValueCellState
    /// The sheet a tap opens (named by `state.sheetKey`).
    let sheet: AppSheet
    let width: CGFloat
    @Environment(AppModel.self) private var app

    static func == (lhs: WeekValueCell, rhs: WeekValueCell) -> Bool {
        lhs.state == rhs.state && lhs.width == rhs.width
    }

    var body: some View {
        Button(action: openSheet) {
            Text(state.text)
                .font(.system(.caption2, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(state.tint)
                .frame(width: width, height: 26)
                .background(state.applies ? Color.cardBackground : Color.clear, in: .rect(cornerRadius: Radius.cell, style: .continuous))
                .contentShape(.rect)
        }
        // v17: a value cell gives a little under the finger.
        .buttonStyle(.thaliaPress(scale: 0.9))
        .help(state.help)
        .accessibilityLabel(state.spoken)
    }

    private func openSheet() {
        app.sheet = sheet
    }
}

extension WeekValueCell {
    /// Reads the cell's values from the week; the cell keeps only them.
    init(context: WeekContext, measure: MeasureDefinition, day: DayKey, width: CGFloat) {
        let value: Double? = context.dayValue(measure, on: day)
        let sheet: AppSheet = MarkCell.valueSheet(for: measure, context: context, day: day)
        self.sheet = sheet
        self.width = width
        self.state = WeekValueCellState(
            text: WeekValues.text(value, measure: measure),
            tint: WeekValues.color(value, measure: measure),
            applies: context.applies(measure, on: day),
            help: WeekValueCell.helpText(context: context, measure: measure, day: day),
            spoken: "\(day.weekday.name), \(measure.title): \(WeekValues.spoken(value, measure: measure))",
            sheetKey: WeekCellSheetKey.of(sheet) ?? ""
        )
    }

    /// "Gewicht · Mo, 16. Nov."; v11 P6.14: on the Mac with "Wert aus Health auf dem iPhone" where only the iPhone
    /// has the value.
    static func helpText(context: WeekContext, measure: MeasureDefinition, day: DayKey) -> String {
        let base: String = "\(measure.title) · \(day.shortLabel)"
        guard context.isHealthElsewhere(measure, on: day) else { return base }
        return base + "\n" + WeekContext.healthElsewhereHint
    }
}

/// R85: a measurement's values Mo–So under its category (iPhone).
struct WeekValueRow: View {
    let context: WeekContext
    let measure: MeasureDefinition

    var body: some View {
        HStack(spacing: 3) {
            VStack(alignment: .leading, spacing: 1) {
                Text(measure.title)
                    .font(.subheadline)
                    .lineLimit(2)
                if let target = measure.record?.target {
                    Text("Ziel \(target.label)")
                        .font(.thaliaCaption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(context.week.days, id: \.self) { day in
                WeekValueCell(context: context, measure: measure, day: day, width: 30)
                    .equatable()
            }
        }
    }
}

/// Mo–So above the cells, with the category's score per day.
struct DayHeaderRow: View {
    let context: WeekContext
    let categoryKey: String
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        HStack(spacing: 3) {
            Text("Tag")
                .font(.thaliaCaption2)
                .foregroundStyle(Color.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(context.week.days, id: \.self) { day in
                let entry = context.score.category(categoryKey, on: day)
                VStack(spacing: 0) {
                    Text(day.weekday.short)
                        .font(.thaliaCaption2.weight(.semibold))
                        .foregroundStyle(day == context.today ? Brand.accent : Color.textSecondary)
                    if context.isExcused(day) {
                        // v8: sick / holiday – the column doesn't count.
                        Image(systemName: DayTypes.symbol(for: context.dayType(day)))
                            .font(.thaliaCaption2)
                            .foregroundStyle(Color.textSecondary)
                    } else {
                        Text(entry.score.map { Format.score($0) } ?? "·")
                            .font(.system(.caption2, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(entry.knockedOut ? StatusTint(kind: .behind).color : Color.textSecondary)
                            // v18: "Ohne Farbe unterscheiden" – the zero rule also shows its symbol, not only the orange.
                            .overlay(alignment: .topTrailing) {
                                StatusSymbolMark(symbol: "exclamationmark.octagon", color: StatusTint(kind: .behind).color,
                                                 isShown: differentiateWithoutColor && entry.knockedOut)
                                    .offset(x: 6)
                            }
                    }
                }
                .frame(width: 30)
                .background(columnFill(day), in: .rect(cornerRadius: 5, style: .continuous))
            }
        }
        .accessibilityHidden(true)
    }

    /// v8: sick and holiday days grey – the column doesn't count.
    private func columnFill(_ day: DayKey) -> Color {
        context.isExcused(day) ? Color.secondary.opacity(0.12) : Color.clear
    }
}

/// One item: title, kind and seven cells (iPhone).
struct WeekItemRow: View {
    let context: WeekContext
    let item: PlanItem
    /// R65: the day the title and "Details…" open.
    let detailDay: DayKey
    @Environment(AppModel.self) private var app
    @State private var confirmsDelete = false

    var body: some View {
        HStack(spacing: 3) {
            // v18: a real button – Full Keyboard Access and VoiceOver can press it (was a tap gesture).
            Button {
                app.sheet = .item(item, detailDay)
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.subheadline)
                        .lineLimit(2)
                    meta
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet die Details")
            ForEach(context.week.days, id: \.self) { day in
                WeekMarkCell(context: context, item: item, day: day)
                    .equatable()
                    .frame(width: 30, height: 30)
            }
        }
        .contextMenu {
            WeekItemMenu(app: app, item: item, detailDay: detailDay, confirmsDelete: $confirmsDelete)
        }
        .weekItemDeleteDialog(item, isPresented: $confirmsDelete, app: app)
    }

    /// "2/3×"; v8: "2/3× · ½ krank".
    private var quotaLabel: String {
        context.quotaText(item) ?? ""
    }

    /// R64: the same short label as Today and the PDF; quota and progress of the week.
    @ViewBuilder
    private var meta: some View {
        let kind: String? = context.kindLabel(item)
        let quota: (done: Int, target: Int)? = context.quotaProgress(item)
        let progress: Double? = context.progress(item)
        if item.isKnockout || kind != nil || quota != nil || progress != nil {
            HStack(spacing: 4) {
                if item.isKnockout {
                    Image(systemName: "exclamationmark.octagon").foregroundStyle(Color.statusOrange)
                }
                KindBadge(text: kind)
                if let quota {
                    Text(quotaLabel)
                        .monospacedDigit()
                        .foregroundStyle(quota.done >= quota.target ? Color.statusGreen : Color.secondary)
                } else if let progress {
                    Text("\(percent(progress)) %")
                        .monospacedDigit()
                        .foregroundStyle(progress >= 1 ? Color.statusGreen : Color.secondary)
                }
            }
            .font(.thaliaCaption2)
        }
    }
}

/// v18 (WP16): what one mark cell shows – plain values the row reads from the week, so after a change only the cells
/// whose values changed draw again (`.equatable()`), not all seven cells of every row.
struct WeekMarkCellState: Equatable {
    var mark: Mark?
    /// Planned that day (not optional).
    var applies: Bool
    var isToday: Bool
    var suggestion: Mark?
    /// The marks the item allows that day.
    var options: [Mark]
    var hasNote: Bool
    /// v8: a mark kept from before the day became sick or holiday.
    var dimmedMark: Mark?
    /// v8: "Krank" / "Urlaub" where the item was planned.
    var excusedName: String?
    /// The tooltip ("Mi, 18. Nov. · Erledigt").
    var help: String
    /// R66: read before the mark ("Mittwoch, Fahrrad fahren").
    var accessibilityPrefix: String
    /// Which value an automatic item opens (`WeekCellSheetKey`); nil for items marked by hand.
    var sheetKey: String?
}

extension WeekMarkCellState {
    /// "Mi, 18. Nov. · Erledigt".
    static func helpText(_ mark: Mark?, item: PlanItem, day: DayKey) -> String {
        let word: String = mark?.label(progress: item.schedule == .progress) ?? "Nicht erfasst"
        return "\(day.shortLabel) · \(word)"
    }

    /// Reads one item's day from the week.
    init(context: WeekContext, item: PlanItem, day: DayKey, valueSheet: AppSheet?) {
        let mark: Mark? = context.mark(item, on: day)
        let planned: Bool = item.days.contains(day.weekday)
        let excused: Bool = context.isExcused(day)
        self.mark = mark
        self.applies = planned && item.schedule != .optional
        self.isToday = day == context.today
        self.suggestion = context.suggestion(item, on: day)
        self.options = context.options(item, on: day)
        self.hasNote = !context.markNote(item, on: day).isEmpty
        self.dimmedMark = context.excusedMark(item, on: day)
        // v8: "Krank" / "Urlaub" on a sick or holiday day where the item was planned.
        if excused && planned {
            self.excusedName = context.excusedName(day)
        } else {
            self.excusedName = nil
        }
        // "Mi, 18. Nov. · Erledigt"; v8: "Fr, 20. Nov. · Krank – zählt nicht".
        if excused {
            self.help = "\(day.shortLabel) · \(context.excusedName(day)) – zählt nicht"
        } else {
            self.help = WeekMarkCellState.helpText(mark, item: item, day: day)
        }
        self.accessibilityPrefix = "\(day.weekday.name), \(item.title)"
        self.sheetKey = WeekCellSheetKey.of(valueSheet)
    }
}

/// R9/R63/R65/R66: one item on one day – the same rules in the iPhone week and the Mac table.
/// Free days and automatic items can't be marked; an automatic item opens its value instead.
/// v18 (WP16): only plain values (`state`), never the week – equal cells are skipped when the week changes. In the Mac
/// and iPad table a click also puts the keyboard cursor on the cell (`position`, `onSelect`).
struct WeekMarkCell: View, Equatable {
    let item: PlanItem
    let day: DayKey
    let state: WeekMarkCellState
    /// The sheet a tap on an automatic item opens (named by `state.sheetKey`).
    let valueSheet: AppSheet?
    /// v18 (WP16): the table's keyboard cursor stands here.
    var isCursor = false
    /// v18 (WP16): the cell's place in the table (nil in the iPhone week).
    var position: WeekCursor? = nil
    /// v18 (WP16): a click hands the cell's place to the table.
    var onSelect: ((WeekCursor) -> Void)? = nil
    @Environment(AppModel.self) private var app

    /// "Mi, 18. Nov. · Erledigt".
    static func helpText(_ mark: Mark?, item: PlanItem, day: DayKey) -> String {
        WeekMarkCellState.helpText(mark, item: item, day: day)
    }

    static func == (lhs: WeekMarkCell, rhs: WeekMarkCell) -> Bool {
        guard lhs.item === rhs.item, lhs.day == rhs.day else { return false }
        return lhs.state == rhs.state && lhs.isCursor == rhs.isCursor && lhs.position == rhs.position
    }

    var body: some View {
        MarkCell(
            mark: state.mark,
            applies: state.applies,
            isToday: state.isToday,
            suggestion: state.suggestion,
            options: state.options,
            hasNote: state.hasNote,
            accessibilityPrefix: state.accessibilityPrefix,
            help: state.help,
            onOpenValue: valueOpener,
            // Kv11: straight to the note, without the details around it.
            onAddNote: addNote,
            dimmedMark: state.dimmedMark,
            excusedName: state.excusedName,
            isCursor: isCursor,
            onSet: setMark
        )
    }

    /// v18 (WP16): the table's cursor follows the click.
    private func select() {
        guard let position, let onSelect else { return }
        onSelect(position)
    }

    private func setMark(_ mark: Mark?) {
        select()
        app.setMark(mark, item: item, day: day)
    }

    private func addNote() {
        select()
        app.sheet = .quickNote(.item(item, day))
    }

    private func openValue(_ sheet: AppSheet) {
        select()
        app.sheet = sheet
    }

    private var valueOpener: (() -> Void)? {
        guard let sheet = valueSheet else { return nil }
        return { openValue(sheet) }
    }
}

extension WeekMarkCell {
    /// Reads the cell's values from the week; the cell keeps only them.
    init(context: WeekContext, item: PlanItem, day: DayKey, isCursor: Bool = false, position: WeekCursor? = nil,
         onSelect: ((WeekCursor) -> Void)? = nil) {
        let sheet: AppSheet? = MarkCell.valueSheet(for: item, context: context, day: day)
        self.item = item
        self.day = day
        self.valueSheet = sheet
        self.state = WeekMarkCellState(context: context, item: item, day: day, valueSheet: sheet)
        self.isCursor = isCursor
        self.position = position
        self.onSelect = onSelect
    }
}

/// R63: the context menu of an item in the week (iPhone and Mac). `app` is passed in, so the menu
/// doesn't depend on the environment reaching it.
struct WeekItemMenu: View {
    let app: AppModel
    let item: PlanItem
    let detailDay: DayKey
    @Binding var confirmsDelete: Bool

    var body: some View {
        // Kv11: a quick note for the day in view (today in the current week).
        Button("Notiz…", systemImage: "note.text") { app.sheet = .quickNote(.item(item, detailDay)) }
        Button("Bearbeiten…", systemImage: "pencil") { app.sheet = .editItem(item) }
        Button("Details…", systemImage: "info.circle") { app.sheet = .item(item, detailDay) }
        if item.isSecondary {
            Button("Doch wichtig", systemImage: "star") { app.store.setSecondary(item, false) }
        } else {
            Button("Als Nebensache", systemImage: "square.stack") { app.store.setSecondary(item, true) }
        }
        Divider()
        Button("Löschen…", systemImage: "trash", role: .destructive) { confirmsDelete = true }
    }
}

extension View {
    /// R63: deleting an item asks whether it should stay away in later weeks, too.
    @MainActor
    func weekItemDeleteDialog(_ item: PlanItem, isPresented: Binding<Bool>, app: AppModel) -> some View {
        confirmationDialog("„\(item.title)“ löschen?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Löschen – auch künftig weglassen", role: .destructive) { app.trash([item], carryOver: true) }
            Button("Nur diese Woche löschen", role: .destructive) { app.trash([item], carryOver: false) }
        } message: {
            Text("Der nächste Planungs-Prompt sagt der KI, ob der Punkt dauerhaft wegfällt.")
        }
    }
}
