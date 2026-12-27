#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 (A1): Thalia's side of the AI kit – the app name, the consent version, what goes to Anthropic and what never
// does (the consent sheet and Settings → KI (Claude) show these lists), the settings page's name for links, and the
// Apple Health switch of the AI path. The kit's app-side files sit next to this one (AIService, AIKeychain, …), copied
// from the handbook kit v1.2 and adapted: delete them when Vendor/BinisoftKit is synced to v1.2.
//
// The integration (AppModel, Settings, the Mac's settings window) is described in AIService.swift ("Integration").

/// Thalia's settings for the AI features.
enum ThaliaAI {
    /// The name in texts ("KI in Thalia nutzen?") and the usage file's folder.
    static let appName = AppInfo.name

    /// The version of what Thalia sends – raise it when Thalia starts sending something new; everyone is asked again.
    /// Kv13: 2 – „Thalia fragen“ sends the person's chat messages.
    static let consentVersion = 2

    /// The page's title in Einstellungen and on the Mac's settings tab.
    static let settingsTitle = "KI (Claude)"

    /// The page in links: `thalia://settings/ki` (`AppModel.openAISettings()`).
    static let settingsPage = "ki"

    /// The SF Symbol of the page.
    static let settingsSymbol = "sparkles"

    /// What is sent to Anthropic (the consent sheet, "Was gesendet wird") – everything the planning prompt
    /// (`PlanPrompt.text`, the week report) and the document check (`aiStructureText`) carry. Kv13: „Thalia fragen“
    /// sends the same structure, this and the last week's reports and the scores with the person's messages;
    /// „Thalia-Analyse“ the goal review and the last closed week's report.
    static let sent: [String] = [
        "Deine Jahresziele mit Kategorien, Messwerten und Ergebnissen",
        "Der Plan der Vorwoche (beim Prüfen: dieser Woche) mit Markierungen, Werten, Power-Hours (woran du gearbeitet hast) und Notizen, dazu die Wertungen der letzten Wochen",
        "Deine Planbasis und Zeitraum-Regeln",
        "Die Namen der verbundenen Apps und ihrer Quellen",
        "Dein Rückblick und die Rückmeldung einer nahestehenden Person (frag sie vorher)",
        "Deine Angaben für die kommende Woche",
        "Dokumente, die du zum Prüfen auswählst",
        "Deine Nachrichten im Chat „Thalia fragen“",
    ]

    /// What is never sent. The lists show in places without the Health switch (the consent sheet of an AI screen,
    /// "Was gesendet wird"), so the line names where it is.
    static let notSent: [String] = [
        "Apple-Health-Werte (außer du schaltest sie unter Einstellungen → \(settingsTitle) ein)",
        "Fotos",
        "Dein Schlüssel an irgendwen außer Anthropic",
    ]

    /// UserDefaults key of „Apple-Health-Werte mitsenden" (off by default) – the same key Core's prompts use.
    static let includeHealthKey = ThaliaAIPrompts.includeHealthKey

    /// Whether the AI path sends Apple Health values (`TrackerStore.aiWeekQuestion(… includeHealth:)`).
    static var includesHealth: Bool {
        UserDefaults.standard.bool(forKey: includeHealthKey)
    }

    /// Anthropic's privacy policy (the consent sheet links it).
    static let privacyPolicy = URL(string: "https://www.anthropic.com/legal/privacy")!
}

extension AppModel {
    /// Opens Einstellungen → KI (Claude): on iPhone and iPad the settings page, on the Mac the settings window's tab –
    /// through the same route as `thalia://settings/ki` (an open sheet with unsaved input stays, as for every link).
    func openAISettings() {
        route("settings:" + ThaliaAI.settingsPage)
    }
}
#endif
