import Foundation

// Kv12 wave 3 – "Teilen und Rechenschaft": the private records of the sharing, JSON in `AppSetting` (the `SettingRecord`
// pattern, no schema change; prefixes in `SettingKeys`, never in `SettingKeys.all` or `records` – they hold the key):
//   - `OutgoingShare` (`share.out.<id>`): a share this person started – who it is for, the invite's token and key, what is
//     shared (`ShareScope`), the way (live in Thalia or a week report by message), when it ended
//   - `IncomingShare` (`share.in.<token>`): someone else's invite this person accepted, with the name the feedback is
//     signed with
// What is fetched from the public database is cached on the device only (the App's job), never here.

// MARK: - What is shared

/// What one share lets the other person see. Everything that is personal text is off by default; reflections, answers
/// and Apple Health values are never shared. Unknown fields (from a newer build) are kept.
public struct ShareScope: Equatable, Sendable, Codable {
    /// Every annual goal (with its categories); false: only `goalKeys`.
    public var allGoals: Bool
    /// The annual goals shared when `allGoals` is off – goal keys ("1", "3"), the stable reference of a goal.
    public var goalKeys: [String]
    /// Item (and measure) titles; off: "Punkt 1", "Punkt 2" … and "Messwert 1" … per category.
    public var itemNames: Bool
    /// The week's motto, day notes and the notes of marks.
    public var notes: Bool
    /// Measures with target and actual value (never a value from Apple Health).
    public var measures: Bool
    /// The week's power-hours as one total (never the blocks); also the PH measures.
    public var workTotals: Bool
    /// Fields this build doesn't know, written back unchanged.
    public var unknown: [String: JSONValue] = [:]

    static let fieldNames: Set<String> = ["allGoals", "goalKeys", "itemNames", "notes", "measures", "workTotals"]

    public init(allGoals: Bool = true, goalKeys: [String] = [], itemNames: Bool = false, notes: Bool = false, measures: Bool = true,
                workTotals: Bool = true) {
        self.allGoals = allGoals
        self.goalKeys = goalKeys
        self.itemNames = itemNames
        self.notes = notes
        self.measures = measures
        self.workTotals = workTotals
    }

    /// Nothing at all – the scope of a "Rückmeldung per Link" share (`OutgoingShare.Mode.feedback`).
    public static var none: ShareScope {
        ShareScope(allGoals: false, goalKeys: [], itemNames: false, notes: false, measures: false, workTotals: false)
    }

    /// Reads a stored scope tolerantly – and closed: a missing or unreadable field shares nothing (no goal, no names, no
    /// notes, no measures, no PH). The generous defaults of `init(allGoals:…)` are only for a new invite.
    public init(fields object: [String: JSONValue]) {
        let f = RecordFields(object)
        allGoals = f.bool("allGoals") ?? false
        var keys: [String] = []
        for value in object["goalKeys"]?.arrayValue ?? [] {
            if let key = value.stringValue?.trimmingCharacters(in: .whitespaces), !key.isEmpty, !keys.contains(key) { keys.append(key) }
        }
        goalKeys = keys
        itemNames = f.bool("itemNames") ?? false
        notes = f.bool("notes") ?? false
        measures = f.bool("measures") ?? false
        workTotals = f.bool("workTotals") ?? false
        unknown = object.filter { !ShareScope.fieldNames.contains($0.key) }
    }

    /// The scope as JSON, unknown fields kept.
    public var fields: [String: JSONValue] {
        var w = FieldWriter(object: unknown)
        w.set("allGoals", allGoals)
        w.object["goalKeys"] = .array(goalKeys.map { JSONValue.string($0) })
        w.set("itemNames", itemNames)
        w.set("notes", notes)
        w.set("measures", measures)
        w.set("workTotals", workTotals)
        return w.object
    }

    public init(from decoder: Decoder) throws {
        self.init(fields: try [String: JSONValue](from: decoder))
    }

    public func encode(to encoder: Encoder) throws {
        try fields.encode(to: encoder)
    }

    /// Whether the annual goal `key` is shared.
    public func includes(goal key: String) -> Bool {
        allGoals || goalKeys.contains(key)
    }

    /// Nothing to see: no goal at all.
    public var sharesNothing: Bool { !allGoals && goalKeys.isEmpty }

    /// What is shared, one line each – for the consent sheet, the share's row and `ShareMeta.scopeSummary`.
    /// - Parameter goals: the annual goals (their titles name a selection).
    public func summaryLines(goals: [GoalRecord]) -> [String] {
        var lines: [String] = []
        if allGoals {
            lines.append("Alle Jahresziele")
        } else {
            let names = goals.sortedByNumber().filter { goalKeys.contains($0.key) }.map { goal -> String in
                let title = WeekPlanningText.clean(goal.title)
                return title.isEmpty ? "Ziel \(goal.key)" : title
            }
            lines.append(names.isEmpty ? "Keine Ziele ausgewählt" : "Ziele: " + names.joined(separator: ", "))
        }
        lines.append(itemNames ? "Punkte mit Namen" : "Punkte ohne Namen (Punkt 1, Punkt 2 …)")
        lines.append(measures ? "Messwerte mit Ziel und Ist" : "Keine Messwerte")
        lines.append(notes ? "Notizen" : "Keine Notizen")
        lines.append(workTotals ? "Power-Hours als Summe" : "Keine Power-Hours")
        lines.append(ShareTexts.neverShared)
        return lines
    }

    /// What the consent sheet and a share's page list, in two lists: what the other person sees (also what every share
    /// carries: the names of the goals and categories, the days' marks and the score, for a live share the questions of
    /// "Rückmeldung"; with measures also expenses in €) and what stays with this person (what is switched off, other
    /// goals, and what is never shared). `summaryLines` stays as it is (the meta and the share's row use it).
    /// - Parameters:
    ///   - goals: the annual goals (their titles name a selection).
    ///   - live: a live share (its meta carries the "Rückmeldung" questions); false: a week report.
    public func consentLines(goals: [GoalRecord], live: Bool) -> ShareScopeLines {
        var shown: [String] = []
        var kept: [String] = []
        shown.append(summaryLines(goals: goals).first ?? "Alle Jahresziele")
        shown.append("Die Namen der Ziele und Kategorien")
        shown.append(itemNames ? "Punkte mit Namen" : "Punkte als „Punkt 1, Punkt 2 …“")
        shown.append("Pro Tag erledigt oder nicht, die Wertung der Woche")
        if measures { shown.append("Messwerte mit Ziel und Ist – auch Ausgaben in €") }
        if workTotals { shown.append("Power-Hours als Summe") }
        if notes { shown.append("Notizen: Motto, Notizen zum Tag und zu den Punkten") }
        if live { shown.append("Deine Fragen aus „Rückmeldung“") }
        if !allGoals { kept.append("Die anderen Ziele") }
        if !itemNames { kept.append("Die Namen der Punkte") }
        if !measures { kept.append("Messwerte") }
        if !workTotals { kept.append("Power-Hours") }
        if !notes { kept.append("Notizen") }
        kept.append(ShareTexts.neverShared)
        return ShareScopeLines(shown: shown, kept: kept)
    }
}

/// The consent sheet's two lists ("Was <Name> sieht", "Bleibt bei dir").
public struct ShareScopeLines: Equatable, Sendable {
    /// What the other person sees.
    public var shown: [String]
    /// What stays with this person – the last line is `ShareTexts.neverShared`.
    public var kept: [String]

    public init(shown: [String], kept: [String]) {
        self.shown = shown
        self.kept = kept
    }
}

// MARK: - A share this person started

/// `share.out.<id>`: a share this person started. Holds the invite's key – never in a backup, an export or a prompt.
public struct OutgoingShare: SettingRecord, Equatable {
    public static let prefix = SettingKeys.shareOut
    public static let fieldNames: Set<String> = ["id", "partnerLabel", "ownerName", "token", "key", "scope", "mode", "createdAt",
                                                 "modifiedAt", "endedAt", "deletedAt"]

    /// How the other person sees the goals. One from a newer build reads as `report` – nothing is written for it.
    public enum Mode: String, CaseIterable, Sendable {
        /// The other person follows in their Thalia ("live").
        case live
        /// A week report sent by message, no Thalia needed ("report").
        case report
        /// Kv13: only the questionnaire link ("feedback") – nothing of the week is shared, the other person answers the
        /// questions in the browser (`FeedbackLink`). An older build reads it as `report` (and shares nothing: its scope
        /// is `ShareScope.none`).
        case feedback

        /// "Live in Thalia", "Wochenbericht per Nachricht", "Rückmeldung per Link".
        public var label: String {
            switch self {
            case .live: "Live in Thalia"
            case .report: "Wochenbericht per Nachricht"
            case .feedback: "Rückmeldung per Link"
            }
        }
    }

    public var id: String
    /// The other person's name as this person calls them – a label only, never sent anywhere.
    public var partnerLabel: String
    /// This person's name as the other person sees it (the invite's `n`).
    public var ownerName: String
    /// The invite's token: 32 hex characters (record names are derived from it).
    public var token: String
    /// The invite's key: 32 bytes, base64url without padding.
    public var key: String
    /// What is shared. Setting it (the scope sheet) makes an unreadable stored scope readable again.
    public var scope: ShareScope {
        didSet { unreadableScope = nil }
    }
    /// The stored scope when it was missing (`.null`) or not an object – written back unchanged; nothing is published
    /// while it is set (`publishes`).
    private var unreadableScope: JSONValue?
    /// As stored ("live", "report"; one from a newer build is kept).
    public var modeText: String
    public var createdAt: Date
    public var modifiedAt: Date
    /// "Teilen beenden": since then nothing is written and every record is deleted.
    public var endedAt: Date?
    public var deletedAt: Date?
    public var unknown: [String: JSONValue]

    public init(id: String = OutgoingShare.newID(), partnerLabel: String, ownerName: String, token: String, key: String,
                scope: ShareScope = ShareScope(), mode: Mode = .live, createdAt: Date = Date(), modifiedAt: Date? = nil,
                endedAt: Date? = nil, deletedAt: Date? = nil) {
        self.id = id
        self.partnerLabel = partnerLabel
        self.ownerName = ownerName
        self.token = token
        self.key = key
        self.scope = scope
        modeText = mode.rawValue
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
        self.endedAt = endedAt
        self.deletedAt = deletedAt
        unknown = [:]
    }

    /// A new share with a fresh token and key (`ShareInvite.newToken`, `newKey`).
    public static func make<R: RandomNumberGenerator>(partnerLabel: String, ownerName: String, scope: ShareScope, mode: Mode,
                                                      now: Date, using generator: inout R) -> OutgoingShare {
        OutgoingShare(partnerLabel: WeekPlanningText.clean(partnerLabel), ownerName: ShareInvite.cleanName(ownerName),
                      token: ShareInvite.newToken(using: &generator), key: ShareInvite.newKey(using: &generator), scope: scope,
                      mode: mode, createdAt: now)
    }

    /// A new share with a fresh token and key from the system's secure random numbers.
    public static func make(partnerLabel: String, ownerName: String, scope: ShareScope, mode: Mode, now: Date = Date()) -> OutgoingShare {
        var generator = SystemRandomNumberGenerator()
        return make(partnerLabel: partnerLabel, ownerName: ownerName, scope: scope, mode: mode, now: now, using: &generator)
    }

    public init(fields object: [String: JSONValue]) {
        let f = RecordFields(object)
        id = f.text("id")
        partnerLabel = f.text("partnerLabel")
        ownerName = f.text("ownerName")
        token = f.text("token")
        key = f.text("key")
        if let stored = object["scope"]?.objectValue {
            scope = ShareScope(fields: stored)
            unreadableScope = nil
        } else {
            scope = ShareScope(fields: [:])
            unreadableScope = object["scope"] ?? .null
        }
        modeText = f.optional("mode") ?? Mode.live.rawValue
        createdAt = f.date("createdAt") ?? f.date("modifiedAt") ?? Date(timeIntervalSince1970: 0)
        modifiedAt = f.date("modifiedAt") ?? createdAt
        endedAt = f.date("endedAt")
        deletedAt = f.date("deletedAt")
        unknown = OutgoingShare.unknownFields(in: object)
    }

    public var fields: [String: JSONValue] {
        var w = FieldWriter()
        w.set("id", id)
        w.set("partnerLabel", partnerLabel)
        w.set("ownerName", ownerName)
        w.set("token", token)
        w.set("key", key)
        if let unreadableScope {
            if unreadableScope != .null { w.object["scope"] = unreadableScope }
        } else {
            w.object["scope"] = .object(scope.fields)
        }
        w.set("mode", modeText)
        w.set("createdAt", createdAt)
        w.set("modifiedAt", modifiedAt)
        w.set("endedAt", endedAt)
        w.set("deletedAt", deletedAt)
        return w.object
    }

    public init(from decoder: Decoder) throws { try self.init(settingFrom: decoder) }
    public func encode(to encoder: Encoder) throws { try encodeSetting(to: encoder) }

    /// The id is everything after the prefix.
    public mutating func adopt(settingKey: String) {
        if id.isEmpty, settingKey.hasPrefix(Self.prefix) { id = String(settingKey.dropFirst(Self.prefix.count)) }
    }

    /// The way: an unknown mode (from a newer build) is `report`, which writes nothing.
    public var mode: Mode {
        get { Mode(rawValue: modeText) ?? .report }
        set { modeText = newValue.rawValue }
    }

    /// Not ended and not deleted.
    public var isActive: Bool { endedAt == nil && deletedAt == nil }

    /// This build understands the record: not written by a newer build (`v`, which may have narrowed the scope in a
    /// way this build can't read) and its scope could be read.
    public var isReadable: Bool { (unknown["v"]?.versionValue ?? 0) <= OutgoingShare.version && unreadableScope == nil }

    /// Active, live (exactly "live", not a mode of a newer build) and readable: the records in the public database are
    /// kept up to date. Anything this build doesn't understand shares nothing (fail closed).
    public var publishes: Bool { isActive && modeText == Mode.live.rawValue && isReadable }

    /// The invite link of a live share; nil for a report share (or a mode of a newer build) or a broken token/key.
    public var invite: ShareInvite? {
        guard modeText == Mode.live.rawValue else { return nil }
        return ShareInvite(token: token, key: key, name: ownerName)
    }

    /// A copy ended now ("Teilen beenden").
    public func ended(now: Date = Date()) -> OutgoingShare {
        var copy = self
        if copy.endedAt == nil { copy.endedAt = now }
        copy.modifiedAt = now
        return copy
    }
}

// MARK: - Someone else's share

/// `share.in.<token>`: someone else's invite this person accepted. The id is the invite's token, so the same invite
/// added on two devices is one record. Holds the key – never in a backup, an export or a prompt.
public struct IncomingShare: SettingRecord, Equatable {
    public static let prefix = SettingKeys.shareIn
    public static let fieldNames: Set<String> = ["id", "ownerName", "token", "key", "myName", "addedAt", "removedAt", "modifiedAt",
                                                 "deletedAt"]

    public var id: String
    /// The name the other person shares under (the invite's `n`).
    public var ownerName: String
    public var token: String
    public var key: String
    /// The name this person's feedback is signed with ("Dein Name für Rückmeldungen").
    public var myName: String
    public var addedAt: Date
    /// "Entfernen": since then nothing is fetched (the device's cache is deleted by the App).
    public var removedAt: Date?
    public var modifiedAt: Date
    public var deletedAt: Date?
    public var unknown: [String: JSONValue]

    public init(ownerName: String, token: String, key: String, myName: String = "", addedAt: Date = Date(), removedAt: Date? = nil,
                modifiedAt: Date? = nil, deletedAt: Date? = nil) {
        id = token
        self.ownerName = ownerName
        self.token = token
        self.key = key
        self.myName = myName
        self.addedAt = addedAt
        self.removedAt = removedAt
        self.modifiedAt = modifiedAt ?? addedAt
        self.deletedAt = deletedAt
        unknown = [:]
    }

    /// The record for an accepted invite.
    public init(invite: ShareInvite, myName: String = "", now: Date = Date()) {
        self.init(ownerName: invite.name, token: invite.token, key: invite.key, myName: ShareInvite.cleanName(myName), addedAt: now)
    }

    public init(fields object: [String: JSONValue]) {
        let f = RecordFields(object)
        token = f.text("token")
        id = f.optional("id") ?? token
        ownerName = f.text("ownerName")
        key = f.text("key")
        myName = f.text("myName")
        addedAt = f.date("addedAt") ?? f.date("modifiedAt") ?? Date(timeIntervalSince1970: 0)
        removedAt = f.date("removedAt")
        modifiedAt = f.date("modifiedAt") ?? addedAt
        deletedAt = f.date("deletedAt")
        unknown = IncomingShare.unknownFields(in: object)
    }

    public var fields: [String: JSONValue] {
        var w = FieldWriter()
        w.set("id", id)
        w.set("ownerName", ownerName)
        w.set("token", token)
        w.set("key", key)
        w.set("myName", myName)
        w.set("addedAt", addedAt)
        w.set("removedAt", removedAt)
        w.set("modifiedAt", modifiedAt)
        w.set("deletedAt", deletedAt)
        return w.object
    }

    public init(from decoder: Decoder) throws { try self.init(settingFrom: decoder) }
    public func encode(to encoder: Encoder) throws { try encodeSetting(to: encoder) }

    /// The id (and, when missing, the token) is everything after the prefix.
    public mutating func adopt(settingKey: String) {
        guard settingKey.hasPrefix(Self.prefix) else { return }
        let rest = String(settingKey.dropFirst(Self.prefix.count))
        if id.isEmpty { id = rest }
        if token.isEmpty { token = rest }
    }

    /// Not removed and not deleted.
    public var isActive: Bool { removedAt == nil && deletedAt == nil }

    /// The invite again (to fetch and to open the records); nil when token or key are broken.
    public var invite: ShareInvite? { ShareInvite(token: token, key: key, name: ownerName) }

    /// A copy removed now ("Entfernen").
    public func removed(now: Date = Date()) -> IncomingShare {
        var copy = self
        if copy.removedAt == nil { copy.removedAt = now }
        copy.modifiedAt = now
        return copy
    }
}

// MARK: - Never the key in a description

/// A share's key opens everything it shares: it never shows in `String(describing:)`, `String(reflecting:)`, `dump`, a
/// log line or a failing test's output – "k=…" instead, and the token cut to its first four characters.
enum ShareRedaction {
    static let key = "…"

    static func token(_ token: String) -> String {
        token.count <= 4 ? token : String(token.prefix(4)) + "…"
    }
}

extension OutgoingShare: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "OutgoingShare(id: \(id), mode: \(modeText), t=\(ShareRedaction.token(token)), k=\(ShareRedaction.key), active: \(isActive))"
    }

    public var debugDescription: String { description }

    public var customMirror: Mirror {
        Mirror(self, children: [
            "id": id, "partnerLabel": partnerLabel, "ownerName": ownerName, "token": ShareRedaction.token(token), "key": ShareRedaction.key,
            "scope": scope, "mode": modeText, "createdAt": createdAt, "modifiedAt": modifiedAt, "endedAt": endedAt as Any,
            "deletedAt": deletedAt as Any,
        ], displayStyle: .struct)
    }
}

extension IncomingShare: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "IncomingShare(id: \(ShareRedaction.token(id)), t=\(ShareRedaction.token(token)), k=\(ShareRedaction.key), active: \(isActive))"
    }

    public var debugDescription: String { description }

    public var customMirror: Mirror {
        Mirror(self, children: [
            "id": ShareRedaction.token(id), "ownerName": ownerName, "token": ShareRedaction.token(token), "key": ShareRedaction.key,
            "myName": myName, "addedAt": addedAt, "removedAt": removedAt as Any, "modifiedAt": modifiedAt, "deletedAt": deletedAt as Any,
        ], displayStyle: .struct)
    }
}

// MARK: - Fixed texts

/// The sharing's fixed German texts, so screens, the report and tests say the same.
public enum ShareTexts {
    /// What a measure from Apple Health shows instead of its values.
    public static let healthNotShared = "aus Apple Health – nicht geteilt"
    /// The last line of every scope summary.
    public static let neverShared = "Nie geteilt: Reflexionen, Antworten und Werte aus Apple Health"
    /// The consent sheet's promises before "Teilen starten".
    public static let consent: [String] = [
        "Verschlüsselt – lesen kann nur, wer den Link hat.",
        "Liegt in iCloud (öffentliche Datenbank von Thalia, verschlüsselt).",
        "„Teilen beenden“ löscht alles wieder.",
    ]
    /// The other side when the share was ended (or its data is gone).
    public static let ended = "Geteilt beendet"
    /// Adding someone else's invite: where their data stays (each of the person's devices fetches its own copy).
    public static let keptOnDevice = "Was du davon siehst, bleibt nur auf deinen Geräten – nicht in deinem iCloud, nicht in Sicherungen."
    /// "<Name> möchte Ziele mit dir teilen" ("Jemand" without a name).
    public static func inviteTitle(_ name: String) -> String { "\(displayName(name)) möchte Ziele mit dir teilen" }
    /// "Von <Name> erhalten – übernehmen?"
    public static func feedbackOffer(_ name: String) -> String { "Von \(displayName(name)) erhalten – übernehmen?" }
    /// "Von <Name> erhalten"
    public static func feedbackReceived(_ name: String) -> String { "Von \(displayName(name)) erhalten" }
    /// The name, or "Jemand" when it is empty.
    public static func displayName(_ name: String) -> String {
        let clean = WeekPlanningText.clean(name)
        return clean.isEmpty ? "Jemand" : clean
    }
}
