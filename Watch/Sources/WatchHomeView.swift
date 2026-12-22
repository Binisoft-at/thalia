import SwiftUI
import SwiftData
import Combine
import WidgetKit
import BinisoftKit
import ThaliaCore

/// Today on the wrist (U16, R34): page 1 is the hero – the day's ring, what is open per category (a tap opens its
/// page) and the counters with − / +; v18: page 2 "Als Nächstes" lists every open item of today, page 3 "Woche" the
/// week at a glance; then one page per category with required items or values – ✓ with one tap, ½ / ✗ with a swipe,
/// everything else with two, values with − / + or the crown. The hero's "+" opens the capture list; from 18:00 it
/// offers "Tag abschließen".
struct WatchHomeView: View {
    static let firstPage = "today"
    /// v18: the "Als Nächstes" page right after the hero.
    static let nextPage = "next"
    /// v18: the "Woche" page after "Als Nächstes".
    static let weekPage = "week"
    /// v18: from this hour the hero offers "Tag abschließen".
    static let eveningHour = 18

    @State private var today = DayKey.today()
    @State private var page = WatchHomeView.firstPage
    @State private var path = NavigationPath()
    /// v18: one banner for marks and power-hours, with "Widerrufen" (WatchFeedback.swift).
    @State private var feedback = WatchFeedback()
    /// v18 CI: the `-DemoScreen` page was chosen once.
    @State private var appliedLaunchScreen = false
    /// v18: it is 18:00 or later – the hero offers "Tag abschließen" (checked on return and on a new day).
    @State private var isEvening = WatchHomeView.isEveningHour(Date())
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    /// v18 CI: `-Demo -DemoScreen <name>` – "next", "week", "category", "capture", "power-hours", "power-hours-amount",
    /// "value-editor", "close-day", "today-aod"; nil outside the demo.
    static let demoScreen: String? = LaunchOptions.current.isDemo ? LaunchOptions.current.screen : nil
    /// v18 CI "today-aod": the hero as it shows in Always-On.
    static var forcesDimmed: Bool { demoScreen == "today-aod" }
    /// v18 CI "close-day": the hero with "Tag abschließen" at any hour.
    static var forcesCloseDay: Bool { demoScreen == "close-day" }

    /// v18 (WP22) CI "complications": every complication family at its face size instead of the pages.
    static let complicationsScreen = "complications"
    static var showsComplicationGallery: Bool { demoScreen == complicationsScreen }

    /// 18:00 or later.
    static func isEveningHour(_ date: Date) -> Bool {
        Calendar.current.component(.hour, from: date) >= eveningHour
    }

    var body: some View {
        if WatchHomeView.showsComplicationGallery {
            WatchComplicationGallery(summary: TodaySummary.placeholder)
        } else {
            homePages
        }
    }

    /// The vertical pages: the hero, „Als Nächstes“, „Woche“ and one page per category.
    @ViewBuilder
    private var homePages: some View {
        let dimmed: Bool = isLuminanceReduced || WatchHomeView.forcesDimmed
        // v11 P2.14: no goal year (results, segments, entries, category week scores) – like the widget snapshot.
        WeekReader(week: today.week, today: today, goalYear: false) { context in
            let pages = WatchPages.categories(context)
            // v18: Double Tap belongs to the hero's "Als Nächstes" only while the hero itself shows (no screen pushed).
            let heroActive: Bool = page == WatchHomeView.firstPage && path.isEmpty
            let offersClose: Bool = isEvening || WatchHomeView.forcesCloseDay
            TabView(selection: $page) {
                NavigationStack(path: $path) {
                    WatchTodayPage(context: context, pages: pages, isActive: heroActive, offersClose: offersClose,
                                   onOpen: { key in page = key },
                                   onNext: { page = WatchHomeView.nextPage },
                                   onPowerHours: { path.append(WatchRoute.powerHours) },
                                   onCapture: { path.append(WatchRoute.capture) })
                    .navigationDestination(for: WatchRoute.self) { route in
                        WatchRouteView(route: route, context: context,
                                       onPush: { next in path.append(next) },
                                       onSaved: { block, powerHours, area in
                                           powerHoursSaved(block, powerHours: powerHours, area: area)
                                       })
                    }
                }
                .containerBackground(WatchHomeView.heroBackground(dimmed: dimmed), for: .tabView)
                .tag(WatchHomeView.firstPage)
                NavigationStack {
                    WatchNextPage(context: context, isActive: page == WatchHomeView.nextPage)
                }
                .tag(WatchHomeView.nextPage)
                NavigationStack {
                    WatchWeekPage(context: context)
                }
                .tag(WatchHomeView.weekPage)
                ForEach(pages) { category in
                    NavigationStack { WatchCategoryPage(context: context, category: category) }
                        .tag(category.key)
                }
            }
            .tabViewStyle(.verticalPage)
            .onAppear { applyLaunchScreen(context, pages: pages) }
            .onChange(of: pages.count) { _, _ in
                applyLaunchScreen(context, pages: pages)
            }
            .onChange(of: context.categories.count) { _, _ in
                applyLaunchScreen(context, pages: pages)
            }
            .onChange(of: context.measures.count) { _, _ in
                applyLaunchScreen(context, pages: pages)
            }
            // v18 (WP22): a tap on a complication (thalia://watch/…) opens its page.
            .onOpenURL { url in
                openComplicationLink(url, context: context)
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

    /// R1: follows the system's day – on return and at midnight while the app stays open. v18: also whether it is evening.
    private func refreshToday() {
        let now = DayKey.today()
        if now != today { today = now }
        let evening: Bool = WatchHomeView.isEveningHour(Date())
        if evening != isEvening { isEvening = evening }
    }

    /// v18 CI: "next" opens "Als Nächstes", "week" the week, "category" the first category page; "capture", "power-hours",
    /// "power-hours-amount" (the first area) and "value-editor" (the first value) push their screen on the hero – once,
    /// as soon as the data is there. "close-day" and "today-aod" stay on the hero.
    private func applyLaunchScreen(_ context: WeekContext, pages: [TrackCategory]) {
        guard !appliedLaunchScreen, let screen = WatchHomeView.demoScreen else { return }
        switch screen {
        case "next":
            page = WatchHomeView.nextPage
            appliedLaunchScreen = true
        case "week":
            page = WatchHomeView.weekPage
            appliedLaunchScreen = true
        case "category":
            guard let first = pages.first else { return }
            page = first.key
            appliedLaunchScreen = true
        case "capture":
            path.append(WatchRoute.capture)
            appliedLaunchScreen = true
        case "power-hours":
            path.append(WatchRoute.powerHours)
            appliedLaunchScreen = true
        case "power-hours-amount":
            guard let area = WatchPowerHourPicker.areas(context).first else { return }
            path.append(WatchRoute.powerHours)
            path.append(WatchRoute.powerHourAmount(categoryKey: area.key))
            appliedLaunchScreen = true
        case "value-editor":
            guard let measure = WatchMeasureList.firstEditable(context) else { return }
            path.append(WatchRoute.valueEditor(code: measure.code))
            appliedLaunchScreen = true
        default:
            appliedLaunchScreen = true
        }
    }

    /// v18 (WP22): a tap on a complication – thalia://watch/today opens the hero, …/next „Als Nächstes“, …/week the week
    /// and …/power-hours the power-hours picker on the hero (the week page while they come from the apps, as the hero
    /// then offers no own entry). Other links change nothing.
    private func openComplicationLink(_ url: URL, context: WeekContext) {
        guard let link = ComplicationLink(url: url) else { return }
        switch link {
        case .today:
            path = NavigationPath()
            page = WatchHomeView.firstPage
        case .next:
            path = NavigationPath()
            page = WatchHomeView.nextPage
        case .week:
            path = NavigationPath()
            page = WatchHomeView.weekPage
        case .powerHours:
            if context.workFromApps {
                path = NavigationPath()
                page = WatchHomeView.weekPage
            } else {
                var route = NavigationPath()
                route.append(WatchRoute.powerHours)
                path = route
                page = WatchHomeView.firstPage
            }
        }
    }

    /// R48: back to page 1 with "+1 PH · Website – Widerrufen" for four seconds and a success tap (v11 P8.7).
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

/// Page 1 (R34), v18 the hero: the day's ring with "Heute · 3 offen" and the week, "Tag abschließen" from 18:00, what
/// is open per category (a tap opens its page) and the counters with − / +. The bottom bar: "Power-Hours" (not while
/// they come from the apps) and "Als Nächstes" – Double Tap opens it; "+" at the top opens the capture list.
private struct WatchTodayPage: View {
    let context: WeekContext
    let pages: [TrackCategory]
    /// The hero shows (WatchHomeView's selection): only then "Als Nächstes" takes Double Tap – one per screen.
    var isActive: Bool = true
    /// v18: 18:00 or later (or CI "close-day") – "Tag abschließen" while the day is open.
    var offersClose: Bool = false
    let onOpen: (String) -> Void
    /// v18: "Als Nächstes" – the page after the hero.
    let onNext: () -> Void
    /// v18: "Power-Hours" – pushes the area picker.
    let onPowerHours: () -> Void
    /// v18: "+" – pushes the capture list.
    let onCapture: () -> Void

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
        // CI only: "diag-bare" shows the ring alone, "diag-notoolbar" no bar, "diag-top" the 1.17.0 bar.
        let diag: String = WatchHomeView.demoScreen ?? ""
        let bare: Bool = diag == "diag-bare"
        let groups = bare ? [] : WatchPages.openGroups(context, pages: pages)
        let counters = bare ? [] : WatchPages.counters(context)
        let showsClose: Bool = offersClose && context.hasPlan && !context.isClosed(context.today)
        List {
            Section {
                WatchDayStatus(context: context)
                    .listRowBackground(Color.clear)
                if showsClose {
                    WatchCloseDayButton(context: context)
                }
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
            // v18: the hint sits at the end of the list – right under the ring the floating "Als Nächstes" button
            // covered it; here the list's bottom inset scrolls it clear of the bar.
            if context.workFromApps && !bare {
                Section {
                    Text(WatchTodayPage.workFromAppsText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .toolbar {
            if diag == "diag-top" {
                WatchHeroToolbarTopPlus(isActive: isActive, onNext: onNext, onCapture: onCapture)
            } else if diag != "diag-notoolbar" {
                WatchHeroToolbar(showsPowerHours: !context.workFromApps, isActive: isActive,
                                 onNext: onNext, onPowerHours: onPowerHours, onCapture: onCapture)
            }
        }
        .navigationTitle(context.today.shortLabel)
    }
}

/// v18: the hero's bottom bar – "Power-Hours" on the left (hidden while they come from the apps), "+" (Erfassen) and
/// "Als Nächstes" on the right with Double Tap. The "+" sat at the top right until build 1.17.0 – there the watch app
/// quit as soon as the hero showed, so everything is in the bottom bar now.
private struct WatchHeroToolbar: ToolbarContent {
    let showsPowerHours: Bool
    let isActive: Bool
    let onNext: () -> Void
    let onPowerHours: () -> Void
    let onCapture: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .bottomBar) {
            if showsPowerHours {
                Button("Power-Hours", systemImage: "bolt", action: onPowerHours)
                    .accessibilityHint("Power-Hours erfassen")
            }
            Button("Erfassen", systemImage: "plus", action: onCapture)
                .accessibilityHint("Power-Hours wiederholen oder einen Wert eintragen")
            if !showsPowerHours {
                Spacer()
            }
            Button("Als Nächstes", systemImage: "list.bullet", action: onNext)
                .watchPrimaryAction(isActive)
                .accessibilityHint("Zeigt alle offenen Punkte von heute")
        }
    }
}

/// CI only (`-DemoScreen diag-top`): the hero's bar as it was in 1.17.0 – "+" at the top right – to see in the
/// screenshots whether that placement is what made the watch app quit.
private struct WatchHeroToolbarTopPlus: ToolbarContent {
    let isActive: Bool
    let onNext: () -> Void
    let onCapture: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Erfassen", systemImage: "plus", action: onCapture)
        }
        ToolbarItemGroup(placement: .bottomBar) {
            Spacer()
            Button("Als Nächstes", systemImage: "list.bullet", action: onNext)
                .watchPrimaryAction(isActive)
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

/// v18: "Tag abschließen" (or "Tag abschließen · 3 bleiben offen", the words of the iPhone's button) on the hero from
/// 18:00. One confirmation, then the day is closed – the evening questions and notes stay on the iPhone – with a
/// success tap and "Tag abgeschlossen – Widerrufen" (opens the day again). The ring switches to the day's score.
private struct WatchCloseDayButton: View {
    let context: WeekContext
    @Environment(\.modelContext) private var modelContext
    @Environment(WatchFeedback.self) private var feedback
    @State private var asks = false

    /// "Tag abschließen" · "Tag abschließen · 1 bleibt offen" · "Tag abschließen · 3 bleiben offen".
    static func title(open: Int) -> String {
        if open == 0 { return "Tag abschließen" }
        return open == 1 ? "Tag abschließen · 1 bleibt offen" : "Tag abschließen · \(open) bleiben offen"
    }

    /// Under the dialog's title: what stays open doesn't count; the evening questions stay on the iPhone.
    static func message(open: Int) -> String {
        let questions = "Abendfragen und Notizen am iPhone."
        if open == 0 { return questions }
        let rest: String = open == 1 ? "1 offener Punkt zählt nicht mit." : "\(open) offene Punkte zählen nicht mit."
        return "\(rest) \(questions)"
    }

    var body: some View {
        let open: Int = context.openCount(on: context.today)
        let title: String = WatchCloseDayButton.title(open: open)
        Button {
            asks = true
        } label: {
            Label(title, systemImage: "moon.stars")
                .font(.footnote.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: WatchTokens.rowHeight, alignment: .leading)
        }
        .tint(Brand.accent)
        .accessibilityHint("Fragt vorher nach")
        .confirmationDialog("Tag abschließen?", isPresented: $asks, titleVisibility: .visible) {
            Button("Abschließen") {
                close()
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(WatchCloseDayButton.message(open: open))
        }
    }

    /// `TrackerStore.closeDay`; "Widerrufen" opens it again (`reopenDay`). The complication follows with the save.
    private func close() {
        let day: DayKey = context.today
        let store = TrackerStore(context: modelContext)
        store.closeDay(day)
        WatchHaptic.success.play()
        feedback.show("Tag abgeschlossen", undo: {
            store.reopenDay(day)
            WatchHaptic.click.play()
        })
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
/// when one is set and a click when it is cleared. Kv11: below them "Notiz" – the item's note of the day.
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
        // Kv11: the day's note under the title, and the way to write or change it below the marks.
        let note: String = context.markNote(item, on: day).trimmingCharacters(in: .whitespacesAndNewlines)
        let noteTitle: String = note.isEmpty ? "Notiz" : "Notiz bearbeiten"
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
                if !note.isEmpty {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.center)
                        .accessibilityLabel("Notiz: \(note)")
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(options, id: \.self) { option in
                        WatchMarkButton(option: option, isProgress: isProgress, isSelected: option == current) {
                            set(option, day: day)
                        }
                    }
                }
                NavigationLink {
                    WatchItemNoteEditor(item: item, context: context)
                } label: {
                    Label(noteTitle, systemImage: "note.text")
                        .frame(maxWidth: .infinity, minHeight: WatchTokens.rowHeight)
                }
                .accessibilityHint("Diktieren oder kritzeln – steht beim Punkt")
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

/// Kv11: the item's note of the day on the wrist – dictation, Scribble or the keyboard; prefilled with the stored note,
/// an emptied text removes it. Like the iPhone's quick note the mark stays as it is (a ✓ from a connected app is kept).
private struct WatchItemNoteEditor: View {
    let item: PlanItem
    let context: WeekContext
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(WatchFeedback.self) private var feedback
    @State private var text = ""
    @State private var loaded = false

    private var stored: String { context.markNote(item, on: context.today).trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let changed: Bool = loaded && trimmed != stored
        List {
            Section {
                TextField("Was war heute dabei?", text: $text)
            } header: {
                Text(item.title)
            } footer: {
                Text("Steht beim Punkt, auch am iPhone.")
            }
        }
        .navigationTitle("Notiz")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Sichern", systemImage: "checkmark") {
                    save()
                }
                .disabled(!changed)
            }
        }
        .onAppear {
            guard !loaded else { return }
            text = stored
            loaded = true
        }
    }

    /// `setMarkNote` with the derived ✓, like the iPhone's ItemQuickNoteForm.
    private func save() {
        let day: DayKey = context.today
        let derived: Mark? = context.isDerivedMark(item, on: day) ? context.mark(item, on: day) : nil
        let note: String = trimmed
        TrackerStore(context: modelContext).setMarkNote(note, item: item, day: day, derived: derived)
        WatchHaptic.success.play()
        feedback.show(note.isEmpty ? "Notiz entfernt" : "Notiz gesichert", undo: nil)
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

// MARK: v18 (WP22) CI gallery

/// v18 (WP22) CI "complications": every complication at its face size on the sample snapshot – circular 50×50, corner
/// 60×60 (its curved text below: only a watch face draws it), rectangular 170×60 and inline as one line. Demo only.
private struct WatchComplicationGallery: View {
    let summary: TodaySummary

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    WatchGalleryHeader(title: "Rund")
                    WatchGalleryCircularRow(summary: summary)
                    WatchGalleryHeader(title: "Ecke")
                    WatchGalleryCornerRow(summary: summary)
                    WatchGalleryHeader(title: "Rechteck")
                    WatchGalleryRectangulars(summary: summary)
                    WatchGalleryHeader(title: "Zeile")
                    WatchGalleryInlines(summary: summary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Komplikationen")
        }
    }
}

private struct WatchGalleryHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

/// „Heute“, „Power-Hours“ and „Woche“ as circular complications.
private struct WatchGalleryCircularRow: View {
    let summary: TodaySummary

    var body: some View {
        HStack(spacing: 8) {
            ComplicationView(summary: summary, family: .accessoryCircular)
                .complicationTile(width: 50, height: 50, corner: 25, padding: 0)
            PowerHoursComplicationView(summary: summary, family: .accessoryCircular)
                .complicationTile(width: 50, height: 50, corner: 25, padding: 0)
            WeekComplicationView(summary: summary, family: .accessoryCircular)
                .complicationTile(width: 50, height: 50, corner: 25, padding: 0)
        }
    }
}

/// „Heute“ and „Power-Hours“ in a corner, with the curved text the face draws along the edge.
private struct WatchGalleryCornerRow: View {
    let summary: TodaySummary

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 2) {
                ComplicationView(summary: summary, family: .accessoryCorner)
                    .complicationTile(width: 60, height: 60, corner: 12, padding: 6)
                WatchGalleryCaption(text: ComplicationText.corner(summary))
            }
            VStack(spacing: 2) {
                PowerHoursComplicationView(summary: summary, family: .accessoryCorner)
                    .complicationTile(width: 60, height: 60, corner: 12, padding: 6)
                WatchGalleryCaption(text: ComplicationText.powerHoursShort(summary))
            }
        }
    }
}

private struct WatchGalleryCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .frame(width: 70)
    }
}

/// „Heute“, „Als Nächstes“, „Power-Hours“ and „Woche“ as rectangular complications, on the Smart Stack's background.
private struct WatchGalleryRectangulars: View {
    let summary: TodaySummary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ComplicationView(summary: summary, family: .accessoryRectangular)
                .complicationTile(width: 170, height: 60, corner: 10, padding: 6)
            NextComplicationView(summary: summary, family: .accessoryRectangular)
                .complicationTile(width: 170, height: 60, corner: 10, padding: 6)
            PowerHoursComplicationView(summary: summary, family: .accessoryRectangular)
                .complicationTile(width: 170, height: 60, corner: 10, padding: 6)
            WeekComplicationView(summary: summary, family: .accessoryRectangular)
                .complicationTile(width: 170, height: 60, corner: 10, padding: 6)
        }
    }
}

/// „Heute“, „Power-Hours“ and „Woche“ as one line at the top of a face.
private struct WatchGalleryInlines: View {
    let summary: TodaySummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ComplicationView(summary: summary, family: .accessoryInline)
                .font(.footnote)
                .lineLimit(1)
            PowerHoursComplicationView(summary: summary, family: .accessoryInline)
                .font(.footnote)
                .lineLimit(1)
            WeekComplicationView(summary: summary, family: .accessoryInline)
                .font(.footnote)
                .lineLimit(1)
        }
    }
}

private extension View {
    /// The gallery's frame: the face's size with a faint surface and edge, so the complication's bounds show.
    func complicationTile(width: CGFloat, height: CGFloat, corner: CGFloat, padding: CGFloat) -> some View {
        self
            .padding(padding)
            .frame(width: width, height: height)
            .background {
                ComplicationBackground()
            }
            .clipShape(RoundedRectangle(cornerRadius: corner))
            .overlay {
                RoundedRectangle(cornerRadius: corner)
                    .stroke(Color.white.opacity(0.2), lineWidth: 1)
            }
    }
}
