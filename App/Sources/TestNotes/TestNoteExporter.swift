// Kv14: the way out of „Testnotizen“ – the text for the chat, a folder (notizen.md and bilder/bild-1-1.jpg …) in the
// temporary folder for „Teilen…“ and, zipped (`NSFileCoordinator`, `.forUploading`), for „Als Datei sichern…“. Only
// these three, only when asked: the notes never leave the device on their own.
#if os(iOS) || os(macOS)
import Foundation
import SwiftUI
import BinisoftKit
import ThaliaCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Kv14: one file of the export folder (its path inside the folder and its content).
struct TestNoteExportItem: Sendable {
    let path: String
    let data: Data
}

/// Kv14: the export folder, written.
struct TestNoteExportPackage: Sendable {
    let report: String
    /// …/Testnotizen-2026-12-29
    let folder: URL
    /// The pictures in it, in the report's order (bild-1-1.jpg …).
    let images: [URL]
}

enum TestNoteExportError: LocalizedError {
    case zipFailed

    var errorDescription: String? {
        "Die ZIP-Datei wurde nicht angelegt."
    }
}

@MainActor
enum TestNoteExporter {
    /// The German Markdown text with this app's version and device.
    static func report(_ store: TestNoteStore, now: Date = Date()) -> String {
        let version: AppVersion = AppVersion.main
        return TestNoteReport.text(notes: store.notes, appVersion: version.marketing, build: version.build,
                                   platform: TestNoteDevice.platform, now: now)
    }

    /// Writes the folder (off the main thread); an earlier export's folder goes first.
    static func package(_ store: TestNoteStore, now: Date = Date()) async throws -> TestNoteExportPackage {
        let text: String = report(store, now: now)
        var items: [TestNoteExportItem] = [TestNoteExportItem(path: TestNoteExport.reportFileName, data: Data(text.utf8))]
        for file in TestNoteExport.files(notes: store.notes) {
            guard let data = store.imageData(file.source) else { continue }
            items.append(TestNoteExportItem(path: file.path, data: data))
        }
        let name: String = TestNoteExport.folderName(now: now)
        return try await Task.detached(priority: .userInitiated) {
            try TestNoteExporter.write(items, folderName: name, report: text)
        }.value
    }

    /// The folder as a ZIP file next to it (Testnotizen-2026-12-29.zip).
    static func zip(_ package: TestNoteExportPackage) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            try TestNoteExporter.zipFolder(package.folder)
        }.value
    }

    /// Temporary/Testnotizen-Export – emptied before every export.
    nonisolated static var exportRoot: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Testnotizen-Export", isDirectory: true)
    }

    nonisolated static func write(_ items: [TestNoteExportItem], folderName: String, report: String) throws -> TestNoteExportPackage {
        let manager = FileManager.default
        let root: URL = exportRoot
        if manager.fileExists(atPath: root.path) { try? manager.removeItem(at: root) }
        let folder: URL = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
        try manager.createDirectory(at: folder.appendingPathComponent(TestNoteExport.imagesFolderName, isDirectory: true),
                                    withIntermediateDirectories: true)
        var images: [URL] = []
        for item in items {
            let url: URL = folder.appendingPathComponent(item.path)
            try item.data.write(to: url, options: [.atomic])
            if item.path.hasPrefix(TestNoteExport.imagesFolderName + "/") { images.append(url) }
        }
        return TestNoteExportPackage(report: report, folder: folder, images: images)
    }

    nonisolated static func zipFolder(_ folder: URL) throws -> URL {
        let target: URL = folder.deletingLastPathComponent().appendingPathComponent(folder.lastPathComponent + ".zip")
        var coordinationError: NSError?
        var copyError: Error?
        var done = false
        NSFileCoordinator().coordinate(readingItemAt: folder, options: [.forUploading], error: &coordinationError) { zipped in
            do {
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                try FileManager.default.copyItem(at: zipped, to: target)
                done = true
            } catch {
                copyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
        guard done else { throw TestNoteExportError.zipFailed }
        return target
    }
}

#if os(iOS)
/// Kv14: „Teilen…“ – the share sheet with the text and the pictures, from the front screen.
@MainActor
enum TestNoteShare {
    static func present(text: String, files: [URL], completion: @escaping @MainActor (Bool) -> Void) {
        guard let top = TestNoteCenter.shared.topViewController() else {
            completion(false)
            return
        }
        let items: [Any] = [text] + files.map { $0 as Any }
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in
            Task { @MainActor in completion(completed) }
        }
        if let popover = controller.popoverPresentationController {
            let bounds: CGRect = top.view.bounds
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: bounds.midX, y: bounds.maxY - 120, width: 1, height: 1)
            popover.permittedArrowDirections = [.down]
        }
        top.present(controller, animated: true)
    }
}
#else
/// Kv14: the view „Teilen…“ opens its menu at (its button).
final class TestNoteAnchorBox {
    weak var view: NSView?
}

struct TestNoteShareAnchor: NSViewRepresentable {
    let box: TestNoteAnchorBox

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        box.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        box.view = nsView
    }
}

/// Kv14: „Teilen…“ on the Mac – the share menu with the text and the pictures; `completion(true)` once a service has
/// shared them.
@MainActor
final class TestNoteShare: NSObject, NSSharingServicePickerDelegate, NSSharingServiceDelegate {
    /// The open menu (kept until it is done).
    private static var current: TestNoteShare?
    private let completion: @MainActor (Bool) -> Void

    private init(completion: @escaping @MainActor (Bool) -> Void) {
        self.completion = completion
    }

    static func present(text: String, files: [URL], from view: NSView?, completion: @escaping @MainActor (Bool) -> Void) {
        guard let view: NSView = view ?? NSApp.keyWindow?.contentView else {
            completion(false)
            return
        }
        let share = TestNoteShare(completion: completion)
        current = share
        let picker = NSSharingServicePicker(items: [text as Any] + files.map { $0 as Any })
        picker.delegate = share
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, delegateFor sharingService: NSSharingService)
        -> NSSharingServiceDelegate? {
        self
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        if service == nil { finish(false) }
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        finish(true)
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        finish(false)
    }

    private func finish(_ shared: Bool) {
        completion(shared)
        TestNoteShare.current = nil
    }
}
#endif
#endif
