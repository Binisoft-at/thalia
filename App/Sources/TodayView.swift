import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore

/// "Heute": one page per category – mark items with one tap, type values right where they are,
/// see how much of the day is filled in. Details sit behind ⓘ, the day overview opens on tap, the
/// day score appears once the day is closed. iPhone: pager; iPad (wide) and Mac: list + page.
struct TodayView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let _ = diagBody("TodayView")
        WeekReader(week: app.selectedDay.week, today: app.today) { context in
            let _ = diagBody("TodayContent")
            TodayContent(context: context)
        }
    }
}

/// 0.62 → 62
func percent(_ fill: Double) -> Int {
    let scaled: Double = fill * 100
    return Int(scaled.rounded())
}

/// Bedingte Punkte zuerst abfragen (U12.9) – a device setting.
enum TodaySettings {
    static let askConditionalsKey = "today.askConditionals"
    /// v15 (TASKS-v15 §1): the hints above the pages ("Besonderheit", "Arbeitsfreier Tag") folded to one line – a device
    /// setting for every category and day.
    static let hintsCollapsedKey = "today.hintsCollapsed"
    /// v18: an answered item folds into one line (title and its mark as a pill) – a device setting, on by default.
    /// The head's ⋯ turns it off ("Bewertete aufklappen").
    static let foldAnsweredKey = "today.foldAnswered"
}

extension WeekContext {
    /// Categories with something to mark, enter or show on a day, in plan order (free days: only
    /// what fits such a day, V11).
    func todayCategories(_ day: DayKey) -> [TrackCategory] {
        categories.filter { category in
            items.contains { $0.categoryKey == category.key && applies($0, on: day) }
                || measures.contains { $0.categoryKey == category.key && applies($0, on: day) }
                || work.contains { $0.categoryKey == category.key && $0.dayKey == day.string }
                || derivedWork(on: day).contains { $0.categoryKey == category.key }
        }
    }

    func items(in category: TrackCategory, on day: DayKey) -> [PlanItem] {
        items.filter { $0.categoryKey == category.key && applies($0, on: day) }
    }

    /// Weekly targets of a category (V2): progress items with their measurement, and weekly
    /// measurements with a target that no progress item covers.
    func weeklyGoals(categoryKey: String, on day: DayKey) -> [WeeklyGoal] {
        var goals: [WeeklyGoal] = []
        var covered: Set<String> = []
        for item in items where item.categoryKey == categoryKey && item.schedule == .progress {
            guard let measure = measure(code: item.measureCode) else { continue }
            goals.append(WeeklyGoal(measure: measure, item: item))
            covered.insert(measure.code)
        }
        for measure in measures where measure.categoryKey == categoryKey && !covered.contains(measure.code) {
            guard let record = self.record(measure), record.period == .week, record.target != nil, applies(measure, on: day) else { continue }
            goals.append(WeeklyGoal(measure: measure, item: nil))
        }
        return goals
    }

    /// A category's daily measurements, grouped by how they are filled in (U13); weekly goals and
    /// secondary ones are shown elsewhere.
    func measureGroups(categoryKey: String, on day: DayKey, secondary: Bool = false) -> [(group: MeasureGroup, measures: [MeasureDefinition])] {
        let weekly = Set(weeklyGoals(categoryKey: categoryKey, on: day).map(\.measure.code))
        let list = measures.filter {
            $0.categoryKey == categoryKey && applies($0, on: day) && !weekly.contains($0.code) && $0.isSecondary == secondary
        }
        let grouped = Dictionary(grouping: list) { measure in self.record(measure).map { MeasureGroup($0) } ?? .count }
        return grouped.keys.sorted().map { ($0, grouped[$0] ?? []) }
    }

    /// Conditional items of the day nobody has answered yet.
    func unansweredConditionals(on day: DayKey) -> [PlanItem] {
        openConditionals(on: day)
    }

    /// Items one tap can set (V4): visible, tickable, not derived.
    func tickable(_ items: [PlanItem], on day: DayKey) -> [PlanItem] {
        items.filter { !options($0, on: day).isEmpty && !isDerived($0) }
    }

    /// The first category that still has something blank – where Today opens; with nothing open
    /// "Abschluss und Notizen" (R6).
    func firstOpenPage(_ day: DayKey) -> TodayPage {
        let pages = todayCategories(day)
        if let open = pages.first(where: { score.category($0.key, on: day).blank > 0 }) { return .category(open.key) }
        return .day
    }

    /// Today's pages in order: the categories, then "Abschluss und Notizen" (R35).
    func todayPageOrder(_ day: DayKey) -> [TodayPage] {
        todayCategories(day).map { TodayPage.category($0.key) } + [TodayPage.day]
    }
}

/// A weekly target on a category page: the measurement and, if any, the progress item it drives.
struct WeeklyGoal: Identifiable {
    let measure: MeasureDefinition
    let item: PlanItem?
    var id: String { measure.code }
}

struct TodayContent: View {
    let context: WeekContext

    @Environment(AppModel.self) private var app
    @Environment(HealthService.self) private var health
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    /// v16 (TASKS-v16 §2): "Alle Kategorien" – the button sits in the iPhone's title bar, the sheet on the pager.
    @State private var showsCategoryPicker = false
    /// v19 (owner, 23 Dec.): counts the ends of a page visit – another page, another tab, Thalia in the background.
    /// Rows answered during a visit stay open until it ends (`ItemMarkRow.foldAfterAnswer`).
    @State private var visit = 0
    @Environment(\.scenePhase) private var scenePhase

    private var day: DayKey { app.selectedDay }

    private var usesSplit: Bool {
        #if os(macOS)
        true
        #else
        sizeClass == .regular
        #endif
    }

    /// R6: reads only the stored page – the start page is chosen once per day (`choosePage`), so
    /// ticking an item never moves the page. Until then the first category stands in.
    private func page(_ pages: [TrackCategory]) -> Binding<TodayPage> {
        let model: AppModel = app
        let fallback: TodayPage = pages.first.map { TodayPage.category($0.key) } ?? .day
        return Binding(get: { model.todayPage ?? fallback },
                       set: { model.todayPage = $0 })
    }

    /// iPhone/iPad: "Heute" or the weekday (the title menu shows the date); Mac: the short date "Di, 24. Nov."
    /// (v12 §4, instead of R60's long date – "Heute" moves into the subtitle).
    private var title: String {
        #if os(macOS)
        day.shortLabel
        #else
        day == app.today ? "Heute" : day.weekday.name
        #endif
    }

    var body: some View {
        // v11 P2.12: the day's categories once per body – the layouts, the start page and its check share them.
        let pages: [TrackCategory] = context.todayCategories(day)
        Group {
            if !context.hasPlan {
                List {
                    if day == app.today {
                        Section {
                            // v11 P5.1: Tue–Sun yesterday is in this week – no reader of its own.
                            YesterdayBanner(today: app.today, context: context)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                        }
                    }
                    if context.isArchiveWeek, context.week < app.today.week {
                        // v9: a day of a past week from old records – its scores and grades, not "Noch kein Plan".
                        Section { ArchiveDayNotice(context: context, day: day) }
                    } else {
                        Section { NoPlanView(week: context.week) }
                    }
                    DayPageSections(context: context, day: day, showsMeasures: true)
                }
                .compactListSections()
            } else if usesSplit {
                TodaySplit(context: context, day: day, pages: pages, page: page(pages))
            } else {
                TodayPager(context: context, day: day, pages: pages, page: page(pages), showsPicker: $showsCategoryPicker)
            }
        }
        // v19: rows answered on a page fold once the page is left, never under the finger.
        .environment(\.todayVisit, visit)
        .onChange(of: app.todayPage) { _, _ in visit += 1 }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { visit += 1 }
        }
        .onDisappear { visit += 1 }
        // v18: the paper canvas behind every Today layout, when "Papier" is on (off: nothing changes).
        .thaliaCanvas()
        .navigationTitle(title)
        .inlineNavigationTitle()
        .todayTitleMenu(context: context, day: day, today: app.today)
        .toolbar {
            TodayToolbar(context: context, day: day, usesSplit: usesSplit,
                         showsCategoryPicker: context.hasPlan && !usesSplit ? $showsCategoryPicker : nil)
        }
        .onChange(of: day) { _, new in
            if app.todayPageDay != new { app.todayPage = nil }
            app.todayPageDay = nil
        }
        .onChange(of: pages.map(\.key)) { _, _ in choosePage() }
        .task(id: day) {
            choosePage()
            await health.load(day: day, measures: context.measures.compactMap(\.record))
        }
        // Apple Health again whenever Thalia comes to the front: steps, water and sleep change
        // during the day, and a suggestion read at 7:00 must not be adopted at 21:00.
        .onChange(of: app.activationTick) { _, _ in
            Task { await health.load(day: day, measures: context.measures.compactMap(\.record)) }
        }
    }

    /// R6: the start page once per day – the first category with something open, else "Abschluss &
    /// Notizen"; again only when the stored page is gone (e.g. the day type changed). Also tells the
    /// app the page order for ⌥⌘↓ / ⌥⌘↑ (R35).
    private func choosePage() {
        // The week's data may still be the previous week's for a moment after a jump.
        guard context.week == day.week else { return }
        let order: [TodayPage] = context.todayPageOrder(day)
        if app.todayPageOrder != order { app.todayPageOrder = order }
        if let current = app.todayPage, order.contains(current) { return }
        app.todayPage = context.firstOpenPage(day)
    }
}

/// The days of the week, other weeks, back to today and the day's type and note – the title menu
/// on iPhone (R38), the window title on the Mac (R60) and the iPad's list head.
struct TodayDayMenu: View {
    let context: WeekContext
    let day: DayKey
    @Environment(AppModel.self) private var app

    private func dayTitle(_ other: DayKey) -> String {
        other == app.today ? other.shortLabel + " · heute" : other.shortLabel
    }

    private func daySymbol(_ other: DayKey) -> String {
        if other == day { return "checkmark" }
        return context.isClosed(other) ? "checkmark.seal.fill" : "circle"
    }

    var body: some View {
        ForEach(context.week.days, id: \.self) { other in
            Button {
                app.selectedDay = other
            } label: {
                Label(dayTitle(other), systemImage: daySymbol(other))
            }
        }
        Divider()
        Button("Vorige Woche", systemImage: "chevron.left") { app.selectedDay = day.adding(days: -7) }
        Button("Nächste Woche", systemImage: "chevron.right") { app.selectedDay = day.adding(days: 7) }
        Button("Zu heute", systemImage: "sun.max") { app.goToToday() }
            .disabled(day == app.today)
        Divider()
        // v8: Krank / Urlaub in one step (they're on top).
        DayTypeMenu(app: app, day: day, current: context.dayType(day))
        Button("Tagestyp und Besonderheit…", systemImage: "calendar.badge.clock") { app.sheet = .dayInfo(day) }
    }
}

/// "16. Nov." – the short date without the weekday.
func todayDateText(_ day: DayKey) -> String {
    let label: String = day.shortLabel
    guard let range = label.range(of: ", ") else { return label }
    return String(label[range.upperBound...])
}

/// "16. Nov. · KW47 · Arbeitstag" (R38).
func todayDateLine(_ context: WeekContext, day: DayKey) -> String {
    var parts: [String] = [todayDateText(day), day.week.label]
    let type: String = context.dayType(day)
    if !type.isEmpty { parts.append(type) }
    return parts.joined(separator: " · ")
}

extension View {
    /// Mac: the day menu on the window title ("Zu heute" lives there and in Gehe zu, ⌘T) and "Heute · KW47 ·
    /// Arbeitstag" below it (R60, v12 §4). iPhone/iPad have their own title menu (R38).
    @ViewBuilder
    func todayTitleMenu(context: WeekContext, day: DayKey, today: DayKey) -> some View {
        #if os(macOS)
        self
            .navigationSubtitle(macSubtitle(context, day: day, today: today))
            .toolbarTitleMenu { TodayDayMenu(context: context, day: day) }
        #else
        self
        #endif
    }
}

#if os(macOS)
/// "Heute · KW47 · Arbeitstag" on today, else "KW47 · Arbeitstag".
private func macSubtitle(_ context: WeekContext, day: DayKey, today: DayKey) -> String {
    var parts: [String] = []
    if day == today { parts.append("Heute") }
    parts.append(day.week.label)
    let type: String = context.dayType(day)
    if !type.isEmpty { parts.append(type) }
    return parts.joined(separator: " · ")
}
#endif

// MARK: Layouts

/// iPhone: the date sits in the title bar (R38); yesterday's banner, category chips, the day's note,
/// then one page per category (swipe or tap a chip).
/// v16 (TASKS-v16 §1): one canvas – the grouped background runs behind the title bar, the chips, the hints and the
/// pages (before, the head stood on white above the grey list). Everything outside the cards starts on the cards' edge
/// (16 pt); the pages run on beneath the bottom accessory and the tab bar and keep that much room at their end, the
/// top edge fades the content softly as it scrolls away under the chips.
private struct TodayPager: View {
    let context: WeekContext
    let day: DayKey
    let pages: [TrackCategory]
    @Binding var page: TodayPage
    @Binding var showsPicker: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// v16: how far the tab bar and the bottom accessory reach into the pages.
    @State private var bottomInset: CGFloat = 0
    /// v18: "Papier" on (`ThaliaCanvas`) – the pager's own background and its fade take the paper, else the grey
    /// above it would cover the canvas.
    @AppStorage("appearance.paper") private var paper = true

    /// v18: the pager's background – the paper when it is on, else the grouped background as before.
    private var canvasColor: Color {
        paper ? Color.paper : Color.surfaceBackground
    }

    var body: some View {
        VStack(spacing: 0) {
            if day == app.today {
                YesterdayBanner(today: app.today, context: context)
                    .padding(.horizontal, Space.l)
                    .padding(.bottom, Space.s)
            }
            CategoryChips(context: context, day: day, pages: pages, page: $page)
            TodayDayHints(context: context, day: day,
                          insets: EdgeInsets(top: Space.m, leading: Space.l, bottom: 0, trailing: Space.l))
            #if os(iOS)
            pager
                .padding(.top, Space.xs)
            #endif
        }
        .padding(.top, Space.xs)
        .background(canvasColor.ignoresSafeArea())
        .sheet(isPresented: $showsPicker) {
            CategoryPicker(context: context, day: day, pages: pages, page: $page)
                .toastHost(app)
                .presentationDetents([.medium, .large])
        }
    }

    #if os(iOS)
    private var pager: some View {
        TabView(selection: $page) {
            ForEach(Array(pages.enumerated()), id: \.element.key) { index, category in
                CategoryPage(context: context, category: category, day: day,
                             next: index + 1 < pages.count ? pages[index + 1] : nil, page: $page)
                    .tag(TodayPage.category(category.key))
            }
            DayPage(context: context, day: day)
                .tag(TodayPage.day)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .animation(reduceMotion ? nil : Animation.snappy, value: page)
        .environment(\.todayPageBottomInset, bottomInset)
        .overlay(alignment: .top) {
            // v16: content fades out under the chips instead of being cut at a hard line.
            LinearGradient(colors: [canvasColor, canvasColor.opacity(0)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: TodayPageLayout.fade)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.safeAreaInsets.bottom
        } action: { inset in
            if abs(bottomInset - inset) >= 1 { bottomInset = inset }
        }
    }
    #endif
}

/// v16 (TASKS-v16 §1): the shared measures of the iPhone's Today pages.
enum TodayPageLayout {
    /// The soft edge under the chips.
    static let fade: CGFloat = 10
    /// Room above a page's first element – a little more than the fade, so nothing starts faded.
    static let top: CGFloat = 14
}

/// v16: how far the tab bar and the bottom accessory reach into a Today page that runs beneath them (iPhone); 0 where
/// the page ends above them (iPad, Mac).
private struct TodayPageBottomInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var todayPageBottomInset: CGFloat {
        get { self[TodayPageBottomInsetKey.self] }
        set { self[TodayPageBottomInsetKey.self] = newValue }
    }
}

/// v19: the Today page visit an item row belongs to (`TodayContent.visit`); 0 outside Today ("Tage nachtragen" folds
/// its rows when the sheet opens again).
private struct TodayVisitKey: EnvironmentKey {
    static let defaultValue: Int = 0
}

extension EnvironmentValues {
    var todayVisit: Int {
        get { self[TodayVisitKey.self] }
        set { self[TodayVisitKey.self] = newValue }
    }
}

extension View {
    /// v16: the room a Today page keeps at its top (iPhone) and at its end beneath the bars – the system's own where
    /// the page doesn't run beneath them (`nil` keeps the list's default margin).
    func todayPageMargins(bottomInset: CGFloat) -> some View {
        #if os(iOS)
        let bottom: CGFloat? = bottomInset > 0 ? bottomInset + Space.l : nil
        let indicators: CGFloat? = bottomInset > 0 ? bottomInset : nil
        return self
            .contentMargins(.top, TodayPageLayout.top, for: .scrollContent)
            .contentMargins(.bottom, bottom, for: .scrollContent)
            .contentMargins(.bottom, indicators, for: .scrollIndicators)
        #else
        return self.contentMargins(.top, 4, for: .scrollContent)
        #endif
    }
}

/// iPad (wide) and Mac: categories on the left, the page on the right, "Heute im Blick" as the right
/// column (R59). Mac: the list can be dragged between 220 and 340 pt (R60, v11 P4.1); iPad keeps 270 pt.
/// v11 P4.1: the column shows only while it fits – the stored choice stays, too narrow opens it as a sheet.
/// v18: the Mac's main window lists the categories in its sidebar (`MacSidebar`) – here only the page and the column;
/// the tour's practice page keeps the list.
private struct TodaySplit: View {
    let context: WeekContext
    let day: DayKey
    let pages: [TrackCategory]
    @Binding var page: TodayPage
    @Environment(AppModel.self) private var app

    /// Shown while chosen and fitting; closing it (✕, ⌘0) changes the stored choice.
    private var inspectorShown: Binding<Bool> {
        let model: AppModel = app
        return Binding(get: { model.showsGlanceColumn }, set: { model.showsGlanceInspector = $0 })
    }

    var body: some View {
        split
            .inspector(isPresented: inspectorShown) {
                GlanceList(context: context, day: day, onOpen: { page = $0 })
                    .diagWidth("today inspector")
                    .inspectorColumnWidth(min: 260, ideal: 300, max: 380)
            }
    }


    @ViewBuilder
    private var split: some View {
        #if os(macOS)
        if app.isSandbox {
            // v18: the tour's practice page has no main sidebar (TourView) – it keeps its own category list.
            // v11 P4.1: a plain stack instead of HSplitView. The split view made the detail 1117 pt wide in a 1024 pt
            // window (CI runs 38–40, already since run 27) – it grew while the page's own rows were only 451 pt –
            // and pushed the sidebar and the marks out of the window. The list keeps a fixed width; it can't be
            // dragged any more.
            HStack(spacing: 0) {
                list
                    .frame(width: AppModel.todayListWidth)
                    .diagWidth("today list")
                Divider()
                detail
                    .frame(minWidth: AppModel.todayPageMinWidth, maxWidth: .infinity)
                    .diagWidth("today page")
            }
            // CI run 52: AppKit adds the floating sidebar (238 pt) to the least width the content asks for – once in
            // the split view of "Heute im Blick", once in the window's – so list 250 + page 400 held the detail at
            // 889 pt and the window at 1127 pt, past 1024 pt (the week: 510 → 748 → 986 pt, which fits). The stack
            // now asks for no least width of its own; the window keeps its 900 pt (MacRoot), which leaves list and
            // page their room.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        } else {
            // v18: the main window lists the day's categories in its sidebar (`MacSidebar`) – the page takes the whole
            // detail next to "Heute im Blick", and asks for no least width of its own (CI run 52, above).
            detail
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .diagWidth("today page")
        }
        #else
        HStack(spacing: 0) {
            list
                .frame(width: 270)
            Divider()
            detail
                .frame(maxWidth: .infinity)
        }
        #endif
    }

    private var selection: Binding<TodayPage?> {
        let current: Binding<TodayPage> = $page
        return Binding<TodayPage?>(get: { current.wrappedValue }, set: { value in
            if let value { current.wrappedValue = value }
        })
    }

    private var list: some View {
        List(selection: selection) {
            if day == app.today {
                Section {
                    YesterdayBanner(today: app.today, context: context)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            Section {
                listHead
                    .listRowBackground(Color.clear)
            }
            Section("Kategorien") {
                ForEach(pages) { category in
                    CategoryListRow(context: context, category: category, day: day)
                        .tag(TodayPage.category(category.key))
                }
            }
            Section {
                Label("Abschluss und Notizen", systemImage: "moon.stars")
                    .tag(TodayPage.day)
            }
        }
        .listStyle(.sidebar)
    }

    /// Mac: only ring and "73 % erfasst" – date and week are in the window title (R60). iPad: date,
    /// week, day type and ring as before. Both: the day's note and the work-free hint (R90, R78).
    @ViewBuilder
    private var listHead: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 6) {
            TodayFillButton(context: context, day: day, opensColumn: true)
            TodayDayHints(context: context, day: day)
        }
        #else
        VStack(alignment: .leading, spacing: 6) {
            TodayHeader(context: context, day: day, showsOverviewButton: false)
            TodayDayHints(context: context, day: day)
        }
        #endif
    }

    @ViewBuilder
    private var detail: some View {
        switch page {
        case .category(let key):
            if let index = pages.firstIndex(where: { $0.key == key }) {
                CategoryPage(context: context, category: pages[index], day: day,
                             next: index + 1 < pages.count ? pages[index + 1] : nil, page: $page, selectable: true)
                    .id(key)
            } else {
                DayPage(context: context, day: day)
            }
        case .day:
            // v11 P5.12: "Abschluss und Notizen" has no keys – a pending focus request ends here, so a later click in the
            // category list keeps the focus there.
            DayPage(context: context, day: day)
                .onAppear {
                    if app.focusTodayPage { app.focusTodayPage = false }
                    // v18 (WP25): an item asked for by „Punkt finden…“ isn't on this page.
                    if app.pendingItemSelection != nil { app.pendingItemSelection = nil }
                }
        }
    }
}

/// R90/R78: the plan's note for the day and, on a work-free day, that work items don't count –
/// only what there is.
struct TodayDayHints: View {
    let context: WeekContext
    let day: DayKey
    /// Space around the lines – only taken when there is something to show.
    var insets = EdgeInsets()
    @Environment(AppModel.self) private var app
    @AppStorage(TodaySettings.hintsCollapsedKey) private var collapsed = false

    var body: some View {
        let note: String = context.dayNote(day).trimmingCharacters(in: .whitespacesAndNewlines)
        let isFree: Bool = context.isFreeDay(day)
        if context.isExcused(day) {
            // v8: a sick or holiday day – the card says it doesn't count, "Typ ändern" undoes it.
            VStack(alignment: .leading, spacing: 6) {
                ExcusedDayCard(app: app, day: day, type: context.dayType(day))
                DayNoteLabel(note: note)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(insets)
        } else if !note.isEmpty || isFree {
            // v15 (TASKS-v15 §1): a tap folds the hints to one line and back – remembered for every page and day.
            Button {
                withMotion(.snappy) { collapsed.toggle() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    if collapsed {
                        Label {
                            Text(DayHintsText.collapsed(note: note, isFree: isFree))
                                .lineLimit(1)
                        } icon: {
                            Image(systemName: note.isEmpty ? DayTypes.symbol(for: context.dayType(day)) : "pin.fill")
                        }
                        .font(.rowMeta)
                        .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 3) {
                            DayNoteLabel(note: note)
                            if isFree {
                                Label(DayTypes.workFreeHint, systemImage: DayTypes.symbol(for: context.dayType(day)))
                                    .font(.rowMeta)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer(minLength: Space.xs)
                    Image(systemName: collapsed ? "chevron.down" : "chevron.up")
                        .font(.badgeLabel)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(insets)
            .accessibilityElement(children: .combine)
            .accessibilityHint(collapsed ? "Hinweise aufklappen" : "Hinweise zuklappen")
        }
    }
}

/// v15 (TASKS-v15 §1): the hints folded to one line.
enum DayHintsText {
    /// "Arbeitsfrei · Besonderheit: Sonntagmorgen …" · "Besonderheit: …" · the work-free hint alone.
    static func collapsed(note: String, isFree: Bool) -> String {
        let trimmed: String = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return DayTypes.workFreeHint }
        let line: String = "Besonderheit: \(trimmed.replacingOccurrences(of: "\n", with: " "))"
        return isFree ? "Arbeitsfrei · \(line)" : line
    }
}

/// Ring and "73 % erfasst" (the score once closed). Mac list head: a click shows or hides the "Heute
/// im Blick" column (R59); elsewhere it opens "Heute im Blick" as a sheet.
struct TodayFillButton: View {
    let context: WeekContext
    let day: DayKey
    var opensColumn = false
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var numberAnimation: Animation? { reduceMotion ? nil : Motion.tap }

    private var caption: String {
        let overall: DayOverall? = context.score.days[day]
        if context.isExcused(day) { return "\(context.excusedName(day)) – zählt nicht" }
        if context.isClosed(day) { return "Abgeschlossen · \(Format.score(overall?.score, outOf: true))" }
        return "\(overall?.coverageText ?? "0 %") erfasst"
    }

    private var spoken: String {
        let overall: DayOverall? = context.score.days[day]
        if context.isExcused(day) { return "\(context.excusedName(day)), der Tag zählt nicht" }
        if context.isClosed(day) { return "Tag abgeschlossen, Wertung \(Format.score(overall?.score))" }
        return "\(overall?.coverageText ?? "0 %") erfasst"
    }

    /// v8: the day type's symbol in the ring on a sick or holiday day.
    private var excusedSymbol: String? {
        context.isExcused(day) ? DayTypes.symbol(for: context.dayType(day)) : nil
    }

    /// v11 P4.1: the column only while it fits – otherwise the ring opens "Heute im Blick" as a sheet.
    private var helpText: String {
        guard opensColumn else { return "Heute im Blick" }
        return app.fitsGlanceInspector ? "Heute im Blick ein- oder ausblenden (⌘0)" : "Fenster breiter ziehen, um die Spalte zu zeigen"
    }

    var body: some View {
        let overall: DayOverall? = context.score.days[day]
        let closed: Bool = context.isClosed(day)
        let shownScore: Double? = closed ? overall?.score : nil
        let text: String = caption
        Button {
            if opensColumn {
                app.showDayOverview(day)
            } else {
                app.sheet = .dayOverview(day)
            }
        } label: {
            HStack(spacing: 10) {
                FillRing(fill: overall?.coverage ?? 0, score: shownScore, size: 34, lineWidth: 4, excusedSymbol: excusedSymbol)
                // v13: the share rolls to its new value.
                Text(text)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .thaliaNumber()
                    .animation(numberAnimation, value: text)
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel(spoken)
        .accessibilityHint(opensColumn && app.fitsGlanceInspector ? "Blendet „Heute im Blick“ ein oder aus" : "Öffnet „Heute im Blick“")
    }
}

// MARK: Header

/// Date, day type and how much is filled in (the score once the day is closed) – the iPad's list
/// head. Tapping the ring opens "Heute im Blick".
struct TodayHeader: View {
    let context: WeekContext
    let day: DayKey
    var showsOverviewButton = true
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var numberAnimation: Animation? { reduceMotion ? nil : Motion.tap }

    var body: some View {
        let overall: DayOverall? = context.score.days[day]
        let closed: Bool = context.isClosed(day)
        let shownScore: Double? = closed ? overall?.score : nil
        let value: String = statusValue(closed: closed, overall: overall)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Menu {
                    TodayDayMenu(context: context, day: day)
                } label: {
                    HStack(spacing: 4) {
                        // v13: the head's date rounded and bold – the compact display form (like the compact hero), as
                        // the 270-pt list column has no room for title2 beside the value and the ring.
                        Text(day.shortLabel)
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(Color.primary)
                        Image(systemName: "chevron.down")
                            .font(.thaliaCaption.weight(.semibold))
                            .foregroundStyle(Color.secondary)
                    }
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .accessibilityLabel("Tag wählen, \(day.longLabel)")
                HStack(spacing: 6) {
                    Text(context.week.label)
                    Button {
                        app.sheet = .dayInfo(day)
                    } label: {
                        DayTypeChip(type: context.dayType(day), compact: !showsOverviewButton)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Tagestyp und Notiz ändern")
                }
                .font(.rowMeta)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button {
                app.sheet = .dayOverview(day)
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(statusCaption(closed: closed))
                            .font(.eyebrow)
                            .foregroundStyle(.secondary)
                        // v13: a metric role and a value that rolls when it changes.
                        Text(value)
                            .font(.metricValue)
                            .thaliaNumber()
                            .animation(numberAnimation, value: value)
                    }
                    FillRing(fill: overall?.coverage ?? 0, score: shownScore, size: 44,
                             excusedSymbol: excusedSymbol)
                    if showsOverviewButton {
                        Image(systemName: "info.circle")
                            .font(.body)
                            .foregroundStyle(Brand.accent)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spokenStatus(closed: closed, overall: overall))
            .accessibilityHint("Öffnet „Heute im Blick“")
        }
    }

    /// v8: the day type's symbol in the ring on a sick or holiday day.
    private var excusedSymbol: String? {
        context.isExcused(day) ? DayTypes.symbol(for: context.dayType(day)) : nil
    }

    /// "Abgeschlossen" · "Erfasst"; v8: "Zählt nicht" on a sick or holiday day.
    private func statusCaption(closed: Bool) -> String {
        if context.isExcused(day) { return "Zählt nicht" }
        return closed ? "Abgeschlossen" : "Erfasst"
    }

    /// "7,5/10" · "62 %"; v8: "Krank" / "Urlaub".
    private func statusValue(closed: Bool, overall: DayOverall?) -> String {
        if context.isExcused(day) { return context.excusedName(day) }
        if closed { return Format.score(overall?.score, outOf: true) }
        return overall?.coverageText ?? "–"
    }

    private func spokenStatus(closed: Bool, overall: DayOverall?) -> String {
        if context.isExcused(day) { return "\(context.excusedName(day)), der Tag zählt nicht" }
        if closed { return "Tag abgeschlossen, Wertung \(Format.score(overall?.score))" }
        return "\(overall?.coverageText ?? "0 %") erfasst"
    }
}

/// How much is filled in (0…1) as a ring; with a score (closed day) the ring shows the score.
/// v13 (H5): drawn by the signature `ProgressRing` – the accent, the reached green with a check once everything is
/// recorded; it fills on appear and moves with a spring.
struct FillRing: View {
    let fill: Double
    var score: Double?
    var size: CGFloat = 44
    var lineWidth: CGFloat = 5
    /// v8: a sick or holiday day – an empty grey ring with the day type's symbol ("zählt nicht").
    var excusedSymbol: String?
    /// v13 (H4): the value in the middle ("73 %" erfasst, "7,5" Wertung) – the big ring of "Abschluss und Notizen".
    var showsValue = false

    /// v13: everything recorded, no score yet.
    private var isComplete: Bool { excusedSymbol == nil && score == nil && fill >= 1 }

    private var progress: Double {
        if excusedSymbol != nil { return 0 }
        if let score { return score / 10 }
        return fill
    }

    private var tint: Color {
        isComplete ? StatusTint(kind: .reached).color : Color.brandGold
    }

    /// v13: the excused ring stays a grey track.
    private var track: Color? {
        excusedSymbol == nil ? nil : Color.secondary.opacity(0.15)
    }

    private var valueText: String {
        if let score { return Format.score(score) }
        return "\(percent(fill)) %"
    }

    private var captionText: String { score == nil ? "erfasst" : "Wertung" }

    var body: some View {
        ProgressRing(progress: progress, tint: tint, lineWidth: lineWidth, track: track) {
            center
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var center: some View {
        if let excusedSymbol {
            Image(systemName: excusedSymbol)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(.secondary)
        } else if showsValue {
            valueLabel
        } else {
            // v13: always there (hidden), so the bounce sees the day become complete.
            Image(systemName: "checkmark")
                .font(.system(size: size * 0.32, weight: .bold))
                .foregroundStyle(Color.statusGreen)
                .opacity(isComplete ? 1 : 0)
                .symbolEffect(.bounce, value: isComplete)
        }
    }

    /// v13: inside the ring the number keeps a size of its own and shrinks rather than overflowing (like `ScoreRing`).
    private var valueLabel: some View {
        VStack(spacing: 0) {
            Text(valueText)
                .font(.system(size: size * 0.26, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .thaliaNumber()
            Text(captionText)
                .font(.thaliaCaption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, lineWidth + 2)
    }
}

// MARK: Category navigation

/// The categories of the day as chips; the selected one is filled, a finished one gets a check.
/// v13 (H1): every chip carries a small signature ring in its goal's colour; the chosen fill glides from chip to chip
/// (`matchedGeometryEffect`) and a change of page answers with the selection tick.
/// v16 (TASKS-v16 §2): one line per chip (ring, key, name) as a capsule on the card surface; the row scrolls from edge
/// to edge and starts on the cards' edge. "Alle Kategorien" moved into the title bar.
private struct CategoryChips: View {
    let context: WeekContext
    let day: DayKey
    let pages: [TrackCategory]
    @Binding var page: TodayPage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// v13 (H1): the one chosen fill, shared by all chips.
    @Namespace private var selection

    private var tapAnimation: Animation? { reduceMotion ? nil : Motion.tap }
    private var scrollAnimation: Animation? { reduceMotion ? nil : Motion.page }

    private var isClosed: Bool { context.isClosed(day) }

    /// v13: the closing tile's ring – the day's share (full once closed, empty on a day that doesn't count).
    private var closingProgress: Double {
        if isClosed { return 1 }
        if context.isExcused(day) { return 0 }
        return context.score.days[day]?.coverage ?? 0
    }

    private var closingValue: String {
        if isClosed { return "Tag abgeschlossen" }
        if context.isExcused(day) { return "\(context.excusedName(day)), der Tag zählt nicht" }
        return "\(context.score.days[day]?.coverageText ?? "0 %") erfasst"
    }

    private func select(_ target: TodayPage) {
        withMotion(tapAnimation) { page = target }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.s) {
                    ForEach(pages) { category in
                        CategoryChip(category: category, entry: context.score.category(category.key, on: day),
                                     selected: page == .category(category.key), namespace: selection) {
                            select(.category(category.key))
                        }
                        .id(TodayPage.category(category.key))
                    }
                    closingChip
                        .id(TodayPage.day)
                }
                // v13 (H1): a swipe moves the fill too, not only a tap.
                .animation(tapAnimation, value: page)
            }
            // v16: the first chip on the cards' edge; the row itself runs to the screen's edges.
            .contentMargins(.horizontal, Space.l, for: .scrollContent)
            .onChange(of: page) { _, value in
                withMotion(scrollAnimation) { proxy.scrollTo(value, anchor: .center) }
            }
            .onAppear { proxy.scrollTo(page, anchor: .center) }
        }
        .sensoryFeedback(.selection, trigger: page)
    }

    /// v13 (H1): "Abschluss" built like the category chips – the day's ring in the accent (a check once closed), the
    /// moon where the key stands; chosen = `accentFill`.
    private var closingChip: some View {
        Button {
            select(.day)
        } label: {
            ChipTile(top: Text(Image(systemName: "moon.stars.fill").symbolRenderingMode(.hierarchical)), title: "Abschluss",
                     progress: closingProgress,
                     tint: Brand.accent, ink: Brand.accent, complete: isClosed, selected: page == .day,
                     selectedFill: Color.accentFill, namespace: selection)
        }
        .buttonStyle(.thaliaPress)
        .accessibilityLabel("Abschluss und Notizen")
        .accessibilityValue(closingValue)
        .accessibilityAddTraits(page == .day ? .isSelected : [])
    }
}

/// Number, short name and fill in the goal's colour (W4). v12 (H3): chosen = the goal's fill without a gradient
/// (white on it ≥ 5:1), else the inset surface; text styles instead of 10/12 pt. v13 (H1): a tile with the ring.
private struct CategoryChip: View {
    let category: TrackCategory
    let entry: CategoryDay
    let selected: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    private var isComplete: Bool { entry.due > 0 && entry.isComplete }
    private var progress: Double { entry.due > 0 ? entry.fill : 0 }

    var body: some View {
        Button(action: action) {
            ChipTile(top: Text(category.key), title: chipTitle(category), progress: progress, tint: category.color,
                     ink: GoalPalette.ink(goal: category.key), complete: isComplete, selected: selected,
                     selectedFill: GoalPalette.fill(goal: category.key), namespace: namespace)
        }
        .buttonStyle(.thaliaPress)
        .accessibilityLabel("\(category.key) \(category.title), \(percent(entry.fill)) Prozent erfasst")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// v13 (H1): the chip's name – the whole first word ("Finanzverhalten", "Ernährung"), never cut with a dot; a very
/// short first word takes the next one along. (`TrackCategory.shortTitle` cuts at 12 letters plus ".".)
private func chipTitle(_ category: TrackCategory) -> String {
    let words: [Substring] = category.title.split(whereSeparator: { $0 == " " || $0 == "&" || $0 == "/" })
    guard let first = words.first else { return category.title }
    var name: String = String(first)
    if name.count < 4, words.count > 1 {
        name += " " + String(words[1])
    }
    while let last = name.last, ",.:;–-".contains(last) {
        name.removeLast()
    }
    return name.isEmpty ? category.title : name
}

/// v13 (H1): one chip of the category bar – a small ring (a check inside once complete, with a bounce), the key (or a
/// symbol) and the name. Chosen: a full fill that glides between the chips with white on it.
/// v16 (TASKS-v16 §2): one line in a capsule, unchosen on the card surface (the bar stands on the screen's background,
/// like the cards below it).
private struct ChipTile: View {
    let top: Text
    let title: String
    let progress: Double
    /// The ring on the card surface (the goal's colour, the accent for "Abschluss").
    let tint: Color
    /// The check on the card surface – the readable variant of `tint`.
    let ink: Color
    let complete: Bool
    let selected: Bool
    /// Behind white text (≥ 5:1): `GoalPalette.fill`, `accentFill`.
    let selectedFill: Color
    let namespace: Namespace.ID
    /// R67: grows with the system text size; identical at the standard size.
    @ScaledMetric(relativeTo: .subheadline) private var ringSize: CGFloat = 18
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 36

    static let selectionID = "today.chip.selection"

    private var textColor: Color { selected ? Color.white : Color.primary }

    var body: some View {
        HStack(spacing: 7) {
            MiniFill(fill: progress, inverted: selected, tint: tint, size: ringSize, lineWidth: 2.5,
                     complete: complete, checkColor: ink)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                top
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .monospacedDigit()
                // v13: full white on the fill – 90 % white could fall under 4.5:1 for small text.
                Text(title)
                    .font(.subheadline.weight(.medium))
            }
            .lineLimit(1)
            .fixedSize()
        }
        .padding(.leading, 9)
        .padding(.trailing, 14)
        .frame(minHeight: height)
        .foregroundStyle(textColor)
        .background { surface }
        .contentShape(.capsule)
    }

    /// The chosen fill is one view that moves from chip to chip.
    @ViewBuilder
    private var surface: some View {
        if selected {
            Capsule()
                .fill(selectedFill)
                .matchedGeometryEffect(id: ChipTile.selectionID, in: namespace)
        } else {
            Capsule()
                .fill(Color.surfaceCard)
        }
    }
}

/// Every category of the day, grouped by goal, with fill – tap to jump (W4).
private struct CategoryPicker: View {
    let context: WeekContext
    let day: DayKey
    let pages: [TrackCategory]
    @Binding var page: TodayPage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(context.goals) { goal in
                    let categories: [TrackCategory] = pages.filter { $0.goalKey == goal.key }
                    if !categories.isEmpty {
                        Section {
                            ForEach(categories) { category in
                                let entry: CategoryDay = context.score.category(category.key, on: day)
                                Button {
                                    page = .category(category.key)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 12) {
                                        KeyBadge(key: category.key, filled: true)
                                            .frame(width: 40)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(category.title)
                                                .foregroundStyle(.primary)
                                            ProgressView(value: entry.due > 0 ? entry.fill : 0)
                                                .tint(entry.isComplete ? StatusTint(kind: .reached).color : category.color)
                                        }
                                        CategoryEntryTrailing(entry: entry)
                                            .frame(width: 56, alignment: .trailing)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            // v12: the dot carries the goal's colour, the words stay readable.
                            Label {
                                Text("\(goal.key) \(goal.title)")
                            } icon: {
                                Image(systemName: "circle.fill")
                                    .foregroundStyle(goal.color)
                            }
                        }
                    }
                }
                Section {
                    Button {
                        page = .day
                        dismiss()
                    } label: {
                        Label("Abschluss und Notizen", systemImage: "moon.stars")
                    }
                }
            }
            .navigationTitle("Kategorien")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { dismiss() }
                }
            }
        }
    }
}

/// The picker's right side: "–" with nothing due, the score once complete, ✓ when complete without a score
/// (v11 P5.14: everything recorded, nothing to score today), else "62 %".
private struct CategoryEntryTrailing: View {
    let entry: CategoryDay

    var body: some View {
        if entry.due > 0, entry.isComplete, entry.score == nil {
            Image(systemName: "checkmark")
                .font(.callout.weight(.bold))
                .foregroundStyle(StatusTint(kind: .reached).color)
                .help(CategoryEntryTrailing.completeHelp)
                .accessibilityLabel("alles erfasst")
        } else {
            Text(text)
                .font(.metricInline)
                .foregroundStyle(entry.isComplete ? .primary : .secondary)
        }
    }

    private var text: String {
        if entry.due == 0 { return "–" }
        if entry.isComplete { return Format.score(entry.score, outOf: false) }
        return "\(percent(entry.fill)) %"
    }

    static let completeHelp = "Alles erfasst – heute nichts zu werten"
}

/// A small fill ring. v13 (H5): the signature `ProgressRing`; white on a chosen tile; with `complete` a check in the
/// middle that bounces when it arrives.
private struct MiniFill: View {
    let fill: Double
    var inverted = false
    var tint: Color = Brand.accent
    var size: CGFloat = 12
    var lineWidth: CGFloat = 2.5
    var complete = false
    /// v13: the check on the inset surface (on a chosen tile it is white).
    var checkColor: Color = Brand.accent

    private var ringTint: Color { inverted ? Color.white : tint }
    private var ringTrack: Color { ringTint.opacity(0.3) }
    private var shownCheck: Color { inverted ? Color.white : checkColor }

    var body: some View {
        ProgressRing(progress: fill, tint: ringTint, lineWidth: lineWidth, track: ringTrack) {
            // v13: always there (hidden), so the bounce sees the category become complete.
            Image(systemName: "checkmark")
                .font(.system(size: size * 0.42, weight: .heavy))
                .foregroundStyle(shownCheck)
                .opacity(complete ? 1 : 0)
                .symbolEffect(.bounce, value: complete)
        }
        .frame(width: size, height: size)
    }
}

/// A category in the split layout's list: key, title, fill or result.
private struct CategoryListRow: View {
    let context: WeekContext
    let category: TrackCategory
    let day: DayKey

    var body: some View {
        let entry = context.score.category(category.key, on: day)
        HStack(spacing: Space.s) {
            KeyBadge(key: category.key)
            // v12 (M5): two lines before a name is cut ("Kategorie…").
            Text(category.title)
                .lineLimit(2)
            Spacer(minLength: Space.xs)
            if entry.due > 0 {
                // One form on the right: the score, ✓ or the share, flush in one column.
                Group {
                    if entry.isComplete, let score = entry.score {
                        Text(Format.score(score))
                            .font(.metricInline)
                            .foregroundStyle(.primary)
                    } else if entry.isComplete {
                        // v11 P5.14: complete without a score – ✓, not "100 %".
                        Image(systemName: "checkmark")
                            .font(.metricInline)
                            .foregroundStyle(StatusTint(kind: .reached).color)
                            .help(CategoryEntryTrailing.completeHelp)
                            .accessibilityLabel("alles erfasst")
                    } else {
                        Text("\(percent(entry.fill)) %")
                            .font(.metricInline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minWidth: 34, alignment: .trailing)
            }
        }
        // R60: long names are cut in the narrow column – the tooltip shows them whole.
        .help("\(category.key) \(category.title)")
    }
}

// MARK: Category page

/// One category on one day: its items (one tap each), its measurements (typed in place) and the
/// power-hours logged for it. The category result shows once everything is filled in (U18.1).
struct CategoryPage: View {
    let context: WeekContext
    let category: TrackCategory
    let day: DayKey
    let next: TrackCategory?
    @Binding var page: TodayPage
    /// Mac and iPad: items can be selected and marked with 1–4 (R35).
    var selectable = false

    @Environment(AppModel.self) private var app
    @Environment(HealthService.self) private var health
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(TodaySettings.askConditionalsKey) private var askConditionals = false
    /// v18: answered items fold into one line (`ItemMarkRow`); the head's ⋯ switches it ("Bewertete aufklappen").
    @AppStorage(TodaySettings.foldAnsweredKey) private var foldAnswered = true
    @State private var showsInfo = false
    @State private var showsSecondary = false
    @State private var showsDone = false
    /// The selected item (R35).
    @State private var selectedItemCode: String?
    /// v18 (WP25): the item „Punkt finden…“ selected – the page scrolls to it once (then nil).
    @State private var scrollItemCode: String?
    /// v11 P5.12: the selectable list has the keyboard focus – 1–4 work without a click.
    @FocusState private var listFocused: Bool
    /// The spending being changed in the input row (R46).
    @State private var editingExpense: MeasureEntry?
    /// v16: the room the bars below take (iPhone pager).
    @Environment(\.todayPageBottomInset) private var bottomInset

    /// Everything due today in this category except derived progress items (they live in the
    /// weekly card) and unanswered conditionals when they're asked first.
    private var dayItems: [PlanItem] {
        context.items(in: category, on: day).filter { item in
            !context.isDerived(item)
                && !(askConditionals && item.schedule == .conditional && context.mark(item, on: day) == nil)
        }
    }

    /// The day's items split into the main list, "Weitere" and "Diese Woche schon erfüllt".
    private struct ItemGroups {
        let main: [PlanItem]
        let secondary: [PlanItem]
        let doneThisWeek: [PlanItem]
    }

    private func itemGroups() -> ItemGroups {
        let all: [PlanItem] = dayItems
        let done: [PlanItem] = all.filter { context.isQuotaMetElsewhere($0, on: day) }
        let doneCodes: Set<String> = Set(done.map(\.code))
        let secondary: [PlanItem] = all.filter { $0.isSecondary && !doneCodes.contains($0.code) }
        let main: [PlanItem] = all.filter { !$0.isSecondary && !doneCodes.contains($0.code) }
        return ItemGroups(main: main, secondary: secondary, doneThisWeek: done)
    }

    /// The items in the order they are shown (folded groups only when open) – for the keys (R35).
    private func visibleItems() -> [PlanItem] {
        let groups: ItemGroups = itemGroups()
        var items: [PlanItem] = groups.main
        if showsSecondary { items += groups.secondary }
        if showsDone { items += groups.doneThisWeek }
        return items
    }

    /// v18: the shown items still without a mark that can be marked – VoiceOver's rotor "Offene Punkte".
    private func openItems() -> [PlanItem] {
        visibleItems().filter { item in
            context.mark(item, on: day) == nil && !context.options(item, on: day).isEmpty
        }
    }

    /// v13: numbers and sentences roll to their new value – not with "Bewegung reduzieren".
    private var numberAnimation: Animation? { reduceMotion ? nil : Motion.tap }

    /// The power-hours section shows for work categories and wherever work was logged today.
    private var showsWorkSection: Bool {
        let key: String = category.key
        let isWorkCategory: Bool = context.measures.contains { context.record($0)?.source == .work(category: key) }
        // v10: power-hours "aus Theo" show here too.
        return isWorkCategory || context.work(on: day).contains { $0.categoryKey == key }
            || context.derivedWork(on: day).contains { $0.categoryKey == key }
    }

    var body: some View {
        ScrollViewReader { proxy in
            pageList
                .task { await showEndForScreenshot(proxy) }
                // v18 (WP25): the item „Punkt finden…“ opened comes into view.
                .onChange(of: scrollItemCode) { _, code in
                    if let code { scrollToItem(code, proxy: proxy) }
                }
        }
    }

    /// The page's list (`page` is the pager's binding).
    private var pageList: some View {
        let open: [PlanItem] = openItems()
        return Group {
            if selectable {
                List(selection: $selectedItemCode) { sections }
                    .focused($listFocused)
            } else {
                List { sections }
            }
        }
        // v18: VoiceOver's rotor jumps from open item to open item – the ids are the rows' ids (`ForEach` of the items).
        .modifier(OpenItemsRotor(items: open))
        .compactListSections()
        .todayPageMargins(bottomInset: bottomInset)
        .scrollDismissesKeyboard(.interactively)
        .onKeyPress(characters: CharacterSet(charactersIn: "1234")) { press in
            handleKey(press.characters)
        }
        .environment(\.markKeyHints, selectable)
        // Audit v12: the page stays for another day (Mac and iPad keep it by category) – a spending being changed
        // and the selected item belong to the day they were picked on.
        .onChange(of: day) { _, _ in
            editingExpense = nil
            selectedItemCode = nil
        }
        // v11 P5.12: ⌘1, ⌥⌘↓ / ⌥⌘↑, "Weiter" and the main window becoming key ask the page's list to take the keys.
        .onAppear(perform: takeFocusIfAsked)
        .onChange(of: app.focusTodayPage) { _, _ in takeFocusIfAsked() }
        // v18 (WP25): „Punkt finden…“ asked for an item – also while this page is already on screen.
        .onChange(of: app.pendingItemSelection) { _, _ in takeFocusIfAsked() }
        .onChange(of: listFocused) { _, focused in
            if focused { selectFirstOpenIfNeeded() }
        }
    }

    /// v16: the last row's anchor – the CI screenshot `today-end` scrolls there.
    static let endAnchor = "today.page.end"

    /// v16 (TASKS-v16 §1): the CI screenshot `today-end` shows the page's end above the bottom accessory and the tab
    /// bar (demo only).
    private func showEndForScreenshot(_ proxy: ScrollViewProxy) async {
        guard app.launch.isDemo, !app.isSandbox, app.launch.screen == "today-end" else { return }
        try? await Task.sleep(for: .seconds(1.5))
        guard !Task.isCancelled else { return }
        withMotion(Motion.page) { proxy.scrollTo(CategoryPage.endAnchor, anchor: .bottom) }
    }

    // MARK: Focus (v11 P5.12)

    /// The list takes the keyboard focus when the app asks for it (`AppModel.focusTodayPage`); a click into the
    /// category list leaves the focus there.
    private func takeFocusIfAsked() {
        // Only the page on screen – not one that is just being replaced by ⌥⌘↓ / "Weiter".
        guard page == .category(category.key) else { return }
        // v18 (WP25): the iPhone's pages have no selection – „Punkt finden…“ ends on the page.
        guard selectable else {
            if app.pendingItemSelection != nil { app.pendingItemSelection = nil }
            return
        }
        guard app.focusTodayPage || app.pendingItemSelection != nil else { return }
        listFocused = true
        app.focusTodayPage = false
        // v18 (WP25): the item „Punkt finden…“ opened instead of the first open one, when it is on this page.
        if !selectPendingItem() { selectFirstOpenIfNeeded() }
    }

    /// v18 (WP25): selects the item „Punkt finden…“ asked for (`AppModel.pendingItemSelection`) when this page shows it –
    /// a folded group ("Weitere", "Diese Woche schon erfüllt") opens for it – and scrolls to it. The request ends either
    /// way; false when there was none or the item isn't on this page.
    private func selectPendingItem() -> Bool {
        guard let code = app.pendingItemSelection else { return false }
        app.pendingItemSelection = nil
        let groups: ItemGroups = itemGroups()
        if groups.secondary.contains(where: { $0.code == code }) {
            showsSecondary = true
        } else if groups.doneThisWeek.contains(where: { $0.code == code }) {
            showsDone = true
        } else if !groups.main.contains(where: { $0.code == code }) {
            return false
        }
        selectedItemCode = code
        scrollItemCode = code
        return true
    }

    /// v18 (WP25): scrolls the item into view – a moment later, so a group that just opened has its rows.
    private func scrollToItem(_ code: String, proxy: ScrollViewProxy) {
        scrollItemCode = nil
        guard let item = dayItems.first(where: { $0.code == code }) else { return }
        let target = item.id
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            withMotion(Motion.page) { proxy.scrollTo(target, anchor: .center) }
        }
    }

    /// The list got the focus without a selection: the first open item is marked, before the first key works –
    /// a key on an item that isn't marked would be blind (KR2-7).
    private func selectFirstOpenIfNeeded() {
        guard selectable else { return }
        let items: [PlanItem] = visibleItems()
        if let code = selectedItemCode, items.contains(where: { $0.code == code }) { return }
        selectedItemCode = firstOpenItem(in: items)?.code
    }

    /// The first item without a mark that can be marked (the `nextOpenItem` rule from the top).
    private func firstOpenItem(in items: [PlanItem]) -> PlanItem? {
        items.first { context.mark($0, on: day) == nil && !context.options($0, on: day).isEmpty }
    }

    @ViewBuilder
    private var sections: some View {
        let entry: CategoryDay = context.score.category(category.key, on: day)
        let split: ItemGroups = itemGroups()
        let doneThisWeek: [PlanItem] = split.doneThisWeek
        let secondary: [PlanItem] = split.secondary
        let main: [PlanItem] = split.main
        let goals: [WeeklyGoal] = context.weeklyGoals(categoryKey: category.key, on: day)
        let groups = context.measureGroups(categoryKey: category.key, on: day)
        let secondaryGroups = context.measureGroups(categoryKey: category.key, on: day, secondary: true)
        let secondaryCount: Int = secondary.count + secondaryGroups.reduce(0) { $0 + $1.measures.count }
        let waiting: [PlanItem] = askConditionals ? context.unansweredConditionals(on: day).filter { $0.categoryKey == category.key } : []
        let workSection: Bool = showsWorkSection
        // v16 (TASKS-v16 §3): the head stands on the screen's background, on the cards' edge (iPhone, iPad) or on the
        // rows' edge (Mac) – before, a tinted card 16 pt further in than the cards below it.
        Section {
            header(entry, tickable: context.tickable(main, on: day))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                #if os(iOS)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: Space.xs, trailing: 0))
                #endif
        }

        if !goals.isEmpty {
            Section {
                ForEach(goals) { goal in
                    WeeklyGoalRow(goal: goal, context: context, day: day)
                }
            } header: {
                Text("Wochenziele")
            }
        }

        // R37: one way in for power-hours – right below the weekly target that counts them.
        if workSection {
            Section {
                ForEach(context.work(on: day).filter { $0.categoryKey == category.key }) { block in
                    InlineWorkRow(block: block, categoryTitle: category.title)
                }
                // v10 (§1.5.3): computed from another app, read only – "Übernehmen" makes an own block of it.
                DerivedWorkRows(context: context, day: day, category: category)
                if context.workFromApps {
                    // v13 (TASKS-v13 §1.3.1): no "Power-Hours erfassen" – Theo delivers them; own blocks stay above.
                    Label("Power-Hours kommen aus Theo", systemImage: "arrow.left.arrow.right")
                        .font(.rowDetail)
                        .foregroundStyle(.secondary)
                } else if context.tracking.usesPowerHours {
                    // Kv12 wave 2: with power-hours off („Mein Tracking“) only the blocks already there stay.
                    NewWorkRow(categoryKey: category.key, day: day)
                }
            } header: {
                Text("Power-Hours heute")
            }
        }

        if !waiting.isEmpty {
            Section {
                Button {
                    app.sheet = .conditionals(day)
                } label: {
                    Label("\(waiting.count) bedingte \(waiting.count == 1 ? "Punkt" : "Punkte"): Gab es die Situation heute?",
                          systemImage: "questionmark.circle")
                }
            }
        }

        if !main.isEmpty {
            Section {
                ForEach(main) { item in
                    ItemMarkRow(item: item, context: context, day: day)
                        .tag(item.code)
                }
            }
        }

        ForEach(groups, id: \.group) { group in
            Section {
                ForEach(group.measures) { measure in
                    if context.isExpense(measure) {
                        // K2: every spending on its own line, with what it was for; a tap changes one (R46).
                        ExpenseInputRow(measure: measure, context: context, day: day, editing: $editingExpense)
                        ForEach(context.expenseEntries(measure, on: day)) { expense in
                            ExpenseEntryRow(entry: expense, onEdit: { editingExpense = expense })
                        }
                        // v10: spending from another app ("aus Finn – in Finn ändern"), read only.
                        AppExpenseRows(context: context, measure: measure, day: day)
                    } else {
                        MeasureRow(measure: measure, context: context, day: day,
                                   healthSuggestion: healthSuggestion(for: measure),
                                   offersWorkButton: !workSection)
                    }
                }
            } header: {
                Text(group.group.label)
            }
        }

        if secondaryCount > 0 {
            Section {
                DisclosureGroup(isExpanded: $showsSecondary) {
                    ForEach(secondary) { item in
                        ItemMarkRow(item: item, context: context, day: day)
                            .tag(item.code)
                    }
                    ForEach(secondaryGroups, id: \.group) { group in
                        ForEach(group.measures) { measure in
                            MeasureRow(measure: measure, context: context, day: day, healthSuggestion: nil,
                                       offersWorkButton: !workSection)
                        }
                    }
                } label: {
                    Label("Weitere (\(secondaryCount)) – zählen, wenn ausgefüllt", systemImage: "square.stack")
                        .font(.subheadline)
                }
            }
        }

        if !doneThisWeek.isEmpty {
            Section {
                DisclosureGroup(isExpanded: $showsDone) {
                    ForEach(doneThisWeek) { item in
                        ItemMarkRow(item: item, context: context, day: day)
                            .tag(item.code)
                    }
                } label: {
                    Label("Diese Woche schon erfüllt (\(doneThisWeek.count))", systemImage: "checkmark.circle")
                        .font(.subheadline)
                }
            }
        }

        // v12 (H5): "Weiter: 1.2 …" as the secondary action across the width, "Neu in 1.1" as a text action –
        // no card behind either.
        Section {
            Button {
                goToNextPage()
            } label: {
                HStack(spacing: Space.xs) {
                    Text(bottomNextTitle)
                        .thaliaLineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.thaliaCaption.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .thaliaSecondaryAction()
            .controlSize(.large)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            // v16: no hairline between two actions that stand on the screen's background.
            .listRowSeparator(.hidden)
            Menu {
                Button("Punkt anlegen", systemImage: "checklist") {
                    app.sheet = .newItem(day.week, categoryKey: category.key)
                }
                Button("Messwert anlegen", systemImage: "ruler") {
                    app.sheet = .editMeasure(nil, day.week, categoryKey: category.key)
                }
                // v13 (TASKS-v13 §1.3.1): not while power-hours come from Theo. Kv12 wave 2: under the profile's work
                // categories (legacy: every category of goal 3, as before), never with power-hours off.
                if context.tracking.offersPowerHours(categoryKey: category.key, goalKey: category.goalKey) && !context.workFromApps {
                    Button("Power-Hours mit Ergebnis und nächstem Schritt", systemImage: "bolt") {
                        app.sheet = .work(WorkDraft(day: day, categoryKey: category.key))
                    }
                }
            } label: {
                Label("Neu in \(category.key)", systemImage: "plus")
                    .font(.subheadline)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .tint(Brand.accent)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .id(CategoryPage.endAnchor)
        }
    }

    /// Apple Health's value for a measurement without one of its own.
    private func healthSuggestion(for measure: MeasureDefinition) -> Double? {
        guard context.dayValue(measure, on: day) == nil else { return nil }
        return health.suggestion(code: measure.code, day: day)
    }

    // MARK: Paging (R74)

    private var nextPage: TodayPage {
        guard let next else { return .day }
        return .category(next.key)
    }

    /// "Weiter: 1.2 Titel" – on the last category "Weiter: Abschluss und Notizen".
    private var bottomNextTitle: String {
        guard let next else { return "Weiter: Abschluss und Notizen" }
        return "Weiter: \(next.key) \(next.title)"
    }

    /// The head's button once everything is recorded: "Weiter: 1.2" or "Zum Abschluss".
    private var headNextTitle: String {
        guard let next else { return "Zum Abschluss" }
        return "Weiter: \(next.key)"
    }

    private func goToNextPage() {
        let target: TodayPage = nextPage
        // v11 P5.12: the next page's list takes the keys 1–4 right away (Mac, iPad).
        if selectable { app.focusTodayPage = true }
        withMotion(.snappy) { page = target }
    }

    // MARK: Keys (R35)

    /// 1 Erledigt/Gearbeitet · 2 Teilweise · 3 Nicht erledigt · 4 Entfällt/Nicht heute.
    static func keyMark(_ characters: String) -> Mark? {
        switch characters {
        case "1": return .done
        case "2": return .partial
        case "3": return .missed
        case "4": return .notApplicable
        default: return nil
        }
    }

    /// Marks the selected item with the key's mark (only one it allows), then selects the next open one.
    private func handleKey(_ characters: String) -> KeyPress.Result {
        guard selectable, let code = selectedItemCode, let mark = CategoryPage.keyMark(characters) else { return .ignored }
        let items: [PlanItem] = visibleItems()
        guard let index = items.firstIndex(where: { $0.code == code }) else { return .ignored }
        let item: PlanItem = items[index]
        guard context.options(item, on: day).contains(mark) else { return .ignored }
        app.setMark(mark, item: item, day: day)
        if let following = nextOpenItem(after: index, in: items) {
            selectedItemCode = following.code
        }
        return .handled
    }

    /// The next item without a mark after `index` (then from the top), skipping the one just marked.
    private func nextOpenItem(after index: Int, in items: [PlanItem]) -> PlanItem? {
        guard items.count > 1 else { return nil }
        for step in 1..<items.count {
            let candidate: PlanItem = items[(index + step) % items.count]
            let isOpen: Bool = context.mark(candidate, on: day) == nil && !context.options(candidate, on: day).isEmpty
            if isOpen { return candidate }
        }
        return nil
    }

    // MARK: Head (R38, R74)

    /// v13 (H2): the head's progress as one short sentence beside the ring ("3/4") – "Noch 1 offen", "Alles erfasst ·
    /// Zwischenstand 7,5" (the interim score once everything is recorded), "Heute nichts fällig".
    private func progressSentence(_ entry: CategoryDay) -> String {
        if entry.due == 0 { return "Heute nichts fällig" }
        guard entry.isComplete else { return "Noch \(entry.blank) offen" }
        guard let score = entry.score else { return "Alles erfasst" }
        return "Alles erfasst · Zwischenstand \(Format.score(score))"
    }

    private func spokenStatus(_ entry: CategoryDay) -> String {
        if entry.due == 0 { return "Heute nichts zu bewerten" }
        if entry.isComplete { return "Alles erfasst, Zwischenstand \(Format.score(entry.score, outOf: false))" }
        return "\(entry.due - entry.blank) von \(entry.due) erfasst"
    }

    /// The goal and the category's details behind ⓘ.
    private var infoText: String {
        var lines: [String] = []
        if let goal = context.goal(of: category) { lines.append("Ziel \(goal.key) · \(goal.title)") }
        let details: String = category.details.trimmingCharacters(in: .whitespacesAndNewlines)
        if !details.isEmpty { lines.append(details) }
        return lines.joined(separator: "\n")
    }

    /// The category head (R38): the ring with "3/4", the title, the key and a sentence; one menu with "Alle offenen …",
    /// the details and "Alle leeren" – once everything is recorded "Weiter: 1.2" / "Zum Abschluss" in its place (R74;
    /// the menu's entries stay in the context menu). v11 P5.18 (KR2-9): a long title takes another line instead of
    /// being cut. v13 (H2): the title in the display role, the 44-pt signature ring leading; the category becoming
    /// complete answers with `.success` (H3).
    /// v16 (TASKS-v16 §3): no tinted card – the head stands on the screen's background, aligned with the cards below
    /// it, the key as coloured text instead of a second filled badge, ⓘ and "Alle …" folded into one menu.
    private func header(_ entry: CategoryDay, tickable: [PlanItem]) -> some View {
        let isComplete: Bool = entry.due > 0 && entry.isComplete
        let open: [PlanItem] = tickable.filter { context.mark($0, on: day) == nil }
        let marked: [PlanItem] = tickable.filter { context.recordedMark($0, on: day) != nil }
        let info: String = infoText
        let completion: CategoryCompletion = CategoryCompletion(day: day, complete: isComplete)
        let hasMenu: Bool = !tickable.isEmpty || !info.isEmpty
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .center, spacing: Space.m) {
                CategoryHeadRing(entry: entry, tint: category.color)
                headTitle(entry)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
                if isComplete {
                    headNextButton
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else if hasMenu {
                    Menu {
                        headMenuItems(open: open, marked: marked, info: info, foldToggle: !tickable.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.primary)
                            .frame(width: CategoryPage.headControlSize, height: CategoryPage.headControlSize)
                            .background(CategoryPage.headControlSurface, in: .circle)
                            // v18: the 34-pt circle inside a 44-pt target – the extra room is transparent.
                            .frame(minWidth: CategoryPage.headTargetSize, minHeight: CategoryPage.headTargetSize)
                            .contentShape(.rect)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .padding(.horizontal, -CategoryPage.headTargetOutset)
                    .accessibilityLabel("Mehr zu \(category.title)")
                    .accessibilityHint("Alle offenen Punkte auf einmal setzen, Details zeigen")
                }
            }
            if showsInfo, !info.isEmpty {
                Text(info)
                    .font(.rowMeta)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    // Under the title, not under the ring.
                    .padding(.leading, CategoryHeadRing.standardSize + Space.m)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, Space.xs)
        .animation(numberAnimation, value: isComplete)
        .sensoryFeedback(.success, trigger: completion) { old, new in
            old.day == new.day && new.complete && !old.complete
        }
        .contextMenu {
            headMenuItems(open: open, marked: marked, info: info, foldToggle: !tickable.isEmpty)
        }
    }

    /// v16: the head's menu (and context menu) – "Alle offenen (n)" with three marks, the details, "Alle leeren".
    /// v18: "Bewertete aufklappen" – answered items keep their four choices instead of folding to one line.
    @ViewBuilder
    private func headMenuItems(open: [PlanItem], marked: [PlanItem], info: String, foldToggle: Bool) -> some View {
        if !open.isEmpty {
            Section("Alle offenen (\(open.count))") {
                Button("✓ Erledigt", systemImage: "checkmark.circle") {
                    app.setAll(.done, items: open, day: day, scope: category.title)
                }
                Button("½ Teilweise", systemImage: "circle.lefthalf.filled") {
                    app.setAll(.partial, items: open, day: day, scope: category.title)
                }
                Button("✗ Nicht erledigt", systemImage: "xmark.circle") {
                    app.setAll(.missed, items: open, day: day, scope: category.title)
                }
            }
        }
        if !info.isEmpty {
            Button(showsInfo ? "Details ausblenden" : "Details zu \(category.key)",
                   systemImage: showsInfo ? "info.circle.fill" : "info.circle") {
                withMotion(.snappy) { showsInfo.toggle() }
            }
        }
        if foldToggle {
            Toggle(isOn: unfoldsAnswered) {
                Label("Bewertete aufklappen", systemImage: "rectangle.expand.vertical")
            }
        }
        // Kv11: a note about the category on this day.
        Button("Notiz…", systemImage: "note.text") { app.sheet = .quickNote(.topic(title: category.title, day: day)) }
        if !marked.isEmpty {
            Button("Alle leeren (\(marked.count))", systemImage: "circle.dashed", role: .destructive) {
                app.setAll(nil, items: marked, day: day, scope: category.title)
            }
        }
    }

    /// v18: "Bewertete aufklappen" – the inverse of the stored fold setting.
    private var unfoldsAnswered: Binding<Bool> {
        let fold: Binding<Bool> = $foldAnswered
        return Binding<Bool>(get: { !fold.wrappedValue }, set: { fold.wrappedValue = !$0 })
    }

    /// v16: the round controls of the head – on the iPhone's and iPad's grey background the card surface, in the Mac's
    /// white list the inset grey.
    static var headControlSurface: Color {
        #if os(macOS)
        Color.surfaceInset
        #else
        Color.surfaceCard
        #endif
    }

    /// v16: the size of the head's round controls (⋯ and the arrow).
    static let headControlSize: CGFloat = 34

    /// v18: the touch target around them – 44 pt (the circle stays 34 pt).
    static let headTargetSize: CGFloat = 44

    /// v18: the target's extra room on each side, given back to the layout – the circle stays where it stood, its edge
    /// in line with the cards below.
    static let headTargetOutset: CGFloat = (headTargetSize - headControlSize) / 2

    /// "Weiter: 1.2" / "Zum Abschluss" once everything is recorded (R74). v16: on the iPhone and iPad a round arrow in
    /// the accent that takes ⋯'s place at ⋯'s size, the words as its label – the wide capsule wrapped a longer title
    /// onto a second line and pushed the list down under the finger that had just marked the last item. The Mac's wide
    /// page keeps the words; the spelled-out "Weiter: …" also stays at the page's end.
    private var headNextButton: some View {
        Button(action: goToNextPage) {
            #if os(macOS)
            HStack(spacing: Space.xs) {
                Text(headNextTitle)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.thaliaCaption.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Brand.accent)
            .fixedSize()
            .padding(.horizontal, Space.m)
            .frame(minHeight: CategoryPage.headControlSize)
            .background(CategoryPage.headControlSurface, in: .capsule)
            .frame(minWidth: CategoryPage.headTargetSize, minHeight: CategoryPage.headTargetSize)
            .contentShape(.rect)
            #else
            Image(systemName: "arrow.right")
                .font(.body.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(width: CategoryPage.headControlSize, height: CategoryPage.headControlSize)
                .background(Color.accentFill, in: .circle)
                // v18: a 44-pt target around the 34-pt circle.
                .frame(minWidth: CategoryPage.headTargetSize, minHeight: CategoryPage.headTargetSize)
                .contentShape(.rect)
                .padding(.horizontal, -CategoryPage.headTargetOutset)
            #endif
        }
        .buttonStyle(.thaliaPress(scale: 0.92))
        .help(headNextTitle)
        .accessibilityLabel(headNextTitle)
    }

    /// v13 (H2): the title in the display role; below it the key and the progress sentence. v16: the key as coloured,
    /// rounded text ("1.1 · Noch 1 offen") – the ring already carries the goal's colour.
    private func headTitle(_ entry: CategoryDay) -> some View {
        let sentence: String = progressSentence(entry)
        return VStack(alignment: .leading, spacing: Space.xxs) {
            Text(category.title)
                .font(.displayTitle)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                // v18: VoiceOver's "Überschriften" rotor finds the category.
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(category.key)
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(GoalPalette.ink(goal: category.key))
                    .fixedSize()
                if entry.knockedOut || entry.overridden {
                    Image(systemName: entry.overridden ? "hand.raised.fill" : "exclamationmark.octagon.fill")
                        .font(.rowMeta)
                        .foregroundStyle(GoalPalette.ink(goal: category.key))
                        .accessibilityLabel(entry.overridden ? "Eigene Wertung" : "Null-Regel")
                }
                Text("·")
                    .font(.rowDetail)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                Text(sentence)
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .contentTransition(.numericText())
                    .animation(numberAnimation, value: sentence)
                    .accessibilityLabel(spokenStatus(entry))
            }
        }
    }
}

/// v13 (H3): what the head's `.success` watches – a category becoming complete on the same day (not a page that
/// moves to another day).
private struct CategoryCompletion: Equatable {
    let day: DayKey
    let complete: Bool
}

/// The ring in a category head. v13 (H2, H5): the signature ring in the goal's colour, 44 pt, with "3/4" (recorded
/// of due) in the middle in rounded tabular digits; it fills on appear and the count rolls.
private struct CategoryHeadRing: View {
    let entry: CategoryDay
    var tint: Color = Brand.accent
    var size: CGFloat = CategoryHeadRing.standardSize

    static let standardSize: CGFloat = 44

    private var fill: Double { entry.due > 0 ? entry.fill : 0 }

    private var countText: String {
        guard entry.due > 0 else { return "–" }
        return "\(entry.due - entry.blank)/\(entry.due)"
    }

    var body: some View {
        ProgressRing(progress: fill, tint: tint, lineWidth: 5, track: tint.opacity(0.25)) {
            Text(countText)
                .font(.system(.caption, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
                .padding(.horizontal, 6)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: Items

/// One item with its marks as direct buttons – no cycling, no holding (U5.2, U18.2). At least
/// 640 pt wide (Mac, iPad) the buttons stand to the right of the title (R61).
struct ItemMarkRow: View {
    let item: PlanItem
    let context: WeekContext
    let day: DayKey
    @Environment(AppModel.self) private var app
    @State private var confirmsDelete = false
    /// v18: answered rows fold into one line – the device setting (the head's ⋯ "Bewertete aufklappen").
    @AppStorage(TodaySettings.foldAnsweredKey) private var foldAnswered = true
    /// v18: the row shows its answer as one line (title and pill). It starts folded when the item already has a mark;
    /// the pill opens it. v19 (owner, 23 Dec.): a mark set now leaves the row open – folding at once shrank the list
    /// under the finger, the next item jumped up. It folds when the visit ends (`foldAfterAnswer`).
    @State private var folded: Bool
    /// v18: the day the fold last looked at – another day's marks fold at once, without the wait.
    @State private var foldDay: DayKey
    /// v19: the page visit the fold last looked at (`TodayContent.visit`).
    @Environment(\.todayVisit) private var visit
    @State private var foldVisit: Int?
    #if os(macOS)
    /// v11 P4.1 (Mac): the width the row was given. A row that needs 640 pt (ViewThatFits with a minimum) made
    /// the Mac list – and with it the page and the split view – at least that wide, past a 1024 pt window
    /// (CI runs 27–39). The row now takes the width it gets and picks its layout from it.
    @State private var rowWidth: CGFloat = 0
    #endif
    #if os(iOS)
    /// v18: compact width (iPhone, iPad in Slide Over) never fits the wide row – no need to build and measure it.
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    init(item: PlanItem, context: WeekContext, day: DayKey) {
        self.item = item
        self.context = context
        self.day = day
        // v18: a row that is already answered starts as one line.
        _folded = State(initialValue: context.mark(item, on: day) != nil)
        _foldDay = State(initialValue: day)
    }

    private var isProgress: Bool { item.schedule == .progress }

    /// Kv11: "buch" for an item linked to the reading list, "" for a reading item without a link ("Lesen 30 Min"),
    /// nil for every other item.
    private var readingKind: String? {
        let linked: String? = MeasureSource(raw: item.measureCode).listKind
            ?? context.measureRecord(code: item.measureCode)?.source.listKind
        return ListMath.readingRowKind(title: item.title, linkedKind: linked)
    }

    /// v18: the touch target around the folded row's pill.
    static let pillTarget: CGFloat = 44

    var body: some View {
        let mark: Mark? = context.mark(item, on: day)
        let options: [Mark] = context.options(item, on: day)
        let showsFolded: Bool = foldAnswered && folded && mark != nil && !options.isEmpty
        let voiceOver: MarkRowAccessibility = voiceOverRow(mark: mark, options: options)
        let reading: String? = readingKind
        VStack(alignment: .leading, spacing: 2) {
            rowContent(mark: mark, options: options, showsFolded: showsFolded)
                // v18: one VoiceOver stop per item – title, mark and details, the marks as actions.
                .modifier(voiceOver)
            // Kv11: a reading item names the books – all running ones, or only those read that day once folded.
            if let reading {
                DayBookLines(context: context, day: day, kind: reading.isEmpty ? nil : reading, onlyRead: showsFolded, indent: 2)
            }
        }
        .padding(.vertical, 2)
        .contextMenu { menu(mark: mark, options: options, reading: reading) }
        .weekItemDeleteDialog(item, isPresented: $confirmsDelete, app: app)
        // v19: an answered row folds when the page visit ends or the day changes – not when the mark is set.
        .onAppear { foldOnReturn(mark) }
        .task(id: FoldTrigger(day: day, mark: mark, visit: visit)) { await foldAfterAnswer(mark) }
    }

    /// v18: the row for VoiceOver – the title, the mark and its details, every allowed mark as an action.
    private func voiceOverRow(mark: Mark?, options: [Mark]) -> MarkRowAccessibility {
        MarkRowAccessibility(title: item.title, mark: mark, options: options, isProgress: isProgress,
                             detail: spokenDetail(options: options),
                             onDetails: { app.sheet = .item(item, day) },
                             set: { (value: Mark?) in app.setMark(value, item: item, day: day) })
    }

    /// v18: the answered row as one line, else the choices (R61's layouts).
    @ViewBuilder
    private func rowContent(mark: Mark?, options: [Mark], showsFolded: Bool) -> some View {
        if showsFolded, let shown = mark {
            foldedRow(mark: shown)
                .transition(.opacity)
        } else {
            layout(mark: mark, options: options)
                .transition(.opacity)
        }
    }

    /// v18: the title in one line and the mark as a pill – tapping the pill opens the four choices again. The context
    /// menu still sets any mark directly.
    private func foldedRow(mark: Mark) -> some View {
        HStack(alignment: .center, spacing: Space.m) {
            Text(item.title)
                .font(.body.weight(.medium))
                .thaliaLineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: unfold) {
                MarkPill(mark: mark, isProgress: isProgress)
                    .frame(minHeight: ItemMarkRow.pillTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.thaliaPress(scale: PressScale.small))
            .help("Bewertung ändern")
        }
        // Like the open row: a long title never asks the Mac list for more width (R61).
        .frame(minWidth: 0, idealWidth: 300, maxWidth: .infinity, alignment: .leading)
        #if os(macOS)
        // The row's width stays known while folded, so opening it shows the right layout at once (R61).
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            if abs(rowWidth - width) >= 1 { rowWidth = width }
        }
        #endif
    }

    /// v18: the pill opens the choices.
    private func unfold() {
        withMotion(Motion.reveal) { folded = false }
    }

    /// v19: a row that comes back into sight after its visit ended (scrolled away, then the page was left) folds before
    /// it shows, not half a second later in view.
    private func foldOnReturn(_ mark: Mark?) {
        guard let seen = foldVisit, seen != visit else { return }
        foldVisit = visit
        if mark != nil, !folded { folded = true }
    }

    /// v19: a new mark leaves the row open with its choices, so the next item stays where it was and can be marked at
    /// once (owner, 23 Dec.). The row folds when the visit ends – another page, another tab, Thalia in the background –
    /// half a second later, once the page has slid away; another day's answered rows fold at once. A cleared mark
    /// opens the row. Scrolling the row out of sight and back is the same visit: nothing changes.
    private func foldAfterAnswer(_ mark: Mark?) async {
        let otherDay: Bool = foldDay != day
        if otherDay { foldDay = day }
        // The first run (the row appearing) only notes the visit.
        let visitEnded: Bool = foldVisit != nil && foldVisit != visit
        if foldVisit != visit { foldVisit = visit }
        guard mark != nil else {
            if folded { folded = false }
            return
        }
        guard !folded else { return }
        if otherDay {
            // The page now shows another day: its answered rows fold at once.
            folded = true
            return
        }
        guard visitEnded else { return }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { folded = true }
    }

    /// v18: what VoiceOver says after the mark – the null rule, how the item counts, the week's quota or progress, a
    /// connected app's ✓, why nothing can be marked, the mark's note.
    private func spokenDetail(options: [Mark]) -> String {
        var parts: [String] = []
        if item.isKnockout { parts.append("Null-Regel") }
        if let kind = context.kindLabel(item) { parts.append(kind) }
        if let quota = context.quotaProgress(item) { parts.append(quotaLine(quota)) }
        if let progress = context.progress(item) { parts.append("Wochenziel \(percent(progress)) %") }
        if let derived = context.derivedMarkLabel(item, on: day) { parts.append(derived) }
        if options.isEmpty { parts.append(emptyText) }
        let note: String = context.markNote(item, on: day)
        if !note.isEmpty { parts.append(note) }
        return parts.joined(separator: ", ")
    }

    /// Buttons beside the title from 640 pt, else below it (R61).
    @ViewBuilder
    private func layout(mark: Mark?, options: [Mark]) -> some View {
        #if os(macOS)
        Group {
            if rowWidth >= 640 {
                wideRow(mark: mark, options: options)
            } else {
                narrowRow(mark: mark, options: options)
            }
        }
        .frame(minWidth: 0, idealWidth: 300, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            if abs(rowWidth - width) >= 1 { rowWidth = width }
        }
        .diagWidth("today row")
        #else
        // v18: on a compact width the stacked row directly – ViewThatFits built and measured the 640-pt row first for
        // every row on every update, and on an iPhone it never fits.
        if sizeClass == .compact {
            narrowRow(mark: mark, options: options)
        } else {
            ViewThatFits(in: .horizontal) {
                wideRow(mark: mark, options: options)
                    .frame(minWidth: 640)
                narrowRow(mark: mark, options: options)
            }
        }
        #endif
    }

    private func wideRow(mark: Mark?, options: [Mark]) -> some View {
        HStack(alignment: .center, spacing: 12) {
            details
                .frame(minWidth: 0, idealWidth: 300, maxWidth: .infinity, alignment: .leading)
            marks(mark: mark, options: options, compact: true)
                .frame(width: 300)
        }
    }

    private func narrowRow(mark: Mark?, options: [Mark]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            details
            #if os(macOS)
            // v11 P4.1 (Mac): the flat 300-pt buttons below the title – the large ones need 580 pt side by side
            // and kept the page wider than a 1024 pt window leaves it (CI run 41).
            marks(mark: mark, options: options, compact: true)
                .frame(maxWidth: 420, alignment: .leading)
            #else
            marks(mark: mark, options: options, compact: false)
            #endif
        }
    }

    /// Title, kind, week progress and the mark's note.
    private var details: some View {
        let note: String = context.markNote(item, on: day)
        let derived: String? = context.derivedMarkLabel(item, on: day)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.title)
                    .font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                if item.isKnockout {
                    Image(systemName: "exclamationmark.octagon")
                        .font(.rowMeta)
                        .foregroundStyle(Color.statusOrange)
                        .accessibilityLabel("Null-Regel")
                }
                Spacer(minLength: 4)
                // v16 (TASKS-v16 §4): grey and plain – the borderless style tinted the symbol like a link in every row.
                // v18: a 44-pt target (`InfoButton`).
                InfoButton(label: "Details zu \(item.title)") {
                    app.sheet = .item(item, day)
                }
            }
            meta
            if let derived {
                // v10 (§1.5.3): the ✓ comes from a connected app while there is no own mark.
                DerivedMarkNote(label: derived)
            }
            if !note.isEmpty {
                Text(note)
                    .font(.rowMeta)
                    .italic()
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func marks(mark: Mark?, options: [Mark], compact: Bool) -> some View {
        if options.isEmpty {
            Label(emptyText, systemImage: "wand.and.stars")
                .font(.rowMeta)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: compact ? .trailing : .leading)
        } else {
            MarkBar(mark: mark, options: options, suggestion: context.suggestion(item, on: day),
                    isProgress: isProgress, compact: compact) { app.setMark($0, item: item, day: day) }
        }
    }

    private var emptyText: String {
        context.isDerived(item) ? "Automatisch aus dem Wochenziel" : "Zählt heute nicht"
    }

    /// R9: marks and "Leeren" only where marking is possible; automatic items open their value.
    /// R63: edit and delete right here.
    @ViewBuilder
    private func menu(mark: Mark?, options: [Mark], reading: String?) -> some View {
        if !options.isEmpty {
            MarkMenu(current: mark, options: options) { app.setMark($0, item: item, day: day) }
            Divider()
        }
        // Kv11: the note first – one tap to the text field.
        Button(context.markNote(item, on: day).isEmpty ? "Notiz…" : "Notiz bearbeiten…", systemImage: "note.text") {
            app.sheet = .quickNote(.item(item, day))
        }
        if let valueSheet = MarkCell.valueSheet(for: item, context: context, day: day) {
            Button("Wert eintragen…", systemImage: "square.and.pencil") { app.sheet = valueSheet }
        }
        // Kv11: pages for each running book straight from the reading item.
        if let reading {
            ForEach(ListMath.dayBooks(items: context.listItems, progress: context.listProgress,
                                      kind: reading.isEmpty ? nil : reading, day: day, limit: 3)) { book in
                Button("Seiten · \(book.item.title)…", systemImage: "book") { app.sheet = .reading(day, itemID: book.id) }
            }
        }
        Divider()
        Button("Details…", systemImage: "info.circle") { app.sheet = .item(item, day) }
        Button("Bearbeiten…", systemImage: "pencil") { app.sheet = .editItem(item) }
        if item.isSecondary {
            Button("Doch wichtig", systemImage: "star") { app.store.setSecondary(item, false) }
        } else {
            Button("Als Nebensache", systemImage: "square.stack") { app.store.setSecondary(item, true) }
        }
        Divider()
        Button("Löschen…", systemImage: "trash", role: .destructive) { confirmsDelete = true }
    }

    /// "2 von 3 diese Woche"; v8: "2 von 3 diese Woche · ½ krank" (what's missing counts half).
    private func quotaLine(_ quota: (done: Int, target: Int)) -> String {
        let base: String = "\(quota.done) von \(quota.target) diese Woche"
        guard quota.done < quota.target, context.quotaShare(item) > 1e-9 else { return base }
        return base + " · ½ " + context.excusedWord(context.excusedDayList)
    }

    /// R64: the short kind label, the week's quota and progress.
    @ViewBuilder
    private var meta: some View {
        let kind: String? = context.kindLabel(item)
        let quota = context.quotaProgress(item)
        let progress = context.progress(item)
        if kind != nil || quota != nil || progress != nil {
            HStack(spacing: 8) {
                KindBadge(text: kind)
                if let quota {
                    Text(quotaLine(quota))
                        .font(.thaliaCaption2)
                        .foregroundStyle(quota.done >= quota.target ? Color.statusGreen : .secondary)
                }
                if let progress {
                    ProgressView(value: min(1, progress))
                        .tint(progress >= 1 ? Color.statusGreen : Brand.accent)
                        .frame(width: 60)
                    Text("Wochenziel \(percent(progress)) %")
                        .font(.thaliaCaption2)
                        .monospacedDigit()
                        .foregroundStyle(progress >= 1 ? Color.statusGreen : .secondary)
                }
            }
        }
    }
}

/// Erledigt · Teilweise · Nicht erledigt · Entfällt as equal choices. Tapping the selected one clears it. A
/// measurement's suggestion is outlined. Progress items: "Gearbeitet" / "Nicht heute" – the week decides the result
/// (U19). Once the row has an answer the other choices turn grey but stay tappable (R36). From accessibility text sizes
/// on, the choices stand 2 × 2 (R67).
/// v16 (TASKS-v16 §4): one track on the inset surface instead of four separate boxes – the chosen mark is a thumb in
/// its colour that slides from choice to choice (`matchedGeometryEffect`, `Motion.tap`), its corners concentric with
/// the track's.
struct MarkBar: View {
    let mark: Mark?
    let options: [Mark]
    var suggestion: Mark?
    var isProgress = false
    /// R61: flat choices with symbol and word side by side, for the wide row.
    var compact = false
    let onSet: (Mark?) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// v13 (H3): counts the taps that clear the mark – they answer with the selection tick (setting one answers in
    /// the choice with a light impact).
    @State private var clearCount = 0
    /// v16: the one thumb, shared by the choices of this row.
    @Namespace private var thumb

    /// v16: the room between the track's edge and the thumb.
    static let inset: CGFloat = 3

    /// R67: 2 × 2 from AX1 on, so no word is cut off.
    private var usesGrid: Bool {
        typeSize >= .accessibility1 && options.count > 2
    }

    /// v16: the track's corners; the thumb's are smaller by the inset, so both curves run parallel.
    private var trackRadius: CGFloat { compact ? 9 : 12 }

    var body: some View {
        Group {
            if usesGrid {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 0), GridItem(.flexible(), spacing: 0)], spacing: 0) {
                    choices
                }
            } else {
                HStack(spacing: 0) {
                    choices
                }
            }
        }
        .background(Color.surfaceInset, in: .rect(cornerRadius: trackRadius, style: .continuous))
        .animation(reduceMotion ? nil : Motion.tap, value: mark)
        .sensoryFeedback(.selection, trigger: clearCount)
    }

    private var choices: some View {
        ForEach(options, id: \.self) { option in
            MarkOptionButton(option: option, selected: mark == option, answered: mark != nil,
                             suggested: suggestion == option && mark == nil,
                             isProgress: isProgress, compact: compact,
                             thumbRadius: trackRadius - MarkBar.inset, thumb: thumb) {
                choose(option)
            }
        }
    }

    /// v13: tapping the chosen mark clears it, any other sets it.
    private func choose(_ option: Mark) {
        if mark == option {
            clearCount += 1
            onSet(nil)
        } else {
            onSet(option)
        }
    }
}

/// v18: VoiceOver's rotor "Offene Punkte" on a category page – one entry per shown item without a mark; the ids are
/// the rows' `ForEach` ids, so the rotor lands on the row.
private struct OpenItemsRotor: ViewModifier {
    let items: [PlanItem]

    func body(content: Content) -> some View {
        content
            .accessibilityRotor(Text("Offene Punkte")) {
                ForEach(items) { (item: PlanItem) in
                    AccessibilityRotorEntry(Text(item.title), id: item.id)
                }
            }
    }
}

/// v18: what an item row's fold waits on (`ItemMarkRow.foldAfterAnswer`) – its mark, the day it shows and (v19) the
/// page visit.
private struct FoldTrigger: Equatable {
    let day: DayKey
    let mark: Mark?
    let visit: Int
}

/// v18: a chosen mark as one short capsule – the folded row's answer: the mark's deep colour (`thumbFill`, as the
/// chosen thumb in `MarkBar`) with the word in white on it ("Erledigt", "Teilweise", "Nicht erledigt", "Entfällt";
/// progress items "Gearbeitet", "Nicht heute"). The row around it decides what a tap does.
struct MarkPill: View {
    let mark: Mark
    var isProgress = false
    /// The capsule's height grows with the text size; 26 pt at the standard size.
    @ScaledMetric(relativeTo: .caption2) private var height: CGFloat = 26

    var body: some View {
        Text(mark.label(progress: isProgress))
            .font(.badgeLabel)
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Space.m)
            .frame(minHeight: height)
            .background(Optional(mark).thumbFill, in: .capsule)
    }
}

/// v18: one VoiceOver stop for a markable row instead of title, ⓘ and four unnamed choices: the title as the label,
/// the mark ("offen" without one) and the row's details as the value, every allowed mark and "Offen" as actions
/// (swipe up or down, then double-tap). The row's own buttons are left out of the element – the actions do their
/// work, `onDetails` adds "Details und Notiz" for the ⓘ and is what a double-tap does (without it, a double-tap does
/// nothing – never a hidden choice). `ItemMarkRow` uses it; `title`, `mark` and `set` are enough
/// for other rows that mark an item (all four marks are offered then).
struct MarkRowAccessibility: ViewModifier {
    let title: String
    let mark: Mark?
    let options: [Mark]
    let isProgress: Bool
    let detail: String
    let onDetails: (() -> Void)?
    let set: (Mark?) -> Void

    init(title: String, mark: Mark?, options: [Mark] = Mark.allCases, isProgress: Bool = false, detail: String = "",
         onDetails: (() -> Void)? = nil, set: @escaping (Mark?) -> Void) {
        self.title = title
        self.mark = mark
        self.options = options
        self.isProgress = isProgress
        self.detail = detail
        self.onDetails = onDetails
        self.set = set
    }

    /// "Erledigt" · "offen", then the details ("Erledigt, 2 von 3 diese Woche").
    private var value: String {
        let state: String = mark?.label(progress: isProgress) ?? "offen"
        return detail.isEmpty ? state : state + ", " + detail
    }

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(value)
            // A double-tap opens the details. Without an action of its own VoiceOver would tap the row's middle and
            // could hit one of the hidden choices – a mark set by accident.
            .accessibilityAction {
                if let onDetails { onDetails() }
            }
            .accessibilityActions {
                ForEach(options, id: \.self) { (option: Mark) in
                    Button(option.label(progress: isProgress)) { set(option) }
                }
                if mark != nil {
                    Button("Offen") { set(nil) }
                }
                if let onDetails {
                    Button("Details und Notiz") { onDetails() }
                }
            }
    }
}

/// R35: where 1–4 mark the selected item (Mac, iPad), the choices name their key in the tooltip.
private struct MarkKeyHintsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var markKeyHints: Bool {
        get { self[MarkKeyHintsKey.self] }
        set { self[MarkKeyHintsKey.self] = newValue }
    }
}

extension Optional where Wrapped == Mark {
    /// v18: the chosen mark's thumb – the deep colours in light and dark mode alike, with white on them (5.1–5.6:1).
    /// Dark mode used the bright system colours with black glyphs, the loudest thing on the page. Unanswered symbols
    /// keep `textColor`, so open rows stay vivid.
    ///   Erledigt #1E7D3A · Teilweise #A85700 · Nicht erledigt #C62828 · Entfällt #6E6E73; no mark: clear.
    var thumbFill: Color {
        switch self {
        case .done?: return Color(red: 0x1E / 255, green: 0x7D / 255, blue: 0x3A / 255)
        case .partial?: return Color(red: 0xA8 / 255, green: 0x57 / 255, blue: 0x00 / 255)
        case .missed?: return Color(red: 0xC6 / 255, green: 0x28 / 255, blue: 0x28 / 255)
        case .notApplicable?: return Color(red: 0x6E / 255, green: 0x6E / 255, blue: 0x73 / 255)
        case nil: return Color.clear
        }
    }
}

/// One choice: symbol and word (W2.2 – it says what tapping does). Selected = the thumb in the mark's deep colour
/// (`thumbFill`) with white on it in both modes (v18), a measurement's suggestion = dashed outline, answered rows grey
/// (R36), unanswered = the symbol in the mark's colour on the track. Tapping the selected one clears it.
private struct MarkOptionButton: View {
    let option: Mark
    let selected: Bool
    let answered: Bool
    let suggested: Bool
    let isProgress: Bool
    let compact: Bool
    /// v16: the thumb's corners (the track's minus the inset).
    let thumbRadius: CGFloat
    /// v16: the row's one thumb.
    let thumb: Namespace.ID
    let action: () -> Void
    @Environment(\.markKeyHints) private var showsKeyHints
    @Environment(\.dynamicTypeSize) private var typeSize
    /// v13 (H3): counts the taps that set this mark – the symbol bounces and a light impact answers (clearing is
    /// answered by `MarkBar`).
    @State private var setCount = 0
    /// R67: the height grows with the system text size, identical at the standard size.
    @ScaledMetric(relativeTo: .body) private var regularHeight: CGFloat = 44
    /// v16: the symbol's box in the regular choice – as tall as the tallest symbol (½).
    @ScaledMetric(relativeTo: .subheadline) private var symbolBox: CGFloat = 18
    #if os(macOS)
    @ScaledMetric(relativeTo: .body) private var compactHeight: CGFloat = 30
    #else
    @ScaledMetric(relativeTo: .body) private var compactHeight: CGFloat = 34
    #endif

    static let thumbID = "today.mark.thumb"

    /// R44: the mark's readable colour (assets "Mark…Text") – the symbol and the outline while not chosen.
    private var textTint: Color { Optional(option).textColor }

    /// R36: another choice of this row is chosen.
    private var isMuted: Bool { answered && !selected }

    /// R61: 34 pt in the wide row (a little flatter on the Mac), else 44 pt – the whole track's height, so every
    /// choice keeps a full touch target.
    private var height: CGFloat {
        compact ? compactHeight : regularHeight
    }

    /// R67: two lines for the word at accessibility sizes (2 × 2), else one.
    private var wordLines: Int {
        typeSize >= .accessibility1 ? 2 : 1
    }

    /// The symbol: white on the thumb once chosen (v18, both modes), grey in an answered row, else in the mark's colour.
    private var symbolColor: Color {
        if selected { return Color.white }
        return isMuted ? Color.secondary : textTint
    }

    /// The word: white on the thumb once chosen (v18, both modes), grey in an answered row, else primary.
    private var wordColor: Color {
        if selected { return Color.white }
        return isMuted ? Color.secondary : Color.primary
    }

    /// The thumb: the mark's deep colour in both modes ("Entfällt" an opaque grey) – white on it 5.1–5.6:1 (v18).
    private var fill: Color {
        Optional(option).thumbFill
    }

    private var hint: String {
        if selected { return "Leert die Bewertung" }
        return suggested ? "Vorschlag aus dem Messwert" : ""
    }

    private var thumbShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
    }

    var body: some View {
        Button(action: tap) {
            face
                .frame(maxWidth: .infinity, minHeight: height)
                .background {
                    if selected {
                        thumbShape
                            .fill(fill)
                            .padding(MarkBar.inset)
                            .matchedGeometryEffect(id: MarkOptionButton.thumbID, in: thumb)
                    }
                }
                .overlay {
                    if suggested {
                        thumbShape
                            .strokeBorder(textTint, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            .padding(MarkBar.inset)
                    }
                }
                .contentShape(.rect)
        }
        // v16: the segment gives a little under the finger – the thumb with it, like the system's segmented control.
        .buttonStyle(.thaliaPress(scale: 0.95))
        .sensoryFeedback(.impact(weight: .light), trigger: setCount)
        .help(helpText)
        .accessibilityLabel(word)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(hint)
    }

    /// v13: a tap on a mark that isn't chosen sets it: count it for the bounce and the impact, then act.
    private func tap() {
        if !selected { setCount += 1 }
        action()
    }

    @ViewBuilder
    private var face: some View {
        if compact {
            HStack(spacing: Space.xs) {
                Image(systemName: symbol)
                    .font(.thaliaCaption.weight(.bold))
                    .foregroundStyle(symbolColor)
                    .symbolEffect(.bounce, value: setCount)
                Text(word)
                    .font(.badgeLabel)
                    .foregroundStyle(wordColor)
                    .lineLimit(wordLines)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, Space.s)
        } else {
            VStack(spacing: Space.xxs) {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(symbolColor)
                    .symbolEffect(.bounce, value: setCount)
                    // v16: one box for ✓, ½, ✗ and – (their heights differ), so the four words share one line.
                    .frame(height: symbolBox)
                Text(word)
                    .font(.badgeLabel)
                    .foregroundStyle(wordColor)
                    .lineLimit(wordLines)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, Space.xs)
            .padding(.vertical, MarkBar.inset + Space.xxs)
        }
    }

    private var symbol: String {
        switch option {
        case .done: return "checkmark"
        case .partial: return "circle.lefthalf.filled"
        case .missed: return "xmark"
        case .notApplicable: return isProgress ? "moon.zzz" : "minus"
        }
    }

    /// R43: "Erledigt" · "Teilweise" · "Nicht erledigt" · "Entfällt"; progress items "Gearbeitet" ·
    /// "Nicht heute".
    private var word: String {
        option.label(progress: isProgress)
    }

    /// The key that sets this mark (R35).
    private var keyNumber: Int {
        switch option {
        case .done: return 1
        case .partial: return 2
        case .missed: return 3
        case .notApplicable: return 4
        }
    }

    /// "Erledigt (1)" where the keys work, else the word.
    private var helpText: String {
        showsKeyHints ? "\(word) (\(keyNumber))" : word
    }
}

// MARK: Measurements

/// A measurement, filled in where it is (U5.1): − value + for numbers, a time picker for clock
/// times, quick power-hours for work. ⓘ opens history, Apple Health and single entries.
struct MeasureRow: View {
    let measure: MeasureDefinition
    let context: WeekContext
    let day: DayKey
    var healthSuggestion: Double?
    /// R37: false where the power-hours line sits right on the page – no second "Erfassen".
    var offersWorkButton = true

    @Environment(AppModel.self) private var app

    /// v18: the week's parsed record (`WeekContext.record`) – `measure.record` parses the stored strings on every read.
    private var record: MeasureRecord? { context.record(measure) }
    private var value: Double? { context.dayValue(measure, on: day) }
    private var isWeekly: Bool { record?.period == .week }

    /// H1: the value comes from Apple Health on the iPhone – nothing to type in here.
    // HEALTHSHARE: not on a day the iPhone shares (`isHealthElsewhere(_:on:)`, §1.4.7).
    private var isHealthElsewhere: Bool { value == nil && context.isHealthElsewhere(measure, on: day) }
    // HEALTHSHARE: the day's value is the one the iPhone shares – shown, never an input (§1.4.8).
    private var sharedValue: Double? { context.sharedHealthValue(measure, on: day) }
    // HEALTHSHARE: read on the iPhone, taken over nowhere ("Health am iPhone: … – dort übernehmen").
    private var phoneSuggestion: Double? { context.sharedHealthSuggestion(measure, on: day) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(measure.title)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let met = record.flatMap({ Measures.isMet($0, value: isWeekly ? context.weekValue(measure) : value) }) {
                    Image(systemName: met ? "checkmark.circle.fill" : "circle")
                        .font(.rowMeta)
                        .foregroundStyle(met ? Color.statusGreen : .secondary)
                        .accessibilityLabel(met ? "Ziel erreicht" : "Ziel noch nicht erreicht")
                }
                Spacer(minLength: 4)
                // v18: grey on the Mac too and a 44-pt target (`InfoButton`).
                InfoButton(label: "Verlauf und Details zu \(measure.title)") {
                    app.sheet = .measure(code: measure.code, day: day)
                }
            }
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(subtitle)
                        .font(.rowMeta)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if let healthSuggestion {
                        Button {
                            app.store.adoptHealth(code: measure.code, day: day, value: healthSuggestion)
                        } label: {
                            Label("Health: \(Format.measure(healthSuggestion, unit: measure.unit)) übernehmen", systemImage: "heart.text.square")
                                .font(.thaliaCaption2.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        // v18: a touchable size, in the accent – pink on its light pink fill read poorly.
                        .controlSize(.small)
                        .tint(Color.accentColor)
                    }
                    // HEALTHSHARE: only read – the iPhone takes it over (not next to this device's own suggestion).
                    if let phoneSuggestion, healthSuggestion == nil {
                        Text(context.healthShare.suggestionText(phoneSuggestion, unit: measure.unit))
                            .font(.thaliaCaption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 6)
                // HEALTHSHARE: a shared value is shown with "Eigenen Wert eintragen…", never typed over (§1.4.8).
                if let sharedValue {
                    SharedHealthInput(measure: measure, day: day, value: sharedValue, caption: context.healthShare.sharedCaption)
                } else if !isHealthElsewhere {
                    MeasureInput(measure: measure, context: context, day: day, offersWorkButton: offersWorkButton)
                }
            }
            // Kv11: a measure fed by the reading list names the books behind its pages.
            if let kind = record?.source.listKind {
                DayBookLines(context: context, day: day, kind: kind)
            }
        }
        .padding(.vertical, 2)
        .contextMenu { MeasureMenu(measure: measure, context: context, day: day) }
    }

    private var subtitle: String {
        if isHealthElsewhere { return WeekContext.healthElsewhereHint }
        var parts: [String] = []
        if let target = record?.target {
            parts.append("Ziel \(target.label)\(isWeekly ? " / Woche" : "")")
        } else if record?.isWork == true {
            parts.append("PH")
        } else if !measure.unit.isEmpty {
            parts.append(Units.display(measure.unit))
        }
        if isWeekly {
            parts.append("Woche \(context.weekValue(measure).map { Format.measure($0, unit: measure.unit) } ?? "0")")
        }
        // v10: a value from a connected app or the reading list says where it comes from.
        // HEALTHSHARE: so does a value the iPhone shares ("aus Health am iPhone").
        if sharedValue != nil {
            parts.append(context.healthShare.sharedCaption)
        } else if let source = context.valueSource(measure, on: day) {
            parts.append(ConnectedAppsTexts.fromSource(source))
        } else if record?.source.listKind != nil {
            parts.append("aus der Leseliste")
        }
        if measure.isSecondary { parts.append("Nebensache") }
        return parts.joined(separator: " · ")
    }
}

/// Context menu of a measurement: history, edit, priority, clear.
struct MeasureMenu: View {
    let measure: MeasureDefinition
    let context: WeekContext
    let day: DayKey
    @Environment(AppModel.self) private var app

    /// v10: the day's value is an own one – not the reading list's, not only a connected app's.
    private var hasOwnValue: Bool {
        // HEALTHSHARE: nor the value the iPhone shares.
        context.record(measure)?.source.listKind == nil && context.valueSource(measure, on: day) == nil
            && context.sharedHealthValue(measure, on: day) == nil
    }

    var body: some View {
        Button("Verlauf und Einträge…", systemImage: "chart.bar") { app.sheet = .measure(code: measure.code, day: day) }
        Button("Messwert bearbeiten…", systemImage: "pencil") { app.sheet = .editMeasure(measure, day.week, categoryKey: measure.categoryKey) }
        if measure.isSecondary {
            Button("Doch wichtig", systemImage: "star") { app.store.setSecondary(measure, false) }
        } else {
            Button("Als Nebensache", systemImage: "square.stack") { app.store.setSecondary(measure, true) }
        }
        // R2: spendings are deleted one by one, work comes from power-hours – neither is cleared here.
        if context.dayValue(measure, on: day) != nil, context.record(measure)?.isWork != true, !context.isExpense(measure), hasOwnValue {
            Button("Wert leeren", systemImage: "xmark.circle") { app.setValue(nil, for: measure, day: day) }
        }
        // v10: the reading list's pages are entered in "Lesen".
        if context.record(measure)?.source.listKind != nil {
            Button("Lesen…", systemImage: "book") { app.sheet = .reading(day, itemID: nil) }
        }
        // Kv11: a note on every measure – a day note "Gewicht: …".
        Divider()
        Button("Notiz…", systemImage: "note.text") { app.sheet = .quickNote(.topic(title: measure.title, day: day)) }
    }
}

/// Entering a measurement in place, in as few steps as possible (V7, V8, V10):
/// power-hours − / typed / + (hold + for quick amounts), clock times straight in the time picker,
/// text and numbers typed right in the row.
struct MeasureInput: View {
    let measure: MeasureDefinition
    let context: WeekContext
    let day: DayKey
    /// R37: false where the power-hours line ("Menge · Wofür · +") sits right below – then work
    /// shows only its value.
    var offersWorkButton = true

    @Environment(AppModel.self) private var app
    @State private var text = ""
    @State private var draftTime = Date()
    @FocusState private var focused: Bool
    /// v17: count the steps up and down – each one ticks under the finger.
    @State private var stepsUp = 0
    @State private var stepsDown = 0
    /// v18: the last value before this day (weight and other values that keep their last state) – fetched once per
    /// measurement and day in `.task`, never in `body`.
    @State private var lastValue: Double?

    /// v18: the week's parsed record (`WeekContext.record`) – `measure.record` parses the stored strings on every read.
    private var record: MeasureRecord? { context.record(measure) }
    private var value: Double? { context.dayValue(measure, on: day) }

    /// v18: a value that keeps its last state ("letzter", "schnitt" …) starts from the last one; a sum (Seiten,
    /// Schritte) starts at 0 each day.
    private var usesLastValue: Bool {
        guard let record else { return false }
        return record.aggregation != .sum
    }

    /// v18: the last value while the day has none yet – the field's placeholder, "Wie zuletzt" and the steps' start.
    private var shownLastValue: Double? {
        guard value == nil, usesLastValue else { return nil }
        return lastValue
    }

    /// v18: the last value is fetched again for another measurement or day, and once the day's value is cleared – not
    /// for a row that already has its value.
    private var lastValueTaskID: String {
        "\(measure.code)|\(day.description)|\(value == nil)"
    }

    private var workCategory: String? {
        if case .work(let category)? = record?.source { return category }
        return nil
    }

    var body: some View {
        if let workCategory {
            // K1: no bare + / − – power-hours are always entered with what they were for.
            HStack(spacing: 8) {
                Text(value.map { Format.powerHours($0) } ?? "0 PH")
                    .font(.system(.callout, design: .rounded).weight(.bold))
                    .monospacedDigit()
                // v13 (TASKS-v13 §1.3.1): no "Erfassen" while power-hours come from Theo. Kv12 wave 2: nor with power-hours
                // off („Mein Tracking“).
                if offersWorkButton && !context.workFromApps && context.tracking.usesPowerHours {
                    Button {
                        app.sheet = .work(WorkDraft(day: day, categoryKey: workCategory))
                    } label: {
                        Label("Erfassen", systemImage: "plus")
                            .font(.thaliaCaption.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .foregroundStyle(.white)
                            .background(Color.accentFill, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Power-Hours für \(measure.title) mit Beschreibung erfassen")
                }
            }
        } else if record?.source.listKind != nil {
            // v10 (§1.3.3): the pages are entered once, in the reading list.
            ReadingMeasureInput(measure: measure, context: context, day: day)
        } else if context.isExpense(measure) {
            Button {
                app.sheet = .expenses(day)
            } label: {
                Label(value.map { Format.euro($0) } ?? "Ausgabe", systemImage: "plus")
                    .font(.thaliaCaption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .foregroundStyle(.white)
                    .background(Color.accentFill, in: .capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ausgabe mit Betrag und Zweck erfassen")
        } else if record?.isTime ?? false {
            timeControl
        } else if record?.isText ?? false {
            textControl
        } else {
            stepper(step: Units.step(measure.unit), unitLabel: nil) { app.setValue($0, for: measure, day: day, toast: false) }
        }
    }

    // MARK: Number / PH

    /// W2.1: the buttons say what they do ("− 0,5" / "+ 0,5"), the field shows the unit, and the
    /// quick amounts sit behind a visible "…" instead of a hidden long press.
    /// v18: with no value today but a last one, the field shows it as its placeholder ("82,4") and "Wie zuletzt (82,4 kg)"
    /// below takes it over with one tap.
    private func stepper(step: Double, unitLabel: String?, set: @escaping (Double?) -> Void) -> some View {
        let unit: String = unitLabel ?? Units.display(measure.unit)
        let last: Double? = shownLastValue
        return VStack(alignment: .trailing, spacing: Space.xxs) {
            stepperRow(step: step, unit: unit, last: last, set: set)
            if let last {
                sameAsLastButton(last, set: set)
            }
        }
        .onAppear { text = value.map { Format.number($0) } ?? "" }
        .onChange(of: value) { _, newValue in
            if !focused { text = newValue.map { Format.number($0) } ?? "" }
        }
        .sensoryFeedback(.increase, trigger: stepsUp)
        .sensoryFeedback(.decrease, trigger: stepsDown)
        .task(id: lastValueTaskID) {
            let wanted: Bool = value == nil && usesLastValue
            lastValue = wanted ? app.store.lastValue(code: measure.code, before: day) : nil
        }
    }

    /// "Wie zuletzt (82,4 kg)": the last value for today, through the row's own setter.
    private func sameAsLastButton(_ last: Double, set: @escaping (Double?) -> Void) -> some View {
        Button("Wie zuletzt (\(Format.measure(last, unit: measure.unit)))") {
            text = Format.number(last)
            set(last)
        }
        .font(.thaliaCaption.weight(.semibold))
        .buttonStyle(.borderless)
        .accessibilityHint("Trägt den letzten Wert für diesen Tag ein")
    }

    /// − field + ⋯ on one line.
    private func stepperRow(step: Double, unit: String, last: Double?, set: @escaping (Double?) -> Void) -> some View {
        let placeholder: String = last.map { Format.number($0) } ?? "–"
        let lastHint: String = last.map { "Zuletzt \(Format.measure($0, unit: measure.unit))" } ?? ""
        return HStack(spacing: 5) {
            StepButton(title: "− \(Format.number(step))", prominent: false) {
                change(by: -step, set: set)
            }
            .disabled(currentAmount() <= 0)
            .accessibilityLabel("\(measure.title) minus \(Format.number(step)) \(unit)")
            HStack(spacing: 3) {
                TextField(placeholder, text: $text)
                    .multilineTextAlignment(.trailing)
                    .font(.system(.callout, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .decimalKeyboard()
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { commit(set) }
                    .onChange(of: focused) { _, isFocused in if !isFocused { commit(set) } }
                    // R31: the number pad has no Return – "Fertig" above it saves right away.
                    .keypadButton("Fertig", isActive: focused) {
                        commit(set)
                        focused = false
                    }
                    // v11 P5.6: what the field is – VoiceOver says itself that it can be edited.
                    .accessibilityLabel(unit.isEmpty ? measure.title : "\(measure.title) in \(unit)")
                    .accessibilityHint(lastHint)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.badgeLabel)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: 74)
            .padding(.vertical, 7)
            .padding(.horizontal, 6)
            // v18: the fields' one surface and radius (`surfaceInset`, `Radius.control`); focus shows as the accent edge.
            .background(Color.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .strokeBorder(focused ? Brand.accent : Color.clear, lineWidth: 1.5)
            }
            StepButton(title: "+ \(Format.number(step))", prominent: true) {
                change(by: step, set: set)
            }
            .accessibilityLabel("\(measure.title) plus \(Format.number(step)) \(unit)")
            Menu {
                Section("Dazuzählen") {
                    ForEach([1.0, 2.0, 5.0, 10.0].map { $0 * step }, id: \.self) { amount in
                        Button("+ \(Format.number(amount)) \(unit)") { change(by: amount, set: set) }
                    }
                }
                if value != nil {
                    Button("Leeren", systemImage: "arrow.counterclockwise", role: .destructive) {
                        text = ""
                        set(nil)
                    }
                }
            } label: {
                // v18: a 44-pt target (was 30 × 34).
                Image(systemName: "ellipsis")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .accessibilityLabel("Weitere Mengen für \(measure.title)")
        }
    }

    /// The typed text as a value (to the cent); nil when empty or unreadable.
    private func typedValue() -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return Format.parse(trimmed).map { ($0 * 100).rounded() / 100 }
    }

    /// What the steps start from: the typed value while typing, else the saved one (R31); v18: with none today the last
    /// one for a value that keeps its state ("+ 0,1" on 82,4 → 82,5), else 0 (sums).
    private func currentAmount() -> Double {
        if focused, let typed = typedValue() { return typed }
        if let value { return value }
        return shownLastValue ?? 0
    }

    /// "+ 0,5" / "− 0,5" / quick amounts: while typing, the typed value is saved first and the step
    /// counts from it ("4,5" typed, "+ 0,5" → 5) (R31).
    private func change(by delta: Double, set: (Double?) -> Void) {
        let base: Double = currentAmount()
        if focused { commit(set) }
        let result: Double = max(0, ((base + delta) * 100).rounded() / 100)
        text = Format.number(result)
        set(result)
        if delta > 0 { stepsUp += 1 } else { stepsDown += 1 }
    }

    /// v11 P5.19 (KR1-7): compared with the value as the field shows it, not the exact one – clicking into a field
    /// with 7,316 h and out again saves nothing (an own 7,32 would hide a value from Health for good). An emptied
    /// field still clears the value.
    private func commit(_ set: (Double?) -> Void) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let parsed: Double? = typedValue()
        guard trimmed.isEmpty || parsed != nil else {
            text = value.map { Format.number($0) } ?? ""
            return
        }
        let shown: Double? = value.flatMap { Format.parse(Format.number($0)) }
        guard parsed != shown else { return }
        set(parsed)
    }

    // MARK: Time (V8: no "now" – usually entered the next day)

    /// Minutes since midnight of a picked time, whole minutes (R29).
    private static func pickedMinutes(_ date: Date) -> Double {
        DayKey.minutes(of: date).rounded(.down)
    }

    @ViewBuilder
    private var timeControl: some View {
        if let value {
            DatePicker("", selection: Binding(
                get: { day.date(minutes: value) },
                set: { app.setValue(MeasureInput.pickedMinutes($0), for: measure, day: day, toast: false) }
            ), displayedComponents: .hourAndMinute)
            .labelsHidden()
            .thaliaDateLocale()
        } else {
            HStack(spacing: 6) {
                DatePicker("", selection: Binding(
                    get: { draftTime },
                    set: { newValue in
                        draftTime = newValue
                        app.setValue(MeasureInput.pickedMinutes(newValue), for: measure, day: day, toast: false)
                    }
                ), displayedComponents: .hourAndMinute)
                .labelsHidden()
                .thaliaDateLocale()
                .opacity(0.45)
                .accessibilityLabel("\(measure.title): Uhrzeit wählen")
                Button {
                    app.setValue(MeasureInput.pickedMinutes(draftTime), for: measure, day: day)
                } label: {
                    // v18: the 32-pt circle inside a 44-pt target.
                    Image(systemName: "checkmark")
                        .font(.callout.weight(.bold))
                        .frame(width: 32, height: 32)
                        .background(Brand.accent.opacity(0.15), in: .circle)
                        .foregroundStyle(Brand.accent)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(measure.title): diese Uhrzeit übernehmen")
            }
            .onAppear { draftTime = day.date(minutes: defaultMinutes) }
        }
    }

    /// The target time if there is one ("<=23:00" → 23:00), else 23:00 – a sensible starting point (R29).
    private var defaultMinutes: Double {
        record?.defaultClockMinutes ?? 23 * 60
    }

    // MARK: Text

    private var textControl: some View {
        TextField("eintragen", text: $text)
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 180)
            .focused($focused)
            .submitLabel(.done)
            .onSubmit { app.store.setDayText(code: measure.code, day: day, text: text) }
            .onChange(of: focused) { _, isFocused in
                if !isFocused { app.store.setDayText(code: measure.code, day: day, text: text) }
            }
            .onAppear { text = context.entries.last { $0.code == measure.code && $0.dayKey == day.string }?.text ?? "" }
    }
}

/// "− 0,5" / "+ 0,5": the step is written on the button.
struct StepButton: View {
    let title: String
    let prominent: Bool
    let action: () -> Void
    /// R67: grows with the system text size; identical at the standard size.
    @ScaledMetric(relativeTo: .footnote) private var fontSize: CGFloat = 12.5
    @ScaledMetric(relativeTo: .footnote) private var minWidth: CGFloat = 42
    @ScaledMetric(relativeTo: .footnote) private var minHeight: CGFloat = 34

    private var fill: AnyShapeStyle {
        prominent ? AnyShapeStyle(Color.accentFill) : AnyShapeStyle(Color.surfaceInset)
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(minWidth: minWidth, minHeight: minHeight)
                .padding(.horizontal, 4)
                .foregroundStyle(prominent ? Color.white : Color.primary)
                .background(fill, in: .rect(cornerRadius: Radius.control, style: .continuous))
        }
        // v17: a step gives a little under the finger (and ticks, `MeasureInput`).
        .buttonStyle(.thaliaPress(scale: 0.92))
    }
}

// MARK: Weekly goals (V2)

/// A weekly target: bar for the week with an even-pace marker (R47: work doesn't plan on free
/// days), what today added and, except for work, the value entered right here. Work is read-only –
/// the power-hours line follows right below (R37). The %-label explains how it counts.
/// v18: one bar style for every weekly target – "x von y" with the status as a pill over the week's status capsule
/// (`WeekCapsuleBar`), as in "Wochenziele" and Fokus; the input row under a „Heute“ eyebrow.
struct WeeklyGoalRow: View {
    let goal: WeeklyGoal
    let context: WeekContext
    let day: DayKey
    @State private var showsExplanation = false

    /// v18: the week's parsed record (`WeekContext.record`).
    private var record: MeasureRecord? { context.record(goal.measure) }
    private var isWork: Bool { record?.isWork == true }

    var body: some View {
        let weekValue: Double = context.weekValue(goal.measure) ?? 0
        let today: Double = context.dayValue(goal.measure, on: day) ?? 0
        let target: Target? = effectiveTarget
        let targetValue: Double = target?.scaleMax ?? 0
        let isLimit: Bool = target?.isLimit ?? false
        let fraction: Double = targetValue > 0 ? min(1, weekValue / targetValue) : 0
        // A limit ("≤ 6") is never "erreicht" – it is kept or exceeded (`status`). v11 P1.16: "erreicht" from the target
        // itself, like the report – a range or "= 3" compares both ways.
        let reached: Bool = !isLimit && targetValue > 0 && target?.isMet(weekValue) == true
        let pace: Pace? = context.pace(for: goal.measure)
        let status: PaceStatus? = paceStatus(pace, target: target, weekValue: weekValue)
        let hint: String? = scaledHint
        let barTint: Color = chipTint(status: status, reached: reached)
        let marker: Double? = barMarker(pace, target: targetValue, reached: reached)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(goal.item?.title ?? goal.measure.title)
                    .font(.body.weight(.semibold))
                Spacer(minLength: 6)
                percentButton(fraction: fraction, reached: reached, pace: pace, status: status)
            }
            amountsLine(weekValue: weekValue, target: target, status: status, reached: reached)
            WeekCapsuleBar(fraction: fraction, tint: barTint, marker: marker)
            if isWork {
                // Work has no input row – what today added stands under the bar ("heute +2 PH", "heute frei").
                Text(todayText(today))
                    .font(.rowMeta)
                    .foregroundStyle(Color.secondary)
                    .monospacedDigit()
            }
            if let hint {
                // v8: "4,8 statt 8 PH – 2 Tage krank".
                Label("Ziel \(hint)", systemImage: "calendar.badge.minus")
                    .font(.thaliaCaption2)
                    .foregroundStyle(.secondary)
            }
            // v10 (§1.2.4): "zählt für Ziel 5 · Bücher 3/10".
            CountsForLines(measure: goal.measure, context: context)
            if !isWork {
                inputRow(today: today)
            }
        }
        .padding(.vertical, 4)
        .contextMenu { MeasureMenu(measure: goal.measure, context: context, day: day) }
    }

    /// v18: "50 von 86 Stk." with the status as a pill ("im Plan", "hinter dem Plan") – the chip says "erreicht".
    private func amountsLine(weekValue: Double, target: Target?, status: PaceStatus?, reached: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(amountsText(weekValue, target: target))
                .font(.metricInline)
                .foregroundStyle(Color.primary)
                .thaliaNumber()
            if let status, !reached, status != .reached {
                StatusPill(status.label, tint: StatusTint(status))
            }
            Spacer(minLength: 0)
        }
    }

    /// v18: the input row – a „Heute“ eyebrow over what today added ("+2 Stk.", "noch nichts"), the input on the right.
    private func inputRow(today: Double) -> some View {
        HStack(alignment: .center, spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Heute")
                    .font(.eyebrow)
                    .foregroundStyle(Color.secondary)
                Text(todayAmount(today))
                    .font(.rowMeta)
                    .foregroundStyle(Color.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 6)
            // HEALTHSHARE: a value the iPhone shares is shown with "Eigenen Wert eintragen…", never typed over
            // (§1.4.8) – as in `MeasureRow`.
            if let shared = context.sharedHealthValue(goal.measure, on: day) {
                SharedHealthInput(measure: goal.measure, day: day, value: shared, caption: context.healthShare.sharedCaption)
            } else {
                MeasureInput(measure: goal.measure, context: context, day: day)
            }
        }
    }

    /// "62 %" / "erreicht" – a tap explains the bar and how the target counts. v11 P1.16: coloured by the status
    /// alone (`StatusTint`) – orange "hinter dem Plan" / "noch offen", red "nicht erreicht"; a limit says "im Rahmen" /
    /// "überschritten".
    private func percentButton(fraction: Double, reached: Bool, pace: Pace?, status: PaceStatus?) -> some View {
        let tint: Color = chipTint(status: status, reached: reached)
        return Button {
            showsExplanation = true
        } label: {
            Text(percentLabel(fraction: fraction, reached: reached, status: status))
                .font(.thaliaCaption.weight(.bold))
                .monospacedDigit()
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .foregroundStyle(reached ? Color.onStatusFill : tint)
                .background(reached ? tint : tint.opacity(0.14), in: .capsule)
        }
        .buttonStyle(.borderless)
        .accessibilityHint("Erklärt, wie das Wochenziel zählt")
        .popover(isPresented: $showsExplanation) {
            explanationView(reached: reached, pace: pace)
                .presentationCompactAdaptation(.popover)
        }
    }

    private func explanationView(reached: Bool, pace: Pace?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(explanation(reached: reached), systemImage: goal.item == nil ? "chart.bar" : "wand.and.stars")
            if let legend = paceLegend(pace, reached: reached) {
                // W3: the grey tick explained.
                Label(legend, systemImage: "line.diagonal")
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 320, alignment: .leading)
        .padding()
    }

    private var unit: String { isWork ? "PH" : goal.measure.unit }

    /// v8: the target as it counts this week – scaled for sick and holiday days.
    private var effectiveTarget: Target? {
        guard let record else { return nil }
        return context.effectiveTarget(record)
    }

    /// v11 P1.16: where the weekly target stands, by the report's rule (`PaceStatus.of`) – a limit "im Rahmen" /
    /// "überschritten", met "erreicht", else the pace's status ("im Plan", "hinter dem Plan", "noch offen", "nicht
    /// erreicht"); nil without a target that counts.
    private func paceStatus(_ pace: Pace?, target: Target?, weekValue: Double) -> PaceStatus? {
        guard let target, target.scaleMax > 0 else { return nil }
        if let pace { return PaceStatus.of(target: target, value: weekValue, pace: pace) }
        if target.isLimit { return PaceStatus.limit(isMet: target.isMet(weekValue)) }
        return target.isMet(weekValue) ? .reached : nil
    }

    /// The chip's colour: green once reached, grey when the target doesn't count, else the status colour.
    private func chipTint(status: PaceStatus?, reached: Bool) -> Color {
        if reached { return StatusTint(kind: .reached).color }
        if let record, record.target != nil, context.targetShare(record) <= 1e-9 { return .secondary }
        guard let status else { return Brand.accent }
        return StatusTint(status).color
    }

    /// v8: "4,8 statt 8 PH – 2 Tage krank" when sick or holiday days scale the target; "zählt nicht
    /// – 5 Tage krank" when none of its days counts.
    private var scaledHint: String? {
        context.weeklyTargetHint(code: goal.measure.code)
    }

    /// "62 %" · "erreicht"; v8: "zählt nicht" when every day of the target is a sick or holiday day; v11: a limit
    /// "im Rahmen" / "überschritten".
    private func percentLabel(fraction: Double, reached: Bool, status: PaceStatus?) -> String {
        if reached { return "erreicht" }
        if let record, record.target != nil, context.targetShare(record) <= 1e-9 { return "zählt nicht" }
        if let status, status == .withinLimit || status == .overLimit { return status.label }
        return "\(percent(fraction)) %"
    }

    /// "3 von 8 PH", "150 von 86 Stk." (v11 P1.7: rounded for the screen, the target in the direction of its
    /// comparison – `Format.amount`); v8: "3 PH in der Woche" when the target doesn't count this week (share 0).
    private func amountsText(_ weekValue: Double, target: Target?) -> String {
        guard let target, target.scaleMax > 0 else { return "\(amount(weekValue)) in der Woche" }
        return "\(Format.amount(weekValue, unit: unit)) von \(Format.amount(target: target, unit: unit))\(unitSuffix)"
    }

    /// The unit after "x von y": " PH", " Stk.", " €"; nothing for times.
    private var unitSuffix: String {
        if Units.isTime(unit) { return "" }
        if Units.normalized(unit) == "€" { return " €" }
        let shown: String = Units.display(unit)
        return shown.isEmpty ? "" : " " + shown
    }

    private func amount(_ value: Double) -> String {
        Format.measure(value, unit: unit)
    }

    /// "heute +2 PH" / "heute noch nichts"; v11 P5.7: work on a sick or holiday day "heute krank", on a free day
    /// "heute frei".
    private func todayText(_ today: Double) -> String {
        if today > 0 { return "heute +\(amount(today))" }
        if isWork {
            if context.isExcused(day) { return "heute \(context.excusedWord([day]))" }
            if !context.applies(goal.measure, on: day) { return "heute frei" }
        }
        return "heute noch nichts"
    }

    /// Where an even pace stands today, 0…1 of the bar.
    private func expectedFraction(_ pace: Pace?, target: Double) -> Double? {
        guard let pace, target > 0 else { return nil }
        return min(1, pace.expected / target)
    }

    /// v18: the bar's tick – none once reached or while nothing is due yet.
    private func barMarker(_ pace: Pace?, target: Double, reached: Bool) -> Double? {
        guard !reached, let expected = expectedFraction(pace, target: target), expected > 0 else { return nil }
        return expected
    }

    /// v18: what today added, under the „Heute“ eyebrow – "+2 Stk." / "noch nichts".
    private func todayAmount(_ today: Double) -> String {
        today > 0 ? "+\(amount(today))" : "noch nichts"
    }

    private func paceLegend(_ pace: Pace?, reached: Bool) -> String? {
        guard let pace, !reached, pace.expected > 0 else { return nil }
        return "Strich = Soll bis heute: \(amount(pace.expected)) (gleichmäßig über die geplanten Tage)"
    }

    /// V5: say plainly what counts and how.
    private func explanation(reached: Bool) -> String {
        guard goal.item != nil else { return "Wochenziel – ein Messwert, zählt nicht in die Wertung." }
        if reached { return "Automatisch: erreicht – jeder Tag mit Eintrag zählt als ✓." }
        if context.data.isComplete { return "Automatisch: Woche vorbei – Tage mit Eintrag zählen ½, ohne Eintrag ✗." }
        return "Automatisch: Tage mit Eintrag zählen als gearbeitet und werden am Wochenende (oder bei Erreichen) rückwirkend bewertet."
    }
}

// MARK: Day page

/// The last page: what doesn't belong to a category (notes, other measurements) and closing the day.
struct DayPage: View {
    let context: WeekContext
    let day: DayKey
    /// v16: the room the bars below take (iPhone pager).
    @Environment(\.todayPageBottomInset) private var bottomInset

    var body: some View {
        List {
            DayPageSections(context: context, day: day, showsMeasures: true)
        }
        .compactListSections()
        // v16 (TASKS-v16 §1): its first card starts where a category's head starts – no extra gap above it.
        .todayPageMargins(bottomInset: bottomInset)
    }
}

struct DayPageSections: View {
    let context: WeekContext
    let day: DayKey
    var showsMeasures = false
    @Environment(AppModel.self) private var app
    @Environment(HealthService.self) private var health
    @AppStorage(TodaySettings.askConditionalsKey) private var askConditionals = false
    /// v13 (H4): the day's ring grows with the text size (up to `maxRingSize`); 64 pt at the standard size.
    @ScaledMetric(relativeTo: .title2) private var ringSize: CGFloat = 64

    private static let maxRingSize: CGFloat = 96

    /// "Alles erfasst – bereit zum Abschließen." · "3 Punkte sind noch offen."
    private func openText(_ overall: DayOverall?) -> String {
        // v8: nothing is due on a sick or holiday day; closing it is optional.
        if context.isExcused(day) { return "\(context.excusedName(day)) – der Tag zählt nicht. Abschließen ist nicht nötig." }
        guard let overall else { return "" }
        if overall.blank == 0 { return "Alles erfasst – bereit zum Abschließen." }
        let count: String = overall.blank == 1 ? "1 Punkt ist" : "\(overall.blank) Punkte sind"
        return "\(count) noch offen."
    }

    /// v13 (H4): the head's title – "Abschluss", "Tag abgeschlossen", or the day type ("Krank") on a day that doesn't
    /// count.
    private func headTitle(closed: Bool) -> String {
        if context.isExcused(day) { return context.excusedName(day) }
        return closed ? "Tag abgeschlossen" : "Abschluss"
    }

    /// v13 (H4): the head's one sentence – what is open, the score once closed, or that the day doesn't count.
    private func headSentence(closed: Bool, overall: DayOverall?) -> String {
        if context.isExcused(day) { return "Der Tag zählt nicht. Abschließen ist nicht nötig." }
        if closed { return "Tageswertung \(Format.score(overall?.score, outOf: true))" }
        return openText(overall)
    }

    /// v13: the day type's symbol in the head's ring on a sick or holiday day (v8).
    private var excusedSymbol: String? {
        context.isExcused(day) ? DayTypes.symbol(for: context.dayType(day)) : nil
    }

    var body: some View {
        let closed: Bool = context.isClosed(day)
        let overall: DayOverall? = context.score.days[day]
        let loose = context.measures.filter { $0.categoryKey.isEmpty && $0.days.contains(day.weekday) }
        let waiting = askConditionals ? context.unansweredConditionals(on: day) : []

        if context.hasPlan {
            Section {
                VStack(alignment: .leading, spacing: Space.m) {
                    closingHead(closed: closed, overall: overall)
                    // v13: the one primary action of the page.
                    Button {
                        app.sheet = .closeDay(day)
                    } label: {
                        Label(closed ? "Abschluss ansehen" : "Tag abschließen", systemImage: closed ? "checkmark.seal" : "moon.stars")
                            .frame(maxWidth: .infinity)
                    }
                    .thaliaPrimaryAction()
                }
                .padding(.vertical, Space.xs)
                // CI run 56: the row's separator began at the button's title (mid-row on the Mac) – it starts at the row's edge.
                .alignmentGuide(.listRowSeparatorLeading) { d in d[.leading] }
                if !waiting.isEmpty {
                    Button {
                        app.sheet = .conditionals(day)
                    } label: {
                        Label("Bedingte Punkte abfragen (\(waiting.count))", systemImage: "questionmark.circle")
                    }
                }
                let tickable: [PlanItem] = context.tickable(context.items(on: day).filter { !$0.isSecondary && !context.isQuotaMetElsewhere($0, on: day) }, on: day)
                if !tickable.isEmpty, !closed {
                    QuickAllMenu(items: tickable, day: day, context: context, scope: "heute", title: "Alle offenen Punkte des Tages …")
                }
            } footer: {
                // v13 (H4): the explanation as one calm line – only while there is a score to wait for.
                if !closed, !context.isExcused(day) {
                    InfoNote("Die Tageswertung erscheint, wenn der Tag abgeschlossen ist.")
                }
            }
        }

        // v14 (TASKS-v14 §1.1): what every connected app delivered for the day, read only.
        AppDaySection(context: context, day: day)

        // v10 (§1.5.3): power-hours from another app without a category – shown, counted nowhere.
        UnassignedWorkSection(context: context, day: day)

        if showsMeasures, !loose.isEmpty {
            Section {
                ForEach(loose) { measure in
                    MeasureRow(measure: measure, context: context, day: day,
                               healthSuggestion: context.dayValue(measure, on: day) == nil ? health.suggestion(code: measure.code, day: day) : nil)
                }
            } header: {
                SectionHeader("Weitere Messwerte")
            }
        }

        Section {
            ForEach(context.notes(on: day)) { note in
                // v18: a real button – reachable with the Mac's keyboard and VoiceOver's press, lit under the finger.
                Button {
                    app.sheet = .note(note, day)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.text)
                                .foregroundStyle(Color.primary)
                            Text(note.kind.label)
                                .font(.rowMeta)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: note.kind.symbol)
                            .foregroundStyle(Brand.accent)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.thaliaRowPress)
                .accessibilityHint("Öffnet die Notiz")
                .swipeActions(edge: .trailing) {
                    Button("Löschen", systemImage: "trash", role: .destructive) { app.trash([note]) }
                }
                // v11 P5.13: with the mouse, too – like every other swipe row.
                .contextMenu {
                    Button("Bearbeiten…", systemImage: "pencil") { app.sheet = .note(note, day) }
                    Button("Löschen", systemImage: "trash", role: .destructive) { app.trash([note]) }
                }
            }
            Button {
                app.sheet = .note(nil, day)
            } label: {
                Label("Notiz, Auslöser, Erfolg oder Idee", systemImage: "plus")
            }
        } header: {
            SectionHeader("Notizen")
        }
    }

    /// v13 (H4): the page's head – the day's signature ring in the accent ("73 %" erfasst, the score once closed, the
    /// day type's symbol on a day that doesn't count), the title in the display role and one sentence.
    private func closingHead(closed: Bool, overall: DayOverall?) -> some View {
        let shownScore: Double? = closed ? overall?.score : nil
        let sentence: String = headSentence(closed: closed, overall: overall)
        let size: CGFloat = min(ringSize, DayPageSections.maxRingSize)
        return HStack(alignment: .center, spacing: Space.l) {
            FillRing(fill: overall?.coverage ?? 0, score: shownScore, size: size, lineWidth: 7,
                     excusedSymbol: excusedSymbol, showsValue: true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    if closed {
                        Image(systemName: "checkmark.seal.fill")
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(Brand.accent)
                            .accessibilityHidden(true)
                    }
                    Text(headTitle(closed: closed))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.displayTitle)
                if !sentence.isEmpty {
                    Text(sentence)
                        .font(.rowDetail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A logged power-hour entry with its description editable right in the list (V10).
struct InlineWorkRow: View {
    let block: WorkBlock
    let categoryTitle: String
    @Environment(AppModel.self) private var app
    @State private var task = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Menu {
                Section("Menge") {
                    ForEach(PowerHour.quick, id: \.self) { value in
                        Button(Format.powerHours(value)) { app.store.setPowerHours(block, value) }
                    }
                }
                Button("+ 0,25 PH", systemImage: "plus") { app.store.setPowerHours(block, block.hours + 0.25) }
                Button("− 0,25 PH", systemImage: "minus") { app.store.setPowerHours(block, block.hours - 0.25) }
                    .disabled(block.hours <= 0.25)
            } label: {
                VStack(spacing: 0) {
                    Text(Format.number(block.hours))
                        .font(.system(.headline, design: .rounded))
                        .monospacedDigit()
                    Text("PH ▾")
                        .font(.badgeLabel)
                        .foregroundStyle(.secondary)
                }
                .frame(width: 48, height: 40)
                .background(GoalPalette.color(category: block.categoryKey).opacity(0.12), in: .rect(cornerRadius: Radius.control, style: .continuous))
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .accessibilityLabel("Menge \(Format.powerHours(block.hours)) ändern")
            VStack(alignment: .leading, spacing: 2) {
                TextField(block.task.isEmpty ? "Beschreibung fehlt – woran?" : "Wofür?", text: $task)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(commitTask)
                    .onChange(of: focused) { _, isFocused in if !isFocused { commitTask() } }
                HStack(spacing: 6) {
                    KeyBadge(key: block.categoryKey)
                    Text(categoryTitle)
                        .font(.rowMeta)
                        .foregroundStyle(.secondary)
                        .thaliaLineLimit(1)
                    if block.task.isEmpty {
                        Label("Beschreibung fehlt", systemImage: "exclamationmark.triangle.fill")
                            .font(.badgeLabel)
                            .foregroundStyle(Color.statusOrange)
                    }
                }
            }
        }
        .onAppear { task = block.task }
        // Changes from elsewhere (sheet, other device) show up while the field isn't being edited.
        .onChange(of: block.task) { _, newValue in
            if !focused { task = newValue }
        }
        .swipeActions(edge: .trailing) {
            Button("Löschen", systemImage: "trash", role: .destructive) { app.trash([block]) }
        }
        .contextMenu {
            Button("Ergebnis und nächster Schritt…", systemImage: "square.and.pencil") {
                app.sheet = .work(WorkDraft(block: block, day: DayKey(block.dayKey) ?? app.today, categoryKey: block.categoryKey))
            }
            Button("Löschen", systemImage: "trash", role: .destructive) { app.trash([block]) }
        }
    }

    /// R21/K1: an emptied field puts the old description back – power-hours always say what for.
    private func commitTask() {
        if !app.store.setTask(block, task) {
            task = block.task
        }
    }
}

/// A new entry in one line: amount, description (with suggestions), add (V10). The suggestions are
/// loaded once (on appearing and when typing starts); typing only filters them (R32).
struct NewWorkRow: View {
    let categoryKey: String
    let day: DayKey
    @Environment(AppModel.self) private var app
    @State private var powerHours: Double = 1
    @State private var task = ""
    @State private var suggestions: [String] = []
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(PowerHour.quick, id: \.self) { value in
                        Button(Format.powerHours(value)) { powerHours = value }
                    }
                } label: {
                    Text(Format.powerHours(powerHours))
                        .font(.callout.weight(.bold))
                        .monospacedDigit()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Brand.accent.opacity(0.14), in: .capsule)
                        .foregroundStyle(Brand.accent)
                }
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .accessibilityLabel("Menge: \(Format.powerHours(powerHours))")
                TextField("Wofür? (Pflicht)", text: $task)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(add)
                Button(action: add) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(canAdd ? Brand.accent : Color.secondary.opacity(0.5))
                }
                .buttonStyle(.plain)
                .disabled(!canAdd)
                .accessibilityLabel("Power-Hours erfassen")
                .accessibilityHint(canAdd ? "" : "Erst angeben, woran du gearbeitet hast")
            }
            if focused || !task.isEmpty {
                SuggestionChips(suggestions: suggestions, typed: task, selected: task, limit: 4) { suggestion in
                    task = suggestion
                }
            }
        }
        .padding(.vertical, 2)
        .onAppear(perform: loadSuggestions)
        .onChange(of: focused) { _, isFocused in
            if isFocused { loadSuggestions() }
        }
    }

    private func loadSuggestions() {
        suggestions = app.store.workSuggestions(categoryKey: categoryKey)
    }

    private var canAdd: Bool { !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func add() {
        guard canAdd else { return }
        app.addPowerHours(powerHours, categoryKey: categoryKey, task: task, day: day)
        task = ""
        focused = false
    }
}

/// One tap for all open items (V4): ✓ ½ ✗, or clear – with Undo.
struct QuickAllMenu: View {
    let items: [PlanItem]
    let day: DayKey
    let context: WeekContext
    let scope: String
    /// Shown as a labelled row (day page) instead of the icon.
    var title: String?
    @Environment(AppModel.self) private var app

    var body: some View {
        let open: [PlanItem] = items.filter { context.mark($0, on: day) == nil }
        let marked: [PlanItem] = items.filter { context.recordedMark($0, on: day) != nil }
        Menu {
            Section("Alle offenen (\(open.count))") {
                Button("✓ Erledigt", systemImage: "checkmark.circle") { app.setAll(.done, items: open, day: day, scope: scope) }
                Button("½ Teilweise", systemImage: "circle.lefthalf.filled") { app.setAll(.partial, items: open, day: day, scope: scope) }
                Button("✗ Nicht erledigt", systemImage: "xmark.circle") { app.setAll(.missed, items: open, day: day, scope: scope) }
            }
            .disabled(open.isEmpty)
            Button("Alle leeren (\(marked.count))", systemImage: "circle.dashed", role: .destructive) {
                app.setAll(nil, items: marked, day: day, scope: scope)
            }
            .disabled(marked.isEmpty)
        } label: {
            if let title {
                Label(title, systemImage: "checklist")
            } else {
                Image(systemName: "checklist")
                    .font(.body)
                    .foregroundStyle(Brand.accent)
            }
        }
        .menuIndicator(.hidden)
        .buttonStyle(.borderless)
        .accessibilityLabel("Alle Punkte von \(scope) auf einmal setzen")
    }
}

/// K2: a spending in one line – amount, what for (required), add. Suggestions from the last months,
/// loaded once (R32); a valid amount plus a tap on one saves right away. With `editing` set (a tap
/// on a spending, R46) the fields hold that spending and "Sichern" changes it.
struct ExpenseInputRow: View {
    let measure: MeasureDefinition
    let context: WeekContext
    let day: DayKey
    @Binding var editing: MeasureEntry?
    @Environment(AppModel.self) private var app
    @State private var amount = ""
    @State private var what = ""
    @State private var suggestions: [String] = []
    @FocusState private var focus: Field?

    private enum Field: Hashable { case amount, what }

    init(measure: MeasureDefinition, context: WeekContext, day: DayKey, editing: Binding<MeasureEntry?>) {
        self.measure = measure
        self.context = context
        self.day = day
        self._editing = editing
    }

    /// The spending being changed, if it belongs to this measurement.
    private var editedEntry: MeasureEntry? {
        guard let entry = editing, entry.code == measure.code else { return nil }
        return entry
    }

    private var parsedAmount: Double? {
        guard let value = Format.parse(amount), value > 0, value.isFinite else { return nil }
        return value
    }

    private var canAdd: Bool {
        parsedAmount != nil && !what.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var plusColor: Color {
        canAdd ? GoalPalette.color(goal: "8") : Color.secondary.opacity(0.5)
    }

    var body: some View {
        if context.spendingInFinn && editedEntry == nil {
            finnRow
        } else {
            inputRow
        }
    }

    /// v13 (TASKS-v13 §1.3.2): spending is entered in Finn – no amount field. v14 (TASKS-v14 §1.2): once Finn delivers
    /// its amounts, the day's total ("heute 42,30 €", Finn's groups below as "aus Finn") like Theo's power-hours; before
    /// that Finn's "eingetragen". Own older spendings stay below and open here again when tapped.
    @ViewBuilder
    private var finnRow: some View {
        let logged: Bool? = context.finnLogged(on: day)
        HStack(alignment: .firstTextBaseline) {
            Text(measure.title)
                .font(.body.weight(.medium))
            Spacer(minLength: 6)
            if context.finnDeliversSpending {
                if logged == true {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("In Finn eingetragen")
                }
                Text("heute \(Format.euro(context.dayValue(measure, on: day) ?? 0))")
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
            } else {
                Label(GlanceText.finnStatus(logged, day: day, today: context.today),
                      systemImage: logged == true ? "checkmark.circle.fill" : "arrow.left.arrow.right")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            // v18: grey on the Mac too and a 44-pt target (`InfoButton`).
            InfoButton(label: "Alle Ausgaben der Woche") {
                app.sheet = .expenses(day)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var inputRow: some View {
        let total: Double = context.dayValue(measure, on: day) ?? 0
        let isEditing: Bool = editedEntry != nil
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(measure.title)
                    .font(.body.weight(.medium))
                Spacer(minLength: 6)
                Text("heute \(Format.euro(total))")
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                // v18: grey on the Mac too and a 44-pt target (`InfoButton`).
                InfoButton(label: "Alle Ausgaben der Woche") {
                    app.sheet = .expenses(day)
                }
            }
            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    TextField("Betrag", text: $amount)
                        .multilineTextAlignment(.trailing)
                        .font(.system(.callout, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .decimalKeyboard()
                        .focused($focus, equals: .amount)
                        .submitLabel(.next)
                        .onSubmit { focus = .what }
                        // R31: the number pad has no Return – "Weiter" goes on to "Wofür".
                        .keypadButton("Weiter", isActive: focus == .amount) { focus = .what }
                    Text("€")
                        .font(.thaliaCaption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 92)
                .padding(.vertical, 7)
                .padding(.horizontal, 6)
                .background(Color.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
                TextField("Wofür? (Pflicht)", text: $what)
                    .focused($focus, equals: .what)
                    .submitLabel(.done)
                    .onSubmit(submit)
                    .keypadButton("Fertig", isActive: focus == .what) { submit() }
                    .padding(.vertical, 7)
                    .padding(.horizontal, 8)
                    .background(Color.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
                if !isEditing {
                    Button(action: add) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(plusColor)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canAdd)
                    .accessibilityLabel("Ausgabe erfassen")
                    .accessibilityHint(canAdd ? "" : "Erst Betrag und Wofür angeben")
                }
            }
            if isEditing {
                HStack(spacing: 10) {
                    Label("Ausgabe ändern", systemImage: "pencil")
                        .font(.thaliaCaption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 6)
                    Button("Abbrechen", action: cancelEdit)
                        .font(.rowMeta)
                        .buttonStyle(.borderless)
                    Button("Sichern", action: save)
                        .font(.callout.weight(.semibold))
                        .thaliaPrimaryAction(size: .small)
                        .disabled(!canAdd)
                }
            }
            if focus != nil {
                SuggestionChips(suggestions: suggestions, typed: what, selected: what, onPick: pick)
            }
        }
        .padding(.vertical, 2)
        .onAppear {
            loadSuggestions()
            if editedEntry != nil { fillFromEditing() }
        }
        .onChange(of: focus) { previous, current in
            if previous == nil && current != nil { loadSuggestions() }
        }
        .onChange(of: editedEntry?.uuid) { _, _ in
            fillFromEditing()
        }
    }

    /// R32: once per appearance and when typing starts – never per keystroke.
    private func loadSuggestions() {
        suggestions = app.store.expenseSuggestions(code: measure.code, through: day)
    }

    /// A tap on a suggestion: with a valid amount the spending is saved at once (R32).
    private func pick(_ suggestion: String) {
        what = suggestion
        if editedEntry == nil, canAdd {
            add()
        } else if parsedAmount == nil {
            focus = .amount
        }
    }

    private func submit() {
        if editedEntry != nil {
            save()
        } else {
            add()
        }
    }

    private func add() {
        guard canAdd, let value = parsedAmount else { return }
        app.addExpense(value, what: what, measure: measure, day: day)
        amount = ""
        what = ""
        focus = .amount
    }

    /// R46: the spending being edited gets amount and "Wofür"; Undo in the toast.
    private func save() {
        guard canAdd, let value = parsedAmount, let entry = editedEntry else { return }
        let entryDay: DayKey = DayKey(entry.dayKey) ?? day
        app.updateExpense(entry, amount: value, what: what, day: entryDay)
        editing = nil
        amount = ""
        what = ""
        focus = nil
    }

    private func cancelEdit() {
        editing = nil
        amount = ""
        what = ""
        focus = nil
    }

    /// The fields take the spending to change; without one they are emptied.
    private func fillFromEditing() {
        guard let entry = editedEntry else {
            amount = ""
            what = ""
            return
        }
        amount = Format.number(entry.value ?? 0, decimals: 2)
        what = entry.note
        focus = .amount
    }
}

/// One spending of the day: what for and how much; a tap or "Bearbeiten" changes it (R46), swipe or
/// the context menu deletes it.
struct ExpenseEntryRow: View {
    let entry: MeasureEntry
    var onEdit: (() -> Void)?
    @Environment(AppModel.self) private var app

    init(entry: MeasureEntry, onEdit: (() -> Void)? = nil) {
        self.entry = entry
        self.onEdit = onEdit
    }

    private var purpose: String {
        entry.note.isEmpty ? "ohne Angabe" : entry.note
    }

    var body: some View {
        row
        .swipeActions(edge: .trailing) {
            Button("Löschen", systemImage: "trash", role: .destructive) { app.trash([entry]) }
        }
        .contextMenu {
            if let onEdit {
                Button("Bearbeiten", systemImage: "pencil", action: onEdit)
            }
            Button("Löschen", systemImage: "trash", role: .destructive) { app.trash([entry]) }
        }
    }

    /// v18: a real button where a tap changes the spending (the Mac's keyboard, VoiceOver's press); read only, the line
    /// as one element.
    @ViewBuilder
    private var row: some View {
        if let onEdit {
            Button(action: onEdit) {
                line
            }
            .buttonStyle(.thaliaRowPress)
            .accessibilityHint("Öffnet die Ausgabe zum Bearbeiten")
        } else {
            line
                .accessibilityElement(children: .combine)
        }
    }

    /// What for, when and how much.
    private var line: some View {
        HStack(spacing: 10) {
            Image(systemName: "eurosign.circle")
                .foregroundStyle(GoalPalette.color(goal: "8"))
            VStack(alignment: .leading, spacing: 1) {
                Text(purpose)
                    .foregroundStyle(entry.note.isEmpty ? Color.statusOrange : Color.primary)
                Text(entry.recordedAt.formatted(.thaliaTime))
                    .font(.thaliaCaption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Text(Format.euro(entry.value ?? 0))
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.primary)
        }
        .padding(.leading, 8)
        .contentShape(.rect)
    }
}

// MARK: Conditional items (U12.9)

/// "Gab es heute …?" – the situations that happened get marked, the rest becomes "Entfällt". Switching a
/// situation off changes nothing until "Fertig" (R25); "Später" closes without changes.
struct ConditionalsSheet: View {
    let day: DayKey
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var occurred: Set<String> = []
    /// Situations switched off here; their marks are cleared only with "Fertig" (R25).
    @State private var turnedOff: Set<String> = []

    var body: some View {
        NavigationStack {
            WeekReader(week: day.week, today: app.today) { context in
                let items: [PlanItem] = context.items(on: day).filter { $0.schedule == .conditional }
                Form {
                    Section {
                        ForEach(items) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                Toggle(isOn: toggleBinding(item, context: context)) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                        Text(categoryLine(item, context: context))
                                            .font(.rowMeta)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                if isOn(item, context: context) {
                                    MarkBar(mark: context.mark(item, on: day), options: [.done, .partial, .missed]) {
                                        app.setMark($0, item: item, day: day)
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("Gab es diese Situationen heute?")
                    } footer: {
                        Text("Was nicht vorkam, zählt als „Entfällt“ und verändert die Wertung nicht.")
                    }
                }
                .formStyle(.grouped)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Später") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fertig") { finish(items, context: context) }
                    }
                }
            }
            .navigationTitle("Bedingte Punkte")
            .inlineNavigationTitle()
        }
        .toastHost(app)
        .thaliaSheetFrame(width: 460, height: 520)
    }

    /// Recorded as having happened (a mark other than "Entfällt").
    private func hasOccurredMark(_ item: PlanItem, context: WeekContext) -> Bool {
        guard let mark = context.mark(item, on: day) else { return false }
        return mark != .notApplicable
    }

    private func isOn(_ item: PlanItem, context: WeekContext) -> Bool {
        guard !turnedOff.contains(item.code) else { return false }
        return occurred.contains(item.code) || hasOccurredMark(item, context: context)
    }

    private func toggleBinding(_ item: PlanItem, context: WeekContext) -> Binding<Bool> {
        let code: String = item.code
        let marked: Bool = hasOccurredMark(item, context: context)
        return Binding(
            get: { isOn(item, context: context) },
            set: { value in
                if value {
                    occurred.insert(code)
                    turnedOff.remove(code)
                } else {
                    occurred.remove(code)
                    if marked { turnedOff.insert(code) }
                }
            }
        )
    }

    private func categoryLine(_ item: PlanItem, context: WeekContext) -> String {
        let title: String = context.category(item.categoryKey)?.title ?? ""
        return "\(item.categoryKey) · \(title)"
    }

    /// "Fertig": switched-off situations lose their mark; open ones that didn't happen become "Entfällt".
    private func finish(_ items: [PlanItem], context: WeekContext) {
        let answered: Set<String> = Set(items.filter { hasOccurredMark($0, context: context) }.map(\.code))
        let open: [PlanItem] = items.filter { context.mark($0, on: day) == nil }
        app.store.settleConditionals(open, occurred: occurred.union(answered), day: day)
        let cleared: [PlanItem] = items.filter { turnedOff.contains($0.code) }
        if !cleared.isEmpty { app.store.setMarks(nil, items: cleared, day: day) }
        dismiss()
    }
}

// MARK: No plan, toolbar

/// The week has no plan yet: plan exactly this week (R56) or repeat the last planned one (R92).
/// v18: an explained empty week – "KW52 ist noch leer", one line, the three steps from ChatGPT to the plan, then the
/// two ways in as glass buttons (not in the practice, where importing isn't possible).
struct NoPlanView: View {
    let week: WeekKey
    @Environment(AppModel.self) private var app
    /// v19: Thalia beside the empty week (Einstellungen → Darstellung → Thalia).
    @AppStorage(BuddyPresence.storageKey) private var presence: BuddyPresence = .compact
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    /// The last week with a plan before this one, looked up once per week.
    @State private var sourceWeek: WeekKey?
    /// v19: the week `sourceWeek` belongs to – Thalia's sentence waits for the lookup (no wrong sentence for a frame).
    @State private var lookedUp: WeekKey?
    /// Kv12 wave 2: the annual goals – none at all: „Thalia einrichten“ is offered first (the owner's store always has some).
    @Query(filter: #Predicate<AnnualGoal> { $0.deletedAt == nil }) private var goals: [AnnualGoal]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            head
            steps
            if let syncLine {
                // v11 P3.16 (KR2-27): a plan from another device may still be on its way – don't plan twice. v17: while
                // iCloud is busy, a small spinner instead of the cloud.
                syncLabel(syncLine)
            }
            if !app.isSandbox {
                if goals.isEmpty && app.sharing.followsAnyone {
                    // Kv12 wave 3: someone who uses Thalia to follow a person finds their week right here.
                    TodaySharedWithMeCard()
                }
                if goals.isEmpty {
                    // Kv12 wave 2: an empty Thalia – the onboarding again (after „Später“), next to the usual buttons.
                    setupButton
                }
                actions
                if week >= app.today.week {
                    // Kv12: the planning steps with Claude – the answer goes through the same import preview.
                    planWithAIButton
                }
                if week < app.today.week {
                    // v8: a week that is over – enter it afterwards (plan, documents or just the score).
                    Button {
                        app.sheet = .importPast(week)
                    } label: {
                        Label("Vergangene Woche nachtragen", systemImage: "clock.arrow.circlepath")
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .padding(.vertical, Space.s)
        .task(id: week) {
            sourceWeek = app.store.planningSourceWeek(for: week)
            lookedUp = week
        }
    }

    /// The calendar, "KW52 ist noch leer" and what to do in one line. v19: Thalia with her flag instead of the
    /// calendar and one sentence of hers (first week, after a pause, the next week) – the calendar again with „Ruhig“.
    private var head: some View {
        HStack(alignment: .top, spacing: Space.m) {
            if presence.showsBuddy {
                BuddyFigure(pose: .idle, size: typeSize.isAccessibilitySize ? 48 : presence.cardFigure)
            } else {
                // v17: the calendar in the accent, its badge a step lighter.
                Image(systemName: "calendar.badge.plus")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Brand.accent)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("\(week.label) ist noch leer")
                    .font(.displayTitle)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if presence.showsBuddy && lookedUp == week {
                    Text(BuddyText.emptyWeek(week: week, lastPlanned: sourceWeek, today: app.today.week))
                        .font(.rowDetail)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(pasteLine)
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Kv12 wave 2: the chat app of the profile (legacy ChatGPT, the same words as before).
    private var chat: ChatApp { app.store.chatApp }

    /// "Plan aus ChatGPT einfügen – oder eine Woche wiederholen."
    private var pasteLine: String {
        "Plan \(chat.fromPhrase) einfügen – oder eine Woche wiederholen."
    }

    /// The way from ChatGPT to the plan in three numbered steps.
    private var steps: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            NoPlanStep(number: 1, text: "Prompt kopieren")
            NoPlanStep(number: 2, text: ChatApp.sentence(chat.inPhrase) + " einfügen")
            NoPlanStep(number: 3, text: "Antwort hier einsetzen")
        }
    }

    private func syncLabel(_ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            if app.sync.state.isSyncing {
                ProgressView()
                    .controlSize(.mini)
            } else {
                Image(systemName: "icloud")
            }
        }
        .font(.rowMeta)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// "Plan einfügen" (the import with the prompt, for exactly this week) and "Woche wiederholen" (the last planned
    /// week): on the iPhone and at accessibility sizes below each other, each the full width; side by side on the
    /// iPad and the Mac. v19: no `ViewThatFits` – the glass buttons measured too small, so the row won with cut labels
    /// (CI run 90: „Plan einfüg…“) and, held at its measured width, with bare icons (run 92).
    @ViewBuilder
    private var actions: some View {
        if stacksActions {
            VStack(spacing: Space.s) {
                importButton(full: true)
                repeatButton(full: true)
            }
        } else {
            HStack(spacing: Space.s) {
                importButton(full: false)
                repeatButton(full: false)
            }
        }
    }

    private var stacksActions: Bool {
        #if os(iOS)
        return sizeClass != .regular || typeSize.isAccessibilitySize
        #else
        return typeSize.isAccessibilitySize
        #endif
    }

    /// Kv12 wave 2: with no goals at all „Thalia einrichten“ is the one primary action – „Plan einfügen“ then in plain glass.
    @ViewBuilder
    private func importButton(full: Bool) -> some View {
        if goals.isEmpty {
            Button(action: openPlanImport) {
                Label("Plan einfügen", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: full ? .infinity : nil)
            }
            .buttonStyle(.glass)
        } else {
            Button(action: openPlanImport) {
                Label("Plan einfügen", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: full ? .infinity : nil)
                    // The symbol took the tint and vanished on the gold fill (run 96) – white like the words.
                    .foregroundStyle(Color.white)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.accentFill)
        }
    }

    private func openPlanImport() {
        app.sheet = .planWeek(week)
    }

    @ViewBuilder
    private func repeatButton(full: Bool) -> some View {
        if let sourceWeek {
            Button {
                app.sheet = .repeatPlan(from: sourceWeek, to: week)
            } label: {
                Label("Woche wiederholen", systemImage: "arrow.clockwise")
                    .frame(maxWidth: full ? .infinity : nil)
            }
            .buttonStyle(.glass)
            .help("Den Plan von \(sourceWeek.label) übernehmen")
            .accessibilityHint("Übernimmt den Plan von \(sourceWeek.label)")
        }
    }

    /// Kv12 wave 2: „Thalia einrichten“ – own goals, categories and tracking in a few steps (`OnboardingView`).
    private var setupButton: some View {
        Button {
            app.openOnboarding()
        } label: {
            Label(OnboardingText.entryTitle, systemImage: OnboardingText.entrySymbol)
                .frame(maxWidth: stacksActions ? .infinity : nil)
                // White like „Plan einfügen“ on the gold fill.
                .foregroundStyle(Color.white)
        }
        .buttonStyle(.glassProminent)
        .tint(Color.accentFill)
        .accessibilityHint("Eigene Ziele, Kategorien und Tracking in wenigen Schritten")
    }

    /// Kv12: „Mit Thalia planen“ – its own row under the two buttons (three side by side would cut their labels).
    private var planWithAIButton: some View {
        Button {
            app.sheet = .planWithAI(week)
        } label: {
            Label(WeekPlanningEntry.shortTitle, systemImage: WeekPlanningEntry.symbol)
                .frame(maxWidth: stacksActions ? .infinity : nil)
        }
        .buttonStyle(.glass)
        .accessibilityHint("Claude schreibt den Plan, du prüfst ihn in der Vorschau")
    }

    /// v11 P3.16: while iCloud syncs, or when the last sync is more than 10 minutes ago – only where Thalia syncs
    /// (never in the practice or a local store). The time of the last import counts first (`lastReceived`).
    private var syncLine: String? {
        let state: SyncState = app.sync.state
        guard state.mode.isSynced else { return nil }
        if state.isSyncing { return "iCloud gleicht gerade ab – ein Plan von einem anderen Gerät kann gleich ankommen." }
        guard let last = app.lastReceived ?? state.lastSync else { return nil }
        let now = Date()
        guard now.timeIntervalSince(last) > 10 * 60 else { return nil }
        return "Letzter Abgleich \(SyncDevice.seenText(last, now: now)) – ein Plan von einem anderen Gerät ist vielleicht noch unterwegs."
    }
}

/// v18: one step of the empty week's way to a plan – the number in a small accent circle, then the words.
private struct NoPlanStep: View {
    let number: Int
    let text: String
    /// The circle grows with the text size; 22 pt at the standard size.
    @ScaledMetric(relativeTo: .subheadline) private var badge: CGFloat = 22

    var body: some View {
        HStack(alignment: .center, spacing: Space.s) {
            Text(String(number))
                .font(.badgeLabel)
                .monospacedDigit()
                .foregroundStyle(Brand.accent)
                .frame(width: badge, height: badge)
                .background(Brand.accent.soft(), in: .circle)
            Text(text)
                .font(.rowDetail)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    /// "1. Prompt kopieren".
    private var spoken: String {
        "\(number). \(text)"
    }
}

/// Toolbar of Today (R62). iPhone: the date as a title menu and the ring (R38); "+" sits at the
/// bottom (accessory). iPad: the title, "Heute im Blick" and the menu. Mac (v12 M2): ‹ › as symbols, closing the
/// day as the one button with its name, "Erfassen" and the "Heute im Blick" column as symbols with a tooltip –
/// "Zu heute" is in the title menu and Gehe zu (⌘T); v18 also as a symbol while another day is shown.
/// A plain toolbar on purpose: the customizable one (`.toolbar(id:)`) crashed the Mac app inside
/// AppKit's toolbar layout (NSToolbarItemViewer minSize, 1.6.0 build 47).
struct TodayToolbar: ToolbarContent {
    let context: WeekContext
    let day: DayKey
    /// iPad (wide) and Mac: list and page side by side.
    var usesSplit = false
    /// v16 (TASKS-v16 §2): the iPhone's pager – "Alle Kategorien" leads the title bar (it stood before the chips).
    var showsCategoryPicker: Binding<Bool>?
    @Environment(AppModel.self) private var app

    private var closeTitle: String { context.isClosed(day) ? "Abgeschlossen" : "Tag abschließen" }
    private var closeSymbol: String { context.isClosed(day) ? "checkmark.seal.fill" : "moon.stars" }

    /// v11 P4.1: says why the button opens a sheet when the window is too narrow for the column.
    @MainActor private var glanceHelp: String {
        app.fitsGlanceInspector ? "Heute im Blick ein- oder ausblenden (⌘0)" : "Fenster breiter ziehen, um die Spalte zu zeigen"
    }

    var body: some ToolbarContent {
        #if os(macOS)
        ToolbarItem(placement: .navigation) {
            Button { app.selectedDay = day.adding(days: -1) } label: { Label("Vorheriger Tag", systemImage: "chevron.left") }
                .labelStyle(.iconOnly)
                .help("Vorheriger Tag (⌘[)")
        }
        ToolbarItem(placement: .navigation) {
            Button { app.selectedDay = day.adding(days: 1) } label: { Label("Nächster Tag", systemImage: "chevron.right") }
                .labelStyle(.iconOnly)
                .help("Nächster Tag (⌘])")
        }
        if day != context.today {
            // v18: a visible way back while another day is shown (as on the iPhone's bar) – also ⌘T and the title menu.
            ToolbarItem(placement: .navigation) {
                Button { app.goToToday() } label: { Label("Zu heute", systemImage: "arrow.uturn.backward") }
                    .labelStyle(.iconOnly)
                    .help("Zu heute (⌘T)")
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                app.sheet = .closeDay(app.dayToClose(showing: day))
            } label: {
                Label(closeTitle, systemImage: closeSymbol)
            }
            .labelStyle(.titleAndIcon)
            .help("Tag abschließen (⌘↩)")
        }
        ToolbarItem(placement: .primaryAction) {
            // v12 (M2): a symbol like on Woche, Ziele and Rückblick; VoiceOver still says "Erfassen". v18: a click opens
            // "Erfassen", holding it the common captures (`MacCaptureMenu`).
            MacCaptureMenu(week: day.week, workFromApps: context.workFromApps, spendingInFinn: context.spendingInFinn)
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                // v11 P4.1: the column while it fits, else "Heute im Blick" as a sheet.
                app.showDayOverview(day)
            } label: {
                Label("Heute im Blick", systemImage: "sidebar.trailing")
            }
            .labelStyle(.iconOnly)
            .help(glanceHelp)
        }
        #else
        if let showsCategoryPicker {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    showsCategoryPicker.wrappedValue = true
                } label: {
                    Label("Alle Kategorien", systemImage: "square.grid.2x2")
                }
                .accessibilityLabel("Alle Kategorien zeigen")
            }
        }
        ToolbarItem(placement: .principal) {
            if usesSplit {
                Text(day == app.today ? "Heute" : day.weekday.name)
                    .font(.headline)
            } else {
                TodayTitleMenu(context: context, day: day)
            }
        }
        // v12 (H4, reverses R38): no ring in the iPhone's title bar – the bottom accessory shows the day's ring and
        // share on every tab and opens "Heute im Blick"; the title bar holds the title menu and "•••".
        if usesSplit {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    app.showsGlanceInspector.toggle()
                } label: {
                    Label("Heute im Blick", systemImage: "sidebar.trailing")
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                // v18 (WP25): „Punkt finden…“ (⌘K) – an item, a category or a page by typing.
                Button("Suchen…", systemImage: "magnifyingglass") { app.sheet = .quickFind }
                Divider()
                Button("Heute im Blick", systemImage: "info.circle") { app.sheet = .dayOverview(day) }
                // Kv12 wave 2: not with power-hours off („Mein Tracking“).
                if app.store.trackingRules.usesPowerHours {
                    Button("Fokus (Power-Hours)", systemImage: "bolt") { app.sheet = .focus(day) }
                }
                Button("Ausgaben", systemImage: "eurosign.circle") { app.sheet = .expenses(day) }
                // Kv12 wave 3: the weeks shared with this person – one person directly, several as a submenu.
                if app.sharing.followsAnyone {
                    TodaySharedWithMeItems()
                }
                // Kv13: the chat with Claude about the goals and weeks (the practice page reaches no Claude).
                if !app.isSandbox {
                    Button("Thalia fragen…", systemImage: "bubble.left.and.text.bubble.right") { app.sheet = .aiChat }
                }
                // v11 P4.19: import, catching up, PDFs, the trash and Settings work on real data – not in the practice.
                if !app.isSandbox {
                    MoreMenuDataItems()
                }
            } label: {
                Label("Mehr", systemImage: "ellipsis")
            }
        }
        #endif
    }
}

/// Kv12 wave 3: an empty Today of someone who follows people – „Geteilt mit mir: Kim“ with „Woche ansehen“ for each
/// (else only behind ⋯ or in Einstellungen).
struct TodaySharedWithMeCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let sharing: ShareService = app.sharing
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(sharing.incoming, id: \.id) { (share: IncomingShare) in
                HStack(alignment: .center, spacing: Space.m) {
                    Image(systemName: "person.2.fill")
                        .foregroundStyle(Brand.accent)
                        .accessibilityHidden(true)
                    Text("Geteilt mit mir: \(sharing.ownerName(of: share))")
                        .font(.rowTitle.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Space.s)
                    Button("Woche ansehen") {
                        app.sheet = .sharePartner(share.id)
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Woche von \(sharing.ownerName(of: share)) ansehen")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }
}

/// Kv12 wave 3: Today's ⋯ → „Geteilt mit mir“ – the week of the one person followed, or a submenu with each.
struct TodaySharedWithMeItems: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let sharing: ShareService = app.sharing
        let people: [IncomingShare] = sharing.incoming
        if people.count == 1, let only = people.first {
            Button("Geteilt mit mir: \(sharing.ownerName(of: only))", systemImage: "person.2") {
                app.sheet = .sharePartner(only.id)
            }
        } else if !people.isEmpty {
            Menu {
                ForEach(people, id: \.id) { (share: IncomingShare) in
                    Button(sharing.ownerName(of: share), systemImage: "person.crop.circle") {
                        app.sheet = .sharePartner(share.id)
                    }
                }
            } label: {
                Label("Geteilt mit mir", systemImage: "person.2")
            }
        }
    }
}

/// The "Mehr" menus' entries that work on the real data (Heute, Woche, Ziele, Rückblick): import, catching up,
/// PDFs, the trash, the tour and Settings. v11 P4.19: never in the practice; P5.9: "…" where a window follows.
/// v18: internal – the Ziele menu uses it too.
struct MoreMenuDataItems: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Button("Wochenplan importieren", systemImage: "square.and.arrow.down") { app.sheet = .importPlan(prompt: true) }
        // v8: past weeks and several weeks as one PDF.
        Button("Vergangene Woche nachtragen…", systemImage: "clock.arrow.circlepath") { app.sheet = .importPast(nil) }
        Button("Mehrere Wochen als PDF…", systemImage: "doc.richtext") { app.sheet = .rangePDF }
        Button("Zuletzt gelöscht", systemImage: "trash") { app.sheet = .trash }
        Divider()
        Button("Thalia-Tour", systemImage: "graduationcap") { app.startTour() }
        Button("Einstellungen", systemImage: "gearshape") { app.sheet = .settings }
    }
}

#if os(iOS)
/// R38: the date in the title bar – "Heute" (or the weekday) over "16. Nov. · KW47 · Arbeitstag";
/// a menu with the days of the week, other weeks, "Zu heute" and the day's type and note.
private struct TodayTitleMenu: View {
    let context: WeekContext
    let day: DayKey
    @Environment(AppModel.self) private var app

    private var headline: String { day == app.today ? "Heute" : day.weekday.name }

    var body: some View {
        let line: String = todayDateLine(context, day: day)
        // v16 (TASKS-v16 §2): label colours as colours – the hierarchical `.primary`/`.secondary` took the menu's tint,
        // and the title read teal like a link.
        Menu {
            TodayDayMenu(context: context, day: day)
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 3) {
                    Text(headline)
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                    Image(systemName: "chevron.down")
                        .font(.thaliaCaption2.weight(.bold))
                        .foregroundStyle(Color.textSecondary)
                }
                Text(line)
                    .font(.thaliaCaption2)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
            }
        }
        .tint(Color.primary)
        .accessibilityLabel("\(headline), \(day.longLabel), \(context.dayType(day))")
        .accessibilityHint("Anderen Tag wählen, Tagestyp und Besonderheit ändern")
    }
}

#endif

/// Toolbar of Woche, Ziele and Rückblick: on the Mac "+" as a symbol (iPhone has it at the bottom), on
/// iPhone/iPad the menu with import, trash, tour and settings. v18 (Mac): "+" holds the common captures
/// (`MacCaptureMenu`); on Woche a symbol leads back to the running week while another one is shown.
struct MainToolbar: ToolbarContent {
    @Environment(AppModel.self) private var app

    #if os(macOS)
    /// v18: Woche shows another week than the running one – ⌘T ("Zu heute") leads back there.
    @MainActor private var showsThisWeek: Bool {
        (app.sidebar ?? .today) == .week && app.selectedWeek != app.today.week
    }

    /// v18: "Punkt anlegen…" in the week shown on Woche, else in the day's week.
    @MainActor private var captureWeek: WeekKey {
        (app.sidebar ?? .today) == .week ? app.selectedWeek : app.captureDay.week
    }
    #endif

    var body: some ToolbarContent {
        #if os(macOS)
        if showsThisWeek {
            ToolbarItem(placement: .navigation) {
                Button {
                    app.refreshToday()
                    app.selectedWeek = app.today.week
                } label: {
                    Label("Diese Woche", systemImage: "arrow.uturn.backward")
                }
                .labelStyle(.iconOnly)
                .help("Diese Woche (⌘T)")
            }
        }
        ToolbarItem(placement: .primaryAction) {
            // v12 (M2): a symbol with its tooltip – the one button with a word is the closing.
            MacCaptureMenuReader(week: captureWeek)
        }
        #else
        ToolbarItem(placement: .topBarTrailing) {
            // v11 P4.19: nothing in the practice works on real data – there the menu isn't offered at all.
            if !app.isSandbox {
                Menu {
                    MoreMenuDataItems()
                } label: {
                    Label("Mehr", systemImage: "ellipsis")
                }
            }
        }
        #endif
    }
}

#if os(macOS)
/// v18 (Mac): the capture menu where no week is read yet (Woche, Ziele, Rückblick) – whether power-hours and spending
/// come from the apps is decided on today's week, as `AppModel.captureContext` does. Read like the sidebar's week
/// (`MacSidebar`), so the shared cache hands out the same one.
struct MacCaptureMenuReader: View {
    let week: WeekKey
    @Environment(AppModel.self) private var app

    var body: some View {
        WeekReader(week: app.today.week, today: app.today) { context in
            MacCaptureMenu(week: week, workFromApps: context.workFromApps, spendingInFinn: context.spendingInFinn)
        }
    }
}

/// v18 (Mac): "+" in the toolbar – a click opens "Erfassen" (⇧⌘N), holding it offers the common captures on the day
/// shown, with the same sheets as the Ablage menu. Power-hours and spending are left out while they come from Theo and
/// Finn (as in "Erfassen").
struct MacCaptureMenu: View {
    let week: WeekKey
    let workFromApps: Bool
    let spendingInFinn: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        Menu {
            captureItems
        } label: {
            Label("Erfassen", systemImage: "plus")
        } primaryAction: {
            app.sheet = .create
        }
        .menuIndicator(.hidden)
        .labelStyle(.iconOnly)
        .help("Erfassen (⇧⌘N)")
    }

    @ViewBuilder
    private var captureItems: some View {
        // Kv12 wave 2: not with power-hours off („Mein Tracking“).
        if !workFromApps && app.store.trackingRules.usesPowerHours {
            Button("Power-Hours…", systemImage: "bolt") { app.sheet = .work(WorkDraft(day: app.captureDay)) }
        }
        if !spendingInFinn {
            Button("Ausgabe…", systemImage: "eurosign.circle") { app.sheet = .expenses(app.captureDay) }
        }
        Button("Messwert…", systemImage: "ruler") { app.sheet = .measure(code: "", day: app.captureDay) }
        Button("Notiz…", systemImage: "note.text") { app.sheet = .note(nil, app.captureDay) }
        Button("Lesen…", systemImage: "book") { app.sheet = .reading(app.captureDay, itemID: nil) }
        Button("Punkt anlegen…", systemImage: "checklist") { app.sheet = .newItem(week, categoryKey: nil) }
        Divider()
        Button("Alle Möglichkeiten…", systemImage: "square.grid.2x2") { app.sheet = .create }
    }
}
#endif

