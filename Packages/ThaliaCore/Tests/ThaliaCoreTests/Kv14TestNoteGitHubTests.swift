import Foundation
import Testing
@testable import ThaliaCore

/// Kv14: „An Claude senden“ – the test notes go to the private test-notes repository every Binisoft app shares
/// („binisoft-test-notes v1“): the target, the credential, the paths, the bodies of the requests, the comment and the
/// messages. Made-up names only; times in UTC.
@Suite("Kv14 test notes to GitHub")
struct Kv14TestNoteGitHubTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    /// 29.12.2026 14:05:12 UTC.
    private var now: Date {
        utc.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 14, minute: 5, second: 12)) ?? Date()
    }

    @Test func theRepositoryIsReadFromWhatIsPasted() throws {
        for text in ["alex-kim/testnotizen", " alex-kim/testnotizen\n", "https://github.com/alex-kim/testnotizen",
                     "github.com/alex-kim/testnotizen/", "https://www.github.com/alex-kim/testnotizen.git"] {
            let target = try #require(TestNoteGitHub.Target(text), "\(text)")
            #expect(target.owner == "alex-kim" && target.name == "testnotizen" && target.fullName == "alex-kim/testnotizen")
        }
        for text in ["", "alex-kim", "alex-kim/", "/testnotizen", "alex kim/testnotizen", "alex-kim/test/notizen", "-alex/x",
                     "alex/..", "https://example.com/alex/x/y", "alex/x?y"] {
            #expect(TestNoteGitHub.Target(text) == nil, "\(text)")
        }
        #expect(TestNoteGitHub.Target("Sam.K/my_repo-2.notes")?.fullName == nil)
        #expect(TestNoteGitHub.Target("SamK/my_repo-2.notes")?.fullName == "SamK/my_repo-2.notes")
    }

    @Test func onlyPlausibleTokensAreTaken() {
        #expect(TestNoteGitHub.isToken("github_pat_" + String(repeating: "A1b2", count: 20)))
        #expect(TestNoteGitHub.isToken("ghp_" + String(repeating: "x", count: 36)))
        #expect(!TestNoteGitHub.isToken(""))
        #expect(!TestNoteGitHub.isToken("kurz_123"))
        #expect(!TestNoteGitHub.isToken("ghp_ " + String(repeating: "x", count: 36)))
        #expect(!TestNoteGitHub.isToken("ghp-" + String(repeating: "x", count: 36)))
        #expect(!TestNoteGitHub.isToken(String(repeating: "a", count: 256)))
    }

    @Test func everySendingHasItsOwnFolder() {
        let folder: String = TestNoteGitHub.folder(now: now, calendar: utc)
        #expect(folder == "thalia/2026-12-29-140512")
        let notes: [TestNote] = [
            TestNote(createdAt: now, text: "Zweite", images: ["b.jpg", "c.jpg"]),
            TestNote(createdAt: now.addingTimeInterval(-600), text: "Erste", images: ["a.jpg"]),
        ]
        let uploads: [TestNoteGitHub.Upload] = TestNoteGitHub.uploads(notes: notes, folder: folder)
        #expect(uploads == [
            TestNoteGitHub.Upload(source: nil, path: "thalia/2026-12-29-140512/notes.md"),
            TestNoteGitHub.Upload(source: "a.jpg", path: "thalia/2026-12-29-140512/bild-1-1.jpg"),
            TestNoteGitHub.Upload(source: "b.jpg", path: "thalia/2026-12-29-140512/bild-2-1.jpg"),
            TestNoteGitHub.Upload(source: "c.jpg", path: "thalia/2026-12-29-140512/bild-2-2.jpg"),
        ])
        #expect(TestNoteGitHub.commitMessage(now: now, count: 2, calendar: utc) == "Thalia: Testnotizen 29.12.2026 14:05 (2)")
    }

    @Test func thePathsAndLinksPointAtTheBranch() throws {
        let target = try #require(TestNoteGitHub.Target("alex-kim/testnotizen"))
        #expect(TestNoteGitHub.contentsPath(target, path: "README.md") == "/repos/alex-kim/testnotizen/contents/README.md")
        #expect(TestNoteGitHub.fileLink(target, path: "thalia/x/bild-1-1.jpg")
            == "https://github.com/alex-kim/testnotizen/blob/inbox-thalia/thalia/x/bild-1-1.jpg?raw=true")
        #expect(TestNoteGitHub.openPullsPath(target) == "/repos/alex-kim/testnotizen/pulls?state=open&head=alex-kim:inbox-thalia")
        // The names every app agreed on.
        #expect(TestNoteGitHub.branch == "inbox-thalia" && TestNoteGitHub.pullTitle == "Thalia: Testnotizen")
        #expect(TestNoteGitHub.marker == "<!-- binisoft-test-notes v1 app=thalia -->")
        #expect(TestNoteGitHub.keychainService == "at.binisoft.test-notes" && TestNoteGitHub.keychainAccount == "github")
    }

    @Test func theCommentCarriesTheReportAndThePictures() throws {
        let target = try #require(TestNoteGitHub.Target("alex-kim/testnotizen"))
        let report = "# Testnotizen Thalia 1.22.0 (74) · 1 Eintrag · 29.12.2026\n\n1. 29.12. 14:00 · Heute – Der Knopf für @sam ist zu klein.\n"
        let comment: String = TestNoteGitHub.comment(report: report, target: target, folder: "thalia/x",
                                                     imagePaths: ["thalia/x/bild-1-1.jpg"])
        let lines: [String] = comment.components(separatedBy: "\n")
        #expect(lines.first == "<!-- binisoft-test-notes v1 app=thalia -->")
        #expect(lines.dropFirst().first == "# Testnotizen Thalia 1.22.0 (74) · 1 Eintrag · 29.12.2026")
        // "@" mentions nobody.
        #expect(comment.contains("Der Knopf für @\u{200D}sam ist zu klein.") && !comment.contains("@sam"))
        #expect(comment.contains("Ordner: `thalia/x/` im Branch `inbox-thalia`."))
        #expect(comment.contains("![bild-1-1.jpg](https://github.com/alex-kim/testnotizen/blob/inbox-thalia/thalia/x/bild-1-1.jpg?raw=true)"))
        // A long report is cut below GitHub's limit and says where the rest is.
        let long: String = TestNoteGitHub.comment(report: String(repeating: "a", count: 70_000), target: target, folder: "thalia/x",
                                                  imagePaths: [])
        #expect(long.count < 65_536 && long.contains("gekürzt") && long.contains("`thalia/x/notes.md`"))
    }

    @Test func theRequestsAreWhatGitHubExpects() throws {
        let contents = TestNoteGitHub.ContentsRequest(message: "Testnotizen", data: Data("Hallo".utf8), branch: "testnotizen")
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(contents)) as? [String: String])
        #expect(json == ["message": "Testnotizen", "content": "SGFsbG8=", "branch": "testnotizen"])
        // Without a branch (the first file of an empty repository) the key is left out.
        let first = TestNoteGitHub.ContentsRequest(message: "Start", data: Data("x".utf8), branch: nil)
        let firstJSON = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(first)) as? [String: String])
        #expect(firstJSON["branch"] == nil && firstJSON.count == 2)
        #expect(TestNoteGitHub.RefRequest(branch: TestNoteGitHub.branch, sha: "abc").ref == "refs/heads/inbox-thalia")
        let pull = TestNoteGitHub.PullRequest(base: "main")
        #expect(pull.title == "Thalia: Testnotizen" && pull.head == "inbox-thalia" && pull.base == "main" && pull.draft
            && pull.body.contains("Nicht mergen"))
        #expect(!TestNoteGitHub.PullRequest(base: "main", draft: false).draft)
        // One sending is one commit: blobs, a tree on top of the branch's, the commit, the branch moved (never forced).
        let blob = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(TestNoteGitHub.BlobRequest(data: Data("Hallo".utf8)))) as? [String: String])
        #expect(blob == ["content": "SGFsbG8=", "encoding": "base64"])
        let tree = TestNoteGitHub.TreeRequest(baseTree: "t0", tree: [TestNoteGitHub.TreeRequest.Entry(path: "thalia/x/notes.md", sha: "b1")])
        let treeJSON = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(tree)) as? [String: Any])
        #expect(treeJSON["base_tree"] as? String == "t0")
        let entry = try #require((treeJSON["tree"] as? [[String: String]])?.first)
        #expect(entry == ["path": "thalia/x/notes.md", "mode": "100644", "type": "blob", "sha": "b1"])
        let commit = TestNoteGitHub.CommitRequest(message: "m", tree: "t1", parent: "c0")
        #expect(commit.parents == ["c0"] && commit.tree == "t1")
        #expect(!TestNoteGitHub.RefUpdate(sha: "c1").force)
        let gitCommit = try JSONDecoder().decode(TestNoteGitHub.GitCommit.self, from: Data(#"{"sha":"c0","tree":{"sha":"t0"}}"#.utf8))
        #expect(gitCommit.tree.sha == "t0")
        let repo = try JSONDecoder().decode(TestNoteGitHub.Repository.self,
                                            from: Data(#"{"private":true,"default_branch":"main","name":"x"}"#.utf8))
        #expect(repo == TestNoteGitHub.Repository(isPrivate: true, defaultBranch: "main"))
        let pulls = try JSONDecoder().decode([TestNoteGitHub.Pull].self,
                                             from: Data(#"[{"number":3,"html_url":"https://github.com/a/b/pull/3","title":"T"}]"#.utf8))
        #expect(pulls.first?.number == 3 && pulls.first?.htmlURL == "https://github.com/a/b/pull/3")
        let ref = try JSONDecoder().decode(TestNoteGitHub.Ref.self, from: Data(#"{"ref":"refs/heads/main","object":{"sha":"abc","type":"commit"}}"#.utf8))
        #expect(ref.object.sha == "abc")
    }

    @Test func theSharedCredentialIsJSONWithRepositoryAndToken() throws {
        let token = "github_pat_" + String(repeating: "A1b2", count: 20)
        let credential = TestNoteGitHub.Credential(repository: "alex-kim/test-notes", token: token)
        let data = try #require(credential.encoded)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: String])
        #expect(json == ["repository": "alex-kim/test-notes", "token": token])
        #expect(TestNoteGitHub.Credential.decode(data) == credential && credential.target?.name == "test-notes")
        // Written by another app in the same shape: read; anything else: nothing.
        #expect(TestNoteGitHub.Credential.decode(Data(#"{"repository":"alex-kim/test-notes","token":"\#(token)","note":"x"}"#.utf8)) != nil)
        #expect(TestNoteGitHub.Credential.decode(Data(#"{"repository":"nur-ein-name","token":"\#(token)"}"#.utf8)) == nil)
        #expect(TestNoteGitHub.Credential.decode(Data(#"{"repository":"alex-kim/test-notes","token":"kurz"}"#.utf8)) == nil)
        #expect(TestNoteGitHub.Credential.decode(Data("kein json".utf8)) == nil)
    }

    @Test func thePersonReadsWhatWentWrong() throws {
        let target = try #require(TestNoteGitHub.Target("alex-kim/testnotizen"))
        #expect(TestNoteGitHub.publicRepository(target).contains("öffentlich"))
        #expect(TestNoteGitHub.problem(status: 401, target: target).contains("Token"))
        #expect(TestNoteGitHub.problem(status: 403, target: target).contains("Read and write"))
        #expect(TestNoteGitHub.problem(status: 404, target: target).contains("alex-kim/testnotizen"))
        #expect(TestNoteGitHub.problem(status: 500, target: target).contains("500"))
    }
}
