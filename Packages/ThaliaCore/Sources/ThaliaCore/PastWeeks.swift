import Foundation

// v18 (WP09): the Rückblick's head and its chart labels from the past weeks' scores. The app reads the scores once per
// change of the weeks (`PastWeeksCache`, in a `.task(id:)`), not in every body – each running score of a week never
// closed needs a whole week built.

/// One past week's score.
/// `isClosed`: the score is final – a closed week, or a score from paper ("laut Unterlagen"). A week that was never
/// closed carries its running score and stays out of the summary.
public struct PastWeekScore: Codable, Equatable, Sendable {
    public var week: WeekKey
    public var score: Double
    public var isClosed: Bool

    public init(week: WeekKey, score: Double, isClosed: Bool = true) {
        self.week = week
        self.score = score
        self.isClosed = isClosed
    }
}

/// The Rückblick's head: "seit KW46 · 6 Wochen bewertet", Ø 7,0, the best week and the last four.
public struct PastWeeksSummary: Equatable, Sendable {
    /// The closed weeks with a score.
    public var count: Int
    /// Their mean; 0 without any.
    public var mean: Double
    /// The highest score – of a tie the newer week; nil without any.
    public var best: PastWeekScore?
    /// The mean of the newest four; nil with four weeks or fewer (it would only repeat the mean).
    public var lastFourMean: Double?
    /// "seit KW46" from the first week – with its year when that lies before the newest week's year
    /// ("seit KW52 2026"); "" without any.
    public var sinceLabel: String

    public init(count: Int, mean: Double, best: PastWeekScore?, lastFourMean: Double?, sinceLabel: String) {
        self.count = count
        self.mean = mean
        self.best = best
        self.lastFourMean = lastFourMean
        self.sinceLabel = sinceLabel
    }

    public static let empty = PastWeeksSummary(count: 0, mean: 0, best: nil, lastFourMean: nil, sinceLabel: "")

    /// The mean for the ring: "7,0"; "–" without a closed week.
    public var valueText: String { count > 0 ? Format.chartScore(mean) : "–" }

    /// The ring's fill, 0…1.
    public var progress: Double { count > 0 && mean.isFinite ? max(0, min(1, mean / 10)) : 0 }

    /// "seit KW46 · 6 Wochen bewertet"; "Noch keine Woche bewertet" without a closed week.
    public var subtitle: String {
        guard count > 0 else { return "Noch keine Woche bewertet" }
        return sinceLabel + " · " + Format.count(count, "Woche", "Wochen") + " bewertet"
    }

    /// "KW48 · 8,4"
    public var bestText: String? {
        guard let best else { return nil }
        return best.week.label + " · " + Format.chartScore(best.score)
    }

    /// "7,2"
    public var lastFourText: String? {
        guard let lastFourMean else { return nil }
        return Format.chartScore(lastFourMean)
    }

    /// The head's facts: ("Beste Woche", "KW48 · 8,4") and ("Letzte 4", "7,2") – each only when there is one.
    public var facts: [(String, String)] {
        var result: [(String, String)] = []
        if let bestText { result.append(("Beste Woche", bestText)) }
        if let lastFourText { result.append(("Letzte 4", lastFourText)) }
        return result
    }

    /// For VoiceOver on the chart: "Schnitt 7,0, beste KW48 mit 8,4"; "" without a closed week.
    public var spoken: String {
        guard count > 0 else { return "" }
        var text: String = "Schnitt " + Format.chartScore(mean)
        if let best { text += ", beste " + best.week.label + " mit " + Format.chartScore(best.score) }
        return text
    }
}

/// What the Rückblick keeps between bodies: the scores read for one `signature` of the weeks (their number, the sync
/// counter, …). A new signature reads them again; until then the previous ones stay on screen (no flicker).
public struct PastWeeksCache: Equatable, Sendable {
    public var signature: String
    public var scores: [PastWeekScore]

    public init(signature: String = "", scores: [PastWeekScore] = []) {
        self.signature = signature
        self.scores = scores
    }

    public static let empty = PastWeeksCache()

    /// The head for these scores.
    public var summary: PastWeeksSummary { PastWeeks.summary(scores) }
}

public enum PastWeeks {
    /// The summary of the closed weeks among `scores` (running scores of weeks never closed stay out). The order of
    /// `scores` doesn't matter; a week given twice counts once (the later entry); scores that aren't finite are left out.
    public static func summary(_ scores: [PastWeekScore]) -> PastWeeksSummary {
        let closed: [PastWeekScore] = ordered(scores.filter { $0.isClosed })
        guard let first = closed.first, let last = closed.last else { return .empty }
        let total: Double = closed.reduce(0) { $0 + $1.score }
        let mean: Double = total / Double(closed.count)
        var best: PastWeekScore = first
        for score in closed where score.score >= best.score {
            best = score
        }
        var lastFour: Double? = nil
        if closed.count > 4 {
            let newest: [PastWeekScore] = Array(closed.suffix(4))
            lastFour = newest.reduce(0) { $0 + $1.score } / Double(newest.count)
        }
        let since: String = first.week.year == last.week.year ? first.week.label : first.week.longLabel
        return PastWeeksSummary(count: closed.count, mean: mean, best: best, lastFourMean: lastFour, sinceLabel: "seit " + since)
    }

    /// The chart's columns that carry their number (v18) – the highest, the lowest, the newest closed week and the
    /// running week `live` – instead of a number over every column. Of a tie the newer week.
    public static func labelledWeeks(_ scores: [PastWeekScore], live: WeekKey? = nil) -> Set<WeekKey> {
        let shown: [PastWeekScore] = ordered(scores)
        guard let first = shown.first else { return [] }
        var high: PastWeekScore = first
        var low: PastWeekScore = first
        for score in shown {
            if score.score >= high.score { high = score }
            if score.score <= low.score { low = score }
        }
        var result: Set<WeekKey> = []
        result.insert(high.week)
        result.insert(low.week)
        if let closed = shown.last(where: { $0.isClosed }) {
            result.insert(closed.week)
        }
        if let live, shown.contains(where: { $0.week == live }) {
            result.insert(live)
        }
        return result
    }

    /// Finite scores, oldest week first, one per week (the later entry of a week given twice).
    static func ordered(_ scores: [PastWeekScore]) -> [PastWeekScore] {
        var byWeek: [WeekKey: PastWeekScore] = [:]
        for score in scores where score.score.isFinite {
            byWeek[score.week] = score
        }
        return byWeek.values.sorted { $0.week < $1.week }
    }
}
