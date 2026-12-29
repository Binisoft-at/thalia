// Kv14: „An Claude senden“ – the test notes go to the owner's private test-notes repository every Binisoft app shares
// (`TestNoteGitHub` in ThaliaCore has the pure part and the agreed names): one commit into the branch `inbox-thalia`,
// the report as a comment on the pull request „Thalia: Testnotizen“, which the developer's chat session follows – each
// comment arrives in its chat. Repository and token are one shared keychain item for all Binisoft apps (synchronized
// through iCloud Keychain); never logged, never in a backup. Thalia refuses a public repository. Only on a button
// press; nothing goes out by itself. Logs hold counts and status codes only.
#if os(iOS) || os(macOS)
import Foundation
import Security
import BinisoftKit
import ThaliaCore

/// Kv14: repository and token of „An Claude senden“ – the keychain item every Binisoft app shares (service
/// `at.binisoft.test-notes`, account `github`, JSON {"repository", "token"}), in the shared group when the app has it
/// (Info.plist `BinisoftSharedKeychainGroup`, as the AI key), else in Thalia's own.
enum TestNoteGitHubKeychain {
    static func read() -> TestNoteGitHub.Credential? {
        if let group = AIKeychain.sharedGroup, let credential = copy(group: group) { return credential }
        return copy(group: nil)
    }

    /// In the shared group when possible; false when the Keychain refused.
    @discardableResult
    static func save(_ credential: TestNoteGitHub.Credential) -> Bool {
        guard let data = credential.encoded else { return false }
        delete()
        if let group = AIKeychain.sharedGroup, add(data, group: group) == errSecSuccess { return true }
        let status: OSStatus = add(data, group: nil)
        if status != errSecSuccess { AppLog.notice("Test notes: the Keychain refused the GitHub item (\(status))", category: "testnotes") }
        return status == errSecSuccess
    }

    /// Off for every Binisoft app on this account.
    static func delete() {
        for group in [AIKeychain.sharedGroup, nil] {
            var query: [String: Any] = baseQuery(group: group)
            query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
            SecItemDelete(query as CFDictionary)
        }
    }

    private static func copy(group: String?) -> TestNoteGitHub.Credential? {
        var query: [String: Any] = baseQuery(group: group)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return TestNoteGitHub.Credential.decode(data)
    }

    private static func add(_ data: Data, group: String?) -> OSStatus {
        var attributes: [String: Any] = baseQuery(group: group)
        attributes[kSecValueData as String] = data
        attributes[kSecAttrSynchronizable as String] = true
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        attributes[kSecAttrLabel as String] = "Binisoft – Testnotizen an GitHub"
        return SecItemAdd(attributes as CFDictionary, nil)
    }

    private static func baseQuery(group: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: TestNoteGitHub.keychainService,
            kSecAttrAccount as String: TestNoteGitHub.keychainAccount,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let group { query[kSecAttrAccessGroup as String] = group }
        return query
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

    /// One commit with `files` on the branch `inbox-thalia` (made when missing), the pull request „Thalia: Testnotizen“
    /// (opened as a draft when none is open) and the comment on it.
    func send(files: [TestNoteExportItem], comment: String, message: String) async throws -> TestNoteGitHub.Pull {
        let repository: TestNoteGitHub.Repository = try await check()
        let encoder = JSONEncoder()
        let repo: String = "/repos/\(target.fullName)"
        var head: String? = try await branchSHA(TestNoteGitHub.branch)
        if head == nil {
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
            head = base
        }
        guard let parent = head else { throw TestNoteGitHubFailure(message: "GitHub hat unerwartet geantwortet.") }
        // One commit: the files as blobs, a tree on top of the branch's, the commit, the branch moved (never forced).
        let parentCommit: TestNoteGitHub.GitCommit = try await call("GET", repo + "/git/commits/\(parent)", as: TestNoteGitHub.GitCommit.self)
        var entries: [TestNoteGitHub.TreeRequest.Entry] = []
        for file in files {
            let blob: TestNoteGitHub.Created = try await call("POST", repo + "/git/blobs",
                                                              body: try encoder.encode(TestNoteGitHub.BlobRequest(data: file.data)),
                                                              as: TestNoteGitHub.Created.self)
            entries.append(TestNoteGitHub.TreeRequest.Entry(path: file.path, sha: blob.sha))
        }
        let tree: TestNoteGitHub.Created = try await call("POST", repo + "/git/trees",
                                                          body: try encoder.encode(TestNoteGitHub.TreeRequest(baseTree: parentCommit.tree.sha, tree: entries)),
                                                          as: TestNoteGitHub.Created.self)
        let commit: TestNoteGitHub.Created = try await call("POST", repo + "/git/commits",
                                                            body: try encoder.encode(TestNoteGitHub.CommitRequest(message: message, tree: tree.sha, parent: parent)),
                                                            as: TestNoteGitHub.Created.self)
        _ = try await call("PATCH", repo + "/git/refs/heads/\(TestNoteGitHub.branch)",
                           body: try encoder.encode(TestNoteGitHub.RefUpdate(sha: commit.sha)), as: Ignored.self)
        let open: [TestNoteGitHub.Pull] = try await call("GET", TestNoteGitHub.openPullsPath(target), as: [TestNoteGitHub.Pull].self)
        let pull: TestNoteGitHub.Pull
        if let existing = open.first {
            pull = existing
        } else {
            pull = try await openPull(base: repository.defaultBranch)
        }
        let body = TestNoteGitHub.CommentRequest(body: comment)
        _ = try await call("POST", repo + "/issues/\(pull.number)/comments", body: try encoder.encode(body), as: TestNoteGitHub.Comment.self)
        return pull
    }

    /// A draft pull request; where the plan has no drafts for private repositories (422), an ordinary one.
    private func openPull(base: String) async throws -> TestNoteGitHub.Pull {
        let encoder = JSONEncoder()
        let path: String = "/repos/\(target.fullName)/pulls"
        let (data, status) = try await request("POST", path, body: try encoder.encode(TestNoteGitHub.PullRequest(base: base)))
        if (200..<300).contains(status), let pull = try? JSONDecoder().decode(TestNoteGitHub.Pull.self, from: data) { return pull }
        guard status == 422 else {
            AppLog.notice("Test notes: GitHub answered \(status) to POST", category: "testnotes")
            throw TestNoteGitHubFailure(message: TestNoteGitHub.problem(status: status, target: target))
        }
        return try await call("POST", path, body: try encoder.encode(TestNoteGitHub.PullRequest(base: base, draft: false)), as: TestNoteGitHub.Pull.self)
    }
}

/// Kv14: „An Claude senden“ from the list.
@MainActor
enum TestNoteGitHubSender {
    /// The repository set up (in any Binisoft app), if any.
    static var target: TestNoteGitHub.Target? { TestNoteGitHubKeychain.read()?.target }

    /// Repository and token are there.
    static var isSetUp: Bool { TestNoteGitHubKeychain.read() != nil }

    /// The saved token, for „leer lassen zum Behalten“.
    static var savedToken: String? { TestNoteGitHubKeychain.read()?.token }

    /// Checks `target` with `token` (reachable, private), then keeps both – for every Binisoft app.
    static func setUp(target: TestNoteGitHub.Target, token: String) async throws {
        try await TestNoteGitHubClient(target: target, token: token).check()
        guard TestNoteGitHubKeychain.save(TestNoteGitHub.Credential(repository: target.fullName, token: token)) else {
            throw TestNoteGitHubFailure(message: "Der Schlüsselbund hat den Token nicht angenommen. Das Gerät neu starten und noch einmal versuchen.")
        }
        AppLog.info("Test notes: GitHub set up", category: "testnotes")
    }

    /// Turns „An Claude senden“ off – in every Binisoft app.
    static func turnOff() {
        TestNoteGitHubKeychain.delete()
        AppLog.info("Test notes: GitHub turned off", category: "testnotes")
    }

    /// Sends every note with the pictures and the log; the pull request the comment went to.
    static func send(_ store: TestNoteStore, now: Date = Date()) async throws -> TestNoteGitHub.Pull {
        guard let credential = TestNoteGitHubKeychain.read(), let target = credential.target else {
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
        let log: String = AppLog.shared.export(header: [("App", "Thalia " + TestNoteReport.versionText(AppVersion.main.marketing, AppVersion.main.build)),
                                                         ("Gerät", TestNoteDevice.platform)], minimum: .info)
        files.append(TestNoteExportItem(path: folder + "/" + TestNoteGitHub.logFileName, data: Data(log.utf8)))
        let comment: String = TestNoteGitHub.comment(report: report, target: target, folder: folder, imagePaths: images)
        let client = TestNoteGitHubClient(target: target, token: credential.token)
        let message: String = TestNoteGitHub.commitMessage(now: now, count: store.notes.count)
        let pull: TestNoteGitHub.Pull = try await client.send(files: files, comment: comment, message: message)
        AppLog.info("Test notes: sent \(store.notes.count) notes, \(images.count) pictures", category: "testnotes")
        return pull
    }
}
#endif
