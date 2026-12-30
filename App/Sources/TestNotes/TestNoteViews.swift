// Kv14: „Testnotiz“ (one note: the picture of the screen, the text, more pictures) and „Testnotizen“ (the list with the
// three ways out: „Für den Chat kopieren“, „Teilen…“, „Als Datei sichern…“; afterwards „Liste leeren“ or „Behalten“).
// iPhone/iPad show both as sheets (`TestNoteCenter`), the Mac in windows of their own; the demo (`-DemoScreen
// test-note`, `test-notes`) as the app's sheets.
#if os(iOS) || os(macOS)
import SwiftUI
import UniformTypeIdentifiers
import BinisoftKit
import ThaliaCore
#if os(iOS)
import PhotosUI
#endif

/// Kv14: one note while it is written (new, or one of the list's).
struct TestNoteSheet: View {
    let store: TestNoteStore
    @Bindable var editor: TestNoteEditor
    /// The link to the list (not when the list opened this note).
    var showsListLink = true
    let onClose: () -> Void

    @Environment(AppModel.self) private var app: AppModel?
    @FocusState private var textFocused: Bool
    /// After „Sichern“ of a new note: the short confirmation.
    @State private var savedSummary: String?
    @State private var closeTask: Task<Void, Never>?
    #if os(iOS)
    @State private var photoItems: [PhotosPickerItem] = []
    #else
    @State private var importing = false
    #endif

    var body: some View {
        NavigationStack {
            Group {
                if let savedSummary {
                    confirmation(savedSummary)
                } else {
                    form
                }
            }
            .navigationTitle(editor.isEditing ? "Testnotiz bearbeiten" : "Testnotiz")
            .inlineNavigationTitle()
            #if os(iOS)
            .toolbar { toolbar }
            #endif
        }
        .interactiveDismissDisabled(editor.isDirty)
        .thaliaSheetFrame(width: 520, height: 620)
        .onDisappear { closeTask?.cancel() }
    }

    // MARK: Writing

    private var form: some View {
        Form {
            Section {
                TextField("Was ist aufgefallen?", text: $editor.text, axis: .vertical)
                    .lineLimit(4...12)
                    .focused($textFocused)
                    .accessibilityLabel("Testnotiz")
            } footer: {
                Text("Bleibt auf diesem Gerät, bis es verschickt wird – kein Abgleich, keine Sicherung.")
                    .font(.hint)
            }
            Section {
                if !editor.pictures.isEmpty { pictures }
                addPicture
            } header: {
                SectionHeader("Bilder", trailing: editor.pictures.isEmpty ? nil : TestNoteReport.imageCountText(editor.pictures.count))
            }
            Section {
                TextField("Bildschirm", text: $editor.screen)
                    .accessibilityLabel("Wo in Thalia")
            } header: {
                SectionHeader("Wo")
            }
            if showsListLink && !store.notes.isEmpty {
                Section {
                    NavigationLink {
                        TestNotesListView(store: store)
                    } label: {
                        LabeledContent("Alle Testnotizen", value: TestNoteReport.summary(notes: store.notes))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .thaliaCanvas()
        #if os(macOS)
        .safeAreaInset(edge: .bottom) { macButtons }
        #endif
        .task {
            // The keyboard comes up with the sheet (not in the demo's picture).
            guard app?.launch.isDemo != true else { return }
            try? await Task.sleep(for: .milliseconds(400))
            textFocused = true
        }
        #if os(iOS)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            photoItems = []
            Task { await addPhotos(items) }
        }
        #else
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            addFiles(urls)
        }
        #endif
    }

    private var pictures: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                ForEach(editor.pictures) { picture in
                    pictureCell(picture.thumbnail, id: picture.id)
                }
            }
            .padding(.vertical, Space.xs)
        }
    }

    /// One picture with its remove button. Kept out of the `ForEach` closure and capturing only the id: the Release
    /// compiler (Swift 6.3, whole-module) crashed on the nested closure that captured the whole picture.
    private func pictureCell(_ thumbnail: CGImage?, id: UUID) -> some View {
        TestNoteThumbnail(image: thumbnail, size: 108)
            .overlay(alignment: .topTrailing) {
                Button {
                    removePicture(id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.55))
                }
                .buttonStyle(.plain)
                .padding(Space.xs)
                .accessibilityLabel("Bild entfernen")
            }
    }

    private func removePicture(_ id: UUID) {
        withMotion(Motion.tap) { editor.remove(id) }
    }

    @ViewBuilder
    private var addPicture: some View {
        #if os(iOS)
        PhotosPicker(selection: $photoItems, maxSelectionCount: 6, matching: .images) {
            Label("Bild hinzufügen", systemImage: "photo.badge.plus")
        }
        #else
        Button {
            importing = true
        } label: {
            Label("Bild hinzufügen…", systemImage: "photo.badge.plus")
        }
        #endif
    }

    #if os(iOS)
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if savedSummary == nil {
                SheetCancelButton(isDirty: editor.isDirty) { onClose() }
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            if savedSummary == nil {
                Button("Sichern") { save() }
                    .disabled(!editor.canSave)
                    .keyboardShortcut("s", modifiers: .command)
            } else {
                Button("Fertig") { onClose() }
            }
        }
    }
    #else
    private var macButtons: some View {
        HStack(spacing: Space.m) {
            Spacer()
            SheetCancelButton(isDirty: editor.isDirty) { onClose() }
            Button("Sichern") { save() }
                .keyboardShortcut("s", modifiers: .command)
                .buttonStyle(.borderedProminent)
                .tint(Color.accentFill)
                .disabled(!editor.canSave)
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .background(.bar)
    }
    #endif

    private func save() {
        let wasEditing: Bool = editor.isEditing
        guard store.save(editor) != nil else { return }
        if wasEditing {
            onClose()
            return
        }
        textFocused = false
        withMotion(Motion.page) { savedSummary = TestNoteReport.summary(notes: store.notes) }
        // Closes by itself after a moment – „Noch eine Testnotiz“ keeps it open.
        closeTask?.cancel()
        closeTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            onClose()
        }
    }

    // MARK: Saved

    private func confirmation(_ summary: String) -> some View {
        VStack(spacing: Space.l) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 52))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Brand.accent)
                .accessibilityHidden(true)
            VStack(spacing: Space.xs) {
                Text("Gesichert")
                    .font(.cardTitle)
                Text(summary)
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
            }
            VStack(spacing: Space.s) {
                Button("Noch eine Testnotiz") {
                    startAnother()
                }
                .thaliaSecondaryAction()
                Button("Fertig") {
                    closeTask?.cancel()
                    onClose()
                }
                .thaliaPrimaryAction()
                .keyboardShortcut(.defaultAction)
            }
            Text("Alles zusammen unter Einstellungen → „Testnotizen“.")
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .thaliaCanvas()
    }

    /// „Noch eine Testnotiz“. A method, not inline: the Release compiler (Swift 6.3) crashed on `withMotion` nested in
    /// a button's closure in this file.
    private func startAnother() {
        closeTask?.cancel()
        editor.startOver()
        withMotion(Motion.page) { savedSummary = nil }
    }

    // MARK: Pictures

    #if os(iOS)
    private func addPhotos(_ items: [PhotosPickerItem]) async {
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let jpeg = TestNoteImageIO.normalized(data) else { continue }
            withMotion(Motion.tap) { editor.add(jpeg) }
        }
    }
    #else
    private func addFiles(_ urls: [URL]) {
        for url in urls {
            let scoped: Bool = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), let jpeg = TestNoteImageIO.normalized(data) else { continue }
            editor.add(jpeg)
        }
    }
    #endif
}

/// Kv14: the list of every note, newest first, and the ways out. `onClose` nil: pushed (Einstellungen, the note), no ×.
struct TestNotesListView: View {
    let store: TestNoteStore
    var onClose: (() -> Void)?

    @State private var editing: TestNoteEditor?
    @State private var asksClear = false
    @State private var copied = false
    @State private var working = false
    @State private var exporting = false
    @State private var zipDocument: TestNoteZipDocument?
    @State private var zipName = ""
    @State private var failure: String?
    /// Kv14: „An Claude senden“ – running, its result, its setup.
    @State private var sending = false
    @State private var sentText: String?
    @State private var setsUpGitHub = false
    @State private var gitHubTarget: TestNoteGitHub.Target?
    /// Kv14 demo („test-notes-github“): the list opens with „An Claude senden“ einrichten.
    @MainActor static var demoShowsSetup = false
    #if os(macOS)
    @State private var anchor = TestNoteAnchorBox()
    #endif

    var body: some View {
        content
            .navigationTitle("Testnotizen")
            .inlineNavigationTitle()
            .toolbar {
                if let onClose {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton(action: onClose)
                    }
                }
            }
            .sheet(item: $editing) { editor in
                TestNoteSheet(store: store, editor: editor, showsListLink: false) { editing = nil }
            }
            .task {
                gitHubTarget = TestNoteGitHubSender.isSetUp ? TestNoteGitHubSender.target : nil
                if Self.demoShowsSetup {
                    Self.demoShowsSetup = false
                    setsUpGitHub = true
                }
            }
            .sheet(isPresented: $setsUpGitHub) {
                TestNoteGitHubSetupSheet { sendsNow in
                    gitHubTarget = TestNoteGitHubSender.isSetUp ? TestNoteGitHubSender.target : nil
                    if sendsNow && !store.notes.isEmpty { Task { await sendToClaude() } }
                }
            }
            .fileExporter(isPresented: $exporting, document: zipDocument, contentType: .zip, defaultFilename: zipName) { result in
                zipDocument = nil
                if case .success = result { asksClear = true }
            }
            .confirmationDialog("Liste leeren?", isPresented: $asksClear, titleVisibility: .visible) {
                Button("Liste leeren", role: .destructive) {
                    clearAll()
                }
                Button("Behalten", role: .cancel) { }
            } message: {
                Text("Löscht alle Testnotizen und ihre Bilder auf diesem Gerät.")
            }
            .alert("Nicht möglich", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(failure ?? "")
            }
    }

    @ViewBuilder
    private var content: some View {
        if store.notes.isEmpty {
            ContentUnavailableView {
                Label("Noch keine Testnotizen", systemImage: "ladybug")
            } description: {
                Text(TestNotesListView.emptyHint)
            }
            .thaliaCanvas()
        } else {
            List {
                Section {
                    ForEach(store.notes) { note in
                        row(note)
                    }
                    .onDelete { offsets in
                        deleteRows(offsets)
                    }
                } header: {
                    SectionHeader(TestNoteReport.summary(notes: store.notes))
                } footer: {
                    Text("Bleibt auf diesem Gerät, bis es verschickt wird – kein Abgleich, keine Sicherung, nie in Thalias KI-Aufträgen.")
                        .font(.hint)
                }
            }
            .thaliaCanvas()
            .safeAreaInset(edge: .bottom) { actions }
        }
    }

    static var emptyHint: String {
        #if os(macOS)
        return "Hilfe → „Testnotiz hinzufügen…“ (⌃⌘T) nimmt das vordere Fenster auf und öffnet eine neue Testnotiz."
        #else
        return "Der Knopf mit dem Marienkäfer (oder Schütteln) nimmt den Bildschirm auf und öffnet eine neue Testnotiz."
        #endif
    }

    private func row(_ note: TestNote) -> some View {
        let id: UUID = note.id
        return Button {
            editing = TestNoteEditor(note: note, store: store)
        } label: {
            HStack(alignment: .top, spacing: Space.m) {
                TestNoteThumbnail(image: note.images.first.flatMap { store.thumbnail($0) }, size: 56)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(note.trimmedText.isEmpty ? TestNoteReport.noText : note.trimmedText)
                        .font(.rowTitle)
                        .foregroundStyle(note.trimmedText.isEmpty ? Color.textSecondary : Color.primary)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                    Text(TestNoteReport.rowMeta(note))
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Bearbeiten", systemImage: "pencil") {
                editing = TestNoteEditor(note: note, store: store)
            }
            Button("Text kopieren", systemImage: "doc.on.doc") {
                Clipboard.copy(note.trimmedText)
            }
            Divider()
            Button("Löschen", systemImage: "trash", role: .destructive) {
                deleteNote(id)
            }
        }
    }

    // The actions that animate are methods, not inline closures: the Release compiler (Swift 6.3, whole-module) crashed
    // on `withMotion` nested in a button's or a task's closure in this file.
    private func deleteNote(_ id: UUID) {
        withMotion(Motion.tap) { store.delete([id]) }
    }

    private func deleteRows(_ offsets: IndexSet) {
        let ids: [UUID] = offsets.compactMap { store.notes.indices.contains($0) ? store.notes[$0].id : nil }
        withMotion(Motion.tap) { store.delete(ids) }
    }

    private func clearAll() {
        withMotion(Motion.tap) { store.deleteAll() }
    }

    // MARK: Ways out

    private var actions: some View {
        VStack(spacing: Space.s) {
            Button {
                if gitHubTarget == nil {
                    setsUpGitHub = true
                } else {
                    Task { await sendToClaude() }
                }
            } label: {
                HStack(spacing: Space.s) {
                    if sending {
                        ProgressView()
                            .controlSize(.small)
                        Text("Wird gesendet …")
                    } else {
                        Label(gitHubTarget == nil ? "An Claude senden…" : "An Claude senden", systemImage: "paperplane.fill")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
            .disabled(sending || working)
            .contextMenu {
                Button("Einrichten…", systemImage: "gearshape") { setsUpGitHub = true }
            }
            Button {
                copyForChat()
            } label: {
                Label(copied ? "Kopiert – jetzt im Chat einsetzen" : "Für den Chat kopieren",
                      systemImage: copied ? "checkmark" : "doc.on.clipboard")
                    .frame(maxWidth: .infinity)
            }
            .thaliaSecondaryAction()
            HStack(spacing: Space.s) {
                Button {
                    Task { await share() }
                } label: {
                    Label("Teilen…", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .thaliaSecondaryAction()
                #if os(macOS)
                .background(TestNoteShareAnchor(box: anchor))
                #endif
                Button {
                    Task { await saveFile() }
                } label: {
                    Label("Als Datei sichern…", systemImage: "doc.zipper")
                        .frame(maxWidth: .infinity)
                }
                .thaliaSecondaryAction()
            }
            .disabled(working || sending)
            if let sentText {
                Label(sentText, systemImage: "checkmark.circle.fill")
                    .font(.hint)
                    .foregroundStyle(Color.statusGreen)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let gitHubTarget {
                Button {
                    setsUpGitHub = true
                } label: {
                    Text("Geht an „\(gitHubTarget.fullName)“ (privat) · Ändern…")
                        .font(.hint)
                        .foregroundStyle(Color.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.plain)
            } else {
                Text(TestNotesListView.waysHint)
                    .font(.hint)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .background(.bar)
    }

    static let waysHint = "„An Claude senden“ schickt Text und Bilder über das private Testnotizen-Repository in den Chat – einmal einrichten, für alle Binisoft-Apps. Sonst: kopieren, teilen oder als ZIP sichern."

    /// Kv14: „An Claude senden“ – every note to the private repository; afterwards „Liste leeren?“.
    private func sendToClaude() async {
        guard !sending, !store.notes.isEmpty else { return }
        sending = true
        sentText = nil
        defer { sending = false }
        do {
            let pull: TestNoteGitHub.Pull = try await TestNoteGitHubSender.send(store)
            withMotion(Motion.tap) { sentText = "Gesendet – Claude bekommt es über Pull Request #\(pull.number)." }
            Task { await afterSending() }
        } catch {
            failure = error.localizedDescription
        }
    }

    /// After a sending: „Liste leeren?“, then the sent line goes.
    private func afterSending() async {
        try? await Task.sleep(for: .seconds(1.2))
        asksClear = true
        try? await Task.sleep(for: .seconds(6))
        withMotion(Motion.tap) { sentText = nil }
    }

    private func copyForChat() {
        Clipboard.copy(TestNoteExporter.report(store))
        withMotion(Motion.tap) { copied = true }
        Task { await afterCopying() }
    }

    private func afterCopying() async {
        try? await Task.sleep(for: .seconds(1.2))
        asksClear = true
        try? await Task.sleep(for: .seconds(2))
        withMotion(Motion.tap) { copied = false }
    }

    private func share() async {
        working = true
        defer { working = false }
        do {
            let package: TestNoteExportPackage = try await TestNoteExporter.package(store)
            #if os(iOS)
            TestNoteShare.present(text: package.report, files: package.images) { completed in
                if completed { asksClear = true }
            }
            #else
            TestNoteShare.present(text: package.report, files: package.images, from: anchor.view) { completed in
                if completed { asksClear = true }
            }
            #endif
        } catch {
            failure = "Die Testnotizen ließen sich nicht zum Teilen vorbereiten: \(error.localizedDescription)"
        }
    }

    private func saveFile() async {
        working = true
        defer { working = false }
        do {
            let package: TestNoteExportPackage = try await TestNoteExporter.package(store)
            let url: URL = try await TestNoteExporter.zip(package)
            let data: Data = try Data(contentsOf: url)
            zipDocument = TestNoteZipDocument(data: data)
            zipName = url.deletingPathExtension().lastPathComponent
            exporting = true
        } catch {
            failure = "Die ZIP-Datei ließ sich nicht anlegen: \(error.localizedDescription)"
        }
    }
}

/// Kv14: a note's picture, small (a placeholder without one).
struct TestNoteThumbnail: View {
    let image: CGImage?
    let size: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "text.bubble")
                    .font(.title3)
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.surfaceInset)
            }
        }
        .frame(width: image == nil ? size : size * TestNoteThumbnail.ratio(image), height: size)
        .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(Color.hairline)
        }
        .accessibilityHidden(true)
    }

    /// Width to height, between a tall phone screen and a wide window.
    private static func ratio(_ image: CGImage?) -> CGFloat {
        guard let image, image.height > 0 else { return 1 }
        return min(1.6, max(0.46, CGFloat(image.width) / CGFloat(image.height)))
    }
}

/// Kv14: „Als Datei sichern…“ – the ZIP folder for the save panel.
struct TestNoteZipDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.zip] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Kv14: „An Claude senden“ einrichten – the private test-notes repository every Binisoft app shares and a token for only
/// that repository. Checked (reachable and private) before it is kept, in the keychain item all Binisoft apps read.
struct TestNoteGitHubSetupSheet: View {
    /// After „Prüfen und senden“ (true) or „Ausschalten“ (false).
    var onDone: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var repository = ""
    @State private var token = ""
    @State private var checking = false
    @State private var problem: String?
    @State private var savedTarget: TestNoteGitHub.Target?

    private static let newRepository = URL(string: "https://github.com/new")
    private static let newToken = URL(string: "https://github.com/settings/personal-access-tokens/new")

    private var cleanToken: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Thalia legt Text, Bilder und das Protokoll im privaten Testnotizen-Repository ab und schreibt sie als Kommentar an den Pull Request „Thalia: Testnotizen“. Claude folgt diesem Pull Request – die Testnotizen kommen im Chat an, ohne Kopieren.",
                          systemImage: "paperplane")
                    Label("Gilt für alle Binisoft-Apps: einmal einrichten, in jeder App senden. Nur auf Knopfdruck; Thalia nimmt nur ein privates Repository, der Token bleibt im Schlüsselbund (auch iCloud-Schlüsselbund).",
                          systemImage: "lock")
                }
                .font(.rowDetail)
                Section {
                    step(1, "„Neues Repository“: Name „test-notes“, **Private** wählen → „Create repository“ (einmal für alle Apps – schon da? Dann weiter mit 3).")
                    if let url = Self.newRepository {
                        Link(destination: url) { Label("Neues Repository auf GitHub", systemImage: "plus.rectangle.on.folder") }
                    }
                    step(2, "„Neuer Token“: Name „Binisoft Testnotizen“ · Repository access „Only select repositories“ → „test-notes“ · Permissions → Repository permissions: „Contents“ und „Pull requests“ auf „Read and write“ → „Generate token“ → kopieren.")
                    if let url = Self.newToken {
                        Link(destination: url) { Label("Neuer Token auf GitHub", systemImage: "key") }
                    }
                    step(3, "Unten Repository und Token einsetzen → „Prüfen und senden“.")
                    step(4, "Claude im Chat sagen, dass das Repository steht – ab dann kommt jede Sendung dort von selbst an.")
                } header: {
                    SectionHeader("Einmal einrichten")
                }
                Section {
                    TextField("Repository, z. B. sam/test-notes", text: $repository)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                        .onChange(of: repository) { _, _ in problem = nil }
                    SecureField(savedTarget == nil ? "Token einsetzen" : "Token (gesichert – leer lassen zum Behalten)", text: $token)
                        .onChange(of: token) { _, _ in problem = nil }
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle")
                            .font(.rowDetail)
                            .foregroundStyle(Color.statusOrange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if savedTarget != nil {
                        Button(role: .destructive) {
                            TestNoteGitHubSender.turnOff()
                            onDone(false)
                            dismiss()
                        } label: {
                            Label("Ausschalten – in allen Binisoft-Apps", systemImage: "xmark.circle")
                        }
                    }
                } header: {
                    SectionHeader("Verbindung")
                }
            }
            .formStyle(.grouped)
            .disabled(checking)
            .navigationTitle("An Claude senden")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: !cleanToken.isEmpty) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if checking {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("Prüfen und senden") {
                            Task { await save() }
                        }
                        .disabled(repository.trimmingCharacters(in: .whitespaces).isEmpty || (cleanToken.isEmpty && savedTarget == nil))
                        .keyboardShortcut(.defaultAction)
                    }
                }
            }
        }
        .thaliaSheetFrame(width: 560, height: 720)
        .task {
            savedTarget = TestNoteGitHubSender.isSetUp ? TestNoteGitHubSender.target : nil
            if repository.isEmpty, let savedTarget { repository = savedTarget.fullName }
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        Label {
            Text(LocalizedStringKey(text))
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "\(number).circle.fill")
                .foregroundStyle(Brand.accent)
        }
        .font(.rowDetail)
    }

    private func save() async {
        guard let target = TestNoteGitHub.Target(repository) else {
            problem = "Bitte das Repository als „Name/Repository“ eintragen, z. B. sam/test-notes."
            return
        }
        let chosen: String? = cleanToken.isEmpty ? TestNoteGitHubSender.savedToken : cleanToken
        guard let chosen, TestNoteGitHub.isToken(chosen) else {
            problem = "Das sieht nicht wie ein GitHub-Token aus – bitte genau den kopierten Text einsetzen (er beginnt mit „github_pat_“)."
            return
        }
        checking = true
        defer { checking = false }
        do {
            try await TestNoteGitHubSender.setUp(target: target, token: chosen)
            onDone(true)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

extension AppModel {
    /// Kv14: where a test note was started – the page and the open sheet („Woche · Woche abschließen“), the tour, or
    /// „Thalia einrichten“.
    var testNoteScreen: String {
        if let tourModel {
            return TestNoteContext.screen(["Tour", tourModel.sheet.flatMap { TestNoteContext.sheetTitle(forID: $0.id) }])
        }
        if onboarding != nil { return "Thalia einrichten" }
        #if os(macOS)
        let page: AppTab = sidebar ?? tab
        #else
        let page: AppTab = tab
        #endif
        return TestNoteContext.screen([AppModel.testNotePageName(page), sheet.flatMap { TestNoteContext.sheetTitle(forID: $0.id) }])
    }

    static func testNotePageName(_ tab: AppTab) -> String {
        switch tab {
        case .today: return "Heute"
        case .week: return "Woche"
        case .goals: return "Ziele"
        case .review: return "Rückblick"
        }
    }
}
#endif
