import Foundation

// Kv13: the demo's canned „Thalia fragen“ and „Thalia-Analyse“ (`-DemoScreen ai-chat`, `ai-analysis`, and every
// answer of the demo service) – made-up, neutral text; the proposal's rows are written by the real exporter from the
// template structure, so the preview reads them without warnings. Nothing goes online.

public extension ThaliaAIDemo {
    // MARK: Thalia fragen

    /// The demo chat's question.
    static let chatQuestion = "Warum war meine letzte Woche schwächer? Und halt fest, dass beim Lesen Hörbücher zählen und ich um elf schlafen gehe."

    /// The demo chat's answer: the reasons from the reports and a proposal for the reading goal and its category.
    static var chatAnswer: ThaliaChatAnswer {
        ThaliaChatAnswer(
            answer: "Deine letzte Woche lag unter der davor, vor allem wegen zwei Abenden ohne Abendroutine und weniger Power-Hours am Donnerstag und Freitag. Bewegung und Lesen liefen wie gewohnt. Für Lesen und Schlaf habe ich dir zwei kleine Änderungen vorbereitet. Schau sie dir in der Vorschau an – geändert wird erst, wenn du sie übernimmst.",
            csv: chatCSV,
            changeSummary: "„Lesen und Lernen“ sagt jetzt, dass Hörbücher zählen; „Schlaf“ nennt elf Uhr als Schlafenszeit."
        )
    }

    /// The proposal's rows: categories 4 and 5 of the template with new descriptions, written by the exporter.
    static var chatCSV: String {
        var categories: [CategoryRecord] = []
        if var sleep = Template.categories.first(where: { $0.key == "4" }) {
            sleep.details = "Um elf Uhr im Bett, auch am Wochenende."
            categories.append(sleep)
        }
        if var reading = Template.categories.first(where: { $0.key == "5" }) {
            reading.details = "Jeden Abend lesen oder hören – Hörbücher zählen."
            categories.append(reading)
        }
        var doc = PlanCSV.Document()
        doc.categories = categories
        return PlanCSV.export(doc).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `chatAnswer` as the JSON the chat's schema asks for (what `ThaliaChat.parseAnswer` reads).
    static var chatJSON: String {
        let answer = chatAnswer
        let object: AIJSON = .object([
            .init("answer", .string(answer.answer)),
            .init("csv", .string(answer.csv)),
            .init("change_summary", .string(answer.changeSummary)),
        ])
        return object.jsonString
    }

    // MARK: Thalia-Analyse

    /// The demo's analysis.
    static func analysisResult(now: Date = Date(), week: WeekKey? = nil) -> ThaliaAnalysisResult {
        ThaliaAnalysisResult(
            summary: "Die letzten Wochen waren stabil: Bewegung und Lesen laufen verlässlich, abends bleibt öfter etwas liegen.",
            wins: [
                "Bewegung an fünf von sieben Tagen, drei Wochen in Folge.",
                "Lesen fast jeden Abend – das Wochenziel an Seiten ist erreicht.",
            ],
            slips: [
                "Die Abendroutine fiel an zwei Abenden aus.",
                "Die Power-Hours lagen unter dem Wochenziel.",
            ],
            trends: [
                "Fit Body steigt im Schnitt leicht, die letzten Wochen liegen über den ersten.",
                "Verpasste Punkte werden weniger, am häufigsten fehlt weiter die Abendroutine.",
            ],
            hints: [
                "Plan die Abendroutine fest um halb zehn ein.",
                "Leg die Power-Hours auf die Vormittage von Dienstag und Donnerstag.",
                "Behalt das Lesepensum bei, statt es zu steigern.",
            ],
            createdAt: now,
            week: week
        )
    }

    /// `analysisResult` as the JSON the analysis' schema asks for (what `ThaliaAnalysis.parse` reads).
    static var analysisJSON: String {
        let result = analysisResult()
        let object: AIJSON = .object([
            .init("summary", .string(result.summary)),
            .init("wins", .array(result.wins.map { AIJSON.string($0) })),
            .init("slips", .array(result.slips.map { AIJSON.string($0) })),
            .init("trends", .array(result.trends.map { AIJSON.string($0) })),
            .init("hints", .array(result.hints.map { AIJSON.string($0) })),
        ])
        return object.jsonString
    }
}
