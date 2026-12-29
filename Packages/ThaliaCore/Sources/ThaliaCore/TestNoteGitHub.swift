import Foundation

// Kv14: „An Claude senden“ – the test notes go, on a button press, to the owner's private GitHub repository for test
// notes, shared by every Binisoft app (agreed between the apps: „binisoft-test-notes v1“):
//   • per app one branch `inbox-<app>` (here `inbox-thalia`) and one open (draft) pull request „<App>: Testnotizen“ from
//     it to the default branch – the developer's chat session for the app follows it and gets each comment in its chat;
//   • one sending = one commit with `<app>/<yyyy-MM-dd-HHmmss>/notes.md`, the pictures and `log.txt`, then one comment:
//     first line `<!-- binisoft-test-notes v1 app=<app> -->`, then the notes' text (at most 60 000 characters, "@"
//     defused) and the folder;
//   • one fine-grained token for that repository alone (Contents and Pull requests: Read and write), entered once in any
//     app: the shared keychain item `at.binisoft.test-notes` / `github` with JSON {"repository", "token"}.
// Thalia refuses a public repository. Logs hold counts and status codes only. This file is the pure part: the target,
// the credential, the paths, the requests' bodies, the comment and the messages.

/// Kv14: the way to the developer's chat through the private test-notes repository.
public enum TestNoteGitHub {
    /// The app's name in paths, the branch and the marker.
    public static let app = "thalia"
    /// The branch the sendings go to.
    public static let branch = "inbox-" + app
    /// The pull request the comments go to.
    public static let pullTitle = "Thalia: Testnotizen"
    /// The report's file name in a sending's folder.
    public static let reportFileName = "notes.md"
    /// The log's file name in a sending's folder.
    public static let logFileName = "log.txt"
    /// The comment's first line – how a session tells the apps' comments apart.
    public static let marker = "<!-- binisoft-test-notes v1 app=\(app) -->"
    /// The shared keychain item every Binisoft app reads.
    public static let keychainService = "at.binisoft.test-notes"
    public static let keychainAccount = "github"
    /// GitHub takes 65 536 characters in a comment; the report is cut a little below.
    public static let commentLimit = 60_000
    /// The API.
    public static let apiBase = "https://api.github.com"

    // MARK: Target, token, credential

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

    /// The shared credential: {"repository": "owner/name", "token": "…"}.
    public struct Credential: Codable, Equatable, Sendable {
        public let repository: String
        public let token: String

        public init(repository: String, token: String) {
            self.repository = repository
            self.token = token
        }

        /// The repository, when it reads as one.
        public var target: Target? { Target(repository) }

        public var encoded: Data? { try? JSONEncoder().encode(self) }

        /// nil for anything but a credential with a repository and a plausible token.
        public static func decode(_ data: Data) -> Credential? {
            guard let credential = try? JSONDecoder().decode(Credential.self, from: data), credential.target != nil,
                  TestNoteGitHub.isToken(credential.token) else { return nil }
            return credential
        }
    }

    // MARK: Paths

    /// „thalia/2026-12-29-140512“ – one folder per sending.
    public static func folder(now: Date, calendar: Calendar = .current) -> String {
        let parts: DateComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        let two = TestNoteReport.two
        return "\(app)/\(parts.year ?? 0)-\(two(parts.month))-\(two(parts.day))-\(two(parts.hour))\(two(parts.minute))\(two(parts.second))"
    }

    /// One file of a sending: the report (no source) or a picture (its file name in the store) and its path.
    public struct Upload: Equatable, Sendable {
        public let source: String?
        public let path: String

        public init(source: String?, path: String) {
            self.source = source
            self.path = path
        }
    }

    /// The report first, then every picture with the report's names („bild-1-1.jpg“) next to it.
    public static func uploads(notes: [TestNote], folder: String) -> [Upload] {
        var uploads: [Upload] = [Upload(source: nil, path: folder + "/" + reportFileName)]
        for (offset, note) in TestNoteReport.ordered(notes).enumerated() {
            for (index, source) in note.images.enumerated() {
                uploads.append(Upload(source: source, path: folder + "/" + TestNoteExport.imageName(entry: offset + 1, index: index + 1)))
            }
        }
        return uploads
    }

    /// "/repos/owner/name/contents/…" – the API path of a file.
    public static func contentsPath(_ target: Target, path: String) -> String {
        let encoded: String = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        return "/repos/\(target.fullName)/contents/\(encoded)"
    }

    /// The link that shows a file of the branch on GitHub (pictures render for whoever may read the repository).
    public static func fileLink(_ target: Target, path: String) -> String {
        let encoded: String = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        return "https://github.com/\(target.fullName)/blob/\(branch)/\(encoded)?raw=true"
    }

    /// "/repos/owner/name/pulls?state=open&head=owner:inbox-thalia".
    public static func openPullsPath(_ target: Target) -> String {
        "/repos/\(target.fullName)/pulls?state=open&head=\(target.owner):\(branch)"
    }

    // MARK: Texts

    /// "@" can't mention anyone: a zero-width joiner after it.
    public static func defused(_ text: String) -> String {
        text.replacingOccurrences(of: "@", with: "@\u{200D}")
    }

    /// The comment: the marker, the report (cut at `commentLimit`, "@" defused), the folder and the pictures.
    public static func comment(report: String, target: Target, folder: String, imagePaths: [String]) -> String {
        var text: String = report.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > commentLimit {
            text = String(text.prefix(commentLimit)) + "\n\n… (gekürzt – der ganze Text steht in `\(folder)/\(reportFileName)`)"
        }
        var lines: [String] = [marker, defused(text), "", "---", "Ordner: `\(folder)/` im Branch `\(branch)`."]
        for path in imagePaths {
            let name: String = path.split(separator: "/").last.map(String.init) ?? path
            lines.append("![\(name)](\(fileLink(target, path: path)))")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The pull request's description.
    public static let pullBody = """
        Thalia legt hier Testnotizen ab („An Claude senden“): jede Sendung ist ein Commit unter `thalia/` und ein \
        Kommentar. Nicht mergen – dieses Repository bleibt privat.
        """

    /// The first file of an empty repository.
    public static let readme = """
        # Testnotizen

        Hier legen die Binisoft-Apps ihre Testnotizen ab („An Claude senden“): je App ein Branch `inbox-<app>` und ein \
        Pull Request „<App>: Testnotizen“. Dieses Repository bleibt privat.

        """

    /// The commit message of a sending: „Thalia: Testnotizen 29.12.2026 14:05 (3)“.
    public static func commitMessage(now: Date, count: Int, calendar: Calendar = .current) -> String {
        let time: String = TestNoteReport.timeText(now, calendar: calendar)
        let clock: String = time.split(separator: " ").last.map(String.init) ?? time
        return "\(pullTitle) \(TestNoteReport.dayText(now, calendar: calendar)) \(clock) (\(count))"
    }

    // MARK: Messages

    /// A public repository: never.
    public static func publicRepository(_ target: Target) -> String {
        "„\(target.fullName)“ ist öffentlich. Testnotizen gehen nur an ein privates Repository – auf GitHub unter Settings → General → Danger Zone → „Change visibility“ auf „Private“ stellen oder ein privates anlegen."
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

    // MARK: Requests

    /// PUT /contents: the first file of an empty repository.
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

    /// POST /git/blobs: a file's content.
    public struct BlobRequest: Encodable, Equatable, Sendable {
        public let content: String
        public let encoding: String

        public init(data: Data) {
            self.content = data.base64EncodedString()
            self.encoding = "base64"
        }
    }

    /// POST /git/trees: the files of a sending on top of the branch's tree.
    public struct TreeRequest: Encodable, Equatable, Sendable {
        public struct Entry: Encodable, Equatable, Sendable {
            public let path: String
            public let mode: String
            public let type: String
            public let sha: String

            public init(path: String, sha: String) {
                self.path = path
                self.mode = "100644"
                self.type = "blob"
                self.sha = sha
            }
        }

        public let baseTree: String
        public let tree: [Entry]

        enum CodingKeys: String, CodingKey {
            case baseTree = "base_tree"
            case tree
        }

        public init(baseTree: String, tree: [Entry]) {
            self.baseTree = baseTree
            self.tree = tree
        }
    }

    /// POST /git/commits.
    public struct CommitRequest: Encodable, Equatable, Sendable {
        public let message: String
        public let tree: String
        public let parents: [String]

        public init(message: String, tree: String, parent: String) {
            self.message = message
            self.tree = tree
            self.parents = [parent]
        }
    }

    /// PATCH /git/refs/heads/<branch>: never forced.
    public struct RefUpdate: Encodable, Equatable, Sendable {
        public let sha: String
        public let force: Bool

        public init(sha: String) {
            self.sha = sha
            self.force = false
        }
    }

    /// POST /pulls – a draft (a plan without drafts in private repositories answers 422: then once more without).
    public struct PullRequest: Encodable, Equatable, Sendable {
        public let title: String
        public let head: String
        public let base: String
        public let body: String
        public let draft: Bool

        public init(base: String, draft: Bool = true) {
            self.title = TestNoteGitHub.pullTitle
            self.head = TestNoteGitHub.branch
            self.base = base
            self.body = TestNoteGitHub.pullBody
            self.draft = draft
        }
    }

    /// POST /issues/<n>/comments.
    public struct CommentRequest: Encodable, Equatable, Sendable {
        public let body: String

        public init(body: String) {
            self.body = body
        }
    }

    // MARK: Answers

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

    /// Any answer with a "sha" (a blob, a tree, a commit).
    public struct Created: Decodable, Equatable, Sendable {
        public let sha: String
    }

    /// GET /git/commits/<sha>: its tree.
    public struct GitCommit: Decodable, Equatable, Sendable {
        public struct Tree: Decodable, Equatable, Sendable {
            public let sha: String
        }

        public let tree: Tree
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
}
