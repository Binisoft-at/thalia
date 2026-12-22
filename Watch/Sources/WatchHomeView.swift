import SwiftUI
import SwiftData
import Combine
import BinisoftKit
import ThaliaCore

/// Today on the wrist (U16, R34): page 1 is the hero – the day's ring, what is open per category (a tap opens its
/// page) and the counters with − / +; v18: page 2 "Als Nächstes" lists every open item of today; then one page per
/// category with required items or values – ✓ with one tap, ½ / ✗ with a swipe, everything else with two, values
/// with − / + or the crown.
struct WatchHomeView: View {
    static let firstPage = "today"
    /// v18: the "Als Nächstes" page right after the hero.
    static let nextPage = "next"

    @State private var today = DayKey.today()
    @State private var page = WatchHomeView.firstPage
    @State private var path = NavigationPath()
    /// v18: one banner for marks and power-hours, with "Widerrufen" (WatchFeedback.swift).
    @State private var feedback = WatchFeedback()
    /// v18 CI: the `-DemoScreen` page was chosen once.
    @State private var appliedLaunchScreen = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    /// v18 CI: `-Demo -DemoScreen <name>` – "next", "category", "today-aod"; nil outside the demo.
    static let demoScreen: String? = LaunchOptions.current.isDemo ? LaunchOptions.current.screen : nil
    /// v18 CI "today-aod": the hero as it shows in Always-On.
    static var forcesDimmed: Bool { demoScreen == "today-aod" }

    var body: some View {
        let dimmed: Bool = isLuminanceReduced || WatchHomeView.forcesDimmed
        // v11 P2.14: no goal year (results, segments, entries, category week scores) – like the widget snapshot.
        WeekReader(week: today.week, today: today, goalYear: false) { context in
            let pages = WatchPages.categories(context)
            TabView(selection: $page) {
                NavigationStack(path: $path) {
                    WatchTodayPage(context: context, pages: pages, isActive: page == WatchHomeView.firstPage,
                                   onOpen: { key in page = key },
                                   onNext: { page = WatchHomeView.nextPage },
                                   onPowerHours: { path.append(WatchRoute.powerHours) })
                    .navigationDestination(for: WatchRoute.self) { route in
                        WatchRouteView(route: route, context: context) { block, powerHours, area in
                            powerHoursSaved(block, powerHours: powerHours, area: area)
                        }
                    }
                }
                .containerBackground(WatchHomeView.heroBackground(dimmed: dimmed), for: .tabView)
                .tag(WatchHomeView.firstPage)
                NavigationStack {
                    WatchNextPage(context: context, isActive: page == WatchHomeView.nextPage)
                }
                .tag(WatchHomeView.nextPage)
                ForEach(pages) { category in
                    NavigationStack { WatchCategoryPage(context: context, category: category) }
                        .tag(category.key)
                }
            }
            .tabViewStyle(.verticalPage)
            .onAppear { applyLaunchScreen(pages) }
            .onChange(of: pages.count) { _, _ in
                applyLaunchScreen(pages)
            }
        }
        .overlay(alignment: .bottom) {
            WatchFeedbackBanner(feedback: feedback)
        }
        .environment(feedback)
        // v18 Always-On: the system's value, or forced for the CI screen "today-aod".
        .environment(\.isLuminanceReduced, dimmed)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshToday() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            refreshToday()
        }
    }

    /// v18: the hero's page background – the accent's gradient; plain black in Always-On (less light, no burn-in).
    static func heroBackground(dimmed: Bool) -> AnyShapeStyle {
        if dimmed { return AnyShapeStyle(Color.black) }
        return AnyShapeStyle(Color.accentColor.gradient.opacity(0.35))
    }

    /// R1: follows the system's day – on return and at midnight while the app stays open.
    private func refreshToday() {
        let now = DayKey.today()
        if now != today { today = now }
    }

    /// v18 CI: "next" opens "Als Nächstes", "category" the first category page (once, as soon as there is one).
    private func applyLaunchScreen(_ pages: [TrackCategory]) {
        guard !appliedLaunchScreen, let screen = WatchHomeView.demoScreen else { return }
        switch screen {
        case "next":
            page = WatchHomeView.nextPage
            appliedLaunchScreen = true
        case "category":
            guard let first = pages.first else { return }
            page = first.key
            appliedLaunchScreen = true
        default:
            appliedLaunchScreen = true
        }
    }

    /// R48: back to page 1 with "+1 PH · stammloop – Widerrufen" for four seconds and a success tap (v11 P8.7).
    private func powerHoursSaved(_ block: WorkBlock, powerHours: Double, area: String) {
        path = NavigationPath()
        page = WatchHomeView.firstPage
        feedback.show("+\(Format.powerHours(powerHours)) · \(area)", undo: {
            undoPowerHours(block)
        })
        WatchHaptic.success.play()
    }

    /// v11 P8.7: "Widerrufen" on the banner – the block goes to "Zuletzt gelöscht" (restorable there).
    private func undoPowerHours(_ block: WorkBlock) {
        TrackerStore(context: modelContext).trash([block])
        feedback.show("Power-Hours gelöscht", undo: nil)
        WatchHaptic.click.play()
    }
}

/// Which categories get a page and what page 1 lists (R34, H1).
enum WatchPages {
    /// Required today: fixed, n× per week or progress, due, no "Nebensache", not derived, not already
    /// done often enough on other days.
    static func isRequired(_ item: PlanItem, in context: WeekContext) -> Bool {
        let day = context.today
        guard !item.isSecondary, context.applies(item, on: day), !context.isDerived(item),
              !context.isQuotaMetElsewhere(item, on: day) else { return false }
        switch item.schedule {
        case .fixed, .progress, .weekly: return true
        case .conditional, .optional: return false
        }
    }

    /// A value entered on the watch that is not a page-1 counter (weight …, also from Health – it is never
    /// counted as missing, H1). Spending never calls for a page of its own (R2).
    static func isPageValue(_ measure: MeasureDefinition, in context: WeekContext) -> Bool {
        guard !measure.isSecondary, context.applies(measure, on: context.today) else { return false }
        switch WatchMeasureKind.of(measure, in: context) {
        case .value: return !WatchMeasureKind.isCounter(measure, in: context)
        case .health: return true
        case .expense, .list, .hidden: return false
        }
    }

    /// Pages only for categories with required items or values to enter – no empty pages.
    static func categories(_ context: WeekContext) -> [TrackCategory] {
        context.categories.filter { category in
            context.items.contains { $0.categoryKey == category.key && isRequired($0, in: context) }
                || context.measures.contains { $0.categoryKey == category.key && isPageValue($0, in: context) }
        }
    }

    /// The items listed on a category page (required ones, conditional and optional, "Nebensachen").
    static func items(in category: TrackCategory, context: WeekContext) -> [PlanItem] {
        let day = context.today
        return context.items.filter {
            $0.categoryKey == category.key && context.applies($0, on: day) && !context.isDerived($0)
                && !context.isQuotaMetElsewhere($0, on: day)
        }
    }

    /// The measurements listed on a category page.
    static func measures(in category: TrackCategory, context: WeekContext) -> [MeasureDefinition] {
        context.measures.filter {
            $0.categoryKey == category.key && context.applies($0, on: context.today) && WatchMeasureKind.of($0, in: context) != .hidden
        }
    }

    /// Page 1 "Zähler": day measurements that add up, with − / +.
    static func counters(_ context: WeekContext) -> [MeasureDefinition] {
        context.measures.filter { context.applies($0, on: context.today) && WatchMeasureKind.isCounter($0, in: context) }
    }

    /// Page 1 "Offen": categories with empty required items today ("1.1 Ernährung · 2").
    static func openGroups(_ context: WeekContext, pages: [TrackCategory]) -> [WatchOpenGroup] {
        let open = context.openToDo(on: context.today)
        return pages.compactMap { (category: TrackCategory) -> WatchOpenGroup? in
            let count = open.filter { $0.categoryKey == category.key }.count
            guard count > 0 else { return nil }
            let name: String = shortTitle(category.title)
            let fill: Double = dayFill(context.score.category(category.key, on: context.today))
            return WatchOpenGroup(key: category.key, title: "\(category.key) \(name)", count: count, name: name, fill: fill)
        }
    }

    /// v18: the share of a category's due items with an entry today (its mini ring); 0 when nothing is due.
    static func dayFill(_ entry: CategoryDay) -> Double {
        guard entry.due > 0 else { return 0 }
        return Double(entry.due - entry.blank) / Double(entry.due)
    }

    /// "Ernährung und Gewicht" → "Ernährung" (the app's rule for chips).
    static func shortTitle(_ title: String) -> String {
        let first = title.split(whereSeparator: { $0 == " " || $0 == "&" || $0 == "/" }).first.map(String.init) ?? title
        return first.count > 13 ? String(first.prefix(12)) + "." : first
    }
}

struct WatchOpenGroup: Identifiable {
    let key: String
    let title: String
    let count: Int
    /// v12 (U1): the short title alone ("Ernährung"), shown next to the key.
    var name: String = ""
    /// v18: today's fill of the category (0…1) for its mini ring.
    var fill: Double = 0
    var id: String { key }
}

/// Page 1 (R34), v18 the hero: the day's ring with "Heute · 3 offen" and the week, what is open per category (a tap
/// opens its page) and the counters with − / +. The bottom bar: "Power-Hours" (not while they come from the apps) and
/// "Als Nächstes" – Double Tap opens it.
private struct WatchTodayPage: View {
    let context: WeekContext
    let pages: [TrackCategory]
    /// The hero shows (WatchHomeView's selection): only then "Als Nächstes" takes Double Tap – one per screen.
    var isActive: Bool = true
    let onOpen: (String) -> Void
    /// v18: "Als Nächstes" – the page after the hero.
    let onNext: () -> Void
    /// v18: "Power-Hours" – pushes the area picker.
    let onPowerHours: () -> Void

    /// v11 P8.11: the next step without a plan (the status above stays the short "Kein Plan").
    static let noPlanText = "Wochenplan am iPhone oder Mac importieren – danach kommt er über iCloud."
    /// v11 P4.13/P4.18: the watch's store couldn't use iCloud at launch.
    static let localOnlyText = "Nur auf der Watch gespeichert – iCloud nicht verfügbar"
    /// v18 (v13 §1.3.1): the power-hours come from the apps – the watch offers no own entry.
    static let workFromAppsText = "Power-Hours kommen aus Theo"

    /// v11 P4.13/P4.18: data stays on the watch (a local or temporary store, not the demo).
    @MainActor
    static var isLocalOnly: Bool {
        switch Persistence.shared.mode {
        case .local, .memory: return true
        case .iCloud, .demo: return false
        }
    }

    var body: some View {
        let groups = WatchPages.openGroups(context, pages: pages)
        let counters = WatchPages.counters(context)
        List {
            Section {
                WatchDayStatus(context: context)
                    .listRowBackground(Color.clear)
                if WatchTodayPage.isLocalOnly {
                    Text(WatchTodayPage.localOnlyText)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                if !context.hasPlan {
                    Text(WatchTodayPage.noPlanText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if context.workFromApps {
                    Text(WatchTodayPage.workFromAppsText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            }
            if !groups.isEmpty {
                Section {
                    ForEach(groups) { group in
                        WatchOpenGroupRow(group: group) {
                            onOpen(group.key)
                        }
                    }
                } header: {
                    Text("Offen")
                }
            }
            if !counters.isEmpty {
                Section {
                    ForEach(counters) { measure in
                        WatchMeasureRow(measure: measure, context: context)
                    }
                } header: {
                    Text("Zähler")
                }
            }
        }
        .toolbar {
            WatchHeroToolbar(showsPowerHours: !context.workFromApps, isActive: isActive,
                             onNext: onNext, onPowerHours: onPowerHours)
        }
        .navigationTitle(context.today.shortLabel)
    }
}

/// v18: the hero's bottom bar – "Power-Hours" on the left (hidden while they come from the apps), "Als Nächstes" on
/// the right with Double Tap.
private struct WatchHeroToolbar: ToolbarContent {
    let showsPowerHours: Bool
    let isActive: Bool
    let onNext: () -> Void
    let onPowerHours: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .bottomBar) {
            if showsPowerHours {
                Button("Power-Hours", systemImage: "bolt", action: onPowerHours)
                    .accessibilityHint("Power-Hours erfassen")
            }
            Spacer()
            Button("Als Nächstes", systemImage: "list.bullet", action: onNext)
                .watchPrimaryAction(isActive)
                .accessibilityHint("Zeigt alle offenen Punkte von heute")
        }
    }
}

/// One category with something open: its mini ring, the key in the goal's ink, the short title, the count (v12 U1).
private struct WatchOpenGroupRow: View {
    let group: WatchOpenGroup
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                WatchMiniRing(progress: group.fill, tint: GoalPalette.ink(goal: group.key))
                Text(group.key)
                    .font(.system(.footnote, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(GoalPalette.ink(goal: group.key))
                Text(group.name)
                    .font(.footnote)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Text("\(group.count)")
                    .font(.system(.footnote, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: WatchTokens.rowHeight)
        }
        .accessibilityLabel("\(group.title), \(group.count) offen")
        .accessibilityHint("Öffnet die Seite der Kategorie")
    }
}

/// v18 hero: the ring with the day's fill, below it "Heute · 3 offen" and "Woche 7,25 · 2 PH" (R5: "offen" = empty
/// required items).
private struct WatchDayStatus: View {
    let context: WeekContext

    /// The ring's size – about half the width of a 41-mm face, so the status lines fit above the bottom bar.
    static let ringSize: CGFloat = 84

    var body: some View {
        let day = context.today
        let overall = context.score.days[day]
        let closed = context.isClosed(day)
        let hasPlan: Bool = context.hasPlan
        let gaugeValue: Double = WatchDayStatus.gaugeValue(overall, closed: closed, hasPlan: hasPlan)
        let label: String = WatchDayStatus.ringLabel(overall, closed: closed, hasPlan: hasPlan)
        let caption: String? = WatchDayStatus.ringCaption(overall, closed: closed, hasPlan: hasPlan)
        let tint: Color = WatchDayStatus.isComplete(overall, closed: closed, hasPlan: hasPlan) ? Color.green : Brand.accent
        let status: String = WatchDayStatus.status(context, closed: closed)
        let week: String = WatchDayStatus.weekText(context)
        VStack(spacing: 4) {
            WatchRing(progress: gaugeValue, label: label, tint: tint, caption: caption)
                .frame(width: WatchDayStatus.ringSize, height: WatchDayStatus.ringSize)
            Text("Heute · \(status)")
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
            Text(week)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// "Woche 7,25 · 2 PH" – the week's score so far and today's power-hours.
    static func weekText(_ context: WeekContext) -> String {
        "Woche \(Format.score(context.score.overall, outOf: false)) · \(workText(context))"
    }

    /// Today's power-hours; without any (v11 P8.18): "Krank"/"Urlaub" on an excused day, "Arbeitsfrei" on a
    /// work-free day, else "Noch keine PH".
    static func workText(_ context: WeekContext) -> String {
        let day = context.today
        let work = context.workTotals(on: day)
        guard work.isEmpty else { return work.shortText }
        if context.isExcused(day) { return context.excusedName(day) }
        if DayTypes.isWorkFree(context.dayType(day)) { return "Arbeitsfrei" }
        return "Noch keine PH"
    }

    /// v8: an empty ring on a sick or holiday day.
    static func gaugeValue(_ overall: DayOverall?, closed: Bool, hasPlan: Bool) -> Double {
        if overall?.isExcused == true { return 0 }
        if closed { return (overall?.score ?? 0) / 10 }
        return hasPlan ? (overall?.coverage ?? 0) : 0
    }

    static func ringLabel(_ overall: DayOverall?, closed: Bool, hasPlan: Bool) -> String {
        if overall?.isExcused == true { return "–" }
        if closed { return Format.score(overall?.score, outOf: false) }
        guard hasPlan else { return "–" }
        return "\(Int(((overall?.coverage ?? 0) * 100).rounded()))"
    }

    /// v18: the unit under the number – "Tag" for the closed day's score, "%" for the fill; nothing for "–".
    static func ringCaption(_ overall: DayOverall?, closed: Bool, hasPlan: Bool) -> String? {
        if overall?.isExcused == true { return nil }
        if closed { return "Tag" }
        return hasPlan ? "%" : nil
    }

    static func isComplete(_ overall: DayOverall?, closed: Bool, hasPlan: Bool) -> Bool {
        guard !closed, hasPlan, let overall, !overall.isExcused else { return false }
        return overall.coverage >= 1
    }

    static func status(_ context: WeekContext, closed: Bool) -> String {
        // v8: a sick or holiday day is never open.
        if context.isExcused(context.today) { return "\(context.excusedName(context.today)) – zählt nicht" }
        if closed { return "Abgeschlossen" }
        guard context.hasPlan else { return "Kein Plan" }
        guard (context.score.days[context.today]?.due ?? 0) > 0 else { return "Nichts fällig" }
        let open = context.openCount(on: context.today)
        return open == 0 ? "Alles erfasst" : "\(open) offen"
    }
}

/// One category (R34): its items, its values, then "Nebensachen" on their own.
private struct WatchCategoryPage: View {
    let context: WeekContext
    let category: TrackCategory

    var body: some View {
        let entry = context.score.category(category.key, on: context.today)
        let items = WatchPages.items(in: category, context: context)
        let mainItems = items.filter { !$0.isSecondary }
        let secondaryItems = items.filter { $0.isSecondary }
        let measures = WatchPages.measures(in: category, context: context)
        let mainMeasures = measures.filter { !$0.isSecondary }
        let secondaryMeasures = measures.filter { $0.isSecondary }
        let progress: String = WatchCategoryPage.progressText(entry)
        List {
            Section {
                ForEach(mainItems) { item in
                    WatchItemRow(item: item, context: context)
                }
            } header: {
                HStack {
                    Text(category.title)
                    Spacer()
                    if !progress.isEmpty {
                        Text(progress)
                            .monospacedDigit()
                    }
                }
            }
            if !mainMeasures.isEmpty {
                Section {
                    ForEach(mainMeasures) { measure in
                        WatchMeasureRow(measure: measure, context: context)
                    }
                } header: {
                    Text("Werte")
                }
            }
            if !secondaryItems.isEmpty || !secondaryMeasures.isEmpty {
                Section {
                    ForEach(secondaryItems) { item in
                        WatchItemRow(item: item, context: context)
                    }
                    ForEach(secondaryMeasures) { measure in
                        WatchMeasureRow(measure: measure, context: context)
                    }
                } header: {
                    Text("Nebensachen")
                }
            }
        }
        .navigationTitle(category.key)
    }

    /// "✓" when everything due is filled in, else "3/5"; empty when nothing is due.
    static func progressText(_ entry: CategoryDay) -> String {
        guard entry.due > 0 else { return "" }
        return entry.isComplete ? "✓" : "\(entry.due - entry.blank)/\(entry.due)"
    }
}

/// ✓ in one tap on the leading button (v18: a 44-pt target); a swipe gives ½ / ✗ (trailing) or ✓ (leading); the row
/// opens all marks. v18: every mark shows "✓ Atemübung – Widerrufen" at the bottom for four seconds.
struct WatchItemRow: View {
    let item: PlanItem
    let context: WeekContext
    /// v18 "Als Nächstes": the category key in the goal's ink above the title.
    var showsKey: Bool = false
    /// v18: Double Tap ticks this row (the first open one on "Als Nächstes").
    var isPrimary: Bool = false
    @Environment(\.modelContext) private var modelContext
    @Environment(WatchFeedback.self) private var feedback

    var body: some View {
        let day = context.today
        let mark = context.mark(item, on: day)
        let isProgress = item.schedule == .progress
        // v11 P8.5: "⇄ George · Push" – the ✓ comes from a connected app (no own mark).
        let derived: String? = context.derivedMarkLabel(item, on: day)
        let options: [Mark] = context.options(item, on: day)
        // A connected app's ✓ isn't cleared but hidden (an own empty mark), like the picker's "Haken der App ausblenden".
        let clearTitle: String = derived != nil ? "Ausblenden" : "Leeren"
        let clearSymbol: String = derived != nil ? "eye.slash" : "circle"
        HStack(spacing: 4) {
            WatchQuickMark(mark: mark, isPrimary: isPrimary,
                           label: WatchItemRow.quickLabel(mark, title: item.title, progress: isProgress, derived: derived != nil),
                           hint: WatchItemRow.quickHint(mark, derived: derived != nil)) {
                toggleDone(current: mark, day: day)
            }
            NavigationLink {
                WatchMarkPicker(item: item, context: context)
            } label: {
                WatchItemLabel(item: item, context: context, mark: mark, derived: derived, showsKey: showsKey)
            }
            .accessibilityValue(WatchItemRow.markText(mark, progress: isProgress))
        }
        .frame(minHeight: WatchTokens.rowHeight)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if mark == .done {
                Button(clearTitle, systemImage: clearSymbol) {
                    apply(nil, day: day)
                }
                .tint(Color.gray)
            } else if options.contains(.done) {
                Button(Mark.done.label(progress: isProgress), systemImage: "checkmark") {
                    apply(.done, day: day)
                }
                .tint(Color.green)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            ForEach(WatchItemRow.trailingMarks(options, current: mark), id: \.self) { option in
                Button(option.label(progress: isProgress), systemImage: Optional(option).watchSymbol) {
                    apply(option, day: day)
                }
                .tint(Optional(option).watchColor)
            }
        }
    }

    /// v18: the swipe from the right – "Teilweise" and "Nicht erledigt" where the item offers them; a progress item
    /// (no ½ or ✗) gets "Nicht heute". The current mark is left out.
    static func trailingMarks(_ options: [Mark], current: Mark?) -> [Mark] {
        let wanted: [Mark] = options.contains(.partial) || options.contains(.missed)
            ? [.partial, .missed] : [.notApplicable]
        return wanted.filter { options.contains($0) && $0 != current }
    }

    /// v11 P8.9: "2/3×" – done (✓ or ½) of the weekly quota; nil without a quota.
    static func quotaText(_ quota: (done: Int, target: Int)?) -> String? {
        guard let quota else { return nil }
        return "\(quota.done)/\(quota.target)×"
    }

    /// v11 P8.9: green once the quota is reached, else secondary.
    static func quotaColor(_ quota: (done: Int, target: Int)?) -> Color {
        guard let quota, quota.done >= quota.target else { return Color.secondary }
        return Color.green
    }

    /// ✓ on, or off again – each with its own tap on the wrist (R82).
    private func toggleDone(current: Mark?, day: DayKey) {
        if current == .done {
            apply(nil, day: day)
        } else {
            apply(.done, day: day)
        }
    }

    /// v18: sets the mark, taps the wrist and offers "Widerrufen" – the undo puts the own mark back exactly as it was
    /// (one that didn't exist goes again, so a connected app's ✓ shows again).
    private func apply(_ mark: Mark?, day: DayKey) {
        let store = TrackerStore(context: modelContext)
        let before: [MarkSnapshot] = store.setMarks(mark, items: [item], day: day)
        if mark == .done {
            WatchHaptic.success.play()
        } else {
            WatchHaptic.click.play()
        }
        feedback.show(WatchItemRow.feedbackText(mark, title: item.title), undo: {
            store.restoreMarks(before)
            WatchHaptic.click.play()
        })
    }

    /// "✓ Atemübung", "½ Atemübung" … ; "Geleert: Atemübung" when the mark goes.
    static func feedbackText(_ mark: Mark?, title: String) -> String {
        guard let mark else { return "Geleert: \(title)" }
        return "\(mark.symbol) \(title)"
    }

    /// VoiceOver in words (R43), v18 with the item's title first: "Atemübung: als erledigt markieren" ·
    /// "Atemübung: Erledigt"; v11 P8.5: a ✓ from a connected app "Atemübung: Erledigt aus verbundener App".
    static func quickLabel(_ mark: Mark?, title: String, progress: Bool, derived: Bool = false) -> String {
        let word = Mark.done.label(progress: progress)
        if mark == .done && derived { return "\(title): \(word) aus verbundener App" }
        if mark == .done { return "\(title): \(word)" }
        return "\(title): als \(word.lowercased()) markieren"
    }

    /// v18: what the ✓ does once it is set – without naming a gesture; empty while it only sets ✓.
    static func quickHint(_ mark: Mark?, derived: Bool) -> String {
        guard mark == .done else { return "" }
        return derived ? "Blendet den Haken der App aus" : "Leert die Bewertung"
    }

    static func markText(_ mark: Mark?, progress: Bool) -> String {
        guard let mark else { return "Nicht erfasst" }
        return mark.label(progress: progress)
    }
}

/// v18: the ✓ of a row – the symbol in a 44 × 44 pt target, a bounce when it turns ✓; Double Tap while `isPrimary`.
private struct WatchQuickMark: View {
    let mark: Mark?
    let isPrimary: Bool
    let label: String
    let hint: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: mark.watchSymbol)
                .font(.title2)
                .foregroundStyle(mark.watchColor)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: mark == .done)
                .frame(width: WatchTokens.rowHeight, height: WatchTokens.rowHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .watchPrimaryAction(isPrimary)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
    }
}

/// The row's text: the key (on "Als Nächstes"), the title – dimmed once answered (v11 P8.6) –, the connected app's
/// line (P8.5) and the weekly quota (P8.9).
private struct WatchItemLabel: View {
    let item: PlanItem
    let context: WeekContext
    let mark: Mark?
    let derived: String?
    let showsKey: Bool

    var body: some View {
        // v11 P8.6: answered rows dimmed, in plan order (like the iPhone, R36).
        let titleStyle: HierarchicalShapeStyle = mark == nil ? .primary : .secondary
        // v11 P8.9: "2/3×" for an n×-per-week item, green from the target on.
        let progressOfQuota: (done: Int, target: Int)? = context.quotaProgress(item)
        let quota: String? = WatchItemRow.quotaText(progressOfQuota)
        let quotaColor: Color = WatchItemRow.quotaColor(progressOfQuota)
        VStack(alignment: .leading, spacing: 1) {
            if showsKey {
                Text(item.categoryKey)
                    .font(.system(.caption2, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(GoalPalette.ink(goal: item.categoryKey))
            }
            Text(item.title)
                .font(.footnote)
                .lineLimit(3)
                .foregroundStyle(titleStyle)
            if let derived {
                Text(derived)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let quota {
                Text(quota)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(quotaColor)
            }
        }
    }
}

/// All marks of one item (R43, R82): words on the buttons, the current mark highlighted, a success tap
/// when one is set and a click when it is cleared.
private struct WatchMarkPicker: View {
    let item: PlanItem
    let context: WeekContext
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(WatchFeedback.self) private var feedback

    var body: some View {
        let day = context.today
        let current = context.mark(item, on: day)
        let options = context.options(item, on: day)
        let isProgress = item.schedule == .progress
        // v11 P8.5: the ✓ of a connected app – the same line as the row, and "ausblenden" instead of "Leeren".
        let derived: String? = context.derivedMarkLabel(item, on: day)
        let clearTitle: String = context.isDerivedMark(item, on: day) ? "Haken der App ausblenden" : "Leeren"
        ScrollView {
            VStack(spacing: 8) {
                Text(item.title)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                if let derived {
                    Text(derived)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(options, id: \.self) { option in
                        WatchMarkButton(option: option, isProgress: isProgress, isSelected: option == current) {
                            set(option, day: day)
                        }
                    }
                }
                if current != nil {
                    Button(clearTitle, role: .destructive) {
                        set(nil, day: day)
                    }
                }
            }
        }
    }

    /// v18: with "Widerrufen" on the banner, like the row's ✓ and swipes.
    private func set(_ mark: Mark?, day: DayKey) {
        let store = TrackerStore(context: modelContext)
        let before: [MarkSnapshot] = store.setMarks(mark, items: [item], day: day)
        if mark == nil {
            WatchHaptic.click.play()
        } else {
            WatchHaptic.success.play()
        }
        feedback.show(WatchItemRow.feedbackText(mark, title: item.title), undo: {
            store.restoreMarks(before)
            WatchHaptic.click.play()
        })
        dismiss()
    }
}

/// One mark as symbol and word; the chosen one filled (`.borderedProminent`), the others outlined.
private struct WatchMarkButton: View {
    let option: Mark
    let isProgress: Bool
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        if isSelected {
            label.buttonStyle(.borderedProminent)
        } else {
            label.buttonStyle(.bordered)
        }
    }

    private var label: some View {
        let word = option.label(progress: isProgress)
        return Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: Optional(option).watchSymbol)
                    .font(.body.weight(.bold))
                Text(word)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .tint(Optional(option).watchColor)
        .accessibilityLabel(word)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension Optional where Wrapped == Mark {
    var watchSymbol: String {
        switch self {
        case .done?: "checkmark.circle.fill"
        case .partial?: "circle.lefthalf.filled"
        case .missed?: "xmark.circle.fill"
        case .notApplicable?: "minus.circle"
        case nil: "circle"
        }
    }

    var watchColor: Color {
        switch self {
        case .done?: .green
        case .partial?: .orange
        case .missed?: .red
        case .notApplicable?: .gray
        case nil: .secondary
        }
    }
}
