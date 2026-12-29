import Foundation

// Kv14: „An Claude senden“ – the test notes go, on a button press, to a private GitHub repository of the owner: the
// report and the pictures as files in the branch `testnotizen` (one folder per sending, `notizen/2026-12-29-140512/`),
// and the report as a comment on the one open pull request „Testnotizen“. A Claude Code session that follows that pull
// request gets each comment in its chat – the closest the app can come to typing into the chat itself.
//
// Set up once: a private repository and a fine-grained token for only that repository (Contents and Pull requests:
// Read and write), pasted into Thalia; the token lives in the Keychain only. Thalia refuses a public repository. This
// file is the pure part: the target, the token check, the paths, the requests' bodies, the comment and the messages.

/// Kv14: the way to the developer's chat through a private GitHub repository.
public enum TestNoteGitHub {
    /// The branch the files go to.
    public static let branch = "testnotizen"
    /// The pull request the comments go to.
    public static let pullTitle = "Testnotizen"
    /// The folder of the sendings in the branch.
    public static let notesFolder = "notizen"
    /// GitHub takes 65 536 characters in a comment; the report is cut a little below.
    public static let commentLimit = 60_000
    /// The API.
    public static let apiBase = "https://api.github.com"

    // MARK: Target and token

    /// "owner/name" of the repository.
    public struct Target: Equatable, Sendable {
        public let owner: String
        public let name: String

        public var fullName: String { owner + "/" + name }

        /// From "owner/name", "github.com/owner/name" or a copied https link (".git" and a last "/" allowed); nil for
        /// anything else.
        public init?(_ text: String) {
            var rest: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in ["https://", "http://"] where rest.lowercased().hasPrefix(prefix) { rest = String(rest.dropFirst(prefix.count)) }
            if rest.lowercased().hasPrefix("www.") { rest = String(rest.dropFirst(4)) }
            if rest.lowercased().hasPrefix("github.com/") { rest = String(rest.dropFirst("github.com/".count)) }
            while rest.hasSuffix("/") { rest = String(rest.dropLast()) }
            if rest.lowercased().hasSuffix(".git") { rest = String(rest.dropLast(4)) }
            let parts: [String] = rest.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2, Target.isOwner(parts[0]), Target.isName(parts[1]) else { return nil }
            owner = parts[0]
            name = parts[1]
        }

        /// 1–39 letters, digits and "-", not at the ends.
        static func isOwner(_ text: String) -> Bool {
            (1...39).contains(text.count) && !text.hasPrefix("-") && !text.hasSuffix("-")
                && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }

        /// 1–100 letters, digits, ".", "-" and "_", not "." or "..".
        static func isName(_ text: String) -> Bool {
            (1...100).contains(text.count) && text != "." && text != ".."
                && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_") }
        }
    }

    /// A GitHub token: 20–255 letters, digits and "_" ("github_pat_…", "ghp_…").
    public static func isToken(_ text: String) -> Bool {
        (20...255).contains(text.count) && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }

    // MARK: Paths

    /// „notizen/2026-12-29-140512“ – one folder per sending.
    public static func folder(now: Date, calendar: Calendar = .current) -> String {
        let parts: DateComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        let two = TestNoteReport.two
        return "\(notesFolder)/\(parts.year ?? 0)-\(two(parts.month))-\(two(parts.day))-\(two(parts.hour))\(two(parts.minute))\(two(parts.second))"
    }

    /// One file of a sending: the report (no source) or a picture (its file name in the store) and its path in the branch.
    public struct Upload: Equatable, Sendable {
        public let source: String?
        public let path: String

        public init(source: String?, path: String) {
            self.source = source
            self.path = path
        }
    }

    /// The report first, then every picture with the names of the report („bilder/bild-1-1.jpg“).
    public static func uploads(notes: [TestNote], folder: String) -> [Upload] {
        [Upload(source: nil, path: folder + "/" + TestNoteExport.reportFileName)]
            + TestNoteExport.files(notes: notes).map { Upload(source: $0.source, path: folder + "/" + $0.path) }
    }

    /// "/repos/owner/name/contents/notizen/…" – the API path of a file.
    public static func contentsPath(_ target: Target, path: String) -> String {
        let encoded: String = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        return "/repos/\(target.fullName)/contents/\(encoded)"
    }

    /// The link that shows a file of the branch on GitHub (pictures render for whoever may read the repository).
    public static func fileLink(_ target: Target, path: String) -> String {
        let encoded: String = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        return "https://github.com/\(target.fullName)/blob/\(branch)/\(encoded)?raw=true"
    }

    // MARK: Texts

    /// The comment: the report (cut at `commentLimit`), then where the files are and the pictures.
    public static func comment(report: String, target: Target, folder: String, imagePaths: [String]) -> String {
        var text: String = report.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > commentLimit {
            text = String(text.prefix(commentLimit)) + "\n\n… (gekürzt – der ganze Text steht in `\(folder)/\(TestNoteExport.reportFileName)`)"
        }
        var lines: [String] = [text, "", "---", "Dateien: `\(folder)/` im Branch `\(branch)`."]
        for path in imagePaths {
            let name: String = path.split(separator: "/").last.map(String.init) ?? path
            lines.append("![\(name)](\(fileLink(target, path: path)))")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The pull request's description.
    public static let pullBody = """
        Thalia legt hier Testnotizen ab („An Claude senden“): jede Sendung ist ein Kommentar, die Dateien liegen unter \
        `notizen/`. Nicht mergen – dieses Repository bleibt privat.
        """

    /// The first file of an empty repository.
    public static let readme = """
        # Testnotizen

        Hier legt Thalia Testnotizen ab („An Claude senden“), im Branch `testnotizen` und als Kommentare am Pull Request \
        „Testnotizen“. Dieses Repository bleibt privat.

        """

    /// The commit message of a sending: „Testnotizen 29.12.2026 14:05“.
    public static func commitMessage(now: Date, calendar: Calendar = .current) -> String {
        let time: String = TestNoteReport.timeText(now, calendar: calendar)
        let day: String = TestNoteReport.dayText(now, calendar: calendar)
        return "\(pullTitle) \(day) \(time.split(separator: " ").last.map(String.init) ?? time)"
    }

    // MARK: Messages

    /// A public repository: never.
    public static func publicRepository(_ target: Target) -> String {
        "„\(target.fullName)“ ist öffentlich. Testnotizen gehen nur an ein privates Repository – dort auf GitHub unter Settings → General → Danger Zone → „Change visibility“ auf „Private“ stellen oder ein privates anlegen."
    }

    /// What an HTTP status means for the person.
    public static func problem(status: Int, target: Target) -> String {
        switch status {
        case 401:
            return "GitHub nimmt den Token nicht (mehr) an. Einen neuen anlegen und einsetzen."
        case 403:
            return "Der Token darf das nicht. Er braucht für „\(target.fullName)“: Contents und Pull requests – „Read and write“."
        case 404:
            return "„\(target.fullName)“ wurde nicht gefunden – den Namen prüfen und ob der Token Zugriff darauf hat."
        case 409, 422:
            return "GitHub hat die Sendung abgelehnt (Fehler \(status)). Gleich noch einmal versuchen."
        default:
            return "GitHub antwortet mit Fehler \(status). Später noch einmal versuchen."
        }
    }

    // MARK: Requests and answers

    /// PUT /contents: a new file.
    public struct ContentsRequest: Encodable, Equatable, Sendable {
        public let message: String
        public let content: String
        public let branch: String?

        public init(message: String, data: Data, branch: String?) {
            self.message = message
            self.content = data.base64EncodedString()
            self.branch = branch
        }
    }

    /// POST /git/refs: the branch.
    public struct RefRequest: Encodable, Equatable, Sendable {
        public let ref: String
        public let sha: String

        public init(branch: String, sha: String) {
            self.ref = "refs/heads/" + branch
            self.sha = sha
        }
    }

    /// POST /pulls.
    public struct PullRequest: Encodable, Equatable, Sendable {
        public let title: String
        public let head: String
        public let base: String
        public let body: String

        public init(base: String) {
            self.title = TestNoteGitHub.pullTitle
            self.head = TestNoteGitHub.branch
            self.base = base
            self.body = TestNoteGitHub.pullBody
        }
    }

    /// POST /issues/<n>/comments.
    public struct CommentRequest: Encodable, Equatable, Sendable {
        public let body: String

        public init(body: String) {
            self.body = body
        }
    }

    /// GET /repos/owner/name.
    public struct Repository: Decodable, Equatable, Sendable {
        public let isPrivate: Bool
        public let defaultBranch: String

        enum CodingKeys: String, CodingKey {
            case isPrivate = "private"
            case defaultBranch = "default_branch"
        }

        public init(isPrivate: Bool, defaultBranch: String) {
            self.isPrivate = isPrivate
            self.defaultBranch = defaultBranch
        }
    }

    /// GET /git/ref/heads/<branch>.
    public struct Ref: Decodable, Equatable, Sendable {
        public struct Object: Decodable, Equatable, Sendable {
            public let sha: String
        }

        public let object: Object
    }

    /// A pull request (GET /pulls, POST /pulls).
    public struct Pull: Decodable, Equatable, Sendable {
        public let number: Int
        public let htmlURL: String

        enum CodingKeys: String, CodingKey {
            case number
            case htmlURL = "html_url"
        }
    }

    /// The comment written (POST /issues/<n>/comments).
    public struct Comment: Decodable, Equatable, Sendable {
        public let htmlURL: String

        enum CodingKeys: String, CodingKey {
            case htmlURL = "html_url"
        }
    }

    /// "/repos/owner/name/pulls?state=open&head=owner:testnotizen".
    public static func openPullsPath(_ target: Target) -> String {
        "/repos/\(target.fullName)/pulls?state=open&head=\(target.owner):\(branch)"
    }
}
