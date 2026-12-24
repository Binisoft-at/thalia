import Foundation
import SwiftData
import BinisoftKit
import ThaliaCore

// Kv12 wave 2 (spec "App" 3–4): the tracking profile `profile.main` (`ThaliaProfile`, a JSON record in an `AppSetting`, no
// schema change) and its resolver `TrackingRules` – one answer for every call site: which categories count as work,
// power-hours on or off and their minutes, the spending goal, the planning way and the chat app. Without the record
// (the owner's data) everything stays exactly as before (the legacy profile).
//
// The store keeps one cached copy per model context: read once, kept until the next save, iCloud import, remote
// change or new day moves the shared week cache's generation on (`WeekCacheGeneration`) – no record read per call in
// the hot paths. A week (`WeekContext`) reads the profile with its other settings (one IN query) and keeps its own
// `tracking`, so a scored week and the screens built on it always agree.

/// The cached `TrackingRules` per model context (main actor, like `WeekContextCache`).
@MainActor
final class TrackingRulesCache {
    static let shared = TrackingRulesCache()

    private struct Entry {
        let context: ObjectIdentifier
        /// An entry of a context that is gone is never handed out (a new context may get the old one's address).
        weak var owner: ModelContext?
        let generation: Int
        let rules: TrackingRules
    }

    private var entries: [Entry] = []

    private init() {
        // The week cache's observers move the generation on after saves, imports, remote changes and a new day.
        _ = WeekContextCache.shared
    }

    /// The rules of `context` – the kept ones while the generation is the same, else `read()` (kept unless the context
    /// has unsaved changes: then they may still change before the save).
    func rules(in context: ModelContext, read: () -> TrackingRules) -> TrackingRules {
        // The week cache's kill switch (`perf.cacheOff`) turns this one off too.
        guard WeekContextCache.shared.isEnabled else { return read() }
        let id = ObjectIdentifier(context)
        let generation: Int = WeekCacheGeneration.shared.current
        if !context.hasChanges, let entry = entries.first(where: { $0.context == id && $0.owner === context && $0.generation == generation }) {
            return entry.rules
        }
        let rules: TrackingRules = read()
        entries.removeAll { $0.owner == nil || $0.context == id }
        if !context.hasChanges {
            entries.append(Entry(context: id, owner: context, generation: generation, rules: rules))
        }
        return rules
    }

    /// Forgets every kept copy (after saving the profile, the generation moves on anyway).
    func reset() {
        entries.removeAll()
    }
}

extension TrackerStore {
    /// The tracking rules of this store: the profile record's (`profile.main`, newest copy, not in the trash), the legacy
    /// profile without one. Cached per context (`TrackingRulesCache`).
    var trackingRules: TrackingRules {
        TrackingRulesCache.shared.rules(in: context) {
            TrackingRules(settings: settings(keys: [ThaliaProfile.mainKey]).map(\.stored))
        }
    }

    /// The stored profile; nil = the legacy profile (the owner's data, or nothing set up yet).
    var profile: ThaliaProfile? { trackingRules.profile }

    /// The chat app the copied prompt goes to (legacy: ChatGPT and today's link).
    var chatApp: ChatApp { trackingRules.chat }

    /// What Einstellungen → „Mein Tracking“ starts from: the stored profile, else the legacy values (origin `settings`,
    /// work by the legacy rule) – saving that unchanged changes nothing in what the app does.
    var editableProfile: ThaliaProfile {
        profile ?? ThaliaProfile.legacy
    }

    /// Saves the profile (one record, `modifiedAt` now, unknown fields of the stored copy kept). No week is scored again
    /// (`SettingKeys.week(of:)` is nil for `profile.`): closed weeks keep their stored score; open weeks follow the new
    /// rules at once. Returns what it replaced (for Undo).
    @discardableResult
    func saveProfile(_ profile: ThaliaProfile) -> RecordChange {
        var copy = profile
        copy.id = ThaliaProfile.mainID
        copy.deletedAt = nil
        // The first record made from today's values (`ThaliaProfile.legacy` has no creation date of its own).
        if self.profile == nil && copy.createdAt.timeIntervalSince1970 == 0 { copy.createdAt = Date() }
        let change: RecordChange = save(copy)
        TrackingRulesCache.shared.reset()
        if !change.isEmpty {
            AppLog.info("Tracking profile saved (origin \(copy.originText), power-hours \(copy.usesPowerHours ? "on" : "off"), work categories \(copy.workCategoryKeys.count))",
                        category: "store")
        }
        return change
    }
}
