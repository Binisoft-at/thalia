import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore

// MARK: „Punkt finden…“ (v18, WP25)

/// v18 (WP25): the pages „Punkt finden…“ offers next to the items and categories.
enum QuickFindPage: String, CaseIterable, Hashable {
    case today, week, goals, review, readingList, planBasis, settings

    var title: String {
        switch self {
        case .today: "Heute"
        case .week: "Woche"
        case .goals: "Ziele"
        case .review: "Rückblick"
        case .readingList: "Leseliste"
        case .planBasis: "Planbasis"
        case .settings: "Einstellungen"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .week: "tablecells"
        case .goals: "target"
        case .review: "chart.bar.xaxis"
        case .readingList: "books.vertical"
        case .planBasis: "doc.text"
        case .settings: "gearshape"
        }
    }
}

/// v18 (WP25): one line of „Punkt finden…“ – an item due on the day shown, a category with a page that day, or a page.
struct QuickFindHit: Identifiable {
    /// Where the line leads.
    enum Destination {
        case item(PlanItem)
        case category(String)
        case page(QuickFindPage)
    }

    let id: String
    let target: Destination
    let title: String
    let detail: String
    /// The goal-coloured key in front ("1.1"); nil for a page.
    let badgeKey: String?
    /// A page's symbol.
    let symbol: String?
    /// An item's mark on the day (nil: not recorded yet).
    let mark: Mark?
    /// The line's place among all lines shown – ↑ and ↓ walk it.
    var index: Int = 0

    var item: PlanItem? {
        if case .item(let item) = target { return item }
        return nil
    }

    var isItem: Bool { item != nil }
}

/// v18 (WP25): the lines under one heading (Punkte, Kategorien, Seiten).
struct QuickFindSection: Identifiable {
    let id: String
    let title: String
    let hits: [QuickFindHit]
}

/// v18 (WP25): what „Punkt finden…“ lists for a text – case- and diacritic-insensitive on title and key
/// (`localizedStandardContains`), lines that start with the text first within their section, at most `limit` lines in
/// all. Without a text the day's open items come first, then the categories and the pages.
enum QuickFind {
    static let limit: Int = 30

    static func sections(query raw: String, context: WeekContext, day: DayKey, today: DayKey,
                         offersSettings: Bool) -> [QuickFindSection] {
        let query: String = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let dayTitle: String = day == today ? "heute" : day.shortLabel
        let itemTitle: String = query.isEmpty ? "Noch offen · \(dayTitle)" : "Punkte · \(dayTitle)"
        let all: [QuickFindSection] = [
            QuickFindSection(id: "items", title: itemTitle, hits: itemHits(query: query, context: context, day: day)),
            QuickFindSection(id: "categories", title: "Kategorien", hits: categoryHits(query: query, context: context, day: day)),
            QuickFindSection(id: "pages", title: "Seiten", hits: pageHits(query: query, offersSettings: offersSettings)),
        ]
        return numbered(all)
    }

    /// All lines in the order they are shown.
    static func flat(_ sections: [QuickFindSection]) -> [QuickFindHit] {
        sections.flatMap { $0.hits }
    }

    /// Cuts to `limit` lines in all and numbers them in order; empty sections drop out.
    private static func numbered(_ sections: [QuickFindSection]) -> [QuickFindSection] {
        var result: [QuickFindSection] = []
        var next: Int = 0
        for section in sections {
            var kept: [QuickFindHit] = []
            for hit in section.hits {
                guard next < limit else { break }
                var line: QuickFindHit = hit
                line.index = next
                kept.append(line)
                next += 1
            }
            if !kept.isEmpty {
                result.append(QuickFindSection(id: section.id, title: section.title, hits: kept))
            }
        }
        return result
    }

    // MARK: Matching

    private static func matches(_ texts: [String], _ query: String) -> Bool {
        texts.contains { $0.localizedStandardContains(query) }
    }

    private static func startsWith(_ text: String, _ query: String) -> Bool {
        text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil
    }

    // MARK: Lines

    /// The items due on `day` (plan order): without a text the open ones (no mark yet, one can be set).
    private static func itemHits(query: String, context: WeekContext, day: DayKey) -> [QuickFindHit] {
        let due: [PlanItem] = context.items(on: day)
        if query.isEmpty {
            let open: [PlanItem] = due.filter { item in
                context.mark(item, on: day) == nil && !context.options(item, on: day).isEmpty && !context.isDerived(item)
            }
            return open.map { itemHit($0, context: context, day: day) }
        }
        var leading: [QuickFindHit] = []
        var others: [QuickFindHit] = []
        for item in due {
            let texts: [String] = [item.title, item.code, item.categoryKey]
            guard matches(texts, query) else { continue }
            let hit: QuickFindHit = itemHit(item, context: context, day: day)
            if startsWith(item.title, query) {
                leading.append(hit)
            } else {
                others.append(hit)
            }
        }
        return leading + others
    }

    private static func itemHit(_ item: PlanItem, context: WeekContext, day: DayKey) -> QuickFindHit {
        let categoryTitle: String = context.category(item.categoryKey)?.title ?? ""
        let mark: Mark? = context.mark(item, on: day)
        return QuickFindHit(id: "item-" + item.code, target: .item(item), title: item.title, detail: categoryTitle,
                            badgeKey: item.categoryKey, symbol: nil, mark: mark)
    }

    /// The day's categories (exactly Today's pages).
    private static func categoryHits(query: String, context: WeekContext, day: DayKey) -> [QuickFindHit] {
        var leading: [QuickFindHit] = []
        var others: [QuickFindHit] = []
        for category in context.todayCategories(day) {
            let texts: [String] = [category.title, category.key]
            if !query.isEmpty {
                guard matches(texts, query) else { continue }
            }
            let hit: QuickFindHit = categoryHit(category, context: context, day: day)
            let leads: Bool = !query.isEmpty && (startsWith(category.title, query) || startsWith(category.key, query))
            if leads {
                leading.append(hit)
            } else {
                others.append(hit)
            }
        }
        return leading + others
    }

    /// "Kategorie · 3 von 5 erfasst".
    private static func categoryHit(_ category: TrackCategory, context: WeekContext, day: DayKey) -> QuickFindHit {
        let entry: CategoryDay = context.score.category(category.key, on: day)
        let recorded: Int = entry.due - entry.blank
        let detail: String = entry.due > 0 ? "Kategorie · \(recorded) von \(entry.due) erfasst" : "Kategorie"
        return QuickFindHit(id: "category-" + category.key, target: .category(category.key), title: category.title,
                            detail: detail, badgeKey: category.key, symbol: nil, mark: nil)
    }

    /// Heute, Woche, Ziele, Rückblick, Leseliste, Planbasis, Einstellungen (not on the tour's practice page).
    private static func pageHits(query: String, offersSettings: Bool) -> [QuickFindHit] {
        var leading: [QuickFindHit] = []
        var others: [QuickFindHit] = []
        for page in QuickFindPage.allCases {
            if page == .settings && !offersSettings { continue }
            if !query.isEmpty && !page.title.localizedStandardContains(query) { continue }
            let hit = QuickFindHit(id: "page-" + page.rawValue, target: .page(page), title: page.title, detail: "Seite",
                                   badgeKey: nil, symbol: page.symbol, mark: nil)
            if !query.isEmpty && startsWith(page.title, query) {
                leading.append(hit)
            } else {
                others.append(hit)
            }
        }
        return leading + others
    }
}

// MARK: Sheet

/// v18 (WP25): „Punkt finden…“ (Gehe zu, ⌘K; iPhone and iPad also Heute → ⋯ → „Suchen…“) – a field, the matching
/// items of the day shown, its categories and the pages. ↑ and ↓ choose a line, Return opens it, Esc closes. An item opens
/// on its category page, selected, so 1–4 mark it right away (Mac, iPad).
struct QuickFindSheet: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let day: DayKey = app.selectedDay
        NavigationStack {
            // The same reader as Today's – the shared cache hands out the same week.
            WeekReader(week: day.week, today: app.today) { context in
                QuickFindContent(context: context, day: day)
            }
            .navigationTitle("Punkt finden")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { app.sheet = nil }
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .thaliaSheetFrame(width: 520, height: 440)
    }
}

/// The field and the lines for one week.
private struct QuickFindContent: View {
    let context: WeekContext
    let day: DayKey
    @Environment(AppModel.self) private var app
    @State private var query: String = ""
    /// The chosen line (`QuickFindHit.index`).
    @State private var selected: Int = 0
    @State private var started = false
    @FocusState private var fieldFocused: Bool

    /// The keys the field answers besides typing (Return is its submit).
    static var keys: Set<KeyEquivalent> {
        [KeyEquivalent.upArrow, KeyEquivalent.downArrow, KeyEquivalent.escape]
    }

    var body: some View {
        let sections: [QuickFindSection] = QuickFind.sections(query: query, context: context, day: day, today: app.today,
                                                              offersSettings: !app.isSandbox)
        let hits: [QuickFindHit] = QuickFind.flat(sections)
        let chosen: Int = hits.isEmpty ? -1 : min(max(selected, 0), hits.count - 1)
        VStack(spacing: 0) {
            searchField(hits)
                .padding(.horizontal, Space.l)
                .padding(.top, Space.s)
                .padding(.bottom, Space.s)
            if hits.isEmpty {
                QuickFindEmpty(query: query)
            } else {
                QuickFindList(sections: sections, selected: chosen, day: day) { hit in
                    open(hit)
                }
            }
            #if os(macOS)
            keyHint
            #endif
        }
        .onChange(of: query) { _, _ in selected = 0 }
        .onAppear(perform: start)
        // A moment after appearing: a focus set while the sheet still slides in can get lost.
        .task {
            try? await Task.sleep(for: .milliseconds(300))
            fieldFocused = true
        }
    }

    private func searchField(_ hits: [QuickFindHit]) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.textSecondary)
                .accessibilityHidden(true)
            TextField("Punkt, Kategorie oder Seite", text: $query)
                .textFieldStyle(.plain)
                .font(.title3)
                .autocorrectionDisabled()
                .focused($fieldFocused)
                .submitLabel(.go)
                .onSubmit { openChosen(hits) }
                .onKeyPress(keys: QuickFindContent.keys) { press in
                    handleKey(press.key, count: hits.count)
                }
            if !query.isEmpty {
                Button {
                    query = ""
                    fieldFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Text löschen")
            }
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .background(Color.surfaceInset, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
    }

    #if os(macOS)
    /// The keys, as the week table's cursor says them.
    private var keyHint: some View {
        Text("Pfeiltasten wählen · Return öffnet · Esc schließt")
            .font(.rowMeta)
            .foregroundStyle(Color.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.s)
    }
    #endif

    /// The screenshot's word (`-DemoScreen quick-find`), once.
    private func start() {
        guard !started else { return }
        started = true
        let preset: String = app.quickFindStartQuery
        if !preset.isEmpty {
            query = preset
            app.quickFindStartQuery = ""
        }
    }

    /// ↑ ↓ move the chosen line, Esc closes.
    private func handleKey(_ key: KeyEquivalent, count: Int) -> KeyPress.Result {
        if key == KeyEquivalent.escape {
            app.sheet = nil
            return .handled
        }
        guard count > 0 else { return .ignored }
        let current: Int = min(max(selected, 0), count - 1)
        if key == KeyEquivalent.upArrow {
            selected = max(0, current - 1)
            return .handled
        }
        if key == KeyEquivalent.downArrow {
            selected = min(count - 1, current + 1)
            return .handled
        }
        return .ignored
    }

    private func openChosen(_ hits: [QuickFindHit]) {
        guard !hits.isEmpty else { return }
        let index: Int = min(max(selected, 0), hits.count - 1)
        open(hits[index])
    }

    private func open(_ hit: QuickFindHit) {
        switch hit.target {
        case .item(let item):
            app.openFoundItem(code: item.code, categoryKey: item.categoryKey)
        case .category(let key):
            app.openFoundCategory(key)
        case .page(let page):
            app.openFoundPage(page)
        }
    }
}

/// Nothing matches the text.
private struct QuickFindEmpty: View {
    let query: String

    var body: some View {
        let text: String = query.trimmingCharacters(in: .whitespacesAndNewlines)
        ContentUnavailableView("Nichts gefunden", systemImage: "magnifyingglass",
                               description: Text("Kein Punkt, keine Kategorie und keine Seite passt zu „\(text)“."))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The lines under their headings; the chosen one stays in view.
private struct QuickFindList: View {
    let sections: [QuickFindSection]
    let selected: Int
    let day: DayKey
    let onOpen: (QuickFindHit) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.hits) { hit in
                            row(hit)
                                .listRowInsets(EdgeInsets(top: 1, leading: Space.s, bottom: 1, trailing: Space.s))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }
                    } header: {
                        Text(section.title)
                    }
                }
            }
            .listStyle(.plain)
            .onChange(of: selected) { _, index in
                scroll(to: index, proxy: proxy)
            }
        }
    }

    /// An item also offers „Notiz…“ (Kv11) on a long press or a right click.
    @ViewBuilder
    private func row(_ hit: QuickFindHit) -> some View {
        if let item = hit.item {
            QuickFindRow(hit: hit, isSelected: hit.index == selected) { onOpen(hit) }
                .contextMenu {
                    Button("Öffnen", systemImage: "arrow.forward.circle") { onOpen(hit) }
                    Button("Notiz…", systemImage: "note.text") { app.sheet = .quickNote(.item(item, day)) }
                }
        } else {
            QuickFindRow(hit: hit, isSelected: hit.index == selected) { onOpen(hit) }
        }
    }

    private func scroll(to index: Int, proxy: ScrollViewProxy) {
        guard let hit = QuickFind.flat(sections).first(where: { $0.index == index }) else { return }
        proxy.scrollTo(hit.id)
    }
}

/// One line: the key (or the page's symbol), title and what it is, an item's mark of the day.
private struct QuickFindRow: View {
    let hit: QuickFindHit
    let isSelected: Bool
    let action: () -> Void

    private var fill: Color {
        isSelected ? Brand.accent.opacity(0.16) : Color.clear
    }

    private var spokenText: String {
        var parts: [String] = [hit.title]
        if !hit.detail.isEmpty { parts.append(hit.detail) }
        if hit.isItem { parts.append(hit.mark.accessibilityText) }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        let traits: AccessibilityTraits = isSelected ? .isSelected : []
        Button(action: action) {
            HStack(spacing: Space.s) {
                leading
                VStack(alignment: .leading, spacing: 1) {
                    Text(hit.title)
                        .font(.rowTitle)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    if !hit.detail.isEmpty {
                        Text(hit.detail)
                            .font(.rowMeta)
                            .foregroundStyle(Color.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: Space.s)
                trailing
            }
            .padding(.horizontal, Space.s)
            .padding(.vertical, Space.xs + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spokenText)
        .accessibilityAddTraits(traits)
    }

    @ViewBuilder
    private var leading: some View {
        if let key = hit.badgeKey {
            KeyBadge(key: key, aligned: true)
        } else {
            Image(systemName: hit.symbol ?? "doc")
                .font(.body)
                .foregroundStyle(Brand.accent)
                .frame(minWidth: 30)
                .accessibilityHidden(true)
        }
    }

    /// An item's mark (a dashed circle while open); the chosen page or category shows ↩.
    @ViewBuilder
    private var trailing: some View {
        if hit.isItem {
            Image(systemName: hit.mark.symbolName)
                .font(.body)
                .foregroundStyle(hit.mark.textColor)
                .accessibilityHidden(true)
        } else if isSelected {
            Image(systemName: "arrow.turn.down.left")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .accessibilityHidden(true)
        }
    }
}
