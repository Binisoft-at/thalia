import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore

/// Kv12 wave 2 (spec "App" 3): Einstellungen → „Mein Tracking“ – the tracking profile (`profile.main`): which categories
/// count as work, power-hours on or off and how long one is, the spending goal, how the next weeks get planned and the
/// chat app the prompt goes to. iPhone and iPad push it from Einstellungen (`SettingsPage`); the Mac's settings window
/// shows it in a tab inside a NavigationStack.
///
/// Without a record (the owner's data) the page shows today's values (`ThaliaProfile.legacy`) and saves nothing until a
/// value changes – then the record is written with them (origin „settings“: texts and prompt stay as before). Every
/// change is saved on its own, a moment after the last tap; the chat app's name and link when the field is left.
struct TrackingSettingsView: View {
    /// The page's title and symbol, for the row in Einstellungen and the Mac's tab.
    static let title = "Mein Tracking"
    static let symbol = "slider.horizontal.3"

    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<AnnualGoal> { $0.deletedAt == nil }) private var goals: [AnnualGoal]
    @Query(filter: #Predicate<TrackCategory> { $0.deletedAt == nil }) private var categories: [TrackCategory]

    /// What the page shows and saves – loaded once from the store.
    @State private var draft: ThaliaProfile = ThaliaProfile.legacy
    @State private var loaded = false
    /// The own chat app's name and link while they are typed (saved when the field is left).
    @State private var chatName = ""
    @State private var chatURL = ""
    @FocusState private var focusedField: TrackingSettingsField?

    var body: some View {
        Form {
            powerHoursSection
            workSection
            spendingSection
            planningSection
            chatSection
        }
        .formStyle(.grouped)
        .navigationTitle(TrackingSettingsView.title)
        .inlineNavigationTitle()
        .onAppear(perform: load)
        // A moment after the last change (a stepper held down saves once).
        .task(id: draft) {
            guard loaded else { return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            persist()
        }
        .onChange(of: focusedField) { _, field in
            if field == nil { applyChatFields() }
        }
        .onDisappear {
            applyChatFields()
            persist()
        }
    }

    // MARK: Sections

    private var powerHoursSection: some View {
        Section {
            Toggle("Arbeit in Power-Hours zählen", isOn: $draft.usesPowerHours)
            if draft.usesPowerHours {
                Stepper(value: $draft.powerHourMinutes, in: ThaliaProfile.powerHourMinuteRange, step: 5) {
                    LabeledContent("1 Power-Hour", value: "\(draft.powerHourMinutes) Minuten")
                }
            }
        } header: {
            SectionHeader("Power-Hours")
        } footer: {
            InfoNote(powerHoursSummary, detail: powerHoursDetail)
        }
    }

    private var powerHoursSummary: String {
        draft.usesPowerHours ? "Fokuszeit in festen Blöcken, mit Bereich und Wofür." : "Aus: Thalia zeigt keine Power-Hours."
    }

    private var powerHoursDetail: String {
        if draft.usesPowerHours {
            return "Eine Power-Hour ist ein Block konzentrierter Arbeit – Pausen zählen nicht. Erfasst wird sie in einem Arbeitsbereich unten, mit „Wofür“."
        }
        return "Ohne Power-Hours fehlen das Erfassen von Power-Hours und „Fokus“. Schon erfasste Einträge bleiben erhalten und zählen, wo ein Messwert sie liest."
    }

    private var workSection: some View {
        Section {
            if sortedCategories.isEmpty {
                Text("Noch keine Kategorien.")
                    .foregroundStyle(Color.textSecondary)
            }
            ForEach(sortedCategories) { category in
                Toggle(isOn: workBinding(category)) {
                    Text("\(category.key) \(category.title)")
                        .thaliaLineLimit(2)
                }
            }
            if draft.origin == .settings && !draft.legacyWorkRule {
                Button("Wieder wie bisher zählen", systemImage: "arrow.uturn.backward") {
                    draft.legacyWorkRule = true
                }
            }
        } header: {
            SectionHeader("Was als Arbeit zählt")
        } footer: {
            InfoNote("Arbeit zählt nur an Arbeitstagen.", detail: workDetail)
        }
    }

    private var workDetail: String {
        var text = "Punkte und Messwerte dieser Kategorien entfallen an freien Tagen (Familientag, Erholungstag, Urlaub …), außer ein Punkt sagt selbst „auch an freien Tagen“."
        if draft.usesPowerHours {
            text += " Power-Hours werden in diesen Kategorien erfasst."
        }
        if draft.legacyWorkRule {
            text += " Wie bisher: die Kategorien von Ziel \(TrackingRules.legacyWorkGoalKey) außer \(TrackingRules.legacyNonWorkCategoryKey) – auch neue. Ein Schalter legt die Auswahl fest."
        }
        return text
    }

    private var spendingSection: some View {
        Section {
            Picker("Ausgaben-Ziel", selection: spendingBinding) {
                Text("Keins").tag("")
                ForEach(sortedGoals) { goal in
                    Text("\(goal.key) \(goal.title)").tag(goal.key)
                }
            }
        } header: {
            SectionHeader("Ausgaben")
        } footer: {
            InfoNote("Hier landet der Messwert „Ausgaben“.",
                     detail: "Wer eine Ausgabe erfasst und die Woche noch keinen Messwert „Ausgaben“ hat, bekommt ihn in der ersten Kategorie dieses Ziels. Ohne Ziel steht er ohne Kategorie.")
        }
    }

    private var planningSection: some View {
        Section {
            Picker("Planungsweg", selection: planningBinding) {
                ForEach(ThaliaProfile.PlanningMethod.allCases, id: \.self) { method in
                    Text(method.label).tag(method)
                }
            }
            if draft.planningMethod == .ai {
                NavigationLink {
                    ThaliaAISettingsPage()
                } label: {
                    Label(ThaliaAI.settingsTitle, systemImage: ThaliaAI.settingsSymbol)
                }
            }
        } header: {
            SectionHeader("Planung")
        } footer: {
            InfoNote(planningSummary, detail: "Jeder Weg bleibt offen: Prompt kopieren, mit Thalia planen oder selbst eintragen gehen immer. Hier steht nur, womit Thalia nach dem Wochenabschluss zuerst kommt.")
        }
    }

    private var planningSummary: String {
        switch draft.planningMethod {
        case .ai: "Thalia plant mit Claude und deinem eigenen Schlüssel."
        case .prompt: "Prompt kopieren und in einer Chat-App einfügen."
        case .manual: "Du trägst die nächste Woche selbst ein."
        }
    }

    private var chatSection: some View {
        Section {
            Picker("Chat-App", selection: chatTargetBinding) {
                ForEach(ThaliaProfile.ChatTarget.allCases, id: \.self) { target in
                    Text(target.label).tag(target)
                }
            }
            if draft.chatTarget == .other {
                TextField("Name der App", text: $chatName)
                    .focused($focusedField, equals: .chatName)
                    .onSubmit(applyChatFields)
                TextField("Link (https://…)", text: $chatURL)
                    .focused($focusedField, equals: .chatURL)
                    .onSubmit(applyChatFields)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                if showsLinkHint {
                    Label("Nur ein https-Link wird geöffnet.", systemImage: "exclamationmark.triangle")
                        .font(.rowDetail)
                        .foregroundStyle(Color.statusOrange)
                }
            }
        } header: {
            SectionHeader("Chat-App")
        } footer: {
            InfoNote("„\(chatPreview.openTitle)“ öffnet sie nach dem Kopieren.",
                     detail: "Wohin der kopierte Planungs-Prompt geht: Thalia nennt die App in den Texten und öffnet sie mit „Prompt kopieren und \(chatPreview.name) öffnen“. Bei einer eigenen App nur mit einem https-Link.")
        }
    }

    /// The chat app as the typed fields would make it (before they are saved).
    private var chatPreview: ChatApp {
        var preview = draft
        preview.chatName = chatName.trimmingCharacters(in: .whitespacesAndNewlines)
        preview.chatURL = chatURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return TrackingRules(profile: preview).chat
    }

    private var showsLinkHint: Bool {
        let typed: String = chatURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return !typed.isEmpty && ChatApp.safeURL(typed) == nil
    }

    // MARK: Values

    private var sortedGoals: [AnnualGoal] {
        Array(goals.latest(by: \.key, modified: \.modifiedAt).values).sorted { (Int($0.key) ?? 99, $0.key) < (Int($1.key) ?? 99, $1.key) }
    }

    private var sortedCategories: [TrackCategory] {
        Array(categories.latest(by: \.key, modified: \.modifiedAt).values)
            .sorted { CategoryRecord.sortKey($0.key).lexicographicallyPrecedes(CategoryRecord.sortKey($1.key)) }
    }

    private func workBinding(_ category: TrackCategory) -> Binding<Bool> {
        let record: CategoryRecord = category.record
        return Binding(
            get: { TrackingRules(profile: draft).isWork(record) },
            set: { isOn in setWork(record, isOn) }
        )
    }

    /// A switch turns the rule into a chosen list: the categories that count now, with this one added or taken out.
    private func setWork(_ category: CategoryRecord, _ isOn: Bool) {
        let rules = TrackingRules(profile: draft)
        var keys: [String] = draft.legacyWorkRule ? sortedCategories.map(\.record).filter { rules.isWork($0) }.map(\.key) : draft.workCategoryKeys
        keys.removeAll { $0 == category.key }
        if isOn { keys.append(category.key) }
        draft.workCategoryKeys = keys.sorted { CategoryRecord.sortKey($0).lexicographicallyPrecedes(CategoryRecord.sortKey($1)) }
    }

    private var spendingBinding: Binding<String> {
        Binding(
            get: { draft.spendingGoalKey ?? "" },
            set: { draft.spendingGoalKey = $0.isEmpty ? nil : $0 }
        )
    }

    private var planningBinding: Binding<ThaliaProfile.PlanningMethod> {
        Binding(
            get: { draft.planningMethod },
            set: { draft.planningMethod = $0 }
        )
    }

    private var chatTargetBinding: Binding<ThaliaProfile.ChatTarget> {
        Binding(
            get: { draft.chatTarget },
            set: { draft.chatTarget = $0 }
        )
    }

    // MARK: Loading and saving

    private func load() {
        guard !loaded else { return }
        let stored: ThaliaProfile = app.store.editableProfile
        draft = stored
        chatName = stored.chatName
        chatURL = stored.chatURL
        loaded = true
    }

    private func applyChatFields() {
        let name: String = chatName.trimmingCharacters(in: .whitespacesAndNewlines)
        let link: String = chatURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.chatName != name { draft.chatName = name }
        if draft.chatURL != link { draft.chatURL = link }
    }

    /// Saves the page's values when they differ from the stored ones (for the owner: from today's values).
    private func persist() {
        guard loaded else { return }
        let stored: ThaliaProfile = app.store.editableProfile
        guard !draft.hasSameChoices(as: stored) else { return }
        var profile: ThaliaProfile = draft
        // Keep what the page doesn't edit as stored (another device may have changed the name meanwhile).
        profile.name = stored.name
        profile.originText = stored.originText
        profile.createdAt = stored.createdAt
        app.store.saveProfile(profile)
    }
}

/// The text fields of „Mein Tracking“.
enum TrackingSettingsField: Hashable {
    case chatName, chatURL
}
