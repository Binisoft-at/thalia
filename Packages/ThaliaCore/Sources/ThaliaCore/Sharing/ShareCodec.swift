import Foundation

// Kv12 wave 3: payloads in and out of the public database. A payload (`SharedWeekSnapshot`, `ShareMeta`, `ShareFeedback`)
// is JSON with `v` (keys sorted, dates ISO 8601 with milliseconds, so the same payload always gives the same bytes),
// sealed by the App's cipher (AES-GCM-256, CryptoKit) under the invite's key and stored as `CD_value` =
// `"a1:" + base64(sealed box, combined)`; `CD_key` is always "x". Reading ignores fields it doesn't know and refuses a
// payload of a newer version ("Neuere Thalia-Version nötig").

// MARK: - Errors

/// What can go wrong with a shared record. The texts are German, for the screens.
public enum ShareError: Error, Equatable, Sendable, LocalizedError {
    /// The link's token or key is broken.
    case invalidInvite
    /// The record can't be opened (wrong key, changed on the way, not JSON).
    case damaged
    /// Written by a newer Thalia (`v` > what this build reads).
    case newerVersion
    /// The payload is larger than a record may be (200 KB before encryption).
    case tooLarge

    /// "Einladung ungültig", "Daten beschädigt", "Neuere Thalia-Version nötig", "Zu viele Daten zum Teilen".
    public var message: String {
        switch self {
        case .invalidInvite: "Einladung ungültig"
        case .damaged: "Daten beschädigt"
        case .newerVersion: "Neuere Thalia-Version nötig"
        case .tooLarge: "Zu viele Daten zum Teilen"
        }
    }

    /// One sentence of what to do.
    public var hint: String {
        switch self {
        case .invalidInvite: "Bitte den Link noch einmal schicken lassen."
        case .damaged: "Die geteilten Daten lassen sich nicht öffnen. Bitte später erneut versuchen oder den Link neu schicken lassen."
        case .newerVersion: "Bitte Thalia aktualisieren, um diese Daten zu sehen."
        case .tooLarge: "Weniger teilen, zum Beispiel ohne Notizen."
        }
    }

    public var errorDescription: String? { message }
}

// MARK: - The cipher

/// Seals and opens a payload under a share's key and names its records – the App's (AES-GCM-256 and SHA-256 from
/// CryptoKit); tests use a fake.
public protocol ShareCipher: ShareHasher {
    /// The base64 text of `data` sealed under `key` (32 bytes; AES-GCM, nonce + ciphertext + tag combined).
    func seal(_ data: Data, key: Data) throws -> String
    /// The bytes sealed in `text` (base64, as `seal` wrote it); throws for a wrong key or changed data.
    func open(_ text: String, key: Data) throws -> Data
    /// The record name of `slot` for `token` (`ShareRecordNaming.recordName`).
    func recordName(token: String, slot: ShareSlot) -> String
}

extension ShareCipher {
    public func recordName(token: String, slot: ShareSlot) -> String {
        ShareRecordNaming.recordName(token: token, slot: slot, hasher: self)
    }
}

// MARK: - Payloads

/// A JSON payload of a public record, with `v`.
public protocol SharePayload: Codable, Sendable {
    /// The highest version this build reads (and the one it writes).
    static var version: Int { get }
}

extension SharePayload {
    /// The JSON (keys sorted, ISO 8601 dates with milliseconds).
    public func jsonData() throws -> Data { try SharePayloadJSON.encode(self) }

    /// The payload in `data`; `ShareError.newerVersion` for `v` > `version`, `.damaged` for anything unreadable.
    public static func decode(_ data: Data) throws -> Self { try SharePayloadJSON.decode(Self.self, from: data) }
}

/// The JSON of payloads.
public enum SharePayloadJSON {
    /// Keys sorted, no escaped slashes, dates as "2026-12-24T09:30:00.000Z" – the same payload always gives the same bytes.
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(JSONText.timestamp(date))
        }
        do {
            return try encoder.encode(value)
        } catch {
            throw ShareError.damaged
        }
    }

    /// The payload in `data`: a JSON object whose `v` is at most `T.version` (a missing `v` reads as 1); fields this build
    /// doesn't know are ignored.
    public static func decode<T: SharePayload>(_ type: T.Type, from data: Data) throws -> T {
        guard let object = try? JSONDecoder().decode([String: JSONValue].self, from: data) else { throw ShareError.damaged }
        if let version = object["v"], version.versionValue > T.version { throw ShareError.newerVersion }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let seconds = try? container.decode(Double.self) { return Date(timeIntervalSince1970: seconds) }
            let text = try container.decode(String.self)
            guard let date = ExchangeDate.parse(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a date: \(text)")
            }
            return date
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw ShareError.damaged
        }
    }
}

// MARK: - The codec

/// Turns payloads into `CD_value` strings and back: JSON, sealed under the invite's key, "a1:" in front.
public struct ShareCodec: Sendable {
    /// `CD_value` starts with this (format 1: AES-GCM, base64 of the combined box).
    public static let valuePrefix = "a1:"
    /// `CD_key` of every public record – a constant, so it says nothing.
    public static let fieldKey = "x"
    /// A payload's JSON may have at most this many bytes before encryption (200 KB).
    public static let maxPayloadBytes = 200_000

    public let cipher: any ShareCipher

    public init(cipher: any ShareCipher) {
        self.cipher = cipher
    }

    /// The `CD_value` of `payload` sealed under `key` (base64url, from the invite).
    public func value<P: SharePayload>(_ payload: P, key: String) throws -> String {
        let keyData = try ShareCodec.keyData(key)
        let data = try payload.jsonData()
        guard data.count <= ShareCodec.maxPayloadBytes else { throw ShareError.tooLarge }
        do {
            return ShareCodec.valuePrefix + (try cipher.seal(data, key: keyData))
        } catch {
            throw ShareError.damaged
        }
    }

    /// The payload in a `CD_value`: `.invalidInvite` for a broken key, `.damaged` when it can't be opened (wrong key,
    /// changed, another format), `.newerVersion` for a newer payload.
    public func payload<P: SharePayload>(_ type: P.Type, from value: String, key: String) throws -> P {
        let keyData = try ShareCodec.keyData(key)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(ShareCodec.valuePrefix) else { throw ShareError.damaged }
        let sealed = String(trimmed.dropFirst(ShareCodec.valuePrefix.count))
        let data: Data
        do {
            data = try cipher.open(sealed, key: keyData)
        } catch {
            throw ShareError.damaged
        }
        return try SharePayloadJSON.decode(P.self, from: data)
    }

    /// The record name of `slot` for `token`.
    public func recordName(token: String, slot: ShareSlot) -> String {
        cipher.recordName(token: token, slot: slot)
    }

    /// The key's 32 bytes; `.invalidInvite` for anything else.
    public static func keyData(_ key: String) throws -> Data {
        guard ShareInvite.isKey(key), let data = ShareBase64URL.decode(key), data.count == 32 else { throw ShareError.invalidInvite }
        return data
    }
}

// MARK: - Tolerant reading

/// A list element that may be unreadable: it is skipped instead of failing the whole list.
struct ShareLossy<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

extension KeyedDecodingContainer {
    func shareValue(_ key: Key) -> JSONValue? {
        (try? decodeIfPresent(JSONValue.self, forKey: key)) ?? nil
    }

    /// A text (also a number or a boolean written as one); nil when missing.
    func shareText(_ key: Key) -> String? { shareValue(key)?.stringValue }

    /// A number (also a numeric text); nil when missing or not finite.
    func shareNumber(_ key: Key) -> Double? { shareValue(key)?.numberValue }

    /// A whole number in range; nil otherwise.
    func shareInt(_ key: Key) -> Int? {
        guard let number = shareNumber(key), abs(number) < 1e9 else { return nil }
        return Int(number.rounded())
    }

    func shareBool(_ key: Key) -> Bool? { shareValue(key)?.boolValue }

    /// ISO 8601 text or seconds since 1970.
    func shareDate(_ key: Key) -> Date? {
        guard let value = shareValue(key) else { return nil }
        if case .number(let seconds) = value, seconds.isFinite { return Date(timeIntervalSince1970: seconds) }
        return value.stringValue.flatMap(ExchangeDate.parse)
    }

    func shareWeek(_ key: Key) -> WeekKey? { shareText(key).flatMap { WeekKey($0) } }

    func shareDay(_ key: Key) -> DayKey? { shareText(key).flatMap { DayKey($0) } }

    /// The readable elements of a list; empty when missing.
    func shareList<T: Decodable>(_ type: T.Type, _ key: Key) -> [T] {
        ((try? decodeIfPresent([ShareLossy<T>].self, forKey: key)) ?? nil)?.compactMap(\.value) ?? []
    }

    /// The texts of a list (other values skipped).
    func shareTexts(_ key: Key) -> [String] {
        (shareValue(key)?.arrayValue ?? []).compactMap(\.stringValue)
    }

    /// A text map (values that aren't text skipped).
    func shareTextMap(_ key: Key) -> [String: String] {
        var result: [String: String] = [:]
        for (name, value) in shareValue(key)?.objectValue ?? [:] {
            if let text = value.stringValue { result[name] = text }
        }
        return result
    }

    /// A nested object, nil when missing or unreadable.
    func shareObject<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }
}

/// Texts in payloads are kept short: a payload never carries a novel.
enum ShareClamp {
    static func text(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)) + "…"
    }
}
