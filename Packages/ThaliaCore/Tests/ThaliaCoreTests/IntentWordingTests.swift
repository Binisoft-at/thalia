import Foundation
import Testing

/// App Store Connect refuses a build whose App Intent texts name an Apple device or Siri (ITMS-90626, "App Intent
/// description … cannot contain 'iphone'": iOS builds 67 and 68 of 1.18.0 never reached TestFlight). This reads the
/// app's sources and checks every intent title, description, phrase, short title and display text.
@Suite("Intent texts name no Apple device")
struct IntentWordingTests {
    static let reserved = ["iphone", "ipad", "ipod", "apple", "siri", "macbook", "macos", "watchos", "ios"]
    static let markers = ["IntentDescription(", "LocalizedStringResource", "phrases:", "shortTitle:",
                          "DisplayRepresentation(", "@Parameter(", "IntentDialog("]

    static var repoRoot: URL {
        // …/Packages/ThaliaCore/Tests/ThaliaCoreTests/IntentWordingTests.swift → repository root
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    /// The string literals of the lines that define intent texts, with the file and line they come from.
    static func intentTexts() throws -> [(place: String, text: String)] {
        var found: [(String, String)] = []
        for folder in ["App", "Shared", "Watch", "Widgets", "WatchWidgets"] {
            let base = repoRoot.appendingPathComponent(folder)
            guard let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in files where url.pathExtension == "swift" {
                let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
                for (index, line) in lines.enumerated() {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    guard !code.hasPrefix("//"), markers.contains(where: { code.contains($0) }) else { continue }
                    for literal in literals(code) {
                        found.append(("\(folder)/\(url.lastPathComponent):\(index + 1)", literal))
                    }
                }
            }
        }
        return found
    }

    static func literals(_ line: String) -> [String] {
        let parts = line.components(separatedBy: "\"")
        return stride(from: 1, to: parts.count, by: 2).map { parts[$0] }
    }

    static func reservedWord(in text: String) -> String? {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        return reserved.first(where: words.contains)
    }

    @Test func theSourcesAreFound() throws {
        let texts = try Self.intentTexts()
        #expect(texts.count > 20)
        #expect(texts.contains { $0.text.contains("Wie läuft heute?") })
    }

    @Test func noIntentTextNamesADevice() throws {
        let bad = try Self.intentTexts().compactMap { item in
            Self.reservedWord(in: item.text).map { "\(item.place): „\(item.text)“ (\($0))" }
        }
        #expect(bad.isEmpty, "\(bad.joined(separator: "\n"))")
    }

    @Test func theCheckCatchesTheRefusedText() {
        #expect(Self.reservedWord(in: "… was als Nächstes kommt – auf dem iPhone wie das mittlere Widget.") == "iphone")
        #expect(Self.reservedWord(in: "… was als Nächstes kommt – als Karte wie das mittlere Widget.") == nil)
        #expect(Self.reservedWord(in: "Frag Siri") == "siri")
    }
}
