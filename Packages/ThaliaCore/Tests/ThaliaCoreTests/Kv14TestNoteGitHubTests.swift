import Foundation
import Testing
@testable import ThaliaCore

/// Kv14: „An Claude senden“ – the test notes go to a private GitHub repository: the target, the token check, the paths,
/// the bodies of the requests, the comment and the messages. Made-up names only; times in UTC.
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
        #expect(folder == "notizen/2026-12-29-140512")
        let notes: [TestNote] = [
            TestNote(createdAt: now, text: "Zweite", images: ["b.jpg", "c.jpg"]),
            TestNote(createdAt: now.addingTimeInterval(-600), text: "Erste", images: ["a.jpg"]),
        ]
        let uploads: [TestNoteGitHub.Upload] = TestNoteGitHub.uploads(notes: notes, folder: folder)
        #expect(uploads == [
            TestNoteGitHub.Upload(source: nil, path: "notizen/2026-12-29-140512/notizen.md"),
            TestNoteGitHub.Upload(source: "a.jpg", path: "notizen/2026-12-29-140512/bilder/bild-1-1.jpg"),
            TestNoteGitHub.Upload(source: "b.jpg", path: "notizen/2026-12-29-140512/bilder/bild-2-1.jpg"),
            TestNoteGitHub.Upload(source: "c.jpg", path: "notizen/2026-12-29-140512/bilder/bild-2-2.jpg"),
        ])
        #expect(TestNoteGitHub.commitMessage(now: now, calendar: utc) == "Testnotizen 29.12.2026 14:05")
    }

    @Test func thePathsAndLinksPointAtTheBranch() throws {
        let target = try #require(TestNoteGitHub.Target("alex-kim/testnotizen"))
        #expect(TestNoteGitHub.contentsPath(target, path: "notizen/2026-12-29-140512/bilder/bild-1-1.jpg")
            == "/repos/alex-kim/testnotizen/contents/notizen/2026-12-29-140512/bilder/bild-1-1.jpg")
        #expect(TestNoteGitHub.fileLink(target, path: "notizen/x/bilder/bild-1-1.jpg")
            == "https://github.com/alex-kim/testnotizen/blob/testnotizen/notizen/x/bilder/bild-1-1.jpg?raw=true")
        #expect(TestNoteGitHub.openPullsPath(target) == "/repos/alex-kim/testnotizen/pulls?state=open&head=alex-kim:testnotizen")
    }

    @Test func theCommentCarriesTheReportAndThePictures() throws {
        let target = try #require(TestNoteGitHub.Target("alex-kim/testnotizen"))
        let report = "# Testnotizen Thalia 1.22.0 (74) · 1 Eintrag · 29.12.2026\n\n1. 29.12. 14:00 · Heute – Der Knopf ist zu klein.\n"
        let comment: String = TestNoteGitHub.comment(report: report, target: target, folder: "notizen/x",
                                                     imagePaths: ["notizen/x/bilder/bild-1-1.jpg"])
        #expect(comment.hasPrefix("# Testnotizen Thalia 1.22.0 (74)"))
        #expect(comment.contains("1. 29.12. 14:00 · Heute – Der Knopf ist zu klein."))
        #expect(comment.contains("Dateien: `notizen/x/` im Branch `testnotizen`."))
        #expect(comment.contains("![bild-1-1.jpg](https://github.com/alex-kim/testnotizen/blob/testnotizen/notizen/x/bilder/bild-1-1.jpg?raw=true)"))
        // A long report is cut below GitHub's limit and says where the rest is.
        let long: String = TestNoteGitHub.comment(report: String(repeating: "a", count: 70_000), target: target, folder: "notizen/x",
                                                  imagePaths: [])
        #expect(long.count < 65_536 && long.contains("gekürzt") && long.contains("`notizen/x/notizen.md`"))
    }

    @Test func theRequestsAreWhatGitHubExpects() throws {
        let contents = TestNoteGitHub.ContentsRequest(message: "Testnotizen", data: Data("Hallo".utf8), branch: "testnotizen")
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(contents)) as? [String: String])
        #expect(json == ["message": "Testnotizen", "content": "SGFsbG8=", "branch": "testnotizen"])
        // Without a branch (the first file of an empty repository) the key is left out.
        let first = TestNoteGitHub.ContentsRequest(message: "Start", data: Data("x".utf8), branch: nil)
        let firstJSON = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(first)) as? [String: String])
        #expect(firstJSON["branch"] == nil && firstJSON.count == 2)
        #expect(TestNoteGitHub.RefRequest(branch: TestNoteGitHub.branch, sha: "abc").ref == "refs/heads/testnotizen")
        let pull = TestNoteGitHub.PullRequest(base: "main")
        #expect(pull.title == "Testnotizen" && pull.head == "testnotizen" && pull.base == "main" && pull.body.contains("Nicht mergen"))
        let repo = try JSONDecoder().decode(TestNoteGitHub.Repository.self,
                                            from: Data(#"{"private":true,"default_branch":"main","name":"x"}"#.utf8))
        #expect(repo == TestNoteGitHub.Repository(isPrivate: true, defaultBranch: "main"))
        let pulls = try JSONDecoder().decode([TestNoteGitHub.Pull].self,
                                             from: Data(#"[{"number":3,"html_url":"https://github.com/a/b/pull/3","title":"T"}]"#.utf8))
        #expect(pulls.first?.number == 3 && pulls.first?.htmlURL == "https://github.com/a/b/pull/3")
        let ref = try JSONDecoder().decode(TestNoteGitHub.Ref.self, from: Data(#"{"ref":"refs/heads/main","object":{"sha":"abc","type":"commit"}}"#.utf8))
        #expect(ref.object.sha == "abc")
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
