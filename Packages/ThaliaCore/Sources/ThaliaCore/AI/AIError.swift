// Copy of BinisoftKit v1.2 AI (handbook main 80eda4e) – delete when Vendor/BinisoftKit is synced to v1.2
// Thalia changes (propose them for the kit): German titles, messages and action labels; English
// case names for the log.

import Foundation

/// Everything that can go wrong with an AI request, with plain German texts for the person.
/// Raw API JSON is never shown; `logDescription` (for AppLog) carries the technical detail with
/// any key-like text removed.
public enum AIError: Error, Sendable, Hashable {
    /// No API key saved yet.
    case noKey
    /// No model chosen yet.
    case noModel
    /// The person hasn't agreed to send data to the AI.
    case noConsent
    /// 401: the key is wrong, revoked or deleted.
    case invalidKey
    /// No credit left on the Claude Console account (402, or the "credit balance" 400).
    case noCredit
    /// The account's monthly spend limit is reached (429 `enforced_spend_limit_reached`).
    case spendLimitReached
    /// 403: the key may not do this (workspace or organization settings).
    case permissionDenied
    /// 429: too many requests right now.
    case rateLimited(retryAfter: Double?)
    /// 529 or an overloaded stream: the API is busy.
    case overloaded
    /// 5xx: a problem on Anthropic's side.
    case server(status: Int)
    /// 404: the chosen model doesn't exist (any more) for this key.
    case badModel
    /// 413: the request is too large.
    case requestTooLarge
    /// The conversation no longer fits into the model's context.
    case contextTooLong
    /// Claude declined to answer (a `refusal` stop).
    case refused
    /// Another 400. `detail` is the API's message (log only).
    case badRequest(detail: String?)
    /// No internet connection.
    case offline
    /// The connection broke during the answer.
    case connectionLost
    /// No answer in time.
    case timedOut
    /// The answer couldn't be read (broken stream, unexpected data).
    case badResponse(detail: String?)
    /// A turn is already running in this conversation.
    case busy
    /// Another network problem (detail for the log).
    case transport(detail: String)

    /// What the person can do about it.
    public enum Action: Sendable, Hashable {
        case none
        /// Settings → AI (key, consent).
        case openSettings
        /// Pick another model.
        case chooseModel
        /// Add credit or raise the limit in the Claude Console.
        case openConsole
        /// Try again (same draft).
        case retry
        /// Start a new chat.
        case newChat

        /// The button label for the action (Thalia addition); nil for `.none`.
        public var title: String? {
            switch self {
            case .none: nil
            case .openSettings: "Einstellungen → KI öffnen"
            case .chooseModel: "Modell wählen"
            case .openConsole: "Claude Console öffnen"
            case .retry: "Noch einmal versuchen"
            case .newChat: "Neu anfangen"
            }
        }
    }

    public var title: String {
        switch self {
        case .noKey: "Noch kein API-Schlüssel"
        case .noModel: "Modell wählen"
        case .noConsent: "KI ist aus"
        case .invalidKey: "API-Schlüssel ungültig"
        case .noCredit: "Kein Guthaben mehr"
        case .spendLimitReached: "Monatslimit erreicht"
        case .permissionDenied: "Für diesen Schlüssel nicht erlaubt"
        case .rateLimited: "Zu viele Anfragen"
        case .overloaded: "Claude ist ausgelastet"
        case .server: "Problem bei Claude"
        case .badModel: "Modell nicht verfügbar"
        case .requestTooLarge: "Zu viel auf einmal"
        case .contextTooLong: "Zu lang für das Modell"
        case .refused: "Claude kann dabei nicht helfen"
        case .badRequest: "Anfrage hat nicht geklappt"
        case .offline: "Du bist offline"
        case .connectionLost: "Verbindung abgebrochen"
        case .timedOut: "Zu lange keine Antwort"
        case .badResponse: "Antwort nicht lesbar"
        case .busy: "Läuft noch"
        case .transport: "Netzwerkproblem"
        }
    }

    /// One or two plain sentences.
    public var message: String {
        switch self {
        case .noKey:
            "Füge unter Einstellungen → KI (Claude) deinen API-Schlüssel von Anthropic hinzu, um die KI zu nutzen."
        case .noModel:
            "Wähle das Modell, das die KI verwenden soll."
        case .noConsent:
            "Es wird nichts gesendet, bis du es unter Einstellungen → KI (Claude) erlaubst."
        case .invalidKey:
            "Anthropic hat den Schlüssel nicht angenommen. Prüfe ihn unter Einstellungen → KI (Claude) oder erstelle einen neuen in der Claude Console."
        case .noCredit:
            "Dein Konto in der Claude Console hat kein Guthaben mehr. Lade dort unter Billing Guthaben auf und versuch es dann noch einmal."
        case .spendLimitReached:
            "Dein Konto in der Claude Console hat sein Ausgabenlimit für diesen Monat erreicht. Erhöhe es in der Console oder warte bis zum nächsten Monat."
        case .permissionDenied:
            "Dieser Schlüssel darf das nicht. Prüfe in der Claude Console, zu welchem Workspace er gehört."
        case .rateLimited(let retryAfter):
            if let retryAfter, retryAfter >= 1 {
                "Anthropic bittet um einen Moment Geduld. Versuch es in etwa \(Int(retryAfter.rounded(.up))) Sekunden noch einmal."
            } else {
                "Anthropic bittet um einen Moment Geduld. Versuch es gleich noch einmal."
            }
        case .overloaded:
            "Claude ist gerade sehr ausgelastet. Versuch es in einer Minute noch einmal – deine Angaben bleiben erhalten."
        case .server:
            "Bei Anthropic ist etwas schiefgegangen. Versuch es in einer Minute noch einmal – deine Angaben bleiben erhalten."
        case .badModel:
            "Das gewählte Modell ist für deinen Schlüssel nicht mehr verfügbar. Wähle ein anderes."
        case .requestTooLarge:
            "Das war zu viel auf einmal. Versuch es mit weniger Text."
        case .contextTooLong:
            "Das ist zu lang für das Modell geworden. Fang neu an oder schick weniger Text."
        case .refused:
            "Claude kann bei dieser Anfrage nicht helfen. Versuch es anders formuliert."
        case .badRequest:
            "Anthropic konnte die Anfrage nicht verarbeiten. Versuch es noch einmal; wenn es wieder passiert, fang neu an."
        case .offline:
            "Es gibt keine Internetverbindung. Deine Angaben bleiben erhalten – versuch es wieder, wenn du online bist."
        case .connectionLost:
            "Die Verbindung ist während der Antwort abgebrochen. Versuch es noch einmal – deine Angaben bleiben erhalten."
        case .timedOut:
            "Claude hat zu lange für die Antwort gebraucht. Versuch es noch einmal – deine Angaben bleiben erhalten."
        case .badResponse:
            "Die Antwort konnte nicht gelesen werden. Versuch es noch einmal."
        case .busy:
            "Warte, bis die laufende Antwort fertig ist."
        case .transport:
            "Die Anfrage konnte nicht gesendet werden. Prüfe die Verbindung und versuch es noch einmal."
        }
    }

    public var action: Action {
        switch self {
        case .noKey, .noConsent, .invalidKey, .permissionDenied: .openSettings
        case .noModel, .badModel: .chooseModel
        case .noCredit, .spendLimitReached: .openConsole
        case .contextTooLong: .newChat
        case .busy, .refused: .none
        default: .retry
        }
    }

    /// Worth repeating the same request automatically.
    public var isTransient: Bool {
        switch self {
        case .rateLimited, .overloaded, .connectionLost, .timedOut: true
        case .server(let status): status >= 500
        default: false
        }
    }

    /// For AppLog: the case and detail, never content or keys.
    public var logDescription: String {
        switch self {
        case .rateLimited(let retryAfter): "rate limited (retry after \(retryAfter.map { String($0) } ?? "–"))"
        case .server(let status): "server error \(status)"
        case .badRequest(let detail): "bad request: \(AIKey.redacted(detail ?? "–"))"
        case .badResponse(let detail): "bad response: \(AIKey.redacted(detail ?? "–"))"
        case .transport(let detail): "transport: \(AIKey.redacted(detail))"
        default: logName
        }
    }

    /// English case names for the log (the titles are German).
    private var logName: String {
        switch self {
        case .noKey: "no API key"
        case .noModel: "no model chosen"
        case .noConsent: "no consent"
        case .invalidKey: "invalid key"
        case .noCredit: "no credit"
        case .spendLimitReached: "spend limit reached"
        case .permissionDenied: "permission denied"
        case .rateLimited: "rate limited"
        case .overloaded: "overloaded"
        case .server: "server error"
        case .badModel: "model not available"
        case .requestTooLarge: "request too large"
        case .contextTooLong: "context too long"
        case .refused: "refused"
        case .badRequest: "bad request"
        case .offline: "offline"
        case .connectionLost: "connection lost"
        case .timedOut: "timed out"
        case .badResponse: "bad response"
        case .busy: "busy"
        case .transport: "transport"
        }
    }
}

/// The error body the API sends: `{"type":"error","error":{"type":…,"message":…,"details":{"error_code":…}},"request_id":…}`.
public struct AIAPIErrorBody: Sendable, Hashable {
    public var status: Int
    public var type: String?
    public var message: String?
    public var code: String?
    public var requestID: String?

    public init(status: Int, type: String? = nil, message: String? = nil, code: String? = nil, requestID: String? = nil) {
        self.status = status
        self.type = type
        self.message = message
        self.code = code
        self.requestID = requestID
    }

    /// Reads whatever is there; a body that isn't the error JSON still gives the status.
    public init(status: Int, body: Data) {
        self.init(status: status)
        guard let json = try? AIJSON.parse(body) else { return }
        let error = json["error"] ?? json
        type = error["type"]?.stringValue
        message = error["message"]?.stringValue
        code = error["details"]?["error_code"]?.stringValue
        requestID = json["request_id"]?.stringValue
    }

    /// A 400 about the `fallbacks` parameter or its beta header (some models don't take it).
    public var rejectsFallbacks: Bool {
        status == 400 && (message ?? "").lowercased().contains("fallback")
    }
}

public extension AIError {
    /// The error for an HTTP status and its body.
    ///
    /// Branches on the status, the error type and code. Two 400s are recognised by their message
    /// only to pick a friendlier text (nothing else depends on it): "credit balance is too low" and
    /// "prompt is too long".
    static func from(_ body: AIAPIErrorBody, retryAfter: Double? = nil) -> AIError {
        let message = (body.message ?? "").lowercased()
        switch (body.status, body.type ?? "") {
        case (401, _), (_, "authentication_error"): return .invalidKey
        case (402, _), (_, "billing_error"): return .noCredit
        case (403, _), (_, "permission_error"): return .permissionDenied
        case (404, _), (_, "not_found_error"): return .badModel
        case (413, _), (_, "request_too_large"): return .requestTooLarge
        case (429, _), (_, "rate_limit_error"):
            return body.code == "enforced_spend_limit_reached" ? .spendLimitReached : .rateLimited(retryAfter: retryAfter)
        case (529, _), (_, "overloaded_error"): return .overloaded
        case (_, "api_error"): return .server(status: body.status >= 500 ? body.status : 500)
        case (_, "timeout_error"): return .server(status: body.status >= 500 ? body.status : 504)
        default:
            if body.status >= 500 { return .server(status: body.status) }
            if message.contains("credit balance") { return .noCredit }
            if message.contains("prompt is too long") { return .contextTooLong }
            let detail = [body.type, body.code, body.message, body.requestID.map { "request \($0)" }]
                .compactMap { $0 }.joined(separator: " · ")
            return .badRequest(detail: detail.isEmpty ? "HTTP \(body.status)" : detail)
        }
    }

    /// The `retry-after` header in seconds (a number or an HTTP date).
    static func retryAfter(from headers: [String: String], now: Date = Date()) -> Double? {
        guard let raw = headers["retry-after"]?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if let seconds = Double(raw) { return max(0, seconds) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: raw) else { return nil }
        return max(0, date.timeIntervalSince(now))
    }
}
