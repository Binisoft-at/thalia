import Foundation

// v14 (TASKS-v14): what the connected apps delivered for a day, in plain lines – "Aus den Apps" on the day page,
// "Heute im Blick" and the menu bar. Computed from the inbox, never stored; nothing here counts (counting stays in
// `ExchangeDerivation`). Facts from Apple Health, unknown kinds and the year-goal figures (net worth, savings rate,
// account balances) are left out.

/// One app's day: "Theo · 4,5 PH · 6 Aufgaben", "Finn · Ausgaben 42,30 €" with its groups, "Nina · 1.850 kcal" …
public struct AppDayDigest: Equatable, Sendable, Identifiable {
    public struct Line: Equatable, Sendable, Identifiable {
        public enum Kind: String, Sendable {
            case powerHours, tasks, spending, spendingGroup, workout, cardio, metric, habit
        }

        public var id: String
        public var kind: Kind
        /// "Power-Hours", "Ausgaben", "Lebensmittel", "Push", "Kalorien", "Protein-Ziel erreicht"
        public var title: String
        /// "4,5 PH", "42,30 €", "1.850 kcal", "6"; nil for a workout without minutes or a habit.
        public var value: String?
        /// A short addition: the one group of a day's spending ("Lebensmittel"), "Cardio" for a cardio part.
        public var detail: String?
        /// The number behind `value` (PH, €, the metric's unit, the count of tasks).
        public var amount: Double?

        public init(id: String, kind: Kind, title: String, value: String? = nil, detail: String? = nil, amount: Double? = nil) {
            self.id = id
            self.kind = kind
            self.title = title
            self.value = value
            self.detail = detail
            self.amount = amount
        }
    }

    /// "finn"
    public var source: String
    /// "Finn"
    public var name: String
    public var lines: [Line]

    public var id: String { source }

    public init(source: String, name: String, lines: [Line]) {
        self.source = source
        self.name = name
        self.lines = lines
    }

    /// The day's spending in € (nil without a spending fact).
    public var spending: Double? { lines.first { $0.kind == .spending }?.amount }

    /// The day's spending by group ("Lebensmittel" 23,40 €), largest first; one entry when there is one group.
    public var spendingGroups: [(title: String, amount: Double)] {
        let groups = lines.filter { $0.kind == .spendingGroup }
        if !groups.isEmpty { return groups.map { ($0.title, $0.amount ?? 0) } }
        guard let total = lines.first(where: { $0.kind == .spending }) else { return [] }
        return [(total.detail ?? "ohne Angabe", total.amount ?? 0)]
    }

    /// The day's power-hours (nil without a `ph` fact).
    public var powerHours: Double? { lines.first { $0.kind == .powerHours }?.amount }

    /// The order on screens: Theo, Finn, Nina, George, Maria, Serena, then the others by name.
    public static let preferredOrder: [String] = ["theo", "finn", "nina", "george", "maria", "serena"]

    /// Every source with something for `day`, in `preferredOrder`. `inbox` may hold other days (they are skipped)
    /// and older copies of a file (the preferred one counts, as everywhere).
    public static func day(_ day: DayKey, inbox: [ExchangeDayFile], sourceNames: [String: String] = [:]) -> [AppDayDigest] {
        var result: [AppDayDigest] = []
        for file in ExchangeDerivation.latest(inbox) where file.day == day.string {
            let source = BinisoftExchange.sourceID(file.source)
            let lines = lines(file.facts.filter { $0.isFromApp && $0.isKnown })
            guard !lines.isEmpty else { continue }
            let name = sourceNames[source] ?? ExchangeSourceInfo.displayName(source)
            result.append(AppDayDigest(source: source, name: name, lines: lines))
        }
        return result.sorted { a, b in
            let ia = preferredOrder.firstIndex(of: a.source) ?? preferredOrder.count
            let ib = preferredOrder.firstIndex(of: b.source) ?? preferredOrder.count
            return ia != ib ? ia < ib : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// One source's facts of a day as lines: power-hours, tasks, spending (with its groups), workouts, cardio parts,
    /// the metrics in `ExchangeMetric.table` order, habits.
    static func lines(_ facts: [ExchangeFact]) -> [Line] {
        var lines: [Line] = []
        func add(_ kind: Line.Kind, _ title: String, value: String? = nil, detail: String? = nil, amount: Double? = nil) {
            lines.append(Line(id: "\(lines.count)", kind: kind, title: title, value: value, detail: detail, amount: amount))
        }

        let hours = facts.filter { $0.knownKind == .powerHours }.compactMap(\.powerHoursValue).reduce(0, +)
        if hours > 1e-9 { add(.powerHours, "Power-Hours", value: Format.powerHours(hours), amount: hours) }

        let tasks = facts.filter { $0.knownKind == .taskDone }.count
        if tasks > 0 { add(.tasks, tasks == 1 ? "Aufgabe erledigt" : "Aufgaben erledigt", value: "\(tasks)", amount: Double(tasks)) }

        var groups: [(title: String, amount: Double)] = []
        for fact in AppSource.ordered(facts.filter { $0.knownKind == .spending }) {
            guard let value = fact.value, value.isFinite else { continue }
            let title = name(of: fact, fallback: "ohne Angabe")
            if let index = groups.firstIndex(where: { $0.title == title }) {
                groups[index].amount += value
            } else {
                groups.append((title, value))
            }
        }
        if !groups.isEmpty {
            let total = groups.map(\.amount).reduce(0, +)
            add(.spending, "Ausgaben", value: Format.euro(total), detail: groups.count == 1 ? groups[0].title : nil, amount: total)
            if groups.count > 1 {
                let sorted = groups.enumerated().sorted { a, b in
                    a.element.amount != b.element.amount ? a.element.amount > b.element.amount : a.offset < b.offset
                }
                for group in sorted.map(\.element) {
                    add(.spendingGroup, group.title, value: Format.euro(group.amount), amount: group.amount)
                }
            }
        }

        for fact in AppSource.ordered(facts.filter { $0.knownKind == .workoutDone }) {
            add(.workout, title(of: fact, fallback: "Workout"), value: minutes(fact), amount: fact.value)
        }
        for fact in AppSource.ordered(facts.filter { $0.knownKind == .cardioDone }) {
            add(.cardio, title(of: fact, fallback: "Cardio"), value: minutes(fact), detail: "Cardio", amount: fact.value)
        }

        for metric in ExchangeMetric.table where !AppSource.resultOnlyKinds.contains(metric.id) {
            let matching = AppSource.ordered(facts.filter { $0.knownKind == .value && $0.knownMetric == metric })
            let values = matching.compactMap(\.value).filter(\.isFinite)
            guard !values.isEmpty else { continue }
            let value = metric.agg == .sum ? values.reduce(0, +) : (values.last ?? 0)
            add(.metric, metric.title, value: metricText(value, unit: metric.unit), amount: value)
        }

        var habits: Set<String> = []
        for fact in AppSource.ordered(facts.filter { $0.knownKind == .habitDone }) {
            let title = name(of: fact, fallback: "Erledigt")
            guard habits.insert(title).inserted else { continue }
            add(.habit, title)
        }
        return lines
    }

    /// A group's or habit's name: `refTitle`, else `title`, else `ref`.
    static func name(of fact: ExchangeFact, fallback: String) -> String {
        for text in [fact.refTitle, fact.title ?? "", fact.ref] {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return fallback
    }

    /// A workout's name: its `title` (the session), else the template's.
    static func title(of fact: ExchangeFact, fallback: String) -> String {
        for text in [fact.title ?? "", fact.refTitle] {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return fallback
    }

    /// "45 min" for a workout written with minutes; nil otherwise.
    static func minutes(_ fact: ExchangeFact) -> String? {
        guard let value = fact.value, value.isFinite, value > 0, fact.isInMinutes else { return nil }
        return Format.duration(minutes: Int(value.rounded()))
    }

    /// "1.850 kcal", "120 g", "2,1 l" (water from 1.000 ml on), "78,4 kg", "45 min".
    static func metricText(_ value: Double, unit: String) -> String {
        if Units.normalized(unit) == "ml", value >= 1000 { return Format.measure(value / 1000, unit: "l") }
        return Format.measure(value, unit: unit)
    }
}

// MARK: v14 – Finn's spending feeds the expense measure

/// v14 §1.2: Finn's spending of a day counts for the week's own expense measure – like Theo's power-hours count for
/// their category – without a link in the plan.
public enum SpendingFeed {
    /// "app:finn:spending" – every group of the day.
    public static let source = AppSource(source: CaptureDecision.finnSource, kind: "spending")

    /// The week's one own expense measure (`isExpense`, entered by hand, not a hidden one) that reads Finn's spending:
    /// nil when the week already links Finn's spending itself (a measure or an item with `app:finn:spending…`) or has
    /// no own expense measure; with several, the one named for the whole day (`isTotal`, Kv11), else nil (then the
    /// weekly planning links the right one).
    public static func fedCode(measures: [MeasureRecord], items: [ItemRecord]) -> String? {
        let linked = measures.contains { isFinnSpending($0.source.appSource) }
            || items.contains { isFinnSpending(MeasureSource(raw: $0.measure).appSource) }
        guard !linked else { return nil }
        let own = measures.filter { $0.source == .manual && $0.isExpense }
        let codes = Set(own.map(\.code))
        if codes.count == 1 { return codes.first }
        // Kv11: several own expense measures – the one for the whole day ("Ausgaben", "Ausgaben gesamt",
        // "Gesamtausgaben") reads Finn's total; the others ("Ausgaben Essen") stay as they are. None of them: nil.
        let totals = Set(own.filter { isTotal($0.title) }.map(\.code))
        return totals.count == 1 ? totals.first : nil
    }

    /// "Ausgaben", "Ausgaben gesamt", "Tagesausgaben", "Gesamtausgaben", "Ausgaben (alle)" – a title for all of a day's
    /// spending, not for a part of it.
    static func isTotal(_ title: String) -> Bool {
        let words = title.lowercased().split { !$0.isLetter }.map(String.init)
        let allowed: Set<String> = ["ausgaben", "ausgabe", "gesamt", "gesamtausgaben", "tagesausgaben", "alle", "insgesamt", "summe",
                                    "pro", "je", "tag", "heute"]
        guard !words.isEmpty, words.allSatisfy(allowed.contains) else { return false }
        return words.contains { $0.hasSuffix("ausgaben") || $0 == "ausgabe" }
    }

    /// `measures` with the fed one (`fedCode`) reading Finn's spending; the others unchanged.
    public static func applied(_ measures: [MeasureRecord], items: [ItemRecord]) -> [MeasureRecord] {
        guard let code = fedCode(measures: measures, items: items) else { return measures }
        return measures.map { measure in
            guard measure.code == code else { return measure }
            var fed = measure
            fed.source = .app(source)
            return fed
        }
    }

    /// Finn delivered its spending (any group) in the `CaptureDecision.window` days up to `today` – then screens show
    /// Finn's amounts (also 0 € on a day without spending) instead of only "eingetragen".
    public static func finnDelivers(inbox: [ExchangeDayFile], today: DayKey) -> Bool {
        CaptureDecision.recentFacts(inbox, today: today).contains { $0.source == CaptureDecision.finnSource && $0.fact.knownKind == .spending }
    }

    static func isFinnSpending(_ source: AppSource?) -> Bool {
        guard let source else { return false }
        return source.source == CaptureDecision.finnSource && source.summedKind == .spending
    }
}
