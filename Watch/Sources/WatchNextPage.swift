import SwiftUI
import SwiftData
import ThaliaCore

/// v18 "Als Nächstes": every open item of today in one list – a tap on ✓ ticks it, Double Tap ticks the top one, a
/// swipe gives ½ or ✗. The order is the plan's (category, then item) and stays put: the codes shown are taken when the
/// page appears, so a ticked row keeps its place with its ✓ until the page is left. Below, "Diese Woche noch": the
/// n×-per-week items still short of their quota.
struct WatchNextPage: View {
    let context: WeekContext
    /// The page shows (WatchHomeView's selection): only then the top ✓ takes Double Tap – one per screen.
    var isActive: Bool = true

    @Environment(\.isLuminanceReduced) private var dimmed
    @State private var shownCodes: [String] = []
    @State private var shownWeeklyCodes: [String] = []
    /// The codes were taken once: back from the mark picker (a new `onAppear`) the list stays as it was.
    @State private var hasCaptured = false

    static let title = "Als Nächstes"
    static let weeklyTitle = "Diese Woche noch"
    /// Under the list: the swipe that gives ½ or ✗ (hidden in Always-On).
    static let swipeHint = "Nach links wischen: ½ oder ✗"

    var body: some View {
        let rows: [PlanItem] = WatchNextPage.todayRows(context, shown: shownCodes)
        let weekly: [PlanItem] = WatchNextPage.weeklyRows(context, shown: shownWeeklyCodes, excluding: rows)
        let primary: String? = isActive ? WatchNextPage.firstOpenCode(rows + weekly, context: context) : nil
        WatchNextContent(context: context, rows: rows, weekly: weekly, primaryCode: primary, showsHint: !dimmed)
            .navigationTitle(WatchNextPage.title)
            .onAppear {
                if !hasCaptured { capture() }
            }
            .onChange(of: isActive) { _, active in
                if active { capture() }
            }
            .onChange(of: context.today) { _, _ in
                capture()
            }
    }

    /// Takes the open items as they are now; ticked ones stay listed until the next capture.
    private func capture() {
        let day: DayKey = context.today
        shownCodes = context.openToDo(on: day).map(\.code)
        shownWeeklyCodes = context.openWeeklyToDo(on: day).map(\.code)
        hasCaptured = true
    }

    /// Today's open required items (the ring's count, without items that follow a measurement), plus those shown
    /// since the page appeared – in plan order, never re-sorted.
    static func todayRows(_ context: WeekContext, shown: [String]) -> [PlanItem] {
        let open: Set<String> = Set(context.openToDo(on: context.today).map(\.code))
        let kept: Set<String> = Set(shown)
        return context.items.filter { item in
            guard open.contains(item.code) || kept.contains(item.code) else { return false }
            return !context.isDerived(item)
        }
    }

    /// The n×-per-week items still open today (`openWeeklyToDo`), plus those shown since the page appeared.
    static func weeklyRows(_ context: WeekContext, shown: [String], excluding rows: [PlanItem]) -> [PlanItem] {
        let open: Set<String> = Set(context.openWeeklyToDo(on: context.today).map(\.code))
        let kept: Set<String> = Set(shown)
        let taken: Set<String> = Set(rows.map(\.code))
        return context.items.filter { item in
            guard !taken.contains(item.code) else { return false }
            return open.contains(item.code) || kept.contains(item.code)
        }
    }

    /// The first row without a mark – its ✓ takes Double Tap.
    static func firstOpenCode(_ items: [PlanItem], context: WeekContext) -> String? {
        items.first { context.mark($0, on: context.today) == nil }?.code
    }

    /// "Heute · 3 offen", "Heute – alles erfasst".
    static func headerText(open: Int) -> String {
        open == 0 ? "Heute – alles erfasst" : "Heute · \(open) offen"
    }
}

/// The list itself, or "Alles erfasst" when nothing is open.
private struct WatchNextContent: View {
    let context: WeekContext
    let rows: [PlanItem]
    let weekly: [PlanItem]
    let primaryCode: String?
    let showsHint: Bool

    var body: some View {
        if !context.hasPlan {
            // Without a plan nothing is "erfasst" – the hero says how the plan comes.
            ContentUnavailableView("Kein Plan", systemImage: "calendar",
                                   description: Text("Wochenplan am iPhone oder Mac importieren."))
        } else if rows.isEmpty && weekly.isEmpty {
            ContentUnavailableView("Alles erfasst", systemImage: "checkmark.circle")
        } else {
            list
        }
    }

    private var list: some View {
        let day: DayKey = context.today
        let open: Int = rows.filter { context.mark($0, on: day) == nil }.count
        return List {
            if !rows.isEmpty {
                Section {
                    ForEach(rows) { item in
                        WatchItemRow(item: item, context: context, showsKey: true, isPrimary: item.code == primaryCode)
                    }
                } header: {
                    Text(WatchNextPage.headerText(open: open))
                } footer: {
                    if showsHint && open > 0 {
                        Text(WatchNextPage.swipeHint)
                    }
                }
            }
            if !weekly.isEmpty {
                Section {
                    ForEach(weekly) { item in
                        WatchItemRow(item: item, context: context, showsKey: true, isPrimary: item.code == primaryCode)
                    }
                } header: {
                    Text(WatchNextPage.weeklyTitle)
                }
            }
        }
    }
}
