import Foundation

// Kv14: „Testnotizen“ – comments collected while testing a build, each with its text, the screen it is about and
// pictures (a picture of the screen taken when the note starts, more from Fotos or files). On a button press everything
// goes out as one German Markdown text, ready to paste into a chat with the developer as if typed there („Für den Chat
// kopieren“), through the share sheet with the pictures („Teilen…“), or as a ZIP folder („Als Datei sichern…“:
// notizen.md and bilder/). The notes stay on the device: never synced, never in a backup, never in an AI prompt – the
// app keeps them in Application Support/Testnotizen (`TestNoteStore`). This file is the pure part: the note, its file,
// the report, the export's names, the screen's name and the demo's made-up notes.

/// Kv14: one test note.
public struct TestNote: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var text: String
    /// Short context: the page and window shown when the note was started („Heute · Tag abschließen“); may be empty.
    public var screen: String
    /// The file names of the note's pictures in the store's folder, in order.
    public var images: [String]
    public var appVersion: String
    public var build: String
    /// The kind of device and its system („iPhone · iOS 26.2“) – never a name.
    public var platform: String

    public init(id: UUID = UUID(), createdAt: Date = Date(), text: String, screen: String = "", images: [String] = [],
                appVersion: String = "", build: String = "", platform: String = "") {
        self.id = id
        self.createdAt = createdAt
        self.text = text
        self.screen = screen
        self.images = images
        self.appVersion = appVersion
        self.build = build
        self.platform = platform
    }

    enum CodingKeys: String, CodingKey {
        case id, createdAt, text, screen, images, appVersion, build, platform
    }

    /// Every field but the id optional, so a file written by another version stays readable.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSinceReferenceDate: 0)
        text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        screen = try container.decodeIfPresent(String.self, forKey: .screen) ?? ""
        images = try container.decodeIfPresent([String].self, forKey: .images) ?? []
        appVersion = try container.decodeIfPresent(String.self, forKey: .appVersion) ?? ""
        build = try container.decodeIfPresent(String.self, forKey: .build) ?? ""
        platform = try container.decodeIfPresent(String.self, forKey: .platform) ?? ""
    }

    /// The text without surrounding blanks, Windows line ends as "\n".
    public var trimmedText: String {
        TestNoteReport.normalized(text)
    }

    /// Neither text nor pictures – nothing worth keeping.
    public var isEmpty: Bool {
        trimmedText.isEmpty && images.isEmpty
    }

    /// „1.22.0 (74)“, or "" without a version.
    public var versionText: String {
        TestNoteReport.versionText(appVersion, build)
    }
}

/// Kv14: notes.json – a version and the notes. Unreadable notes are skipped, an unreadable file reads as nil (the store
/// then keeps its notes in memory and doesn't overwrite the file).
public struct TestNoteFile: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var notes: [TestNote]

    public init(notes: [TestNote], version: Int = TestNoteFile.currentVersion) {
        self.version = version
        self.notes = notes
    }

    enum CodingKeys: String, CodingKey {
        case version, notes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? TestNoteFile.currentVersion
        let items: [TestNoteFile.Lenient] = try container.decodeIfPresent([TestNoteFile.Lenient].self, forKey: .notes) ?? []
        notes = items.compactMap(\.note)
    }

    /// One note that may fail to decode without failing the file.
    private struct Lenient: Decodable {
        let note: TestNote?

        init(from decoder: Decoder) throws {
            note = try? TestNote(from: decoder)
        }
    }

    public static func decode(_ data: Data) -> TestNoteFile? {
        try? JSONDecoder().decode(TestNoteFile.self, from: data)
    }

    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }
}

/// Kv14: the report – German Markdown, ready to paste into a chat:
///
///     # Testnotizen Thalia 1.22.0 (74) · 3 Einträge · 29.12.2026
///
///     Gerät: iPhone · iOS 26.2
///     Bilder: als Anhang („Teilen…“) oder im Ordner bilder/ der ZIP-Datei, Namen wie unten.
///
///     1. 29.12. 14:05 · Heute – Der Knopf „Weiter“ ist am Rand abgeschnitten.
///        Bilder: bild-1-1.jpg
///     2. …
///
/// Entries run oldest first and are numbered like the pictures' names (`TestNoteExport.imageName`).
public enum TestNoteReport {
    /// Report order: oldest first, equal times by id – the numbers of the report and of the picture names.
    public static func ordered(_ notes: [TestNote]) -> [TestNote] {
        notes.sorted { a, b in
            if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
            return a.id.uuidString < b.id.uuidString
        }
    }

    public static func text(notes: [TestNote], appVersion: String, build: String, platform: String, now: Date,
                            calendar: Calendar = .current) -> String {
        let entries: [TestNote] = ordered(notes)
        var head: String = "# Testnotizen \(appName)"
        let version: String = versionText(appVersion, build)
        if !version.isEmpty { head += " " + version }
        head += " · " + countText(entries.count) + " · " + dayText(now, calendar: calendar)
        var lines: [String] = [head, ""]
        if !platform.isEmpty { lines.append("Gerät: " + platform) }
        if entries.contains(where: { !$0.images.isEmpty }) {
            lines.append("Bilder: als Anhang („Teilen…“) oder im Ordner \(TestNoteExport.imagesFolderName)/ der ZIP-Datei, Namen wie unten.")
        }
        if lines.count > 2 { lines.append("") }
        if entries.isEmpty {
            lines.append("Noch keine Testnotizen.")
        }
        for (offset, note) in entries.enumerated() {
            let number: Int = offset + 1
            lines.append(contentsOf: entryLines(note, number: number, appVersion: appVersion, build: build, platform: platform,
                                                calendar: calendar))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// One entry: „1. 29.12. 14:05 · Heute – text“, more lines of the text indented, then the version when it differs
    /// from the report's and the pictures' names.
    static func entryLines(_ note: TestNote, number: Int, appVersion: String, build: String, platform: String,
                           calendar: Calendar) -> [String] {
        let prefix: String = "\(number). "
        let indent: String = String(repeating: " ", count: prefix.count)
        var head: String = prefix + timeText(note.createdAt, calendar: calendar)
        let screen: String = note.screen.trimmingCharacters(in: .whitespacesAndNewlines)
        if !screen.isEmpty { head += " · " + screen }
        let text: String = note.trimmedText
        let textLines: [String] = text.isEmpty ? [noText] : text.components(separatedBy: "\n")
        var lines: [String] = [head + " – " + (textLines.first ?? "")]
        for line in textLines.dropFirst() {
            lines.append(line.isEmpty ? "" : indent + line)
        }
        let noteVersion: String = note.versionText
        var other: [String] = []
        if !noteVersion.isEmpty && noteVersion != versionText(appVersion, build) { other.append(noteVersion) }
        if !note.platform.isEmpty && note.platform != platform { other.append(note.platform) }
        if !other.isEmpty { lines.append(indent + "Version: " + other.joined(separator: " · ")) }
        if !note.images.isEmpty {
            let names: [String] = note.images.indices.map { TestNoteExport.imageName(entry: number, index: $0 + 1) }
            lines.append(indent + "Bilder: " + names.joined(separator: ", "))
        }
        return lines
    }

    /// What an entry without text says.
    public static let noText = "(ohne Text)"
    static let appName = "Thalia"

    /// „3 Einträge · 4 Bilder“ – the list's head and the settings row; „Noch keine Testnotizen“ when empty.
    public static func summary(notes: [TestNote]) -> String {
        guard !notes.isEmpty else { return "Noch keine Testnotizen" }
        let pictures: Int = notes.reduce(0) { $0 + $1.images.count }
        var parts: [String] = [countText(notes.count)]
        if pictures > 0 { parts.append(imageCountText(pictures)) }
        return parts.joined(separator: " · ")
    }

    /// A row's second line: „29.12. 14:05 · Heute · 2 Bilder“.
    public static func rowMeta(_ note: TestNote, calendar: Calendar = .current) -> String {
        var parts: [String] = [timeText(note.createdAt, calendar: calendar)]
        let screen: String = note.screen.trimmingCharacters(in: .whitespacesAndNewlines)
        if !screen.isEmpty { parts.append(screen) }
        if !note.images.isEmpty { parts.append(imageCountText(note.images.count)) }
        return parts.joined(separator: " · ")
    }

    /// „1 Eintrag“, „3 Einträge“.
    public static func countText(_ count: Int) -> String {
        count == 1 ? "1 Eintrag" : "\(count) Einträge"
    }

    /// „1 Bild“, „4 Bilder“.
    public static func imageCountText(_ count: Int) -> String {
        count == 1 ? "1 Bild" : "\(count) Bilder"
    }

    /// „1.22.0 (74)“; the version alone without a build, "" without a version.
    public static func versionText(_ version: String, _ build: String) -> String {
        let version: String = version.trimmingCharacters(in: .whitespaces)
        let build: String = build.trimmingCharacters(in: .whitespaces)
        if version.isEmpty { return "" }
        return build.isEmpty ? version : "\(version) (\(build))"
    }

    /// „29.12. 14:05“.
    public static func timeText(_ date: Date, calendar: Calendar = .current) -> String {
        let parts: DateComponents = calendar.dateComponents([.day, .month, .hour, .minute], from: date)
        return "\(two(parts.day)).\(two(parts.month)). \(two(parts.hour)):\(two(parts.minute))"
    }

    /// „29.12.2026“.
    public static func dayText(_ date: Date, calendar: Calendar = .current) -> String {
        let parts: DateComponents = calendar.dateComponents([.day, .month, .year], from: date)
        return "\(two(parts.day)).\(two(parts.month)).\(parts.year ?? 0)"
    }

    static func two(_ value: Int?) -> String {
        let number: Int = value ?? 0
        return number < 10 ? "0\(number)" : "\(number)"
    }

    /// Blanks around the text gone, "\r\n" and "\r" as "\n".
    static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Kv14: the names of what „Teilen…“ and „Als Datei sichern…“ hand out – a folder `Testnotizen-2026-12-29` with
/// `notizen.md` (the report) and `bilder/bild-<Eintrag>-<n>.jpg`, zipped as `Testnotizen-2026-12-29.zip`.
public enum TestNoteExport {
    public static let reportFileName = "notizen.md"
    public static let imagesFolderName = "bilder"
    public static let folderPrefix = "Testnotizen"

    /// „bild-2-1.jpg“: the first picture of entry 2 (entries numbered as in the report, 1 the oldest).
    public static func imageName(entry: Int, index: Int) -> String {
        "bild-\(entry)-\(index).jpg"
    }

    /// „Testnotizen-2026-12-29“.
    public static func folderName(now: Date, calendar: Calendar = .current) -> String {
        let parts: DateComponents = calendar.dateComponents([.day, .month, .year], from: now)
        return "\(folderPrefix)-\(parts.year ?? 0)-\(TestNoteReport.two(parts.month))-\(TestNoteReport.two(parts.day))"
    }

    /// „Testnotizen-2026-12-29.zip“.
    public static func zipName(now: Date, calendar: Calendar = .current) -> String {
        folderName(now: now, calendar: calendar) + ".zip"
    }

    /// A picture to copy: its file name in the store and its path inside the folder („bilder/bild-1-1.jpg“).
    public struct File: Equatable, Sendable {
        public let source: String
        public let path: String

        public init(source: String, path: String) {
            self.source = source
            self.path = path
        }
    }

    /// Every picture of `notes` in report order with its path in the folder.
    public static func files(notes: [TestNote]) -> [File] {
        var files: [File] = []
        for (offset, note) in TestNoteReport.ordered(notes).enumerated() {
            for (index, source) in note.images.enumerated() {
                let name: String = imageName(entry: offset + 1, index: index + 1)
                files.append(File(source: source, path: imagesFolderName + "/" + name))
            }
        }
        return files
    }

    /// The folder's layout, every path from the folder on: „Testnotizen-2026-12-29/notizen.md“,
    /// „Testnotizen-2026-12-29/bilder/bild-1-1.jpg“ …
    public static func layout(notes: [TestNote], now: Date, calendar: Calendar = .current) -> [String] {
        let folder: String = folderName(now: now, calendar: calendar)
        return [folder + "/" + reportFileName] + files(notes: notes).map { folder + "/" + $0.path }
    }
}

/// Kv14: the screen a note is about, in the app's words – the page and the window open on it.
public enum TestNoteContext {
    /// The German name of an open window by its id (`AppSheet.id`: „close-week-2026-W52“ → „Woche abschließen“); nil
    /// for an id it doesn't know.
    public static func sheetTitle(forID id: String) -> String? {
        for (key, title) in sortedTitles where matches(id, key) {
            return title
        }
        return nil
    }

    /// „Heute · Woche abschließen“ – the parts that aren't empty, in order, once each.
    public static func screen(_ parts: [String?]) -> String {
        var seen: [String] = []
        for part in parts {
            guard let text = part?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty, !seen.contains(text) else { continue }
            seen.append(text)
        }
        return seen.joined(separator: " · ")
    }

    /// An id is the key itself, or starts with it (keys ending in "-") or with it and "-".
    static func matches(_ id: String, _ key: String) -> Bool {
        if id == key { return true }
        if key.hasSuffix("-") { return id.hasPrefix(key) }
        return id.hasPrefix(key + "-")
    }

    /// Longest keys first, so „close-week-“ wins over „close-“ and „plan-ai-“ over „plan-“.
    static let sortedTitles: [(String, String)] = titles.sorted { a, b in
        a.0.count != b.0.count ? a.0.count > b.0.count : a.0 < b.0
    }

    /// The windows by the start of their id (`AppSheet.id` in AppModel.swift).
    static let titles: [(String, String)] = [
        ("create", "Erfassen"),
        ("import-past-", "Vergangene Woche nachtragen"),
        ("import-", "Wochenplan importieren"),
        ("close-week-", "Woche abschließen"),
        ("close-", "Tag abschließen"),
        ("work-", "Power-Hours erfassen"),
        ("edit-measure-", "Messwert bearbeiten"),
        ("measure-", "Messwert eintragen"),
        ("quick-note-", "Notiz"),
        ("note-", "Notiz"),
        ("new-item-", "Neuer Punkt"),
        ("edit-item-", "Punkt bearbeiten"),
        ("item-", "Punkt"),
        ("overview-", "Heute im Blick"),
        ("conditionals-", "Bedingte Punkte"),
        ("archive", "Archiv"),
        ("pdf-", "PDF"),
        ("focus-", "Fokus"),
        ("expenses-", "Ausgaben"),
        ("day-", "Tag: Art und Notiz"),
        ("week-", "Woche: Art und Notiz"),
        ("report-", "Wochenbericht"),
        ("explainer-", "Erklärung"),
        ("trash", "Zuletzt gelöscht"),
        ("settings", "Einstellungen"),
        ("weekly-goals-", "Wochenziele"),
        ("plan-ai-", "Woche mit Thalia planen"),
        ("plan-basis", "Planbasis"),
        ("plan-", "Woche planen"),
        ("repeat-", "Plan wiederholen"),
        ("goal-review", "Ziele überprüfen"),
        ("range-pdf", "Zeitraum als PDF"),
        ("goal-entry-", "Jahresziel eintragen"),
        ("reading-list", "Leseliste"),
        ("reading-", "Lesen"),
        ("book-", "Buch"),
        ("begin-segment", "Neuen Abschnitt beginnen"),
        ("result-editor-", "Ergebnis"),
        ("connected-apps", "Verbundene Apps"),
        ("quick-find", "Punkt finden"),
        ("ai-check", "Ziele prüfen lassen"),
        ("ai-chat", "Thalia fragen"),
        ("sharing", "Teilen und Rechenschaft"),
        ("share-invite-", "Person einladen"),
        ("accept-invite-", "Einladung annehmen"),
        ("share-partner-", "Geteilte Woche"),
        ("share-feedback-", "Rückmeldung geben"),
        ("share-detail-", "Freigabe"),
        ("feedback-answers-", "Antworten"),
        ("test-notes", "Testnotizen"),
        ("test-note", "Testnotiz"),
    ]
}

/// Kv14: the device line of a note – kind and system only.
public enum TestNotePlatform {
    /// „iPhone · iOS 26.2“.
    public static func text(device: String, system: String, version: String) -> String {
        let system: String = version.isEmpty ? system : system + " " + version
        return TestNoteContext.screen([device, system])
    }

    /// „26.2“, „26.2.1“ – the patch only when it isn't 0.
    public static func version(major: Int, minor: Int, patch: Int) -> String {
        patch == 0 ? "\(major).\(minor)" : "\(major).\(minor).\(patch)"
    }
}

/// Kv14: the demo's notes (`-DemoScreen test-notes`, `test-note`) – made up, neutral, in memory only. The pictures are
/// generated placeholders the app draws under these names.
public enum TestNoteDemo {
    /// The text of the open note in `-DemoScreen test-note`.
    public static let draftText = "Die Zahl oben rechts passt nicht zur Summe darunter – nach dem Wechsel der Woche stimmt sie wieder."
    public static let draftScreen = "Heute"

    /// Three notes of the last hour, the newest first: one picture, two pictures, none.
    public static func notes(now: Date, appVersion: String = "", build: String = "", platform: String = "") -> [TestNote] {
        let texts: [(String, String, Int, TimeInterval)] = [
            ("Idee: Unter „Ziele“ wäre eine Sortierung nach Fortschritt praktisch.", "Ziele", 0, -6 * 60),
            ("Nach „Abschließen“ springt die Liste kurz nach oben.\nErwartet: Sie bleibt, wo sie war.", "Woche · Woche abschließen", 2, -24 * 60),
            ("Der Knopf „Weiter“ ist bei großer Schrift am Rand abgeschnitten.", "Heute", 1, -52 * 60),
        ]
        return texts.enumerated().map { offset, entry in
            let id: UUID = UUID(uuidString: "00000000-0000-4000-8000-00000000000\(offset + 1)") ?? UUID()
            let images: [String] = (0..<entry.2).map { "demo-\(offset + 1)-\($0 + 1).jpg" }
            return TestNote(id: id, createdAt: now.addingTimeInterval(entry.3), text: entry.0, screen: entry.1, images: images,
                            appVersion: appVersion, build: build, platform: platform)
        }
    }
}
