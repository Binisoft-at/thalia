import Foundation
import Testing
import BinisoftKitCore
@testable import ThaliaCore

// Audit v12 (Dec 2026): import and backup findings – a huge `v` never traps, a decimal comma without quotes is
// skipped on every value row, rejected rows never delete the app's items, the first fenced block with a CSV header
// is read, an unclosed quote is reported, numbers round-trip, Windows-1252 files read as such.
@Suite("Audit v12 import")
struct AuditV12ImportTests {
    private let header = PlanCSV.header

    @Test func aHugeVersionNeverTraps() throws {
        let json = #"{"id":"p1","title":"A","kind":"rule","v":1e300}"#
        let entry = try #require(PlanBasisEntry(settingValue: json, key: "plan.basis.p1"))
        #expect(entry.title == "A")
        let written = try #require(JSONText.object(entry.settingValue))
        #expect(written["v"]?.versionValue == PlanBasisEntry.version)
        let log = PlanBasisLog(value: #"{"entries":[],"v":-1e300}"#)
        #expect(JSONText.object(log.value)?["v"]?.versionValue == PlanBasisLog.version)
        #expect(JSONValue.number(7).versionValue == 7 && JSONValue.string("x").versionValue == 0)
    }

    @Test func aDecimalCommaWithoutQuotesIsSkippedOnValueRows() {
        let text = """
        \(header)
        week,2026-W48,,,,,,,,,,,,,
        entry,gewicht,,,,,,kg,,,,,2026-11-24,72,5
        mark,1.1-01,,,,,,,,,,,2026-11-24,0,5
        score,1.1,,,,,,,,,,,2026-11-24,7,5
        work,,1.1,Text,,,,,,,,,2026-11-24,1,5
        entry,gewicht,,,,,,kg,,,,,2026-11-25,"72,5",
        """
        let doc = PlanCSV.parse(text)
        #expect(doc.skipped.filter { $0.contains("Spalten verrutscht") }.count == 4, "\(doc.skipped)")
        #expect(doc.entries.count == 1 && doc.entries.first?.value == 72.5)
        #expect(doc.marks.isEmpty && doc.scores.isEmpty && doc.work.isEmpty)
    }

    @Test func rejectedRowsNeverDeleteTheAppsItems() {
        let week = WeekKey(year: 2026, week: 48)
        var state = ExistingState()
        state.categories["1.1"] = CategoryRecord(key: "1.1", goalKey: "1", title: "Bewegung")
        for code in ["1.1-01", "1.1-02"] {
            let item = ItemRecord(week: week, code: code, categoryKey: "1.1", position: 1, title: "Punkt \(code)")
            state.items[item.key] = item
        }
        // Every item row names a category that doesn't exist: the week is not replaced at all.
        let allWrong = """
        \(header)
        week,2026-W48,,,,,,,,,,,,,
        item,1.1-01,Bewegung,Punkt A,,,,,,,,,,,
        """
        let first = ImportPreview(text: allWrong, existing: state)
        #expect(first.removedItems.isEmpty && first.replacedWeeks.isEmpty, "\(first.removedItems)")
        #expect(first.document.warnings.contains { $0.contains("kein Punkt der Datei lesbar") })
        // One row readable, one rejected: the rejected item of the same key stays, nothing else is touched.
        let oneWrong = """
        \(header)
        week,2026-W48,,,,,,,,,,,,,
        item,1.1-01,1.1,Punkt A,,,,,,,,,,,
        item,1.1-02,Bewegung,Punkt B,,,,,,,,,,,
        """
        let second = ImportPreview(text: oneWrong, existing: state)
        #expect(second.removedItems.isEmpty, "\(second.removedItems)")
        #expect(second.document.rejectedItems == ["2026-W48|1.1-02"])
    }

    @Test func theFirstFencedBlockWithAHeaderIsRead() {
        let answer = """
        Annahmen:
        ```text
        Mittwoch frei
        ```
        Hier der Plan:
        ```csv
        \(header)
        week,2026-W48,,,,,,,,,,,,,
        ```
        """
        #expect(PlanCSV.extractCSV(from: answer).hasPrefix(header))
        #expect(PlanCSV.csvBlockCount(in: answer) == 1)
        #expect(PlanCSV.parse(answer).weeks.count == 1)
        // Without any header the first block is still taken, as before.
        #expect(PlanCSV.extractCSV(from: "```\na,b\n```\n```\nc\n```") == "a,b")
        #expect(PlanCSV.extractCSV(from: "```csv\n\(header)\nweek,2026-W48") == "\(header)\nweek,2026-W48")
    }

    @Test func anUnclosedQuoteIsReported() {
        let text = """
        \(header)
        week,2026-W48,,,,,,,,,,,,,
        item,1.1-01,1.1,A,"Text A,täglich,fix,,,,,,,,
        item,1.1-02,1.1,B,"Text B",täglich,fix,,,,,,,,
        item,1.1-03,1.1,C,Text C,täglich,fix,,,,,,,,
        """
        let doc = PlanCSV.parse(text)
        #expect(doc.skipped.contains { $0.contains("Anführungszeichen ist nicht geschlossen") }, "\(doc.skipped)")
        // A quoted line break inside a description is fine.
        let fine = "\(header)\nweek,2026-W48,,,,,,,,,,,,,\nitem,1.1-01,1.1,A,\"Zeile eins\nZeile zwei\",täglich,fix,,,,,,,,"
        #expect(!PlanCSV.parse(fine).skipped.contains { $0.contains("Anführungszeichen") })
    }

    @Test func numbersRoundTripExactlyEnough() {
        #expect(PlanCSV.csvNumber(7.0 + 1.0 / 60.0) == "7.0166666667")
        #expect(PlanCSV.csvNumber(20.0 / 3.0) == "6.6666666667")
        #expect(PlanCSV.csvNumber(2.5) == "2.5" && PlanCSV.csvNumber(150) == "150" && PlanCSV.csvNumber(1.125) == "1.1250")
        #expect(PlanCSV.csvNumber(0.00001) == "0.00001")
        for value in [7.0 + 1.0 / 60.0, 20.0 / 3.0, 0.1 + 0.2, 1234.56789] {
            let back = PlanCSV.number(PlanCSV.csvNumber(value)) ?? .nan
            #expect(abs(back - value) < 1e-9, "\(value)")
        }
    }

    @Test func windows1252FilesReadAsSuch() throws {
        // "type,id,title\nday,2026-11-17,Prüfungstag\n" in Windows-1252 – an even number of bytes.
        var bytes: [UInt8] = Array("type,id,title\nday,2026-11-17,Pr".utf8) + [0xFC] + Array("fungstag\n".utf8)
        if bytes.count % 2 == 1 { bytes.append(0x0A) }
        let text = PlanCSV.decodeFile(Data(bytes))
        #expect(text.hasPrefix("type,id,title") && text.contains("Prüfungstag"), "\(text)")
        // UTF-8 with and without BOM, UTF-16 with BOM and without (little endian).
        #expect(PlanCSV.decodeFile(Data([0xEF, 0xBB, 0xBF] + Array("type,ä".utf8))) == "type,ä")
        let utf16 = try #require("type,ä".data(using: .utf16))
        #expect(PlanCSV.decodeFile(utf16) == "type,ä")
        let little = try #require("type,id\nday,x".data(using: .utf16LittleEndian))
        #expect(PlanCSV.decodeFile(little) == "type,id\nday,x")
    }

    @Test func unreadableMeasureDaysWarn() {
        let text = """
        \(header)
        week,2026-W48,,,,,,,,,,,,,
        measure,m1,1.1,Menge,,Mo Mx Fr,,Stück,,,,,,,
        """
        let doc = PlanCSV.parse(text)
        #expect(doc.warnings.contains { $0.contains("Tage") && $0.contains("Mo Mx Fr") }, "\(doc.warnings)")
        #expect(doc.measures.first?.days == .everyDay)
    }
}
