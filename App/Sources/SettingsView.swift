import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore
#if os(macOS)
import AppKit
#endif

/// v11 (§1.8.2): a page of Einstellungen that `SettingsView(initialPage:)` opens right away on top –
/// "Sicherungen" (`-DemoScreen backup`), Kv12 „KI (Claude)“ and „Mein Tracking“ and, on iPhone and iPad, Apple Health and
/// (v18) „Widgets und Kontrollzentrum“, also scrolled to its „Zustände“ (`-DemoScreen widgets-more`).
enum SettingsPage: String, Hashable, Identifiable {
    case backups
    /// Kv12: „KI (Claude)“ – the key, the model, the consent and what is sent (`-DemoScreen settings-ai`).
    case ai
    /// Kv12 wave 2: „Mein Tracking“ – work, power-hours, the spending goal, the planning way and the chat app
    /// (`TrackingSettingsView`, `-DemoScreen settings-tracking`, thalia://settings/tracking).
    case tracking
    /// Kv12 wave 3: „Teilen und Rechenschaft“ – who sees what, invites, the people followed (`SharingPage`,
    /// `-DemoScreen share-settings`, thalia://settings/teilen; the Mac: its own sheet `AppSheet.sharing`).
    case sharing
    #if os(iOS)
    case health
    case widgets
    case widgetsStates
    /// v18 (WP31): the gallery scrolled to the „Bereich“ widget (`-DemoScreen widgets-category`).
    case widgetsCategory
    #endif

    var id: String { rawValue }
}

/// Einstellungen: appearance, reminders, Apple Health, goal year and structure, help, Siri, iCloud and
/// data, import/export, trash, the app log, version. Import and trash open right here (R24).
/// v18: every section is a small view of its own (`SettingsAppearanceSection` …) – iPhone, iPad and the Mac's sheet show
/// them as this one list, the Mac's settings window spreads the same pieces over its tabs (`MacSettingsView`).
struct SettingsView: View {
    /// The Mac's own settings window (not a sheet on the main window).
    var inSettingsWindow = false
    /// v11 (§1.8.2): a page shown on top right away (once), e.g. "Sicherungen" for the CI screenshot `backup`.
    var initialPage: SettingsPage?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    @State private var openPage: SettingsPage? = nil
    @State private var openedInitialPage = false
    /// v18: Theo delivers the power-hours, Finn the spending (this week, `WeekContext`) – read in `.task`.
    @State private var workFromApps = false
    @State private var spendingInFinn = false

    init(inSettingsWindow: Bool = false, initialPage: SettingsPage? = nil) {
        self.inSettingsWindow = inSettingsWindow
        self.initialPage = initialPage
    }

    var body: some View {
        Form {
            SettingsAppearanceSection()

            // v18: one section „Erfassen“ (was „Tracking“), with „Bedingte Punkte“ last so its note sits right under it.
            SettingsCaptureSection()

            #if os(iOS)
            // v18: every widget and control, with how to add them.
            Section {
                NavigationLink {
                    WidgetGalleryView()
                } label: {
                    Label("Widgets und Kontrollzentrum", systemImage: "square.grid.2x2")
                }
            } header: {
                SectionHeader("Auf dem Home-Bildschirm")
            }
            #endif

            // Kv12: Claude for the week planning and the document check – the key, the model and what is sent.
            Section {
                NavigationLink {
                    ThaliaAISettingsPage()
                } label: {
                    Label(ThaliaAI.settingsTitle, systemImage: ThaliaAI.settingsSymbol)
                }
            } header: {
                SectionHeader("Assistent")
            }

            // Kv12 wave 3: sharing goals and weeks with people who come along, and what they share with this person.
            Section {
                NavigationLink {
                    SharingPage()
                } label: {
                    Label(SharingPage.title, systemImage: SharingPage.symbol)
                }
            } header: {
                SectionHeader("Mit anderen")
            }

            // v18: the tour and one link to every explanation (they were twelve rows here).
            SettingsHelpSection(inSettingsWindow: inSettingsWindow)

            SettingsSiriSection(workFromApps: workFromApps, spendingInFinn: spendingInFinn)

            ThaliaSyncSection()

            SettingsDataSection()

            SettingsDiagnosisSection()

            // Kv14: „Testnotizen“ – comments while testing, with pictures, for the chat or as a file.
            SettingsTestNotesSection()

            SettingsAboutSection()
        }
        .formStyle(.grouped)
        // v12 (S5, E1): inline and centred like every sheet.
        .navigationTitle("Einstellungen")
        .inlineNavigationTitle()
        .toolbar {
            if !inSettingsWindow {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { dismiss() }
                }
            }
        }
        .navigationDestination(item: $openPage) { page in
            SettingsPageView(page: page)
        }
        .onAppear(perform: appeared)
        .task { loadCaptureSources() }
    }

    /// v18: whether Theo delivers the power-hours and Finn the spending this week (as „Verbundene Apps“ reads it).
    private func loadCaptureSources() {
        let sources: SettingsCaptureSources = SettingsCaptureSources.load(app)
        workFromApps = sources.workFromApps
        spendingInFinn = sources.spendingInFinn
    }

    private func appeared() {
        #if os(macOS)
        // v11 P4.2: the Settings window stays when the main window was closed – a reminder or a Shortcut tapped
        // meanwhile opens the main window through this `openWindow`.
        if inSettingsWindow { MainWindow.remember(openWindow) }
        #endif
        showInitialPage()
    }

    /// The page asked for at the start, once – back from it, Einstellungen stays.
    private func showInitialPage() {
        guard !openedInitialPage else { return }
        openedInitialPage = true
        if let initialPage { openPage = initialPage }
    }
}

/// v18: whether Theo delivers the power-hours and Finn the spending this week – what „Siri und Kurzbefehle“ says.
struct SettingsCaptureSources {
    var workFromApps = false
    var spendingInFinn = false

    /// Today's week without the goal year, as „Verbundene Apps“ reads it.
    @MainActor
    static func load(_ app: AppModel) -> SettingsCaptureSources {
        let week: WeekContext = app.store.weekContext(for: app.today.week, today: app.today, goalYear: false)
        return SettingsCaptureSources(workFromApps: week.workFromApps, spendingInFinn: week.spendingInFinn)
    }
}

/// v18: „Darstellung“ – the appearance, the warm paper background and, on the Mac, the switch for the menu bar. The Mac's
/// settings window shows the same section in its tab „Allgemein“ (`MacSettingsView`).
struct SettingsAppearanceSection: View {
    @Environment(AppModel.self) private var app
    /// v18 "Papier & Tinte": the warm canvas behind the lists (`ThaliaCanvas`, `Color.paper`) – v19: on by default
    /// (the Unison suite's warm background).
    @AppStorage("appearance.paper") private var paper = true

    var body: some View {
        Section {
            GermanAppearancePicker()
            Toggle("Papier-Hintergrund", isOn: $paper)
            // v19: how present Thalia, the buddy, is – Voll / Kompakt / Ruhig.
            BuddyPresencePicker()
            #if os(macOS)
            Toggle("Thalia in der Menüleiste", isOn: Binding(
                get: { app.menuBarEnabled },
                set: { app.menuBarEnabled = $0 }
            ))
            #endif
        } header: {
            SectionHeader("Darstellung")
        } footer: {
            Text("Ein warmer, ruhiger Hintergrund statt Grau. " + BuddyText.settingsFooter)
                .foregroundStyle(Color.textSecondary)
        }
    }
}

/// v18: „Erfassen“ – the pages for reminders, Apple Health, goal year and connected apps (`showsLinks`; the Mac's
/// settings window has tabs for them), then „Bedingte Punkte zuerst abfragen“ with its note.
struct SettingsCaptureSection: View {
    var showsLinks = true
    @AppStorage(TodaySettings.askConditionalsKey) private var askConditionals = false

    init(showsLinks: Bool = true) {
        self.showsLinks = showsLinks
    }

    var body: some View {
        Section {
            if showsLinks {
                NavigationLink {
                    RemindersSettingsView()
                } label: {
                    Label("Erinnerungen", systemImage: "bell.badge")
                }
                #if os(iOS)
                NavigationLink {
                    HealthSettingsView()
                } label: {
                    Label("Apple Health", systemImage: "heart.text.square")
                }
                #endif
                NavigationLink {
                    GoalYearSettingsView()
                } label: {
                    Label("Jahresziele und Zieljahr", systemImage: "target")
                }
                trackingLink
                // v10 (§1.5.5): Theo, George, Nina, Finn … on the same device.
                NavigationLink {
                    ConnectedAppsView()
                } label: {
                    Label("Verbundene Apps", systemImage: "arrow.left.arrow.right")
                }
            } else {
                // Kv12 wave 2: the Mac's settings window has tabs for the other pages – „Mein Tracking“ stays here (Allgemein).
                trackingLink
            }
            Toggle("Bedingte Punkte zuerst abfragen", isOn: $askConditionals)
        } header: {
            SectionHeader("Erfassen")
        } footer: {
            // v13 (S1): one line, the rest on "Mehr".
            InfoNote("Thalia fragt zuerst, ob die Situation heute vorkam.",
                     detail: "Statt jeden bedingten Punkt einzeln zu bewerten, fragt Thalia: „Gab es diese Situation heute?“ – nur was vorkam, markierst du, der Rest zählt automatisch als „Entfällt“.")
        }
    }

    /// Kv12 wave 2: Einstellungen → „Mein Tracking“ (the tracking profile).
    private var trackingLink: some View {
        NavigationLink {
            TrackingSettingsView()
        } label: {
            Label(TrackingSettingsView.title, systemImage: TrackingSettingsView.symbol)
        }
    }
}

/// v18: „Hilfe“ – a paused tour, the tour and (`showsExplainerLink`) the page with every explanation; the Mac's
/// settings window lists the explanations right below instead.
struct SettingsHelpSection: View {
    var inSettingsWindow = false
    var showsExplainerLink = true
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    init(inSettingsWindow: Bool = false, showsExplainerLink: Bool = true) {
        self.inSettingsWindow = inSettingsWindow
        self.showsExplainerLink = showsExplainerLink
    }

    var body: some View {
        Section {
            // v18: a tour paused with × goes on where it stopped.
            if let resumeTitle = tourResumeTitle {
                Button(resumeTitle, systemImage: "play.circle") { startTour(resume: true) }
            }
            Button("Thalia-Tour", systemImage: "graduationcap") { startTour() }
            if showsExplainerLink {
                NavigationLink {
                    HelpListView()
                } label: {
                    Label("Erklärungen", systemImage: "questionmark.circle")
                }
            }
        } header: {
            SectionHeader("Hilfe")
        } footer: {
            Text("Die Tour läuft auf einer Übungsseite mit einer Beispielwoche – deine Einträge bleiben unberührt.")
        }
    }

    /// v18: „Tour fortsetzen (Schritt 12 von 32)“ while a tour paused with × waits; nil otherwise.
    private var tourResumeTitle: String? {
        guard let index = app.tourResumeIndex() else { return nil }
        let count: Int = app.tourCatalog.allSteps.count
        return "Tour fortsetzen (Schritt \(index + 1) von \(count))"
    }

    /// Mac settings window: the tour runs in the main window, so that comes to the front first and
    /// the settings window closes (it is the key window right now) (R24). v18: `resume` opens it at the paused step.
    private func startTour(resume: Bool = false) {
        #if os(macOS)
        if inSettingsWindow {
            let settings = NSApp.keyWindow
            MainWindow.show(openWindow)
            settings?.close()
        }
        #endif
        if resume {
            app.resumeTour()
        } else {
            app.startTour()
        }
    }
}

/// v18: „Siri und Kurzbefehle“ – what Theo or Finn delivers isn't offered for Siri or a Shortcut.
struct SettingsSiriSection: View {
    let workFromApps: Bool
    let spendingInFinn: Bool

    var body: some View {
        Section {
            // v18: ticking a point by voice (`MarkItemIntent`).
            InfoNote("„Hey Siri, in Thalia abhaken“",
                     detail: "„Hey Siri, in Thalia abhaken“ – Siri nennt die offenen Punkte von heute und hakt den gewählten ab, auf Wunsch auch als „Teilweise“, „Nicht erledigt“ oder „Entfällt“. „Wie läuft Thalia heute?“ sagt dir den Stand des Tages.",
                     symbol: "checkmark.circle")
            // v13 (S1): each explanation as one line, the rest on "Mehr".
            // v18: what Theo or Finn delivers isn't offered for Siri or a Shortcut.
            if workFromApps {
                InfoNote("Power-Hours kommen aus Theo",
                         detail: "Theo liefert die Power-Hours – Siri und Erfassen bieten sie in Thalia deshalb nicht an.",
                         symbol: "arrow.left.arrow.right")
            } else {
                InfoNote("„Hey Siri, Power-Hour in Thalia erfassen“",
                         detail: "„Hey Siri, Power-Hour in Thalia erfassen“ – Siri fragt nach Bereich, Menge und Wofür. „Ausgabe in Thalia“ fragt nach Betrag und Wofür.",
                         symbol: "mic")
            }
            if spendingInFinn {
                InfoNote("Ausgaben kommen aus Finn",
                         detail: "Finn liefert die Ausgaben – trag Kartenzahlungen dort ein.",
                         symbol: "creditcard")
            } else {
                cardPaymentNote
            }
        } header: {
            SectionHeader("Siri und Kurzbefehle")
        }
    }

    /// v11 P4.8: the Mac has no Wallet automation – the iPhone's shows up here too.
    @ViewBuilder
    private var cardPaymentNote: some View {
        #if os(macOS)
        InfoNote("Kartenzahlungen per Kurzbefehl auf dem iPhone",
                 detail: "Auf dem iPhone: Kurzbefehle → Automation → Transaktion → Aktion „Ausgabe in Thalia“, Betrag = Betrag, Wofür = Händler. Die Zahlungen erscheinen dann auch hier.",
                 symbol: "creditcard")
        #else
        InfoNote("Kartenzahlungen automatisch per Kurzbefehl",
                 detail: "Kartenzahlungen automatisch: Kurzbefehle → Automation → Transaktion → Aktion „Ausgabe in Thalia“, Betrag = Betrag, Wofür = Händler. Dann landet jede Kartenzahlung von selbst in Thalia; von Hand bleiben nur Barzahlungen.",
                 symbol: "creditcard")
        #endif
    }
}

/// v18: „Deine Daten“ – backups, import and export, the plan's changes, the archive and the trash (R24: they open here).
struct SettingsDataSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            // v11 P3.13, §1.6.5: one name everywhere – it builds off the main thread and saves `backup.last`.
            BackupExportButton()
            NavigationLink {
                BackupsPage()
            } label: {
                Label("Sicherungen", systemImage: "clock.arrow.circlepath")
            }
            if BackupWriter.showsSmallNotice(store: app.store) {
                Label(BackupWriter.smallNotice, systemImage: "exclamationmark.triangle.fill")
                    .font(Font.thaliaFootnote)
                    .foregroundStyle(Color.statusOrange)
            }
            NavigationLink {
                ImportView(showPrompt: true, embedded: true)
            } label: {
                Label("Wochenplan importieren und exportieren…", systemImage: "square.and.arrow.up.on.square")
            }
            NavigationLink {
                PlanChangesView(week: app.today.week)
            } label: {
                Label("Meine Änderungen am Plan", systemImage: "pencil.and.list.clipboard")
            }
            NavigationLink {
                ArchiveView()
            } label: {
                Label("Archiv ersetzter Wochen", systemImage: "archivebox")
            }
            NavigationLink {
                TrashView(embedded: true)
            } label: {
                Label("Zuletzt gelöscht", systemImage: "trash")
            }
        } header: {
            SectionHeader("Deine Daten")
        } footer: {
            BackupStatusFooter()
        }
    }
}

/// v18: „Diagnose“ – the app log.
struct SettingsDiagnosisSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            NavigationLink {
                LogView(appName: AppInfo.name, mode: app.mode)
            } label: {
                Label("App-Protokoll", systemImage: "doc.text.magnifyingglass")
            }
        } header: {
            SectionHeader("Diagnose")
        } footer: {
            InfoNote("Das Protokoll enthält keine Einträge, nur Abläufe.",
                     detail: "Wenn etwas nicht funktioniert: App-Protokoll → Protokoll kopieren, und in den Chat einfügen. Es enthält keine Einträge, nur Abläufe.")
        }
    }
}

/// Kv14: „Testen“ – the list of test notes and, on iPhone/iPad, the floating button and shaking (this device only).
struct SettingsTestNotesSection: View {
    @Environment(AppModel.self) private var app
    @AppStorage(TestNoteSettings.buttonKey) private var showsButton = true
    @AppStorage(TestNoteSettings.shakeKey) private var shakeOpensNote = true

    var body: some View {
        Section {
            NavigationLink {
                TestNotesListView(store: app.testNotes)
            } label: {
                LabeledContent {
                    Text(TestNoteReport.summary(notes: app.testNotes.notes))
                } label: {
                    Label("Testnotizen", systemImage: "ladybug")
                }
            }
            #if os(iOS)
            Toggle("Testnotiz-Knopf zeigen", isOn: $showsButton)
                .onChange(of: showsButton) { _, _ in TestNoteCenter.shared.refresh() }
            Toggle("Schütteln öffnet Testnotiz", isOn: $shakeOpensNote)
                .onChange(of: shakeOpensNote) { _, _ in TestNoteCenter.shared.applyShake() }
            #endif
        } header: {
            SectionHeader("Testen")
        } footer: {
            InfoNote(SettingsTestNotesSection.summary, detail: SettingsTestNotesSection.detail)
        }
    }

    static let summary = "Notizen zum Testen sammeln – mit Bildern, für den Chat oder als Datei."

    static var detail: String {
        #if os(macOS)
        return "Hilfe → „Testnotiz hinzufügen…“ (⌃⌘T) nimmt das vordere Fenster auf und öffnet eine Testnotiz; Hilfe → „Testnotizen…“ "
            + "zeigt alle. „An Claude senden“ schickt Text und Bilder über ein privates GitHub-Repository in den Chat, „Für den "
            + "Chat kopieren“ bringt den Text in die Zwischenablage, „Teilen…“ schickt Text und Bilder, „Als Datei sichern…“ legt "
            + "eine ZIP-Datei an. Die Notizen bleiben auf diesem Mac, bis sie verschickt werden – kein Abgleich, keine Sicherung."
        #else
        return "Der Knopf mit dem Marienkäfer schwebt über allem – ziehen verschiebt ihn, lange drücken zeigt mehr. Er nimmt den "
            + "Bildschirm auf und öffnet eine Testnotiz; Schütteln auch (solange das an ist, macht Schütteln nichts rückgängig). "
            + "Nach einem Bildschirmfoto fragt Thalia kurz „Als Testnotiz sichern?“, solange der Knopf zu sehen ist. Die Notizen "
            + "bleiben auf diesem Gerät, bis sie verschickt werden – kein Abgleich, keine Sicherung. „An Claude senden“ in der "
            + "Liste schickt sie über ein privates GitHub-Repository in den Chat."
        #endif
    }
}

/// v18: „Über“ – version and storage.
struct SettingsAboutSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            LabeledContent("Version", value: AppVersion.main.display)
            LabeledContent("Speicher", value: SyncGerman.storage(app.mode))
        } header: {
            SectionHeader("Über")
        }
    }
}

/// v11 P3.13 (KR2-2): the footer of "Deine Daten" – the last backup by hand on any device, this device's automatic
/// one, and what a backup is for.
private struct BackupStatusFooter: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        // Read again after a sync and after "Sicherung gespeichert" (a toast) – the stamp is a synced record.
        let _ = app.syncTick
        let _ = app.toasts.current?.id
        VStack(alignment: .leading, spacing: 4) {
            Text(BackupWriter.statusLine(store: app.store))
            Text(BackupWriter.footnote)
        }
    }
}

/// The page `SettingsView(initialPage:)` opens on top.
private struct SettingsPageView: View {
    let page: SettingsPage

    var body: some View {
        #if os(iOS)
        switch page {
        case .health:
            HealthSettingsView()
        case .widgets:
            WidgetGalleryView()
        case .widgetsStates:
            WidgetGalleryView(scrollTarget: "states")
        case .widgetsCategory:
            WidgetGalleryView(scrollTarget: "category")
        case .backups:
            BackupsPage()
        case .ai:
            ThaliaAISettingsPage()
        case .tracking:
            TrackingSettingsView()
        case .sharing:
            SharingPage()
        }
        #else
        switch page {
        case .backups:
            BackupsPage()
        case .ai:
            ThaliaAISettingsPage()
        case .tracking:
            TrackingSettingsView()
        case .sharing:
            SharingPage()
        }
        #endif
    }
}

/// v18: Einstellungen → Hilfe → „Erklärungen“ – the explainers that were rows of „Hilfe“, unchanged.
struct HelpListView: View {
    var body: some View {
        Form {
            HelpListSections()
        }
        .formStyle(.grouped)
        .navigationTitle("Erklärungen")
        .inlineNavigationTitle()
    }
}

/// v18: „Grundlagen“ and „Funktionen“ – the rows of „Erklärungen“, also right in the Mac's settings tab „Hilfe“.
struct HelpListSections: View {
    var body: some View {
        Section {
            NavigationLink { ExplainerView(explainer: .scoring) } label: { Label("Wie wird gerechnet?", systemImage: "function") }
            NavigationLink { ExplainerView(explainer: .powerHours) } label: { Label("Power-Hours", systemImage: "bolt") }
            NavigationLink { ExplainerView(explainer: .marks) } label: { Label("Erledigt, Teilweise, Nicht erledigt, Entfällt", systemImage: "checklist") }
            NavigationLink { ExplainerView(explainer: .suggestions) } label: { Label("Was Thalia rechnet – und was du entscheidest", systemImage: "wand.and.stars") }
        } header: {
            SectionHeader("Grundlagen")
        }
        Section {
            ForEach(FeatureExplainer.allCases) { feature in
                NavigationLink { FeatureExplainerView(feature: feature) } label: { Label(feature.title, systemImage: feature.symbol) }
            }
        } header: {
            SectionHeader("Funktionen")
        }
    }
}

/// "iCloud und Daten" in German (R79), in place of the kit's English section.
struct ThaliaSyncSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            LabeledContent("iCloud-Abgleich") {
                HStack(spacing: 6) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 8, height: 8)
                    Text(ThaliaSyncText.summary(app.sync.state))
                }
            }
            LabeledContent("Speicher", value: SyncGerman.storage(app.mode))
            if app.sync.state.mode.isSynced {
                LabeledContent("iCloud-Account", value: SyncGerman.account(app.sync.state.account))
                // v11 P4.13: whether this device's changes went out, and when others' came in.
                SyncTimesRow()
            }
            if let error = app.sync.state.lastError {
                Text(SyncGerman.error(error, appName: AppInfo.name))
                    .font(Font.thaliaCaption)
                    .foregroundStyle(Color.statusOrange)
            }
            // v11 P2.9: a save that failed on this device.
            if let failure = app.lastSaveError {
                Text(ThaliaSyncText.saveFailure(failure))
                    .font(Font.thaliaCaption)
                    .foregroundStyle(Color.statusOrange)
            }
            NavigationLink {
                ThaliaDataLocationView()
            } label: {
                Label("Wo deine Daten liegen", systemImage: "lock.icloud")
            }
        } header: {
            SectionHeader("iCloud und Daten")
        } footer: {
            InfoNote("Keine Server, keine Konten – nur dein privates iCloud.",
                     detail: "Thalia hat keine Server und keine Konten. Deine Daten synchronisieren über dein privates iCloud zwischen iPhone, iPad, Mac und Apple Watch.")
        }
        .task { await app.sync.refreshAccount() }
        if app.sync.state.mode.isSynced {
            SyncDevicesSection()
        }
    }

    private var dotColor: Color {
        app.sync.state.isHealthy ? Color.statusGreen : Color.statusOrange
    }
}

/// "Geräte im Abgleich": when each device last opened Thalia, as this device knows it from iCloud.
/// A recent time for another device means its data arrives here. v11 P4.15: each row names the device's version
/// (`sync.build.`, "iPhone · 1.10.0") and its time runs on; a device of the last 30 days without a 1.10.0 build gets
/// the hint (Mac, Watch and iPad don't score closed weeks meanwhile, P2.1 (d)); devices not seen for 60 days sit
/// under "Früher" and can be removed.
private struct SyncDevicesSection: View {
    @Environment(AppModel.self) private var app
    @State private var devices: [SyncDevice] = []
    @State private var builds: [String: SyncBuild] = [:]

    var body: some View {
        let lines: [SyncDeviceLine] = SyncDeviceLine.lines(devices, builds: builds, me: TrackerStore.installID, now: Date())
        let recent: [SyncDeviceLine] = lines.filter { !$0.isOld }
        let old: [SyncDeviceLine] = lines.filter(\.isOld)
        Section {
            if lines.isEmpty {
                Text("Noch kein Gerät gemeldet.")
                    .foregroundStyle(.secondary)
            }
            ForEach(recent) { line in
                SyncDeviceRow(line: line)
            }
            if !old.isEmpty {
                DisclosureGroup("Früher") {
                    ForEach(old) { line in
                        // Only other installations are old (this device is always recent).
                        SyncDeviceRow(line: line, onRemove: { app.forgetDevice(line.device, label: line.label) })
                    }
                }
            }
        } header: {
            SectionHeader("Geräte im Abgleich")
        } footer: {
            InfoNote("Eine aktuelle Zeit heißt: die Daten dieses Geräts kommen an.",
                     detail: "Jedes Gerät meldet sich, wenn Thalia geöffnet wird (höchstens alle 10 Minuten). Steht hier bei einem anderen Gerät eine aktuelle Zeit, kommen seine Daten an. Die Apple Watch meldet sich, wenn ihre Thalia-App offen war. Geräte, die 60 Tage nicht gesehen wurden, stehen unter „Früher“.")
        }
        .task(id: app.syncTick) { reload() }
    }

    private func reload() {
        let store = app.store
        devices = store.syncDevices()
        builds = SyncBuild.builds(store.settings(prefix: SettingKeys.buildPrefix).map(\.stored))
    }
}

/// One device in "Geräte im Abgleich" (v11 P4.15).
struct SyncDeviceLine: Identifiable {
    /// Not seen for this long: under "Früher".
    static let oldAfter: TimeInterval = 60 * 24 * 3600

    let device: SyncDevice
    /// "iPhone", "Mac (2)", "iPad (dieses Gerät)"
    let label: String
    /// "1.10.0" from `sync.build.`; nil when the device never wrote one.
    let version: String?
    let isThisDevice: Bool
    /// Seen in the last 30 days without a 1.10.0 build.
    let isOutdated: Bool
    let isOld: Bool

    var id: String { device.installID }

    /// "iPhone · 1.10.0"
    var title: String {
        guard let version, !version.isEmpty else { return label }
        return "\(label) · \(version)"
    }

    var symbol: String {
        switch device.kind {
        case "Mac": return "laptopcomputer"
        case "iPad": return "ipad"
        case "Apple Watch": return "applewatch"
        default: return "iphone"
        }
    }

    static func lines(_ devices: [SyncDevice], builds: [String: SyncBuild], me: String, now: Date) -> [SyncDeviceLine] {
        SyncDevice.labelled(devices).map { entry in
            let device: SyncDevice = entry.device
            let isMe: Bool = device.installID == me
            let build: SyncBuild? = builds[device.installID]
            let age: TimeInterval = now.timeIntervalSince(device.seenAt)
            let current: Bool = (build?.build ?? 0) >= SyncDevice.firstV11Build
            return SyncDeviceLine(device: device, label: isMe ? "\(entry.label) (dieses Gerät)" : entry.label,
                                  version: build?.version, isThisDevice: isMe,
                                  isOutdated: !isMe && !current && age < SyncDevice.currentWindow,
                                  isOld: !isMe && age >= oldAfter)
        }
    }
}

private struct SyncDeviceRow: View {
    let line: SyncDeviceLine
    var onRemove: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                TimelineView(.periodic(from: .now, by: 60)) { timeline in
                    Text(SyncDevice.seenText(line.device.seenAt, now: timeline.date))
                        .monospacedDigit()
                }
            } label: {
                Label(line.title, systemImage: line.symbol)
            }
            if line.isOutdated {
                Text("Thalia 1.9 – bitte dort aktualisieren. Bis dahin werten Mac und Watch abgeschlossene Wochen nicht selbst.")
                    .font(Font.thaliaCaption)
                    .foregroundStyle(Color.statusOrange)
            }
            if let onRemove {
                Button("Entfernen", role: .destructive, action: onRemove)
                    .font(Font.thaliaCaption)
                    .buttonStyle(.borderless)
            }
        }
    }
}

/// The sync wording with German relative dates ("vor 5 Minuten").
enum ThaliaSyncText {
    static func relative(_ date: Date) -> String {
        Date.RelativeFormatStyle(presentation: .named, unitsStyle: .wide, locale: Locale(identifier: "de_DE")).format(date)
    }

    static func summary(_ state: SyncState) -> String {
        SyncGerman.summary(state) { relative($0) }
    }

    /// v11 P4.13: "Gesendet: vor 1 Min. · Empfangen: vor 4 Min." (the style of "Geräte im Abgleich").
    static func sentReceived(sent: Date?, received: Date?, now: Date) -> String {
        let sentText: String = sent.map { SyncDevice.seenText($0, now: now) } ?? "noch nicht"
        let receivedText: String = received.map { SyncDevice.seenText($0, now: now) } ?? "noch nicht"
        return "Gesendet: \(sentText) · Empfangen: \(receivedText)"
    }

    /// v11 P2.9: "Letzter Speicherfehler: 23.11.2026, 18:03 – <the system's text>".
    static func saveFailure(_ failure: SaveFailure) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_AT")
        formatter.dateFormat = "dd.MM.yyyy, HH:mm"
        let message: String = failure.message.isEmpty ? "unbekannter Fehler" : failure.message
        return "Letzter Speicherfehler: \(formatter.string(from: failure.date)) – \(message)"
    }
}

/// v11 P4.13: "Gesendet … · Empfangen …", updated every minute; orange when a change of this device is older than 15
/// minutes and no export has gone out since (the iCloud account is there).
private struct SyncTimesRow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            VStack(alignment: .leading, spacing: 4) {
                Text(ThaliaSyncText.sentReceived(sent: app.lastSent, received: app.lastReceived, now: timeline.date))
                    .font(.subheadline)
                    .monospacedDigit()
                if app.hasUnsentChange(now: timeline.date) {
                    Label("Letzte Änderung noch nicht an iCloud gesendet", systemImage: "exclamationmark.icloud")
                        .font(Font.thaliaCaption)
                        .foregroundStyle(Color.statusOrange)
                }
            }
        }
    }
}

/// "Wo deine Daten liegen" – Thalia's own page instead of the kit's English one (R79).
struct ThaliaDataLocationView: View {
    @Environment(AppModel.self) private var app

    // HEALTHSHARE: "Bleibt auf dem Gerät – außer beim Teilen (TestFlight)" while Health values are shared (P9.4).
    private var sections: [DataSection] {
        ThaliaDataFacts.sections(sharingHealth: app.healthShare.sharesHealth(store: app.store))
    }

    var body: some View {
        Form {
            ForEach(sections) { section in
                Section(section.title) {
                    ForEach(section.facts) { fact in
                        ThaliaFactRow(fact: fact)
                    }
                }
            }
            Section("Status auf diesem Gerät") {
                LabeledContent("Synchronisation", value: ThaliaSyncText.summary(app.sync.state))
                LabeledContent("Speicher", value: SyncGerman.storage(app.mode))
                if let container = app.sync.state.mode.containerID {
                    LabeledContent("iCloud-Container", value: container)
                }
                if let reason = SyncGerman.reason(app.mode) {
                    Text(reason)
                        .font(Font.thaliaCaption)
                        .foregroundStyle(.secondary)
                }
                if let error = app.sync.state.lastError {
                    Text(SyncGerman.error(error, appName: AppInfo.name))
                        .font(Font.thaliaCaption)
                        .foregroundStyle(Color.statusOrange)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Wo deine Daten liegen")
        .inlineNavigationTitle()
        .task { await app.sync.refreshAccount() }
    }
}

private struct ThaliaFactRow: View {
    let fact: DataFact

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: fact.symbol)
                .font(.title3)
                .foregroundStyle(Brand.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(fact.title)
                    .font(.headline)
                Text(fact.text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// System / Hell / Dunkel (the kit's picker is English).
struct GermanAppearancePicker: View {
    @AppStorage(Appearance.storageKey) private var raw = Appearance.system.rawValue

    var body: some View {
        Picker("Erscheinungsbild", selection: $raw) {
            Text("System").tag(Appearance.system.rawValue)
            Text("Hell").tag(Appearance.light.rawValue)
            Text("Dunkel").tag(Appearance.dark.rawValue)
        }
    }
}

/// "Wo deine Daten liegen", in German and with Thalia's specifics (Health stays on the device).
enum ThaliaDataFacts {
    static let sections: [DataSection] = [
        DataSection("Deine Wochenpläne und Einträge", [
            DataFact("iphone", "Auf deinen Geräten", "Thalia speichert alles in einer Datenbank in der App auf jedem Gerät – es funktioniert auch offline."),
            DataFact("icloud.fill", "Über dein iCloud synchronisiert", "Änderungen laufen über deine private iCloud-Datenbank (Apple CloudKit). Nur dein Apple-Account kann sie lesen – nicht Binisoft, niemand sonst."),
            DataFact("server.rack", "Kein Thalia-Server", "Kein Server, kein Login, keine Analyse. iCloud ist das einzige „Backend“."),
            DataFact("eurosign.circle", "Kostenlos", "Die Synchronisation kostet nichts; sie braucht ein wenig iCloud-Speicher."),
        ]),
        DataSection("Apple Health", [
            DataFact("heart.text.square", "Nur Vorschläge", "Werte aus Apple Health erscheinen als Vorschlag. Sie zählen erst, wenn du sie übernimmst – oder du trägst deinen eigenen Wert ein."),
            DataFact("lock.iphone", "Bleibt auf dem Gerät", "Übernommene Health-Werte werden nie in iCloud gespeichert (App-Store-Richtlinie 5.1.3). Was synchronisiert, ist deine eigene Bewertung."),
        ]),
        DataSection("Importe und Übungsdaten", [
            DataFact("doc.text.magnifyingglass", "Auf dem Gerät gelesen", "CSV-Dateien und eingefügte Pläne werden auf dem Gerät gelesen. Nichts wird hochgeladen außer in dein eigenes iCloud."),
            DataFact("graduationcap", "Tour und Demo", "Die Übungsseite der Tour und die Demo-Daten liegen in einem eigenen Speicher, der nie synchronisiert."),
        ]),
        // v11 P3.14: what a backup holds and what the trash keeps, as they are.
        DataSection("Sichern und Löschen", [
            DataFact("externaldrive", "Sicherung", "Einstellungen → Deine Daten → „Sicherung erstellen…“: Pläne, Einträge, Ergebnisse, Leseliste, Zieljahr und die Daten verbundener Apps im Importformat. Nicht darin: das Archiv ersetzter Wochen, übernommene Health-Werte und Einstellungen dieses Geräts."),
            DataFact("trash", "Löschen", "Gelöschte Punkte, Messwerte, Einträge, Power-Hours, Notizen, Ergebnisse, Bücher, Abschnitte, Planbasis und Zeitraum-Regeln bleiben 30 Tage in „Zuletzt gelöscht“; einzelne Jahresziel-Einträge und Lesestände lassen sich direkt danach im Hinweis widerrufen. Ganz löschen: App auf allen Geräten löschen, dann in Einstellungen → dein Name → iCloud → Speicher verwalten die Daten von Thalia entfernen."),
        ]),
    ]

    // HEALTHSHARE: while "Health-Werte mit Mac und Watch teilen" is on (TestFlight only, §1.4.10, P9.4) the fact "Bleibt auf
    // dem Gerät" says the exception; otherwise `sections` as they are.
    static func sections(sharingHealth: Bool) -> [DataSection] {
        guard sharingHealth else { return sections }
        return sections.map { section in
            DataSection(section.title, section.facts.map { fact in fact.symbol == "lock.iphone" ? sharedHealthFact : fact })
        }
    }

    // HEALTHSHARE
    static let sharedHealthFact = DataFact("lock.iphone", "Bleibt auf dem Gerät – außer beim Teilen (TestFlight)", "Übernommene Health-Werte bleiben auf diesem Gerät – außer „Health-Werte mit Mac und Watch teilen“ ist an (nur TestFlight): dann liegen die letzten 5 Wochen in deiner iCloud. Was sonst synchronisiert, ist deine eigene Bewertung.")
}

// MARK: Reminders

struct RemindersSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var settings = ReminderScheduler.load()
    @State private var status = ""

    var body: some View {
        Form {
            Section {
                Toggle("Morgenstart", isOn: $settings.morning)
                if settings.morning {
                    DatePicker("Uhrzeit", selection: minutesBinding(\.morningMinutes), displayedComponents: .hourAndMinute)
                        .thaliaDateLocale()
                    HStack(spacing: 4) {
                        ForEach(Weekday.allCases, id: \.self) { day in
                            let on = DayMask(rawValue: settings.morningDays).contains(day)
                            Button(day.short) {
                                settings.morningDays ^= day.bit
                            }
                            .buttonStyle(.bordered)
                            .tint(on ? Brand.accent : .secondary)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            } footer: {
                Text("„Kurz in Thalia schauen: was heute ansteht – und ob gestern noch offen ist.“")
            }
            Section {
                Toggle("Tagesabschluss", isOn: $settings.evening)
                if settings.evening {
                    DatePicker("Uhrzeit", selection: minutesBinding(\.eveningMinutes), displayedComponents: .hourAndMinute)
                        .thaliaDateLocale()
                }
            } footer: {
                InfoNote("Abends Belege prüfen, Fehlendes ergänzen, reflektieren.",
                         detail: "Abends Belege prüfen, Fehlendes ergänzen, reflektieren. Ist der Tag schon abgeschlossen, kommt keine Erinnerung; „In 30 Min.“ erinnert später noch einmal.")
            }
            Section {
                Toggle("Wochenabschluss", isOn: $settings.weekly)
                if settings.weekly {
                    Picker("Tag", selection: $settings.weeklyDay) {
                        ForEach(Weekday.allCases, id: \.self) { day in Text(day.name).tag(day.rawValue) }
                    }
                    DatePicker("Uhrzeit", selection: minutesBinding(\.weeklyMinutes), displayedComponents: .hourAndMinute)
                        .thaliaDateLocale()
                }
            } footer: {
                #if os(macOS)
                Text("Am Mac standardmäßig aus – das iPhone erinnert dich schon.")
                #endif
            }
            if !status.isEmpty {
                Section { Text(status).font(Font.thaliaCaption).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Erinnerungen")
        .inlineNavigationTitle()
        .onChange(of: settings) { _, new in
            ReminderScheduler.save(new)
            // Switching a reminder on here may ask for permission (R80).
            Task { status = await ReminderScheduler.apply(new, authorize: true, isClosed: { app.isDayClosed($0) }) }
        }
        .task {
            status = await ReminderScheduler.apply(settings, authorize: false, isClosed: { app.isDayClosed($0) })
        }
    }

    private func minutesBinding(_ path: WritableKeyPath<ReminderSettings, Int>) -> Binding<Date> {
        Binding(
            get: {
                var components = DateComponents()
                components.hour = settings[keyPath: path] / 60
                components.minute = settings[keyPath: path] % 60
                return Calendar.current.date(from: components) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                settings[keyPath: path] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}

#if os(iOS)
struct HealthSettingsView: View {
    @Environment(HealthService.self) private var health
    // HEALTHSHARE: the sharing's switch and its texts (TestFlight only).
    @Environment(AppModel.self) private var app

    // HEALTHSHARE: the last section while Health values are shared (§1.4.10, P9.4); otherwise as before.
    private var storageText: String {
        guard app.healthShare.sharesHealth(store: app.store) else {
            return "Übernommene Werte bleiben auf diesem iPhone (App-Store-Richtlinie 5.1.3: keine Gesundheitsdaten in iCloud). Andere Geräte sehen deine Bewertung, nicht den Health-Wert."
        }
        return "Übernommene Werte gehen an Mac und Watch (Schalter oben, nur TestFlight). Ausschalten löscht sie aus iCloud."
    }

    /// v13: the storage in one line.
    private var storageSummary: String {
        guard app.healthShare.sharesHealth(store: app.store) else {
            return "Übernommene Werte bleiben auf diesem iPhone."
        }
        return "Übernommene Werte gehen an Mac und Watch."
    }

    var body: some View {
        @Bindable var health = health
        Form {
            Section {
                Toggle("Vorschläge aus Apple Health", isOn: $health.isEnabled)
                if health.isEnabled {
                    Button("Zugriff erlauben…", systemImage: "heart.text.square") {
                        Task { await health.requestAccess() }
                    }
                    if let message = health.message {
                        Text(message).font(Font.thaliaCaption).foregroundStyle(.secondary)
                    }
                }
            } footer: {
                // v13 (S1): one line, the rest on "Mehr".
                InfoNote("Nur Vorschläge – dein eigener Wert hat immer Vorrang.",
                         detail: "Schlaf, Einschlafzeit, Gewicht, Protein, Kalorien, Wasser, Training, Achtsamkeit und Schritte erscheinen als Vorschlag neben dem passenden Messwert. Nichts wird automatisch eingetragen; dein eigener Wert hat immer Vorrang.")
            }
            // HEALTHSHARE: "Health-Werte mit Mac und Watch teilen" – only while the gate is `.allowed` (§1.4.1).
            HealthShareSection()
            Section {
                ForEach(HealthKind.allCases, id: \.self) { kind in
                    LabeledContent(kind.label, value: "health:\(kind.rawValue)")
                        .font(.subheadline)
                }
            } header: {
                SectionHeader("Welche Messwerte")
            } footer: {
                // HEALTHSHARE: `storageText` (the TestFlight wording while shared). v13 (S1): one line, the rest on
                // "Mehr" – as the list's footer, not a row of its own.
                InfoNote(storageSummary, detail: storageText, symbol: "lock")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Apple Health")
        .inlineNavigationTitle()
    }
}
#endif

// MARK: Goal year and structure

struct GoalYearSettingsView: View {
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<AnnualGoal> { $0.deletedAt == nil }) private var goals: [AnnualGoal]
    @Query(filter: #Predicate<TrackCategory> { $0.deletedAt == nil }) private var categories: [TrackCategory]
    /// The stored goal year – segments and results below follow it.
    @State private var period = GoalPeriod.foundationYear
    /// v11 P4.20: what is being typed – "Beginn", "Ende" and "Zielüberprüfung" go to iCloud only with "Zieljahr
    /// sichern", the motto on Return and when the field is left (no half-typed state syncs).
    @State private var draft = GoalPeriod.foundationYear
    @State private var loaded = false
    @State private var asksNewYear = false
    @FocusState private var mottoFocused: Bool
    @State private var editingCategory: TrackCategory?
    /// v10 (§1.4.2): the goal year's records (`goal.`: segments, results, entries) – live.
    @Query private var goalRecords: [AppSetting]
    /// v10: the segment wizard, a segment, a result, a new goal or category.
    @State private var structureSheet: GoalStructureSheet?
    /// v10: opened right after "Neuen Abschnitt beginnen…" – a short note on top, no second wizard.
    let afterSegmentStart: Bool
    /// Kv12 wave 3: the Mac's settings tab „Ziele“ ends with a row to „Teilen und Rechenschaft“ (no tab of its own).
    let showsSharingLink: Bool

    init(afterSegmentStart: Bool = false, showsSharingLink: Bool = false) {
        self.afterSegmentStart = afterSegmentStart
        self.showsSharingLink = showsSharingLink
        let prefix = "goal."
        _goalRecords = Query(filter: #Predicate<AppSetting> { $0.key.starts(with: prefix) })
    }

    /// The goal year's segments, gapless (one "Abschnitt 1" without stored ones).
    private var segments: Segments {
        Segments.resolve(SettingRecords.decode(GoalSegment.self, from: goalRecords.map(\.stored)), period: period)
    }

    private var storedSegments: [GoalSegment] {
        SettingRecords.decode(GoalSegment.self, from: goalRecords.map(\.stored))
    }

    /// Stored segments that don't count – a second one on the same week (two devices, or begun twice);
    /// listed so they can be deleted.
    private var hiddenSegments: [GoalSegment] {
        Segments.hidden(storedSegments, period: period)
    }

    private var results: [GoalResult] {
        SettingRecords.decode(GoalResult.self, from: goalRecords.map(\.stored))
            .filter { $0.periodStart == nil || $0.periodStart == period.start }
            .sorted(by: TrackerStore.resultOrder)
    }

    var body: some View {
        let resolved: Segments = segments
        Form {
            if afterSegmentStart {
                Section {
                    Label(GoalStructureSheet.afterStartText(resolved, today: app.today), systemImage: "flag.2.crossed.fill")
                        .font(.subheadline)
                }
            }
            Section {
                DatePicker("Beginn", selection: dayBinding(\.start), displayedComponents: .date)
                    .thaliaDateLocale()
                DatePicker("Ende", selection: dayBinding(\.end), displayedComponents: .date)
                    .thaliaDateLocale()
                Picker("Zielüberprüfung", selection: $draft.reviewWeek) {
                    ForEach(0..<60, id: \.self) { offset in
                        let week = draft.start.week.adding(weeks: offset)
                        Text("\(week.longLabel) (\(week.rangeLabel))").tag(week)
                    }
                }
                TextField("Motto", text: $draft.motto, axis: .vertical)
                    .focused($mottoFocused)
                    .onSubmit(saveMotto)
                if yearChanged {
                    Button("Zieljahr sichern", systemImage: "checkmark.circle") { saveYear() }
                        .disabled(!draftIsValid)
                }
            } header: {
                SectionHeader("Zieljahr")
            } footer: {
                Text(yearFooter)
            }

            planBasisSection
            segmentsSection(resolved)
            goalsSection
            resultsSection(resolved)
            categoriesSection
            if showsSharingLink {
                sharingSection
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Jahresziele")
        .inlineNavigationTitle()
        .onAppear {
            guard !loaded else { return }
            period = app.store.goalPeriod
            draft = period
            loaded = true
        }
        .onChange(of: mottoFocused) { _, focused in
            if !focused { saveMotto() }
        }
        .onDisappear(perform: saveMotto)
        .confirmationDialog("Beginn des Zieljahrs ändern?", isPresented: $asksNewYear, titleVisibility: .visible) {
            Button("Neues Zieljahr beginnen") { applyYear() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(newYearMessage)
        }
        .sheet(item: $editingCategory) { category in
            CategoryEditor(category: category).environment(app)
        }
        .sheet(item: $structureSheet) { sheet in
            GoalStructureSheetContent(sheet: sheet)
                .thaliaLocalSheet(app)
        }
    }

    /// v12 (§1.1.4): "Planbasis" – rules, appointments and notes for every planning prompt, and the period rules.
    /// Kv12 wave 3: „Teilen und Rechenschaft“ (the Mac's settings tab „Ziele“).
    private var sharingSection: some View {
        Section {
            NavigationLink {
                SharingPage()
            } label: {
                Label(SharingPage.title, systemImage: SharingPage.symbol)
            }
        } header: {
            SectionHeader("Mit anderen")
        } footer: {
            Text("Ziele und Wochen mit Menschen teilen, die dich begleiten – auch über Ablage → „Teilen und Rechenschaft…“.")
        }
    }

    private var planBasisSection: some View {
        Section {
            NavigationLink {
                PlanBasisView()
            } label: {
                Label("Planbasis", systemImage: "doc.text")
            }
        } footer: {
            // v13 (S1): one line, the rest on "Mehr".
            InfoNote("Was für jede Planung gilt, einmal hinterlegen.",
                     detail: "Einmal hinterlegen, was für die Planung gilt – „Prompt kopieren“ nimmt es für die geplante Woche mit. Dort stehen auch die Zeitraum-Regeln.")
        }
    }

    /// v10: the goals and the categories as sections of their own (the body stays small for the type checker).
    private var goalsSection: some View {
        Section {
            if goals.isEmpty {
                // Kv12 wave 2: „Thalia einrichten …“ (the onboarding) for an empty Thalia; the fixed structure only for the
                // legacy profile (no profile record, or one saved here in Einstellungen).
                if !app.isSandbox {
                    Button(OnboardingText.settingsTitle, systemImage: OnboardingText.entrySymbol) { app.openOnboarding() }
                }
                if app.store.trackingRules.isLegacy {
                    Button("Meine Struktur einrichten (10 Ziele, 18 Kategorien)", systemImage: "plus") { app.store.seedStructure() }
                }
            }
            ForEach(sortedGoals) { goal in
                NavigationLink {
                    GoalDetailView(goalKey: goal.key)
                } label: {
                    LabeledContent("\(goal.key) \(goal.title)", value: "\(categories.filter { $0.goalKey == goal.key && $0.deletedAt == nil }.count)")
                }
            }
            if !goals.isEmpty {
                Button("Jahresziel hinzufügen", systemImage: "plus") { structureSheet = .newGoal }
            }
        } header: {
            SectionHeader("Jahresziele")
        } footer: {
            InfoNote("Jedes Ziel wiegt gleich viel – antippen öffnet es.",
                     detail: "Die Zahl rechts sind die Kategorien darunter. Ein Ziel mit mehr Kategorien wiegt nicht mehr. Antippen öffnet das Ziel: umbenennen, Beschreibung, Ergebnisse.")
        }
    }

    private var categoriesSection: some View {
        Section {
            ForEach(sortedCategories) { category in
                Button {
                    editingCategory = category
                } label: {
                    HStack {
                        KeyBadge(key: category.key)
                        Text(category.title).foregroundStyle(.primary)
                    }
                }
            }
            if !goals.isEmpty {
                Button("Kategorie hinzufügen", systemImage: "plus") { structureSheet = .newCategory }
            }
        } header: {
            SectionHeader("Kategorien")
        } footer: {
            Text("Kategorien werden hier umbenannt und ergänzt; umhängen oder löschen geht über den Wochenplan.")
        }
    }

    // MARK: v10 – segments and results (§1.4.2)

    /// "Abschnitte": every segment of the goal year, the running one marked; "Neuen Abschnitt beginnen…".
    private func segmentsSection(_ resolved: Segments) -> some View {
        let current: SegmentSpan? = resolved.current(today: app.today)
        return Section {
            ForEach(resolved.spans, id: \.id) { span in
                if span.isStored {
                    Button {
                        openSegment(span, resolved: resolved)
                    } label: {
                        GoalStructureRow(title: span.title, detail: GoalStructureSheet.segmentDetail(span),
                                         tag: GoalStructureSheet.runningTag(span, current: current))
                    }
                    .buttonStyle(.plain)
                } else {
                    GoalStructureRow(title: span.title, detail: GoalStructureSheet.segmentDetail(span),
                                     tag: GoalStructureSheet.runningTag(span, current: current))
                }
            }
            ForEach(hiddenSegments, id: \.id) { segment in
                Button {
                    structureSheet = .segment(segment, isFirst: false)
                } label: {
                    GoalStructureRow(title: segment.title.isEmpty ? "Abschnitt" : segment.title,
                                     detail: GoalStructureSheet.hiddenDetail(segment), tag: "doppelt")
                }
                .buttonStyle(.plain)
            }
            if !afterSegmentStart {
                Button("Neuen Abschnitt beginnen…", systemImage: "flag.2.crossed") { structureSheet = .wizard }
            }
        } header: {
            SectionHeader("Abschnitte")
        } footer: {
            InfoNote("Ein Abschnitt ist eine Version der Jahresziele.",
                     detail: "Ein Abschnitt ist eine Version der Jahresziele. Frühere Abschnitte bleiben mit ihren Werten erhalten; abgeschlossene Wochen davor werden nicht automatisch neu gewertet.")
        }
    }

    /// A stored segment opens its editor; the implicit "Abschnitt 1" has nothing to edit yet.
    private func openSegment(_ span: SegmentSpan, resolved: Segments) {
        guard span.isStored, let stored = storedSegments.first(where: { $0.id == span.id }) else { return }
        structureSheet = .segment(stored, isFirst: span.number == 1)
    }

    /// "Ergebnisse": per goal its results with the targets; the current segment's own target ("aktualisiert"),
    /// new from / ended after a segment.
    private func resultsSection(_ resolved: Segments) -> some View {
        let current: SegmentSpan? = resolved.hasSeveral ? resolved.current(today: app.today) : nil
        // Right after "Neuen Abschnitt beginnen…" (for next week) the targets are set for the new one.
        let upcoming: SegmentSpan? = resolved.hasSeveral ? resolved.upcoming(today: app.today) : nil
        let targetSegment: SegmentSpan? = upcoming ?? current
        return Section {
            if results.isEmpty {
                Text("Noch keine Ergebnisse – zum Beispiel „10 Bücher“, „Website online“ oder ein Zielwert.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(results, id: \.id) { result in
                Button {
                    structureSheet = .result(result, goalKey: result.goalKey)
                } label: {
                    GoalStructureRow(title: ResultTexts.choiceLabel(result),
                                     detail: GoalStructureSheet.resultDetail(result, segment: targetSegment, segments: resolved),
                                     tag: GoalStructureSheet.resultTag(result, segment: current, segments: resolved))
                }
                .buttonStyle(.plain)
            }
            if !goals.isEmpty {
                Button("Ergebnis anlegen", systemImage: "plus") {
                    structureSheet = .result(nil, goalKey: sortedGoals.first?.key ?? "")
                }
            }
        } header: {
            SectionHeader("Ergebnisse")
        } footer: {
            // v13 (S1): one line, the rest on "Mehr".
            InfoNote("Ein Ergebnis hält fest, was am Ende stehen soll.",
                     detail: GoalStructureSheet.resultsFooter(targetSegment))
        }
    }

    private var sortedGoals: [AnnualGoal] {
        Array(goals.latest(by: \.key, modified: \.modifiedAt).values).sorted { (Int($0.key) ?? 99) < (Int($1.key) ?? 99) }
    }

    private var sortedCategories: [TrackCategory] {
        Array(categories.latest(by: \.key, modified: \.modifiedAt).values)
            .sorted { CategoryRecord.sortKey($0.key).lexicographicallyPrecedes(CategoryRecord.sortKey($1.key)) }
    }

    private func dayBinding(_ path: WritableKeyPath<GoalPeriod, DayKey>) -> Binding<Date> {
        Binding(
            get: { draft[keyPath: path].startDate() },
            set: { draft[keyPath: path] = DayKey(date: $0) }
        )
    }

    // MARK: v11 P4.20 – the goal year saved on purpose

    /// "Beginn", "Ende" or "Zielüberprüfung" differ from what is stored.
    private var yearChanged: Bool {
        draft.start != period.start || draft.end != period.end || draft.reviewWeek != period.reviewWeek
    }

    private var draftIsValid: Bool { draft.end > draft.start }

    private var yearFooter: String {
        let rule = "Bis zur Zielüberprüfung werden Ziele nicht automatisch schwerer – auch nach einer guten Woche nicht."
        return draftIsValid ? rule : "Das Ende liegt vor dem Beginn. " + rule
    }

    /// The motto on its own (Return, leaving the field, leaving the page) – the dates stay as they are stored.
    private func saveMotto() {
        guard loaded, draft.motto != period.motto else { return }
        var new: GoalPeriod = period
        new.motto = draft.motto
        app.store.setGoalPeriod(new)
        period = new
    }

    /// "Zieljahr sichern": a new "Beginn" while results or segments belong to the old one asks first.
    private func saveYear() {
        guard draftIsValid else { return }
        if draft.start != period.start && !newYearMessage.isEmpty {
            asksNewYear = true
            return
        }
        applyYear()
    }

    /// All four settings in one change (`setGoalPeriod`, P2.10). A new "Beginn" that hides results or segments
    /// offers "Widerrufen" (§0.4): the goal year as it was comes back, and with it what it showed.
    private func applyYear() {
        guard draftIsValid else { return }
        let previous: GoalPeriod = period
        let hidesSomething: Bool = draft.start != previous.start && !newYearMessage.isEmpty
        app.store.setGoalPeriod(draft)
        period = draft
        guard hidesSomething else { return }
        let store: TrackerStore = app.store
        app.toasts.show("Neues Zieljahr ab \(GoalYearSettingsView.dateText(draft.start))", symbol: "calendar") {
            store.setGoalPeriod(previous)
            period = previous
            draft = previous
        }
    }

    /// "1. Juni 2026" – the date without its weekday.
    private static func dateText(_ day: DayKey) -> String {
        String(day.longLabel.split(separator: ",", maxSplits: 1).last ?? "").trimmingCharacters(in: .whitespaces)
    }

    /// "3 Ergebnisse und 2 Abschnitte gehören zum Zieljahr ab 1. Juni 2026. Mit dem neuen Beginn …"; empty when
    /// nothing belongs to the stored start.
    private var newYearMessage: String {
        let results: Int = SettingRecords.decode(GoalResult.self, from: goalRecords.map(\.stored))
            .filter { $0.periodStart == period.start }.count
        let segments: Int = storedSegments.filter { $0.periodStart == period.start }.count
        var parts: [String] = []
        if results > 0 { parts.append(Format.count(results, "Ergebnis", "Ergebnisse")) }
        if segments > 0 { parts.append(Format.count(segments, "Abschnitt", "Abschnitte")) }
        guard !parts.isEmpty else { return "" }
        let verb: String = results + segments == 1 ? "gehört" : "gehören"
        let start: String = GoalYearSettingsView.dateText(period.start)
        return "\(parts.joined(separator: " und ")) \(verb) zum Zieljahr ab \(start). Mit dem neuen Beginn werden sie nicht mehr angezeigt – stellst du den alten Beginn wieder ein, sind sie zurück."
    }
}

struct CategoryEditor: View {
    let category: TrackCategory
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var details = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Titel", text: $title)
                TextField("Notiz", text: $details, axis: .vertical)
            }
            .formStyle(.grouped)
            .navigationTitle("Kategorie \(category.key)")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        app.store.update(category, title: title, details: details)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                title = category.title
                details = category.details
            }
        }
        .thaliaSheetFrame(width: 420, height: 380)
    }
}

// MARK: Trash

/// Two lines of a row in "Zuletzt gelöscht".
struct TrashLine {
    let title: String
    let subtitle: String
}

/// "Zuletzt gelöscht": readable rows, newest first; deleting for good always asks first and a full
/// swipe never deletes (R19). Embedded in Settings without its own stack and close button (R24).
struct TrashView: View {
    let embedded: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var trash = TrackerStore.Trash()
    @State private var categoryTitles: [String: String] = [:]
    @State private var entryLines: [UUID: TrashLine] = [:]
    @State private var pendingPurge: TrackerStore.Trash?
    @State private var purgesAll = false
    /// v11 P2.6: restoring an item or measurement whose week has a live copy asks first.
    @State private var restoreQuestion: RestoreQuestion?

    init(embedded: Bool = false) {
        self.embedded = embedded
    }

    var body: some View {
        if embedded {
            trashList
        } else {
            NavigationStack {
                trashList
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            SheetCloseButton { dismiss() }
                        }
                    }
            }
            .thaliaSheetFrame(width: 480, height: 640)
        }
    }

    private var trashList: some View {
        List {
            if !trash.work.isEmpty {
                Section("Power-Hours") {
                    ForEach(trash.work) { block in
                        row(workLine(block), deletedAt: block.deletedAt, purge: TrackerStore.Trash(work: [block])) {
                            app.store.restore([block])
                        }
                    }
                }
            }
            if !trash.items.isEmpty {
                Section("Punkte") {
                    ForEach(trash.items) { item in
                        row(planLine(item.title, week: item.weekKey, category: item.categoryKey), deletedAt: item.deletedAt,
                            purge: TrackerStore.Trash(items: [item])) {
                            restore(item)
                        }
                    }
                }
            }
            if !trash.measures.isEmpty {
                Section("Messwerte") {
                    ForEach(trash.measures) { measure in
                        row(planLine(measure.title, week: measure.weekKey, category: measure.categoryKey), deletedAt: measure.deletedAt,
                            purge: TrackerStore.Trash(measures: [measure])) {
                            restore(measure)
                        }
                    }
                }
            }
            if !trash.notes.isEmpty {
                Section("Notizen") {
                    ForEach(trash.notes) { note in
                        row(TrashLine(title: note.text, subtitle: Self.dayLabel(note.dayKey)), deletedAt: note.deletedAt,
                            purge: TrackerStore.Trash(notes: [note])) {
                            app.store.restore([note])
                        }
                    }
                }
            }
            if !trash.entries.isEmpty {
                Section("Messwert-Einträge") {
                    ForEach(trash.entries) { entry in
                        row(entryLine(entry), deletedAt: entry.deletedAt, purge: TrackerStore.Trash(entries: [entry])) {
                            app.store.restore([entry])
                        }
                    }
                }
            }
            recordSections
        }
        .overlay {
            if trash.isEmpty {
                ContentUnavailableView("Nichts gelöscht", systemImage: "trash",
                                       description: Text("Gelöschtes bleibt hier 30 Tage, dann ist es endgültig weg."))
            }
        }
        .navigationTitle("Zuletzt gelöscht")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .destructiveAction) {
                Button("Leeren", role: .destructive) {
                    purgesAll = true
                    pendingPurge = trash
                }
                .disabled(trash.isEmpty)
            }
        }
        .confirmationDialog(purgeTitle, isPresented: purgeIsPresented, titleVisibility: .visible, presenting: pendingPurge) { pending in
            Button(purgeButtonTitle, role: .destructive) {
                app.store.purge(pending)
                pendingPurge = nil
                reload()
            }
        } message: { _ in
            Text("Das lässt sich nicht widerrufen.")
        }
        .confirmationDialog(restoreTitle, isPresented: restoreIsPresented, titleVisibility: .visible,
                            presenting: restoreQuestion) { question in
            Button("Trotzdem wiederherstellen") {
                question.restore()
                restoreQuestion = nil
                reload()
            }
            Button("Abbrechen", role: .cancel) { restoreQuestion = nil }
        } message: { question in
            Text(question.message)
        }
        .onAppear(perform: reload)
    }

    // MARK: Restoring next to a live copy (v11 P2.6)

    private struct RestoreQuestion: Identifiable {
        let id = UUID()
        /// "„Lesen am Abend“ gibt es in KW48 schon."
        let title: String
        let message: String
        let restore: () -> Void
    }

    private var restoreTitle: String { restoreQuestion?.title ?? "" }

    private var restoreIsPresented: Binding<Bool> {
        Binding(get: { restoreQuestion != nil }, set: { if !$0 { restoreQuestion = nil } })
    }

    /// An item whose week has a live copy with the same code (two devices, an import) – asked first; else at once.
    private func restore(_ item: PlanItem) {
        let store = app.store
        guard let title = store.restoreConflicts([item]).first else {
            store.restore([item])
            return
        }
        restoreQuestion = RestoreQuestion(title: Self.conflictTitle(title, week: item.weekKey),
                                          message: "Wiederherstellen ersetzt den Punkt aus dem letzten Import.",
                                          restore: { store.restore([item]) })
    }

    private func restore(_ measure: MeasureDefinition) {
        let store = app.store
        guard let title = store.restoreConflicts([measure]).first else {
            store.restore([measure])
            return
        }
        restoreQuestion = RestoreQuestion(title: Self.conflictTitle(title, week: measure.weekKey),
                                          message: "Wiederherstellen ersetzt den Messwert aus dem letzten Import.",
                                          restore: { store.restore([measure]) })
    }

    private static func conflictTitle(_ title: String, week: String) -> String {
        "„\(title)“ gibt es in \(WeekKey(week)?.label ?? week) schon."
    }

    /// v10 (§1.1.3): results, reading-list entries and segments – their entries and readings go and
    /// come back with them.
    @ViewBuilder
    private var recordSections: some View {
        if !trash.results.isEmpty {
            Section("Ergebnisse") {
                ForEach(trash.results, id: \.id) { result in
                    row(TrashRecordTexts.result(result), deletedAt: result.deletedAt, purge: TrackerStore.Trash(results: [result])) {
                        _ = app.store.restore(result)
                    }
                }
            }
        }
        if !trash.listItems.isEmpty {
            Section("Leseliste") {
                ForEach(trash.listItems, id: \.id) { item in
                    row(TrashRecordTexts.book(item), deletedAt: item.deletedAt, purge: TrackerStore.Trash(listItems: [item])) {
                        _ = app.store.restore(item)
                    }
                }
            }
        }
        if !trash.segments.isEmpty {
            Section("Abschnitte") {
                ForEach(trash.segments, id: \.id) { segment in
                    row(TrashRecordTexts.segment(segment), deletedAt: segment.deletedAt, purge: TrackerStore.Trash(segments: [segment])) {
                        _ = app.store.restore(segment)
                    }
                }
            }
        }
        planBasisSections
    }

    /// v12 (§1.1.2): sections of the plan basis and period rules.
    @ViewBuilder
    private var planBasisSections: some View {
        if !trash.planBasis.isEmpty {
            Section("Planbasis") {
                ForEach(trash.planBasis, id: \.id) { entry in
                    row(TrashRecordTexts.planBasis(entry), deletedAt: entry.deletedAt, purge: TrackerStore.Trash(planBasis: [entry])) {
                        _ = app.store.restore(entry)
                    }
                }
            }
        }
        if !trash.periodRules.isEmpty {
            Section("Zeitraum-Regeln") {
                ForEach(trash.periodRules, id: \.id) { rule in
                    row(TrashRecordTexts.periodRule(rule), deletedAt: rule.deletedAt, purge: TrackerStore.Trash(periodRules: [rule])) {
                        _ = app.store.restore(rule)
                    }
                }
            }
        }
    }

    // MARK: Asking before deleting for good

    private var purgeTitle: String { purgesAll ? "Papierkorb leeren?" : "Endgültig löschen?" }
    private var purgeButtonTitle: String { purgesAll ? "Leeren" : "Endgültig löschen" }

    private var purgeIsPresented: Binding<Bool> {
        Binding(get: { pendingPurge != nil }, set: { if !$0 { pendingPurge = nil } })
    }

    private func askPurge(_ selection: TrackerStore.Trash) {
        purgesAll = false
        pendingPurge = selection
    }

    // MARK: Rows

    private func row(_ line: TrashLine, deletedAt: Date?, purge: TrackerStore.Trash, restore: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(line.title)
                .thaliaLineLimit(2)
            Text(Self.subtitle(line.subtitle, deletedAt: deletedAt))
                .font(Font.thaliaCaption)
                .foregroundStyle(.secondary)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button("Wiederherstellen", systemImage: "arrow.uturn.backward") {
                restore()
                reload()
            }
            .tint(Color.accentFill)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // No destructive role here: that would remove the row before the question is answered.
            Button("Endgültig löschen", systemImage: "trash") {
                askPurge(purge)
            }
            .tint(.red)
        }
        .contextMenu {
            Button("Wiederherstellen", systemImage: "arrow.uturn.backward") {
                restore()
                reload()
            }
            Button("Endgültig löschen", systemImage: "trash", role: .destructive) {
                askPurge(purge)
            }
        }
    }

    private static func subtitle(_ text: String, deletedAt: Date?) -> String {
        var parts: [String] = []
        if !text.isEmpty { parts.append(text) }
        if let deletedAt { parts.append("noch \(TrashPolicy().daysLeft(deletedAt: deletedAt)) Tage") }
        return parts.joined(separator: " · ")
    }

    /// "Mittagessen vorbereiten" / "Mo, 16. Nov. · Thema A · 2 PH"
    private func workLine(_ block: WorkBlock) -> TrashLine {
        let title: String = block.task.isEmpty ? "Power-Hours" : block.task
        let area: String = categoryTitles[block.categoryKey] ?? block.categoryKey
        let parts: [String] = [Self.dayLabel(block.dayKey), area, Format.powerHours(block.hours)]
        return TrashLine(title: title, subtitle: parts.filter { !$0.isEmpty }.joined(separator: " · "))
    }

    /// Items and measurements: "KW47 · 1.1 Kategorie"
    private func planLine(_ title: String, week: String, category: String) -> TrashLine {
        let weekLabel: String = WeekKey(week)?.label ?? week
        let categoryTitle: String = categoryTitles[category] ?? ""
        let area: String = categoryTitle.isEmpty ? category : "\(category) \(categoryTitle)"
        return TrashLine(title: title, subtitle: "\(weekLabel) · \(area)")
    }

    private func entryLine(_ entry: MeasureEntry) -> TrashLine {
        entryLines[entry.uuid] ?? TrashLine(title: entry.code, subtitle: Self.dayLabel(entry.dayKey))
    }

    private static func dayLabel(_ key: String) -> String {
        DayKey(key)?.shortLabel ?? key
    }

    /// "Ausgaben: 12,50 € · Mittagessen" (spending) or "Wasser: 0,5 l · Mo, 16. Nov.".
    private static func entryLine(_ entry: MeasureEntry, measure: MeasureDefinition?) -> TrashLine {
        let name: String = measure?.title ?? entry.code
        let day: String = dayLabel(entry.dayKey)
        if measure?.record?.isExpense ?? false {
            let amount: String = Format.euro(entry.value ?? 0)
            let what: String = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let title: String = what.isEmpty ? "\(name): \(amount)" : "\(name): \(amount) · \(what)"
            return TrashLine(title: title, subtitle: day)
        }
        let unit: String = measure?.unit ?? ""
        let value: String = entry.value.map { Format.measure($0, unit: unit) } ?? entry.text
        return TrashLine(title: "\(name): \(value) · \(day)", subtitle: "")
    }

    private func reload() {
        let store = app.store
        let current = store.trash()
        var titles: [String: String] = [:]
        for category in store.liveCategories() { titles[category.key] = category.title }
        var measuresByWeek: [WeekKey: [MeasureDefinition]] = [:]
        var lines: [UUID: TrashLine] = [:]
        for entry in current.entries {
            var measure: MeasureDefinition?
            if let day = DayKey(entry.dayKey) {
                if measuresByWeek[day.week] == nil { measuresByWeek[day.week] = store.measures(day.week) }
                measure = measuresByWeek[day.week]?.first { $0.code == entry.code }
            }
            lines[entry.uuid] = Self.entryLine(entry, measure: measure)
        }
        categoryTitles = titles
        entryLines = lines
        trash = current
    }
}

/// Weeks replaced by an import (U15): hidden from every screen and statistic, restorable.
struct ArchiveView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \WeekArchive.archivedAt, order: .reverse) private var archives: [WeekArchive]
    @State private var restoring: WeekArchive?
    @State private var deleting: WeekArchive?

    var body: some View {
        List {
            ForEach(archives) { archive in
                VStack(alignment: .leading, spacing: 3) {
                    Text((archive.week?.label ?? archive.weekKey) + (archive.title.isEmpty ? "" : " · \(archive.title)"))
                        .font(.body.weight(.medium))
                    Text(ArchiveView.detail(archive))
                        .font(Font.thaliaCaption)
                        .foregroundStyle(.secondary)
                }
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    Button("Wiederherstellen", systemImage: "arrow.uturn.backward") { restoring = archive }
                        .tint(Color.accentFill)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    // Asks first (R19); no destructive role, so the row stays until the answer.
                    Button("Löschen", systemImage: "trash") { deleting = archive }
                        .tint(.red)
                }
                .contextMenu {
                    Button("Wiederherstellen", systemImage: "arrow.uturn.backward") { restoring = archive }
                    Button("Endgültig löschen", systemImage: "trash", role: .destructive) { deleting = archive }
                }
            }
        }
        .confirmationDialog("Endgültig löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { archive in
            Button("Löschen", role: .destructive) {
                app.store.delete(archive)
                deleting = nil
            }
        } message: { _ in
            Text("Das lässt sich nicht widerrufen.")
        }
        .overlay {
            if archives.isEmpty {
                ContentUnavailableView("Kein Archiv", systemImage: "archivebox",
                                       description: Text("Importierst du eine Woche neu, landet der alte Plan mit seinen Markierungen und Werten hier – wiederherstellbar."))
            }
        }
        .confirmationDialog("Woche wiederherstellen?", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
                            titleVisibility: .visible, presenting: restoring) { archive in
            Button("Wiederherstellen") {
                let result = app.store.restore(archive)
                app.scheduleReminders()
                app.toasts.show("\(archive.week?.label ?? "Woche") wiederhergestellt · \(result.summary)", symbol: "arrow.uturn.backward")
            }
        } message: { _ in
            // v9: a complete restore ("Archivdaten ersetzen") archives more than the plan.
            Text("Was die Woche jetzt hat, kommt dafür ins Archiv.")
        }
        .navigationTitle("Archiv")
        .inlineNavigationTitle()
    }

    /// "24 Punkte · 96 Markierungen · archiviert …"; v9: a week without items "ohne Punkte · …".
    static func detail(_ archive: WeekArchive) -> String {
        // v17: German dates on any device language ("16. Dez. 2026, 20:00", not "Dec 16, 2026 at 8:00 PM").
        let date: String = "archiviert " + archive.archivedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened,
                                                                                         locale: Locale(identifier: "de_AT")))
        guard archive.itemCount > 0 || archive.markCount > 0 else { return "ohne Punkte · " + date }
        return "\(archive.itemCount) Punkte · \(archive.markCount) Markierungen · " + date
    }
}

/// What was changed in the app this week – the next planning prompt lists it (U14).
struct PlanChangesView: View {
    let week: WeekKey
    @Environment(AppModel.self) private var app
    @Query private var changes: [PlanChange]

    init(week: WeekKey) {
        self.week = week
        let key = week.string
        _changes = Query(filter: #Predicate<PlanChange> { $0.weekKey == key }, sort: \PlanChange.createdAt)
    }

    var body: some View {
        List {
            Section {
                ForEach(changes) { change in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(change.targetRaw) \(change.kindRaw): \(change.title)")
                            .font(.body.weight(.medium))
                        if !change.detail.isEmpty {
                            Text(change.detail)
                                .font(Font.thaliaCaption)
                                .foregroundStyle(.secondary)
                        }
                        Toggle("Auch in den nächsten Wochen", isOn: Binding(get: { change.carryOver },
                                                                            set: { app.store.setCarryOver(change, $0) }))
                            .font(Font.thaliaCaption)
                    }
                }
            } footer: {
                // v13 (S1): one line, the rest on "Mehr".
                InfoNote("Der Planungs-Prompt nennt jede Änderung.",
                         detail: "Der Planungs-Prompt für \(week.adding(weeks: 1).label) nennt jede Änderung – mit dem Hinweis, ob sie dauerhaft übernommen werden soll.")
            }
        }
        .overlay {
            if changes.isEmpty {
                ContentUnavailableView("Keine Änderungen", systemImage: "pencil.and.list.clipboard",
                                       description: Text("Punkte und Messwerte, die du in \(week.label) hinzufügst, änderst oder löschst, erscheinen hier."))
            }
        }
        .navigationTitle("Änderungen \(week.label)")
        .inlineNavigationTitle()
    }
}
