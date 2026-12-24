import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 3 (A7): „Wochenbericht senden“ – the second way, no Thalia needed on the other side. The text is
// `ShareReportText.text` of the share's snapshot (only its scope); the PDF is drawn ONLY from
// `ShareReportText.sections(_:)` by the small renderer below – never `PDFExport`'s week PDF, which holds reflections,
// notes, every goal and Apple Health values.

/// „Wochenbericht senden“ for one share and week: the text through the share sheet, and the PDF of the same blocks.
struct ShareReportActions: View {
    enum Style: Equatable {
        /// The screen's one primary action (a report share's page, the invite of a report share).
        case primary
        /// A secondary capsule (a live share's page).
        case secondary
        /// Rows in a Form („Woche abschließen“).
        case row
    }

    let share: OutgoingShare
    let week: WeekKey
    var style: Style = .secondary
    /// Something that changes the report (the week closed) – it is built again.
    var version: String = ""

    @Environment(AppModel.self) private var app
    @State private var text: String?
    @State private var subject = ""
    @State private var pdf: URL?

    private var name: String { ShareTexts.displayName(share.partnerLabel) }

    /// Built again when the share, the week or `version` changes.
    private var buildKey: String {
        "\(share.id)|\(week.string)|\(share.modifiedAt.timeIntervalSince1970)|\(version)"
    }

    var body: some View {
        content
            .task(id: buildKey) { build() }
    }

    /// One view (a Form row holds both links: borderless, so a tap hits only the one touched).
    private var content: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            textLink(title: style == .row ? "Wochenbericht an \(name) senden" : "Wochenbericht senden")
            pdfLink
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func textLink(title: String) -> some View {
        if let text {
            let width: CGFloat? = style == .row ? nil : CGFloat.infinity
            let link = ShareLink(item: text, subject: Text(subject)) {
                Label(title, systemImage: "square.and.arrow.up")
                    .frame(maxWidth: width)
            }
            switch style {
            case .primary:
                link.thaliaPrimaryAction()
            case .secondary:
                link.thaliaSecondaryAction().controlSize(.large)
            case .row:
                link.buttonStyle(.borderless)
            }
        } else {
            ProgressView()
        }
    }

    @ViewBuilder
    private var pdfLink: some View {
        if let pdf {
            let link = ShareLink(item: pdf) {
                Label("Als PDF senden", systemImage: "doc.richtext")
            }
            switch style {
            case .row:
                link.buttonStyle(.borderless)
            case .primary, .secondary:
                link
                    .buttonStyle(.borderless)
                    .font(.rowDetail.weight(.semibold))
                    .tint(Brand.accent)
            }
        }
    }

    /// The snapshot of only the shared scope – the text and the PDF from the same blocks.
    private func build() {
        let snapshot: SharedWeekSnapshot = app.sharing.snapshot(for: share, week: week)
        text = ShareReportText.text(snapshot)
        subject = ShareReportText.subject(snapshot)
        pdf = ShareReportPDF.make(snapshot, shareID: share.id)
    }
}

// MARK: - The PDF

/// A block of the report as the PDF draws it – a section of `ShareReportText.sections(_:)`, or the rest of one that went
/// on to the next page (no heading then).
struct ShareReportPDFBlock: Equatable {
    var kind: ShareReportSection.Kind
    var title: String?
    var lines: [String]
}

/// The week report as an A4 PDF – only `ShareReportText.sections(_:)`, nothing else of the week.
@MainActor
enum ShareReportPDF {
    static let pageSize = CGSize(width: 595, height: 842)
    static let margin: CGFloat = 44
    /// Lines of 10.5 pt a page holds (headings count one, the gap between blocks one).
    static let lineBudget = 50
    /// Characters a line holds before it wraps.
    static let lineLength = 88

    /// The PDF in a fresh folder of its own share in the temporary folder
    /// (`Wochenbericht/<share>/<new id>/Wochenbericht-2026-W52.pdf`): two shares never write the same file – a „Als PDF
    /// senden“ never sends another person's report. Folders of that share older than a day are cleared. Nil when it can't
    /// be written.
    static func make(_ snapshot: SharedWeekSnapshot, shareID: String) -> URL? {
        let pages: [[ShareReportPDFBlock]] = paginate(ShareReportText.sections(snapshot))
        guard let folder: URL = freshFolder(shareID: shareID) else { return nil }
        let url: URL = folder.appendingPathComponent("Wochenbericht-\(snapshot.week.string).pdf")
        var box = CGRect(origin: .zero, size: pageSize)
        guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { return nil }
        for (index, blocks) in pages.enumerated() {
            let page = ShareReportPDFPage(blocks: blocks, number: index + 1, total: pages.count)
                .frame(width: pageSize.width, height: pageSize.height)
                .environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: page)
            renderer.render { (_: CGSize, draw: (CGContext) -> Void) in
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        return url
    }

    /// A new, empty folder for one PDF of `shareID`; older ones of that share (a day and more) go.
    static func freshFolder(shareID: String, now: Date = Date()) -> URL? {
        let manager = FileManager.default
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        let safeID: String = String(shareID.filter { (character: Character) -> Bool in allowed.contains(character) }.prefix(64))
        let shareFolder: URL = manager.temporaryDirectory.appendingPathComponent("Wochenbericht", isDirectory: true)
            .appendingPathComponent(safeID.isEmpty ? "share" : safeID, isDirectory: true)
        if let old = try? manager.contentsOfDirectory(at: shareFolder, includingPropertiesForKeys: [.creationDateKey]) {
            for item in old {
                let created: Date? = (try? item.resourceValues(forKeys: [.creationDateKey]))?.creationDate
                if let created, now.timeIntervalSince(created) > 86_400 { try? manager.removeItem(at: item) }
            }
        }
        let folder: URL = shareFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        return folder
    }

    /// How many lines a line of text takes.
    static func weight(_ line: String) -> Int {
        max(1, (line.count + lineLength - 1) / lineLength)
    }

    /// The sections on pages: a block that doesn't fit goes to the next page; one longer than a page is split there.
    static func paginate(_ sections: [ShareReportSection]) -> [[ShareReportPDFBlock]] {
        var pages: [[ShareReportPDFBlock]] = []
        var page: [ShareReportPDFBlock] = []
        var used = 0
        for section in sections {
            var title: String? = section.title
            var lines: [String] = section.body
            var done = false
            while !done {
                let cost: Int = 1 + (title == nil ? 0 : 1) + lines.map(weight).reduce(0, +)
                if used + cost <= lineBudget {
                    page.append(ShareReportPDFBlock(kind: section.kind, title: title, lines: lines))
                    used += cost
                    done = true
                } else if used > 0 && cost <= lineBudget {
                    pages.append(page)
                    page = []
                    used = 0
                } else {
                    // Longer than what is left: as many lines as fit here, the rest on the next page.
                    var taken: [String] = []
                    var room: Int = lineBudget - used - 1 - (title == nil ? 0 : 1)
                    while let first = lines.first, weight(first) <= room {
                        taken.append(first)
                        room -= weight(first)
                        lines.removeFirst()
                    }
                    if taken.isEmpty && used > 0 {
                        // Not even one line fits under the heading here: the block starts on the next page.
                        pages.append(page)
                        page = []
                        used = 0
                        continue
                    }
                    if taken.isEmpty, let first = lines.first {
                        // One line longer than a page: it goes on a page of its own.
                        taken.append(first)
                        lines.removeFirst()
                    }
                    page.append(ShareReportPDFBlock(kind: section.kind, title: title, lines: taken))
                    pages.append(page)
                    page = []
                    used = 0
                    title = nil
                    done = lines.isEmpty
                }
            }
        }
        if !page.isEmpty { pages.append(page) }
        return pages.isEmpty ? [[]] : pages
    }
}

/// One A4 page of the week report: its blocks, "Seite 1 von 2" at the foot. Always light, black on white.
struct ShareReportPDFPage: View {
    let blocks: [ShareReportPDFBlock]
    let number: Int
    let total: Int

    private static let ink = Color(white: 0.1)
    private static let grey = Color(white: 0.42)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(blocks.indices, id: \.self) { (index: Int) in
                    block(blocks[index])
                }
            }
            Spacer(minLength: 0)
            HStack {
                Text(ShareReportText.footer)
                Spacer()
                Text("Seite \(number) von \(total)")
            }
            .font(.system(size: 8))
            .foregroundStyle(ShareReportPDFPage.grey)
        }
        .padding(ShareReportPDF.margin)
        .frame(width: ShareReportPDF.pageSize.width, height: ShareReportPDF.pageSize.height, alignment: .topLeading)
        .background(Color.white)
    }

    private func block(_ block: ShareReportPDFBlock) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let title = block.title {
                Text(title)
                    .font(titleFont(block.kind))
                    .foregroundStyle(ShareReportPDFPage.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(block.lines.indices, id: \.self) { (index: Int) in
                Text(block.lines[index])
                    .font(.system(size: 10.5))
                    .foregroundStyle(block.kind == .head ? ShareReportPDFPage.grey : ShareReportPDFPage.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func titleFont(_ kind: ShareReportSection.Kind) -> Font {
        switch kind {
        case .head: return .system(size: 18, weight: .bold)
        case .goal: return .system(size: 13, weight: .bold)
        case .footer: return .system(size: 9)
        default: return .system(size: 11, weight: .semibold)
        }
    }
}
