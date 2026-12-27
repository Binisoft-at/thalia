// Kv13: the files of „Thalia fragen“ and „Thalia-Analyse“ – on this device only.
#if os(iOS) || os(macOS)
import Foundation
import BinisoftKit
import ThaliaCore

/// Files of the AI features that stay on this device: Application Support/Thalia, excluded from backups (iCloud and
/// the computer), never synced (not in the store) and never exported (the backup and the CSV export read the store
/// only). The demo and the practice page never read or write them.
enum AIDeviceFile {
    /// The chat („Thalia fragen“): `ThaliaChatTranscript`.
    static let chat = "ai-chat.json"
    /// The last „Thalia-Analyse“: `ThaliaAnalysisResult`.
    static let analysis = "ai-analysis.json"

    static func url(_ name: String) -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return support.appendingPathComponent(ThaliaAI.appName, isDirectory: true).appendingPathComponent(name)
    }

    static func read(_ name: String) -> Data? {
        guard let url = url(name) else { return nil }
        return try? Data(contentsOf: url)
    }

    /// Writes atomically and marks the file as excluded from backups (again after every write: the atomic write
    /// replaces the file).
    static func write(_ data: Data, to name: String) {
        guard var url = url(name) else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        } catch {
            AppLog.warning("AI file couldn't be saved (\(name)): \(error.localizedDescription)", category: "ai")
        }
    }

    static func remove(_ name: String) {
        guard let url = url(name), FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            AppLog.warning("AI file couldn't be removed (\(name)): \(error.localizedDescription)", category: "ai")
        }
    }
}
#endif
