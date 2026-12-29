// Kv14: „Testnotizen“ – the notes on this device: notes.json and the pictures (JPEG) in Application Support/Testnotizen.
// The folder is excluded from backups (iCloud and the computer), nothing is synced (it isn't in the SwiftData store),
// the backup and the CSV export never read it, and no AI prompt contains it. The demo keeps its made-up notes and
// generated pictures in memory (`TestNoteStore.demo`), the tour's practice page an empty store in memory.
#if os(iOS) || os(macOS)
import Foundation
import Observation
import CoreGraphics
import BinisoftKit
import ThaliaCore
#if os(iOS)
import UIKit
#endif

/// Kv14: the test notes and their pictures (`AppModel.testNotes`).
@MainActor
@Observable
final class TestNoteStore {
    enum Kind {
        /// Application Support/Testnotizen on this device.
        case device
        /// In memory only (the demo, the tour's practice page).
        case memory
    }

    let kind: Kind
    /// Newest first.
    private(set) var notes: [TestNote] = []
    @ObservationIgnored private var memoryImages: [String: Data] = [:]
    @ObservationIgnored private var thumbnails: [String: CGImage] = [:]

    static let folderName = "Testnotizen"
    static let fileName = "notes.json"
    /// The size of the pictures in lists and the note (pixels, long side).
    static let thumbnailPixels = 480

    init(kind: Kind) {
        self.kind = kind
        if kind == .device { load() }
    }

    /// The demo's three made-up notes with generated pictures – in memory, never on disk.
    static func demo(now: Date = Date()) -> TestNoteStore {
        let store = TestNoteStore(kind: .memory)
        let version: AppVersion = AppVersion.main
        let notes: [TestNote] = TestNoteDemo.notes(now: now, appVersion: version.marketing, build: version.build,
                                                   platform: TestNoteDevice.platform)
        for (offset, name) in notes.flatMap(\.images).enumerated() {
            store.memoryImages[name] = TestNoteImageIO.placeholder(variant: offset)
        }
        store.notes = notes
        return store
    }

    /// Application Support/Testnotizen (nil in memory).
    var folder: URL? {
        guard kind == .device,
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return support.appendingPathComponent(TestNoteStore.folderName, isDirectory: true)
    }

    // MARK: Changes

    /// Saves the editor's note – a new one (with this app's version and device) or the one it edits – and its new
    /// pictures; pictures taken out of a note are deleted. Nil when there is nothing to keep.
    @discardableResult
    func save(_ editor: TestNoteEditor, now: Date = Date()) -> TestNote? {
        let id: UUID = editor.noteID ?? UUID()
        var names: [String] = []
        for picture in editor.pictures {
            if let stored = picture.stored {
                names.append(stored)
            } else if let data = picture.data, let name = writeImage(data, noteID: id) {
                names.append(name)
            }
        }
        let text: String = editor.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let screen: String = editor.screen.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index = notes.firstIndex(where: { $0.id == id }) {
            var note: TestNote = notes[index]
            let dropped: [String] = note.images.filter { !names.contains($0) }
            note.text = text
            note.screen = screen
            note.images = names
            notes[index] = note
            removeImages(dropped)
            persist()
            editor.markSaved()
            return note
        }
        let version: AppVersion = AppVersion.main
        let note = TestNote(id: id, createdAt: now, text: text, screen: screen, images: names, appVersion: version.marketing,
                            build: version.build, platform: TestNoteDevice.platform)
        guard !note.isEmpty else { return nil }
        notes.insert(note, at: 0)
        persist()
        editor.markSaved()
        AppLog.info("Test note saved (\(names.count) pictures, \(notes.count) notes)", category: "testnotes")
        return note
    }

    func delete(_ ids: [UUID]) {
        let gone: [TestNote] = notes.filter { ids.contains($0.id) }
        guard !gone.isEmpty else { return }
        notes.removeAll { ids.contains($0.id) }
        removeImages(gone.flatMap(\.images))
        persist()
    }

    /// „Liste leeren“: every note and every picture in the folder.
    func deleteAll() {
        let names: [String] = notes.flatMap(\.images)
        notes = []
        removeImages(names)
        thumbnails = [:]
        memoryImages = [:]
        if let folder, let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path) {
            for file in files where file.hasSuffix(".jpg") {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
            }
        }
        persist()
        AppLog.info("Test notes cleared", category: "testnotes")
    }

    // MARK: Pictures

    func imageData(_ name: String) -> Data? {
        guard TestNoteStore.isPlainName(name) else { return nil }
        switch kind {
        case .memory:
            return memoryImages[name]
        case .device:
            guard let url = folder?.appendingPathComponent(name) else { return nil }
            return try? Data(contentsOf: url)
        }
    }

    /// A small picture for the list and the note (kept while Thalia runs).
    func thumbnail(_ name: String) -> CGImage? {
        if let cached = thumbnails[name] { return cached }
        guard let data = imageData(name), let image = TestNoteImageIO.thumbnail(data, maxPixel: TestNoteStore.thumbnailPixels) else {
            return nil
        }
        thumbnails[name] = image
        return image
    }

    /// Only names this store writes – never a path.
    static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains("\\") && !name.hasPrefix(".")
    }

    private func writeImage(_ data: Data, noteID: UUID) -> String? {
        let name: String = noteID.uuidString.lowercased() + "-" + String(UUID().uuidString.lowercased().prefix(8)) + ".jpg"
        switch kind {
        case .memory:
            memoryImages[name] = data
            return name
        case .device:
            guard let folder = preparedFolder() else { return nil }
            var url: URL = folder.appendingPathComponent(name)
            do {
                try data.write(to: url, options: [.atomic])
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try url.setResourceValues(values)
                return name
            } catch {
                AppLog.warning("Test note picture couldn't be saved: \(error.localizedDescription)", category: "testnotes")
                return nil
            }
        }
    }

    private func removeImages(_ names: [String]) {
        for name in names {
            thumbnails[name] = nil
            memoryImages[name] = nil
            guard TestNoteStore.isPlainName(name), let url = folder?.appendingPathComponent(name),
                  FileManager.default.fileExists(atPath: url.path) else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: File

    private func load() {
        guard let url = folder?.appendingPathComponent(TestNoteStore.fileName), FileManager.default.fileExists(atPath: url.path) else {
            return
        }
        guard let data = try? Data(contentsOf: url), let file = TestNoteFile.decode(data) else {
            // An unreadable file is kept aside (never overwritten), the list starts empty.
            let aside: URL = url.deletingLastPathComponent().appendingPathComponent("notes-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            AppLog.warning("Test notes couldn't be read – the file was kept aside", category: "testnotes")
            return
        }
        notes = file.notes.sorted { $0.createdAt > $1.createdAt }
    }

    private func persist() {
        guard kind == .device, let folder = preparedFolder(), let data = TestNoteFile(notes: notes).encoded() else { return }
        var url: URL = folder.appendingPathComponent(TestNoteStore.fileName)
        do {
            try data.write(to: url, options: [.atomic])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        } catch {
            AppLog.warning("Test notes couldn't be saved: \(error.localizedDescription)", category: "testnotes")
        }
    }

    /// The folder, made when needed and excluded from backups.
    private func preparedFolder() -> URL? {
        guard var folder = self.folder else { return nil }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            return folder
        } catch {
            AppLog.warning("Test notes folder unavailable: \(error.localizedDescription)", category: "testnotes")
            return nil
        }
    }
}

/// Kv14: a note while it is written – new (with the picture of the screen) or one of the list's. „Sichern“ hands it to
/// `TestNoteStore.save`.
@MainActor
@Observable
final class TestNoteEditor: Identifiable {
    struct Picture: Identifiable {
        let id = UUID()
        /// A picture already in the store (its file name) …
        let stored: String?
        /// … or a new one (JPEG).
        let data: Data?
        let thumbnail: CGImage?
    }

    let id = UUID()
    /// The note this edits; nil for a new one.
    private(set) var noteID: UUID?
    var text: String
    var screen: String
    var pictures: [Picture]
    @ObservationIgnored private var savedText: String
    @ObservationIgnored private var savedPictures: [UUID]

    /// A new note: where it was and the picture of the screen.
    init(screen: String, images: [Data], text: String = "") {
        noteID = nil
        self.text = text
        self.screen = screen
        let pictures: [Picture] = images.map {
            Picture(stored: nil, data: $0, thumbnail: TestNoteImageIO.thumbnail($0, maxPixel: TestNoteStore.thumbnailPixels))
        }
        self.pictures = pictures
        savedText = text
        savedPictures = pictures.map(\.id)
    }

    /// One of the list's notes.
    init(note: TestNote, store: TestNoteStore) {
        noteID = note.id
        text = note.text
        screen = note.screen
        let pictures: [Picture] = note.images.map { Picture(stored: $0, data: nil, thumbnail: store.thumbnail($0)) }
        self.pictures = pictures
        savedText = note.text
        savedPictures = pictures.map(\.id)
    }

    /// The demo's open note (`-DemoScreen test-note`): a sample text and a generated picture.
    static func demo() -> TestNoteEditor {
        let picture: [Data] = [TestNoteImageIO.placeholder(variant: 0)].compactMap { $0 }
        return TestNoteEditor(screen: TestNoteDemo.draftScreen, images: picture, text: TestNoteDemo.draftText)
    }

    var isEditing: Bool { noteID != nil }

    /// Typed text or a changed picture that isn't saved.
    var isDirty: Bool {
        TestNoteEditor.clean(text) != TestNoteEditor.clean(savedText) || pictures.map(\.id) != savedPictures
    }

    var canSave: Bool {
        !TestNoteEditor.clean(text).isEmpty || !pictures.isEmpty
    }

    func add(_ jpeg: Data) {
        pictures.append(Picture(stored: nil, data: jpeg, thumbnail: TestNoteImageIO.thumbnail(jpeg, maxPixel: TestNoteStore.thumbnailPixels)))
    }

    func remove(_ pictureID: UUID) {
        pictures.removeAll { $0.id == pictureID }
    }

    /// After „Sichern“: nothing unsaved any more.
    func markSaved() {
        savedText = text
        savedPictures = pictures.map(\.id)
    }

    /// „Noch eine Testnotiz“: a fresh note about the same screen, without a picture.
    func startOver() {
        noteID = nil
        text = ""
        pictures = []
        savedText = ""
        savedPictures = []
    }

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Kv14: the device line of a note („iPhone · iOS 26.2“, „Mac · macOS 26.2“).
@MainActor
enum TestNoteDevice {
    static var platform: String {
        #if os(iOS)
        let isPad: Bool = UIDevice.current.userInterfaceIdiom == .pad
        return TestNotePlatform.text(device: isPad ? "iPad" : "iPhone", system: isPad ? "iPadOS" : "iOS",
                                     version: UIDevice.current.systemVersion)
        #else
        let version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
        return TestNotePlatform.text(device: "Mac", system: "macOS",
                                     version: TestNotePlatform.version(major: version.majorVersion, minor: version.minorVersion,
                                                                       patch: version.patchVersion))
        #endif
    }
}
#endif
