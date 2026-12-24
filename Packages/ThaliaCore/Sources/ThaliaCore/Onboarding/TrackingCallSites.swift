import Foundation

// Kv12 wave 2 – the call sites' side of `TrackingRules` (spec "App" 4–5): the work rule written out for the paths that
// score a week without the rules (reports, PDFs), and the phrases that name the chat app. The legacy profile (no record)
// gives exactly today's behaviour and today's words ("ChatGPT").

extension TrackingRules {
    /// The week's items and measures with the profile's work rule written into every `auto` day rule – for the paths
    /// that build a `WeekData` without the rules (`WeekReportInput.weekData`: reports, the range PDF, the prompt's report).
    /// With explicit rules everywhere `WeekData.workCategories` is empty, so they score exactly as `WeekData(…, tracking:)`
    /// does. Legacy work rule (the owner, a profile saved in Einstellungen): unchanged, the same values back.
    /// `items` are the week's.
    public func resolvingDayRules(items: [ItemRecord], measures: [MeasureRecord],
                                  categories: [CategoryRecord]) -> (items: [ItemRecord], measures: [MeasureRecord]) {
        guard !usesLegacyWorkRule else { return (items, measures) }
        let work: Set<String> = workCategories(items: items, categories: categories)
        let resolvedItems: [ItemRecord] = items.map { item in
            guard item.dayRule == .auto else { return item }
            var copy = item
            copy.dayRule = work.contains(item.categoryKey) ? .workOnly : .always
            return copy
        }
        let resolvedMeasures: [MeasureRecord] = measures.map { measure in
            guard measure.dayRule == .auto else { return measure }
            var copy = measure
            // A power-hours measure counts as work by its source (`Measures.isWorkMeasure`) – it stays work-only.
            copy.dayRule = Measures.isWorkMeasure(measure, workCategories: work) ? .workOnly : .always
            return copy
        }
        return (resolvedItems, resolvedMeasures)
    }

    /// The categories the power-hours sheet offers as chips, by number: the work categories (legacy: goal 3 except
    /// 3.1); without any, the first six (as before).
    public func powerHourChipKeys(_ categories: [CategoryRecord]) -> [String] {
        var seen: Set<String> = []
        let sorted: [CategoryRecord] = categories
            .sorted { CategoryRecord.sortKey($0.key).lexicographicallyPrecedes(CategoryRecord.sortKey($1.key)) }
            .filter { seen.insert($0.key).inserted }
        let work: [String] = sorted.filter { isWork($0) }.map(\.key)
        return work.isEmpty ? Array(sorted.prefix(6).map(\.key)) : work
    }

    /// "1 PH = 50 Minuten · 2 PH = 1 h 40 min" – the profile's minutes (legacy 50, as before).
    public func powerHourSummary(_ powerHours: Double) -> String {
        let total: Int = Int(self.minutes(powerHours: powerHours).rounded())
        return "1 PH = \(Format.number(Double(powerHourMinutes))) Minuten · \(Format.powerHours(powerHours)) = \(Format.duration(minutes: total))"
    }
}

extension ChatApp {
    /// An own app without a name ("Chat-App"): the phrases use the article ("in der Chat-App").
    public var isUnnamed: Bool { name == ChatApp.fallbackName }

    /// "in ChatGPT", "in Claude", "in Mein Chat" – "in der Chat-App" without a name.
    public var inPhrase: String { isUnnamed ? "in der Chat-App" : "in \(name)" }

    /// "aus ChatGPT" … "aus der Chat-App".
    public var fromPhrase: String { isUnnamed ? "aus der Chat-App" : "aus \(name)" }

    /// "für ChatGPT" … "für die Chat-App".
    public var forPhrase: String { isUnnamed ? "für die Chat-App" : "für \(name)" }

    /// At the start of a sentence: "ChatGPT", "Claude", "Mein Chat" – "Die Chat-App".
    public var subject: String { isUnnamed ? "Die Chat-App" : name }

    /// "ChatGPTs ganze Antwort", "Claudes ganze Antwort" – "die ganze Antwort von Mein Chat", "die ganze Antwort der
    /// Chat-App" (`capitalized`: at the start of a sentence).
    public func wholeAnswer(capitalized: Bool = false) -> String {
        let text: String
        switch target {
        case .chatGPT, .claude: text = "\(name)s ganze Antwort"
        case .other: text = isUnnamed ? "die ganze Antwort der Chat-App" : "die ganze Antwort von \(name)"
        }
        return capitalized ? ChatApp.sentence(text) : text
    }

    /// "Prompt kopieren und ChatGPT öffnen" – "Prompt kopieren" when the app has no link to open.
    public var handoffTitle: String { url == nil ? "Prompt kopieren" : "Prompt kopieren und \(name) öffnen" }

    /// "Mit ChatGPT", "Mit Claude" – "Mit der Chat-App" without a name (the past-week way, its explainer).
    public var withTitle: String { isUnnamed ? "Mit der Chat-App" : "Mit \(name)" }
}

extension ThaliaProfile {
    /// The same choices as `other` – everything a person sets in „Mein Tracking“ (name, work, power-hours, spending,
    /// planning, chat app); ids, origin, stamps and unknown fields don't count. Einstellungen saves only a real change.
    public func hasSameChoices(as other: ThaliaProfile) -> Bool {
        name == other.name && workCategoryKeys == other.workCategoryKeys && legacyWorkRule == other.legacyWorkRule
            && usesPowerHours == other.usesPowerHours && powerHourMinutes == other.powerHourMinutes
            && spendingGoalKey == other.spendingGoalKey && planningMethod == other.planningMethod && chatTarget == other.chatTarget
            && chatName == other.chatName && chatURL == other.chatURL
    }
}

extension ChatApp {
    /// `text` with a capital first letter ("in ChatGPT" → "In ChatGPT") – a phrase at the start of a sentence.
    public static func sentence(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}
