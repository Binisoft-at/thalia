import Foundation

// Kv12 wave 3: the invite link and the names of the public records.
//   - `ShareInvite`: `thalia://teilen?t=<token>&k=<key>&n=<name>` – token 16 random bytes as 32 hex characters, key 32
//     random bytes base64url without padding (43 characters), name percent-encoded (≤ 40 characters). Found in any pasted
//     text (Messages adds words around it), with spaces or line breaks inside the link; wrong lengths are refused.
//   - `ShareSlot`: what a public record holds – `now`, `week-<YYYY-Www>`, `fb-<YYYY-Www>`, `meta`.
//   - `ShareRecordNaming`: a record's name is `"t-" + hex(SHA256("thalia-share|" + token + "|" + slot))`, the first 40
//     hex characters – a stranger who lists public records learns nothing linkable. The hash is the App's (CryptoKit);
//     Core takes a `ShareHasher`, so tests use a fake.

// MARK: - The invite link

/// An invite to follow someone's goals: the link's token, key and name.
public struct ShareInvite: Equatable, Hashable, Sendable {
    /// 32 lowercase hex characters (16 random bytes).
    public let token: String
    /// 43 base64url characters without padding (32 random bytes).
    public let key: String
    /// The owner's display name (≤ 40 characters, may be empty).
    public let name: String

    /// The link's scheme and host: `thalia://teilen`.
    public static let scheme = ThaliaRoute.scheme
    public static let host = "teilen"
    /// Characters of a token, of a key, of a name at most.
    public static let tokenLength = 32
    public static let keyLength = 43
    public static let nameLimit = 40

    /// nil when the token isn't 32 hex characters or the key isn't 32 bytes in base64url (43 characters).
    public init?(token: String, key: String, name: String = "") {
        let token = token.lowercased()
        guard ShareInvite.isToken(token), ShareInvite.isKey(key) else { return nil }
        self.token = token
        self.key = key
        self.name = ShareInvite.cleanName(name)
    }

    /// A new invite with a fresh token and key.
    public static func make<R: RandomNumberGenerator>(name: String, using generator: inout R) -> ShareInvite {
        // The generated values always have the right form.
        ShareInvite(token: newToken(using: &generator), key: newKey(using: &generator), name: name)!
    }

    /// "thalia://teilen?t=…&k=…&n=Alex%20B" (without `&n=` when there is no name).
    public var link: String {
        var text = "\(ShareInvite.scheme)://\(ShareInvite.host)?t=\(token)&k=\(key)"
        if !name.isEmpty { text += "&n=" + ShareInvite.encodeName(name) }
        return text
    }

    /// The link as a URL.
    public var url: URL? { URL(string: link) }

    /// The key's 32 bytes.
    public var keyData: Data? { ShareBase64URL.decode(key) }

    /// The invite in `url`; nil for any other link.
    public init?(url: URL) {
        guard let invite = ShareInvite.find(in: url.absoluteString) else { return nil }
        self = invite
    }

    /// A `thalia://teilen…` link (valid or not; also "thalia:teilen…" without the slashes) – `AppModel.open(_:)` routes
    /// it to "Einladung annehmen" before every other rule. Every link of this form that holds a valid invite is read by
    /// `init(url:)`.
    public static func isInviteURL(_ url: URL) -> Bool {
        guard (url.scheme ?? "").lowercased() == scheme else { return false }
        if (url.host ?? "").lowercased() == host { return true }
        var rest = Substring(url.absoluteString.lowercased().dropFirst(scheme.count + 1))
        var slashes = 0
        while slashes < 2, rest.first == "/" {
            rest = rest.dropFirst()
            slashes += 1
        }
        guard rest.hasPrefix(host) else { return false }
        // "teilen" itself, not the start of another word.
        guard let next = rest.dropFirst(host.count).first else { return true }
        return "?/#".contains(next)
    }

    // MARK: Finding a link in text

    /// At most this many characters of a text are searched (a real invite has fewer than 200): hostile text pasted or
    /// opened as a link never holds the main thread.
    public static let scanLimit = 65_536
    /// An unknown parameter's value is skipped for at most this many characters.
    static let unknownValueLimit = 128
    /// A link has at most this many parameters (an invite has three).
    static let parameterLimit = 8
    /// Spaces and line breaks skipped in one place at most (a link broken across lines has a few).
    static let spaceLimit = 64

    /// The first valid invite link in `text` – alone or among other words, with spaces or line breaks inside it (also
    /// inside the token and the key); nil when there is none or its token or key has the wrong length. Linear in the
    /// text: every try at a start reads a bounded number of characters.
    public static func find(in text: String) -> ShareInvite? {
        let chars = Array(text.prefix(scanLimit))
        var start = 0
        while let match = locateStart(in: chars, from: start) {
            if let invite = scanParameters(chars, from: match.end) { return invite }
            start = match.start + 1
        }
        return nil
    }

    /// The same as `find(in:)` – a link typed or pasted on its own.
    public static func parse(_ text: String) -> ShareInvite? { find(in: text) }

    /// "thalia://teilen" – also "thalia:teilen" (what `isInviteURL` accepts), any case, spaces or line breaks between its
    /// characters – at or after `from`: where it starts and the index after it.
    static func locateStart(in chars: [Character], from: Int) -> (start: Int, end: Int)? {
        let schemePattern = Array("\(scheme):")
        let hostPattern = Array(host)
        guard from < chars.count else { return nil }
        var index = from
        while index < chars.count {
            if lower(chars[index]) == schemePattern[0], let afterScheme = match(schemePattern, in: chars, at: index) {
                // Up to two slashes after "thalia:".
                var position = skipSpace(chars, afterScheme)
                var slashes = 0
                while slashes < 2, position < chars.count, chars[position] == "/" {
                    slashes += 1
                    position = skipSpace(chars, position + 1)
                }
                if let end = match(hostPattern, in: chars, at: position) { return (index, end) }
            }
            index += 1
        }
        return nil
    }

    /// The index after `pattern` when it starts at `at` (whitespace between its characters skipped); nil otherwise.
    static func match(_ pattern: [Character], in chars: [Character], at: Int) -> Int? {
        var index = at
        for (offset, expected) in pattern.enumerated() {
            if offset > 0 { index = skipSpace(chars, index) }
            guard index < chars.count, lower(chars[index]) == expected else { return nil }
            index += 1
        }
        return index
    }

    /// "?t=…&k=…&n=…" after the start (an optional "/" before "?"); any order, unknown parameters skipped.
    static func scanParameters(_ chars: [Character], from: Int) -> ShareInvite? {
        var index = skipSpace(chars, from)
        if index < chars.count, chars[index] == "/" { index = skipSpace(chars, index + 1) }
        guard index < chars.count, chars[index] == "?" else { return nil }
        index += 1
        var token: String?
        var key: String?
        var name = ""
        var parameters = 0
        while parameters < parameterLimit {
            parameters += 1
            index = skipSpace(chars, index)
            var parameter = ""
            while index < chars.count, chars[index].isASCII, chars[index].isLetter, parameter.count < 16 {
                parameter.append(lower(chars[index]))
                index += 1
            }
            index = skipSpace(chars, index)
            guard !parameter.isEmpty, index < chars.count, chars[index] == "=" else { break }
            index += 1
            switch parameter {
            case "t":
                guard let value = fixed(chars, from: &index, length: tokenLength, allowed: isHexCharacter) else { return nil }
                token = value.lowercased()
            case "k":
                guard let value = fixed(chars, from: &index, length: keyLength, allowed: isKeyCharacter) else { return nil }
                key = value
            case "n":
                // Spaces after "=" (not a line break: the words after an empty name are no name).
                let first = index
                while index < chars.count, index - first < spaceLimit, chars[index] == " " || chars[index] == "\t" { index += 1 }
                name = nameValue(chars, from: &index)
            default:
                // Bounded: a hostile "x=" without an end never makes every later start read the whole text.
                var skipped = 0
                while index < chars.count, chars[index] != "&", !chars[index].isWhitespace {
                    skipped += 1
                    guard skipped <= unknownValueLimit else { return nil }
                    index += 1
                }
            }
            let next = skipSpace(chars, index)
            guard next < chars.count, chars[next] == "&" else { break }
            index = next + 1
        }
        guard let token, let key else { return nil }
        return ShareInvite(token: token, key: key, name: name)
    }

    /// Exactly `length` characters of `allowed`, whitespace between them skipped; nil when fewer come before another
    /// character, or when one more follows right after (too long).
    static func fixed(_ chars: [Character], from index: inout Int, length: Int, allowed: (Character) -> Bool) -> String? {
        var value = ""
        var count = 0
        var position = skipSpace(chars, index)
        while count < length {
            position = count == 0 ? position : skipSpace(chars, position)
            guard position < chars.count, allowed(chars[position]) else { return nil }
            value.append(chars[position])
            count += 1
            position += 1
        }
        if position < chars.count, allowed(chars[position]) { return nil }
        index = position
        return value
    }

    /// The name's characters (percent escapes, letters, digits, "-_~.+"); a line break inside an escape ("%2\n0") is
    /// skipped. Punctuation at its end (from the text around it) and a broken escape are dropped.
    static func nameValue(_ chars: [Character], from index: inout Int) -> String {
        var raw = ""
        var count = 0
        var position = index
        while position < chars.count, count < nameLimit * 12 {
            let character = chars[position]
            if isNameCharacter(character) {
                raw.append(character)
                count += 1
                position += 1
            } else if character.isWhitespace, pendingEscape(raw) {
                position = skipSpace(chars, position)
            } else {
                break
            }
        }
        index = position
        while let last = raw.last, ".,;:!?)".contains(last) { raw.removeLast() }
        while pendingEscape(raw) { raw.removeLast() }
        let spaced = raw.replacingOccurrences(of: "+", with: " ")
        return cleanName(spaced.removingPercentEncoding ?? spaced)
    }

    /// The text ends in "%" or "%X" – an escape still waiting for its digits.
    static func pendingEscape(_ text: String) -> Bool {
        let tail = Array(text.suffix(2))
        if tail.last == "%" { return true }
        return tail.count == 2 && tail[0] == "%" && isHexCharacter(tail[1])
    }

    /// The index after the spaces, line breaks and zero-width spaces at `index` – at most `spaceLimit` of them.
    static func skipSpace(_ chars: [Character], _ index: Int) -> Int {
        var position = index
        while position < chars.count, position - index < spaceLimit, chars[position].isWhitespace || chars[position] == "\u{200B}" {
            position += 1
        }
        return position
    }

    static func lower(_ character: Character) -> Character {
        character.isASCII ? Character(character.lowercased()) : character
    }

    static func isHexCharacter(_ character: Character) -> Bool {
        character.isASCII && character.isHexDigit
    }

    static func isKeyCharacter(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || character == "-" || character == "_")
    }

    static func isNameCharacter(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || "-_~.%+".contains(character))
    }

    // MARK: Values

    /// 32 hex characters, any case.
    public static func isToken(_ text: String) -> Bool {
        text.count == tokenLength && text.allSatisfy(isHexCharacter)
    }

    /// 43 base64url characters that decode to 32 bytes.
    public static func isKey(_ text: String) -> Bool {
        text.count == keyLength && text.allSatisfy(isKeyCharacter) && ShareBase64URL.decode(text)?.count == 32
    }

    /// One line, no control characters, at most 40 characters.
    public static func cleanName(_ name: String) -> String {
        // Line breaks and tabs are spaces; other control characters go.
        let spaced = String(String.UnicodeScalarView(name.unicodeScalars.map { scalar -> Unicode.Scalar in
            CharacterSet.whitespacesAndNewlines.contains(scalar) ? " " : scalar
        }))
        let visible = String(spaced.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
        return String(WeekPlanningText.clean(visible).prefix(nameLimit)).trimmingCharacters(in: .whitespaces)
    }

    /// The name for the link: letters and digits of ASCII, "-", "_", "~" as they are, everything else percent-encoded.
    static func encodeName(_ name: String) -> String {
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_~")
        return name.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    /// 16 random bytes as 32 lowercase hex characters.
    public static func newToken<R: RandomNumberGenerator>(using generator: inout R) -> String {
        randomBytes(16, using: &generator).map { byte in
            let text = String(byte, radix: 16)
            return text.count == 1 ? "0" + text : text
        }.joined()
    }

    /// 32 random bytes, base64url without padding.
    public static func newKey<R: RandomNumberGenerator>(using generator: inout R) -> String {
        ShareBase64URL.encode(Data(randomBytes(32, using: &generator)))
    }

    static func randomBytes<R: RandomNumberGenerator>(_ count: Int, using generator: inout R) -> [UInt8] {
        (0..<count).map { _ in UInt8.random(in: 0...255, using: &generator) }
    }
}

extension ShareInvite: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Never the key (`ShareRedaction`): "ShareInvite(t=0123…, k=…, n=Alex)".
    public var description: String { "ShareInvite(t=\(ShareRedaction.token(token)), k=\(ShareRedaction.key), n=\(name))" }

    public var debugDescription: String { description }

    public var customMirror: Mirror {
        Mirror(self, children: ["token": ShareRedaction.token(token), "key": ShareRedaction.key, "name": name], displayStyle: .struct)
    }
}

/// Base64url without padding (RFC 4648 §5): "+" → "-", "/" → "_", no "=".
public enum ShareBase64URL {
    public static func encode(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// nil for text that isn't base64url.
    public static func decode(_ text: String) -> Data? {
        guard text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        guard remainder != 1 else { return nil }
        if remainder > 0 { base64 += String(repeating: "=", count: 4 - remainder) }
        return Data(base64Encoded: base64)
    }
}

// MARK: - The public records

/// What one public record of a share holds.
public enum ShareSlot: Equatable, Hashable, Sendable, CustomStringConvertible {
    /// The running week (the owner's snapshot).
    case now
    /// One week's snapshot ("week-2026-W52").
    case week(WeekKey)
    /// The other person's feedback for a week ("fb-2026-W52").
    case feedback(WeekKey)
    /// The owner's name, the scope summary, the feedback questionnaire, the published weeks, the end.
    case meta

    /// "now", "week-2026-W52", "fb-2026-W52", "meta".
    public var string: String {
        switch self {
        case .now: return "now"
        case .week(let week): return "week-" + week.string
        case .feedback(let week): return "fb-" + week.string
        case .meta: return "meta"
        }
    }

    public var description: String { string }

    /// The slot in "now", "week-2026-W52", "fb-2026-W52", "meta"; nil otherwise.
    public init?(_ text: String) {
        switch text {
        case "now": self = .now
        case "meta": self = .meta
        default:
            if text.hasPrefix("week-"), let week = WeekKey(String(text.dropFirst(5))), week.string == String(text.dropFirst(5)) {
                self = .week(week)
            } else if text.hasPrefix("fb-"), let week = WeekKey(String(text.dropFirst(3))), week.string == String(text.dropFirst(3)) {
                self = .feedback(week)
            } else {
                return nil
            }
        }
    }

    /// The week of a week or feedback slot.
    public var week: WeekKey? {
        switch self {
        case .week(let week), .feedback(let week): return week
        default: return nil
        }
    }
}

/// SHA-256 – the App's (CryptoKit); tests use a fake.
public protocol ShareHasher: Sendable {
    /// The 32-byte SHA-256 digest of `data`.
    func sha256(_ data: Data) -> Data
}

/// The names of a share's public records.
public enum ShareRecordNaming {
    /// Every record name starts with this.
    public static let namePrefix = "t-"
    /// Hex characters of the digest in a name.
    public static let hexLength = 40

    /// The text that is hashed: "thalia-share|<token>|<slot>".
    public static func input(token: String, slot: ShareSlot) -> String {
        "thalia-share|\(token.lowercased())|\(slot.string)"
    }

    /// "t-" + the first 40 lowercase hex characters of SHA-256(`input`).
    public static func recordName(token: String, slot: ShareSlot, hasher: any ShareHasher) -> String {
        let digest = hasher.sha256(Data(input(token: token, slot: slot).utf8))
        return namePrefix + String(hex(digest).prefix(hexLength))
    }

    /// Lowercase hex of `data`.
    public static func hex(_ data: Data) -> String {
        data.map { byte in
            let text = String(byte, radix: 16)
            return text.count == 1 ? "0" + text : text
        }.joined()
    }

    /// A name of this form ("t-" + 40 lowercase hex characters).
    public static func isRecordName(_ text: String) -> Bool {
        guard text.hasPrefix(namePrefix) else { return false }
        let rest = text.dropFirst(namePrefix.count)
        return rest.count == hexLength && rest.allSatisfy { $0.isASCII && ($0.isNumber || ("a"..."f").contains($0)) }
    }
}
