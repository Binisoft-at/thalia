// Kv12 (A1): the transport of the demo (`-Demo`, CI screenshots) – it never goes online.
#if os(iOS) || os(macOS)
import Foundation
import ThaliaCore

/// Answers like the API, from canned text, without a network: the model list is `ThaliaAIDemo.models`, a chat request
/// streams `answer` in small pieces (with a short thinking summary first when the request asks for thinking), so the
/// progress of a screen looks as it does with a real key. Nothing is sent anywhere; the key header is ignored.
///
/// `AIService` uses it for every conversation in the demo (`makeConversation(… demoAnswer:)`): the screens pass the
/// canned answer of their task from Core (`ThaliaAIDemo.weekPlanAnswer(for:)`, `ThaliaAIDemo.checkJSON` …).
struct AIDemoTransport: AITransport {
    /// The answer when a screen gives none.
    static let defaultAnswer = "Das ist eine Beispielantwort der Demo – ohne Internet und ohne Schlüssel."

    /// The readable thinking summary streamed before the answer.
    static let thinkingSummary = "Thalia liest die Angaben und plant in Ruhe."

    /// The canned answer (for structured output: the JSON).
    let answer: String
    /// Characters per streamed piece.
    var pieceLength = 160
    /// Seconds between two pieces (0: all at once, for tests).
    var pause: Double = 0.025

    init(answer: String = AIDemoTransport.defaultAnswer, pieceLength: Int = 160, pause: Double = 0.025) {
        self.answer = answer
        self.pieceLength = pieceLength
        self.pause = pause
    }

    // MARK: AITransport

    /// The model list (`GET /v1/models`): the two demo models, one page.
    func send(_ request: AIHTTPRequest) async throws -> AIHTTPResponse {
        AIHTTPResponse(status: 200, headers: ["content-type": "application/json"], body: Self.modelPage.jsonData)
    }

    /// A chat answer: the canned text as an event stream.
    func stream(_ request: AIHTTPRequest) async throws -> AIStreamingResponse {
        let body: AIJSON? = request.body.flatMap { try? AIJSON.parse($0) }
        let model: String = body?["model"]?.stringValue ?? ThaliaAIDemo.newestModelID
        let thinks: Bool = body?["thinking"] != nil
        let inputTokens: Int = max(1, (request.body?.count ?? 0) / 4)
        let lines: [String] = Self.lines(answer: answer, model: model, thinking: thinks ? Self.thinkingSummary : nil,
                                         inputTokens: inputTokens, pieceLength: pieceLength)
        let pause = pause
        let stream = AsyncThrowingStream<String, Error> { continuation in
            let task = Task {
                do {
                    for line in lines {
                        try Task.checkCancellation()
                        if pause > 0, line.hasPrefix("data:") {
                            try await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
                        }
                        continuation.yield(line)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: CancellationError())
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return AIStreamingResponse(status: 200, headers: ["content-type": "text/event-stream"], lines: stream)
    }

    // MARK: The canned stream

    /// The event-stream lines of one answer: `message_start`, an optional thinking block, the text in pieces,
    /// `message_delta` (end of turn, the output tokens) and `message_stop`.
    static func lines(answer: String, model: String, thinking: String?, inputTokens: Int, pieceLength: Int) -> [String] {
        var lines: [String] = []
        func event(_ name: String, _ json: AIJSON) {
            lines.append("event: " + name)
            lines.append("data: " + json.jsonString)
            lines.append("")
        }
        let usage: AIJSON = .object([
            AIJSON.Member("input_tokens", .number(Double(inputTokens))),
            AIJSON.Member("cache_creation_input_tokens", .number(0)),
            AIJSON.Member("cache_read_input_tokens", .number(0)),
            AIJSON.Member("output_tokens", .number(1)),
        ])
        let message: AIJSON = .object([
            AIJSON.Member("id", .string("msg_demo")),
            AIJSON.Member("type", .string("message")),
            AIJSON.Member("role", .string("assistant")),
            AIJSON.Member("model", .string(model)),
            AIJSON.Member("content", .array([])),
            AIJSON.Member("stop_reason", .null),
            AIJSON.Member("usage", usage),
        ])
        event("message_start", .object([AIJSON.Member("type", .string("message_start")), AIJSON.Member("message", message)]))
        var index = 0
        if let thinking {
            event("content_block_start", blockStart(index: index, block: .object([
                AIJSON.Member("type", .string("thinking")),
                AIJSON.Member("thinking", .string("")),
                AIJSON.Member("signature", .string("")),
            ])))
            event("content_block_delta", blockDelta(index: index, delta: .object([
                AIJSON.Member("type", .string("thinking_delta")),
                AIJSON.Member("thinking", .string(thinking)),
            ])))
            event("content_block_delta", blockDelta(index: index, delta: .object([
                AIJSON.Member("type", .string("signature_delta")),
                AIJSON.Member("signature", .string("demo")),
            ])))
            event("content_block_stop", blockStop(index: index))
            index += 1
        }
        event("content_block_start", blockStart(index: index, block: .object([
            AIJSON.Member("type", .string("text")),
            AIJSON.Member("text", .string("")),
        ])))
        for piece in pieces(of: answer, length: pieceLength) {
            event("content_block_delta", blockDelta(index: index, delta: .object([
                AIJSON.Member("type", .string("text_delta")),
                AIJSON.Member("text", .string(piece)),
            ])))
        }
        event("content_block_stop", blockStop(index: index))
        let outputTokens = max(1, answer.count / 4)
        event("message_delta", .object([
            AIJSON.Member("type", .string("message_delta")),
            AIJSON.Member("delta", .object([AIJSON.Member("stop_reason", .string("end_turn")), AIJSON.Member("stop_sequence", .null)])),
            AIJSON.Member("usage", .object([AIJSON.Member("output_tokens", .number(Double(outputTokens)))])),
        ]))
        event("message_stop", .object([AIJSON.Member("type", .string("message_stop"))]))
        return lines
    }

    private static func blockStart(index: Int, block: AIJSON) -> AIJSON {
        .object([
            AIJSON.Member("type", .string("content_block_start")),
            AIJSON.Member("index", .number(Double(index))),
            AIJSON.Member("content_block", block),
        ])
    }

    private static func blockDelta(index: Int, delta: AIJSON) -> AIJSON {
        .object([
            AIJSON.Member("type", .string("content_block_delta")),
            AIJSON.Member("index", .number(Double(index))),
            AIJSON.Member("delta", delta),
        ])
    }

    private static func blockStop(index: Int) -> AIJSON {
        .object([
            AIJSON.Member("type", .string("content_block_stop")),
            AIJSON.Member("index", .number(Double(index))),
        ])
    }

    /// The text in pieces of `length` characters (at least one piece, so an empty answer still has a block).
    static func pieces(of text: String, length: Int) -> [String] {
        let size = max(1, length)
        guard !text.isEmpty else { return [""] }
        var result: [String] = []
        var rest = Substring(text)
        while !rest.isEmpty {
            let end = rest.index(rest.startIndex, offsetBy: size, limitedBy: rest.endIndex) ?? rest.endIndex
            result.append(String(rest[rest.startIndex..<end]))
            rest = rest[end...]
        }
        return result
    }

    // MARK: The model list

    /// `ThaliaAIDemo.models` as the Models API lists them.
    static var modelPage: AIJSON {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let entries: [AIJSON] = ThaliaAIDemo.models.map { model in
            var members: [AIJSON.Member] = [
                AIJSON.Member("type", .string("model")),
                AIJSON.Member("id", .string(model.id)),
                AIJSON.Member("display_name", .string(model.displayName)),
            ]
            if let created = model.createdAt {
                members.append(AIJSON.Member("created_at", .string(formatter.string(from: created))))
            }
            if let input = model.maxInputTokens {
                members.append(AIJSON.Member("max_input_tokens", .number(Double(input))))
            }
            if let output = model.maxOutputTokens {
                members.append(AIJSON.Member("max_tokens", .number(Double(output))))
            }
            return AIJSON.object(members)
        }
        return .object([
            AIJSON.Member("data", .array(entries)),
            AIJSON.Member("has_more", .bool(false)),
            AIJSON.Member("last_id", .string(ThaliaAIDemo.models.last?.id ?? "")),
        ])
    }
}
#endif
