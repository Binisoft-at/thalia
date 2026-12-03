import Foundation

// The plan basis (TASKS-v12 §1.1): the owner's lasting groundwork for planning – rules, appointments,
// progressions, notes – kept once in the app and handed to every planning prompt as section B. It never changes
// a plan, a week or a score; a one-off change belongs in the week's own text. Its contents are the owner's data:
// they live in the app (iCloud, backup) only, never in code, tests or docs.
//   - `PlanBasisEntry` (`plan.basis.<id>`): one section, optionally with a range of days
//   - `PlanBasisLog` (`plan.basis.log`): the last 100 changes ("Stand 01.12.2026 · 12 Änderungen")
//   - `PlanBasis.section(for:entries:today:)`: the text of section B for a target week (§1.1.3)

/// One section of the plan basis.
public struct PlanBasisEntry: SettingRecord, Equatable {
    public static let prefix = SettingKeys.planBasis
    public static let fieldNames: Set<String> = ["id", "title", "text", "kind", "from", "to", "order", "createdAt", "modifiedAt",
                                                 "deletedAt"]
    /// The change log lives under the same prefix and is no section.
    public static var reservedKeys: Set<String> { [SettingKeys.planBasisLog] }

    public enum Kind: String, CaseIterable, Sendable {
        /// A lasting rule ("an Arbeitstagen …").
        case rule = "regel"
        /// An appointment on a day (only `from`).
        case appointment = "termin"
        /// Something that grows over a range ("Woche 3 von 13 dieses Zeitraums").
        case progression = "progression"
        /// Anything else.
        case note = "hinweis"

        /// "Regel", "Termin", "Progression", "Hinweis".
        public var label: String {
            switch self {
            case .rule: "Regel"
            case .appointment: "Termin"
            case .progression: "Progression"
            case .note: "Hinweis"
            }
        }
    }

    public var id: String
    public var title: String
    /// Free text (Markdown-like), as the owner wrote it.
    public var text: String
    /// The kind as stored ("regel", "termin", "progression", "hinweis"; one from a newer build is kept and
    /// reads as `hinweis`).
    public var kindText: String
    /// First day it applies; nil = from always.
    public var from: DayKey?
    /// Last day it applies; nil = open end.
    public var to: DayKey?
    /// Position in the list (smaller first).
    public var order: Int
    public var createdAt: Date
    public var modifiedAt: Date
    public var deletedAt: Date?
    public var unknown: [String: JSONValue]

    public init(id: String = PlanBasisEntry.newID(), title: String, text: String = "", kind: Kind = .rule, from: DayKey? = nil,
                to: DayKey? = nil, order: Int = 0, createdAt: Date = Date(), modifiedAt: Date? = nil, deletedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.text = text
        kindText = kind.rawValue
        self.from = from
        self.to = to
        self.order = order
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
        self.deletedAt = deletedAt
        unknown = [:]
    }

    public init(fields object: [String: JSONValue]) {
        let f = RecordFields(object)
        id = f.text("id")
        title = f.text("title")
        text = f.text("text")
        kindText = f.optional("kind")?.lowercased() ?? Kind.note.rawValue
        from = f.day("from")
        to = f.day("to")
        order = f.number("order").flatMap { abs($0) < 1e9 ? Int($0.rounded()) : nil } ?? 0
        createdAt = f.date("createdAt") ?? f.date("modifiedAt") ?? Date(timeIntervalSince1970: 0)
        modifiedAt = f.date("modifiedAt") ?? createdAt
        deletedAt = f.date("deletedAt")
        unknown = PlanBasisEntry.unknownFields(in: object)
    }

    public var fields: [String: JSONValue] {
        var w = FieldWriter()
        w.set("id", id)
        w.set("title", title)
        w.set("text", text)
        w.set("kind", kindText)
        w.set("from", from)
        w.set("to", to)
        w.set("order", Double(order))
        w.set("createdAt", createdAt)
        w.set("modifiedAt", modifiedAt)
        w.set("deletedAt", deletedAt)
        return w.object
    }

    public init(from decoder: Decoder) throws { try self.init(settingFrom: decoder) }
    public func encode(to encoder: Encoder) throws { try encodeSetting(to: encoder) }

    /// The kind that counts: an unknown one is a `hinweis`.
    public var kind: Kind {
        get { Kind(rawValue: kindText) ?? .note }
        set { kindText = newValue.rawValue }
    }

    /// The first day it counts: `from`; an appointment without `from` on its `to`. nil = always.
    public var start: DayKey? {
        let (a, b) = ordered
        return kind == .appointment ? (a ?? b) : a
    }

    /// The last day it counts: `to`; an appointment without `to` is a single day (`from`). nil = open end.
    public var end: DayKey? {
        let (a, b) = ordered
        return kind == .appointment ? (b ?? a) : b
    }

    /// `from` and `to` in order (a range typed backwards still counts).
    var ordered: (DayKey?, DayKey?) {
        if let from, let to, from > to { return (to, from) }
        return (from, to)
    }

    /// Without dates: it applies always.
    public var isAlways: Bool { start == nil && end == nil }

    /// Its range touches `week` (no dates: always).
    public func touches(_ week: WeekKey) -> Bool {
        (start.map { $0 <= week.sunday } ?? true) && (end.map { $0 >= week.monday } ?? true)
    }

    /// Applies on `day`.
    public func contains(_ day: DayKey) -> Bool {
        (start.map { $0 <= day } ?? true) && (end.map { $0 >= day } ?? true)
    }

    /// "Woche 3 von 13 dieses Zeitraums" for a progression with a range touching `week`; "Woche 3 seit Mo 04.01."
    /// without an end; nil otherwise.
    public func progressionText(_ week: WeekKey) -> String? {
        guard kind == .progression, let start, touches(week) else { return nil }
        let number = (week.monday.ordinal - start.week.monday.ordinal) / 7 + 1
        guard let end else { return "Woche \(number) seit \(PlanBasis.dayLabel(start))" }
        let total = (end.week.monday.ordinal - start.week.monday.ordinal) / 7 + 1
        return "Woche \(number) von \(total) dieses Zeitraums"
    }

    /// The range as shown: "ab 15.01.2027", "bis 14.01.2027", "04.01.–04.04.2027", "13.01.2027" (an appointment);
    /// "immer" without dates.
    public var rangeText: String {
        switch (start, end) {
        case (nil, nil): return "immer"
        case (let a?, nil): return "ab \(PlanBasis.dateLabel(a))"
        case (nil, let b?): return "bis \(PlanBasis.dateLabel(b))"
        case (let a?, let b?): return a == b ? PlanBasis.dateLabel(a) : PlanBasis.rangeLabel(a, b)
        }
    }
}

/// The change log of the plan basis (`plan.basis.log`, §1.1.2): the last 100 changes – when, on which kind of
/// device, what ("neu", "geändert", "entfernt") and the section's title. One setting for all; two devices that
/// wrote before they synced are joined with `merged(with:)`.
public struct PlanBasisLog: Equatable, Sendable {
    /// How many changes it keeps.
    public static let limit = 100
    public static let version = 1

    public enum Action: String, CaseIterable, Sendable {
        case added = "neu"
        case changed = "geändert"
        case removed = "entfernt"
    }

    public struct Entry: Equatable, Sendable {
        public var at: Date
        /// "iPhone", "iPad", "Mac" (`SyncDeviceKind`) – the kind of device, never its name.
        public var device: String
        /// "neu", "geändert", "entfernt" (one from a newer build is kept).
        public var actionText: String
        /// The section's title at the time.
        public var title: String
        /// Fields this build doesn't know, written back unchanged.
        public var unknown: [String: JSONValue] = [:]

        static let fieldNames: Set<String> = ["at", "device", "action", "title"]

        public init(at: Date = Date(), device: String, action: Action, title: String) {
            self.at = at
            self.device = device
            actionText = action.rawValue
            self.title = title
        }

        init(fields f: RecordFields) {
            at = f.date("at") ?? Date(timeIntervalSince1970: 0)
            device = f.text("device")
            actionText = f.optional("action") ?? Action.changed.rawValue
            title = f.text("title")
            unknown = f.object.filter { !Entry.fieldNames.contains($0.key) }
        }

        var object: [String: JSONValue] {
            var w = FieldWriter(object: unknown)
            w.set("at", at)
            w.set("device", device)
            w.set("action", actionText)
            w.set("title", title)
            return w.object
        }

        public var action: Action? { Action(rawValue: actionText) }

        /// "01.12.2026 · iPhone · geändert: Titel"
        public func line(timeZone: TimeZone = .current) -> String {
            let day = PlanBasis.dateLabel(DayKey(date: at, timeZone: timeZone))
            return [day, device, "\(actionText): \(title)"].filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    /// Oldest first.
    public var entries: [Entry]
    public var modifiedAt: Date
    /// Fields this build doesn't know (from a newer build), written back unchanged.
    public var unknown: [String: JSONValue]

    static let fieldNames: Set<String> = ["entries", "modifiedAt"]

    public init(entries: [Entry] = [], modifiedAt: Date? = nil) {
        self.entries = PlanBasisLog.trimmed(entries)
        self.modifiedAt = modifiedAt ?? self.entries.last?.at ?? Date(timeIntervalSince1970: 0)
        unknown = [:]
    }

    /// The log in a setting's value; an empty log when it isn't readable (nothing is lost: it is only a log).
    public init(value: String?) {
        self.init()
        guard let value, let object = JSONText.object(value) else { return }
        let f = RecordFields(object)
        entries = PlanBasisLog.trimmed(f.objects("entries").map(Entry.init(fields:)))
        modifiedAt = f.date("modifiedAt") ?? entries.last?.at ?? Date(timeIntervalSince1970: 0)
        unknown = object.filter { key, value in
            if key == "v" { return Int(value.numberValue ?? 0) > PlanBasisLog.version }
            return !PlanBasisLog.fieldNames.contains(key)
        }
    }

    /// The setting's value (JSON, keys sorted, with `v`).
    public var value: String {
        var object = unknown
        object["entries"] = .array(entries.map { .object($0.object) })
        object["modifiedAt"] = .string(JSONText.timestamp(modifiedAt))
        let stored = Int(unknown["v"]?.numberValue ?? 0)
        object["v"] = .number(Double(max(stored, PlanBasisLog.version)))
        return JSONText.string(object)
    }

    /// With `entry` added – the last 100 kept, `modifiedAt` moved on.
    public func appending(_ entry: Entry) -> PlanBasisLog {
        var copy = self
        copy.entries = PlanBasisLog.trimmed(entries + [entry])
        copy.modifiedAt = max(modifiedAt, entry.at)
        return copy
    }

    /// Two copies joined (two devices wrote before they synced): every change once, oldest first, the last 100.
    public func merged(with other: PlanBasisLog) -> PlanBasisLog {
        var copy = self
        var seen = Set(entries.map(PlanBasisLog.identity))
        var all = entries
        for entry in other.entries where seen.insert(PlanBasisLog.identity(entry)).inserted { all.append(entry) }
        copy.entries = PlanBasisLog.trimmed(all)
        copy.modifiedAt = max(modifiedAt, other.modifiedAt)
        for (key, value) in other.unknown where copy.unknown[key] == nil { copy.unknown[key] = value }
        return copy
    }

    /// "Stand 01.12.2026 · 12 Änderungen" – the day of the latest change; "Noch keine Änderungen" without one.
    public func headline(timeZone: TimeZone = .current) -> String {
        guard let last = entries.max(by: { $0.at < $1.at }) else { return "Noch keine Änderungen" }
        let day = PlanBasis.dateLabel(DayKey(date: last.at, timeZone: timeZone))
        return "Stand \(day) · \(Format.count(entries.count, "Änderung", "Änderungen"))"
    }

    /// The change a save makes: "neu" without a stored copy, "entfernt" when it goes to the trash, else "geändert";
    /// nil when nothing the owner sees changed (title, text, kind, dates, order, trash).
    public static func action(old: PlanBasisEntry?, new: PlanBasisEntry) -> Action? {
        guard let old else { return .added }
        if old.deletedAt == nil, new.deletedAt != nil { return .removed }
        if old.deletedAt != nil, new.deletedAt == nil { return .added }
        let same = old.title == new.title && old.text == new.text && old.kindText == new.kindText && old.from == new.from
            && old.to == new.to && old.order == new.order && old.deletedAt == new.deletedAt
        return same ? nil : .changed
    }

    static func identity(_ entry: Entry) -> String {
        "\(JSONText.timestamp(entry.at))|\(entry.device)|\(entry.actionText)|\(entry.title)"
    }

    static func trimmed(_ entries: [Entry]) -> [Entry] {
        let sorted = entries.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)
        return Array(sorted.suffix(limit))
    }
}

/// The plan basis for one target week – section B of the planning prompt (§1.1.3).
public enum PlanBasis {
    /// "Demnächst" looks this many days past the target week (6 weeks).
    public static let upcomingDays = 42

    /// The sections in the prompt's order: not in the trash, by `order`, then title.
    public static func live(_ entries: [PlanBasisEntry]) -> [PlanBasisEntry] {
        entries.filter { $0.deletedAt == nil }.sorted { a, b in
            (a.order, a.title.lowercased(), a.id) < (b.order, b.title.lowercased(), b.id)
        }
    }

    /// The sections that apply in `week`: their range touches the week (no dates: always). Empty title and text: left out.
    public static func applicable(for week: WeekKey, entries: [PlanBasisEntry]) -> [PlanBasisEntry] {
        live(entries).filter { $0.touches(week) && !isBlank($0) }
    }

    /// "Demnächst": sections and appointments that begin within the 6 weeks after `week`, by start.
    public static func upcoming(after week: WeekKey, entries: [PlanBasisEntry]) -> [PlanBasisEntry] {
        let last = week.sunday.adding(days: upcomingDays)
        return live(entries).filter { entry in
            guard let start = entry.start, !isBlank(entry) else { return false }
            return start > week.sunday && start <= last
        }.enumerated().sorted { ($0.element.start ?? week.sunday, $0.offset) < ($1.element.start ?? week.sunday, $1.offset) }.map(\.element)
    }

    /// The text of section B for `week` (the target week, never the export date): every section that applies, with
    /// its date limits inside the week ("gilt ab Fr 15.01.", "gilt bis Do 14.01."), a progression's week ("Woche 3
    /// von 13 dieses Zeitraums"), then "Demnächst". nil without any section (the prompt then says how to add one).
    /// `today` only marks an appointment of the week that is already over ("vorbei").
    public static func section(for week: WeekKey, entries: [PlanBasisEntry], today: DayKey) -> String? {
        let all = live(entries).filter { !isBlank($0) }
        guard !all.isEmpty else { return nil }
        let current = applicable(for: week, entries: all)
        let next = upcoming(after: week, entries: all)
        var out: [String] = []
        if current.isEmpty {
            out.append("Für \(week.label) gilt kein Abschnitt der Planbasis.")
        } else {
            out.append("Gilt in \(week.label) (\(week.rangeLabelWithYear)). Abschnitte mit Datum gelten nur in ihrem Zeitraum.")
            for entry in current {
                out.append("")
                out.append("### \(heading(entry, week: week, today: today))")
                let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { out.append(text) }
            }
        }
        if !next.isEmpty {
            out.append("")
            out.append("### Demnächst (gilt in \(week.label) noch nicht)")
            out.append(contentsOf: next.map { "- \(upcomingLine($0))" })
        }
        return out.joined(separator: "\n")
    }

    /// "Titel (Regel · gilt bis Do 14.01.)", "Titel (Termin · Mi 13.01.)", "Titel (Progression · Woche 2 von 13
    /// dieses Zeitraums)".
    static func heading(_ entry: PlanBasisEntry, week: WeekKey, today: DayKey) -> String {
        var parts = [entry.kind.label]
        if entry.kind == .appointment, let start = entry.start {
            let end = entry.end ?? start
            parts.append(start == end ? dayLabel(start) : "\(dayLabel(start))–\(dayLabel(end))")
            if end < today { parts.append("vorbei") }
        } else {
            if let start = entry.start, week.contains(start), start > week.monday { parts.append("gilt ab \(dayLabel(start))") }
            if let end = entry.end, week.contains(end), end < week.sunday { parts.append("gilt bis \(dayLabel(end))") }
            if let progression = entry.progressionText(week) { parts.append(progression) }
        }
        return "\(title(entry)) (\(parts.joined(separator: " · ")))"
    }

    /// "Fr 22.01.: Titel (Termin)", "ab Mo 25.01.: Titel (Regel)".
    static func upcomingLine(_ entry: PlanBasisEntry) -> String {
        guard let start = entry.start else { return "\(title(entry)) (\(entry.kind.label))" }
        let when = entry.kind == .appointment ? dayLabel(start) : "ab \(dayLabel(start))"
        return "\(when): \(title(entry)) (\(entry.kind.label))"
    }

    static func title(_ entry: PlanBasisEntry) -> String {
        let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? "Ohne Titel" : title
    }

    static func isBlank(_ entry: PlanBasisEntry) -> Bool {
        entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// "Fr 15.01."
    public static func dayLabel(_ day: DayKey) -> String {
        "\(day.weekday.short) \(Format.pad(day.day, 2)).\(Format.pad(day.month, 2))."
    }

    /// "15.01.2027"
    public static func dateLabel(_ day: DayKey) -> String {
        "\(Format.pad(day.day, 2)).\(Format.pad(day.month, 2)).\(day.year)"
    }

    /// "04.01.–04.04.2027"; "28.12.2026–04.04.2027" across a new year.
    public static func rangeLabel(_ from: DayKey, _ to: DayKey) -> String {
        let start = from.year == to.year ? "\(Format.pad(from.day, 2)).\(Format.pad(from.month, 2))." : dateLabel(from)
        return "\(start)–\(dateLabel(to))"
    }
}
