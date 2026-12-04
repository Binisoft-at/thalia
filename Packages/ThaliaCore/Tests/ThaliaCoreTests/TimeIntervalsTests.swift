import Foundation
import Testing
@testable import ThaliaCore

@Suite("Audit v12: Health intervals")
struct TimeIntervalsTests {
    private let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private func at(_ hours: Double) -> Date { base.addingTimeInterval(hours * 3600) }

    @Test func overlappingSourcesCountOnce() {
        // Watch 23–7, iPhone 23:30–6:30: one night of 8 h, not 15 h.
        let seconds = TimeIntervals.coveredSeconds([(at(0), at(8)), (at(0.5), at(7.5))], within: (at(-5), at(13)))
        #expect(seconds == 8 * 3600)
    }

    @Test func gapsStayGaps() {
        let seconds = TimeIntervals.coveredSeconds([(at(0), at(3)), (at(4), at(7)), (at(2), at(3.5))], within: (at(-5), at(13)))
        #expect(seconds == 6.5 * 3600)
    }

    @Test func clippedToTheWindow() {
        // A session that began before midnight counts only its part of the day.
        let seconds = TimeIntervals.coveredSeconds([(at(-1), at(1))], within: (at(0), at(24)))
        #expect(seconds == 3600)
    }

    @Test func reversedAndOutsideCountNothing() {
        #expect(TimeIntervals.coveredSeconds([(at(3), at(2)), (at(30), at(31))], within: (at(0), at(24))) == 0)
        #expect(TimeIntervals.coveredSeconds([], within: (at(0), at(24))) == 0)
    }
}
