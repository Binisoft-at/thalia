#if os(macOS)
import SwiftUI
import SwiftData
import AppKit
import BinisoftKit
import ThaliaCore

/// v18: the tabs of the Mac's settings window. The raw value is what `@AppStorage(MacSettingsTab.storageKey)` keeps, so a
/// menu command („Hilfe → Tastaturkürzel“) or the sync line can pick the tab before it opens the window – an open window
/// switches right away.
enum MacSettingsTab: String, CaseIterable {
    case general = "allgemein"
    case reminders = "erinnerungen"
    case goals = "ziele"
    case apps = "apps"
    /// Kv12: „KI (Claude)“ – also the page of `thalia://settings/ki`.
    case ai = "ki"
    case data = "daten"
    case help = "hilfe"

    static let storageKey = "settings.mac.tab"

    /// The tab the settings window shows next – call before `openSettings()`.
    static func select(_ tab: MacSettingsTab) {
        UserDefaults.standard.set(tab.rawValue, forKey: storageKey)
    }
}

/// v18: Einstellungen on the Mac – a settings window with toolbar tabs instead of the iPhone's one long list. The tabs
/// reuse the sections of `SettingsView` (iPhone, iPad and the Mac's sheet keep that list); each tab has its own
/// NavigationStack, so Sicherungen, Import, Archiv, Papierkorb and Protokoll still open inside it (R24).
struct MacSettingsView: View {
    /// False for the CI screenshot `settings-window`, which shows the tabs inside the main window.
    var inSettingsWindow = true
    @Environment(\.openWindow) private var openWindow
    @AppStorage(MacSettingsTab.storageKey) private var tab: MacSettingsTab = .general

    init(inSettingsWindow: Bool = true) {
        self.inSettingsWindow = inSettingsWindow
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Allgemein", systemImage: "gearshape", value: MacSettingsTab.general) {
                MacSettingsGeneralTab()
            }
            Tab("Erinnerungen", systemImage: "bell", value: MacSettingsTab.reminders) {
                NavigationStack {
                    RemindersSettingsView()
                }
            }
            Tab("Ziele", systemImage: "target", value: MacSettingsTab.goals) {
                NavigationStack {
                    GoalYearSettingsView(showsSharingLink: true)
                }
            }
            // Kv12: „Apps“ – with seven tabs „Verbundene Apps“ pushed the bar into its overflow menu (the page inside
            // keeps the full title).
            Tab("Apps", systemImage: "arrow.left.arrow.right", value: MacSettingsTab.apps) {
                NavigationStack {
                    ConnectedAppsView()
                }
            }
            // Kv12: the key, the model, the consent and what is sent.
            Tab(ThaliaAI.settingsTitle, systemImage: ThaliaAI.settingsSymbol, value: MacSettingsTab.ai) {
                NavigationStack {
                    ThaliaAISettingsPage()
                }
            }
            Tab("Daten", systemImage: "externaldrive", value: MacSettingsTab.data) {
                MacSettingsDataTab()
            }
            Tab("Hilfe", systemImage: "questionmark.circle", value: MacSettingsTab.help) {
                MacSettingsHelpTab(inSettingsWindow: inSettingsWindow)
            }
        }
        .frame(width: MacSettingsView.width)
        .onAppear(perform: appeared)
    }

    /// The window's width – the same for every tab, like the system's settings windows.
    static let width: CGFloat = 620

    private func appeared() {
        // v11 P4.2: the Settings window stays when the main window was closed – a reminder or a Shortcut tapped
        // meanwhile opens the main window through this `openWindow`.
        if inSettingsWindow { MainWindow.remember(openWindow) }
    }
}

/// „Allgemein“: Darstellung with the paper background and the menu bar, Erfassen, Siri und Kurzbefehle, Über.
private struct MacSettingsGeneralTab: View {
    @Environment(AppModel.self) private var app
    /// v18: Theo delivers the power-hours, Finn the spending (this week) – read in `.task`, as `SettingsView` does.
    @State private var sources = SettingsCaptureSources()

    var body: some View {
        NavigationStack {
            Form {
                SettingsAppearanceSection()
                SettingsCaptureSection(showsLinks: false)
                SettingsSiriSection(workFromApps: sources.workFromApps, spendingInFinn: sources.spendingInFinn)
                SettingsAboutSection()
            }
            .formStyle(.grouped)
            .navigationTitle("Allgemein")
        }
        .task { sources = SettingsCaptureSources.load(app) }
    }
}

/// „Daten“: iCloud und Daten with the devices, Deine Daten, Diagnose.
private struct MacSettingsDataTab: View {
    var body: some View {
        NavigationStack {
            Form {
                ThaliaSyncSection()
                SettingsDataSection()
                SettingsDiagnosisSection()
                // Kv14: „Testnotizen“ in this tab (the window keeps its seven tabs).
                SettingsTestNotesSection()
            }
            .formStyle(.grouped)
            .navigationTitle("Daten")
        }
    }
}

/// „Hilfe“: the tour, every explanation and the keyboard shortcuts of the menus.
private struct MacSettingsHelpTab: View {
    let inSettingsWindow: Bool

    var body: some View {
        NavigationStack {
            Form {
                SettingsHelpSection(inSettingsWindow: inSettingsWindow, showsExplainerLink: false)
                HelpListSections()
                Section {
                    KeyboardShortcutsList()
                        .padding(.vertical, Space.xs)
                } header: {
                    SectionHeader("Tastaturkürzel")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Hilfe")
        }
    }
}
#endif
