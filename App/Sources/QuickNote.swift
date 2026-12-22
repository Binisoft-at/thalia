import SwiftUI
import ThaliaCore

// MARK: Quick note (Kv11)

/// What a quick note from a long press is about (Kv11: "Notiz…" on every item).
enum QuickNoteTarget {
    /// The item's note of that day – the same note as in "Details und Notiz", shown as "mit Notiz" on the row.
    case item(PlanItem, DayKey)
    /// Things without a note of their own (measures, goals, books, categories): a day note that starts with the
    /// title ("Gewicht: nach dem Urlaub"), so it shows under the day's notes and in the week's report.
    case topic(title: String, day: DayKey)

    var day: DayKey {
        switch self {
        case .item(_, let day), .topic(_, let day): day
        }
    }

    var title: String {
        switch self {
        case .item(let item, _): item.title
        case .topic(let title, _): title
        }
    }

    var id: String {
        switch self {
        case .item(let item, let day): "quick-note-item-\(item.uuid.uuidString)-\(day.string)"
        case .topic(let title, let day): "quick-note-topic-\(title)-\(day.string)"
        }
    }
}

/// A small sheet with only a text field, focused at once – Return/⌘S or "Sichern" stores it.
struct QuickNoteSheet: View {
    let target: QuickNoteTarget
    @Environment(AppModel.self) private var app

    var body: some View {
        switch target {
        case .item(let item, let day):
            WeekReader(week: WeekKey(item.weekKey) ?? day.week, today: app.today) { context in
                ItemQuickNoteForm(item: item, day: context.week.contains(day) ? day : context.week.monday, context: context)
            }
        case .topic(let title, let day):
            TopicQuickNoteForm(title: title, day: day)
        }
    }
}

/// The item's note of the day: prefilled when one exists, emptied text removes it.
private struct ItemQuickNoteForm: View {
    let item: PlanItem
    let day: DayKey
    let context: WeekContext
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var loaded = false

    private var stored: String { context.markNote(item, on: day) }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isDirty: Bool { loaded && trimmed != stored.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        QuickNoteChrome(title: stored.isEmpty ? "Notiz" : "Notiz bearbeiten", subject: item.title, day: day,
                        placeholder: "Was war heute dabei?", text: $text, isDirty: isDirty, canSave: isDirty,
                        footer: "Steht beim Punkt und in „Details und Notiz“.", onSave: save)
            .onAppear {
                guard !loaded else { return }
                text = stored
                loaded = true
            }
    }

    /// Like "Details und Notiz": the mark stays as it is; a ✓ from a connected app is kept (R23, v10).
    private func save() {
        let derived: Mark? = context.isDerivedMark(item, on: day) ? context.mark(item, on: day) : nil
        app.store.setMarkNote(trimmed, item: item, day: day, derived: derived)
        app.toasts.show(trimmed.isEmpty ? "Notiz entfernt" : "Notiz gesichert", symbol: "note.text")
        dismiss()
    }
}

/// A day note "Titel: Text" (kind "Beobachtung").
private struct TopicQuickNoteForm: View {
    let title: String
    let day: DayKey
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        QuickNoteChrome(title: "Notiz", subject: title, day: day, placeholder: "Was ist dir aufgefallen?", text: $text,
                        isDirty: !trimmed.isEmpty, canSave: !trimmed.isEmpty,
                        footer: "Wird eine Notiz des Tages: „\(title): …“.", onSave: save)
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        app.store.addNote(day: day, kind: .observation, text: "\(title): \(trimmed)")
        app.toasts.show("Notiz gesichert", symbol: "note.text")
        dismiss()
    }
}

/// Title, subject line, the focused field and the two buttons – shared by both kinds.
private struct QuickNoteChrome: View {
    let title: String
    let subject: String
    let day: DayKey
    let placeholder: String
    @Binding var text: String
    let isDirty: Bool
    let canSave: Bool
    let footer: String
    let onSave: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(placeholder, text: $text, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focused)
                        .submitLabel(.done)
                } header: {
                    Text(subject)
                        .lineLimit(2)
                } footer: {
                    Text(footer)
                }
            }
            .formStyle(.grouped)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(captureTitle(title, day: day, today: app.today))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: isDirty) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", action: onSave)
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(!canSave)
                }
            }
            // A moment after appearing: a focus set while the sheet still slides in can get lost.
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                focused = true
            }
        }
        .unsavedInput(isDirty, in: app)
        .thaliaSheetFrame(width: 420, height: 300)
    }
}
