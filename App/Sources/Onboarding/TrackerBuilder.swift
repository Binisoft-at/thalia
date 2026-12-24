import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 2 (App 1, step 4): "Eigener Punkt" – one tracker of the onboarding's draft: a title (a yes/no question about
// one's own behaviour), its kind with a short example per kind (`TrackerKind.example`) and the kind's parameters – days,
// times per week, number + unit + day or week, a limit, a time, a Health type, a list kind, a result with its target.
// It edits a copy; "Fertig" hands it back (`OnboardingModel.saveTracker`), nothing is created before "Thalia einrichten".

/// "Eigener Punkt" (new) or a chosen tracker's details (edit).
struct TrackerBuilder: View {
    let isNew: Bool
    let onSave: (TrackerDraft) -> Void
    var onDelete: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var tracker: TrackerDraft
    private let original: TrackerDraft

    init(tracker: TrackerDraft?, onSave: @escaping (TrackerDraft) -> Void, onDelete: (() -> Void)? = nil) {
        let start: TrackerDraft = tracker ?? TrackerDraft.make(.abhaken)
        isNew = tracker == nil
        original = start
        _tracker = State(initialValue: start)
        self.onSave = onSave
        self.onDelete = onDelete
    }

    var body: some View {
        NavigationStack {
            Form {
                titleSection
                kindSection
                TrackerParameterSections(tracker: $tracker)
                summarySection
                if onDelete != nil && !isNew {
                    deleteSection
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "Eigener Punkt" : "Punkt bearbeiten")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: isDirty) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { save() }
                        .disabled(!canSave)
                }
            }
        }
        .thaliaSheetFrame(width: 540, height: 720)
        // A swipe down doesn't drop a configured point – „Abbrechen“ asks first.
        .interactiveDismissDisabled(isDirty)
    }

    private var isDirty: Bool { tracker != original }

    private var trimmedTitle: String {
        tracker.title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool { !trimmedTitle.isEmpty }

    // MARK: Sections

    private var titleSection: some View {
        Section {
            TextField("Titel", text: $tracker.title, prompt: Text(titlePrompt))
            TextField("Was zählt als erledigt? (optional)", text: $tracker.details, axis: .vertical)
                .lineLimit(1...4)
        } header: {
            Text("Punkt")
        } footer: {
            Text("Eine Ja/Nein-Frage über dein eigenes Verhalten, z. B. „30 Minuten gelesen“.")
        }
    }

    /// The prompt follows the kind ("Vor 23:00 im Bett" for a time …).
    private var titlePrompt: String {
        switch tracker.kind {
        case .abhaken: return "Training gemacht"
        case .proWoche: return "Freunde getroffen"
        case .menge: return "20 Seiten gelesen"
        case .limit: return "Höchstens 2 Kaffee"
        case .uhrzeit: return "Vor 23:00 im Bett"
        case .appleHealth: return "10.000 Schritte"
        case .liste: return "Bücher lesen"
        case .jahresergebnis: return "Projekt abgeschlossen"
        case .optional: return "Spaziergang"
        }
    }

    private var kindSection: some View {
        Section {
            NavigationLink {
                TrackerKindList(selected: tracker.kind) { kind in
                    choose(kind)
                }
            } label: {
                HStack(spacing: Space.m) {
                    Image(systemName: tracker.kind.symbol)
                        .foregroundStyle(Brand.accent)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(tracker.kind.title)
                            .font(.rowTitle)
                        Text(tracker.kind.example)
                            .font(.rowMeta)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        } header: {
            Text("Art")
        }
    }

    private var summarySection: some View {
        Section {
            Label(tracker.summary, systemImage: tracker.symbol)
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
        } header: {
            Text("So wird es angelegt")
        }
    }

    private var deleteSection: some View {
        Section {
            Button(role: .destructive) {
                onDelete?()
                dismiss()
            } label: {
                Label("Punkt entfernen", systemImage: "trash")
            }
        }
    }

    // MARK: Actions

    private func choose(_ kind: TrackerKind) {
        guard kind != tracker.kind else { return }
        tracker.applyDefaults(for: kind)
    }

    private func save() {
        guard canSave else { return }
        var saved: TrackerDraft = tracker
        saved.title = trimmedTitle
        saved.details = saved.details.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(saved)
        dismiss()
    }
}

// MARK: - The kinds

/// The nine kinds, each with its example – a tap picks one and goes back.
struct TrackerKindList: View {
    let selected: TrackerKind
    let onPick: (TrackerKind) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(TrackerKind.allCases, id: \.self) { kind in
                Button {
                    onPick(kind)
                    dismiss()
                } label: {
                    row(kind)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(kind == selected ? .isSelected : [])
            }
        }
        .navigationTitle("Art")
        .inlineNavigationTitle()
    }

    private func row(_ kind: TrackerKind) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: kind.symbol)
                .font(.body)
                .foregroundStyle(Brand.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(kind.title)
                    .font(.rowTitle)
                    .foregroundStyle(.primary)
                Text(kind.example)
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if kind == selected {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Brand.accent)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, Space.xxs)
        .contentShape(Rectangle())
    }
}

// MARK: - The parameters of a kind

/// The sections of the kind's parameters (only those the kind uses).
struct TrackerParameterSections: View {
    @Binding var tracker: TrackerDraft

    var body: some View {
        switch tracker.kind {
        case .abhaken, .optional:
            daysSection(footer: tracker.kind == .optional ? "Zählt nie in die Wertung – nur zum Festhalten." : nil)
        case .proWoche:
            timesSection
        case .menge, .limit:
            amountSection
            if !tracker.perWeek {
                daysSection(footer: nil)
            }
        case .uhrzeit:
            timeSection
            daysSection(footer: nil)
        case .appleHealth:
            healthSection
            daysSection(footer: nil)
        case .liste:
            listSection
        case .jahresergebnis:
            resultSection
        }
    }

    // Days

    private func daysSection(footer: String?) -> some View {
        Section {
            OnboardingWeekdayPicker(mask: $tracker.days)
        } header: {
            Text("Tage")
        } footer: {
            Text(footer ?? "Ohne gewählten Tag gilt er jeden Tag.")
        }
    }

    // Times per week

    private var timesSection: some View {
        Section {
            Stepper(value: timesBinding, in: 1...7) {
                Text(Format.count(tracker.effectiveTimesPerWeek, "Mal", "Mal") + " pro Woche")
                    .monospacedDigit()
            }
        } header: {
            Text("Wie oft")
        } footer: {
            Text("An beliebigen Tagen – die Woche zählt, nicht der einzelne Tag.")
        }
    }

    private var timesBinding: Binding<Int> {
        Binding(
            get: { tracker.effectiveTimesPerWeek },
            set: { tracker.timesPerWeek = min(7, max(1, $0)) }
        )
    }

    // An amount or a limit

    private var amountSection: some View {
        Section {
            OnboardingNumberField(title: tracker.kind == .limit ? "Höchstens" : "Mindestens", value: $tracker.amount,
                                  unit: tracker.unit)
            TextField("Einheit", text: $tracker.unit, prompt: Text(tracker.kind == .limit ? "Tassen" : "Seiten"))
            SuggestionChips(suggestions: OnboardingUnits.choices, typed: "", selected: tracker.unit, limit: 8) { unit in
                tracker.unit = unit
            }
            Picker("Zeitraum", selection: $tracker.perWeek) {
                Text("pro Tag").tag(false)
                Text("pro Woche").tag(true)
            }
            .pickerStyle(.segmented)
        } header: {
            Text(tracker.kind == .limit ? "Grenze" : "Menge")
        } footer: {
            Text(tracker.perWeek ? "Die Summe der Woche zählt." : "Jeder Tag zählt für sich.")
        }
    }

    // A time

    private var timeSection: some View {
        Section {
            DatePicker("Uhrzeit", selection: timeBinding, displayedComponents: .hourAndMinute)
            Picker("Bedingung", selection: $tracker.atMost) {
                Text("spätestens").tag(true)
                Text("frühestens").tag(false)
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Uhrzeit")
        } footer: {
            Text(tracker.atMost ? "Erfüllt, wenn es vor dieser Uhrzeit war." : "Erfüllt, wenn es nach dieser Uhrzeit war.")
        }
    }

    private var timeBinding: Binding<Date> {
        Binding(
            get: {
                let minutes: Int = Int(tracker.timeMinutes ?? 1380)
                var components = DateComponents()
                components.hour = minutes / 60
                components.minute = minutes % 60
                return Calendar.current.date(from: components) ?? Date()
            },
            set: { date in
                let parts: DateComponents = Calendar.current.dateComponents([.hour, .minute], from: date)
                let minutes: Int = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
                tracker.timeMinutes = Double(minutes)
            }
        )
    }

    // Apple Health

    private var healthSection: some View {
        Section {
            Picker("Wert", selection: healthBinding) {
                ForEach(HealthKind.allCases, id: \.self) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            if tracker.health == .bedtime {
                DatePicker("Spätestens", selection: timeBinding, displayedComponents: .hourAndMinute)
            } else {
                OnboardingNumberField(title: tracker.atMost ? "Höchstens" : "Mindestens", value: $tracker.amount,
                                      unit: tracker.measureUnit)
                Toggle("Höchstens statt mindestens", isOn: $tracker.atMost)
            }
        } header: {
            Text("Apple Health")
        } footer: {
            Text("Der Wert kommt aus Apple Health auf dem iPhone. Ohne Ziel wird er nur angezeigt.")
        }
    }

    private var healthBinding: Binding<HealthKind> {
        Binding(
            get: { tracker.health },
            set: { tracker.setHealthKind($0) }
        )
    }

    // A list

    private var listSection: some View {
        Section {
            Picker("Liste", selection: $tracker.listKind) {
                ForEach(ListItem.kindSuggestions, id: \.self) { kind in
                    Text(kind).tag(kind)
                }
            }
            OnboardingNumberField(title: "Im Zieljahr", value: $tracker.resultTarget, unit: tracker.effectiveResultUnit)
            OnboardingNumberField(title: "Pro Tag (optional)", value: $tracker.amount, unit: tracker.measureUnit)
            if (tracker.amount ?? 0) > 0 {
                OnboardingWeekdayPicker(mask: $tracker.days)
            }
        } header: {
            Text("Liste")
        } footer: {
            Text("Fertige Einträge zählen fürs Jahresergebnis. Mit einer Menge pro Tag kommt ein Punkt für jeden Tag dazu.")
        }
    }

    // A result for the goal year

    private var resultSection: some View {
        Section {
            Picker("Art", selection: $tracker.resultKind) {
                ForEach(GoalResult.Kind.allCases, id: \.self) { kind in
                    Text(kind.label).tag(kind.rawValue)
                }
            }
            .pickerStyle(.segmented)
            TextField("Ergebnis", text: $tracker.resultTitle, prompt: Text(tracker.title.isEmpty ? "z. B. Projekte abgeschlossen" : tracker.title))
            if tracker.resultKindValue != .check {
                OnboardingNumberField(title: "Ziel", value: $tracker.resultTarget, unit: tracker.resultUnit)
                TextField("Einheit", text: $tracker.resultUnit, prompt: Text(tracker.resultKindValue == .value ? "kg" : "Projekte"))
            }
            if tracker.resultKindValue == .value {
                OnboardingNumberField(title: "Wert am Start", value: $tracker.resultStart, unit: tracker.resultUnit)
                Toggle("Nach unten (z. B. ein Gewicht)", isOn: $tracker.atMost)
            }
        } header: {
            Text("Jahresergebnis")
        } footer: {
            Text(resultFooter)
        }
    }

    private var resultFooter: String {
        switch tracker.resultKindValue {
        case .check: return "Einmal abgehakt, ist es geschafft."
        case .count: return "Jeder Eintrag zählt dazu, bis das Ziel erreicht ist."
        case .value: return "Der letzte Wert zählt – vom Start bis zum Ziel."
        }
    }
}

/// The units offered as chips (Core's list without the empty one, "Uhrzeit" and "Text" – those are other kinds).
enum OnboardingUnits {
    static var choices: [String] {
        Units.choices.filter { !$0.isEmpty && $0 != "Uhrzeit" && $0 != "Text" }
    }
}

// MARK: - Small controls

/// A number typed in a row ("Mindestens   20 Seiten"); empty means none.
struct OnboardingNumberField: View {
    let title: String
    @Binding var value: Double?
    var unit: String = ""
    @State private var text = ""
    @State private var loaded = false

    var body: some View {
        HStack(spacing: Space.s) {
            Text(title)
            Spacer(minLength: Space.m)
            TextField(title, text: $text, prompt: Text("–"))
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .decimalKeyboard()
                .frame(maxWidth: 120)
                .labelsHidden()
                .onChange(of: text) { _, typed in
                    take(typed)
                }
            if !unit.isEmpty {
                Text(unit)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let value { text = Format.number(value, decimals: 2) }
    }

    private func take(_ typed: String) {
        let trimmed: String = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            value = nil
            return
        }
        if let number = Format.parse(trimmed), number.isFinite, number >= 0 {
            value = number
        }
    }
}

/// Seven weekday buttons (Mo … So) over a `DayMask`.
struct OnboardingWeekdayPicker: View {
    @Binding var mask: DayMask

    var body: some View {
        HStack(spacing: Space.xs) {
            ForEach(Weekday.allCases, id: \.self) { day in
                let isOn: Bool = mask.contains(day)
                Button(day.short) {
                    mask = DayMask(rawValue: mask.rawValue ^ day.bit)
                }
                .buttonStyle(.bordered)
                .tint(isOn ? Brand.accent : .secondary)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(day.name)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}
