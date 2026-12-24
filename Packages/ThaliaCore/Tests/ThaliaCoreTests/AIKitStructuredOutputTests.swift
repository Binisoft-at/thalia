// Tests for Thalia's changes to the copy of BinisoftKit v1.2 AI (handbook main 80eda4e): structured
// output, the one-shot `complete`, German texts. Delete with the copy when Vendor/BinisoftKit is
// synced to v1.2 (propose the changes for the kit first).

import Foundation
import Testing
@testable import ThaliaCore

@Suite("AI kit: structured output, one-shot tasks, German texts")
struct AIKitStructuredOutputTests {
    static let schema: AIJSON = [
        "type": "object",
        "properties": [
            "summary": ["type": "string"],
            "items": ["type": "array", "items": ["type": "string"]],
        ],
        "required": ["summary", "items"],
        "additionalProperties": false,
    ]

    /// `schema` as it goes over the wire (keys of built objects are sorted).
    static let schemaJSON = #"{"additionalProperties":false,"properties":{"items":{"items":{"type":"string"},"type":"array"},"summary":{"type":"string"}},"required":["summary","items"],"type":"object"}"#

    static let formatJSON = #"{"type":"json_schema","schema":"# + schemaJSON + "}"

    static func conversation(_ transport: AIKitFakeTransport,
                             configure: (inout AIConversationSettings) -> Void = { _ in }) -> AIConversation {
        var settings = AIConversationSettings(model: "model-a", system: ["Du prüfst Testdaten."], outputFormat: schema)
        configure(&settings)
        let sleeper = AIKitSleepRecorder()
        return AIConversation(settings: settings, transport: transport,
                              apiKey: { "sk-ant-test-0000000000000000000000000000wxyz" }, sleep: sleeper.sleep)
    }

    // MARK: Request body

    @Test func theSchemaGoesNextToTheEffort() {
        let request = AIRequest(model: "model-a", system: ["S"], messages: [.user("Hi")], thinkingDisplay: nil, effort: .xhigh,
                                stream: false, cacheSystemPrompt: false, automaticCaching: false, outputFormat: Self.schema)
        let expected = #"{"model":"model-a","max_tokens":32000,"system":[{"type":"text","text":"S"}],"messages":[{"role":"user","content":[{"type":"text","text":"Hi"}]}],"output_config":{"effort":"xhigh","format":"#
            + Self.formatJSON + "}}"
        #expect(request.body.jsonString == expected)
        #expect(request.httpRequest(apiKey: "k").headers["anthropic-beta"] == nil)

        let withoutEffort = AIRequest(model: "model-a", messages: [.user("Hi")], effort: nil, outputFormat: Self.schema)
        #expect(withoutEffort.body["output_config"]?.jsonString == #"{"format":"# + Self.formatJSON + "}")

        let withoutFormat = AIRequest(model: "model-a", messages: [.user("Hi")], effort: .high)
        #expect(withoutFormat.body["output_config"]?.jsonString == #"{"effort":"high"}"#)
        #expect(withoutFormat.outputFormat == nil)

        let neither = AIRequest(model: "model-a", messages: [.user("Hi")], effort: nil)
        #expect(neither.body["output_config"] == nil)
    }

    @Test func aConversationSendsTheFormatAndCompleteReturnsTheJSON() async throws {
        let json = #"{"summary":"Zwei Punkte","items":["Lesen","Fitness"]}"#
        let transport = AIKitFakeTransport([.stream(AIKitSSE.message([.thinking("Kurz prüfen.", signature: "c2ln"), .text(json)]))])
        let conversation = Self.conversation(transport)
        let (text, result) = await conversation.complete("Fasse die Woche zusammen.", context: ["Heute ist Montag."])

        #expect(result.ending == .completed)
        #expect(result.keptUserMessage)
        #expect(result.model == "model-a")
        #expect(text == json)
        #expect(try AIJSON.parse(text)["items"]?[1]?.stringValue == "Fitness")
        let body = try #require(transport.bodies.first)
        #expect(body.keys == ["model", "max_tokens", "system", "messages", "thinking", "output_config", "stream", "cache_control", "fallbacks"])
        #expect(body["output_config"]?.jsonString == #"{"effort":"high","format":"# + Self.formatJSON + "}")
        #expect(body["messages"]?[0]?["content"]?.arrayValue?.map { $0["text"]?.stringValue ?? "" }
                == ["Heute ist Montag.", "Fasse die Woche zusammen."])
        let history = await conversation.history
        #expect(history.count == 2)
        #expect(history[1].text == json)
    }

    @Test func aSchemaFailureIsDiscardedAndAskedAgainWithTheSameFormat() async throws {
        let answer = #"{"summary":"Gut","items":[]}"#
        let transport = AIKitFakeTransport([
            .stream(AIKitSSE.message([.text(#"{"summary":"#)], stop: "schema_enforcement_failed")),
            .stream(AIKitSSE.message([.text(answer)])),
        ])
        let conversation = Self.conversation(transport)
        let (text, result) = await conversation.complete("Prüfe das.")
        #expect(result.ending == .completed)
        #expect(text == answer)
        #expect(transport.bodies.count == 2)
        #expect(transport.bodies[0] == transport.bodies[1])
        #expect(transport.bodies[1]["output_config"]?["format"]?["schema"] == Self.schema)
        #expect(await conversation.history.map(\.role) == [.user, .assistant])

        let twice = AIKitFakeTransport([
            .stream(AIKitSSE.message([.text("{")], stop: "schema_enforcement_failed")),
            .stream(AIKitSSE.message([.text("{\"x")], stop: "schema_enforcement_failed")),
        ])
        let failing = Self.conversation(twice)
        let (nothing, failed) = await failing.complete("Prüfe das.")
        #expect(nothing.isEmpty)
        if case .failed(.badResponse) = failed.ending {} else { Issue.record("expected a failure, got \(failed.ending)") }
        #expect(failed.keptUserMessage == false)
        #expect(twice.requests.count == 2)
        #expect(await failing.history.isEmpty)
    }

    // MARK: complete

    @Test func completeReportsErrorsAndCutOffs() async {
        let wrongKey = AIKitFakeTransport([
            .status(401, body: #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#),
        ])
        let (none, failed) = await Self.conversation(wrongKey).complete("Hallo")
        #expect(none.isEmpty)
        #expect(failed == AITurnResult(ending: .failed(.invalidKey), keptUserMessage: false))

        let long = AIKitFakeTransport([.stream(AIKitSSE.message([.text("Erster Teil")], stop: "max_tokens"))])
        let (part, cut) = await Self.conversation(long) { $0.outputFormat = nil }.complete("Schreib viel.")
        #expect(part == "Erster Teil")
        #expect(cut.ending == .cutOff)
        #expect(cut.ending.canContinue)
    }

    @Test func completeJoinsWhatTheTurnKept() async {
        // A retried answer that had already streamed text: only the kept answer counts.
        let overloaded = AIKitSSE.error("overloaded_error", "Overloaded")
        let transport = AIKitFakeTransport([
            .stream(Array(AIKitSSE.message([.text("Verworfen")]).prefix(9)) + ["data: " + overloaded]),
            .stream(AIKitSSE.message([.text("Teil eins.")], stop: "pause_turn")),
            .stream(AIKitSSE.message([.text(" Teil zwei.")])),
        ])
        let recorder = AIKitEventRecorder()
        let conversation = Self.conversation(transport) { $0.outputFormat = nil }
        let (text, result) = await conversation.complete("Los", onEvent: recorder.callback)
        #expect(result.ending == .completed)
        #expect(text == "Teil eins. Teil zwei.")
        #expect(recorder.events.contains(.textDelta("Verworfen")))
        #expect(recorder.events.last == .finished(result))
        #expect(recorder.events.filter { if case .requestStarted = $0 { true } else { false } }.count == 2)
    }

    @Test func cancellingTheCallerStopsTheTurn() async {
        let transport = AIKitFakeTransport([.hang(Array(AIKitSSE.message([.text("Halb fertig")]).prefix(9)))])
        let conversation = Self.conversation(transport) { $0.outputFormat = nil }
        let streaming = AIKitGate()
        let task = Task {
            await conversation.complete("Hallo") { event in
                if case .textDelta = event { streaming.open() }
            }
        }
        await streaming.wait()
        task.cancel()
        let (text, result) = await task.value
        #expect(text.isEmpty)
        #expect(result.ending == .cancelled)
        #expect(result.keptUserMessage == false)
    }

    // MARK: Settings

    @Test func theFormatSurvivesAdaptingAndCanBeChanged() async {
        let settings = AIConversationSettings(model: "model-c", system: ["S"], effort: .xhigh, outputFormat: Self.schema)
        let plain = AIModelInfo(id: "model-c", displayName: "C", maxOutputTokens: 8192, supportsAdaptiveThinking: false, supportsEffort: false)
        let adapted = settings.adapted(to: plain)
        #expect(adapted.outputFormat == Self.schema)
        #expect(adapted.effort == nil)
        #expect(AIConversationSettings(model: "m", system: []).outputFormat == nil)

        let transport = AIKitFakeTransport([
            .stream(AIKitSSE.message([.text(#"{"summary":"A","items":[]}"#)], model: "model-c")),
            .stream(AIKitSSE.message([.text("Frei")], model: "model-c")),
        ])
        let conversation = AIConversation(settings: adapted, transport: transport, apiKey: { "sk-ant-x" })
        _ = await conversation.complete("Eins")
        await conversation.update(from: AIConversationSettings(model: "model-c", system: ["Anders"], effort: nil, thinkingDisplay: nil))
        let (second, _) = await conversation.complete("Zwei")
        #expect(second == "Frei")
        let bodies = transport.bodies
        #expect(bodies.count == 2)
        #expect(bodies[0]["output_config"]?.jsonString == #"{"format":"# + Self.formatJSON + "}")
        #expect(bodies[0]["thinking"] == nil)
        #expect(bodies[0]["max_tokens"]?.intValue == 8192)
        #expect(bodies[1]["output_config"] == nil)
        #expect(bodies[1]["system"] == bodies[0]["system"])
    }

    // MARK: Texts

    static let allErrors: [AIError] = [
        .noKey, .noModel, .noConsent, .invalidKey, .noCredit, .spendLimitReached, .permissionDenied,
        .rateLimited(retryAfter: 20), .rateLimited(retryAfter: nil), .overloaded, .server(status: 500), .badModel,
        .requestTooLarge, .contextTooLong, .refused, .badRequest(detail: "x"), .offline, .connectionLost,
        .timedOut, .badResponse(detail: "x"), .busy, .transport(detail: "y"),
    ]

    @Test func peopleReadGerman() {
        #expect(AIEffort.allCases.map(\.title) == ["Leicht", "Schnell", "Standard", "Gründlich", "Maximal"])
        for effort in AIEffort.allCases {
            #expect(effort.detail.hasSuffix("."))
        }
        #expect(AIError.noKey.title == "Noch kein API-Schlüssel")
        #expect(AIError.noConsent.message.contains("Einstellungen → KI (Claude)"))
        #expect(AIError.rateLimited(retryAfter: 2.2).message.contains("in etwa 3 Sekunden"))
        #expect(AIError.rateLimited(retryAfter: nil).message.hasSuffix("gleich noch einmal."))
        #expect(AITurnEnding.completed.message == nil)
        #expect(AITurnEnding.cancelled.message == "Gestoppt.")
        #expect(AITurnEnding.cutOff.message?.contains("„Weiter“") == true)
        #expect(AITurnEnding.toolLimit.message?.contains("„Weiter“") == true)
        #expect(AITurnEnding.refused.message == AIError.refused.message)
        #expect(AIError.Action.retry.title == "Noch einmal versuchen")
        #expect(AIError.Action.openConsole.title == "Claude Console öffnen")
        #expect(AIError.Action.none.title == nil)
        #expect(AIKey.problem(with: "") == "Füge zuerst deinen API-Schlüssel ein.")
        #expect(AIKey.problem(with: "sk-proj-abcdefghijklmnopqrstuvwxyz0123456789")?.contains("„sk-ant-“") == true)
        let english = ["Try ", "the ", "your ", "You", "Settings", "isn't", "couldn't"]
        for error in Self.allErrors {
            for word in english {
                #expect(!error.title.contains(word), "\(error.title)")
                #expect(!error.message.contains(word), "\(error.message)")
            }
        }
    }

    @Test func logsStayEnglish() {
        #expect(AIError.noKey.logDescription == "no API key")
        #expect(AIError.offline.logDescription == "offline")
        #expect(AIError.server(status: 502).logDescription == "server error 502")
        #expect(AIError.badRequest(detail: "max_tokens").logDescription == "bad request: max_tokens")
        let umlauts = CharacterSet(charactersIn: "äöüÄÖÜß„“")
        for error in Self.allErrors {
            #expect(error.logDescription.unicodeScalars.allSatisfy { !umlauts.contains($0) }, "\(error.logDescription)")
            #expect(error.logDescription != error.title)
        }
    }
}

/// Collects the events `complete` passes on.
final class AIKitEventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [AIEvent] = []

    var events: [AIEvent] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    var callback: @Sendable (AIEvent) -> Void {
        { [self] event in
            lock.lock()
            recorded.append(event)
            lock.unlock()
        }
    }
}
