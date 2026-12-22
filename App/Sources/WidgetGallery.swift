#if os(iOS)
import SwiftUI
import UIKit
import WidgetKit
import BinisoftKit
import ThaliaCore

/// v18: Einstellungen → „Widgets und Kontrollzentrum“ – every widget size with the snapshot the widgets read right now
/// (made-up sample values before the app has written one), the controls, how to add them, and the medium widget in its
/// three states. The views are the widget's own (Shared/WidgetViews.swift); taps do nothing here.
struct WidgetGalleryView: View {
    /// A section to show first ("states": „Zustände“, for a screenshot).
    var scrollTarget: String?
    @Environment(AppModel.self) private var app
    /// The snapshot in the App Group (nil until the app has written one), read once when the page appears – a
    /// NavigationLink builds this view long before it is opened.
    @State private var stored: TodaySummary? = nil
    /// v18 (WP21): the details file (the week's days), read with the snapshot.
    @State private var storedDetails: TodayDetails? = nil
    @State private var didRead = false

    init(scrollTarget: String? = nil) {
        self.scrollTarget = scrollTarget
    }

    /// What the widgets show now – the same rule the widget uses (`resolved(for:)`).
    private var summary: TodaySummary {
        if let stored { return stored.resolved(for: app.today) }
        return WidgetGallerySample.summary(today: app.today)
    }

    /// v18 (WP21): the week's days – the stored file once the app has written a snapshot, else made-up days.
    /// v18 (WP28): the made-up days come with a counter, so the measure chip shows its „+“.
    private var details: TodayDetails? {
        if stored != nil { return storedDetails }
        return WidgetGallerySample.details(today: app.today)
    }

    private var homeFooter: String {
        if stored == nil { return "Mit Beispielwerten, bis Thalia deine Werte für die Widgets geschrieben hat." }
        return "So sehen deine Widgets gerade aus."
    }

    /// „Zustände“ starts from an open day: today's snapshot when the day is open, else the sample.
    private var openDay: TodaySummary {
        let shown: TodaySummary = summary
        let isOpen: Bool = shown.isNewDay != true && shown.hasPlan != false && !shown.isClosed && !shown.isExcusedDay
        if isOpen { return shown }
        return WidgetGallerySample.summary(today: app.today)
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                homeSection
                categorySection
                lockSection
                controlsSection
                howToSection
                statesSection
            }
            .task { await scrollToTarget(proxy) }
        }
        .navigationTitle("Widgets und Kontrollzentrum")
        .inlineNavigationTitle()
        .onAppear(perform: readSnapshot)
    }

    private func readSnapshot() {
        guard !didRead else { return }
        didRead = true
        stored = WidgetBridge.read()
        storedDetails = WidgetBridge.readDetails()
    }

    private func scrollToTarget(_ proxy: ScrollViewProxy) async {
        guard let scrollTarget else { return }
        // The list lays out its rows first.
        try? await Task.sleep(nanoseconds: 300_000_000)
        proxy.scrollTo(scrollTarget, anchor: .top)
    }

    // MARK: Sections

    private var homeSection: some View {
        let shown: TodaySummary = summary
        let shownDetails: TodayDetails? = details
        return Section {
            GalleryWidgetRow(caption: "Heute · klein", width: 170, height: 170, padding: 16) {
                TodayWidgetContent(summary: shown, family: .systemSmall, details: shownDetails)
            }
            GalleryWidgetRow(caption: "Heute · mittel", width: 364, height: 170, padding: 16) {
                TodayWidgetContent(summary: shown, family: .systemMedium, details: shownDetails)
            }
            GalleryWidgetRow(caption: "Heute · groß", width: 364, height: 382, padding: 16) {
                TodayWidgetContent(summary: shown, family: .systemLarge, details: shownDetails)
            }
            GalleryWidgetRow(caption: "Woche · mittel", width: 364, height: 170, padding: 16) {
                WeekWidgetContent(summary: shown, family: .systemMedium, details: shownDetails)
            }
            GalleryWidgetRow(caption: "Woche · groß", width: 364, height: 382, padding: 16) {
                WeekWidgetContent(summary: shown, family: .systemLarge, details: shownDetails)
            }
        } header: {
            SectionHeader("Home-Bildschirm")
        } footer: {
            Text(homeFooter)
        }
    }

    /// v18 (WP31): the „Bereich“ widget – one category of today as a checklist – with made-up items only: open in the small
    /// and medium size, and a category with everything done.
    private var categorySection: some View {
        let sample: TodayDetails = TodayDetails.categorySample(today: app.today)
        let openCard: TodayDetails.CategoryCard = sample.categoryCard(key: "2.1", today: app.today)
        let doneCard: TodayDetails.CategoryCard = sample.categoryCard(key: "5.1", today: app.today)
        return Section {
            GalleryWidgetRow(caption: "Bereich · klein", width: 170, height: 170, padding: 16) {
                CategoryWidgetContent(card: openCard, family: .systemSmall)
            }
            // For a screenshot of this section (`scrollTarget` "category").
            .id("category")
            GalleryWidgetRow(caption: "Bereich · mittel", width: 364, height: 170, padding: 16) {
                CategoryWidgetContent(card: openCard, family: .systemMedium)
            }
            GalleryWidgetRow(caption: "Bereich · alles erledigt", width: 170, height: 170, padding: 16) {
                CategoryWidgetContent(card: doneCard, family: .systemSmall)
            }
        } header: {
            SectionHeader("Bereich")
        } footer: {
            Text("Eine Kategorie von heute als Liste zum Abhaken, z. B. eine Morgenroutine. Welche, wählst du am Widget: lange drücken → „Widget bearbeiten“ → „Bereich“. Ohne Wahl zeigt es die erste Kategorie mit offenen Punkten.")
        }
    }

    /// Lock Screen widgets have no margin of their own: the preview adds 10 points around 172×76, 76×76 and the line.
    private var lockSection: some View {
        let shown: TodaySummary = summary
        let shownDetails: TodayDetails? = details
        return Section {
            GalleryWidgetRow(caption: "Heute · rechteckig", width: 192, height: 96, padding: 10, isLockScreen: true) {
                TodayWidgetContent(summary: shown, family: .accessoryRectangular)
            }
            GalleryWidgetRow(caption: "Heute · rund", width: 96, height: 96, padding: 10, isLockScreen: true) {
                TodayWidgetContent(summary: shown, family: .accessoryCircular)
            }
            GalleryWidgetRow(caption: "Heute · eine Zeile über der Uhr", width: 300, height: 44, padding: 10, isLockScreen: true) {
                TodayWidgetContent(summary: shown, family: .accessoryInline)
            }
            // v18 (WP21): the Week widget on the Lock Screen.
            GalleryWidgetRow(caption: "Woche · rechteckig", width: 192, height: 96, padding: 10, isLockScreen: true) {
                WeekWidgetContent(summary: shown, family: .accessoryRectangular, details: shownDetails)
            }
            GalleryWidgetRow(caption: "Woche · rund", width: 96, height: 96, padding: 10, isLockScreen: true) {
                WeekWidgetContent(summary: shown, family: .accessoryCircular, details: shownDetails)
            }
        } header: {
            SectionHeader("Sperrbildschirm")
        }
    }

    private var controlsSection: some View {
        Section {
            GalleryControlRow(title: "Thalia erfassen", detail: "Öffnet Thalia im Fenster „Erfassen“.", symbol: "plus.circle.fill")
            GalleryControlRow(title: "Power-Hours erfassen", detail: "Öffnet Thalia direkt beim Erfassen von Power-Hours.", symbol: "bolt.fill")
            GalleryControlRow(title: "Ausgabe erfassen", detail: "Öffnet Thalia bei den Ausgaben.", symbol: "eurosign.circle.fill")
            // v18 (WP21): shows a seal once today is closed.
            GalleryControlRow(title: "Tag abschließen", detail: "Öffnet den Tagesabschluss. Ist der Tag abgeschlossen, zeigt es ein Siegel.",
                              symbol: "moon")
        } header: {
            SectionHeader("Steuerelemente")
        } footer: {
            Text("Kontrollzentrum: „Tag abschließen“ ist neu. Alle passen auch auf den Sperrbildschirm und die Aktionstaste: Einstellungen → Aktionstaste → Steuerelement → Thalia.")
        }
    }

    private var howToSection: some View {
        Section {
            ForEach(WidgetGallerySample.howToLines, id: \.self) { line in
                Text(line)
            }
        } header: {
            SectionHeader("So fügst du ein Widget hinzu")
        }
    }

    /// The medium widget for an open day, a closed day and a new morning. v18 (WP28): and – with made-up values – right
    /// after ✓ in the widget („Rückgängig“) and with one point left and a counter („+“).
    private var statesSection: some View {
        let openShown: TodaySummary = openDay
        let closed: TodaySummary = WidgetGallerySample.closed(openShown)
        let morning: TodaySummary = openShown.newDay(app.today)
        let sample: TodaySummary = WidgetGallerySample.summary(today: app.today)
        let sampleDetails: TodayDetails = WidgetGallerySample.details(today: app.today)
        let ticked: TodaySummary = WidgetGallerySample.ticked(sample)
        let tickAction: WidgetLastAction = WidgetGallerySample.tickAction(sample)
        let lastOne: TodaySummary = WidgetGallerySample.lastOpen(sample)
        return Section {
            GalleryWidgetRow(caption: "Offener Tag", width: 364, height: 170, padding: 16) {
                TodayWidgetContent(summary: openShown, family: .systemMedium)
            }
            // The scroll target sits on the first row: a List scrolls to row ids.
            .id("states")
            GalleryWidgetRow(caption: "Gleich nach ✓ im Widget: 10 Minuten „Rückgängig“", width: 364, height: 170, padding: 16) {
                TodayWidgetContent(summary: ticked, family: .systemMedium, details: sampleDetails, lastAction: tickAction)
            }
            GalleryWidgetRow(caption: "Ein Punkt offen: „+“ zählt beim Zähler einen Schritt dazu", width: 364, height: 170,
                             padding: 16) {
                TodayWidgetContent(summary: lastOne, family: .systemMedium, details: sampleDetails)
            }
            GalleryWidgetRow(caption: "Tag abgeschlossen", width: 364, height: 170, padding: 16) {
                TodayWidgetContent(summary: closed, family: .systemMedium)
            }
            GalleryWidgetRow(caption: "Neuer Morgen, Thalia noch nicht geöffnet", width: 364, height: 170, padding: 16) {
                TodayWidgetContent(summary: morning, family: .systemMedium)
            }
        } header: {
            SectionHeader("Zustände")
        } footer: {
            Text("Nach ✓ oder „+“ im Widget steht dort 10 Minuten lang „Rückgängig“ – ein Tipp nimmt es zurück.")
        }
    }
}

/// One widget in the gallery: the card at the widget's size (scaled down on a narrow screen), the widget's background,
/// no taps (the ✓ buttons and links stay inert), and a caption below.
private struct GalleryWidgetRow<Content: View>: View {
    let caption: String
    /// The card's size in points.
    let width: CGFloat
    let height: CGFloat
    /// Space around the content: the system's 16-point margin on the Home Screen, a frame on the Lock Screen.
    let padding: CGFloat
    let isLockScreen: Bool
    let content: Content

    @Environment(\.colorScheme) private var colorScheme

    init(caption: String, width: CGFloat, height: CGFloat, padding: CGFloat, isLockScreen: Bool = false,
         @ViewBuilder content: () -> Content) {
        self.caption = caption
        self.width = width
        self.height = height
        self.padding = padding
        self.isLockScreen = isLockScreen
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 8) {
            GalleryScaledBox(width: width, height: height) {
                card
            }
            Text(caption)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0))
        .listRowSeparator(.hidden)
    }

    private var card: some View {
        content
            .padding(padding)
            .frame(width: width, height: height)
            .background {
                ZStack {
                    backdrop
                    WidgetBackground()
                }
            }
            .clipShape(.rect(cornerRadius: 22, style: .continuous))
            .shadow(color: Color.black.opacity(0.10), radius: 8, y: 2)
            // The Lock Screen draws light content on the wallpaper.
            .environment(\.colorScheme, isLockScreen ? ColorScheme.dark : colorScheme)
            // Plain like in the widget: a link in the automatic style would tint its text and turn the whole list
            // row into a button.
            .buttonStyle(.plain)
            .allowsHitTesting(false)
            // Hit testing stops only touches – VoiceOver could still run a ✓ intent. The caption names the preview.
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var backdrop: some View {
        if isLockScreen {
            LinearGradient(colors: [Color(red: 0.20, green: 0.24, blue: 0.32), Color(red: 0.07, green: 0.09, blue: 0.13)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            Color(uiColor: .secondarySystemGroupedBackground)
        }
    }
}

/// Lays `content` out at `width`×`height` and scales it down to the row's width when that is narrower.
private struct GalleryScaledBox<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    let content: Content

    init(width: CGFloat, height: CGFloat, @ViewBuilder content: () -> Content) {
        self.width = width
        self.height = height
        self.content = content()
    }

    var body: some View {
        Color.clear
            .aspectRatio(width / height, contentMode: .fit)
            .frame(maxWidth: width)
            .overlay(alignment: .topLeading) {
                GeometryReader { geometry in
                    let scale: CGFloat = min(1, geometry.size.width / width)
                    content
                        .frame(width: width, height: height)
                        .scaleEffect(scale, anchor: .topLeading)
                }
            }
    }
}

/// One control of Control Center, the Lock Screen and the Action button, named as the system lists it.
private struct GalleryControlRow: View {
    let title: String
    let detail: String
    let symbol: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(Color.accentColor)
        }
    }
}

/// Made-up values for the gallery while the App Group has no snapshot yet (and for the CI screenshots).
enum WidgetGallerySample {
    static let howToLines: [String] = [
        "1. Auf dem Home-Bildschirm lange drücken, bis alles wackelt.",
        "2. Oben auf „Bearbeiten“ → „Widget hinzufügen“ tippen.",
        "3. Thalia suchen und eine Größe wählen.",
        "Sperrbildschirm: lange drücken → „Anpassen“ → „Sperrbildschirm“ → unter der Uhr tippen → Thalia.",
        "Kontrollzentrum: von oben rechts nach unten wischen → ＋ → „Steuerelement hinzufügen“ → Thalia.",
    ]

    static func summary(today: DayKey) -> TodaySummary {
        let week: WeekKey = today.week
        let measures: [TodaySummary.MeasureLine] = [
            TodaySummary.MeasureLine(title: "Wasser", value: "1,5 l", target: "≥ 2", met: false),
            TodaySummary.MeasureLine(title: "Kaffee", value: "2 Tassen", target: "≤ 3", met: true),
        ]
        let goalScores: [Double?] = [7.4, 8.0, 6.5, 7.1, 5.8, 7.9, 6.8, 8.2, 6.1, 7.6]
        let goalTitles: [String] = ["Gesundheit", "Ruhe", "Arbeit", "Lernen", "Bewegung",
                                    "Freundschaft", "Ordnung", "Finanzen", "Lesen", "Freizeit"]
        let base = TodaySummary(
            day: today.shortLabel, weekLabel: week.label, dayScore: nil, weekScore: 7.2, fill: 0.58, powerHours: 2.5,
            isClosed: false, nextCategory: "2.1 Morgenroutine", measures: measures, goalScores: goalScores,
            goalTitles: goalTitles, updatedAt: Date()
        )
        let weekKey: String = week.string
        return base.with { summary in
            summary.open = ["2.1 Zehn Minuten Ruhe", "4.2 Schreibtisch aufgeräumt", "5.1 Spaziergang"]
            summary.openKeys = [weekKey + "|2.1-01", weekKey + "|4.2-01", weekKey + "|5.1-02"]
            summary.openCount = 5
            summary.dueCount = 12
            summary.weekly = [
                TodaySummary.GoalLine(title: "Seiten lesen", value: 60, target: 150, unit: "Seiten", categoryKey: "9.1"),
                TodaySummary.GoalLine(title: "Power-Hours", value: 9, target: 20, unit: "PH", categoryKey: "3.1"),
                TodaySummary.GoalLine(title: "Laufen", value: 8, target: 15, unit: "km", categoryKey: "5.1"),
            ]
            summary.powerHoursWeek = 9
            summary.powerHoursTarget = 20
            summary.expensesToday = 18.4
            summary.expensesWeek = 96.5
            summary.dayKey = today.string
            summary.isNewDay = false
            summary.dayType = "Arbeitstag"
            summary.hasPlan = true
            summary.weeklyOpenCount = 2
        }
    }

    /// v18 (WP28): the sample days with a counter – „Wasser“, 1,5 l today, + 0,25 l a tap.
    static func details(today: DayKey) -> TodayDetails {
        var details: TodayDetails = TodayDetails.sample(today: today)
        details.measures = [
            TodayDetails.MeasureDetail(code: "beispiel-wasser", title: "Wasser", amount: 1.5, unit: "l", step: 0.25),
        ]
        return details
    }

    /// v18 (WP28): the sample day right after ✓ on its first open row.
    static func ticked(_ day: TodaySummary) -> TodaySummary {
        guard let key = day.openKeys?.first else { return day }
        return day.markingDone(itemKey: key)
    }

    /// v18 (WP28): the widget's last action for `ticked` – „✓ 2.1 Zehn Minuten Ruhe · Rückgängig“.
    static func tickAction(_ day: TodaySummary) -> WidgetLastAction {
        let text: String = day.open.first ?? "2.1 Zehn Minuten Ruhe"
        var action = WidgetLastAction(kind: WidgetLastAction.kindMark, label: "✓ \(text)", dayKey: day.dayKey ?? "", at: Date())
        action.itemKey = day.openKeys?.first
        action.openText = day.open.first
        action.openIndex = 0
        return action
    }

    /// v18 (WP28): the sample day with one point left – room for the counter chip with „+“ on the medium widget.
    static func lastOpen(_ day: TodaySummary) -> TodaySummary {
        day.with { summary in
            summary.open = Array(day.open.prefix(1))
            summary.openKeys = day.openKeys.map { Array($0.prefix(1)) }
            summary.openCount = min(1, day.open.count)
            summary.fill = 0.92
            summary.weeklyOpenCount = 0
        }
    }

    /// The same day once closed: its score in the ring, nothing open any more.
    static func closed(_ day: TodaySummary) -> TodaySummary {
        let score: Double = day.dayScore ?? 7.6
        return day.with { summary in
            summary.isClosed = true
            summary.dayScore = score
            summary.fill = 1
            summary.open = []
            summary.openKeys = []
            summary.openCount = 0
            summary.nextCategory = nil
        }
    }
}
#endif
