// Kv14: „An Claude senden“ – the test notes go to the owner's private GitHub repository (`TestNoteGitHub` in ThaliaCore
// has the pure part): the files into the branch `testnotizen`, the report as a comment on the pull request „Testnotizen“,
// which a Claude Code session follows – each comment arrives in its chat. The repository's name and the token live in
// the Keychain only (synchronized through iCloud Keychain, so the Mac knows them too); never logged, never in a backup.
// Thalia refuses a public repository. Only on a button press; nothing goes out by itself.
#if os(iOS) || os(macOS)
import Foundation
import Security
import BinisoftKit
import ThaliaCore

/// Kv14: the repository and the token of „An Claude senden“ in the Keychain.
enum TestNoteGitHubKeychain {
    static let service = "at.binisoft.thalia.testnotes.github"

    enum Item: String {
        case repository = "repository"
        case token = "token"
    }

    static func read(_ item: Item) -> String? {
        var query: [String: Any] = baseQuery(item)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
              let text = String(data: data, encoding: .utf8), !text.isEmpty else { return nil }
        return text
    }

    @discardableResult
    static func save(_ value: String, as item: Item) -> Bool {
        delete(item)
        var attributes: [String: Any] = baseQuery(item)
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrSynchronizable as String] = true
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        attributes[kSecAttrLabel as String] = "Thalia – Testnotizen an GitHub"
        let status: OSStatus = SecItemAdd(attributes as CFDictionary, nil)
        if status != errSecSuccess { AppLog.notice("Test notes: the Keychain refused the GitHub setting (\(status))", category: "testnotes") }
        return status == errSecSuccess
    }

    static func delete(_ item: Item) {
        var query: [String: Any] = baseQuery(item)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        SecItemDelete(query as CFDictionary)
    }

    private static func baseQuery(_ item: Item) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: item.rawValue,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }
}

/// Kv14: what went wrong, in words for the person.
struct TestNoteGitHubFailure: LocalizedError, Sendable {
    let message: String

    var errorDescription: String? { message }
}

/// Kv14: the calls to GitHub's API with the token.
struct TestNoteGitHubClient: Sendable {
    let target: TestNoteGitHub.Target
    let token: String

    /// Any JSON object (an answer that isn't needed).
    private struct Ignored: Decodable {}

    private func request(_ method: String, _ path: String, body: Data? = nil) async throws -> (Data, Int) {
        guard let url = URL(string: TestNoteGitHub.apiBase + path) else {
            throw TestNoteGitHubFailure(message: "Die Adresse bei GitHub ließ sich nicht bilden.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 60
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Thalia", forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            throw TestNoteGitHubFailure(message: "Keine Verbindung zu GitHub – später noch einmal versuchen.")
        }
    }

    private func call<T: Decodable>(_ method: String, _ path: String, body: Data? = nil, as type: T.Type) async throws -> T {
        let (data, status) = try await request(method, path, body: body)
        guard (200..<300).contains(status) else {
            AppLog.notice("Test notes: GitHub answered \(status) to \(method)", category: "testnotes")
            throw TestNoteGitHubFailure(message: TestNoteGitHub.problem(status: status, target: target))
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw TestNoteGitHubFailure(message: "GitHub hat unerwartet geantwortet. Später noch einmal versuchen.")
        }
    }

    /// A branch's commit; nil when it doesn't exist (404) or the repository is still empty (409).
    private func branchSHA(_ branch: String) async throws -> String? {
        let (data, status) = try await request("GET", "/repos/\(target.fullName)/git/ref/heads/\(branch)")
        if status == 404 || status == 409 { return nil }
        guard (200..<300).contains(status) else {
            throw TestNoteGitHubFailure(message: TestNoteGitHub.problem(status: status, target: target))
        }
        return try? JSONDecoder().decode(TestNoteGitHub.Ref.self, from: data).object.sha
    }

    /// The repository is reachable with the token and private.
    @discardableResult
    func check() async throws -> TestNoteGitHub.Repository {
        let repository: TestNoteGitHub.Repository = try await call("GET", "/repos/\(target.fullName)", as: TestNoteGitHub.Repository.self)
        guard repository.isPrivate else { throw TestNoteGitHubFailure(message: TestNoteGitHub.publicRepository(target)) }
        return repository
    }

    /// The files into the branch `testnotizen` (made when missing), the pull request „Testnotizen“ (opened when none is
    /// open) and the comment on it.
    func send(files: [TestNoteExportItem], comment: String, message: String) async throws -> TestNoteGitHub.Pull {
        let repository: TestNoteGitHub.Repository = try await check()
        let encoder = JSONEncoder()
        let repo: String = "/repos/\(target.fullName)"
        if try await branchSHA(TestNoteGitHub.branch) == nil {
            var base: String? = try await branchSHA(repository.defaultBranch)
            if base == nil {
                // A new, empty repository: its first file makes the default branch.
                let first = TestNoteGitHub.ContentsRequest(message: "Testnotizen: Start", data: Data(TestNoteGitHub.readme.utf8), branch: nil)
                _ = try await call("PUT", TestNoteGitHub.contentsPath(target, path: "README.md"), body: try encoder.encode(first), as: Ignored.self)
                base = try await branchSHA(repository.defaultBranch)
            }
            guard let base else {
                throw TestNoteGitHubFailure(message: "Der Branch „\(TestNoteGitHub.branch)“ ließ sich nicht anlegen. Gleich noch einmal versuchen.")
            }
            let ref = TestNoteGitHub.RefRequest(branch: TestNoteGitHub.branch, sha: base)
            _ = try await call("POST", repo + "/git/refs", body: try encoder.encode(ref), as: Ignored.self)
        }
        for file in files {
            let body = TestNoteGitHub.ContentsRequest(message: message, data: file.data, branch: TestNoteGitHub.branch)
            _ = try await call("PUT", TestNoteGitHub.contentsPath(target, path: file.path), body: try encoder.encode(body), as: Ignored.self)
        }
        let open: [TestNoteGitHub.Pull] = try await call("GET", TestNoteGitHub.openPullsPath(target), as: [TestNoteGitHub.Pull].self)
        let pull: TestNoteGitHub.Pull
        if let existing = open.first {
            pull = existing
        } else {
            let opening = TestNoteGitHub.PullRequest(base: repository.defaultBranch)
            pull = try await call("POST", repo + "/pulls", body: try encoder.encode(opening), as: TestNoteGitHub.Pull.self)
        }
        let body = TestNoteGitHub.CommentRequest(body: comment)
        _ = try await call("POST", repo + "/issues/\(pull.number)/comments", body: try encoder.encode(body), as: TestNoteGitHub.Comment.self)
        return pull
    }
}

/// Kv14: „An Claude senden“ from the list.
@MainActor
enum TestNoteGitHubSender {
    /// The repository set up, if any.
    static var target: TestNoteGitHub.Target? {
        TestNoteGitHubKeychain.read(.repository).flatMap { TestNoteGitHub.Target($0) }
    }

    /// Repository and token are both there.
    static var isSetUp: Bool {
        target != nil && TestNoteGitHubKeychain.read(.token) != nil
    }

    /// Checks `target` with `token` (reachable, private), then keeps both.
    static func setUp(target: TestNoteGitHub.Target, token: String) async throws {
        try await TestNoteGitHubClient(target: target, token: token).check()
        guard TestNoteGitHubKeychain.save(token, as: .token), TestNoteGitHubKeychain.save(target.fullName, as: .repository) else {
            throw TestNoteGitHubFailure(message: "Der Schlüsselbund hat den Token nicht angenommen. Das Gerät neu starten und noch einmal versuchen.")
        }
        AppLog.info("Test notes: GitHub set up", category: "testnotes")
    }

    /// Turns „An Claude senden“ off: repository and token go.
    static func turnOff() {
        TestNoteGitHubKeychain.delete(.token)
        TestNoteGitHubKeychain.delete(.repository)
        AppLog.info("Test notes: GitHub turned off", category: "testnotes")
    }

    /// Sends every note; the pull request the comment went to.
    static func send(_ store: TestNoteStore, now: Date = Date()) async throws -> TestNoteGitHub.Pull {
        guard let target, let token = TestNoteGitHubKeychain.read(.token) else {
            throw TestNoteGitHubFailure(message: "„An Claude senden“ ist noch nicht eingerichtet.")
        }
        let report: String = TestNoteExporter.report(store, now: now)
        let folder: String = TestNoteGitHub.folder(now: now)
        var files: [TestNoteExportItem] = []
        var images: [String] = []
        for upload in TestNoteGitHub.uploads(notes: store.notes, folder: folder) {
            if let source = upload.source {
                guard let data = store.imageData(source) else { continue }
                files.append(TestNoteExportItem(path: upload.path, data: data))
                images.append(upload.path)
            } else {
                files.append(TestNoteExportItem(path: upload.path, data: Data(report.utf8)))
            }
        }
        let comment: String = TestNoteGitHub.comment(report: report, target: target, folder: folder, imagePaths: images)
        let client = TestNoteGitHubClient(target: target, token: token)
        let pull: TestNoteGitHub.Pull = try await client.send(files: files, comment: comment, message: TestNoteGitHub.commitMessage(now: now))
        AppLog.info("Test notes: sent \(store.notes.count) to GitHub", category: "testnotes")
        return pull
    }
}
#endif
