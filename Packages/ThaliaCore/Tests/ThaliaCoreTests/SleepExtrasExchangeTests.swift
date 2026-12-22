import Foundation
import Testing
@testable import ThaliaCore

/// v19 (Thalia 1.18): five more figures of a night from Serena's own diary and finished program days
/// (`Fixtures/exchange/Serena-extras`, Serena's test files for 28 Nov. 2026).
@Suite("v19 more sleep from Serena")
struct SleepExtrasExchangeTests {
    @Test func theFiveMetrics() throws {
        let expected: [(String, String, String)] = [
            ("sleep_latency_min", "min", "Einschlafdauer"), ("awake_min", "min", "Wach in der Nacht"),
            ("morning_energy", "", "Energie am Morgen"), ("sleep_debt_h", "h", "Schlafschuld"),
            ("bedtime_spread_min", "min", "Streuung der Einschlafzeit"),
        ]
        for (id, unit, title) in expected {
            let metric = try #require(ExchangeMetric.named(id))
            #expect(metric.agg == .last && metric.unit == unit && metric.title == title, "\(id)")
            #expect(AppSource.kindChoices.contains(id) && !AppSource.resultOnlyKinds.contains(id))
            let source = try #require(AppSource(raw: "app:serena:\(id)"))
            #expect(source.metric?.id == id && source.suggestedUnit == unit && source.label == "Serena · \(title)")
        }
        // Right after the four of 1.17, so a day's lines keep the night together.
        let ids = ExchangeMetric.table.map(\.id)
        let quality = try #require(ids.firstIndex(of: "sleep_quality"))
        #expect(Array(ids[(quality + 1)...(quality + 5)]) == expected.map(\.0))
    }

    @Test func theNightOfThe28th() throws {
        let file = try V10.dayFile("Serena-extras/exchange/days/2026-11-28.json", folder: "Serena")
        #expect(file.source == "serena" && file.facts.count == 10 && file.facts.allSatisfy { $0.isKnown && $0.isFromApp })
        guard case .success(let info) = ExchangeReader.source(try V10.fixture("Serena-extras/exchange/source.json"),
                                                              folder: "Serena") else {
            Issue.record("source.json")
            return
        }
        #expect(info.refs.map(\.id) == ["program-0b1c2d3e-0000-4000-8000-0000000000b1"] && info.refs[0].kind == "habit")

        let value = { (raw: String) -> Double? in AppSource(raw: raw)?.dayValue(file.facts)?.value }
        #expect(value("app:serena:sleep_latency_min") == 20 && value("app:serena:awake_min") == 35)
        #expect(value("app:serena:morning_energy") == 3 && value("app:serena:sleep_debt_h") == 0.9)
        #expect(value("app:serena:bedtime_spread_min") == 22 && value("app:serena:sleep_h") == 6.9)
        // A program day counts for its own link, for the family "program" and for every habit; it has no time.
        #expect(value("app:serena:habit=program-0b1c2d3e-0000-4000-8000-0000000000b1") == 1)
        #expect(value("app:serena:habit=program") == 1 && value("app:serena:habit") == 1)
        #expect(value("app:serena:habit=sleep_goal") == nil)

        let day = DayKey(year: 2026, month: 11, day: 28)
        let serena = try #require(AppDayDigest.day(day, inbox: [file]).first)
        let texts = serena.lines.map { [$0.title, $0.value].compactMap { $0 }.joined(separator: " ") }
        for line in ["Schlafdauer 6,9 h", "Einschlafzeit 23:25", "Aufwachzeit 06:55", "Einschlafdauer 20 min",
                     "Wach in der Nacht 35 min", "Energie am Morgen 3", "Schlafschuld 0,9 h",
                     "Streuung der Einschlafzeit 22 min", "Abendroutine üben"] {
            #expect(texts.contains(line), "\(line) in \(texts)")
        }
    }

    @Test func thePlanningPromptNamesThem() {
        let week = WeekKey(year: 2026, week: 49)
        let text = PlanPrompt.text(for: week, goals: [GoalRecord(key: "1", title: "Ziel A")], categories: [], measures: [],
                                   lastWeekReport: nil)
        for code in ["app:serena:sleep_h", "sleep_latency_min", "awake_min", "morning_energy", "sleep_debt_h",
                     "bedtime_spread_min", "app:serena:habit=program"] {
            #expect(text.contains(code), "\(code)")
        }
    }
}
