import Foundation
import Testing
@testable import ThaliaCore

/// v18 (WP09): the Rückblick's head, its chart labels and `Format.chartScore`. Made-up scores only.
private enum PastWeeksSample {
    static func week(_ number: Int, _ year: Int = 2026) -> WeekKey { WeekKey(year: year, week: number) }

    static func closed(_ number: Int, _ score: Double, year: Int = 2026) -> PastWeekScore {
        PastWeekScore(week: week(number, year), score: score, isClosed: true)
    }

    static func running(_ number: Int, _ score: Double) -> PastWeekScore {
        PastWeekScore(week: week(number), score: score, isClosed: false)
    }

    /// Six closed weeks KW46–51 and a week never closed (KW52), given out of order.
    static let season: [PastWeekScore] = [
        closed(49, 6.9), closed(46, 6.0), closed(48, 8.4), running(52, 9.5),
        closed(47, 7.5), closed(51, 7.1), closed(50, 7.2),
    ]
}

@Suite("v18 past weeks summary")
struct PastWeeksSummaryTests {
    @Test func pastWeeksEmptyInput() {
        let summary = PastWeeks.summary([])
        #expect(summary == PastWeeksSummary.empty)
        #expect(summary.count == 0 && summary.best == nil && summary.lastFourMean == nil && summary.sinceLabel.isEmpty)
        #expect(summary.valueText == "–")
        #expect(summary.progress == 0)
        #expect(summary.subtitle == "Noch keine Woche bewertet")
        #expect(summary.facts.isEmpty)
        #expect(summary.spoken.isEmpty)
        // Only running weeks: nothing closed yet.
        #expect(PastWeeks.summary([PastWeeksSample.running(50, 7.0)]) == PastWeeksSummary.empty)
        #expect(PastWeeksCache.empty.summary == PastWeeksSummary.empty)
    }

    @Test func pastWeeksOneWeek() {
        let summary = PastWeeks.summary([PastWeeksSample.closed(46, 7)])
        #expect(summary.count == 1)
        #expect(summary.mean == 7)
        #expect(summary.best == PastWeeksSample.closed(46, 7))
        #expect(summary.lastFourMean == nil)
        #expect(summary.sinceLabel == "seit KW46")
        #expect(summary.valueText == "7,0")
        #expect(summary.progress == 0.7)
        #expect(summary.subtitle == "seit KW46 · 1 Woche bewertet")
        #expect(summary.facts.map { $0.0 } == ["Beste Woche"])
        #expect(summary.facts.map { $0.1 } == ["KW46 · 7,0"])
        #expect(summary.spoken == "Schnitt 7,0, beste KW46 mit 7,0")
    }

    @Test func pastWeeksBestAndLastFour() {
        let summary = PastWeeks.summary(PastWeeksSample.season)
        // The running KW52 (9,5) stays out.
        #expect(summary.count == 6)
        #expect(abs(summary.mean - 43.1 / 6) < 1e-9)
        #expect(summary.valueText == "7,2")
        #expect(summary.best?.week == PastWeeksSample.week(48))
        #expect(summary.bestText == "KW48 · 8,4")
        // KW48–51: (8,4 + 6,9 + 7,2 + 7,1) / 4 = 7,4.
        #expect(abs((summary.lastFourMean ?? 0) - 7.4) < 1e-9)
        #expect(summary.lastFourText == "7,4")
        #expect(summary.subtitle == "seit KW46 · 6 Wochen bewertet")
        #expect(summary.facts.map { $0.0 } == ["Beste Woche", "Letzte 4"])
        #expect(summary.facts.map { $0.1 } == ["KW48 · 8,4", "7,4"])
        #expect(summary.spoken == "Schnitt 7,2, beste KW48 mit 8,4")
    }

    @Test func pastWeeksLastFourNeedsMoreThanFour() {
        let four: [PastWeekScore] = (46...49).map { PastWeeksSample.closed($0, 7) }
        #expect(PastWeeks.summary(four).lastFourMean == nil)
        let five: [PastWeekScore] = four + [PastWeeksSample.closed(50, 9)]
        #expect(PastWeeks.summary(five).lastFourMean == 7.5)
    }

    @Test func pastWeeksTieGoesToTheNewerWeek() {
        let scores: [PastWeekScore] = [PastWeeksSample.closed(47, 8.4), PastWeeksSample.closed(46, 8.4), PastWeeksSample.closed(48, 6)]
        #expect(PastWeeks.summary(scores).best?.week == PastWeeksSample.week(47))
    }

    @Test func pastWeeksSinceLabel() {
        // From the first week, whatever the order.
        #expect(PastWeeks.summary(PastWeeksSample.season).sinceLabel == "seit KW46")
        // Across the turn of the year the first week carries its year.
        let turn: [PastWeekScore] = [PastWeeksSample.closed(2, 7, year: 2027), PastWeeksSample.closed(52, 8, year: 2026)]
        #expect(PastWeeks.summary(turn).sinceLabel == "seit KW52 2026")
        #expect(PastWeeks.summary(turn).subtitle == "seit KW52 2026 · 2 Wochen bewertet")
    }

    @Test func pastWeeksDuplicatesAndNonFinite() {
        let scores: [PastWeekScore] = [
            PastWeeksSample.closed(46, 5), PastWeeksSample.closed(46, 7), PastWeeksSample.closed(47, .nan),
        ]
        let summary = PastWeeks.summary(scores)
        #expect(summary.count == 1)
        #expect(summary.mean == 7)
    }

    @Test func pastWeeksCacheAndCodable() throws {
        let cache = PastWeeksCache(signature: "7|3", scores: PastWeeksSample.season)
        #expect(cache != PastWeeksCache(signature: "8|3", scores: PastWeeksSample.season))
        #expect(cache.summary == PastWeeks.summary(PastWeeksSample.season))
        let data: Data = try JSONEncoder().encode(PastWeeksSample.season)
        let decoded: [PastWeekScore] = try JSONDecoder().decode([PastWeekScore].self, from: data)
        #expect(decoded == PastWeeksSample.season)
    }
}

@Suite("v18 past weeks chart")
struct PastWeeksChartTests {
    @Test func pastWeeksLabelsOnlyHighLowLastClosedAndLive() {
        let scores: [PastWeekScore] = [
            PastWeeksSample.closed(45, 6.5), PastWeeksSample.closed(46, 5.2), PastWeeksSample.closed(47, 8.8),
            PastWeeksSample.closed(48, 7.0), PastWeeksSample.running(49, 6.6), PastWeeksSample.closed(50, 7.1),
            PastWeeksSample.running(51, 6.8),
        ]
        let labelled = PastWeeks.labelledWeeks(scores, live: PastWeeksSample.week(51))
        let expected: Set<WeekKey> = [PastWeeksSample.week(46), PastWeeksSample.week(47), PastWeeksSample.week(50), PastWeeksSample.week(51)]
        #expect(labelled == expected)
        // Without a running week: the newest closed one stays; a live week not on the chart adds nothing.
        let past = PastWeeks.labelledWeeks(Array(scores.prefix(4)), live: PastWeeksSample.week(52))
        let pastExpected: Set<WeekKey> = [PastWeeksSample.week(46), PastWeeksSample.week(47), PastWeeksSample.week(48)]
        #expect(past == pastExpected)
        #expect(PastWeeks.labelledWeeks([]).isEmpty)
    }

    @Test func pastWeeksChartScoreHasOneDecimal() {
        #expect(Format.chartScore(7) == "7,0")
        #expect(Format.chartScore(6.85) == "6,9")
        #expect(Format.chartScore(8.39) == "8,4")
        #expect(Format.chartScore(6.1) == "6,1")
        #expect(Format.chartScore(6.95) == "7,0")
        #expect(Format.chartScore(10) == "10,0")
        #expect(Format.chartScore(0) == "0,0")
        #expect(Format.chartScore(-0.04) == "0,0")
        #expect(Format.chartScore(1234.56) == "1.234,6")
        #expect(Format.chartScore(.nan) == "–")
        // Format.score keeps trimming zeros.
        #expect(Format.score(7) == "7")
        #expect(Format.score(8.39) == "8,39")
    }
}
