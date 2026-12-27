import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore

/// "Woche" on the Mac and the wide iPad (M1): the printed sheet as one dense table – every
/// category with its items × Mo–So, the day header pinned on top, the week's score, goals,
/// weekly targets and actions in a side panel.
struct WeekTable: View {
    let context: WeekContext
    @Environment(AppModel.self) private var app
    /// v11 P4.1: "Wochenübersicht" as a sheet while the window is too narrow for the column.
    @State private var showsSummarySheet = false
    /// v18 (WP16): the keyboard cursor – a row of the table (the items top to bottom) and a day (0 = Monday); nil while
    /// the keyboard isn't in use.
    @State private var cursor: WeekCursor?
    /// v18 (WP16): the table takes the keys (arrows, 1–4, N, ↩, ⌫, Esc) while it has the focus.
    @FocusState private var tableFocused: Bool

    private var closeTitle: String { context.isClosed ? "Abgeschlossen" : "Woche abschließen" }
    private var closeSymbol: String { context.isClosed ? "checkmark.seal.fill" : "flag.checkered" }

    /// v11 P4.1, P4.6: the column follows the stored choice (`AppModel.showsWeekSummary`, key "week.summary") while
    /// it fits; closing it by hand changes the choice.
    private var summaryColumn: Binding<Bool> {
        let model: AppModel = app
        return Binding(get: { model.showsWeekSummaryColumn }, set: { model.showsWeekSummary = $0 })
    }

    private var summaryHelp: String {
        guard app.fitsWeekSummary else { return "Fenster breiter ziehen, um die Spalte zu zeigen" }
        return "Wochenwertung, Ziele und Wochenziele ein- oder ausblenden (⌥⌘0)"
    }

    /// v11 P4.1: the column while it fits, else the overview as a sheet.
    private func toggleSummary() {
        if app.fitsWeekSummary {
            app.showsWeekSummary.toggle()
        } else {
            showsSummarySheet = true
        }
    }

    /// R65: the day the titles and "Details…" open.
    private var detailDay: DayKey {
        weekDetailDay(context.week, selected: app.selectedDay, today: app.today)
    }

    var body: some View {
        ScrollViewReader { proxy in
            tableScroll(proxy)
        }
        .weekTableTitle(context.week)
        .inspector(isPresented: summaryColumn) {
            WeekSummaryPanel(context: context)
                .diagWidth("week inspector")
                .inspectorColumnWidth(min: 240, ideal: 270, max: 360)
        }
        .sheet(isPresented: $showsSummarySheet) {
            WeekSummarySheet(context: context) { showsSummarySheet = false }
                .thaliaLocalSheet(app)
        }
        // v11 P4.1, P4.6: ⌥⌘0 switches the choice on afresh while the column doesn't fit – the sheet shows then.
        .onChange(of: app.showsWeekSummary) { _, shown in
            if shown && !app.fitsWeekSummary { showsSummarySheet = true }
        }
        // An action in the sheet opens another one from the main window: this one goes first.
        .onChange(of: app.sheet?.id) { _, id in
            if id != nil {
                showsSummarySheet = false
            } else if cursor != nil {
                // v18 (WP16): back from a sheet the cursor opened (N, ↩) – the table takes the keys again.
                tableFocused = true
            }
        }
        .onAppear(perform: showCursorForScreenshot)
        .toolbar {
            // R62, v12 (M2): ‹ › as symbols with tooltips naming the shortcuts (they live in "Gehe zu"); "Diese Woche"
            // is in the title menu (and ⌘T); closing the week is the one button with its name.
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    app.selectedWeek = context.week.adding(weeks: -1)
                } label: {
                    Label("Vorige Woche", systemImage: "chevron.left")
                }
                .labelStyle(.iconOnly)
                .help("Vorige Woche (⇧⌘[)")
                Button {
                    app.selectedWeek = context.week.adding(weeks: 1)
                } label: {
                    Label("Nächste Woche", systemImage: "chevron.right")
                }
                .labelStyle(.iconOnly)
                .help("Nächste Woche (⇧⌘])")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    app.sheet = .closeWeek(context.week)
                } label: {
                    Label(closeTitle, systemImage: closeSymbol)
                }
                .labelStyle(.titleAndIcon)
                .help("Woche abschließen (⇧⌘↩)")
            }
            // v11 P4.6: ⌥⌘0 lives in Gehe zu → "Wochenübersicht".
            ToolbarItem(placement: .primaryAction) {
                Button(action: toggleSummary) {
                    Label("Wochenübersicht", systemImage: "sidebar.trailing")
                }
                .labelStyle(.iconOnly)
                .help(summaryHelp)
            }
            MainToolbar()
        }
    }
}

extension WeekTable {
    /// The table: the categories with their items under the pinned day header. v18 (WP16): with the keyboard cursor –
    /// the arrows choose a cell, 1–4 mark it, N opens its note (`handleKey`, `handleCharacter`).
    func tableScroll(_ proxy: ScrollViewProxy) -> some View {
        let day: DayKey = detailDay
        let rows: WeekTableRows = WeekTable.rows(of: context)
        let current: WeekCursor? = cursor
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    if context.hasPlan {
                        ForEach(context.goals) { goal in
                            ForEach(context.categories(of: goal)) { category in
                                WeekTableCategory(context: context, category: category, detailDay: day,
                                                  firstRow: rows.firstRow[category.key] ?? 0, cursor: current,
                                                  onSelect: { position in selectCell(position) })
                                    // v18 (WP16): the lazy stack knows this id before it builds the category – the
                                    // cursor scrolls there first (`moveCursor`).
                                    .id(WeekTable.categoryAnchor(category.key))
                            }
                        }
                        // v9: grades of a planned week (rare) below the table.
                        if context.archive?.hasGrades ?? false {
                            archiveCard
                        }
                        Button {
                            app.sheet = .newItem(context.week, categoryKey: nil)
                        } label: {
                            Label("Punkt anlegen", systemImage: "plus")
                        }
                        .buttonStyle(.borderless)
                        .padding(.vertical, 12)
                    } else if context.isArchiveWeek {
                        // v9: a week from old records – its grades instead of "Noch kein Plan".
                        archiveCard
                        if context.week < app.today.week {
                            Button {
                                app.sheet = .importPast(context.week)
                            } label: {
                                Label("Vergangene Woche nachtragen…", systemImage: "clock.arrow.circlepath")
                            }
                            .buttonStyle(.bordered)
                            .padding(.vertical, 8)
                        } else {
                            // A week that isn't over keeps the way to its plan, even with grades.
                            NoPlanView(week: context.week)
                                .padding(.vertical, 20)
                        }
                    } else {
                        NoPlanView(week: context.week)
                            .padding(.vertical, 20)
                    }
                } header: {
                    WeekTableHeader(context: context)
                        .diagWidth("week table header")
                }
            }
            // R10: the table never gets narrower than its columns.
            .frame(minWidth: WeekTableColumns.minWidth)
            .diagWidth("week table content")
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .safeAreaInset(edge: .bottom) { keyHint }
        .focusable()
        .focused($tableFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: WeekTable.cursorKeys) { press in
            handleKey(press, proxy: proxy)
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "1234nN")) { press in
            handleCharacter(press, proxy: proxy)
        }
        .weekTableWindowMinWidth(WeekTableColumns.minWidth + 40)
        .diagWidth("week table scroll")
    }

    /// v18 (WP16): the keys while the cursor shows.
    @ViewBuilder
    var keyHint: some View {
        if cursor != nil {
            Text("Pfeiltasten wählen · 1–4 markieren · N Notiz · Esc beendet")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.xs + 2)
                .background(.regularMaterial, in: .capsule)
                .padding(.bottom, Space.s)
        }
    }
}

// MARK: Keyboard (v18, WP16)

/// v18 (WP16): a cell of the week table – the row (the items top to bottom, as the table shows them) and the day
/// (0 = Monday).
struct WeekCursor: Equatable {
    var row: Int
    var day: Int
}

/// v18 (WP16): the rows the cursor walks – every item in the table's order (goals → categories → items) – and the row
/// where each category's items start.
struct WeekTableRows {
    var items: [PlanItem] = []
    /// The category key of each row (parallel to `items`).
    var categories: [String] = []
    /// By category key.
    var firstRow: [String: Int] = [:]
}

extension WeekTable {
    /// The table's items in the order it shows them.
    static func rows(of context: WeekContext) -> WeekTableRows {
        var rows = WeekTableRows()
        guard context.hasPlan else { return rows }
        for goal in context.goals {
            for category in context.categories(of: goal) {
                let items: [PlanItem] = context.items(in: category)
                rows.firstRow[category.key] = rows.items.count
                rows.items.append(contentsOf: items)
                rows.categories.append(contentsOf: Array(repeating: category.key, count: items.count))
            }
        }
        return rows
    }

    /// ↑ ↓ ← → move, ↩ opens the details, ⌫ clears the mark, Esc ends the cursor.
    static var cursorKeys: Set<KeyEquivalent> {
        [.upArrow, .downArrow, .leftArrow, .rightArrow, .return, .delete, WeekTable.backspaceKey, .escape]
    }

    /// The Mac's ⌫ can arrive as DEL (U+007F) instead of `.delete` (U+0008) – both count.
    static var backspaceKey: KeyEquivalent { KeyEquivalent("\u{7F}") }

    static func isDelete(_ key: KeyEquivalent) -> Bool {
        key == KeyEquivalent.delete || key == WeekTable.backspaceKey
    }

    /// 1 Erledigt/Gearbeitet · 2 Teilweise · 3 Nicht erledigt · 4 Entfällt – the same keys as Today
    /// (`CategoryPage.keyMark`).
    static func keyMark(_ characters: String) -> Mark? {
        switch characters {
        case "1": return .done
        case "2": return .partial
        case "3": return .missed
        case "4": return .notApplicable
        default: return nil
        }
    }

    /// Keys with ⌘, ⌥ or ⌃ belong to the menus (⌘1, ⌥⌘↓ …), not to the table.
    static func isPlain(_ press: KeyPress) -> Bool {
        let menuModifiers: EventModifiers = [.command, .option, .control]
        return press.modifiers.isDisjoint(with: menuModifiers)
    }

    /// The cursor kept inside the table (a week with fewer items than the last one).
    static func clamped(_ position: WeekCursor, rows: Int, days: Int) -> WeekCursor {
        let row: Int = min(max(0, position.row), max(0, rows - 1))
        let day: Int = min(max(0, position.day), max(0, days - 1))
        return WeekCursor(row: row, day: day)
    }

    /// Where the cursor starts: the day in view (today in the running week), at its first open item.
    func startCursor(_ items: [PlanItem]) -> WeekCursor {
        let day: DayKey = detailDay
        let dayIndex: Int = context.week.days.firstIndex(of: day) ?? 0
        let open: Int? = items.firstIndex { (item: PlanItem) -> Bool in
            context.mark(item, on: day) == nil && !context.options(item, on: day).isEmpty
        }
        return WeekCursor(row: open ?? 0, day: dayIndex)
    }

    /// ↑ ↓ ← →, ↩, ⌫ and Esc. The first arrow shows the cursor.
    func handleKey(_ press: KeyPress, proxy: ScrollViewProxy) -> KeyPress.Result {
        guard WeekTable.isPlain(press) else { return .ignored }
        let key: KeyEquivalent = press.key
        if key == KeyEquivalent.escape {
            guard cursor != nil else { return .ignored }
            cursor = nil
            return .handled
        }
        let rows: WeekTableRows = WeekTable.rows(of: context)
        let items: [PlanItem] = rows.items
        let days: [DayKey] = context.week.days
        guard !items.isEmpty, !days.isEmpty else { return .ignored }
        guard let stored = cursor else {
            guard key != KeyEquivalent.return && !WeekTable.isDelete(key) else { return .ignored }
            moveCursor(to: startCursor(items), rows: rows, proxy: proxy)
            return .handled
        }
        let position: WeekCursor = WeekTable.clamped(stored, rows: items.count, days: days.count)
        let item: PlanItem = items[position.row]
        let day: DayKey = days[position.day]
        if key == KeyEquivalent.upArrow {
            moveCursor(to: WeekCursor(row: max(0, position.row - 1), day: position.day), rows: rows, proxy: proxy)
        } else if key == KeyEquivalent.downArrow {
            moveCursor(to: WeekCursor(row: min(items.count - 1, position.row + 1), day: position.day), rows: rows, proxy: proxy)
        } else if key == KeyEquivalent.leftArrow {
            moveCursor(to: WeekCursor(row: position.row, day: max(0, position.day - 1)), rows: rows, proxy: proxy)
        } else if key == KeyEquivalent.rightArrow {
            moveCursor(to: WeekCursor(row: position.row, day: min(days.count - 1, position.day + 1)), rows: rows, proxy: proxy)
        } else if key == KeyEquivalent.return {
            app.sheet = .item(item, day)
        } else if WeekTable.isDelete(key) {
            // Clearing only where there is something to clear and the item is marked by hand (R9).
            guard context.mark(item, on: day) != nil, !context.options(item, on: day).isEmpty else { return .ignored }
            app.setMark(nil, item: item, day: day)
        } else {
            return .ignored
        }
        return .handled
    }

    /// 1–4 mark the cursor's cell (only a mark the item allows that day), then the cursor moves down a row – N opens the
    /// cell's note (Kv11). The first key shows the cursor.
    func handleCharacter(_ press: KeyPress, proxy: ScrollViewProxy) -> KeyPress.Result {
        guard WeekTable.isPlain(press) else { return .ignored }
        let rows: WeekTableRows = WeekTable.rows(of: context)
        let items: [PlanItem] = rows.items
        let days: [DayKey] = context.week.days
        guard !items.isEmpty, !days.isEmpty else { return .ignored }
        guard let stored = cursor else {
            moveCursor(to: startCursor(items), rows: rows, proxy: proxy)
            return .handled
        }
        let position: WeekCursor = WeekTable.clamped(stored, rows: items.count, days: days.count)
        let item: PlanItem = items[position.row]
        let day: DayKey = days[position.day]
        if press.characters.lowercased() == "n" {
            cursor = position
            app.sheet = .quickNote(.item(item, day))
            return .handled
        }
        guard let mark = WeekTable.keyMark(press.characters), context.options(item, on: day).contains(mark) else {
            return .ignored
        }
        app.setMark(mark, item: item, day: day)
        moveCursor(to: WeekCursor(row: min(items.count - 1, position.row + 1), day: position.day), rows: rows, proxy: proxy)
        return .handled
    }

    /// A click on a cell: on the Mac the cursor goes there and the table takes the keys. On the iPad the table takes
    /// the keys too (a hardware keyboard then works right away), but the ring only follows while it already shows –
    /// a touch alone shows no ring.
    func selectCell(_ position: WeekCursor) {
        #if os(macOS)
        cursor = position
        tableFocused = true
        #else
        if cursor != nil { cursor = position }
        tableFocused = true
        #endif
    }

    /// Puts the cursor on a cell (keys only) and keeps its row in view – moving up, two rows above it, so it doesn't
    /// end under the pinned day header. The lazy stack only knows the rows of categories it has built, so on the way
    /// down into another category (and where the cursor first shows) the category is scrolled into view first.
    func moveCursor(to position: WeekCursor, rows: WeekTableRows, proxy: ScrollViewProxy) {
        let before: WeekCursor? = cursor
        cursor = position
        let count: Int = min(rows.items.count, rows.categories.count)
        guard count > 0 else { return }
        let row: Int = min(max(0, position.row), count - 1)
        let movesUp: Bool = before.map { (previous: WeekCursor) -> Bool in row < previous.row } ?? false
        let target: Int = min(max(0, movesUp ? row - 2 : row), count - 1)
        var previousCategory: String? = nil
        if let before, before.row >= 0, before.row < count {
            previousCategory = rows.categories[before.row]
        }
        let category: String = rows.categories[row]
        if !movesUp && previousCategory != category {
            proxy.scrollTo(WeekTable.categoryAnchor(category))
        }
        proxy.scrollTo(WeekTable.rowAnchor(rows.items[target].code))
    }

    /// The scroll anchor of an item's row.
    static func rowAnchor(_ code: String) -> String { "week.table.row.\(code)" }

    /// The scroll anchor of a category (a direct child of the lazy stack).
    static func categoryAnchor(_ key: String) -> String { "week.table.category.\(key)" }

    /// v18 (WP16): the CI screenshot "week-cursor" – the cursor on the first row in today's column (demo only).
    func showCursorForScreenshot() {
        guard app.launch.isDemo, app.launch.screen == "week-cursor" else { return }
        let todayIndex: Int = context.week.days.firstIndex(of: app.today) ?? 0
        cursor = WeekCursor(row: 0, day: todayIndex)
        tableFocused = true
    }
}

extension WeekTable {
    /// v9: the "Archiv" card on the table's columns, flat like the table; the two scores only while
    /// the side panel (which shows them) is hidden.
    var archiveCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            ArchiveCard(context: context, wide: true, showsScores: !app.showsWeekSummaryColumn)
                .padding(.vertical, 14)
        }
    }
}

/// v11 P4.1: "Wochenübersicht" as a sheet while the window is too narrow for its column.
private struct WeekSummarySheet: View {
    let context: WeekContext
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            WeekSummaryPanel(context: context)
                .navigationTitle("Wochenübersicht")
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton(action: onClose)
                    }
                }
        }
        .thaliaSheetFrame(width: 420, height: 640)
    }
}

/// R10: one column definition for the header, the category and the item rows, so "Di" always
/// stands above Tuesday and the week column is never cut off.
enum WeekTableColumns {
    /// The title column: at least this, flexible.
    static let title: CGFloat = 120
    static let day: CGFloat = 38
    static let week: CGFloat = 44
    static let spacing: CGFloat = 4
    /// Horizontal inset of every row.
    static let inset: CGFloat = 4
    /// Title, seven days, the week column, the eight gaps and both insets – 470 pt (v18: the window and the
    /// "Wochenübersicht" column count with this).
    static let minWidth: CGFloat = title + 7 * day + week + 8 * spacing + 2 * inset
}

private extension View {
    /// R10 (Mac): the window can't get narrower than the table. The iPad keeps its split layout. v11 P4.1: the
    /// same ideal width, so long titles don't make the table ask for more than its columns and push the
    /// "Wochenübersicht" column out of the window (CI run 38: table 748 + column 270 in 793 pt).
    @ViewBuilder
    func weekTableWindowMinWidth(_ width: CGFloat) -> some View {
        #if os(macOS)
        frame(minWidth: width, idealWidth: width)
        #else
        self
        #endif
    }

    /// v11 P6.15: Mac – "KW47" as the title and the dates below it, like Today (the toolbar keeps room for its
    /// buttons with text); the wide iPad keeps "KW47 · 16.–22. Nov.".
    @ViewBuilder
    func weekTableTitle(_ week: WeekKey) -> some View {
        #if os(macOS)
        navigationTitle(week.label)
            .navigationSubtitle(week.rangeLabel)
            .toolbarTitleMenu { WeekTableTitleMenu(week: week) }
        #else
        navigationTitle("\(week.label) · \(week.rangeLabel)")
        #endif
    }
}

#if os(macOS)
/// v12 (M2): the Mac week's title menu – the running week (⌘T in Gehe zu) and the weeks around it.
private struct WeekTableTitleMenu: View {
    let week: WeekKey
    @Environment(AppModel.self) private var app

    var body: some View {
        Button("Diese Woche", systemImage: "calendar") { app.selectedWeek = app.today.week }
            .disabled(week == app.today.week)
        Divider()
        Button("Vorige Woche", systemImage: "chevron.left") { app.selectedWeek = week.adding(weeks: -1) }
        Button("Nächste Woche", systemImage: "chevron.right") { app.selectedWeek = week.adding(weeks: 1) }
    }
}
#endif

/// R10: lays a table row out on the shared columns.
struct WeekTableGrid<Title: View, Cell: View, Total: View>: View {
    let days: [DayKey]
    /// v8: sick and holiday days – their column is shaded grey.
    let shaded: Set<DayKey>
    let title: Title
    let cell: (DayKey) -> Cell
    let total: Total

    init(days: [DayKey], shaded: Set<DayKey> = [], @ViewBuilder title: () -> Title, @ViewBuilder cell: @escaping (DayKey) -> Cell,
         @ViewBuilder total: () -> Total) {
        self.days = days
        self.shaded = shaded
        self.title = title()
        self.cell = cell
        self.total = total()
    }

    private func shade(_ day: DayKey) -> Color {
        shaded.contains(day) ? Color.secondary.opacity(0.1) : Color.clear
    }

    var body: some View {
        HStack(spacing: WeekTableColumns.spacing) {
            title
                .frame(minWidth: WeekTableColumns.title, maxWidth: .infinity, alignment: .leading)
            ForEach(days, id: \.self) { day in
                cell(day)
                    .frame(width: WeekTableColumns.day)
                    .background(shade(day))
            }
            total
                .frame(width: WeekTableColumns.week, alignment: .trailing)
        }
        .padding(.horizontal, WeekTableColumns.inset)
    }
}

/// Pinned above the table: the weekdays with date, day type or seal, and the status (R8) – a click
/// opens the day in Today, the context menu closes it or edits type and note (R42).
private struct WeekTableHeader: View {
    let context: WeekContext

    var body: some View {
        WeekTableGrid(days: context.week.days) {
            Text("Punkt")
                .font(.eyebrow)
                .foregroundStyle(Color.textSecondary)
        } cell: { day in
            WeekDayHeader(context: context, day: day, width: WeekTableColumns.day)
        } total: {
            Text("Woche")
                .font(.eyebrow)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(Color.textSecondary)
        }
        .padding(.vertical, 8)
        .background(.bar)
    }
}

/// One category: a header line with the category result per day, its items, then the folded
/// "Werte" rows (R85).
private struct WeekTableCategory: View {
    let context: WeekContext
    let category: TrackCategory
    let detailDay: DayKey
    /// v18 (WP16): the table row of the category's first item (`WeekTableRows`).
    var firstRow: Int = 0
    /// v18 (WP16): the table's keyboard cursor.
    var cursor: WeekCursor? = nil
    /// v18 (WP16): a click on a cell hands its place to the table.
    var onSelect: ((WeekCursor) -> Void)? = nil
    @Environment(AppModel.self) private var app
    @State private var showsValues = false

    private var weekValue: String {
        Format.score(context.score.categoryWeek[category.key], outOf: false)
    }

    var body: some View {
        let items: [PlanItem] = context.items(in: category)
        let values: [MeasureDefinition] = WeekValues.measures(in: category, context: context)
        VStack(alignment: .leading, spacing: 0) {
            WeekTableGrid(days: context.week.days, shaded: context.data.excusedDays) {
                HStack(spacing: 8) {
                    KeyBadge(key: category.key)
                        .fixedSize()
                    Text(context.title(of: category))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    if context.isGood(category) {
                        // v10 (§1.2.3): the category's week score is above 8.
                        GoodWeekBadge()
                    }
                }
                .help("\(category.key) \(context.title(of: category))")
            } cell: { day in
                WeekTableCategoryDay(entry: context.score.category(category.key, on: day), isExcused: context.isExcused(day))
            } total: {
                // v13 (W1): the week's value never wraps – it shrinks a little in the narrow column instead.
                Text(weekValue)
                    .font(.system(.callout, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.numericText())
            }
            .padding(.top, 14)
            .padding(.bottom, 4)
            Divider()
            if items.isEmpty {
                Text("Keine Punkte in dieser Woche")
                    .font(.thaliaCaption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
                    .padding(.horizontal, WeekTableColumns.inset)
            }
            ForEach(Array(items.enumerated()), id: \.element.code) { index, item in
                WeekTableRow(context: context, item: item, striped: index % 2 == 1, detailDay: detailDay,
                             row: firstRow + index, cursorDay: cursorDay(row: firstRow + index), onSelect: onSelect)
                    .id(WeekTable.rowAnchor(item.code))
            }
            if !values.isEmpty {
                valuesToggle(count: values.count)
                if showsValues {
                    ForEach(values) { measure in
                        WeekTableValueRow(context: context, measure: measure)
                    }
                }
            }
        }
        .contextMenu {
            Button("Punkt anlegen", systemImage: "plus") { app.sheet = .newItem(context.week, categoryKey: category.key) }
            Button("Messwert anlegen", systemImage: "ruler") { app.sheet = .editMeasure(nil, context.week, categoryKey: category.key) }
            // Kv11: a note about the category on the day in view.
            Button("Notiz…", systemImage: "note.text") {
                app.sheet = .quickNote(.topic(title: category.title, day: context.week.contains(app.today) ? app.today : context.week.monday))
            }
        }
    }

    /// v18 (WP16): the day the cursor stands on in this row, nil elsewhere.
    private func cursorDay(row: Int) -> DayKey? {
        guard let cursor, cursor.row == row else { return nil }
        let days: [DayKey] = context.week.days
        guard days.indices.contains(cursor.day) else { return nil }
        return days[cursor.day]
    }

    /// R85: "Werte" folds the daily values of the category in and out.
    private func valuesToggle(count: Int) -> some View {
        Button {
            withMotion(Animation.snappy) { showsValues.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: showsValues ? "chevron.down" : "chevron.right")
                    .font(.thaliaCaption2.weight(.semibold))
                    .frame(width: 10)
                Text("Werte")
                    .font(.thaliaCaption.weight(.semibold))
                Text("\(count)")
                    .font(.thaliaCaption)
                    .monospacedDigit()
                Spacer()
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, WeekTableColumns.inset)
            .padding(.vertical, 5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(showsValues ? "Tageswerte ausblenden" : "Tageswerte Mo–So zeigen")
        .accessibilityLabel("Werte, \(count)")
    }
}

/// R85: one daily measurement Mo–So – green met, red missed, "·" empty; a click records that day.
private struct WeekTableValueRow: View {
    let context: WeekContext
    let measure: MeasureDefinition

    /// v11 P6.14 (1): a Health value only the iPhone has on some day of the week (Mac; P9 turns it off for shared days).
    private var isHealthElsewhere: Bool {
        context.week.days.contains { context.isHealthElsewhere(measure, on: $0) }
    }

    /// The title; where the caption takes the target's place, the target and the hint.
    private var titleHelp: String {
        guard isHealthElsewhere else { return measure.title }
        let target: String = measure.record?.target.map { " · Ziel \($0.label)" } ?? ""
        return "\(measure.title)\(target)\n\(WeekContext.healthElsewhereHint)"
    }

    var body: some View {
        WeekTableGrid(days: context.week.days, shaded: context.data.excusedDays) {
            HStack(spacing: 6) {
                Text(measure.title)
                    .font(.callout)
                    .thaliaLineLimit(1)
                if isHealthElsewhere {
                    Text("aus Health am iPhone")
                        .font(.thaliaCaption2)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                } else if let target = measure.record?.target {
                    Text("Ziel \(target.label)")
                        .font(.thaliaCaption2)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            }
            .help(titleHelp)
        } cell: { day in
            WeekValueCell(context: context, measure: measure, day: day, width: WeekTableColumns.day - 4)
                .equatable()
        } total: {
            EmptyView()
        }
        .padding(.vertical, 2)
    }
}

/// The category's result on a day: the score once the category is complete, a dot otherwise.
private struct WeekTableCategoryDay: View {
    let entry: CategoryDay
    /// v8: a sick or holiday day – "–", it doesn't count.
    var isExcused = false
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    private var text: String {
        if isExcused { return "–" }
        guard entry.due > 0 else { return "" }
        guard entry.isComplete else { return "·" }
        guard let score = entry.score else { return "–" }
        return Format.score(score)
    }

    var body: some View {
        Text(text)
            .font(.system(.caption, design: .rounded).weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(entry.knockedOut ? Color.statusOrange : Color.secondary)
            .frame(width: WeekTableColumns.day)
            // v18: "Ohne Farbe unterscheiden" – the zero rule also shows its symbol, not only the orange.
            .overlay(alignment: .topTrailing) {
                StatusSymbolMark(symbol: "exclamationmark.octagon", color: Color.statusOrange,
                                 isShown: differentiateWithoutColor && entry.knockedOut && !isExcused)
            }
    }
}

/// One item: title and kind, seven cells (click cycles through the allowed marks), quota.
private struct WeekTableRow: View {
    let context: WeekContext
    let item: PlanItem
    let striped: Bool
    /// R65: the day the title and "Details…" open.
    let detailDay: DayKey
    /// v18 (WP16): the row's place in the table (the cursor counts the items top to bottom).
    var row: Int = 0
    /// v18 (WP16): the day the keyboard cursor stands on in this row, nil elsewhere.
    var cursorDay: DayKey? = nil
    /// v18 (WP16): a click on a cell hands its place to the table.
    var onSelect: ((WeekCursor) -> Void)? = nil
    @Environment(AppModel.self) private var app
    @State private var hovering = false
    @State private var confirmsDelete = false

    /// v18 (WP16): a cell's place for the cursor.
    private func position(of day: DayKey) -> WeekCursor {
        WeekCursor(row: row, day: context.week.days.firstIndex(of: day) ?? 0)
    }

    var body: some View {
        WeekTableGrid(days: context.week.days, shaded: context.data.excusedDays) {
            // v18: a real button – the Mac's keyboard and VoiceOver reach and press it (before: a tap gesture).
            Button {
                app.sheet = .item(item, detailDay)
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.callout)
                        .lineLimit(2)
                        .help(item.title)
                    meta
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet die Details")
        } cell: { day in
            WeekMarkCell(context: context, item: item, day: day, isCursor: day == cursorDay,
                         position: position(of: day), onSelect: onSelect)
                .equatable()
                .frame(width: WeekTableColumns.day - 6, height: 28)
        } total: {
            Text(weekText)
                .font(.thaliaCaption)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .background(rowBackground, in: .rect(cornerRadius: Radius.cell, style: .continuous))
        .onHover { hovering = $0 }
        .contextMenu {
            WeekItemMenu(app: app, item: item, detailDay: detailDay, confirmsDelete: $confirmsDelete)
        }
        .weekItemDeleteDialog(item, isPresented: $confirmsDelete, app: app)
    }

    /// v12 (M6): stripes on the design system's inset surface at half strength (reads the same in light and dark),
    /// the hovered row in the accent's soft tint.
    private var rowBackground: Color {
        if hovering { return Brand.accent.soft() }
        return striped ? Color.surfaceInset.opacity(0.5) : Color.clear
    }

    /// "2/3×" for weekly quotas, "62 %" for progress items.
    private var weekText: String {
        if let quota = context.quotaProgress(item) { return "\(quota.done)/\(quota.target)×" }
        if let progress = context.progress(item) { return "\(percent(progress)) %" }
        return ""
    }

    @ViewBuilder
    private var meta: some View {
        // R64: the same short label as Today and the PDF.
        let kind: String? = context.kindLabel(item)
        let half: String? = excusedQuotaHint
        if item.isKnockout || kind != nil || half != nil {
            HStack(spacing: 4) {
                if item.isKnockout {
                    Image(systemName: "exclamationmark.octagon")
                        .foregroundStyle(Color.statusOrange)
                }
                KindBadge(text: kind)
                if let half {
                    Text(half)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.thaliaCaption2)
        }
    }

    /// v8: "½ krank" – what's still missing of the quota counts half because of sick or holiday days.
    private var excusedQuotaHint: String? {
        guard let quota = context.quotaProgress(item), quota.done < quota.target, context.quotaShare(item) > 1e-9 else { return nil }
        return "½ " + context.excusedWord(context.excusedDayList)
    }
}

/// The side panel: week score with the ten goals, weekly targets, power-hours, plan context, actions.
private struct WeekSummaryPanel: View {
    let context: WeekContext
    @Environment(AppModel.self) private var app
    @State private var sharing: ShareRequest?

    var body: some View {
        List {
            Section {
                HeroCard(title: context.week.label, subtitle: heroSubtitle,
                         value: Format.score(context.heroScore, outOf: false), caption: "Woche",
                         progress: heroProgress)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.archiveCoverageLine)
                            .font(.thaliaCaption)
                            .foregroundStyle(coverageColor)
                        if lacksHealthValues {
                            // v11 P6.14 (3): the running week reads Apple Health, which only the iPhone has.
                            Label(WeekContext.lacksHealthHint, systemImage: "heart.text.square")
                                .font(.thaliaCaption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Button {
                            app.sheet = .explainer(.scoring)
                        } label: {
                            Label("Ziele gleich gewichtet", systemImage: "questionmark.circle")
                                .font(.thaliaCaption)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }

            if context.isClosed && context.isFrozen {
                // v10 (Grundregel 2): a closed week before the current segment – "Neu berechnen".
                Section {
                    FrozenWeekNote(context: context)
                }
            }

            // v9 (decision 9): both scores of a week with grades or a value laut Unterlagen.
            if context.showsArchive {
                Section {
                    ArchiveScores(context: context)
                } header: {
                    Label("Archiv", systemImage: "archivebox")
                }
            }

            // R68: one coloured list – each goal with its bar and score.
            Section {
                ForEach(context.goals) { goal in
                    GoalScoreLine(goal: goal, week: liveGoalWeek(goal), isExcused: context.isGoalExcused(goal),
                                  fallback: archiveGoalScore(goal), title: context.title(of: goal))
                }
            } header: {
                Text(goalsTitle)
            }

            targetsSection

            if let plan = context.plan, !(plan.title.isEmpty && plan.details.isEmpty) {
                Section("Wochenkontext") {
                    if !plan.title.isEmpty {
                        Text(plan.title).font(.subheadline.weight(.semibold))
                    }
                    if !plan.details.isEmpty {
                        Text(plan.details)
                            .font(.thaliaCaption)
                            .foregroundStyle(.secondary)
                    }
                    Button("Bearbeiten…") { app.sheet = .weekInfo(context.week) }
                        .buttonStyle(.borderless)
                        .font(.thaliaCaption)
                }
            }

            Section {
                Button {
                    app.sheet = .closeWeek(context.week)
                } label: {
                    Label(closeTitle, systemImage: closeSymbol)
                }
                Button {
                    app.sheet = .report(context.week)
                } label: {
                    Label("Bericht", systemImage: "doc.text")
                }
                // R56: plans exactly the week after this one.
                Button {
                    app.sheet = .planWeek(nextWeek)
                } label: {
                    Label("\(nextWeek.label) planen", systemImage: "sparkles")
                }
                // Kv12: the planning steps with Claude for the same week.
                if !app.isSandbox {
                    Button {
                        app.sheet = .planWithAI(nextWeek)
                    } label: {
                        Label(WeekPlanningEntry.title(nextWeek), systemImage: "wand.and.sparkles")
                    }
                }
                PDFShareButton(context: context)
                Button {
                    sharing = ShareRequest(content: .week(context))
                } label: {
                    Label("Woche als Bild teilen", systemImage: "photo")
                }
            }

            // v8: past weeks and several weeks as one PDF.
            Section {
                Button {
                    app.sheet = .importPast(pastWeek)
                } label: {
                    Label("Vergangene Woche nachtragen…", systemImage: "clock.arrow.circlepath")
                }
                Button {
                    app.sheet = .rangePDF
                } label: {
                    Label("Mehrere Wochen als PDF…", systemImage: "doc.richtext")
                }
            }
        }
        .sheet(item: $sharing) { request in
            ShareSheet(content: request.content)
                .environment(app)
                .toastHost(app)
        }
    }

    /// Orange while the week isn't fully comparable; a week of only sick or holiday days isn't a gap (v8).
    /// v9: an archive week isn't a gap either.
    private var coverageColor: Color {
        if context.score.isComplete || context.score.isExcused || context.isArchiveWeek { return .secondary }
        return Color.statusOrange
    }

    /// v9: "KW45 · Wertung laut Unterlagen" for a week without items.
    private var heroSubtitle: String {
        guard let label = context.heroScoreLabel else { return context.week.rangeLabel }
        return context.week.rangeLabel + " · " + label
    }

    private var heroProgress: Double {
        let value: Double = context.heroScore ?? 0
        return value / 10
    }

    /// v9: a week without items shows its goals under today's rules.
    private var goalsTitle: String {
        context.isArchiveWeek ? "Jahresziele · " + ImportWeekSummary.recalculatedLabel : "Jahresziele"
    }

    /// v11 P6.1: a frozen closed week shows the goal scores it stored (`fallback`), every other week the live ones.
    private func liveGoalWeek(_ goal: AnnualGoal) -> GoalWeek? {
        context.storedGoalScores == nil ? context.score.goalWeek[goal.key] : nil
    }

    /// The goal's score where the live one doesn't show: a week without items (archive), a frozen closed week (stored).
    private func archiveGoalScore(_ goal: AnnualGoal) -> Double? {
        guard !context.hasPlan || context.storedGoalScores != nil else { return nil }
        return context.shownGoalScore(goal.key)
    }

    /// v11 P6.14 (3): Mac, Watch, iPad – the running week reads Apple Health that this device doesn't have.
    private var lacksHealthValues: Bool {
        !HealthDevice.scoresHealth && context.lacksHealthValues
    }

    private var nextWeek: WeekKey { context.week.adding(weeks: 1) }
    /// v8: the week shown when it lies in the past, else nil (the window chooses).
    private var pastWeek: WeekKey? { context.week < app.today.week ? context.week : nil }
    private var closeTitle: String { context.isClosed ? "Abgeschlossen" : "Woche abschließen" }
    private var closeSymbol: String { context.isClosed ? "checkmark.seal.fill" : "flag.checkered" }

    /// R16: the one weekly-target list, plus the power-hours of the week.
    @ViewBuilder
    private var targetsSection: some View {
        let hasTargets: Bool = !context.weeklyTargets.isEmpty
        let totals: WorkTotals = context.workTotals()
        if hasTargets || !totals.isEmpty {
            Section("Wochenziele") {
                if hasTargets {
                    WeeklyTargetsList(context: context, onOpen: weekTargetOpener(context: context, app: app))
                }
                if !totals.isEmpty {
                    Button {
                        app.sheet = .explainer(.powerHours)
                    } label: {
                        Label(totals.explanation, systemImage: "equal.circle")
                            .font(.thaliaCaption)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }
}

/// R68: an annual goal in its colour – key, title, a thin bar and the week's score.
private struct GoalScoreLine: View {
    let goal: AnnualGoal
    let week: GoalWeek?
    /// v8: everything planned for the goal fell on sick or holiday days.
    var isExcused = false
    /// v9: the goal's value from archive grades (a week without items).
    var fallback: Double?
    /// v10 (§1.4.1): the goal's title in this week (a week of an earlier segment: the one of then).
    var title: String?

    private var score: Double? { week?.score ?? fallback }
    private var goalTitle: String { title ?? goal.title }

    /// "7,5" · "–"; v8: "entschuldigt".
    private var scoreText: String {
        if score == nil && isExcused { return WeekScore.excusedLabel }
        return Format.score(score, outOf: false)
    }

    private var fraction: Double {
        let value: Double = score ?? 0
        return min(1, max(0, value / 10))
    }

    private var spokenText: String {
        if score == nil && isExcused { return "\(goal.key) \(goalTitle): \(WeekScore.excusedLabel), krank oder Urlaub" }
        guard let score else { return "\(goal.key) \(goalTitle): noch keine Wertung" }
        let feedback: String = week?.rating.map { (rating: GoalRating) -> String in ", " + FeedbackScore.line(rating) } ?? ""
        return "\(goal.key) \(goalTitle): Wertung \(Format.score(score))" + feedback
    }

    private var scoreColor: Color {
        score == nil ? Color.secondary : GoalPalette.ink(goal: goal.key)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                KeyBadge(key: goal.key)
                Text(goalTitle)
                    .font(.thaliaCaption)
                    .thaliaLineLimit(1)
                Spacer(minLength: 4)
                // v13 (W1): the value never wraps.
                Text(scoreText)
                    .font(.thaliaCaption.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(scoreColor)
            }
            // v13 (W2/W5): the week's one bar style – capsule, gradient in the goal colour, grows in.
            WeekCapsuleBar(fraction: fraction, tint: GoalPalette.color(goal: goal.key), height: 4)
            // Kv13: the other person's feedback counts in („Rückmeldung 7,5/10 · zählt 50 %“).
            if let rating = week?.rating {
                Label(FeedbackScore.line(rating), systemImage: "text.bubble")
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenText)
    }
}
