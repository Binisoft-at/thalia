import Foundation
import Testing
@testable import ThaliaCore

/// v18: sleep from Serena – four metrics; a night counts for the day it ends (the wake-up day).
@Suite("v18 sleep metrics (Serena)")
struct SleepExchangeTests {
    static func sleepFact(_ id: String, _ metric: String, _ value: Double, at: String) -> ExchangeFact {
        ExchangeFact(id: id, kind: "value", ref: metric, value: value, metric: metric, at: at)
    }

    @Test func theFourMetrics() throws {
        let expected: [(String, ExchangeMetric.Aggregation, String, String)] = [
            ("sleep_h", .sum, "h", "Schlafdauer"), ("bedtime", .last, "Uhrzeit", "Einschlafzeit"),
            ("wake_time", .last, "Uhrzeit", "Aufwachzeit"), ("sleep_quality", .last, "", "Schlafqualität"),
        ]
        for (id, agg, unit, title) in expected {
            let metric = try #require(ExchangeMetric.named(id))
            #expect(metric.agg == agg && metric.unit == unit && metric.title == title, "\(id)")
            #expect(AppSource.kindChoices.contains(id) && !AppSource.resultOnlyKinds.contains(id))
        }
        #expect(ExchangeSourceInfo.displayName("serena") == "Serena")
    }

    @Test func measureSources() throws {
        let hours = try #require(AppSource(raw: "app:serena:sleep_h"))
        #expect(hours.metric?.id == "sleep_h" && hours.suggestedUnit == "h" && hours.label == "Serena · Schlafdauer")
        // A night in two parts adds up.
        let parts = [Self.sleepFact("s1", "sleep_h", 4.0, at: "2026-11-22T03:00:00+01:00"),
                     Self.sleepFact("s2", "sleep_h", 3.2, at: "2026-11-22T06:50:00+01:00")]
        let total = try #require(hours.dayValue(parts)?.value)
        #expect(abs(total - 7.2) < 1e-9)

        let bedtime = try #require(AppSource(raw: "app:serena:bedtime"))
        #expect(bedtime.suggestedUnit == "Uhrzeit" && bedtime.label == "Serena · Einschlafzeit")
        let times = [Self.sleepFact("b1", "bedtime", 1400, at: "2026-11-21T23:20:00+01:00"),
                     Self.sleepFact("b2", "bedtime", 30, at: "2026-11-22T00:30:00+01:00")]
        #expect(bedtime.dayValue(times)?.value == 30, "the latest counts")
        #expect(Format.measure(1400, unit: "Uhrzeit") == "23:20" && Format.measure(410, unit: "Uhrzeit") == "06:50")
        #expect(try #require(AppSource(raw: "app:serena:habit=sleep_goal")).dayValue(
            [ExchangeFact(id: "h1", kind: "habit.done", ref: "sleep_goal", refTitle: "Schlafziel erreicht")])?.value == 1)
    }

    @Test func fixtureAndDayLines() throws {
        let file = try V10.dayFile("Serena/exchange/days/2026-11-22.json", folder: "Serena")
        #expect(file.source == "serena" && file.facts.count == 7 && file.facts.allSatisfy { $0.isKnown && $0.isFromApp })
        guard case .success(let info) = ExchangeReader.source(try V10.fixture("Serena/exchange/source.json"), folder: "Serena") else {
            Issue.record("source.json")
            return
        }
        #expect(info.refs.count == 3 && info.refs.allSatisfy { $0.kind == "habit" })

        let day = DayKey(year: 2026, month: 11, day: 22)
        let serena = try #require(AppDayDigest.day(day, inbox: [file]).first)
        #expect(serena.source == "serena" && serena.name == "Serena")
        let texts = serena.lines.map { [$0.title, $0.value].compactMap { $0 }.joined(separator: " ") }
        #expect(texts.contains("Schlafdauer 7,4 h") && texts.contains("Einschlafzeit 23:20") && texts.contains("Aufwachzeit 06:50"))
        #expect(texts.contains("Rechtzeitig im Bett") && texts.contains("Schlafziel erreicht"))
        #expect(AppDayDigest.preferredOrder.last == "serena")
    }
}
