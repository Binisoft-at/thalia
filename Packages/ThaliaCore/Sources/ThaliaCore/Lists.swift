import Foundation

// Lists (TASKS-v10 §1.3): books and the like. A list entry holds only scalar fields; every page reached
// is its own dated record (`list.progress.<day>.<uuid>`), so progress can be entered for any day –
// also afterwards – and two devices never overwrite each other. `ListMath` turns the readings into
// amounts per day (the increase over the previous reading, never negative), which also feed measures
// with the source `list:<kind>` ("20 Seiten lesen").

/// A list entry: a book, a course, a film …
public struct ListItem: SettingRecord, Equatable {
    public static let prefix = SettingKeys.listItem
    public static let fieldNames: Set<String> = ["id", "kind", "title", "subtitle", "total", "unit", "startAt", "startedOn", "finishedOn",
                                                 "abandoned", "result", "note", "position", "createdAt", "modifiedAt", "deletedAt"]

    public var id: String
    /// "Buch" (default), "Kurs", "Film", "Podcast" … – free text.
    public var kind: String
    public var title: String
    /// The author ("Autor:in").
    public var subtitle: String
    /// The size (pages of a book), nil when unknown.
    public var total: Double?
    /// The unit of `total` and of every reading ("Seiten").
    public var unit: String
    /// v11 P1.12: "Schon gelesen bis Seite" – where the entry started; it doesn't count as read (the first
    /// reading counts from here), nil = from 0. Older builds keep the field but count without it.
    public var startAt: Double?
    public var startedOn: DayKey?
    public var finishedOn: DayKey?
    /// Stopped without finishing.
    public var abandoned: Bool
    /// The result it counts for ("zählt für"), nil = by its kind.
    public var resultID: String?
    public var note: String
    public var position: Double
    public var createdAt: Date?
    public var modifiedAt: Date
    public var deletedAt: Date?
    public var unknown: [String: JSONValue]

    public init(id: String = ListItem.newID(), kind: String = ListItem.defaultKind, title: String, subtitle: String = "", total: Double? = nil,
                unit: String? = nil, startAt: Double? = nil, startedOn: DayKey? = nil, finishedOn: DayKey? = nil, abandoned: Bool = false,
                resultID: String? = nil, note: String = "", position: Double = 0, createdAt: Date? = nil, modifiedAt: Date = Date(),
                deletedAt: Date? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.total = total
        self.unit = unit ?? ListItem.defaultUnit(kind: kind)
        self.startAt = startAt.flatMap { $0 > 0 ? $0 : nil }
        self.startedOn = startedOn
        self.finishedOn = finishedOn
        self.abandoned = abandoned
        self.resultID = resultID
        self.note = note
        self.position = position
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.deletedAt = deletedAt
        unknown = [:]
    }

    public init(fields object: [String: JSONValue]) {
        let f = RecordFields(object)
        id = f.text("id")
        kind = f.optional("kind") ?? ListItem.defaultKind
        title = f.text("title")
        subtitle = f.text("subtitle")
        total = f.number("total").flatMap { $0 > 0 ? $0 : nil }
        unit = f.optional("unit") ?? ListItem.defaultUnit(kind: kind)
        startAt = f.number("startAt").flatMap { $0 > 0 ? $0 : nil }
        startedOn = f.day("startedOn")
        finishedOn = f.day("finishedOn")
        abandoned = f.bool("abandoned") ?? false
        resultID = f.optional("result")
        note = f.text("note")
        position = f.number("position") ?? 0
        createdAt = f.date("createdAt")
        modifiedAt = f.date("modifiedAt") ?? Date(timeIntervalSince1970: 0)
        deletedAt = f.date("deletedAt")
        unknown = ListItem.unknownFields(in: object)
    }

    public var fields: [String: JSONValue] {
        var w = FieldWriter()
        w.set("id", id)
        w.set("kind", kind)
        w.set("title", title)
        w.set("subtitle", subtitle)
        w.set("total", total)
        w.set("unit", unit)
        w.set("startAt", startAt)
        w.set("startedOn", startedOn)
        w.set("finishedOn", finishedOn)
        w.set("abandoned", abandoned)
        w.set("result", resultID)
        w.set("note", note)
        w.set("position", position)
        w.set("createdAt", createdAt)
        w.set("modifiedAt", modifiedAt)
        w.set("deletedAt", deletedAt)
        return w.object
    }

    public init(from decoder: Decoder) throws { try self.init(settingFrom: decoder) }
    public func encode(to encoder: Encoder) throws { try encodeSetting(to: encoder) }

    public static let defaultKind = "Buch"
    /// The kinds offered (free text is fine too).
    public static let kindSuggestions = ["Buch", "Hörbuch", "Kurs", "Film", "Serie", "Podcast", "Artikel"]

    /// "Seiten" for books, "Minuten" for audio books and podcasts, "Lektionen" for courses, "Folgen" for series.
    public static func defaultUnit(kind: String) -> String {
        switch kindKey(kind) {
        case "hoerbuch", "podcast": return "Minuten"
        case "kurs": return "Lektionen"
        case "serie": return "Folgen"
        case "film": return "Minuten"
        default: return "Seiten"
        }
    }

    /// The kind as it appears in a source: "Buch" → "buch", "Hörbuch" → "hoerbuch".
    public static func kindKey(_ kind: String) -> String { PlanCSV.slug(kind.trimmingCharacters(in: .whitespaces)) }

    /// "buch" → "Buch", "hoerbuch" → "Hörbuch" (a suggestion if it is one, else the key capitalized).
    public static func kindTitle(_ key: String) -> String {
        if let suggestion = kindSuggestions.first(where: { kindKey($0) == key }) { return suggestion }
        return ExchangeSourceInfo.displayName(key)
    }

    /// Of this kind ("Buch" ~ "buch").
    public func isKind(_ key: String) -> Bool { ListItem.kindKey(kind) == ListItem.kindKey(key) }

    /// "Titel · Autor:in"
    public var label: String { subtitle.isEmpty ? title : "\(title) · \(subtitle)" }
}

/// A reading on a day: "bis Seite 120".
public struct ListProgress: SettingRecord, SettingChild, Equatable {
    public static let prefix = SettingKeys.listProgress
    public static let fieldNames: Set<String> = ["id", "day", "item", "reached", "note", "modifiedAt", "deletedAt"]

    public var id: String
    public var day: DayKey
    public var itemID: String
    /// The page (or minute, lesson …) reached.
    public var reached: Double
    public var note: String
    public var modifiedAt: Date
    public var deletedAt: Date?
    public var unknown: [String: JSONValue]

    public init(id: String = ListProgress.newID(), day: DayKey, itemID: String, reached: Double, note: String = "", modifiedAt: Date = Date(),
                deletedAt: Date? = nil) {
        self.id = id
        self.day = day
        self.itemID = itemID
        self.reached = reached
        self.note = note
        self.modifiedAt = modifiedAt
        self.deletedAt = deletedAt
        unknown = [:]
    }

    public init(fields object: [String: JSONValue]) {
        let f = RecordFields(object)
        id = f.text("id")
        day = f.day("day") ?? DayKey(ordinal: 0)
        itemID = f.text("item")
        reached = max(0, f.number("reached") ?? 0)
        note = f.text("note")
        modifiedAt = f.date("modifiedAt") ?? Date(timeIntervalSince1970: 0)
        deletedAt = f.date("deletedAt")
        unknown = ListProgress.unknownFields(in: object)
    }

    public var fields: [String: JSONValue] {
        var w = FieldWriter()
        w.set("id", id)
        w.set("day", day)
        w.set("item", itemID)
        w.set("reached", reached)
        w.set("note", note)
        w.set("modifiedAt", modifiedAt)
        w.set("deletedAt", deletedAt)
        return w.object
    }

    public init(from decoder: Decoder) throws { try self.init(settingFrom: decoder) }
    public func encode(to encoder: Encoder) throws { try encodeSetting(to: encoder) }

    /// "list.progress.2026-11-17.<uuid>" – moving a reading to another day is a new key.
    public var settingKey: String { SettingKeys.dated(ListProgress.prefix, day: day, id: id) }
    public var parentID: String { itemID }

    public mutating func adopt(settingKey: String) {
        guard settingKey.hasPrefix(ListProgress.prefix) else { return }
        let parts = settingKey.dropFirst(ListProgress.prefix.count).split(separator: ".", maxSplits: 1)
        if day.ordinal == 0, let first = parts.first, let parsed = DayKey(String(first)) { day = parsed }
        if id.isEmpty, parts.count == 2 { id = String(parts[1]) }
    }
}

/// Derived from an entry and its readings.
public enum ListStatus: String, CaseIterable, Sendable {
    case planned, running, finished, abandoned

    /// "Geplant", "Läuft", "Fertig", "Abgebrochen" – the sections of the reading list.
    public var label: String {
        switch self {
        case .planned: "Geplant"
        case .running: "Läuft"
        case .finished: "Fertig"
        case .abandoned: "Abgebrochen"
        }
    }
}

public enum ListMath {
    /// The readings of one entry that count: not in the trash, one per day (the last saved), by day.
    public static func readings(_ progress: [ListProgress], itemID: String) -> [ListProgress] {
        var byDay: [DayKey: ListProgress] = [:]
        for reading in progress where reading.itemID == itemID && reading.deletedAt == nil {
            if let current = byDay[reading.day], (current.modifiedAt, current.reached) >= (reading.modifiedAt, reading.reached) { continue }
            byDay[reading.day] = reading
        }
        return byDay.keys.sorted().compactMap { byDay[$0] }
    }

    /// The amount per day of one entry: the increase over the highest earlier reading – in day order,
    /// whenever it was entered, never negative (a lower reading counts 0, the next one counts from the
    /// highest so far). The sum is the highest reading. `startAt` (v11 P1.12, "Schon gelesen bis Seite"):
    /// the first reading counts from there, not from 0.
    public static func dailyAmounts(itemID: String, progress: [ListProgress], startAt: Double? = nil) -> [DayKey: Double] {
        var result: [DayKey: Double] = [:]
        var highest = max(0, startAt ?? 0)
        for reading in readings(progress, itemID: itemID) {
            let amount = max(0, reading.reached - highest)
            highest = max(highest, reading.reached)
            if amount > 0 { result[reading.day] = amount }
        }
        return result
    }

    /// The amount per day of all entries (of `kind`, e.g. "buch"; nil = every kind) not in the trash.
    public static func dailyAmounts(items: [ListItem], progress: [ListProgress], kind: String? = nil) -> [DayKey: Double] {
        var result: [DayKey: Double] = [:]
        // Audit v12: the readings grouped once – each book scanned all readings of the year before.
        let byItem: [String: [ListProgress]] = Dictionary(grouping: progress, by: \.itemID)
        for item in items where item.deletedAt == nil && (kind.map(item.isKind) ?? true) {
            let own: [ListProgress] = byItem[item.id] ?? []
            for (day, amount) in dailyAmounts(itemID: item.id, progress: own, startAt: item.startAt) { result[day, default: 0] += amount }
        }
        return result
    }

    /// The highest reading of an entry up to `day` (nil = all), nil without readings.
    public static func reached(itemID: String, progress: [ListProgress], through day: DayKey? = nil) -> Double? {
        let counted = readings(progress, itemID: itemID).filter { day == nil || $0.day <= day! }
        return counted.map(\.reached).max()
    }

    /// The latest reading's day.
    public static func lastReadingDay(itemID: String, progress: [ListProgress]) -> DayKey? {
        readings(progress, itemID: itemID).last?.day
    }

    /// Where an entry stands up to `day` (nil = all, v11 P1.12): the highest reading, at least `startAt`;
    /// 0 without either. The base for "+ Seiten" and the book's texts.
    public static func current(_ item: ListItem, progress: [ListProgress], through day: DayKey? = nil) -> Double {
        max(reached(itemID: item.id, progress: progress, through: day) ?? 0, item.startAt ?? 0)
    }

    /// Share of `total` reached, 0…1; 1 once finished; nil without a total.
    public static func fraction(_ item: ListItem, progress: [ListProgress]) -> Double? {
        if item.finishedOn != nil { return 1 }
        guard let total = item.total, total > 0 else { return nil }
        return min(1, current(item, progress: progress) / total)
    }

    /// Planned without readings and start, running with them (or a `startAt`, v11), finished with
    /// `finishedOn`, abandoned.
    public static func status(_ item: ListItem, progress: [ListProgress]) -> ListStatus {
        if item.abandoned { return .abandoned }
        if item.finishedOn != nil { return .finished }
        if item.startedOn != nil || (item.startAt ?? 0) > 0 || reached(itemID: item.id, progress: progress) != nil { return .running }
        return .planned
    }

    /// "bis Seite = total" suggests "fertig" (a `startAt` at the end too, v11).
    public static func suggestsFinish(_ item: ListItem, reached: Double) -> Bool {
        guard let total = item.total, total > 0, item.finishedOn == nil, !item.abandoned else { return false }
        return max(reached, item.startAt ?? 0) >= total - 1e-9
    }

    /// Entries finished from `start` through `end` (not abandoned, not in the trash), oldest first.
    /// `kind`: only that kind; `resultID`: only those counting for it.
    public static func finished(_ items: [ListItem], from start: DayKey, through end: DayKey, kind: String? = nil,
                                resultID: String? = nil) -> [ListItem] {
        items.filter { item in
            guard item.deletedAt == nil, !item.abandoned, let day = item.finishedOn, day >= start, day <= end else { return false }
            if let kind, !item.isKind(kind) { return false }
            if let resultID, item.resultID != resultID { return false }
            return true
        }.sorted { ($0.finishedOn ?? DayKey(ordinal: 0), $0.title) < ($1.finishedOn ?? DayKey(ordinal: 0), $1.title) }
    }

    /// The amount read from `start` through `end`.
    public static func amount(items: [ListItem], progress: [ListProgress], kind: String? = nil, from start: DayKey, through end: DayKey) -> Double {
        dailyAmounts(items: items, progress: progress, kind: kind).filter { $0.key >= start && $0.key <= end }.values.reduce(0, +)
    }

    /// The amount read per week ("Seiten je Woche").
    public static func perWeek(items: [ListItem], progress: [ListProgress], kind: String? = nil) -> [WeekKey: Double] {
        var result: [WeekKey: Double] = [:]
        for (day, amount) in dailyAmounts(items: items, progress: progress, kind: kind) { result[day.week, default: 0] += amount }
        return result
    }

    /// Day values of the measures with a `list:<kind>` source on `days` (computed, like Health values –
    /// pass them as `external` to `Measures.merged`).
    public static func entries(for measures: [MeasureRecord], items: [ListItem], progress: [ListProgress], days: [DayKey]) -> [EntryRecord] {
        var result: [EntryRecord] = []
        var amounts: [String: [DayKey: Double]] = [:]
        var done: Set<String> = []
        for measure in measures {
            guard let kind = measure.source.listKind else { continue }
            let daily = amounts[kind] ?? dailyAmounts(items: items, progress: progress, kind: kind)
            amounts[kind] = daily
            for day in days {
                guard let amount = daily[day], amount > 0, done.insert("\(measure.code)|\(day.string)").inserted else { continue }
                result.append(EntryRecord(code: measure.code, day: day, value: amount))
            }
        }
        return result
    }

    /// "120 von 320 Seiten · 38 %", "120 Seiten" without a total, "320 Seiten · fertig" – from `current`, so
    /// a book started with "Schon gelesen bis Seite 120" shows 120, not "noch nicht begonnen" (v11, KR3-12).
    public static func progressText(_ item: ListItem, progress: [ListProgress]) -> String {
        let shown = current(item, progress: progress)
        let reached: Double? = shown > 0 || self.reached(itemID: item.id, progress: progress) != nil ? shown : nil
        let unit = item.unit.isEmpty ? "" : " " + item.unit
        if item.finishedOn != nil {
            let total = item.total ?? reached
            return total.map { "\(Format.number($0, decimals: 0))\(unit) · fertig" } ?? "fertig"
        }
        guard let reached else { return item.total.map { "\(Format.number($0, decimals: 0))\(unit)" } ?? "noch nicht begonnen" }
        guard let total = item.total, total > 0 else { return "\(Format.number(reached, decimals: 0))\(unit)" }
        let percent = Int((min(1, reached / total) * 100).rounded())
        return "\(Format.number(reached, decimals: 0)) von \(Format.number(total, decimals: 0))\(unit) · \(percent) %"
    }
}

// MARK: Books of a day (v18, Kv11)

/// One book on a day, for the daily reading rows: "Klarer Kopf · S. 120 von 320 · 38 %" and "+12" read that day.
public struct ListDayBook: Equatable, Sendable, Identifiable {
    public var id: String { item.id }
    public let item: ListItem
    /// Where the book stands at the end of the day (at least "Schon gelesen bis Seite").
    public let reached: Double
    /// Read that day (the increase over the highest earlier reading), 0 when not read.
    public let amount: Double
    /// Finished on that day.
    public let finishedThatDay: Bool

    public init(item: ListItem, reached: Double, amount: Double, finishedThatDay: Bool) {
        self.item = item
        self.reached = reached
        self.amount = amount
        self.finishedThatDay = finishedThatDay
    }

    /// "S. 120 von 320 · 38 %", "S. 120", "120 von 30 Kapitel · …", "320 Seiten · fertig", "noch nicht begonnen".
    public var progressText: String {
        if finishedThatDay || item.finishedOn != nil {
            let total = item.total ?? reached
            return total > 0 ? "\(Format.number(total, decimals: 0))\(unitSuffix) · fertig" : "fertig"
        }
        guard reached > 0 else { return "noch nicht begonnen" }
        let isPages = ListItem.kindKey(item.unit) == "seiten"
        let shown = Format.number(reached, decimals: 0)
        guard let total = item.total, total > 0 else { return isPages ? "S. \(shown)" : "\(shown)\(unitSuffix)" }
        let percent = Int((min(1, reached / total) * 100).rounded())
        let base = isPages ? "S. \(shown) von \(Format.number(total, decimals: 0))" : "\(shown) von \(Format.number(total, decimals: 0))\(unitSuffix)"
        return "\(base) · \(percent) %"
    }

    /// "+12" – nil when nothing was read that day.
    public var amountText: String? {
        amount > 0 ? "+\(Format.number(amount, decimals: 0))" : nil
    }

    /// "Klarer Kopf, Seite 120 von 320, heute 12 Seiten gelesen" (VoiceOver).
    public func spoken(isToday: Bool) -> String {
        var parts: [String] = [item.title, progressText.replacingOccurrences(of: "S. ", with: "Seite ")]
        if amount > 0 {
            let unit = item.unit.isEmpty ? "" : " " + item.unit
            parts.append("\(isToday ? "heute" : "an dem Tag") \(Format.number(amount, decimals: 0))\(unit) gelesen")
        }
        return parts.joined(separator: ", ")
    }

    private var unitSuffix: String { item.unit.isEmpty ? "" : " " + item.unit }
}

extension ListMath {
    /// The books of `day` (Kv11: "welche Bücher lese ich gerade"): every entry read that day, plus the ones
    /// running then – started on or before the day (a reading, a start day or "Schon gelesen bis Seite"), not
    /// finished before it, not abandoned, not in the trash. Read that day first (most first), then the one read
    /// last, then the list order. `kind` (e.g. "buch") limits it; `limit` caps the rows (0 = all).
    public static func dayBooks(items: [ListItem], progress: [ListProgress], kind: String? = nil, day: DayKey,
                                limit: Int = 4) -> [ListDayBook] {
        let byItem: [String: [ListProgress]] = Dictionary(grouping: progress, by: \.itemID)
        var rows: [(book: ListDayBook, last: DayKey?)] = []
        for item in items where item.deletedAt == nil && (kind.map(item.isKind) ?? true) {
            let own: [ListProgress] = byItem[item.id] ?? []
            let amount: Double = dailyAmounts(itemID: item.id, progress: own, startAt: item.startAt)[day] ?? 0
            let readThrough: DayKey? = readings(own, itemID: item.id).last { $0.day <= day }?.day
            let finishedThatDay = item.finishedOn == day
            if amount <= 0 && !finishedThatDay {
                if item.abandoned { continue }
                if let finished = item.finishedOn, finished < day { continue }
                let started: Bool = readThrough != nil || (item.startedOn.map { $0 <= day } ?? false)
                    || (item.startedOn == nil && (item.startAt ?? 0) > 0)
                guard started else { continue }
            }
            let reached: Double = current(item, progress: own, through: day)
            rows.append((ListDayBook(item: item, reached: reached, amount: amount, finishedThatDay: finishedThatDay), readThrough))
        }
        rows.sort { a, b in
            if (a.book.amount > 0) != (b.book.amount > 0) { return a.book.amount > 0 }
            if a.book.amount != b.book.amount { return a.book.amount > b.book.amount }
            let lastA = a.last?.ordinal ?? Int.min, lastB = b.last?.ordinal ?? Int.min
            if lastA != lastB { return lastA > lastB }
            return (a.book.item.position, a.book.item.title) < (b.book.item.position, b.book.item.title)
        }
        let books = rows.map(\.book)
        return limit > 0 ? Array(books.prefix(limit)) : books
    }
}

extension ListMath {
    /// Kv11: whether a daily item is about reading and which entries it shows. A link to a `list:<kind>` source
    /// decides ("buch"); without one a title with a reading word ("Lesen", "Buch", "Bücher", "Lektüre",
    /// "Hörbuch", "reading") shows every running entry – "" stands for every kind. nil: not a reading item.
    public static func readingRowKind(title: String, linkedKind: String?) -> String? {
        if let linkedKind, !linkedKind.isEmpty { return linkedKind }
        let words = title.lowercased().split { !$0.isLetter }.map(String.init)
        let reading: Set<String> = ["lesen", "lese", "liest", "buch", "bücher", "buecher", "lektüre", "lektuere", "hörbuch",
                                    "hoerbuch", "read", "reading", "book", "books"]
        if words.contains(where: { reading.contains($0) }) { return "" }
        return nil
    }
}
