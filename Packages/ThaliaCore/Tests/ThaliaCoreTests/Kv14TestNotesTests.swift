import Foundation
import Testing
@testable import ThaliaCore

/// Kv14: „Testnotizen“ – the note and its file, the report for the chat, the export's names, the screen's name, the
/// device line, the demo's notes and the tour card. Made-up texts only; times in UTC.
@Suite("Kv14 test notes")
struct Kv14TestNotesTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    /// 29.12.2026 15:00 UTC.
    private var now: Date {
        utc.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 15, minute: 0)) ?? Date()
    }

    private func note(_ minutesAgo: Int, _ text: String, screen: String = "", images: [String] = [], version: String = "1.22.0",
                      build: String = "74", platform: String = "iPhone · iOS 26.2", id: Int) -> TestNote {
        let uuid: UUID = UUID(uuidString: "00000000-0000-4000-8000-0000000000\(10 + id)") ?? UUID()
        return TestNote(id: uuid, createdAt: now.addingTimeInterval(TimeInterval(-minutesAgo * 60)), text: text, screen: screen,
                        images: images, appVersion: version, build: build, platform: platform)
    }

    /// Three notes in the order the store keeps them (newest first).
    private var sample: [TestNote] {
        [
            note(10, "", screen: "Ziele", images: ["c.jpg"], id: 3),
            note(30, "Zwei Zeilen:\r\nerste und\n\nzweite.", screen: "Woche · Woche abschließen", id: 2),
            note(55, "  Der Knopf „Weiter“ ist am Rand abgeschnitten. ", screen: "Heute", images: ["a.jpg", "b.jpg"],
                 version: "1.21.0", build: "73", id: 1),
        ]
    }

    @Test func reportReadsLikeTyped() {
        let text: String = TestNoteReport.text(notes: sample, appVersion: "1.22.0", build: "74", platform: "iPhone · iOS 26.2",
                                               now: now, calendar: utc)
        let expected: String = """
        # Testnotizen Thalia 1.22.0 (74) · 3 Einträge · 29.12.2026

        Gerät: iPhone · iOS 26.2
        Bilder: als Anhang („Teilen…“) oder im Ordner bilder/ der ZIP-Datei, Namen wie unten.

        1. 29.12. 14:05 · Heute – Der Knopf „Weiter“ ist am Rand abgeschnitten.
           Version: 1.21.0 (73)
           Bilder: bild-1-1.jpg, bild-1-2.jpg
        2. 29.12. 14:30 · Woche · Woche abschließen – Zwei Zeilen:
           erste und

           zweite.
        3. 29.12. 14:50 · Ziele – (ohne Text)
           Bilder: bild-3-1.jpg

        """
        #expect(text == expected)
    }

    @Test func reportWithoutPicturesOrNotes() {
        let plain: [TestNote] = [note(5, "Nur Text.", platform: "", id: 4)]
        let text: String = TestNoteReport.text(notes: plain, appVersion: "1.22.0", build: "74", platform: "", now: now, calendar: utc)
        #expect(text == "# Testnotizen Thalia 1.22.0 (74) · 1 Eintrag · 29.12.2026\n\n1. 29.12. 14:55 – Nur Text.\n")
        let empty: String = TestNoteReport.text(notes: [], appVersion: "", build: "", platform: "Mac · macOS 26.2", now: now, calendar: utc)
        #expect(empty == "# Testnotizen Thalia · 0 Einträge · 29.12.2026\n\nGerät: Mac · macOS 26.2\n\nNoch keine Testnotizen.\n")
        // Another device than the report's shows on the entry.
        let other: TestNote = note(5, "Am Tablet.", platform: "iPad · iPadOS 26.2", id: 5)
        let lines: [String] = TestNoteReport.text(notes: [other], appVersion: "1.22.0", build: "74", platform: "iPhone · iOS 26.2",
                                                  now: now, calendar: utc).components(separatedBy: "\n")
        #expect(lines.contains("   Version: iPad · iPadOS 26.2"))
    }

    @Test func orderAndPictureNames() {
        let ordered: [TestNote] = TestNoteReport.ordered(sample)
        #expect(ordered.map(\.screen) == ["Heute", "Woche · Woche abschließen", "Ziele"])
        // Equal times keep a fixed order (by id).
        let twins: [TestNote] = [note(1, "b", id: 7), note(1, "a", id: 6)]
        #expect(TestNoteReport.ordered(twins).map(\.text) == ["a", "b"])
        #expect(TestNoteExport.imageName(entry: 2, index: 1) == "bild-2-1.jpg")
        #expect(TestNoteExport.files(notes: sample) == [
            TestNoteExport.File(source: "a.jpg", path: "bilder/bild-1-1.jpg"),
            TestNoteExport.File(source: "b.jpg", path: "bilder/bild-1-2.jpg"),
            TestNoteExport.File(source: "c.jpg", path: "bilder/bild-3-1.jpg"),
        ])
        #expect(TestNoteExport.folderName(now: now, calendar: utc) == "Testnotizen-2026-12-29")
        #expect(TestNoteExport.zipName(now: now, calendar: utc) == "Testnotizen-2026-12-29.zip")
        #expect(TestNoteExport.layout(notes: sample, now: now, calendar: utc) == [
            "Testnotizen-2026-12-29/notizen.md",
            "Testnotizen-2026-12-29/bilder/bild-1-1.jpg",
            "Testnotizen-2026-12-29/bilder/bild-1-2.jpg",
            "Testnotizen-2026-12-29/bilder/bild-3-1.jpg",
        ])
        // The report names exactly the pictures the folder holds.
        let report: String = TestNoteReport.text(notes: sample, appVersion: "1.22.0", build: "74", platform: "", now: now, calendar: utc)
        for file in TestNoteExport.files(notes: sample) {
            #expect(report.contains(file.path.replacingOccurrences(of: "bilder/", with: "")), "\(file.path)")
        }
    }

    @Test func summaryAndRows() {
        #expect(TestNoteReport.summary(notes: []) == "Noch keine Testnotizen")
        #expect(TestNoteReport.summary(notes: sample) == "3 Einträge · 3 Bilder")
        #expect(TestNoteReport.summary(notes: [note(1, "x", id: 8)]) == "1 Eintrag")
        #expect(TestNoteReport.summary(notes: [note(1, "x", images: ["p.jpg"], id: 9)]) == "1 Eintrag · 1 Bild")
        #expect(TestNoteReport.rowMeta(sample[2], calendar: utc) == "29.12. 14:05 · Heute · 2 Bilder")
        #expect(TestNoteReport.rowMeta(note(0, "x", id: 10), calendar: utc) == "29.12. 15:00")
        #expect(TestNoteReport.versionText("1.22.0", "") == "1.22.0" && TestNoteReport.versionText("", "74").isEmpty)
        #expect(sample[0].isEmpty == false && TestNote(text: "  \n ").isEmpty)
        #expect(sample[1].trimmedText == "Zwei Zeilen:\nerste und\n\nzweite.")
    }

    @Test func fileRoundTripAndOlderFiles() throws {
        let file = TestNoteFile(notes: sample)
        let data: Data = try #require(file.encoded())
        #expect(TestNoteFile.decode(data) == file)
        // A note with only an id and a text (another version), and one that can't be read, which is skipped.
        let older: String = """
        {"version": 1, "notes": [
          {"id": "00000000-0000-4000-8000-000000000021", "text": "Alt"},
          {"text": "ohne id"}
        ]}
        """
        let read: TestNoteFile = try #require(TestNoteFile.decode(Data(older.utf8)))
        #expect(read.notes.count == 1 && read.notes.first?.text == "Alt" && read.notes.first?.images == [])
        #expect(TestNoteFile.decode(Data("kein JSON".utf8)) == nil)
    }

    @Test func screenNames() {
        let cases: [(String, String?)] = [
            ("close-2026-12-29", "Tag abschließen"),
            ("close-week-2026-W52", "Woche abschließen"),
            ("plan-ai-2027-W01", "Woche mit Thalia planen"),
            ("plan-2027-W01", "Woche planen"),
            ("plan-basis", "Planbasis"),
            ("settings", "Einstellungen"),
            ("settings-backups", "Einstellungen"),
            ("import-true", "Wochenplan importieren"),
            ("import-past-any", "Vergangene Woche nachtragen"),
            ("reading-list", "Leseliste"),
            ("reading-2026-12-29-any", "Lesen"),
            ("quick-note-topic-Lesen-2026-12-29", "Notiz"),
            ("edit-item-ABC", "Punkt bearbeiten"),
            ("weekly-goals-2026-W52", "Wochenziele"),
            ("week-2026-W52", "Woche: Art und Notiz"),
            ("ai-chat", "Thalia fragen"),
            ("test-note", "Testnotiz"),
            ("test-notes", "Testnotizen"),
            ("something-new", nil),
        ]
        for (id, title) in cases {
            #expect(TestNoteContext.sheetTitle(forID: id) == title, "\(id)")
        }
        #expect(TestNoteContext.screen(["Heute", nil, " ", "Tag abschließen", "Heute"]) == "Heute · Tag abschließen")
        #expect(TestNoteContext.screen([nil]).isEmpty)
    }

    @Test func deviceLine() {
        #expect(TestNotePlatform.version(major: 26, minor: 2, patch: 0) == "26.2")
        #expect(TestNotePlatform.version(major: 26, minor: 2, patch: 1) == "26.2.1")
        #expect(TestNotePlatform.text(device: "iPhone", system: "iOS", version: "26.2") == "iPhone · iOS 26.2")
        #expect(TestNotePlatform.text(device: "Mac", system: "macOS", version: "") == "Mac · macOS")
    }

    @Test func demoNotes() {
        let notes: [TestNote] = TestNoteDemo.notes(now: now)
        #expect(notes.count == 3 && notes.map(\.images.count) == [0, 2, 1])
        // Newest first, as the store keeps them; every picture name once.
        #expect(notes.map(\.createdAt) == notes.map(\.createdAt).sorted(by: >))
        let names: [String] = notes.flatMap(\.images)
        #expect(Set(names).count == names.count && Set(notes.map(\.id)).count == 3)
        for text in notes.map(\.text) + [TestNoteDemo.draftText] {
            #expect(!text.contains(" du ") && !text.contains("dein") && !text.isEmpty)
        }
    }

    @Test func tourCard() throws {
        #expect(ThaliaTour.version == 23)
        for catalog in [ThaliaTour.catalog(healthShare: false), ThaliaTour.catalog(healthShare: true)] {
            #expect(catalog.problems().isEmpty)
            // Someone who took tour 22 gets just this card.
            #expect(catalog.steps(newerThan: 22).map(\.id) == ["whats-new", "test-notes", "finish"])
        }
        // Right after the cards of tour 22.
        let ids: [String] = ThaliaTour.catalog.allSteps.map(\.id)
        let coming: Int = try #require(ids.firstIndex(of: "plan-coming"))
        #expect(ids.firstIndex(of: "test-notes") == coming + 1 && ids.last == "finish")
        let step = try #require(ThaliaTour.catalog.allSteps.first { $0.id == "test-notes" })
        #expect(step.since == 23 && step.title == "Testnotizen" && step.symbol == "ladybug")
        for phrase in ["„Testnotiz“", "„Sichern“", "„Für den Chat kopieren“", "„Teilen…“", "„Als Datei sichern…“", "ZIP-Datei",
                       "kein Abgleich, keine Sicherung, nie in Thalias KI-Aufträgen", "„An Claude senden“", "privates GitHub-Repository"] {
            #expect(step.body.contains(phrase), "\(phrase)")
            #expect(step.macBody.contains(phrase), "\(phrase)")
        }
        // Touch: the floating button, shaking, the screenshot prompt; the Mac: the Hilfe menu and its shortcut.
        for phrase in ["Knopf", "Schütteln", "„Als Testnotiz sichern?“", "„Bild hinzufügen“", "Einstellungen → „Testnotizen“"] {
            #expect(step.body.contains(phrase), "\(phrase)")
        }
        for phrase in ["Hilfe → „Testnotiz hinzufügen…“ (⌃⌘T)", "Hilfe → „Testnotizen…“", "„Bild hinzufügen…“", "(⌘,) → Daten"] {
            #expect(step.macBody.contains(phrase), "\(phrase)")
        }
        // Tour wording (since 8): no „du“, „Du“, „dein“ or „deine“; no device names.
        for text in [step.body, step.macBody] {
            #expect(!text.contains(" du ") && !text.contains("Du ") && !text.contains("dein") && !text.contains("Dein"))
            #expect(!text.contains("iPhone") && !text.contains("iPad") && !text.contains("Apple Watch"))
        }
    }
}
