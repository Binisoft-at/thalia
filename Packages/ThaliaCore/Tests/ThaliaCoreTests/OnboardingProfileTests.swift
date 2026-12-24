import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 2 (Core 1): the tracking profile `profile.main` and the resolver `TrackingRules` – without a record (and with
// the legacy record) exactly today's rules; a profile from the onboarding with its own work, power-hours, spending and
// chat app. Neutral sample data only.

enum OnbCoreProfileFixture {
    static let stamp = Date(timeIntervalSince1970: 1_798_000_000)
    static let later = Date(timeIntervalSince1970: 1_798_100_000)
    static let week = WeekKey(year: 2026, week: 52)

    /// A neutral structure: goal 2 with work categories, goal 4 with several categories for the spending choice.
    static let categories = [
        CategoryRecord(key: "1.1", goalKey: "1", title: "Training"),
        CategoryRecord(key: "2.1", goalKey: "2", title: "Fokus"),
        CategoryRecord(key: "2.2", goalKey: "2", title: "Weiterbildung"),
        CategoryRecord(key: "4.10", goalKey: "4", title: "Sparen"),
        CategoryRecord(key: "4.2", goalKey: "4", title: "Überblick"),
        CategoryRecord(key: "4.1", goalKey: "4", title: "Ausgaben"),
    ]

    static func onboarded(work: [String] = ["2.1"], powerHours: Bool = false, minutes: Int = 45, spending: String? = "4") -> ThaliaProfile {
        ThaliaProfile(name: "Sam", origin: .onboarding, workCategoryKeys: work, usesPowerHours: powerHours, powerHourMinutes: minutes,
                      spendingGoalKey: spending, planningMethod: .ai, chatTarget: .claude, createdAt: stamp)
    }
}

@Suite("Kv12 wave 2: profile record and tracking rules")
struct OnbCoreProfileTests {
    @Test func prefixIsBackedUpButNeverAWeek() {
        #expect(SettingKeys.profile == "profile." && ThaliaProfile.prefix == "profile.")
        #expect(SettingKeys.all.contains(SettingKeys.profile) && SettingKeys.records.contains(SettingKeys.profile))
        #expect(ThaliaProfile.mainKey == "profile.main")
        let profile = OnbCoreProfileFixture.onboarded()
        #expect(profile.settingKey == "profile.main")
        #expect(SettingKeys.isV10(profile.settingKey) && PlanCSV.isBackupSetting(profile.settingKey))
        // Saving it never scores a week anew.
        #expect(SettingKeys.week(of: profile.settingKey) == nil && SettingKeys.day(of: profile.settingKey) == nil)
        // The new prefix takes no key of another kind.
        for prefix in SettingKeys.all where prefix != SettingKeys.profile {
            #expect(!prefix.hasPrefix(SettingKeys.profile) && !SettingKeys.profile.hasPrefix(prefix), "\(prefix)")
        }
    }

    @Test func withoutARecordTheRulesAreTodays() {
        let rules = TrackingRules(profile: nil)
        #expect(rules == TrackingRules.legacy)
        #expect(rules.isLegacy && !rules.hasProfile && rules.usesLegacyWorkRule && rules.name == nil)
        // Work: goal 3 except its morning routine 3.1 – exactly `WeekData.workCategories`.
        let template = Template.week(OnbCoreProfileFixture.week)
        let old = Set(Template.categories.filter { $0.goalKey == "3" && $0.key != "3.1" }.map(\.key))
        #expect(rules.workCategoryKeys(Template.categories) == old && old == ["3.2", "3.3", "3.4", "3.5"])
        #expect(rules.workCategories(items: template.items, categories: Template.categories)
            == WeekData.workCategories(items: template.items, categories: Template.categories))
        for category in Template.categories {
            #expect(rules.isWork(category) == (category.goalKey == "3" && category.key != "3.1"), "\(category.key)")
        }
        // An explicit day rule in the week: the plan says it item by item – no work categories, as today.
        var explicit = template.items
        explicit[0].dayRule = .always
        #expect(rules.workCategories(items: explicit, categories: Template.categories).isEmpty)
        #expect(WeekData.workCategories(items: explicit, categories: Template.categories).isEmpty)
        // Power-hours of 50 minutes, the menu under every category of goal 3.
        #expect(rules.usesPowerHours && rules.powerHourMinutes == PowerHour.minutes && rules.powerHourMinutes == 50)
        #expect(rules.minutes(powerHours: 12) == PowerHour.minutes(12))
        #expect(rules.offersPowerHours(categoryKey: "3.1", goalKey: "3") && rules.offersPowerHours(categoryKey: "3.4", goalKey: "3"))
        #expect(!rules.offersPowerHours(categoryKey: "1.1", goalKey: "1"))
        // Spending under goal 8, planning by prompt, ChatGPT with today's link.
        #expect(rules.spendingGoalKey == "8" && rules.spendingCategoryKey(Template.categories) == "8")
        #expect(rules.planningMethod == .prompt)
        #expect(rules.chat == ChatApp.legacy && rules.chat.name == "ChatGPT" && rules.chat.url?.absoluteString == "https://chatgpt.com")
        #expect(rules.chat.openTitle == "ChatGPT öffnen")
    }

    @Test func theLegacyRecordBehavesLikeNoRecord() throws {
        let saved = ThaliaProfile.legacy.touched(now: OnbCoreProfileFixture.stamp)
        let rules = TrackingRules(profile: saved)
        #expect(rules.hasProfile && rules.isLegacy && rules.usesLegacyWorkRule)
        let none = TrackingRules.legacy
        #expect(rules.workCategoryKeys(Template.categories) == none.workCategoryKeys(Template.categories))
        #expect(rules.usesPowerHours == none.usesPowerHours && rules.powerHourMinutes == none.powerHourMinutes)
        #expect(rules.spendingGoalKey == none.spendingGoalKey && rules.planningMethod == none.planningMethod && rules.chat == none.chat)
        for category in Template.categories {
            #expect(rules.offersPowerHours(categoryKey: category.key, goalKey: category.goalKey)
                == none.offersPowerHours(categoryKey: category.key, goalKey: category.goalKey), "\(category.key)")
        }
        // Through its JSON it stays the same – the legacy rule included.
        let read = try #require(ThaliaProfile(settingValue: saved.settingValue, key: ThaliaProfile.mainKey))
        #expect(read == saved && read.legacyWorkRule && read.origin == .settings && read.id == ThaliaProfile.mainID)
        // Choosing the work categories ends the legacy rule; a later category of goal 3 is then no work.
        var edited = read
        edited.workCategoryKeys = ["3.2", "3.4"]
        #expect(!edited.legacyWorkRule)
        let editedRules = TrackingRules(profile: edited)
        #expect(editedRules.isLegacy, "still the owner's texts and prompt")
        #expect(editedRules.workCategoryKeys(Template.categories) == ["3.2", "3.4"])
        #expect(!editedRules.isWork(categoryKey: "3.6", goalKey: "3"))
        #expect(!editedRules.offersPowerHours(categoryKey: "3.1", goalKey: "3") && editedRules.offersPowerHours(categoryKey: "3.2", goalKey: "3"))
        // Other edits keep it.
        var other = read
        other.usesPowerHours = false
        other.chatTarget = .claude
        #expect(other.legacyWorkRule && !TrackingRules(profile: other).usesPowerHours && TrackingRules(profile: other).chat.name == "Claude")
    }

    @Test func aProfileFromTheOnboardingHasItsOwnRules() {
        let rules = TrackingRules(profile: OnbCoreProfileFixture.onboarded())
        #expect(rules.hasProfile && !rules.isLegacy && !rules.usesLegacyWorkRule && rules.name == "Sam")
        #expect(rules.isWork(categoryKey: "2.1", goalKey: "2") && !rules.isWork(categoryKey: "2.2", goalKey: "2"))
        #expect(!rules.isWork(categoryKey: "3.2", goalKey: "3"), "goal 3 means nothing here")
        #expect(rules.workCategoryKeys(OnbCoreProfileFixture.categories) == ["2.1"])
        #expect(TrackingRules(profile: OnbCoreProfileFixture.onboarded(work: ["9.9"])).workCategoryKeys(Template.categories).isEmpty,
                "only categories that exist")
        // Power-hours off: no PH entry anywhere, the minutes still read safely.
        #expect(!rules.usesPowerHours && !rules.offersPowerHours(categoryKey: "2.1", goalKey: "2"))
        #expect(rules.powerHourMinutes == 45 && rules.minutes(powerHours: 2) == 90)
        let withHours = TrackingRules(profile: OnbCoreProfileFixture.onboarded(powerHours: true))
        #expect(withHours.offersPowerHours(categoryKey: "2.1", goalKey: "2") && !withHours.offersPowerHours(categoryKey: "3.1", goalKey: "3"))
        for minutes in [0, 5, 181, 100_000, -50] {
            #expect(TrackingRules(profile: OnbCoreProfileFixture.onboarded(minutes: minutes)).powerHourMinutes == 50, "\(minutes)")
        }
        // Spending: the first category of goal 4 by number ("4.1" before "4.2" and "4.10").
        #expect(rules.spendingGoalKey == "4" && rules.spendingCategoryKey(OnbCoreProfileFixture.categories) == "4.1")
        let none = TrackingRules(profile: OnbCoreProfileFixture.onboarded(spending: nil))
        #expect(none.spendingGoalKey == nil && none.spendingCategoryKey(OnbCoreProfileFixture.categories) == nil)
        let missing = TrackingRules(profile: OnbCoreProfileFixture.onboarded(spending: "9"))
        #expect(missing.spendingCategoryKey(OnbCoreProfileFixture.categories) == nil)
        // Explicit day rules switch the work categories off like today.
        let items = [ItemRecord(week: OnbCoreProfileFixture.week, code: "2.1-01", categoryKey: "2.1", title: "Fokusblock")]
        #expect(rules.workCategories(items: items, categories: OnbCoreProfileFixture.categories) == ["2.1"])
        let flagged = [ItemRecord(week: OnbCoreProfileFixture.week, code: "2.1-01", categoryKey: "2.1", title: "Fokusblock", dayRule: .workOnly)]
        #expect(rules.workCategories(items: flagged, categories: OnbCoreProfileFixture.categories).isEmpty)
        #expect(rules.planningMethod == .ai && rules.chat.name == "Claude" && rules.chat.url?.absoluteString == "https://claude.ai")
    }

    @Test func ownChatAppNeedsAnHttpsLink() {
        func chat(_ name: String, _ url: String) -> ChatApp {
            var profile = OnbCoreProfileFixture.onboarded()
            profile.chatTarget = .other
            profile.chatName = name
            profile.chatURL = url
            return TrackingRules(profile: profile).chat
        }
        let own = chat("Mein Chat", "https://chat.example.org/neu")
        #expect(own.target == .other && own.name == "Mein Chat" && own.url?.absoluteString == "https://chat.example.org/neu")
        #expect(own.openTitle == "Mein Chat öffnen")
        #expect(chat("  ", "https://chat.example.org").name == ChatApp.fallbackName && ChatApp.fallbackName == "Chat-App")
        for bad in ["http://chat.example.org", "chat.example.org", "javascript:alert(1)", "https://", "https://chat example.org", "", "ftp://x.org"] {
            #expect(chat("Mein Chat", bad).url == nil, "\(bad)")
        }
        #expect(ChatApp.safeURL(" https://chat.example.org ")?.host == "chat.example.org")
    }

    @Test func recordRoundTripsAndKeepsUnknownFields() throws {
        let json = """
        {"v":3,"id":"main","name":"Sam","origin":"import","workCategoryKeys":["2.1","",2.2,"2.1"],"usesPowerHours":"nein",
         "powerHourMinutes":"45","spendingGoalKey":"4","planningMethod":"KI","chatTarget":"andere","chatName":"Mein Chat",
         "chatURL":"https://chat.example.org","farbe":"blau","createdAt":"2026-12-01T10:00:00.000Z","modifiedAt":"2026-12-02T10:00:00.000Z"}
        """
        let profile = try #require(ThaliaProfile(settingValue: json, key: ThaliaProfile.mainKey))
        #expect(profile.name == "Sam" && profile.originText == "import" && profile.origin == .onboarding)
        #expect(profile.workCategoryKeys == ["2.1", "2.2"] && !profile.legacyWorkRule)
        #expect(!profile.usesPowerHours && profile.powerHourMinutes == 45 && profile.spendingGoalKey == "4")
        #expect(profile.planningMethod == .ai && profile.chatTarget == .other && profile.chatName == "Mein Chat")
        #expect(profile.unknown["farbe"] == .string("blau"))
        let again = try #require(ThaliaProfile(settingValue: profile.settingValue))
        #expect(again == profile)
        let object = try #require(JSONText.object(profile.settingValue))
        #expect(object["farbe"] == .string("blau") && object["v"] == .number(3) && object["origin"] == .string("import"))
        #expect(object["legacyWork"] == nil, "written only when it applies")
        // Missing fields read as defaults: power-hours on with 50 minutes, prompt, ChatGPT, no work categories.
        let bare = try #require(ThaliaProfile(settingValue: "{}", key: ThaliaProfile.mainKey))
        #expect(bare.id == "main" && bare.usesPowerHours && bare.powerHourMinutes == 50 && bare.workCategoryKeys.isEmpty)
        #expect(bare.planningMethod == .prompt && bare.chatTarget == .chatGPT && bare.spendingGoalKey == nil && bare.name == nil)
        #expect(!TrackingRules(profile: bare).isLegacy)
        // Unknown method and chat texts are kept and read as the defaults.
        let odd = try #require(ThaliaProfile(settingValue: #"{"planningMethod":"brief","chatTarget":"fax"}"#))
        #expect(odd.planningMethod == .prompt && odd.chatTarget == .chatGPT && odd.planningMethodText == "brief")
        #expect(JSONText.object(odd.settingValue)?["chatTarget"] == .string("fax"))
    }

    @Test func aProfileInTheTrashCountsAsNone() {
        let trashed = OnbCoreProfileFixture.onboarded().trashed(now: OnbCoreProfileFixture.later)
        let rules = TrackingRules(profile: trashed)
        #expect(!rules.hasProfile && rules.isLegacy && rules == TrackingRules.legacy)
    }

    @Test func theNewestStoredCopyCounts() {
        var older = OnbCoreProfileFixture.onboarded(work: ["2.1"])
        older.modifiedAt = OnbCoreProfileFixture.stamp
        var newer = OnbCoreProfileFixture.onboarded(work: ["2.2"])
        newer.modifiedAt = OnbCoreProfileFixture.later
        let settings = [
            StoredSetting(key: ThaliaProfile.mainKey, value: newer.settingValue, modifiedAt: OnbCoreProfileFixture.stamp),
            StoredSetting(key: ThaliaProfile.mainKey, value: older.settingValue, modifiedAt: OnbCoreProfileFixture.later),
            StoredSetting(key: "profile.other", value: older.settingValue),
            StoredSetting(key: "plan.basis.a", value: #"{"id":"a","title":"Regel"}"#),
        ]
        #expect(ThaliaProfile.current(in: settings)?.workCategoryKeys == ["2.2"])
        #expect(TrackingRules(settings: settings).isWork(categoryKey: "2.2", goalKey: "2"))
        #expect(ThaliaProfile.current(in: []) == nil && TrackingRules(settings: []) == TrackingRules.legacy)
        let trashed = StoredSetting(key: ThaliaProfile.mainKey, value: newer.trashed(now: OnbCoreProfileFixture.later.addingTimeInterval(1)).settingValue)
        #expect(ThaliaProfile.current(in: [trashed]) == nil)
    }

    @Test func methodAndChatWords() {
        #expect(ThaliaProfile.PlanningMethod.allCases.map(\.rawValue) == ["ki", "prompt", "manuell"])
        #expect(ThaliaProfile.ChatTarget.allCases.map(\.rawValue) == ["chatgpt", "claude", "andere"])
        #expect(ThaliaProfile.Origin.allCases.map(\.rawValue) == ["onboarding", "settings"])
        #expect(ThaliaProfile.PlanningMethod(token: "Manuell") == .manual && ThaliaProfile.PlanningMethod(token: "") == .prompt)
        #expect(ThaliaProfile.ChatTarget(token: "Claude") == .claude && ThaliaProfile.ChatTarget(token: "other") == .other)
        #expect(ThaliaProfile.ChatTarget.other.defaultURL == nil && ThaliaProfile.ChatTarget.chatGPT.label == "ChatGPT")
        for method in ThaliaProfile.PlanningMethod.allCases { #expect(!method.label.isEmpty) }
    }
}
