import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore

// v10 (TASKS-v10 §1.3): the reading list – books and the like with their size and readings ("bis Seite
// 120"). Every reading is its own dated record, so a page can be entered for any day, also afterwards;
// a day's amount is the increase over the readings before it (`ListMath`). Reached from the Ziele page
// ("Gerade dabei") and from a result's page – the same on iPhone and Mac, no sidebar entry of its own.

// MARK: Helpers (no SwiftUI – checked on Linux)

/// "bis Seite" or "+ Seiten" in the progress sheet.
enum ReadingMode: String, CaseIterable, Identifiable {
    case reached, pages

    var id: String { rawValue }

    /// "bis Seite" / "+ Seiten" for books; "Stand" / "+ Minuten" for other units.
    func title(unit: String) -> String {
        switch self {
        case .reached: ReadingTexts.isPages(unit) ? "bis Seite" : "Stand"
        case .pages: "+ " + (unit.isEmpty ? "Menge" : unit)
        }
    }
}

enum ReadingTexts {
    /// A section of the reading list.
    struct Group: Equatable {
        let id: String
        let title: String
        let items: [ListItem]
    }

    static func isPages(_ unit: String) -> Bool {
        Units.normalized(unit) == Units.normalized("Seiten")
    }

    /// The title or the author contains the search text (any case); everything without one.
    static func matches(_ item: ListItem, query: String) -> Bool {
        let text: String = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return true }
        return item.title.localizedCaseInsensitiveContains(text) || item.subtitle.localizedCaseInsensitiveContains(text)
            || item.kind.localizedCaseInsensitiveContains(text)
    }

    /// The reading list's sections (§1.3.4): Läuft, Geplant, Fertig by segment (newest first; "Fertig ·
    /// früher" before the goal year), Abgebrochen. Empty sections are left out.
    static func groups(items: [ListItem], progress: [ListProgress], segments: Segments, query: String) -> [Group] {
        let shown: [ListItem] = items.filter { $0.deletedAt == nil && matches($0, query: query) }
        var running: [ListItem] = []
        var planned: [ListItem] = []
        var abandoned: [ListItem] = []
        var finished: [String: [ListItem]] = [:]
        for item in shown {
            switch ListMath.status(item, progress: progress) {
            case .running: running.append(item)
            case .planned: planned.append(item)
            case .abandoned: abandoned.append(item)
            case .finished:
                let key: String = item.finishedOn.flatMap { segments.span(for: $0)?.id } ?? outside(item, segments: segments)
                finished[key, default: []].append(item)
            }
        }
        var result: [Group] = []
        if !running.isEmpty {
            result.append(Group(id: "running", title: ListStatus.running.label, items: byLastReading(running, progress: progress)))
        }
        if !planned.isEmpty { result.append(Group(id: "planned", title: ListStatus.planned.label, items: planned)) }
        for span in segments.spans.reversed() {
            guard let done = finished[span.id], !done.isEmpty else { continue }
            let title: String = segments.hasSeveral ? "\(ListStatus.finished.label) · \(span.title)" : ListStatus.finished.label
            result.append(Group(id: "finished-" + span.id, title: title, items: newestFinishedFirst(done)))
        }
        if let later = finished["later"], !later.isEmpty {
            result.insert(Group(id: "finished-later", title: "\(ListStatus.finished.label) · nach dem Zieljahr", items: newestFinishedFirst(later)),
                          at: result.firstIndex { $0.id.hasPrefix("finished-") } ?? result.count)
        }
        if let earlier = finished["earlier"], !earlier.isEmpty {
            result.append(Group(id: "finished-earlier", title: "\(ListStatus.finished.label) · früher", items: newestFinishedFirst(earlier)))
        }
        if !abandoned.isEmpty { result.append(Group(id: "abandoned", title: ListStatus.abandoned.label, items: abandoned)) }
        return result
    }

    /// A finished entry outside the goal year: "earlier" or "later".
    static func outside(_ item: ListItem, segments: Segments) -> String {
        guard let day = item.finishedOn else { return "earlier" }
        return day > segments.period.end ? "later" : "earlier"
    }

    static func newestFinishedFirst(_ items: [ListItem]) -> [ListItem] {
        items.sorted { ($0.finishedOn?.ordinal ?? 0, $0.title) > ($1.finishedOn?.ordinal ?? 0, $1.title) }
    }

    /// Running books, the one read last first.
    static func byLastReading(_ items: [ListItem], progress: [ListProgress]) -> [ListItem] {
        items.sorted { a, b in
            let dayA: Int = ListMath.lastReadingDay(itemID: a.id, progress: progress)?.ordinal ?? a.startedOn?.ordinal ?? 0
            let dayB: Int = ListMath.lastReadingDay(itemID: b.id, progress: progress)?.ordinal ?? b.startedOn?.ordinal ?? 0
            return (dayA, b.title) > (dayB, a.title)
        }
    }

    /// "bis Seite 120", "Stand 45 Minuten".
    static func readingText(_ reached: Double, unit: String) -> String {
        let number: String = Format.number(reached, decimals: 0)
        if isPages(unit) { return "bis Seite \(number)" }
        return unit.isEmpty ? "Stand \(number)" : "Stand \(number) \(unit)"
    }

    /// "zuletzt bis Seite 120 · Mo, 16. Nov."; nil without readings.
    static func lastReadingText(_ item: ListItem, progress: [ListProgress]) -> String? {
        guard let last = ListMath.readings(progress, itemID: item.id).last else { return nil }
        return "zuletzt \(readingText(last.reached, unit: item.unit)) · \(last.day.shortLabel)"
    }

    /// The page after this entry: "bis Seite" as typed, "+ Seiten" on top of where the book stands on `day` – the
    /// highest reading up to then, at least "Schon gelesen bis Seite" (`ListMath.current`, v11 P1.12).
    static func reached(mode: ReadingMode, number: Double?, item: ListItem, progress: [ListProgress], day: DayKey) -> Double? {
        guard let number, number.isFinite, number >= 0 else { return nil }
        switch mode {
        case .reached: return number
        case .pages:
            guard number > 0 else { return nil }
            return ListMath.current(item, progress: progress, through: day) + number
        }
    }

    /// The running book read last – "Lesen" chooses it (v11 P7.4); never a planned one (its first reading starts it).
    static func lastRead(_ running: [ListItem], progress: [ListProgress]) -> ListItem? {
        byLastReading(running, progress: progress).first
    }

    /// "Schon gelesen bis Seite" as typed: nil for empty or 0 (none); `invalid` for text that is no number ≥ 0 or
    /// beyond the book's size.
    enum StartAtInput: Equatable {
        case none
        case value(Double)
        case invalid
    }

    static func startAt(_ text: String, total: Double?) -> StartAtInput {
        let trimmed: String = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return .none }
        guard let value = Format.parse(trimmed), value >= 0 else { return .invalid }
        if let total, total > 0, value > total { return .invalid }
        return value > 0 ? .value(value) : .none
    }

    /// The toast: "Klarer Kopf: bis Seite 140 · fertig · Di, 17. Nov."
    static func toastText(_ item: ListItem, reached: Double, finished: Bool, day: DayKey, today: DayKey) -> String {
        var text: String = "\(item.title): \(readingText(reached, unit: item.unit))"
        if finished { text += " · fertig" }
        if day != today { text += " · \(day.shortLabel)" }
        return text
    }

    /// "Buch", "Kurs" … – shown when it isn't a book.
    static func kindTag(_ item: ListItem) -> String? {
        item.isKind(ListItem.defaultKind) ? nil : item.kind
    }

    /// "2 Einträge fertig · 840 Seiten" – the amount of a span; nil when nothing was read. v13: the value alone (was
    /// "Gelesen in Abschnitt 2: …") – the list's head shows it under its label.
    static func spanValue(items: [ListItem], progress: [ListProgress], from: DayKey, through: DayKey) -> String? {
        let finished: Int = ListMath.finished(items, from: from, through: through).count
        let amount: Double = ListMath.amount(items: items, progress: progress, kind: ListItem.kindKey(ListItem.defaultKind), from: from, through: through)
        guard finished > 0 || amount > 0 else { return nil }
        var parts: [String] = []
        if finished > 0 { parts.append(Format.count(finished, "Eintrag fertig", "Einträge fertig")) }
        if amount > 0 { parts.append("\(Format.number(amount, decimals: 0)) Seiten") }
        return parts.joined(separator: " · ")
    }
}

/// What the reading list opens.
struct ReadingSheet: Identifiable {
    enum Kind {
        /// The book's window (nil: a new one).
        case book(ListItem?)
        /// "bis Seite" / "+ Seiten" (nil: choose the book).
        case progress(itemID: String?, day: DayKey)
        /// Kv11: a quick note about the book on `day` (a day note "Titel: …").
        case note(ListItem, day: DayKey)
    }

    let id = UUID()
    let kind: Kind
}

/// The sheets of `ReadingSheet`, for any screen that opens them.
struct ReadingSheetContent: View {
    let sheet: ReadingSheet

    var body: some View {
        switch sheet.kind {
        case .book(let item):
            BookEditor(item: item)
        case .progress(let itemID, let day):
            ReadingProgressSheet(day: day, itemID: itemID)
        case .note(let item, let day):
            QuickNoteSheet(target: .topic(title: item.title, day: day))
        }
    }
}

// MARK: The list

/// "Leseliste": Läuft, Geplant, Fertig (by segment), Abgebrochen – with search and "+ Buch".
struct ReadingListView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WeekReader(week: app.today.week, today: app.today) { context in
            ReadingListContent(context: context)
        }
        .navigationTitle("Leseliste")
        .inlineNavigationTitle()
        .onAppear {
            // v11 P7.12: the CI screen `reading` is shown – the Ziele page doesn't push it again.
            if app.launch.isDemo { GoalsLaunch.handled = true }
        }
    }
}

struct ReadingListContent: View {
    let context: WeekContext
    @Environment(AppModel.self) private var app
    @State private var search = ""
    @State private var sheet: ReadingSheet?

    private var groups: [ReadingTexts.Group] {
        ReadingTexts.groups(items: context.listItems, progress: context.listProgress, segments: context.segments, query: search)
    }

    var body: some View {
        let shown: [ReadingTexts.Group] = groups
        List {
            if context.listItems.isEmpty {
                Section {
                    // v13 (D15): the empty list in one line, how it works behind "Mehr".
                    InfoNote("Noch nichts auf der Leseliste.",
                             detail: "Ein Buch mit Seitenzahl anlegen – den Stand dann mit „bis Seite“ oder „+ Seiten“ eintragen, auch rückwirkend.")
                    addButton
                }
            } else if shown.isEmpty {
                Text("Nichts gefunden für „\(search)“.")
                    .foregroundStyle(.secondary)
            }
            if let summary {
                Section {
                    summaryHead(summary)
                }
            }
            ForEach(shown, id: \.id) { group in
                Section {
                    ForEach(group.items, id: \.id) { item in
                        row(item)
                    }
                } header: {
                    SectionHeader(group.title, trailing: "\(group.items.count)")
                }
            }
        }
        .searchable(text: $search, prompt: "Titel oder Autor:in")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    sheet = ReadingSheet(kind: .book(nil))
                } label: {
                    Label("Buch hinzufügen", systemImage: "plus")
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            ReadingSheetContent(sheet: sheet)
                .thaliaLocalSheet(app)
        }
    }

    /// "Gelesen in Abschnitt 2" over "2 Einträge fertig · 840 Seiten" – the current segment's reading ("Gelesen im
    /// Zieljahr" with one segment, v11 P7.6).
    private var summary: (title: String, value: String)? {
        guard let span = context.currentSegment else { return nil }
        let title: String = context.segments.hasSeveral ? "Gelesen in \(span.title)" : "Gelesen im Zieljahr"
        guard let value = ReadingTexts.spanValue(items: context.listItems, progress: context.listProgress, from: span.startDay,
                                                 through: min(span.endDay, context.today)) else { return nil }
        return (title: title, value: value)
    }

    /// v13: the list's head – the label as an eyebrow, the amount in the display number role.
    private func summaryHead(_ summary: (title: String, value: String)) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(summary.title)
                .font(.eyebrow)
                .foregroundStyle(.secondary)
            Text(summary.value)
                .font(.metricValue)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, Space.xxs)
        .accessibilityElement(children: .combine)
    }

    private var addButton: some View {
        Button {
            sheet = ReadingSheet(kind: .book(nil))
        } label: {
            Label("Buch hinzufügen", systemImage: "plus")
        }
    }

    private func isOpen(_ item: ListItem) -> Bool {
        let status: ListStatus = context.status(item)
        return status == .running || status == .planned
    }

    /// v11 P7.6: a tap on a running book enters the progress (the common case), on the others it opens the book;
    /// a running book's leading swipe is "Bearbeiten", a planned one's stays "Fortschritt".
    private func row(_ item: ListItem) -> some View {
        let running: Bool = context.status(item) == .running
        let hint: String = running ? "Fortschritt eintragen" : "Öffnet das Buch"
        return Button {
            sheet = running ? ReadingSheet(kind: .progress(itemID: item.id, day: app.captureDay)) : ReadingSheet(kind: .book(item))
        } label: {
            BookRow(item: item, context: context)
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                trash(item)
            } label: {
                Label("Löschen", systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading) {
            if running {
                Button {
                    sheet = ReadingSheet(kind: .book(item))
                } label: {
                    Label("Bearbeiten", systemImage: "pencil")
                }
                .tint(Brand.accent)
            } else if isOpen(item) {
                Button {
                    sheet = ReadingSheet(kind: .progress(itemID: item.id, day: app.captureDay))
                } label: {
                    Label("Fortschritt", systemImage: "bookmark")
                }
                .tint(Brand.accent)
            }
        }
        .contextMenu {
            if isOpen(item) {
                Button("Fortschritt eintragen…", systemImage: "bookmark") {
                    sheet = ReadingSheet(kind: .progress(itemID: item.id, day: app.captureDay))
                }
            }
            // Kv11: a quick note on every entry.
            Button("Notiz…", systemImage: "note.text") { sheet = ReadingSheet(kind: .note(item, day: app.captureDay)) }
            Button("Bearbeiten…", systemImage: "pencil") { sheet = ReadingSheet(kind: .book(item)) }
            Divider()
            Button("Löschen", systemImage: "trash", role: .destructive) { trash(item) }
        }
    }

    private func trash(_ item: ListItem) {
        let change: RecordChange = app.store.trash(item)
        RecordToast.show(app, "„\(item.title)“ gelöscht", symbol: "trash.fill", change: change)
    }
}

/// One entry: title, author, kind, "120 von 320 Seiten · 38 %" and a bar.
struct BookRow: View {
    let item: ListItem
    let context: WeekContext
    var compact = false

    private var fraction: Double? { ListMath.fraction(item, progress: context.listProgress) }

    private var detail: String {
        var parts: [String] = []
        if !item.subtitle.isEmpty && !compact { parts.append(item.subtitle) }
        if let kind = ReadingTexts.kindTag(item) { parts.append(kind) }
        return parts.joined(separator: " · ")
    }

    private var isRunning: Bool { context.status(item) == .running }

    /// The accent for the book being read, neutral for the others.
    private var tileTint: Color { isRunning ? Brand.accent : Color.secondary }

    /// v18: the progress line, rounded – 11 pt on the Mac, where `.caption` is 10 pt.
    private static var progressFont: Font {
        #if os(macOS)
        return .system(.subheadline, design: .rounded)
        #else
        return .system(.caption, design: .rounded)
        #endif
    }

    /// v13: a small cover tile (the book symbol on a soft surface), the title in `rowTitle`, the numbers rounded and
    /// tabular, a running book's progress as the capsule bar.
    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: "book.closed")
                .font(.rowDetail)
                .foregroundStyle(tileTint)
                .frame(width: 32, height: 40)
                .background(tileTint.soft(), in: .rect(cornerRadius: Radius.cell, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(item.title.isEmpty ? "Ohne Titel" : item.title)
                    .font(.rowTitle.weight(.semibold))
                    .thaliaLineLimit(2)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.rowMeta)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(context.progressText(item))
                    .font(Self.progressFont)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                if let fraction, isRunning {
                    GoalsCapsuleBar(progress: fraction)
                        .padding(.top, Space.xs)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// "Gerade dabei" on the Ziele page (§1.3.4): the books being read – a tap enters the progress.
struct CurrentlyReadingCard: View {
    let context: WeekContext
    @Environment(AppModel.self) private var app
    @State private var sheet: ReadingSheet?

    /// "Gerade läuft nichts – 2 geplant." when no book is being read.
    static func idleText(_ context: WeekContext) -> String {
        let planned: Int = context.listItems.filter { context.status($0) == .planned }.count
        guard planned > 0 else { return "Gerade läuft nichts." }
        return "Gerade läuft nichts – \(planned) geplant. Der erste Stand beginnt ein Buch."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Label("Gerade dabei", systemImage: "book")
                    .font(.cardTitle)
                Spacer(minLength: Space.s)
                NavigationLink {
                    ReadingListView()
                } label: {
                    Text("Leseliste")
                        .font(.rowDetail)
                }
            }
            if context.runningListItems.isEmpty {
                Text(CurrentlyReadingCard.idleText(context))
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
            }
            ForEach(context.runningListItems, id: \.id) { item in
                Button {
                    sheet = ReadingSheet(kind: .progress(itemID: item.id, day: app.captureDay))
                } label: {
                    BookRow(item: item, context: context, compact: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Fortschritt eintragen")
            }
        }
        .thaliaCard()
        .sheet(item: $sheet) { sheet in
            ReadingSheetContent(sheet: sheet)
                .thaliaLocalSheet(app)
        }
    }
}

// MARK: Progress

/// "Lesen" (§1.2.6, §1.3): "bis Seite" or "+ Seiten" for a book on `day` (the capture day by default;
/// any day, also back in time). "bis Seite = Seitenzahl" suggests "fertig".
/// v11 P7.4: without a chosen book the running one read last is chosen and the number gets the focus – Return (Mac)
/// and "Eintragen" above the iPhone's number pad save; the choice stays changeable.
/// v18 (WP29): the sheet around `ReadingProgressForm` – „Erfassen“ pushes the form itself inside its own sheet.
struct ReadingProgressSheet: View {
    let day: DayKey
    let itemID: String?
    @Environment(\.dismiss) private var dismiss

    init(day: DayKey, itemID: String? = nil) {
        self.day = day
        self.itemID = itemID
    }

    var body: some View {
        NavigationStack {
            ReadingProgressForm(day: day, itemID: itemID, onDone: { dismiss() })
        }
        .thaliaSheetFrame(width: 460, height: 600)
    }
}

/// v18 (WP29): the „Lesen“ form – day, book, „bis Seite“ or „+ Seiten“, „Abbrechen“, „Eintragen“ (⌘S) and saving.
/// `onDone` runs after saving or cancelling: the own sheet closes, pushed in „Erfassen“ the whole sheet closes.
struct ReadingProgressForm: View {
    let onDone: () -> Void
    @Environment(AppModel.self) private var app
    @State private var day: DayKey
    @State private var chosenID: String
    @State private var mode: ReadingMode = .reached
    @State private var numberText = ""
    @State private var note = ""
    /// nil: follow the suggestion ("fertig" once the last page is reached).
    @State private var finishChoice: Bool?
    /// "Buch hinzufügen" right here when the list is still empty.
    @State private var addsBook = false
    @FocusState private var numberFocused: Bool

    init(day: DayKey, itemID: String? = nil, onDone: @escaping () -> Void) {
        self.onDone = onDone
        _day = State(initialValue: day)
        _chosenID = State(initialValue: itemID ?? "")
    }

    /// v18 (WP29): no stack of its own – `ReadingProgressSheet` or „Erfassen“ holds it. The unsaved-input guard sits
    /// here, so it holds in both.
    var body: some View {
        WeekReader(week: app.today.week, today: app.today) { context in
            form(context)
        }
        .navigationTitle(captureTitle("Lesen", day: day, today: app.today))
        .inlineNavigationTitle()
        .unsavedInput(!numberText.isEmpty, in: app)
    }

    /// Running books first (the one read last on top), then the planned ones.
    private func choices(_ context: WeekContext) -> [ListItem] {
        let running: [ListItem] = ReadingTexts.byLastReading(context.runningListItems, progress: context.listProgress)
        let planned: [ListItem] = context.listItems.filter { context.status($0) == .planned }
        var result: [ListItem] = running + planned
        if let chosen = context.listItems.first(where: { $0.id == chosenID }), !result.contains(where: { $0.id == chosen.id }) {
            result.append(chosen)
        }
        return result
    }

    private func chosen(_ context: WeekContext) -> ListItem? {
        context.listItems.first { $0.id == chosenID }
    }

    private func newReached(_ item: ListItem, context: WeekContext) -> Double? {
        ReadingTexts.reached(mode: mode, number: Format.parse(numberText), item: item, progress: context.listProgress, day: day)
    }

    private func suggestsFinish(_ item: ListItem, context: WeekContext) -> Bool {
        guard let reached = newReached(item, context: context) else { return false }
        return ListMath.suggestsFinish(item, reached: reached)
    }

    private func finishBinding(_ suggested: Bool) -> Binding<Bool> {
        Binding(get: { finishChoice ?? suggested }, set: { finishChoice = $0 })
    }

    private func form(_ context: WeekContext) -> some View {
        let item: ListItem? = chosen(context)
        return Form {
            Section {
                CaptureDayRow(day: $day, today: app.today)
            }
            Section {
                if choices(context).isEmpty {
                    Text("Noch kein Buch auf der Leseliste.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Buch hinzufügen", systemImage: "plus") { addsBook = true }
                } else {
                    Picker("Buch", selection: $chosenID) {
                        Text("Bitte wählen").tag("")
                        ForEach(choices(context), id: \.id) { choice in
                            Text(choice.label).tag(choice.id)
                        }
                    }
                }
                if let item {
                    Text(context.progressText(item))
                        .font(.rowMeta)
                        .foregroundStyle(.secondary)
                    if let last = ReadingTexts.lastReadingText(item, progress: context.listProgress) {
                        Text(last)
                            .font(.rowMeta)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let item {
                Section {
                    Picker("Art", selection: $mode) {
                        ForEach(ReadingMode.allCases) { choice in
                            Text(choice.title(unit: item.unit)).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                    TextField(mode.title(unit: item.unit), text: $numberText)
                        .numberKeyboard()
                        .focused($numberFocused)
                        .onSubmit { save(context) }
                        .keypadButton("Eintragen", isActive: numberFocused) { save(context) }
                    if suggestsFinish(item, context: context) {
                        Toggle("Fertig am \(day.shortLabel)", isOn: finishBinding(true))
                    }
                    TextField("Notiz (optional)", text: $note)
                } footer: {
                    Text(footer(item, context: context))
                }
            }
        }
        .formStyle(.grouped)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                SheetCancelButton(isDirty: !numberText.isEmpty) { onDone() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Eintragen") { save(context) }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!canSave(item, context: context))
            }
        }
        .sheet(isPresented: $addsBook) {
            BookEditor(item: nil)
                .thaliaLocalSheet(app)
        }
        .onAppear { preselect(context) }
        // A moment after appearing (and after each choice): a focus set while the sheet still slides in can get lost.
        .task(id: chosenID) {
            guard !chosenID.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            numberFocused = true
        }
    }

    /// v11 P7.4: nothing chosen → the running book read last (never a planned one – its first reading starts it).
    private func preselect(_ context: WeekContext) {
        guard chosenID.isEmpty, let last = ReadingTexts.lastRead(context.runningListItems, progress: context.listProgress) else { return }
        chosenID = last.id
    }

    private func footer(_ item: ListItem, context: WeekContext) -> String {
        guard let reached = newReached(item, context: context) else {
            return "Eine Angabe je Tag: ein zweiter Stand am selben Tag ersetzt den ersten."
        }
        return "Danach \(ReadingTexts.readingText(reached, unit: item.unit)) am \(day.shortLabel). Eine Angabe je Tag: ein zweiter Stand am selben Tag ersetzt den ersten."
    }

    private func canSave(_ item: ListItem?, context: WeekContext) -> Bool {
        guard let item else { return false }
        return newReached(item, context: context) != nil
    }

    private func save(_ context: WeekContext) {
        guard let item = chosen(context), let reached = newReached(item, context: context) else { return }
        let store: TrackerStore = app.store
        var change: RecordChange
        switch mode {
        case .reached:
            change = store.addReading(item, day: day, reached: reached, note: note)
        case .pages:
            change = store.addPages(item, day: day, pages: Format.parse(numberText) ?? 0, note: note)
        }
        let finishes: Bool = suggestsFinish(item, context: context) && (finishChoice ?? true)
        if finishes {
            change.merge(store.finish(item, on: day))
        }
        RecordToast.show(app, ReadingTexts.toastText(item, reached: reached, finished: finishes, day: day, today: app.today),
                         symbol: "book.fill", change: change)
        onDone()
    }
}

// MARK: The book's window

private struct ReadingEditTarget: Identifiable {
    let reading: ListProgress
    var id: String { reading.id }
}

/// A book (or course, film …): title, author, pages, kind, "zählt für", start and end (also back in
/// time), abandoned – and its readings.
struct BookEditor: View {
    let item: ListItem?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var subtitle: String
    @State private var kind: String
    @State private var totalText: String
    @State private var unit: String
    @State private var resultID: String
    @State private var hasStart: Bool
    @State private var startDay: DayKey
    @State private var hasEnd: Bool
    @State private var endDay: DayKey
    @State private var abandoned: Bool
    @State private var note: String
    /// v11 P1.12: "Schon gelesen bis Seite" (`ListItem.startAt`; empty or 0 = none).
    @State private var startAtText: String
    @State private var confirmsDelete = false
    @State private var progressSheet: ReadingSheet?
    @State private var editingReading: ReadingEditTarget?
    private let initialFields: [String]

    init(item: ListItem?) {
        self.item = item
        let today: DayKey = DayKey.today()
        let kind: String = item?.kind ?? ListItem.defaultKind
        let total: String = item?.total.map { Format.number($0, decimals: 0) } ?? ""
        let startAt: String = item?.startAt.map { Format.number($0, decimals: 0) } ?? ""
        _startAtText = State(initialValue: startAt)
        _title = State(initialValue: item?.title ?? "")
        _subtitle = State(initialValue: item?.subtitle ?? "")
        _kind = State(initialValue: kind)
        _totalText = State(initialValue: total)
        _unit = State(initialValue: item?.unit ?? ListItem.defaultUnit(kind: kind))
        _resultID = State(initialValue: item?.resultID ?? "")
        _hasStart = State(initialValue: item?.startedOn != nil)
        _startDay = State(initialValue: item?.startedOn ?? today)
        _hasEnd = State(initialValue: item?.finishedOn != nil)
        _endDay = State(initialValue: item?.finishedOn ?? today)
        _abandoned = State(initialValue: item?.abandoned ?? false)
        _note = State(initialValue: item?.note ?? "")
        initialFields = BookEditor.fields(title: item?.title ?? "", subtitle: item?.subtitle ?? "", kind: kind, total: total,
                                          unit: item?.unit ?? ListItem.defaultUnit(kind: kind), resultID: item?.resultID ?? "",
                                          start: item?.startedOn, end: item?.finishedOn, abandoned: item?.abandoned ?? false,
                                          note: item?.note ?? "", startAt: startAt)
    }

    /// The fields for "something changed" (R14); `startAt` last (v11), so the indices of start (6), end (7) and
    /// abandoned (8) stay.
    static func fields(title: String, subtitle: String, kind: String, total: String, unit: String, resultID: String,
                       start: DayKey?, end: DayKey?, abandoned: Bool, note: String, startAt: String = "") -> [String] {
        [title, subtitle, kind, total, unit, resultID, start?.string ?? "", end?.string ?? "", String(abandoned), note, startAt]
    }

    private var currentFields: [String] {
        BookEditor.fields(title: title, subtitle: subtitle, kind: kind, total: totalText, unit: unit, resultID: resultID,
                          start: hasStart ? startDay : nil, end: hasEnd ? endDay : nil, abandoned: abandoned, note: note,
                          startAt: startAtText)
    }

    private var isDirty: Bool { currentFields != initialFields }

    private var totalValid: Bool {
        let text: String = totalText.trimmingCharacters(in: .whitespaces)
        return text.isEmpty || (Format.parse(text) ?? -1) > 0
    }

    /// v11 P1.12: "Schon gelesen bis Seite" as typed – none, a page, or not readable (beyond the size).
    private var startAtInput: ReadingTexts.StartAtInput {
        ReadingTexts.startAt(startAtText, total: Format.parse(totalText).flatMap { $0 > 0 ? $0 : nil })
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty && totalValid && startAtInput != .invalid
    }

    private func dateBinding(_ day: Binding<DayKey>) -> Binding<Date> {
        Binding(get: { day.wrappedValue.startDate() }, set: { day.wrappedValue = DayKey(date: $0) })
    }

    var body: some View {
        NavigationStack {
            WeekReader(week: app.today.week, today: app.today) { context in
                form(context)
            }
            .navigationTitle(item == nil ? "Neues Buch" : "Buch")
            .inlineNavigationTitle()
        }
        .unsavedInput(isDirty, in: app)
        .thaliaSheetFrame(width: 500, height: 760)
    }

    /// The count results a book can count for ("zählt für").
    private func resultChoices(_ context: WeekContext) -> [GoalResult] {
        context.activeResults.filter { $0.kind == .count }
    }

    /// The window's sections (each a function of its own, so the form stays small for the type checker).
    private func form(_ context: WeekContext) -> some View {
        Form {
            basicsSection
            startAtSection
            kindSection
            countsForSection(context)
            periodSection
            if let item {
                readingsSection(item, context: context)
            }
            Section {
                TextField("Notiz (optional)", text: $note, axis: .vertical)
                    .lineLimit(1...4)
            }
            if item != nil {
                Section {
                    Button("Löschen", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: hasEnd) { _, finished in
            if finished { abandoned = false }
        }
        .onChange(of: abandoned) { _, stopped in
            if stopped { hasEnd = false }
        }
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
        .confirmationDialog("„\(title)“ löschen?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive, action: delete)
        } message: {
            Text("Mit allen Ständen. „Zuletzt gelöscht“ holt es 30 Tage lang zurück.")
        }
        .sheet(item: $progressSheet) { sheet in
            ReadingSheetContent(sheet: sheet)
                .thaliaLocalSheet(app)
        }
        .sheet(item: $editingReading) { target in
            ReadingEditor(reading: target.reading, unit: unit)
                .thaliaLocalSheet(app)
        }
    }

    /// Title, author and size ("Seitenzahl").
    private var basicsSection: some View {
        Section {
            TextField("Titel", text: $title)
            TextField("Autor:in (optional)", text: $subtitle)
            HStack {
                TextField(ReadingTexts.isPages(unit) ? "Seitenzahl" : "Umfang", text: $totalText)
                    .numberKeyboard()
                Text(unit).foregroundStyle(.secondary)
            }
            if !totalValid {
                Label("Bitte eine Zahl größer als 0 eintragen.", systemImage: "exclamationmark.triangle")
                    .font(.rowMeta)
                    .foregroundStyle(Color.statusOrange)
            }
        }
    }

    private var startAtWarning: String {
        ReadingTexts.isPages(unit) ? "Bitte eine Zahl bis zur Seitenzahl eintragen." : "Bitte eine Zahl bis zum Umfang eintragen."
    }

    /// v11 P1.12: "Schon gelesen bis Seite (optional)" – a book begun before Thalia knew it; only what comes after counts.
    private var startAtSection: some View {
        Section {
            HStack {
                TextField(ReadingTexts.isPages(unit) ? "Schon gelesen bis Seite (optional)" : "Schon erledigt bis (optional)",
                          text: $startAtText)
                    .numberKeyboard()
                Text(unit).foregroundStyle(.secondary)
            }
            if startAtInput == .invalid {
                Label(startAtWarning, systemImage: "exclamationmark.triangle")
                    .font(.rowMeta)
                    .foregroundStyle(Color.statusOrange)
            }
        } footer: {
            Text("Zählt nicht als gelesen – nur was danach dazukommt.")
        }
    }

    /// The kind with suggestions; the unit follows a suggested kind.
    private var kindSection: some View {
        Section {
            TextField("Art", text: $kind)
            SuggestionChips(suggestions: ListItem.kindSuggestions, typed: "", selected: kind, limit: 8) { choice in
                pickKind(choice)
            }
            TextField("Einheit", text: $unit)
        } header: {
            Text("Art")
        } footer: {
            Text("Buch, Hörbuch, Kurs, Film … – die Einheit gilt für Umfang und Stand (Seiten, Minuten, Lektionen).")
        }
    }

    /// "Zählt für": a count result, or every finished entry of the kind.
    private func countsForSection(_ context: WeekContext) -> some View {
        let choices: [GoalResult] = resultChoices(context)
        return Section {
            Picker("Zählt für", selection: $resultID) {
                Text("nach Art (alle fertigen)").tag("")
                ForEach(choices, id: \.id) { result in
                    Text(ResultTexts.choiceLabel(result)).tag(result.id)
                }
                if !resultID.isEmpty && !choices.contains(where: { $0.id == resultID }) {
                    Text("anderes Ergebnis").tag(resultID)
                }
            }
        } footer: {
            // v11 P1.11: every finished entry of the kind, plus each that counts for the result explicitly.
            Text("Ein Ergebnis wie „10 Bücher“ zählt alle fertigen Einträge seiner Art – dazu jeden, der ausdrücklich dafür zählt (z. B. ein Hörbuch).")
        }
    }

    /// Begonnen, Fertig (with their dates, also back in time) and Abgebrochen.
    private var periodSection: some View {
        Section {
            Toggle("Begonnen", isOn: $hasStart)
            if hasStart {
                DatePicker("am", selection: dateBinding($startDay), displayedComponents: .date)
                    .thaliaDateLocale()
            }
            Toggle("Fertig", isOn: $hasEnd)
            if hasEnd {
                DatePicker("am", selection: dateBinding($endDay), displayedComponents: .date)
                    .thaliaDateLocale()
            }
            Toggle("Abgebrochen", isOn: $abandoned)
        } header: {
            Text("Zeitraum")
        } footer: {
            Text("Beginn und Ende gehen auch rückwirkend – ein fertiges Buch zählt in dem Abschnitt, in dem es fertig wurde.")
        }
    }

    private func readingsSection(_ item: ListItem, context: WeekContext) -> some View {
        let readings: [ListProgress] = context.readings(of: item).reversed()
        return Section {
            if readings.isEmpty {
                Text("Noch kein Stand eingetragen.")
                    .foregroundStyle(.secondary)
            }
            ForEach(readings, id: \.id) { reading in
                Button {
                    editingReading = ReadingEditTarget(reading: reading)
                } label: {
                    LabeledContent(reading.day.shortLabel, value: ReadingTexts.readingText(reading.reached, unit: item.unit))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        trashReading(reading)
                    } label: {
                        Label("Löschen", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button("Bearbeiten…", systemImage: "pencil") { editingReading = ReadingEditTarget(reading: reading) }
                    Button("Löschen", systemImage: "trash", role: .destructive) { trashReading(reading) }
                }
            }
            Button {
                progressSheet = ReadingSheet(kind: .progress(itemID: item.id, day: app.captureDay))
            } label: {
                Label("Fortschritt eintragen…", systemImage: "bookmark")
            }
        } header: {
            Text("Stand")
        } footer: {
            Text(context.progressText(item))
        }
    }

    /// A suggested kind; the unit follows it while it wasn't changed by hand.
    private func pickKind(_ choice: String) {
        let previousDefault: String = ListItem.defaultUnit(kind: kind)
        if unit.isEmpty || unit == previousDefault { unit = ListItem.defaultUnit(kind: choice) }
        kind = choice
    }

    private func save() {
        guard canSave else { return }
        let store: TrackerStore = app.store
        let trimmedKind: String = kind.trimmingCharacters(in: .whitespacesAndNewlines)
        // The stored version: a reading entered meanwhile may have set the start, "fertig" the end.
        let stored: ListItem? = item.flatMap { store.record(ListItem.self, key: $0.settingKey) } ?? item
        var record: ListItem = stored ?? store.newListItem(title: title, kind: trimmedKind.isEmpty ? ListItem.defaultKind : trimmedKind)
        record.title = title
        record.subtitle = subtitle
        record.kind = trimmedKind.isEmpty ? ListItem.defaultKind : trimmedKind
        record.total = Format.parse(totalText).flatMap { $0 > 0 ? $0 : nil }
        let trimmedUnit: String = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        record.unit = trimmedUnit.isEmpty ? ListItem.defaultUnit(kind: record.kind) : trimmedUnit
        record.resultID = resultID.isEmpty ? nil : resultID
        let fields: [String] = currentFields
        // Start (index 6), end (7) and abandoned (8) only when changed here.
        if item == nil || fields[7] != initialFields[7] || fields[8] != initialFields[8] {
            record.finishedOn = hasEnd ? endDay : nil
            record.abandoned = abandoned
        }
        if item == nil || fields[6] != initialFields[6] {
            record.startedOn = hasStart ? startDay : nil
        }
        if let end = record.finishedOn, let begun = record.startedOn, begun > end { record.startedOn = end }
        // v11 P1.12: "Schon gelesen bis Seite" (index 10) only when changed here – 0 or empty clears it.
        if item == nil || fields[10] != initialFields[10] {
            if case .value(let value) = startAtInput {
                record.startAt = value
            } else {
                record.startAt = nil
            }
        }
        record.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let change: RecordChange = store.saveListItem(record)
        RecordToast.show(app, item == nil ? "„\(record.title)“ auf der Leseliste" : "„\(record.title)“ gesichert", symbol: "book.fill", change: change)
        dismiss()
    }

    private func delete() {
        guard let item else { return }
        let change: RecordChange = app.store.trash(item)
        RecordToast.show(app, "„\(item.title)“ gelöscht", symbol: "trash.fill", change: change)
        dismiss()
    }

    private func trashReading(_ reading: ListProgress) {
        let change: RecordChange = app.store.trashReading(reading)
        RecordToast.show(app, "Stand vom \(reading.day.shortLabel) gelöscht", symbol: "trash.fill", change: change)
    }
}

/// Changes one reading: its day (moves it), the page, the note; or deletes it.
struct ReadingEditor: View {
    let reading: ListProgress
    let unit: String
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var day: DayKey
    @State private var reachedText: String
    @State private var note: String

    init(reading: ListProgress, unit: String) {
        self.reading = reading
        self.unit = unit
        _day = State(initialValue: reading.day)
        _reachedText = State(initialValue: Format.number(reading.reached, decimals: 0))
        _note = State(initialValue: reading.note)
    }

    private var dateBinding: Binding<Date> {
        Binding(get: { day.startDate() }, set: { day = DayKey(date: $0) })
    }

    private var isDirty: Bool {
        day != reading.day || note != reading.note || reachedText != Format.number(reading.reached, decimals: 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Datum", selection: dateBinding, displayedComponents: .date)
                        .thaliaDateLocale()
                    HStack {
                        TextField(ReadingMode.reached.title(unit: unit), text: $reachedText)
                            .numberKeyboard()
                        Text(unit).foregroundStyle(.secondary)
                    }
                    TextField("Notiz (optional)", text: $note)
                } footer: {
                    Text("Ein anderes Datum verschiebt den Stand dorthin; die gelesene Menge der Tage rechnet Thalia neu.")
                }
                Section {
                    Button("Stand löschen", systemImage: "trash", role: .destructive) { delete() }
                }
            }
            .formStyle(.grouped)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Stand")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: isDirty) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", action: save)
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(Format.parse(reachedText) == nil)
                }
            }
        }
        .unsavedInput(isDirty, in: app)
        .thaliaSheetFrame(width: 420, height: 400)
    }

    private func save() {
        guard let reached = Format.parse(reachedText), reached >= 0 else { return }
        var changed: ListProgress = reading
        changed.day = day
        changed.reached = reached
        changed.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let change: RecordChange = app.store.saveReading(changed)
        RecordToast.show(app, "Stand gesichert · \(day.shortLabel)", symbol: "book.fill", change: change)
        dismiss()
    }

    private func delete() {
        let change: RecordChange = app.store.trashReading(reading)
        RecordToast.show(app, "Stand gelöscht", symbol: "trash.fill", change: change)
        dismiss()
    }
}
