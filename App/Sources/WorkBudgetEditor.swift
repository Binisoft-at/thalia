import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv13: „Arbeitszeit und Projekte“ – the editor of a `budget` field in step 4 of „Woche mit Thalia planen“. Three blocks:
// the available working time (hours typed in plus hours from units, added up), the units, and the projects with their
// results or targets and the hours of each kind given to them; a line at the end says how much is given and still free.
// Every change saves the whole budget for the planned week; without a change the week before's applies („wie KW52“).
// The names (the hours, the units, the factor) are the person's own: „Namen und Einheiten…“.

struct WorkBudgetEditor: View {
    let onChange: (WorkBudget) -> Void
    @State private var budget: WorkBudget
    @State private var showsSetup = false
    @Environment(AppModel.self) private var app

    /// `start`: the field's value (nil: a new budget from `projects`, the work goal's categories).
    init(start: WorkBudget?, projects: [String], onChange: @escaping (WorkBudget) -> Void) {
        self.onChange = onChange
        _budget = State(initialValue: start ?? WorkBudget.starter(projects: projects))
    }

    var body: some View {
        let kinds: [WorkBudget.HourKind] = budget.hourKinds
        VStack(alignment: .leading, spacing: Space.m) {
            availableBlock(kinds)
            if !budget.units.isEmpty {
                unitsBlock
            }
            projectsBlock(kinds)
            givenLine(kinds)
            Button {
                showsSetup = true
            } label: {
                Label("Namen und Einheiten…", systemImage: "slider.horizontal.3")
            }
            .font(.rowDetail.weight(.semibold))
            .buttonStyle(.borderless)
            .tint(Brand.accent)
            .frame(minHeight: 44)
        }
        .sheet(isPresented: $showsSetup) {
            WorkBudgetSetupSheet(budget: budget) { edited in
                update { $0 = edited }
            }
            .thaliaLocalSheet(app)
        }
    }

    // MARK: Blocks

    private func availableBlock(_ kinds: [WorkBudget.HourKind]) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            blockHead("Verfügbare Arbeitszeit", value: "\(WorkBudget.text(budget.totalAvailable)) PH")
            WorkBudgetNumberRow(label: WorkBudget.clean(budget.directLabel, fallback: WorkBudget.defaultDirectLabel),
                                value: budget.directHours, unit: "PH") { value in
                update { $0.directHours = value }
            }
            ForEach(kinds.filter { $0.units != nil }) { (kind: WorkBudget.HourKind) in
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text(kind.label)
                        .font(.rowDetail)
                    Spacer(minLength: Space.s)
                    Text(formula(kind))
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                    Text("\(WorkBudget.text(kind.available)) PH")
                        .font(.rowDetail.weight(.semibold))
                        .monospacedDigit()
                }
                .frame(minHeight: 32)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(Space.s)
        .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
    }

    private var unitsBlock: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            blockHead(WorkBudget.clean(budget.unitsTitle, fallback: WorkBudget.defaultUnitsTitle),
                      value: budget.totalUnits.map { "\(WorkBudget.text($0)) geplant" })
            ForEach(budget.units) { (units: WorkBudget.Units) in
                WorkBudgetNumberRow(label: WorkBudget.clean(units.label, fallback: "Einheiten"), value: units.count,
                                    unit: units.givesHours ? "= \(WorkBudget.text(units.hours ?? 0)) PH" : nil) { value in
                    update { budget in
                        guard let index = budget.units.firstIndex(where: { $0.id == units.id }) else { return }
                        budget.units[index].count = value
                    }
                }
            }
        }
        .padding(Space.s)
        .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
    }

    private func projectsBlock(_ kinds: [WorkBudget.HourKind]) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            blockHead("Projekte", value: nil)
            ForEach(budget.projects) { (project: WorkBudget.Project) in
                WorkBudgetProjectCard(project: project, kinds: kinds) { edited in
                    update { budget in
                        guard let index = budget.projects.firstIndex(where: { $0.id == project.id }) else { return }
                        budget.projects[index] = edited
                    }
                } onDelete: {
                    withMotion(Motion.tap) {
                        update { $0.projects.removeAll { $0.id == project.id } }
                    }
                }
            }
            Button {
                withMotion(Motion.tap) {
                    update { $0.projects.append(WorkBudget.Project(title: "Projekt \($0.projects.count + 1)")) }
                }
            } label: {
                Label("Projekt hinzufügen", systemImage: "plus")
            }
            .font(.rowDetail.weight(.semibold))
            .buttonStyle(.borderless)
            .tint(Brand.accent)
            .frame(minHeight: 44)
        }
    }

    private func givenLine(_ kinds: [WorkBudget.HourKind]) -> some View {
        let over: Bool = budget.isOverbooked
        let parts: [String] = kinds.map { "\($0.label) \(WorkBudget.text(budget.assigned($0.id))) von \(WorkBudget.text($0.available))" }
        let free: String = budget.totalFree >= 0
            ? "frei: \(WorkBudget.text(budget.totalFree)) PH"
            : "\(WorkBudget.text(-budget.totalFree)) PH mehr verteilt als verfügbar"
        return Label {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Verteilt: " + parts.joined(separator: " · "))
                    .font(.rowDetail)
                    .fixedSize(horizontal: false, vertical: true)
                Text(free)
                    .font(.rowDetail.weight(.semibold))
                    .foregroundStyle(over ? Color.statusOrange : Color.textSecondary)
            }
        } icon: {
            Image(systemName: over ? "exclamationmark.triangle.fill" : "chart.pie")
                .foregroundStyle(over ? Color.statusOrange : Color.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func blockHead(_ title: String, value: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.rowDetail.weight(.semibold))
                .foregroundStyle(Color.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.s)
            if let value {
                Text(value)
                    .font(.rowTitle.weight(.semibold))
                    .monospacedDigit()
            }
        }
    }

    /// "8 × 0,6".
    private func formula(_ kind: WorkBudget.HourKind) -> String {
        guard let units = kind.units, let factor = units.hoursPerUnit else { return "" }
        return "\(WorkBudget.text(units.count ?? 0)) × \(WorkBudget.text(factor)) ="
    }

    private func update(_ change: (inout WorkBudget) -> Void) {
        var edited: WorkBudget = budget
        change(&edited)
        guard edited != budget else { return }
        budget = edited
        onChange(edited)
    }
}

/// A label with a number field ("Fokus-PH [20] PH").
struct WorkBudgetNumberRow: View {
    let label: String
    let value: Double?
    let unit: String?
    let onChange: (Double?) -> Void
    @State private var text: String

    init(label: String, value: Double?, unit: String?, onChange: @escaping (Double?) -> Void) {
        self.label = label
        self.value = value
        self.unit = unit
        self.onChange = onChange
        _text = State(initialValue: value.map { WorkBudget.text($0) } ?? "")
    }

    var body: some View {
        HStack(alignment: .center, spacing: Space.s) {
            Text(label)
                .font(.rowDetail)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s)
            WorkBudgetNumberField(label: label, text: textBinding)
            if let unit {
                Text(unit)
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize()
            }
        }
        .frame(minHeight: 36)
    }

    private var textBinding: Binding<String> {
        let report: (Double?) -> Void = onChange
        return Binding(get: { text }, set: { typed in
            text = typed
            report(WorkBudget.number(typed))
        })
    }
}

/// The small number input (decimal pad on iPhone and iPad).
struct WorkBudgetNumberField: View {
    let label: String
    @Binding var text: String

    var body: some View {
        #if os(iOS)
        TextField(label, text: $text, prompt: Text("0"))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .font(.rowTitle)
            .monospacedDigit()
            .textFieldStyle(.plain)
            .padding(.horizontal, Space.s)
            .padding(.vertical, Space.xs)
            .frame(width: 80)
            .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: Radius.control, style: .continuous))
            .accessibilityLabel(label)
        #else
        TextField(label, text: $text, prompt: Text("0"))
            .multilineTextAlignment(.trailing)
            .font(.rowTitle)
            .monospacedDigit()
            .textFieldStyle(.plain)
            .padding(.horizontal, Space.s)
            .padding(.vertical, Space.xs)
            .frame(width: 80)
            .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: Radius.control, style: .continuous))
            .accessibilityLabel(label)
        #endif
    }
}

/// A project: title, results or targets, the hours of each kind; delete.
struct WorkBudgetProjectCard: View {
    let project: WorkBudget.Project
    let kinds: [WorkBudget.HourKind]
    let onChange: (WorkBudget.Project) -> Void
    let onDelete: () -> Void
    @State private var title: String
    @State private var targets: String
    @State private var confirmsDelete = false

    init(project: WorkBudget.Project, kinds: [WorkBudget.HourKind], onChange: @escaping (WorkBudget.Project) -> Void,
         onDelete: @escaping () -> Void) {
        self.project = project
        self.kinds = kinds
        self.onChange = onChange
        self.onDelete = onDelete
        _title = State(initialValue: project.title)
        _targets = State(initialValue: project.targets)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                TextField("Projekt", text: titleBinding, prompt: Text("Projekt"))
                    .font(.rowTitle.weight(.semibold))
                    .textFieldStyle(.plain)
                Text("\(WorkBudget.text(project.totalHours)) PH")
                    .font(.rowMeta.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .monospacedDigit()
                Button(role: .destructive) {
                    confirmsDelete = true
                } label: {
                    Image(systemName: "trash")
                        .frame(minWidth: 32, minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .tint(Color.statusRed)
                .accessibilityLabel("Projekt löschen")
                .help("Projekt löschen")
            }
            TextField("Ergebnisse/Targets", text: targetsBinding, prompt: Text("Ergebnisse/Targets – eins pro Zeile"), axis: .vertical)
                .font(.rowDetail)
                .lineLimit(1...14)
                .textFieldStyle(.plain)
                .padding(Space.s)
                .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: Radius.control, style: .continuous))
            ForEach(kinds) { (kind: WorkBudget.HourKind) in
                WorkBudgetNumberRow(label: "\(kind.label) zugewiesen", value: project.hours[kind.id], unit: "PH") { value in
                    var edited: WorkBudget.Project = project
                    edited.title = title
                    edited.targets = targets
                    if let value, value > 0 { edited.hours[kind.id] = value } else { edited.hours[kind.id] = nil }
                    onChange(edited)
                }
            }
        }
        .padding(Space.s)
        .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
        .confirmationDialog("„\(WorkBudget.clean(title, fallback: "Projekt"))“ aus dieser Woche löschen?", isPresented: $confirmsDelete,
                            titleVisibility: .visible) {
            Button("Löschen", role: .destructive, action: onDelete)
            Button("Abbrechen", role: .cancel) { }
        }
    }

    private var titleBinding: Binding<String> {
        Binding(get: { title }, set: { typed in
            title = typed
            var edited: WorkBudget.Project = project
            edited.title = typed
            edited.targets = targets
            onChange(edited)
        })
    }

    private var targetsBinding: Binding<String> {
        Binding(get: { targets }, set: { typed in
            targets = typed
            var edited: WorkBudget.Project = project
            edited.title = title
            edited.targets = typed
            onChange(edited)
        })
    }
}

/// „Namen und Einheiten…“: the name of the hours typed in, the heading of the units and each unit kind – its name and,
/// when it gives working time, the hours per unit and that time's name. Saved with „Fertig“.
struct WorkBudgetSetupSheet: View {
    let onSave: (WorkBudget) -> Void
    @Environment(\.dismiss) private var dismiss
    private let original: WorkBudget
    @State private var draft: WorkBudget
    @State private var factors: [String: String]

    init(budget: WorkBudget, onSave: @escaping (WorkBudget) -> Void) {
        original = budget
        self.onSave = onSave
        _draft = State(initialValue: budget)
        var texts: [String: String] = [:]
        for units in budget.units {
            texts[units.id] = units.hoursPerUnit.map { WorkBudget.text($0) } ?? ""
        }
        _factors = State(initialValue: texts)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Eingetragene Stunden", text: $draft.directLabel, prompt: Text(WorkBudget.defaultDirectLabel))
                } header: {
                    SectionHeader("Eingetragene Arbeitszeit")
                } footer: {
                    Text("So heißen die Stunden, die jede Woche direkt eingetragen werden.")
                }
                Section {
                    TextField("Überschrift", text: $draft.unitsTitle, prompt: Text(WorkBudget.defaultUnitsTitle))
                    ForEach($draft.units) { $units in
                        unitRows($units)
                    }
                    .onDelete { offsets in
                        draft.units.remove(atOffsets: offsets)
                    }
                    Button {
                        withMotion(Motion.tap) {
                            draft.units.append(WorkBudget.Units(id: UUID().uuidString, label: "Einheiten \(draft.units.count + 1)"))
                        }
                    } label: {
                        Label("Einheit hinzufügen", systemImage: "plus.circle.fill")
                    }
                } header: {
                    SectionHeader("Einheiten")
                } footer: {
                    Text("Eine Einheit kann nur gezählt werden oder Arbeitszeit ergeben – z. B. 1 Einheit = 0,6 PH. Diese Arbeitszeit zählt dann zur verfügbaren dazu und lässt sich Projekten zuweisen.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Namen und Einheiten")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        onSave(cleaned)
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func unitRows(_ units: Binding<WorkBudget.Units>) -> some View {
        let id: String = units.wrappedValue.id
        VStack(alignment: .leading, spacing: Space.s) {
            TextField("Name", text: units.label, prompt: Text("z. B. Einheiten"))
                .font(.rowTitle)
            Toggle("Ergibt Arbeitszeit", isOn: givesHoursBinding(units))
            if units.wrappedValue.hoursPerUnit != nil {
                HStack {
                    Text("PH je Einheit")
                    Spacer(minLength: Space.s)
                    WorkBudgetNumberField(label: "PH je Einheit", text: factorBinding(id: id, units: units))
                }
                TextField("Name dieser Arbeitszeit", text: units.hoursLabel, prompt: Text("z. B. Kurs-PH"))
            }
        }
        .padding(.vertical, Space.xxs)
    }

    private func givesHoursBinding(_ units: Binding<WorkBudget.Units>) -> Binding<Bool> {
        let id: String = units.wrappedValue.id
        return Binding(get: { units.wrappedValue.hoursPerUnit != nil }, set: { on in
            withMotion(Motion.tap) {
                units.wrappedValue.hoursPerUnit = on ? (WorkBudget.number(factors[id] ?? "") ?? 1) : nil
                if on, (factors[id] ?? "").isEmpty { factors[id] = "1" }
            }
        })
    }

    private func factorBinding(id: String, units: Binding<WorkBudget.Units>) -> Binding<String> {
        Binding(get: { factors[id] ?? "" }, set: { typed in
            factors[id] = typed
            units.wrappedValue.hoursPerUnit = WorkBudget.number(typed) ?? 0
        })
    }

    /// Hours of removed unit kinds leave the projects.
    private var cleaned: WorkBudget {
        var edited: WorkBudget = draft
        let kinds: Set<String> = Set(edited.hourKinds.map(\.id))
        for index in edited.projects.indices {
            edited.projects[index].hours = edited.projects[index].hours.filter { kinds.contains($0.key) }
        }
        return edited
    }
}
