import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import PDFKit
import BinisoftKit
import ThaliaCore

// v12 (TASKS-v12 §1.1.4, §1.4.6): Einstellungen → Jahresziele → „Planbasis“ – the lasting groundwork for planning
// (rules, appointments, progressions, notes) and the period rules. „Prompt kopieren“ takes the sections of the
// target week by itself (section B) and the rules' status (section E). Pasted text and files become drafts the owner
// checks – nothing is applied silently. The contents are the owner's data; the texts here stay general.

/// What the Planbasis page opens on top.
enum PlanBasisSheet: Identifiable {
    /// A section to edit – a new one, or a draft from pasted text or a file (`source` says where it came from).
    case entry(PlanBasisEntry, isNew: Bool, source: String?)
    /// A period rule (nil: a new one).
    case rule(PeriodRule?)
    /// "Vorschau im Prompt".
    case preview
    /// "Änderungsprotokoll".
    case log(PlanBasisLog)
    /// A PDF's pages to choose from.
    case pdf(PlanBasisPDF)

    var id: String {
        switch self {
        case .entry(let entry, _, _): "entry-" + entry.id
        case .rule(let rule): "rule-" + (rule?.id ?? "new")
        case .preview: "preview"
        case .log: "log"
        case .pdf(let pdf): "pdf-" + pdf.id.uuidString
        }
    }
}

/// The Planbasis page (also inside "Prompt kopieren" and as a sheet of its own: the tour, `-DemoScreen plan-basis`).
struct PlanBasisView: View {
    @Environment(AppModel.self) private var app
    /// `plan.basis.` and `plan.rule.` – live, so another device's change shows up by itself.
    @Query private var records: [AppSetting]
    @State private var sheet: PlanBasisSheet?
    @State private var importsFile = false
    @State private var problem: String?
    /// The rules' status, computed when a rule, the day or the data changes – never in the body.
    @State private var lines: [String: PeriodRuleLine] = [:]
    @State private var categoryTitles: [String: String] = [:]

    init() {
        let prefix = PlanBasisPage.prefix
        _records = Query(filter: #Predicate<AppSetting> { $0.key.starts(with: prefix) })
    }

    var body: some View {
        let stored: [StoredSetting] = records.map(\.stored)
        let entries: [PlanBasisEntry] = PlanBasisPage.entries(stored)
        let rules: [PeriodRule] = PlanBasisPage.rules(stored)
        let log: PlanBasisLog = PlanBasisPage.log(stored)
        Form {
            headerSection(log)
            if let problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.rowDetail)
                        .foregroundStyle(StatusTint(kind: .behind).color)
                }
            }
            ForEach(PlanBasisEntry.Kind.allCases, id: \.self) { kind in
                kindSection(kind, entries: PlanBasisPage.entries(entries, kind: kind))
            }
            rulesSection(rules)
            toolsSection(log, hasEntries: !entries.isEmpty)
        }
        .formStyle(.grouped)
        .navigationTitle("Planbasis")
        .inlineNavigationTitle()
        .toolbar {
            // v18: adding sits at the top, not after every entry.
            ToolbarItem(placement: .primaryAction) {
                addMenu
            }
        }
        .sheet(item: $sheet) { shown in
            PlanBasisSheetContent(sheet: shown) { next in sheet = next }
                .thaliaLocalSheet(app)
        }
        .fileImporter(isPresented: $importsFile, allowedContentTypes: PlanBasisFile.types) { result in
            readFile(result)
        }
        .task(id: PlanBasisPage.statusKey(rules, today: app.today, tick: app.syncTick)) {
            refreshStatus(rules)
        }
    }

    // MARK: Sections

    private func headerSection(_ log: PlanBasisLog) -> some View {
        Section {
            Text(log.headline())
                .font(.cardTitle)
                .monospacedDigit()
        } footer: {
            // v13 (S1): the intro and its footnote as one line, both whole on "Mehr".
            InfoNote("Was für die Planung dauerhaft gilt, einmal hinterlegen.",
                     detail: "Was für die Planung dauerhaft gilt, einmal hinterlegen: Regeln, Termine, Progressionen, Hinweise. „Prompt kopieren“ nimmt die Abschnitte der geplanten Woche von selbst mit – dein Wochentext bleibt kurz. Ohne Datum gilt ein Abschnitt immer. Die Planbasis ändert keinen Plan und keine Wertung; eine einmalige Ausnahme gehört in den Wochentext.")
        }
    }

    @ViewBuilder
    private func kindSection(_ kind: PlanBasisEntry.Kind, entries: [PlanBasisEntry]) -> some View {
        if !entries.isEmpty {
            Section {
                ForEach(entries, id: \.id) { entry in
                    Button {
                        sheet = .entry(entry, isNew: false, source: nil)
                    } label: {
                        PlanBasisEntryRow(entry: entry, week: app.today.week)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Löschen", systemImage: "trash") { delete(entry) }
                            .tint(.red)
                    }
                    .contextMenu {
                        Button("Löschen", systemImage: "trash", role: .destructive) { delete(entry) }
                    }
                }
            } header: {
                SectionHeader(PlanBasisPage.sectionTitle(kind), trailing: "\(entries.count)")
            }
        }
    }

    private func rulesSection(_ rules: [PeriodRule]) -> some View {
        Section {
            ForEach(rules, id: \.id) { rule in
                Button {
                    sheet = .rule(rule)
                } label: {
                    PeriodRuleRow(rule: rule, line: lines[rule.id], categoryTitle: categoryTitles[rule.categoryKey] ?? "")
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Löschen", systemImage: "trash") { delete(rule) }
                        .tint(.red)
                }
                .contextMenu {
                    Button("Löschen", systemImage: "trash", role: .destructive) { delete(rule) }
                }
            }
            if rules.isEmpty {
                // v18: with rules the toolbar's + adds one; without, the empty section offers it itself.
                Button("Regel hinzufügen", systemImage: "plus") { sheet = .rule(nil) }
            }
        } header: {
            SectionHeader("Zeitraum-Regeln")
        } footer: {
            InfoNote("Ein bestätigter Verstoß setzt die Zeitraum-Wertung auf 0.",
                     detail: "Für einen Zeitraum wie ein Quartal: Ein bestätigter Verstoß – ein Messwert über der Schwelle oder ✗ am Punkt – setzt die Zeitraum-Wertung der Kategorie auf 0. Fehlende Angaben sind kein Verstoß. Tages- und Wochennoten bleiben.")
        }
    }

    /// v18: the toolbar's + – a section, a period rule, a file.
    private var addMenu: some View {
        Menu {
            Button("Abschnitt hinzufügen", systemImage: "text.badge.plus", action: addEntry)
            Button("Regel hinzufügen", systemImage: "calendar.badge.plus") { sheet = .rule(nil) }
            Button("Aus Datei übernehmen…", systemImage: "doc.badge.plus", action: chooseFile)
        } label: {
            Label("Hinzufügen", systemImage: "plus")
        }
        .help("Abschnitt, Regel oder Datei hinzufügen")
    }

    private func toolsSection(_ log: PlanBasisLog, hasEntries: Bool) -> some View {
        Section {
            if !hasEntries {
                // v18: the first section also from here; later the toolbar's + adds one.
                Button("Abschnitt hinzufügen", systemImage: "plus", action: addEntry)
            }
            // v18: the system's paste button – no question about the clipboard; the text becomes a draft.
            PasteButton(payloadType: String.self) { strings in
                let pasted: String = strings.joined(separator: "\n")
                Task { @MainActor in
                    takePasted(pasted)
                }
            }
            .labelStyle(.titleAndIcon)
            Button("Aus Datei übernehmen…", systemImage: "doc.badge.plus", action: chooseFile)
            Button("Vorschau im Prompt", systemImage: "eye") { sheet = .preview }
            Button("Änderungsprotokoll", systemImage: "clock.arrow.circlepath") { sheet = .log(log) }
        } header: {
            SectionHeader("Hinzufügen und prüfen")
        } footer: {
            InfoNote("Eingefügtes wird ein Entwurf – nichts gilt von selbst.",
                     detail: "Eingefügter Text und Dateien (Text, Markdown, PDF) werden zu einem Entwurf, den du prüfst und sicherst – übernommen wird nichts von selbst.")
        }
    }

    // MARK: Actions

    private func delete(_ entry: PlanBasisEntry) {
        let change: RecordChange = app.store.trash(entry)
        RecordToast.show(app, "„\(PlanBasisPage.title(entry))“ gelöscht", symbol: "trash.fill", change: change)
    }

    private func delete(_ rule: PeriodRule) {
        let change: RecordChange = app.store.trash(rule)
        RecordToast.show(app, "„\(PlanBasisPage.title(rule))“ gelöscht", symbol: "trash.fill", change: change)
    }

    private func addEntry() {
        sheet = .entry(app.store.newPlanBasisEntry(), isNew: true, source: nil)
    }

    private func chooseFile() {
        problem = nil
        importsFile = true
    }

    /// v18: pasted text (the system's paste button) as a draft.
    private func takePasted(_ text: String) {
        problem = nil
        let order: Int = app.store.nextPlanBasisOrder()
        guard let draft = PlanBasisDraft.entry(from: text, order: order) else {
            problem = "Der eingefügte Text ist leer."
            return
        }
        sheet = .entry(draft, isNew: true, source: "Aus der Zwischenablage")
    }

    /// "Aus Datei übernehmen…": a text becomes a draft at once; a PDF with several pages asks which pages first.
    private func readFile(_ result: Result<URL, Error>) {
        problem = nil
        let read: PlanBasisFile.Read = PlanBasisFile.read(result)
        switch read {
        case .failed(let message):
            problem = message
        case .text(let name, let text):
            let order: Int = app.store.nextPlanBasisOrder()
            guard let draft = PlanBasisDraft.entry(from: text, order: order) else {
                problem = "\(name) enthält keinen Text."
                return
            }
            sheet = .entry(draft, isNew: true, source: "Aus \u{201E}\(name)\u{201C}")
        case .pdf(let pdf):
            if pdf.pages.count == 1 {
                takePDF(pdf, first: 1, last: 1)
            } else {
                sheet = .pdf(pdf)
            }
        }
    }

    private func takePDF(_ pdf: PlanBasisPDF, first: Int, last: Int) {
        let order: Int = app.store.nextPlanBasisOrder()
        guard let draft = PlanBasisDraft.entry(from: pdf.text(first: first, last: last), order: order) else {
            problem = PlanBasisFile.emptyPDF(pdf.name)
            return
        }
        sheet = .entry(draft, isNew: true, source: PlanBasisFile.pdfSource(pdf.name, first: first, last: last))
    }

    private func refreshStatus(_ rules: [PeriodRule]) {
        let store: TrackerStore = app.store
        var byID: [String: PeriodRuleLine] = [:]
        for line in store.periodRuleLines(rules, today: app.today) { byID[line.id] = line }
        lines = byID
        categoryTitles = store.categoryTitles()
    }
}

/// The page's helpers – plain functions, so the body stays small for the type checker.
enum PlanBasisPage {
    /// `plan.basis.` and `plan.rule.` share it.
    static let prefix = "plan."

    static func entries(_ settings: [StoredSetting]) -> [PlanBasisEntry] {
        PlanBasis.live(SettingRecords.decode(PlanBasisEntry.self, from: settings))
    }

    /// The sections of one kind: appointments by day, the others in their order.
    static func entries(_ all: [PlanBasisEntry], kind: PlanBasisEntry.Kind) -> [PlanBasisEntry] {
        let own: [PlanBasisEntry] = all.filter { $0.kind == kind }
        guard kind == .appointment else { return own }
        return own.sorted { a, b in (a.start ?? DayKey(ordinal: 0), a.order) < (b.start ?? DayKey(ordinal: 0), b.order) }
    }

    static func rules(_ settings: [StoredSetting]) -> [PeriodRule] {
        SettingRecords.decode(PeriodRule.self, from: settings).filter { $0.deletedAt == nil }
            .sorted { a, b in (a.start, a.title.lowercased(), a.id) < (b.start, b.title.lowercased(), b.id) }
    }

    static func log(_ settings: [StoredSetting]) -> PlanBasisLog {
        TrackerStore.planBasisLog(settings.filter { $0.key == SettingKeys.planBasisLog }.map(\.value))
    }

    /// "Regeln", "Termine", "Progression", "Hinweise".
    static func sectionTitle(_ kind: PlanBasisEntry.Kind) -> String {
        switch kind {
        case .rule: "Regeln"
        case .appointment: "Termine"
        case .progression: "Progression"
        case .note: "Hinweise"
        }
    }

    static func title(_ entry: PlanBasisEntry) -> String {
        let trimmed: String = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Ohne Titel" : trimmed
    }

    static func title(_ rule: PeriodRule) -> String {
        let trimmed: String = rule.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Zeitraum-Regel" : trimmed
    }

    /// "gilt immer", "ab 15.01.2027 · Woche 3 von 13 dieses Zeitraums".
    static func rangeLine(_ entry: PlanBasisEntry, week: WeekKey) -> String {
        var parts: [String] = [entry.isAlways ? "gilt immer" : entry.rangeText]
        if let progression = entry.progressionText(week) { parts.append(progression) }
        return parts.joined(separator: " · ")
    }

    /// The text's first non-empty line.
    static func firstLine(_ text: String) -> String {
        let line: Substring? = text.split(separator: "\n", omittingEmptySubsequences: true).first
        return line.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
    }

    /// What the rules' status depends on: the rules as stored, the day, the last sync.
    static func statusKey(_ rules: [PeriodRule], today: DayKey, tick: Int) -> String {
        rules.map(\.settingValue).joined(separator: "|") + "|\(today.string)|\(tick)"
    }
}

// MARK: Rows

/// A section: title, range, the text's first line.
struct PlanBasisEntryRow: View {
    let entry: PlanBasisEntry
    let week: WeekKey

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(PlanBasisPage.title(entry))
                .foregroundStyle(.primary)
            Text(PlanBasisPage.rangeLine(entry, week: week))
                .font(.rowMeta)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if !firstLine.isEmpty {
                Text(firstLine)
                    .font(.rowMeta)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private var firstLine: String { PlanBasisPage.firstLine(entry.text) }
}

/// A period rule: title with its badge, category and range, trigger, live status.
struct PeriodRuleRow: View {
    let rule: PeriodRule
    let line: PeriodRuleLine?
    let categoryTitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(PlanBasisPage.title(rule))
                    .foregroundStyle(.primary)
                Spacer(minLength: 6)
                if let line {
                    PeriodRuleBadge(status: line.status)
                }
            }
            Text(detail)
                .font(.rowMeta)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Text(rule.triggerText)
                .font(.rowMeta)
                .foregroundStyle(.secondary)
            if let line {
                Text(line.status.summary)
                    .font(.rowMeta)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    /// "1.3 Kategorie · 01.01.–31.03.2027"
    private var detail: String {
        let category: String = [rule.categoryKey, categoryTitle].filter { !$0.isEmpty }.joined(separator: " ")
        return [category, rule.rangeText].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// §1.4.5: "Regel ausgelöst" red, "läuft · ohne Verstoß" in the accent, "beendet · ohne Verstoß" green, grey before
/// the range begins.
struct PeriodRuleBadge: View {
    let status: PeriodRuleStatus

    var body: some View {
        // v12 (A7): the one status pill.
        StatusPill(status.badge, tint: StatusTint(kind: PeriodRuleBadge.kind(status)))
            .fixedSize()
    }

    static func kind(_ status: PeriodRuleStatus) -> StatusTint.Kind {
        if status.isTriggered { return .missed }
        if !status.hasStarted { return .noValue }
        return status.isOver ? .reached : .onPlan
    }
}

// MARK: Sheets

struct PlanBasisSheetContent: View {
    let sheet: PlanBasisSheet
    /// Shows another sheet in its place (a PDF's pages → the draft).
    let show: (PlanBasisSheet?) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        switch sheet {
        case .entry(let entry, let isNew, let source):
            PlanBasisEntryEditor(entry: entry, isNew: isNew, source: source)
        case .rule(let rule):
            PeriodRuleEditor(rule: rule)
        case .preview:
            PlanBasisPreviewSheet()
        case .log(let log):
            PlanBasisLogSheet(log: log)
        case .pdf(let pdf):
            PlanBasisPDFSheet(pdf: pdf) { first, last in
                let order: Int = app.store.nextPlanBasisOrder()
                show(PlanBasisPDFSheet.draftSheet(pdf, first: first, last: last, order: order))
            }
        }
    }
}

/// The Planbasis as a sheet of its own (the tour's card, `-DemoScreen plan-basis`).
struct PlanBasisPageSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PlanBasisView()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton { dismiss() }
                    }
                }
        }
        .thaliaSheetFrame(width: 560, height: 780)
    }
}

// MARK: A section

/// A section: title, kind, optional "Ab" / "Bis", text, order. A draft from pasted text or a file says where it came
/// from; it is only saved with "Sichern".
struct PlanBasisEntryEditor: View {
    let original: PlanBasisEntry
    let isNew: Bool
    let source: String?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var kind: PlanBasisEntry.Kind
    @State private var hasFrom: Bool
    @State private var from: Date
    @State private var hasTo: Bool
    @State private var to: Date
    @State private var text: String
    @State private var order: Int
    @State private var confirmsDelete = false

    init(entry: PlanBasisEntry, isNew: Bool, source: String?) {
        original = entry
        self.isNew = isNew
        self.source = source
        let today: Date = DayKey.today().startDate()
        _title = State(initialValue: entry.title)
        _kind = State(initialValue: entry.kind)
        _hasFrom = State(initialValue: entry.from != nil)
        _from = State(initialValue: entry.from?.startDate() ?? today)
        _hasTo = State(initialValue: entry.to != nil)
        _to = State(initialValue: entry.to?.startDate() ?? today)
        _text = State(initialValue: entry.text)
        _order = State(initialValue: entry.order)
    }

    /// The section as edited.
    private var edited: PlanBasisEntry {
        var copy: PlanBasisEntry = original
        copy.title = title
        // A kind from a newer build (read as "Hinweis") stays as stored unless another one is chosen.
        if kind != original.kind { copy.kind = kind }
        copy.from = hasFrom ? DayKey(date: from) : nil
        copy.to = hasTo ? DayKey(date: to) : nil
        copy.text = text
        copy.order = order
        return copy
    }

    private var isBlank: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var rangeIsBackwards: Bool { hasFrom && hasTo && DayKey(date: to) < DayKey(date: from) }

    private var canSave: Bool { !isBlank && !rangeIsBackwards }

    private var isDirty: Bool { isNew ? !isBlank : edited != original }

    var body: some View {
        NavigationStack {
            Form {
                if let source {
                    Section {
                        Label("Entwurf · \(source) – bitte prüfen, dann sichern.", systemImage: "doc.text.magnifyingglass")
                            .font(.rowDetail)
                    }
                }
                basicsSection
                rangeSection
                textSection
                if !isNew {
                    Section {
                        Button("Abschnitt löschen", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "Neuer Abschnitt" : "Abschnitt bearbeiten")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: isDirty) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", action: save)
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(!canSave)
                }
            }
            .confirmationDialog(deleteTitle, isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive, action: delete)
            } message: {
                Text("„Zuletzt gelöscht“ holt ihn 30 Tage lang zurück.")
            }
        }
        .unsavedInput(isDirty, in: app)
        .thaliaSheetFrame(width: 560, height: 760)
    }

    private var deleteTitle: String { "„\(PlanBasisPage.title(original))“ löschen?" }

    private var basicsSection: some View {
        Section {
            TextField("Titel (z. B. Sport)", text: $title)
            Picker("Art", selection: $kind) {
                ForEach(PlanBasisEntry.Kind.allCases, id: \.self) { choice in
                    Text(choice.label).tag(choice)
                }
            }
            Stepper("Reihenfolge: \(order)", value: $order, in: 0...999)
        } footer: {
            Text(PlanBasisEntryEditor.kindFooter(kind))
        }
    }

    private var rangeSection: some View {
        Section {
            Toggle(PlanBasisEntryEditor.fromLabel(kind), isOn: $hasFrom)
            if hasFrom {
                DatePicker(PlanBasisEntryEditor.fromLabel(kind), selection: $from, displayedComponents: .date)
                    .thaliaDateLocale()
                    .labelsHidden()
            }
            Toggle(PlanBasisEntryEditor.toLabel(kind), isOn: $hasTo)
            if hasTo {
                DatePicker(PlanBasisEntryEditor.toLabel(kind), selection: $to, displayedComponents: .date)
                    .thaliaDateLocale()
                    .labelsHidden()
            }
            if rangeIsBackwards {
                Label("Das Ende liegt vor dem Beginn.", systemImage: "exclamationmark.triangle")
                    .font(.rowMeta)
                    .foregroundStyle(StatusTint(kind: .behind).color)
            }
        } header: {
            Text("Zeitraum")
        } footer: {
            Text(rangeFooter)
        }
    }

    /// "ChatGPT", "Claude" – "der Chat-App" for an own app without a name.
    private var chatName: String {
        let chat: ChatApp = app.store.chatApp
        return chat.isUnnamed ? "der Chat-App" : chat.name
    }

    private var textSection: some View {
        Section {
            TextEditor(text: $text)
                .font(.rowTitle)
                .frame(minHeight: 200)
        } header: {
            Text("Text")
        } footer: {
            // Kv12 wave 2: the chat app of the tracking profile (legacy ChatGPT, as before).
            Text("Wie du es \(chatName) sagen würdest – Listen mit „-“ gehen gut. So steht es im Prompt.")
        }
    }

    /// "gilt immer" or the range as it stands; a progression's week now.
    private var rangeFooter: String {
        let shown: PlanBasisEntry = edited
        if shown.isAlways { return "Ohne Datum gilt der Abschnitt immer." }
        return "Gilt: " + PlanBasisPage.rangeLine(shown, week: app.today.week) + ". Im Prompt steht er für jede Woche, die der Zeitraum berührt."
    }

    static func fromLabel(_ kind: PlanBasisEntry.Kind) -> String { kind == .appointment ? "Am" : "Ab" }

    static func toLabel(_ kind: PlanBasisEntry.Kind) -> String { kind == .appointment ? "Bis (mehrtägig)" : "Bis" }

    static func kindFooter(_ kind: PlanBasisEntry.Kind) -> String {
        switch kind {
        case .rule: "Eine Regel gilt dauerhaft oder in ihrem Zeitraum."
        case .appointment: "Ein Termin ist ein Stichtag: „Am“ setzen. Er steht auch unter „Demnächst“, sechs Wochen vorher."
        case .progression: "Eine Progression steigt über ihren Zeitraum – im Prompt steht dazu „Woche 3 von 13“."
        case .note: "Ein Hinweis ist alles andere, was die Planung wissen soll."
        }
    }

    private func save() {
        guard canSave else { return }
        let change: RecordChange = app.store.savePlanBasisEntry(edited)
        let message: String = isNew ? "Abschnitt angelegt" : "Abschnitt gesichert"
        RecordToast.show(app, message, symbol: "doc.text", change: change)
        dismiss()
    }

    private func delete() {
        let change: RecordChange = app.store.trash(original)
        RecordToast.show(app, "„\(PlanBasisPage.title(original))“ gelöscht", symbol: "trash.fill", change: change)
        dismiss()
    }
}

// MARK: A period rule

/// A period rule (§1.4.6): title, category (from the current structure), range, trigger – a measure of that category
/// with a threshold and/or an item of it with ✗ – and a note.
struct PeriodRuleEditor: View {
    let rule: PeriodRule?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var categoryKey: String
    @State private var from: Date
    @State private var to: Date
    /// "" = no measure.
    @State private var measureCode: String
    @State private var threshold: String
    /// "" = no item.
    @State private var itemCode: String
    @State private var note: String
    @State private var confirmsDelete = false
    @State private var categories: [CategoryRecord] = []
    @State private var measures: [MeasureRecord] = []
    @State private var items: [ItemRecord] = []
    @State private var loaded = false
    @State private var line: PeriodRuleLine?

    init(rule: PeriodRule?) {
        self.rule = rule
        let quarter: (DayKey, DayKey) = PeriodRuleEditor.quarter(of: DayKey.today())
        _title = State(initialValue: rule?.title ?? "")
        _categoryKey = State(initialValue: rule?.categoryKey ?? "")
        _from = State(initialValue: (rule?.start ?? quarter.0).startDate())
        _to = State(initialValue: (rule?.end ?? quarter.1).startDate())
        _measureCode = State(initialValue: rule?.measureCode ?? "")
        _threshold = State(initialValue: rule?.threshold ?? PeriodRule.defaultThreshold)
        _itemCode = State(initialValue: rule?.itemCode ?? "")
        _note = State(initialValue: rule?.note ?? "")
    }

    /// The quarter `day` lies in (1.1.–31.3. …).
    static func quarter(of day: DayKey) -> (DayKey, DayKey) {
        let firstMonth: Int = ((day.month - 1) / 3) * 3 + 1
        let start = DayKey(year: day.year, month: firstMonth, day: 1)
        let next: DayKey = firstMonth == 10 ? DayKey(year: day.year + 1, month: 1, day: 1) : DayKey(year: day.year, month: firstMonth + 3, day: 1)
        return (start, next.adding(days: -1))
    }

    private var categoryMeasures: [MeasureRecord] { measures.filter { $0.categoryKey == categoryKey } }

    private var categoryItems: [ItemRecord] { items.filter { $0.categoryKey == categoryKey } }

    private var thresholdIsValid: Bool { measureCode.isEmpty || Target.parse(threshold) != nil }

    private var rangeIsBackwards: Bool { DayKey(date: to) < DayKey(date: from) }

    private var canSave: Bool {
        !categoryKey.isEmpty && (!measureCode.isEmpty || !itemCode.isEmpty) && thresholdIsValid && !rangeIsBackwards
    }

    /// The rule as edited.
    private var edited: PeriodRule {
        var copy: PeriodRule = rule ?? PeriodRule(title: "", categoryKey: "", from: DayKey(date: from), to: DayKey(date: to))
        copy.title = title
        copy.categoryKey = categoryKey
        copy.from = DayKey(date: from)
        copy.to = DayKey(date: to)
        copy.measureCode = measureCode.isEmpty ? nil : measureCode
        copy.threshold = threshold.trimmingCharacters(in: .whitespaces)
        copy.itemCode = itemCode.isEmpty ? nil : itemCode
        copy.note = note
        return copy
    }

    private var isDirty: Bool {
        guard let rule else { return !categoryKey.isEmpty || !title.isEmpty }
        return edited != rule
    }

    var body: some View {
        NavigationStack {
            Form {
                if let line {
                    statusSection(line)
                }
                basicsSection
                triggerSection
                Section {
                    TextField("Beschreibung (optional)", text: $note, axis: .vertical)
                        .lineLimit(2...6)
                }
                if rule != nil {
                    Section {
                        Button("Regel löschen", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(rule == nil ? "Neue Zeitraum-Regel" : "Zeitraum-Regel")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: isDirty) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", action: save)
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(!canSave)
                }
            }
            .confirmationDialog(deleteTitle, isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive, action: delete)
            } message: {
                Text("„Zuletzt gelöscht“ holt sie 30 Tage lang zurück.")
            }
            .onAppear(perform: load)
            .onChange(of: categoryKey) { _, _ in keepChoices() }
        }
        .unsavedInput(isDirty, in: app)
        .thaliaSheetFrame(width: 560, height: 760)
    }

    private var deleteTitle: String { "„\(PlanBasisPage.title(edited))“ löschen?" }

    private func statusSection(_ line: PeriodRuleLine) -> some View {
        Section {
            HStack {
                PeriodRuleBadge(status: line.status)
                Spacer(minLength: 6)
                Text(line.score.text)
                    .font(.metricInline)
                    .monospacedDigit()
            }
            Text(line.status.summary)
                .font(.rowDetail)
                .monospacedDigit()
        } header: {
            SectionHeader("Stand heute")
        } footer: {
            InfoNote("Bis heute berechnet – eine Korrektur wirkt sofort.",
                     detail: "Berechnet aus allen Tagen des Zeitraums bis heute, nie gespeichert: Eine Korrektur hebt den Status sofort auf. Die Zahl rechts ist die Zeitraum-Wertung (Ø der abgeschlossenen Wochen).")
        }
    }

    private var basicsSection: some View {
        Section {
            TextField("Titel (z. B. Quartal ohne …)", text: $title)
            Picker("Kategorie", selection: $categoryKey) {
                if categoryKey.isEmpty { Text("Bitte wählen").tag("") }
                ForEach(categoryChoices, id: \.key) { category in
                    Text(PeriodRuleEditor.categoryLabel(category)).tag(category.key)
                }
            }
            DatePicker("Von", selection: $from, displayedComponents: .date)
                .thaliaDateLocale()
            DatePicker("Bis", selection: $to, displayedComponents: .date)
                .thaliaDateLocale()
            if rangeIsBackwards {
                Label("Das Ende liegt vor dem Beginn.", systemImage: "exclamationmark.triangle")
                    .font(.rowMeta)
                    .foregroundStyle(StatusTint(kind: .behind).color)
            }
        } footer: {
            Text("Tage vor „Von“ zählen nie. Die Regel wirkt nur auf die Zeitraum-Wertung der Kategorie.")
        }
    }

    private var triggerSection: some View {
        Section {
            Picker("Messwert", selection: $measureCode) {
                Text("keiner").tag("")
                ForEach(measureChoices, id: \.code) { measure in
                    Text(measure.title).tag(measure.code)
                }
            }
            if !measureCode.isEmpty {
                TextField("Schwelle (z. B. > 0)", text: $threshold)
                if !thresholdIsValid {
                    Label("Schwelle wie „> 0“ oder „>= 2“ eingeben.", systemImage: "exclamationmark.triangle")
                        .font(.rowMeta)
                        .foregroundStyle(StatusTint(kind: .behind).color)
                }
            }
            Picker("Punkt mit ✗", selection: $itemCode) {
                Text("keiner").tag("")
                ForEach(itemChoices, id: \.code) { item in
                    Text(item.title).tag(item.code)
                }
            }
        } header: {
            Text("Auslöser")
        } footer: {
            Text(triggerFooter)
        }
    }

    private var triggerFooter: String {
        if categoryKey.isEmpty { return "Zuerst die Kategorie wählen – zur Wahl stehen ihre Messwerte und Punkte." }
        return "Ein Tag mit einem Wert über der Schwelle („bestätigter Konsum“) oder mit ✗ am Punkt („bestätigter Verstoß“) löst die Regel aus. Kein Wert, ein leerer Punkt oder ein ausgelassener Hilfspunkt sind kein Verstoß."
    }

    // MARK: Choices

    private var categoryChoices: [CategoryRecord] {
        var list: [CategoryRecord] = categories
        if !categoryKey.isEmpty, !list.contains(where: { $0.key == categoryKey }) {
            list.append(CategoryRecord(key: categoryKey, goalKey: "", title: ""))
        }
        return list
    }

    /// The category's measures; a stored code that isn't planned now stays choosable.
    private var measureChoices: [MeasureRecord] {
        var list: [MeasureRecord] = categoryMeasures
        if !measureCode.isEmpty, !list.contains(where: { $0.code == measureCode }) {
            list.append(MeasureRecord(week: app.today.week, code: measureCode, categoryKey: categoryKey, title: measureCode))
        }
        return list
    }

    /// The category's items; a stored code that isn't planned now stays choosable.
    private var itemChoices: [ItemRecord] {
        var list: [ItemRecord] = categoryItems
        if !itemCode.isEmpty, !list.contains(where: { $0.code == itemCode }) {
            list.append(ItemRecord(week: app.today.week, code: itemCode, categoryKey: categoryKey, title: itemCode))
        }
        return list
    }

    /// "1.3 Kategorie"
    static func categoryLabel(_ category: CategoryRecord) -> String {
        category.title.isEmpty ? category.key : "\(category.key) \(category.title)"
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let store: TrackerStore = app.store
        let week: WeekKey = app.today.week
        categories = Array(store.liveCategories().latest(by: \.key, modified: \.modifiedAt).values.map(\.record)).sortedByKey()
        measures = store.latestMeasureRecords(through: week)
        items = store.latestItemRecords(through: week)
        if let rule {
            line = store.periodRuleLines([rule], today: app.today).first
        }
    }

    /// Another category: a measure or item of the old one goes.
    private func keepChoices() {
        guard loaded else { return }
        if !measureCode.isEmpty, !categoryMeasures.contains(where: { $0.code == measureCode }) { measureCode = "" }
        if !itemCode.isEmpty, !categoryItems.contains(where: { $0.code == itemCode }) { itemCode = "" }
    }

    private func save() {
        guard canSave else { return }
        let change: RecordChange = app.store.savePeriodRule(edited)
        RecordToast.show(app, rule == nil ? "Regel angelegt" : "Regel gesichert", symbol: "calendar.badge.exclamationmark", change: change)
        dismiss()
    }

    private func delete() {
        guard let rule else { return }
        let change: RecordChange = app.store.trash(rule)
        RecordToast.show(app, "„\(PlanBasisPage.title(rule))“ gelöscht", symbol: "trash.fill", change: change)
        dismiss()
    }
}

// MARK: Preview and log

/// "Vorschau im Prompt": section B for a chosen week, exactly as "Prompt kopieren" writes it.
struct PlanBasisPreviewSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var week: WeekKey = DayKey.today().week
    @State private var text = ""
    @State private var copied = false
    @State private var picked = false

    /// v18: the prompt's text, monospaced – 11 pt on the Mac, where `.caption` is 10 pt.
    private static var promptFont: Font {
        #if os(macOS)
        return .system(.subheadline, design: .monospaced)
        #else
        return .system(.caption, design: .monospaced)
        #endif
    }

    /// Last week to twelve weeks ahead, plus the week shown.
    private var weeks: [WeekKey] {
        var list: [WeekKey] = (-1...12).map { app.today.week.adding(weeks: $0) }
        if !list.contains(week) { list.append(week) }
        return list.sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Woche", selection: $week) {
                        ForEach(weeks, id: \.self) { choice in
                            Text("\(choice.longLabel) (\(choice.rangeLabel))").tag(choice)
                        }
                    }
                } footer: {
                    Text("Abschnitt B des Prompts für diese Woche – Abschnitte gelten, wenn ihr Zeitraum die Woche berührt.")
                }
                Section {
                    Text(text)
                        .font(Self.promptFont)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Vorschau im Prompt")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(action: copy) {
                        Label(copied ? "Kopiert" : "Kopieren", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                }
            }
            .onAppear(perform: pickWeek)
            .task(id: week) { render() }
        }
        .thaliaSheetFrame(width: 600, height: 760)
    }

    /// Weekend: next week (the one being planned); during the week: this one.
    private func pickWeek() {
        guard !picked else { return }
        picked = true
        let today: DayKey = app.today
        let weekend: Bool = today.weekday == .saturday || today.weekday == .sunday
        week = weekend ? today.week.adding(weeks: 1) : today.week
    }

    private func render() {
        let heading: String = PlanPrompt.headings(for: week)[1]
        let section: String = app.store.planBasisSection(for: week, today: app.today) ?? PlanPrompt.noBasis
        text = heading + "\n" + section
        copied = false
    }

    private func copy() {
        Clipboard.copy(text)
        copied = true
    }
}

/// "Änderungsprotokoll": the last 100 changes, newest first.
struct PlanBasisLogSheet: View {
    let log: PlanBasisLog
    @Environment(\.dismiss) private var dismiss

    private var lines: [String] { log.entries.reversed().map { $0.line() } }

    var body: some View {
        NavigationStack {
            List {
                if lines.isEmpty {
                    Text("Noch keine Änderungen.")
                        .foregroundStyle(.secondary)
                }
                ForEach(lines.indices, id: \.self) { index in
                    Text(lines[index])
                        .font(.rowDetail)
                        .monospacedDigit()
                }
            }
            .navigationTitle("Änderungsprotokoll")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { dismiss() }
                }
            }
        }
        .thaliaSheetFrame(width: 520, height: 640)
    }
}

// MARK: Files and PDFs

/// A PDF read for the plan basis: its name and the text of each page.
struct PlanBasisPDF {
    let id = UUID()
    let name: String
    let pages: [String]

    /// The pages `first`…`last` (1-based), joined by an empty line.
    func text(first: Int, last: Int) -> String {
        guard !pages.isEmpty else { return "" }
        let lower: Int = max(1, min(first, pages.count))
        let upper: Int = max(lower, min(last, pages.count))
        return pages[(lower - 1)...(upper - 1)].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

/// "Aus Datei übernehmen…": text, Markdown or PDF, read on this device.
enum PlanBasisFile {
    /// Text and Markdown (plain text) and PDF.
    static let types: [UTType] = [.plainText, .utf8PlainText, .pdf]

    enum Read {
        case text(name: String, text: String)
        case pdf(PlanBasisPDF)
        case failed(String)
    }

    static func read(_ result: Result<URL, Error>) -> Read {
        switch result {
        case .failure(let error):
            return .failed(error.localizedDescription)
        case .success(let url):
            let scoped: Bool = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let name: String = url.lastPathComponent
            guard let data = try? Data(contentsOf: url) else {
                AppLog.warning("Plan basis file not readable", category: "import")
                return .failed("\(name) ließ sich nicht lesen.")
            }
            AppLog.info("Plan basis file read (\(data.count) bytes)", category: "import")
            if url.pathExtension.lowercased() == "pdf" || data.starts(with: [0x25, 0x50, 0x44, 0x46]) {
                return pdf(data, name: name)
            }
            return .text(name: name, text: PlanCSV.decodeFile(data))
        }
    }

    /// The text of every page (PDFKit); scanned pages have none.
    static func pdf(_ data: Data, name: String) -> Read {
        guard let document = PDFDocument(data: data) else { return .failed("\(name) ist kein lesbares PDF.") }
        let count: Int = document.pageCount
        guard count > 0 else { return .failed(emptyPDF(name)) }
        let pages: [String] = (0..<count).map { index in document.page(at: index)?.string ?? "" }
        guard pages.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return .failed(emptyPDF(name)) }
        return .pdf(PlanBasisPDF(name: name, pages: pages))
    }

    static func emptyPDF(_ name: String) -> String {
        "\(name) enthält keinen lesbaren Text – gescannte Seiten kann Thalia nicht lesen."
    }

    /// "Aus „Plan.pdf“, Seiten 2–5"
    static func pdfSource(_ name: String, first: Int, last: Int) -> String {
        let pages: String = first == last ? "Seite \(first)" : "Seiten \(first)–\(last)"
        return "Aus \u{201E}\(name)\u{201C}, \(pages)"
    }
}

/// A PDF's pages: "Von Seite" / "Bis Seite" (e.g. without a cover page), a preview, then the draft.
struct PlanBasisPDFSheet: View {
    let pdf: PlanBasisPDF
    let onTake: (Int, Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var first: Int
    @State private var last: Int

    init(pdf: PlanBasisPDF, onTake: @escaping (Int, Int) -> Void) {
        self.pdf = pdf
        self.onTake = onTake
        _first = State(initialValue: 1)
        _last = State(initialValue: max(1, pdf.pages.count))
    }

    private var pageCount: Int { max(1, pdf.pages.count) }

    private var selected: String { pdf.text(first: first, last: last) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Datei", value: pdf.name)
                    Stepper("Von Seite \(first)", value: $first, in: 1...max(1, last))
                    Stepper("Bis Seite \(last)", value: $last, in: first...max(first, pageCount))
                } footer: {
                    Text("\(Format.count(pageCount, "Seite", "Seiten")). Ist Seite 1 nur ein Deckblatt, „Von Seite 2“ wählen. Thalia liest nur den Text – Bilder und gescannte Seiten bleiben leer.")
                }
                Section {
                    Text(PlanBasisPDFSheet.preview(selected))
                        .font(.rowMeta)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } header: {
                    Text("Vorschau")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("PDF übernehmen")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: false) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Weiter") { onTake(first, last) }
                        .disabled(selected.isEmpty)
                }
            }
        }
        .thaliaSheetFrame(width: 520, height: 620)
    }

    /// The first 800 characters.
    static func preview(_ text: String) -> String {
        if text.isEmpty { return "Diese Seiten enthalten keinen Text." }
        return text.count > 800 ? String(text.prefix(800)) + " …" : text
    }

    /// The draft of the chosen pages (nil: nothing readable – the sheet closes).
    static func draftSheet(_ pdf: PlanBasisPDF, first: Int, last: Int, order: Int) -> PlanBasisSheet? {
        guard let draft = PlanBasisDraft.entry(from: pdf.text(first: first, last: last), order: order) else { return nil }
        return .entry(draft, isNew: true, source: PlanBasisFile.pdfSource(pdf.name, first: first, last: last))
    }
}

// MARK: The rules on the Ziele page and in the goal review (§1.4.5)

/// The period rules where goals are shown: live from `plan.rule.`, their status computed in a task (never in a body).
enum PeriodRuleBoard {
    /// The live rules whose range touches `week`, by start.
    static func rules(_ settings: [AppSetting], week: WeekKey) -> [PeriodRule] {
        PeriodRule.touching(week, rules: SettingRecords.decode(PeriodRule.self, from: settings.map(\.stored)))
    }

    /// The live rules of the categories `keys` whose range touches `week`.
    static func rules(_ settings: [AppSetting], week: WeekKey, categories keys: [String]) -> [PeriodRule] {
        rules(settings, week: week).filter { keys.contains($0.categoryKey) }
    }

    /// What the status depends on: the rules as stored, the day, the last sync and – in the shown week – the marks of
    /// the rules' items and the entries of their measures (a ✗ or a value changes it at once).
    static func key(_ rules: [PeriodRule], context: WeekContext, tick: Int) -> String {
        var parts: [String] = rules.map(\.settingValue)
        parts.append(context.today.string)
        parts.append(String(tick))
        for rule in rules {
            if let code = rule.itemCode {
                parts.append(context.week.days.map { day in context.marks[WeekData.markKey(code, day)]?.valueRaw ?? "" }.joined(separator: ","))
            }
            if let code = rule.measureCode {
                let values: [Double] = context.entries.filter { $0.code == code }.compactMap(\.value)
                parts.append("\(values.count):\(Format.plain(values.reduce(0, +)))")
            }
        }
        return parts.joined(separator: "|")
    }

    /// The lines of the categories `keys`.
    static func lines(_ lines: [PeriodRuleLine], categories keys: [String]) -> [PeriodRuleLine] {
        lines.filter { keys.contains($0.rule.categoryKey) }
    }

    /// The goal review's copy: "## Zeitraum-Regeln" and a line per rule with its period score; empty without rules.
    static func markdown(_ lines: [PeriodRuleLine]) -> String {
        guard !lines.isEmpty else { return "" }
        let rows: [String] = lines.map { "- \($0.status.reportLine(rule: $0.rule)) · Zeitraum-Wertung: \($0.score.text)" }
        return (["## Zeitraum-Regeln"] + rows).joined(separator: "\n")
    }
}

/// A rule on a goal card: the category, the badge and the period score ("Ø 8,4 → 0 (Regel ausgelöst am 12.12.)").
struct PeriodRuleCardLine: View {
    let line: PeriodRuleLine

    var body: some View {
        HStack(spacing: 6) {
            KeyBadge(key: line.rule.categoryKey)
            PeriodRuleBadge(status: line.status)
            Text(line.score.text)
                .font(.rowMeta)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A rule on the goal page and in the goal review: title and badge, category and range, period score, status.
struct PeriodRuleDetailRow: View {
    let line: PeriodRuleLine

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                KeyBadge(key: line.rule.categoryKey)
                Text(PlanBasisPage.title(line.rule))
                    .font(.rowDetail.weight(.semibold))
                    .thaliaLineLimit(2)
                Spacer(minLength: 6)
                PeriodRuleBadge(status: line.status)
            }
            Text("\(line.rule.rangeText) · Zeitraum-Wertung \(line.score.text)")
                .font(.rowMeta)
                .monospacedDigit()
            Text(line.status.summary)
                .font(.rowMeta)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}
