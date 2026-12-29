import Foundation

// Kv13: "Rückmeldung per Link" – the other person answers in the browser, no app needed.
//
//   1. The owner sends a link to the questionnaire page (`requestLink`): `https://…/thalia/r/#v=1&t=<token>&k=<key>&w=<week>
//      &n=<owner's name>&q=<the questions>`. Everything sits after `#`: a browser never sends that part to the server, so
//      the page's host sees neither the key nor the questions.
//   2. The page (docs/r/index.html) shows the questions; "Senden" seals the answers – a `ShareFeedback` payload, exactly
//      what Thalia's own form writes to `fb-<week>` – with AES-GCM under the key (WebCrypto) and hands the answer link on
//      (`answerLink`, the share sheet of the phone): `https://…/thalia/a/#v=1&t=<token>&d=<sealed answers>`.
//   3. The owner taps it: the page (docs/a/index.html) opens `thalia://antwort?t=…&d=…`, or the link is pasted into Thalia
//      ("Einladung einsetzen" reads both). Thalia finds its share by the token, opens the answers with the share's key and
//      takes them like fetched feedback (`ShareFeedback.validated` + `merge`).
//
// The answer link holds no key: only the owner, who has it, can read the answers.
//
// Kv14 – „Antworten automatisch empfangen“: with the owner's CloudKit web token set, the questionnaire link also carries
// `c=<token>&e=<p|d>` (`CloudDelivery`). After „Senden“ the page signs the other person in with their Apple ID (CloudKit
// JS – Apple lets only signed-in people write to the public database) and saves the sealed answers as the share's
// `fb-<week>` record, exactly what Thalia's own form writes. The owner's Thalia fetches that slot for link shares too
// (`cloudWeeks`) – nothing to tap. Without the token, or if the sign-in fails, the answer link works as before. The token
// is a web token of the container (origin-bound to the pages' host), kept in the owner's private data, never in the repo.

/// The links of "Rückmeldung per Link".
public enum FeedbackLink {
    /// The format of both links (`v=`).
    public static let version = 1
    /// The questionnaire page – GitHub Pages of the public repo, folder `docs/r`.
    public static let pageBase = "https://binisoft-at.github.io/thalia/r/"
    /// The answer page (`docs/a`): it only hands the answer on to Thalia.
    public static let answerBase = "https://binisoft-at.github.io/thalia/a/"
    /// `thalia://antwort?t=…&d=…` – what the answer page opens.
    public static let appHost = "antwort"
    /// An answer link's sealed part has at most this many characters (a full questionnaire with long texts has ~40 000).
    public static let answerLimit = 120_000
    /// Kv14: the iCloud container the page writes the answers to (the app's own).
    public static let cloudContainer = "iCloud.at.binisoft.thalia"

    // MARK: Automatic delivery (Kv14)

    /// Kv14: what the page needs to save the answers itself – the container's web token and its environment.
    public struct CloudDelivery: Equatable, Sendable {
        public var apiToken: String
        /// Production (TestFlight, App Store) or development (builds from Xcode).
        public var isProduction: Bool

        /// nil for a token that can't be one (pasted with spaces inside, too short, other characters).
        public init?(apiToken: String, isProduction: Bool) {
            let token: String = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard CloudDelivery.isToken(token) else { return nil }
            self.apiToken = token
            self.isProduction = isProduction
        }

        /// A CloudKit web token: 20–128 letters and digits (Apple's are 64 hex characters).
        public static func isToken(_ text: String) -> Bool {
            (20...128).contains(text.count) && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        }

        /// "c=…&e=p" – the link's part.
        var parameters: String { "c=\(apiToken)&e=\(isProduction ? "p" : "d")" }
    }

    /// Kv14: the weeks whose `fb-<week>` slot Thalia fetches for a link-only share – the running week and three before
    /// (an answer can come late), newest first.
    public static func cloudWeeks(currentWeek: WeekKey) -> [WeekKey] {
        (0..<4).map { currentWeek.adding(weeks: -$0) }
    }

    // MARK: The request

    /// What the questionnaire page needs.
    public struct Request: Equatable, Sendable {
        public var token: String
        public var key: String
        public var week: WeekKey
        /// The owner's name as the other person sees it ("Rückmeldung für Alex").
        public var ownerName: String
        public var survey: SharedSurvey
        /// Kv14: set when the page may save the answers itself.
        public var cloud: CloudDelivery?

        public init(token: String, key: String, week: WeekKey, ownerName: String, survey: SharedSurvey, cloud: CloudDelivery? = nil) {
            self.token = token
            self.key = key
            self.week = week
            self.ownerName = ShareInvite.cleanName(ownerName)
            self.survey = survey
            self.cloud = cloud
        }
    }

    /// The link to the questionnaire page for `share`'s person and `week`, with `survey`'s questions.
    /// Kv14: with `cloud`, the page saves the answers itself (after an Apple sign-in) besides offering the answer link.
    public static func requestLink(token: String, key: String, week: WeekKey, ownerName: String, survey: SharedSurvey,
                                   cloud: CloudDelivery? = nil) -> String {
        let questions: Data = (try? SharePayloadJSON.encode(survey)) ?? Data("{}".utf8)
        var parts: [String] = ["v=\(version)", "t=\(token)", "k=\(key)", "w=\(week.string)"]
        let name: String = ShareInvite.cleanName(ownerName)
        if !name.isEmpty { parts.append("n=" + ShareInvite.encodeName(name)) }
        if let cloud { parts.append(cloud.parameters) }
        parts.append("q=" + ShareBase64URL.encode(questions))
        return pageBase + "#" + parts.joined(separator: "&")
    }

    /// The request in a questionnaire link (as the page reads it); nil when its token, key, week or questions are broken.
    public static func request(in link: String) -> Request? {
        guard let fragment = fragment(of: link) else { return nil }
        let values: [String: String] = parameters(fragment)
        guard let token = values["t"]?.lowercased(), ShareInvite.isToken(token), let key = values["k"], ShareInvite.isKey(key),
              let weekText = values["w"], let week = WeekKey(weekText), week.string == weekText,
              let questionText = values["q"], let data = ShareBase64URL.decode(questionText),
              let survey = try? JSONDecoder().decode(SharedSurvey.self, from: data), !survey.questions.isEmpty else { return nil }
        let name: String = values["n"].flatMap { $0.removingPercentEncoding } ?? ""
        let cloud: CloudDelivery? = values["c"].flatMap { CloudDelivery(apiToken: $0, isProduction: values["e"] != "d") }
        return Request(token: token, key: key, week: week, ownerName: name, survey: survey, cloud: cloud)
    }

    /// The week a link asks about: from Friday on the running week, before that the last one (the week just closed).
    public static func suggestedWeek(today: DayKey) -> WeekKey {
        today.weekday >= .friday ? today.week : today.week.adding(weeks: -1)
    }

    /// Answers are taken for the running week and this many weeks before it (late ones count too – they rescore the
    /// closed week); anything older or in the future is refused.
    public static let acceptedWeeks = 12

    /// Whether answers for `week` are taken today.
    public static func accepts(week: WeekKey, today: DayKey) -> Bool {
        week <= today.week && week >= today.week.adding(weeks: -acceptedWeeks)
    }

    /// The message with the link ("Rückmeldung anfragen"): short, friendly, the week and the link on a line of its own.
    public static func message(link: String, week: WeekKey) -> String {
        "Magst du mir eine kurze Rückmeldung zu meiner Woche geben (KW \(week.week))? Das dauert etwa zwei Minuten:\n\(link)"
    }

    // MARK: The answer

    /// What comes back: the share's token and the sealed answers (base64url of nonce + ciphertext + tag).
    public struct Answer: Equatable, Sendable {
        public var token: String
        public var sealed: String

        public init?(token: String, sealed: String) {
            let token = token.lowercased()
            guard ShareInvite.isToken(token), !sealed.isEmpty, sealed.count <= FeedbackLink.answerLimit,
                  sealed.allSatisfy(FeedbackLink.isBase64URL) else { return nil }
            self.token = token
            self.sealed = sealed
        }

        /// "https://…/thalia/a/#v=1&t=…&d=…" – what the page sends back.
        public var link: String { FeedbackLink.answerBase + "#v=\(FeedbackLink.version)&t=\(token)&d=\(sealed)" }

        /// "thalia://antwort?t=…&d=…" – what the answer page opens.
        public var appLink: String { "\(ThaliaRoute.scheme)://\(FeedbackLink.appHost)?t=\(token)&d=\(sealed)" }

        /// The answers opened with the share's key; `ShareError` when the key doesn't fit or the data was changed.
        public func feedback(key: String, cipher: any ShareCipher) throws -> ShareFeedback {
            guard let data = ShareBase64URL.decode(sealed) else { throw ShareError.damaged }
            return try ShareCodec(cipher: cipher).payload(ShareFeedback.self, from: ShareCodec.valuePrefix + data.base64EncodedString(), key: key)
        }
    }

    /// Seals `feedback` under `key` – the page does the same in the browser; Thalia uses it in tests and the demo.
    public static func answer(_ feedback: ShareFeedback, token: String, key: String, cipher: any ShareCipher) throws -> Answer {
        let value: String = try ShareCodec(cipher: cipher).value(feedback, key: key)
        guard let data = Data(base64Encoded: String(value.dropFirst(ShareCodec.valuePrefix.count))),
              let answer = Answer(token: token, sealed: ShareBase64URL.encode(data)) else { throw ShareError.damaged }
        return answer
    }

    /// The answer in `text`: an answer link ("…/thalia/a/#…&t=…&d=…") or a `thalia://antwort?…` link, alone or among other
    /// words (a message with the link, a full stop after it). The link ends at the first space or line break. nil without
    /// one.
    public static func findAnswer(in text: String) -> Answer? {
        let limited: String = String(text.prefix(answerLimit + 4_000))
        for marker in ["/thalia/a/#", "\(ThaliaRoute.scheme)://\(appHost)?", "\(ThaliaRoute.scheme):\(appHost)?"] {
            var searchStart = limited.startIndex
            while let range = limited.range(of: marker, options: [.caseInsensitive], range: searchStart..<limited.endIndex) {
                let rest = limited[range.upperBound...]
                // The link runs until the first character that can't be in it; the sealed part ends with its last
                // base64url character (a full stop or "…" after the link isn't part of it).
                let link: String = String(rest.prefix(while: isLinkCharacter))
                let values = parameters(link)
                if let token = values["t"], let sealed = values["d"].map({ String($0.prefix(while: isBase64URL)) }),
                   let answer = Answer(token: token, sealed: sealed) {
                    return answer
                }
                searchStart = range.upperBound
            }
        }
        return nil
    }

    /// A `thalia://antwort` URL (valid or not) – routed before every other link.
    public static func isAnswerURL(_ url: URL) -> Bool {
        (url.scheme ?? "").lowercased() == ThaliaRoute.scheme && (url.host ?? "").lowercased() == appHost
    }

    // MARK: Helpers

    static func isBase64URL(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || character == "-" || character == "_")
    }

    static func isLinkCharacter(_ character: Character) -> Bool {
        isBase64URL(character) || "=&%.~".contains(character)
    }

    /// The part after `#` of a link (the whole text when it has no `#` but looks like parameters).
    static func fragment(of link: String) -> String? {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hash = trimmed.firstIndex(of: "#") { return String(trimmed[trimmed.index(after: hash)...]) }
        return trimmed.contains("=") ? trimmed : nil
    }

    /// "a=1&b=2" → ["a": "1", "b": "2"] (the first value of a name counts; at most 16 parameters).
    static func parameters(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for pair in text.split(separator: "&").prefix(16) {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2, result[parts[0]] == nil else { continue }
            result[parts[0]] = parts[1]
        }
        return result
    }
}
