import Foundation

// Kv13: „Arbeitszeit und Projekte“ – a field of the planning form (kind `budget`) for the work week, in step 4 of „Woche
// mit Thalia planen“. It holds the available working time – hours typed in directly ("Fokus-PH") plus hours worked out
// from units ("8 Einheiten × 0,6 = 4,8 PH") – the units themselves (some only counted, some giving working time), and per
// project its results or targets and the hours of each kind assigned to it. The whole thing is one value of the field,
// stored as JSON in the week's form entry, so it carries over from the week before like every field: the person only
// changes what is different. All names are the person's own (set in the app); the defaults here are neutral.

/// The work week's time budget: available hours by kind, units, projects with their hours.
public struct WorkBudget: Codable, Equatable, Sendable {
    /// A kind of unit ("Einheiten"). With `hoursPerUnit` the units give working time ("1 Einheit = 0,6 PH").
    public struct Units: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var label: String
        public var count: Double?
        /// The working time one unit gives; nil: only counted.
        public var hoursPerUnit: Double?
        /// The name of that working time ("Kurs-PH"); empty: "<label> in PH".
        public var hoursLabel: String

        public init(id: String, label: String, count: Double? = nil, hoursPerUnit: Double? = nil, hoursLabel: String = "") {
            self.id = id
            self.label = label
            self.count = count
            self.hoursPerUnit = hoursPerUnit
            self.hoursLabel = hoursLabel
        }

        /// Gives working time (a factor above 0).
        public var givesHours: Bool { (hoursPerUnit ?? 0) > 0 }

        /// "Kurs-PH", or "Einheiten in PH" without an own name.
        public var hoursName: String {
            let own: String = hoursLabel.trimmingCharacters(in: .whitespaces)
            return own.isEmpty ? "\(WorkBudget.clean(label, fallback: "Einheiten")) in PH" : own
        }

        /// count × factor, nil without working time.
        public var hours: Double? {
            guard let factor = hoursPerUnit, factor > 0 else { return nil }
            return WorkBudget.rounded((count ?? 0) * factor)
        }

        enum CodingKeys: String, CodingKey { case id, label, count, hoursPerUnit, hoursLabel }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
            label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
            count = try c.decodeIfPresent(Double.self, forKey: .count)
            hoursPerUnit = try c.decodeIfPresent(Double.self, forKey: .hoursPerUnit)
            hoursLabel = try c.decodeIfPresent(String.self, forKey: .hoursLabel) ?? ""
        }
    }

    /// A project: its results or targets and the hours of each kind given to it.
    public struct Project: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var targets: String
        /// Hours by kind (`WorkBudget.directID` or a `Units.id`).
        public var hours: [String: Double]

        public init(id: String = UUID().uuidString, title: String, targets: String = "", hours: [String: Double] = [:]) {
            self.id = id
            self.title = title
            self.targets = targets
            self.hours = hours
        }

        /// All its hours.
        public var totalHours: Double { WorkBudget.rounded(hours.values.reduce(0, +)) }

        enum CodingKeys: String, CodingKey { case id, title, targets, hours }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
            title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
            targets = try c.decodeIfPresent(String.self, forKey: .targets) ?? ""
            hours = try c.decodeIfPresent([String: Double].self, forKey: .hours) ?? [:]
        }
    }

    /// A kind of working time: the hours typed in, or those of a unit kind.
    public struct HourKind: Equatable, Sendable, Identifiable {
        public var id: String
        public var label: String
        public var available: Double
        /// The units it comes from; nil for the hours typed in.
        public var units: Units?
    }

    public static let directID = "direkt"
    public static let defaultDirectLabel = "Fokus-PH"
    public static let defaultUnitsTitle = "Einheiten"

    public var version: Int
    /// The name of the hours typed in ("Fokus-PH").
    public var directLabel: String
    public var directHours: Double?
    /// The heading of the units ("Einheiten").
    public var unitsTitle: String
    public var units: [Units]
    public var projects: [Project]

    public init(directLabel: String = WorkBudget.defaultDirectLabel, directHours: Double? = nil,
                unitsTitle: String = WorkBudget.defaultUnitsTitle, units: [Units] = [], projects: [Project] = []) {
        version = 1
        self.directLabel = directLabel
        self.directHours = directHours
        self.unitsTitle = unitsTitle
        self.units = units
        self.projects = projects
    }

    enum CodingKeys: String, CodingKey { case version, directLabel, directHours, unitsTitle, units, projects }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        directLabel = try c.decodeIfPresent(String.self, forKey: .directLabel) ?? WorkBudget.defaultDirectLabel
        directHours = try c.decodeIfPresent(Double.self, forKey: .directHours)
        unitsTitle = try c.decodeIfPresent(String.self, forKey: .unitsTitle) ?? WorkBudget.defaultUnitsTitle
        units = try c.decodeIfPresent([Units].self, forKey: .units) ?? []
        projects = try c.decodeIfPresent([Project].self, forKey: .projects) ?? []
    }

    // MARK: Starting

    /// A first budget: the hours typed in, no units, one project per title (the work goal's categories).
    public static func starter(projects titles: [String]) -> WorkBudget {
        var seen: Set<String> = []
        let projects: [Project] = titles.map { clean($0, fallback: "") }.filter { !$0.isEmpty && seen.insert($0).inserted }
            .map { Project(title: $0) }
        return WorkBudget(projects: projects.isEmpty ? [Project(title: "Projekt 1")] : projects)
    }

    // MARK: Sums

    /// The hours typed in, then each unit kind that gives working time.
    public var hourKinds: [HourKind] {
        [HourKind(id: Self.directID, label: Self.clean(directLabel, fallback: Self.defaultDirectLabel),
                  available: Self.rounded(directHours ?? 0), units: nil)]
            + units.filter(\.givesHours).map { HourKind(id: $0.id, label: $0.hoursName, available: $0.hours ?? 0, units: $0) }
    }

    public var totalAvailable: Double { Self.rounded(hourKinds.reduce(0) { $0 + $1.available }) }

    /// The hours of `kind` given to projects.
    public func assigned(_ kind: String) -> Double {
        Self.rounded(projects.reduce(0) { $0 + ($1.hours[kind] ?? 0) })
    }

    /// Hours given to projects, of kinds that still exist.
    /// All units together ("14 geplant") – nil with fewer than two kinds of units.
    public var totalUnits: Double? {
        guard units.count > 1 else { return nil }
        return Self.rounded(units.reduce(0) { $0 + ($1.count ?? 0) })
    }

    public var totalAssigned: Double { Self.rounded(hourKinds.reduce(0) { $0 + assigned($1.id) }) }

    /// Available minus given (negative when more is given than there is).
    public func free(_ kind: String) -> Double {
        let available: Double = hourKinds.first { $0.id == kind }?.available ?? 0
        return Self.rounded(available - assigned(kind))
    }

    public var totalFree: Double { Self.rounded(totalAvailable - totalAssigned) }

    /// Some kind has more given than available.
    public var isOverbooked: Bool { hourKinds.contains { free($0.id) < 0 } }

    // MARK: Texts

    /// "24,8 PH verfügbar · 22 PH verteilt · 3 Projekte".
    public var summary: String {
        var parts: [String] = ["\(Self.text(totalAvailable)) PH verfügbar"]
        if totalAssigned > 0 { parts.append("\(Self.text(totalAssigned)) PH verteilt") }
        parts.append(projects.count == 1 ? "1 Projekt" : "\(projects.count) Projekte")
        return parts.joined(separator: " · ")
    }

    /// "Fokus-PH 20 + Kurs-PH 4,8 (8 Kurs-Einheiten × 0,6)".
    public var availableFormula: String {
        hourKinds.map { kind in
            var part: String = "\(kind.label) \(Self.text(kind.available))"
            if let units = kind.units, let factor = units.hoursPerUnit {
                part += " (\(Self.text(units.count ?? 0)) \(Self.clean(units.label, fallback: "Einheiten")) × \(Self.text(factor)))"
            }
            return part
        }.joined(separator: " + ")
    }

    /// The prompt's lines (without the leading "- "): available, units, each project, what is given and free.
    /// Two spaces per level in front mark a sub-line (a project's targets, nested as typed).
    public var promptLines: [String] {
        var out: [String] = ["Verfügbare Arbeitszeit: \(Self.text(totalAvailable)) PH = \(availableFormula)"]
        let counted: [String] = units.map { "\(Self.clean($0.label, fallback: "Einheiten")) \(Self.text($0.count ?? 0))" }
        if !counted.isEmpty {
            let total: String = totalUnits.map { "\(Self.text($0)) geplant – " } ?? ""
            out.append("\(Self.clean(unitsTitle, fallback: Self.defaultUnitsTitle)): " + total + counted.joined(separator: " · "))
        }
        let kinds: [HourKind] = hourKinds
        for project in projects {
            let hours: [String] = kinds.compactMap { kind in
                guard let value = project.hours[kind.id], value > 0 else { return nil }
                return "\(kind.label) \(Self.text(value))"
            }
            var line: String = "Projekt „\(Self.clean(project.title, fallback: "Ohne Titel"))“: "
            line += hours.isEmpty ? "keine PH zugewiesen" : "\(Self.text(project.totalHours)) PH (" + hours.joined(separator: " · ") + ")"
            let targets: [String] = Self.outline(project.targets)
            if !targets.isEmpty { line += " – Ergebnisse/Targets:" }
            out.append(line)
            out += targets.map { "  " + $0 }
        }
        let given: [String] = kinds.map { "\($0.label) \(Self.text(assigned($0.id))) von \(Self.text($0.available))" }
        var tail: String = "Zugewiesen: " + given.joined(separator: " · ")
        tail += totalFree >= 0 ? " · frei \(Self.text(totalFree)) PH" : " · \(Self.text(-totalFree)) PH mehr verteilt als verfügbar"
        out.append(tail)
        return out
    }

    /// Typed lines as an outline: empty lines dropped, a leading "- ", "* " or "• " taken off, and two spaces (or a tab)
    /// in front kept as one level deeper.
    static func outline(_ text: String) -> [String] {
        text.components(separatedBy: .newlines).compactMap { raw in
            let expanded: String = raw.replacingOccurrences(of: "\t", with: "  ")
            let lead: Int = expanded.prefix { $0 == " " }.count
            var bare: String = expanded.trimmingCharacters(in: .whitespaces)
            for bullet in ["- ", "* ", "• "] where bare.hasPrefix(bullet) {
                bare = String(bare.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            }
            guard !bare.isEmpty else { return nil }
            return String(repeating: "  ", count: min(lead / 2, 3)) + bare
        }
    }

    // MARK: Stored form

    /// The JSON the field stores (sorted keys, so an unchanged budget stays the same text).
    public var encoded: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The budget a field's value holds; nil for anything else (an empty or hand-written value).
    public static func decode(_ text: String) -> WorkBudget? {
        let trimmed: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(WorkBudget.self, from: data)
    }

    // MARK: Numbers

    /// "20", "4,8", "0.6", "1.234,5" → a number; empty or not a number → nil. Negative numbers count as 0.
    public static func number(_ text: String) -> Double? {
        var t: String = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        if t.contains(",") {
            t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        }
        guard let value = Double(t), value.isFinite else { return nil }
        return max(0, value)
    }

    /// "4,8", "20", "0,25" – German, at most two decimals.
    public static func text(_ value: Double) -> String { Format.number(rounded(value)) }

    /// To two decimals, so 8 × 0,6 is 4,8 and not 4,800000000000001.
    public static func rounded(_ value: Double) -> Double { (value * 100).rounded() / 100 }

    /// One line, single spaces; `fallback` when empty.
    public static func clean(_ text: String, fallback: String) -> String {
        let one: String = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return one.isEmpty ? fallback : one
    }
}
