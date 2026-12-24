// Copy of BinisoftKit v1.2 AI (handbook main 80eda4e), app side – delete when Vendor/BinisoftKit is synced to v1.2
// Thalia changes (propose them for the kit): German texts and dates, Thalia's surfaces and fonts.
#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKit
import ThaliaCore

/// Choose the model, from the list the API gives for the owner's key (newest first).
///
/// `.menu` is a Settings row; `.list` shows every model as a row – for a screen that has no model yet (`AISetupView`).
struct AIModelPicker: View {
    enum Style: Sendable {
        case menu
        case list
    }

    private let service: AIService
    private let style: Style

    init(service: AIService, style: Style = .menu) {
        self.service = service
        self.style = style
    }

    var body: some View {
        Group {
            if service.models.isEmpty {
                emptyState
            } else {
                switch style {
                case .menu: menu
                case .list: list
                }
            }
        }
        .task {
            if service.models.isEmpty, service.hasKey { await service.refreshModels() }
        }
    }

    private var selection: Binding<String> {
        Binding(
            get: { service.selectedModelID ?? "" },
            set: { service.selectModel($0.isEmpty ? nil : $0) }
        )
    }

    /// The chosen id when the list no longer has it (shown as „… (nicht verfügbar)“).
    private var missingSelection: String? {
        guard let id = service.selectedModelID, service.model(id) == nil else { return nil }
        return id
    }

    private var menu: some View {
        Picker("Modell", selection: selection) {
            if service.selectedModelID == nil {
                Text("Wählen …").tag("")
            }
            if let id = missingSelection {
                Text("\(id) (nicht verfügbar)").tag(id)
            }
            ForEach(service.models) { model in
                Text(model.displayName).tag(model.id)
            }
        }
        .accessibilityHint("Das Modell von Claude, das antwortet. Neuere Modelle stehen oben.")
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(Array(service.models.enumerated()), id: \.element.id) { index, model in
                AIModelRow(model: model, isNewest: index == 0, isSelected: model.id == service.selectedModelID) {
                    service.selectModel(model.id)
                }
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if service.isLoadingModels {
            HStack(spacing: Space.s) {
                ProgressView()
                Text("Die Modelle werden geladen …")
                    .foregroundStyle(Color.textSecondary)
            }
            .accessibilityElement(children: .combine)
        } else if !service.hasKey {
            Text("Füge zuerst deinen API-Schlüssel hinzu – dann erscheinen hier die Modelle.")
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
        } else {
            VStack(alignment: .leading, spacing: Space.s) {
                if let error = service.modelsError {
                    Text(error.message)
                        .font(.hint)
                        .foregroundStyle(Color.statusOrange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Modelle laden") {
                    Task { await service.refreshModels() }
                }
            }
        }
    }
}

/// One model in the `.list` picker: its name, its month („Neuestes · Dez. 2026“) and a check when chosen.
private struct AIModelRow: View {
    let model: AIModelInfo
    let isNewest: Bool
    let isSelected: Bool
    let choose: () -> Void

    /// „Okt. 2026“, the newest one with „Neuestes · “ in front; nil without a date.
    private var dateLine: String? {
        guard let created = model.createdAt else { return isNewest ? "Neuestes" : nil }
        let month: String = created.formatted(.dateTime.month(.abbreviated).year().locale(Locale(identifier: "de_AT")))
        return isNewest ? "Neuestes · " + month : month
    }

    var body: some View {
        Button(action: choose) {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(model.displayName)
                        .font(.rowTitle.weight(.medium))
                        .foregroundStyle(.primary)
                    if let dateLine {
                        Text(dateLine)
                            .font(.rowMeta)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                Spacer(minLength: Space.s)
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Brand.accent)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, Space.s)
            .padding(.horizontal, Space.m)
            .contentShape(.rect)
            .background(.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// How hard the model thinks: Schnell, Standard, Gründlich (`AIEffort.settingsChoices`).
struct AIEffortPicker: View {
    private let service: AIService

    init(service: AIService) {
        self.service = service
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Picker("Tiefe", selection: Binding(get: { service.effort }, set: { service.setEffort($0) })) {
                ForEach(choices) { effort in
                    Text(effort.title).tag(effort)
                }
            }
            Text(service.effort.detail)
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
    }

    private var choices: [AIEffort] {
        var list: [AIEffort] = AIEffort.settingsChoices
        if !list.contains(service.effort) { list.append(service.effort) }
        if let model = service.selectedModel {
            list = list.filter { model.supports($0) != false || $0 == service.effort }
        }
        return list
    }
}
#endif
