#if os(macOS)
import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore

/// v18 (Mac): what the main window's sidebar selects – a tab, or a page of Today (its categories stand right in the
/// sidebar, so Today needs no list column of its own).
enum MacSidebarItem: Hashable {
    case tab(AppTab)
    case page(TodayPage)
}

/// v18 (Mac): the main window's sidebar – "Heute" (or the day shown) with its ring, its hints and its categories,
/// "Abschluss und Notizen", then Woche, Ziele and Rückblick; the grey lines (F4.1) at its foot. One reader for the day's
/// week, shared with those lines while it is today's week. Before, Today had its own 250-pt list next to the page, and
/// "Heute im Blick" never had room at the default window size.
struct MacSidebar: View {
    /// The column's width: at least 220 pt, 260 pt to begin with (MacRoot sets the split view's column width).
    static let minWidth: CGFloat = 220
    static let idealWidth: CGFloat = 260
    static let maxWidth: CGFloat = 340

    @Environment(AppModel.self) private var app

    var body: some View {
        let _ = diagBody("MacSidebar")
        let day: DayKey = app.selectedDay
        // The same reader as Today's (`TodayView`, with the goal year) – the shared cache (`WeekContextCache`) hands both
        // the same week, so the sidebar's numbers are the page's and a mark builds the week once.
        WeekReader(week: day.week, today: app.today) { context in
            MacSidebarList(context: context, day: day)
        }
    }
}

/// The sidebar's list for one day's week.
private struct MacSidebarList: View {
    let context: WeekContext
    let day: DayKey
    @Environment(AppModel.self) private var app

    /// The day's categories – exactly Today's pages.
    private var pages: [TrackCategory] {
        context.todayCategories(day)
    }

    /// "Heute", or the day shown ("Do, 17. Dez.").
    private var dayTitle: String {
        day == app.today ? "Heute" : day.shortLabel
    }

    /// The grey lines leave out today's head while the sidebar's head already shows today.
    private var glanceShowsDay: Bool {
        !(context.hasPlan && day == app.today)
    }

    var body: some View {
        let categories: [TrackCategory] = pages
        // The grey lines stand below the list, not over it: as a safe-area inset the day's long list ran underneath
        // them (CI run 80 – the categories and the lines were drawn over each other).
        VStack(spacing: 0) {
            list(categories)
            Divider()
            VStack(alignment: .leading, spacing: Space.s) {
                // v11 P4.18: a lasting sync problem at the foot of the sidebar.
                SyncProblemBar(compact: true)
                // F4.1: today and the week in a few grey lines, always in view.
                SidebarGlance(context: context, showsDay: glanceShowsDay)
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Never narrower than its names and badges need (CI run 80: 140 pt cut "Ernährung" to "Er…").
        .frame(minWidth: MacSidebar.minWidth, idealWidth: MacSidebar.idealWidth)
    }

    private func list(_ categories: [TrackCategory]) -> some View {
        List(selection: selection(categories)) {
            Section {
                if context.hasPlan {
                    head
                    ForEach(categories) { category in
                        MacSidebarCategoryRow(context: context, category: category, day: day)
                            .tag(MacSidebarItem.page(.category(category.key)))
                    }
                    Label("Abschluss und Notizen", systemImage: "moon.stars")
                        .tag(MacSidebarItem.page(.day))
                } else {
                    noPlanRow
                        .tag(MacSidebarItem.tab(.today))
                }
            } header: {
                Text(dayTitle)
            }
            Section {
                Label("Woche", systemImage: "tablecells")
                    .tag(MacSidebarItem.tab(.week))
                Label("Ziele", systemImage: "target")
                    .tag(MacSidebarItem.tab(.goals))
                Label("Rückblick", systemImage: "chart.bar.xaxis")
                    .tag(MacSidebarItem.tab(.review))
            }
            // Kv12 wave 3: the people this person follows – each opens their week as a sheet (no selection of its own).
            if app.sharing.followsAnyone {
                Section {
                    ForEach(app.sharing.incoming, id: \.id) { (share: IncomingShare) in
                        MacSidebarSharedRow(share: share)
                    }
                } header: {
                    Text("Geteilt mit mir")
                }
            }
        }
    }

    /// R59/R60: the ring and "73 % erfasst" (a click shows or hides "Heute im Blick"), the day's note and the work-free
    /// hint, on today yesterday's line – what Today's list head showed before.
    private var head: some View {
        VStack(alignment: .leading, spacing: 6) {
            TodayFillButton(context: context, day: day, opensColumn: true)
            TodayDayHints(context: context, day: day)
            if day == app.today {
                // v11 P5.1: Tue–Sun yesterday is in this week – no reader of its own.
                YesterdayBanner(today: app.today, style: .sidebar, context: context)
                    // The grey lines' look (`SidebarGlance`), where it stood before.
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, Space.xs)
        .listRowBackground(Color.clear)
    }

    /// Without a plan: one row that shows Today (the import or the archive day).
    private var noPlanRow: some View {
        let archived: Bool = context.isArchiveWeek && context.week < app.today.week
        let title: String = archived ? "Archiv" : "Kein Plan"
        let symbol: String = archived ? "archivebox" : "square.and.arrow.down"
        return Label(title, systemImage: symbol)
    }

    /// v11 P4.4: never nil – a click into the empty part of the list keeps the page. On Today the selected row is the
    /// page Today shows (the first category until one is chosen, like `TodayContent`); without a plan the one row.
    private func selection(_ categories: [TrackCategory]) -> Binding<MacSidebarItem?> {
        let model: AppModel = app
        let hasPlan: Bool = context.hasPlan
        let fallback: TodayPage = categories.first.map { TodayPage.category($0.key) } ?? TodayPage.day
        return Binding<MacSidebarItem?>(get: {
            let tab: AppTab = model.sidebar ?? .today
            guard tab == .today else { return MacSidebarItem.tab(tab) }
            guard hasPlan else { return MacSidebarItem.tab(.today) }
            return MacSidebarItem.page(model.todayPage ?? fallback)
        }, set: { item in
            guard let item else { return }
            switch item {
            case .tab(let tab):
                model.sidebar = tab
                model.tab = tab
            case .page(let page):
                model.sidebar = .today
                model.tab = .today
                model.todayPage = page
            }
        })
    }
}

/// Kv12 wave 3: a person this person follows („Geteilt mit mir“) – a click opens their week (`AppSheet.sharePartner`).
private struct MacSidebarSharedRow: View {
    let share: IncomingShare
    @Environment(AppModel.self) private var app

    var body: some View {
        let sharing: ShareService = app.sharing
        let ended: Bool = sharing.isEnded(share)
        Button {
            guard !app.blocksSheetCommands else { return }
            app.sheet = .sharePartner(share.id)
        } label: {
            Label {
                Text(sharing.ownerName(of: share))
                    .lineLimit(1)
            } icon: {
                Image(systemName: ended ? "person.crop.circle.badge.xmark" : "person.crop.circle")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(ended ? ShareTexts.ended : "Woche von \(sharing.ownerName(of: share)) ansehen")
        .accessibilityHint(ended ? ShareTexts.ended : "Öffnet die geteilte Woche")
    }
}

/// v18: a category of the day in the sidebar – the goal's colour, the title in one line (the tooltip shows it whole)
/// and "2/5" recorded, or its score (✓ without one) once complete.
private struct MacSidebarCategoryRow: View {
    let context: WeekContext
    let category: TrackCategory
    let day: DayKey
    @Environment(AppModel.self) private var app

    /// "2/5" · "7,5" · "✓"; nil when nothing is due (only values or power-hours).
    private func badgeText(_ entry: CategoryDay) -> Text? {
        guard entry.due > 0 else { return nil }
        if entry.isComplete, let score = entry.score { return Text(verbatim: Format.score(score)) }
        if entry.isComplete { return Text(verbatim: "✓") }
        return Text(verbatim: "\(entry.due - entry.blank)/\(entry.due)")
    }

    var body: some View {
        let entry: CategoryDay = context.score.category(category.key, on: day)
        Label {
            Text(category.title)
                .lineLimit(1)
        } icon: {
            Image(systemName: "circle.fill")
                .imageScale(.small)
                .foregroundStyle(GoalPalette.color(category: category.key))
                .accessibilityHidden(true)
        }
        .badge(badgeText(entry))
        // R60: a long name is cut – the tooltip shows it whole, with its key.
        .help("\(category.key) \(category.title)")
        .contextMenu {
            Button("Öffnen", systemImage: "arrow.forward.circle") { open() }
            // Kv11: a quick note about the category – a day note that starts with its title.
            Button("Notiz…", systemImage: "note.text") {
                app.sheet = .quickNote(.topic(title: category.title, day: day))
            }
        }
    }

    private func open() {
        app.sidebar = .today
        app.tab = .today
        app.todayPage = .category(category.key)
    }
}
#endif
