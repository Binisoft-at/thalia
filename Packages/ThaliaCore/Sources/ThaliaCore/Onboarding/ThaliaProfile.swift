import Foundation

// Kv12 wave 2 – how a person tracks (spec "Core" 1). One synced JSON record `profile.main` (`SettingRecord`, no schema
// change): which categories count as work, power-hours on or off and how long one is, the goal whose categories get the
// automatic "Ausgaben" measure, how the next weeks get planned and which chat app the prompt goes to.
//
// Without the record (the owner's data, any store that has goals already) everything behaves exactly as before – the
// "legacy profile": work = the categories of goal 3 except 3.1 (`WeekData.workCategories`), power-hours on with 50
// minutes, spending under goal 8, planning by prompt, the chat app ChatGPT. Every call site asks `TrackingRules`, which is
// built from the record (nil → legacy), so there is one answer everywhere.

/// The tracking profile (`profile.main`).
public struct ThaliaProfile: SettingRecord, Equatable {
    public static let prefix = SettingKeys.profile
    public static let fieldNames: Set<String> = ["id", "name", "origin", "workCategoryKeys", "legacyWork", "usesPowerHours", "powerHourMinutes",
                                                 "spendingGoalKey", "planningMethod", "chatTarget", "chatName", "chatURL", "createdAt",
                                                 "modifiedAt", "deletedAt"]

    /// The only id: there is one profile per person (their iCloud).
    public static let mainID = "main"
    /// "profile.main"
    public static var mainKey: String { prefix + mainID }

    /// The minutes of one power-hour a profile may set; anything else reads as `PowerHour.minutes` (50).
    public static let powerHourMinuteRange: ClosedRange<Int> = 10...180

    /// Where the record was first written – kept on every later save.
    public enum Origin: String, CaseIterable, Codable, Sendable {
        /// "Thalia einrichten" (a new person).
        case onboarding
        /// Einstellungen → "Mein Tracking", starting from the legacy values (the owner): texts, the prompt and the template
        /// structure stay as before (`TrackingRules.isLegacy`); only the values the person changes count.
        case settings
    }

    /// How the next weeks get planned.
    public enum PlanningMethod: String, CaseIterable, Codable, Sendable {
        /// "Mit Thalia (Claude, eigener Schlüssel)" – the AI planning of wave 1.
        case ai = "ki"
        /// "Prompt kopieren und in einer Chat-App einfügen" – today's way.
        case prompt
        /// "Selbst eintragen".
        case manual = "manuell"

        public init(token: String) {
            switch token.trimmingCharacters(in: .whitespaces).lowercased() {
            case "ki", "ai", "claude", "thalia": self = .ai
            case "manuell", "manual", "selbst", "hand": self = .manual
            default: self = .prompt
            }
        }

        /// "Mit Thalia (Claude)", "Prompt für eine Chat-App", "Selbst eintragen".
        public var label: String {
            switch self {
            case .ai: "Mit Thalia (Claude)"
            case .prompt: "Prompt für eine Chat-App"
            case .manual: "Selbst eintragen"
            }
        }
    }

    /// The chat app the copied prompt goes to.
    public enum ChatTarget: String, CaseIterable, Codable, Sendable {
        case chatGPT = "chatgpt"
        case claude
        /// Own name and link (`chatName`, `chatURL`).
        case other = "andere"

        public init(token: String) {
            switch token.trimmingCharacters(in: .whitespaces).lowercased() {
            case "claude": self = .claude
            case "andere", "other", "eigene": self = .other
            default: self = .chatGPT
            }
        }

        /// "ChatGPT", "Claude", "Andere".
        public var label: String {
            switch self {
            case .chatGPT: "ChatGPT"
            case .claude: "Claude"
            case .other: "Andere"
            }
        }

        /// The app's web address; nil for `other` (the person's own link).
        public var defaultURL: URL? {
            switch self {
            case .chatGPT: URL(string: "https://chatgpt.com")
            case .claude: URL(string: "https://claude.ai")
            case .other: nil
            }
        }
    }

    public var id: String
    /// The display name ("Sam"); nil = none given.
    public var name: String?
    /// "onboarding" | "settings" as stored (one from a newer build is kept and reads as `onboarding`).
    public var originText: String
    /// The categories whose items and power-hours count as work (only on work days). Setting it ends `legacyWorkRule`
    /// (the person chose the categories themselves).
    public var workCategoryKeys: [String] {
        didSet { legacyWorkRule = false }
    }
    /// Work follows the legacy rule – the categories of goal 3 except 3.1, also ones added later – instead of
    /// `workCategoryKeys` (`ThaliaProfile.legacy`, a profile saved in Einstellungen without touching the work choice).
    public var legacyWorkRule: Bool
    /// Work is counted in power-hours (the PH sheet, menu and chips); off: no PH in the app's own screens.
    public var usesPowerHours: Bool
    /// Minutes of one power-hour as stored (`TrackingRules.powerHourMinutes` reads it safely).
    public var powerHourMinutes: Int
    /// The goal whose first category gets the automatic "Ausgaben" measure; nil = no spending tracking.
    public var spendingGoalKey: String?
    /// "ki" | "prompt" | "manuell" as stored.
    public var planningMethodText: String
    /// "chatgpt" | "claude" | "andere" as stored.
    public var chatTargetText: String
    /// The chat app's name for `andere` ("Mein Chat").
    public var chatName: String
    /// Its link for `andere` – only an https address counts (`TrackingRules.chat`).
    public var chatURL: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var deletedAt: Date?
    public var unknown: [String: JSONValue]

    public init(id: String = ThaliaProfile.mainID, name: String? = nil, origin: Origin = .onboarding, workCategoryKeys: [String] = [],
                legacyWorkRule: Bool = false, usesPowerHours: Bool = true, powerHourMinutes: Int = PowerHour.minutes,
                spendingGoalKey: String? = nil, planningMethod: PlanningMethod = .prompt, chatTarget: ChatTarget = .chatGPT,
                chatName: String = "", chatURL: String = "", createdAt: Date = Date(), modifiedAt: Date? = nil, deletedAt: Date? = nil) {
        self.id = id
        self.name = name
        originText = origin.rawValue
        self.workCategoryKeys = workCategoryKeys
        self.legacyWorkRule = legacyWorkRule
        self.usesPowerHours = usesPowerHours
        self.powerHourMinutes = powerHourMinutes
        self.spendingGoalKey = spendingGoalKey
        planningMethodText = planningMethod.rawValue
        chatTargetText = chatTarget.rawValue
        self.chatName = chatName
        self.chatURL = chatURL
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
        self.deletedAt = deletedAt
        unknown = [:]
    }

    public init(fields object: [String: JSONValue]) {
        let f = RecordFields(object)
        id = f.text("id")
        name = f.optional("name")
        originText = f.optional("origin")?.lowercased() ?? Origin.onboarding.rawValue
        var keys: [String] = []
        for value in object["workCategoryKeys"]?.arrayValue ?? [] {
            guard let key = value.stringValue?.trimmingCharacters(in: .whitespaces), !key.isEmpty, !keys.contains(key) else { continue }
            keys.append(key)
        }
        workCategoryKeys = keys
        legacyWorkRule = f.bool("legacyWork") ?? false
        usesPowerHours = f.bool("usesPowerHours") ?? true
        powerHourMinutes = f.number("powerHourMinutes").flatMap { abs($0) < 1e6 ? Int($0.rounded()) : nil } ?? PowerHour.minutes
        spendingGoalKey = f.optional("spendingGoalKey")
        planningMethodText = f.optional("planningMethod")?.lowercased() ?? PlanningMethod.prompt.rawValue
        chatTargetText = f.optional("chatTarget")?.lowercased() ?? ChatTarget.chatGPT.rawValue
        chatName = f.text("chatName")
        chatURL = f.text("chatURL")
        createdAt = f.date("createdAt") ?? f.date("modifiedAt") ?? Date(timeIntervalSince1970: 0)
        modifiedAt = f.date("modifiedAt") ?? createdAt
        deletedAt = f.date("deletedAt")
        unknown = ThaliaProfile.unknownFields(in: object)
    }

    public var fields: [String: JSONValue] {
        var w = FieldWriter()
        w.set("id", id)
        w.set("name", name)
        w.set("origin", originText)
        w.object["workCategoryKeys"] = .array(workCategoryKeys.map { JSONValue.string($0) })
        if legacyWorkRule { w.set("legacyWork", true) }
        w.set("usesPowerHours", usesPowerHours)
        w.set("powerHourMinutes", Double(powerHourMinutes))
        w.set("spendingGoalKey", spendingGoalKey)
        w.set("planningMethod", planningMethodText)
        w.set("chatTarget", chatTargetText)
        w.set("chatName", chatName)
        w.set("chatURL", chatURL)
        w.set("createdAt", createdAt)
        w.set("modifiedAt", modifiedAt)
        w.set("deletedAt", deletedAt)
        return w.object
    }

    public init(from decoder: Decoder) throws { try self.init(settingFrom: decoder) }
    public func encode(to encoder: Encoder) throws { try encodeSetting(to: encoder) }

    /// Where it was first written (an unknown origin counts as `onboarding`).
    public var origin: Origin {
        get { Origin(rawValue: originText) ?? .onboarding }
        set { originText = newValue.rawValue }
    }

    public var planningMethod: PlanningMethod {
        get { PlanningMethod(token: planningMethodText) }
        set { planningMethodText = newValue.rawValue }
    }

    public var chatTarget: ChatTarget {
        get { ChatTarget(token: chatTargetText) }
        set { chatTargetText = newValue.rawValue }
    }

    /// Today's behaviour as a record – what Einstellungen → "Mein Tracking" shows and saves for the owner: work by the
    /// legacy rule (goal 3 except 3.1), power-hours on with 50 minutes, spending under goal 8, planning by prompt,
    /// ChatGPT. Origin `settings`, stamps of 1970 (a real record from iCloud wins).
    public static let legacy = ThaliaProfile(origin: .settings, legacyWorkRule: true, usesPowerHours: true, powerHourMinutes: PowerHour.minutes,
                                             spendingGoalKey: TrackingRules.legacySpendingGoalKey, planningMethod: .prompt, chatTarget: .chatGPT,
                                             createdAt: Date(timeIntervalSince1970: 0))

    /// The profile among stored settings: the newest copy of `profile.main`, nil when there is none or it is in the trash.
    public static func current(in settings: [StoredSetting]) -> ThaliaProfile? {
        SettingRecords.decode(ThaliaProfile.self, from: settings.filter { $0.key == mainKey }).first
    }
}

/// The chat app the copied prompt goes to: its name in texts ("ChatGPT öffnen") and its link.
public struct ChatApp: Equatable, Sendable {
    public var target: ThaliaProfile.ChatTarget
    /// "ChatGPT", "Claude", the own name – "Chat-App" when an own one has none.
    public var name: String
    /// Where "… öffnen" goes; nil when an own app has no https link (then no link is shown).
    public var url: URL?

    public init(target: ThaliaProfile.ChatTarget, name: String, url: URL?) {
        self.target = target
        self.name = name
        self.url = url
    }

    /// Today's: "ChatGPT", https://chatgpt.com.
    public static let legacy = ChatApp(target: .chatGPT, name: "ChatGPT", url: ThaliaProfile.ChatTarget.chatGPT.defaultURL)

    /// The name of an own app without one.
    public static let fallbackName = "Chat-App"

    /// "ChatGPT öffnen"
    public var openTitle: String { "\(name) öffnen" }

    /// An https address with a host ("https://chat.example.org"); nil for anything else (http, a bare word, javascript:).
    public static func safeURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("https://"), !trimmed.contains(" "), let url = URL(string: trimmed),
              url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}

/// The one answer to "what counts as work, are there power-hours, where does spending go, which chat app" – built from
/// the profile record (nil → the legacy profile, exactly today's behaviour). The store keeps one cached copy.
public struct TrackingRules: Equatable, Sendable {
    /// The goal whose categories count as work under the legacy rule ("3"), without its morning routine ("3.1").
    public static let legacyWorkGoalKey = "3"
    public static let legacyNonWorkCategoryKey = "3.1"
    /// The spending goal of the legacy profile.
    public static let legacySpendingGoalKey = "8"

    /// The stored profile (nil: none, or it is in the trash).
    public let profile: ThaliaProfile?

    /// A profile in the trash counts as none.
    public init(profile: ThaliaProfile?) {
        self.profile = profile?.deletedAt == nil ? profile : nil
    }

    /// From the stored settings (the newest `profile.main`).
    public init(settings: [StoredSetting]) {
        self.init(profile: ThaliaProfile.current(in: settings))
    }

    /// No record: today's behaviour everywhere.
    public static let legacy = TrackingRules(profile: nil)

    /// The values that count: the record's, else the legacy profile's.
    var values: ThaliaProfile { profile ?? .legacy }

    /// A profile record exists.
    public var hasProfile: Bool { profile != nil }

    /// The owner's way: no record, or one saved in Einstellungen from the legacy values (origin `settings`). Texts, the
    /// prompt, the tour's practice data and "Meine Struktur einrichten" stay exactly as before; the values below still come
    /// from the record. A profile from "Thalia einrichten" (origin `onboarding`) is not legacy.
    public var isLegacy: Bool { profile.map { $0.origin == .settings } ?? true }

    /// Work follows the legacy rule (goal 3 except 3.1) rather than a chosen list.
    public var usesLegacyWorkRule: Bool { values.legacyWorkRule }

    public var usesPowerHours: Bool { values.usesPowerHours }

    /// Minutes of one power-hour: the profile's within 10…180, else 50 (`PowerHour.minutes`).
    public var powerHourMinutes: Int {
        let minutes = values.powerHourMinutes
        return ThaliaProfile.powerHourMinuteRange.contains(minutes) ? minutes : PowerHour.minutes
    }

    /// Real minutes of some power-hours (12 PH → 600 min at 50 minutes).
    public func minutes(powerHours: Double) -> Double { powerHours * Double(powerHourMinutes) }

    /// The goal that gets the automatic "Ausgaben" measure; nil = no spending tracking.
    public var spendingGoalKey: String? { values.spendingGoalKey }

    public var planningMethod: ThaliaProfile.PlanningMethod { values.planningMethod }

    /// The person's name, if they gave one.
    public var name: String? { profile?.name }

    /// The chat app: legacy "ChatGPT" + today's link; Claude; an own one with its name ("Chat-App" without) and its link
    /// when it is https.
    public var chat: ChatApp {
        let profile = values
        switch profile.chatTarget {
        case .chatGPT: return .legacy
        case .claude: return ChatApp(target: .claude, name: "Claude", url: ThaliaProfile.ChatTarget.claude.defaultURL)
        case .other:
            let name = profile.chatName.trimmingCharacters(in: .whitespacesAndNewlines)
            return ChatApp(target: .other, name: name.isEmpty ? ChatApp.fallbackName : name, url: ChatApp.safeURL(profile.chatURL))
        }
    }

    // MARK: Work

    /// The category counts as work (its items only on work days, its blocks in power-hours): legacy goal 3 except 3.1,
    /// else the chosen categories.
    public func isWork(categoryKey: String, goalKey: String) -> Bool {
        if usesLegacyWorkRule {
            return goalKey == TrackingRules.legacyWorkGoalKey && categoryKey != TrackingRules.legacyNonWorkCategoryKey
        }
        return values.workCategoryKeys.contains(categoryKey)
    }

    public func isWork(_ category: CategoryRecord) -> Bool { isWork(categoryKey: category.key, goalKey: category.goalKey) }

    /// The work categories among `categories` (legacy: exactly the old `goalKey == "3" && key != "3.1"`).
    public func workCategoryKeys(_ categories: [CategoryRecord]) -> Set<String> {
        Set(categories.filter { isWork($0) }.map(\.key))
    }

    /// `WeekData.workCategories` with this profile: without any explicit day rule in the week's items (`items` are the
    /// week's), the work categories; with one, none (the plan says it item by item). Legacy: identical to today.
    public func workCategories(items: [ItemRecord], categories: [CategoryRecord]) -> Set<String> {
        let explicit = items.contains { $0.dayRule != .auto }
        return explicit ? [] : workCategoryKeys(categories)
    }

    /// The power-hours entry under a category ("Power-Hours mit Ergebnis und nächstem Schritt"): legacy under every
    /// category of goal 3 (as today, 3.1 included); else under work categories – never when power-hours are off.
    public func offersPowerHours(categoryKey: String, goalKey: String) -> Bool {
        guard usesPowerHours else { return false }
        if usesLegacyWorkRule { return goalKey == TrackingRules.legacyWorkGoalKey }
        return values.workCategoryKeys.contains(categoryKey)
    }

    // MARK: Spending

    /// The category that gets the automatic "Ausgaben" measure: the first (by number) of the spending goal – legacy
    /// the first of goal 8, as `expenseMeasure(create:)` picks it today; nil without a spending goal or its categories.
    public func spendingCategoryKey(_ categories: [CategoryRecord]) -> String? {
        guard let goal = spendingGoalKey else { return nil }
        return categories.filter { $0.goalKey == goal }
            .sorted { CategoryRecord.sortKey($0.key).lexicographicallyPrecedes(CategoryRecord.sortKey($1.key)) }
            .first?.key
    }
}
