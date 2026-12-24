import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 2 (App 1): the onboarding's steps 1–3 and 5–7 (step 4, the goal pages, is in OnboardingTrackersStep.swift).
// Each step edits the device-only draft through `OnboardingModel` (saved a moment after every change); the buddy shows
// at the transitions only – the welcome and the summary.

// MARK: - Step 1: Willkommen

struct OnboardingWelcomeStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text(OnboardingText.welcomeTitle)
                .font(.displayTitle)
                .accessibilityAddTraits(.isHeader)
            BuddyCard(pose: .cheer, title: "Schön, dass du da bist.", message: OnboardingText.welcomeBuddy)
            VStack(alignment: .leading, spacing: Space.m) {
                welcomeLine(OnboardingText.welcomeLines[0], symbol: "target")
                welcomeLine(OnboardingText.welcomeLines[1], symbol: "calendar")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .thaliaCard()
            Label(OnboardingText.iCloudLine, systemImage: "icloud")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(OnboardingText.laterHint)
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func welcomeLine(_ text: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Brand.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(text)
                .font(.rowTitle)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Step 2: Über dich

struct OnboardingAboutStep: View {
    @Bindable var model: OnboardingModel
    var focus: FocusState<String?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            InfoNote("Alles hier ist freiwillig und lässt sich später in den Einstellungen ändern.")
            nameCard
            yearCard
            mottoCard
        }
    }

    private var nameCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Wie dürfen wir dich nennen?")
            OnboardingTextField(label: "Name", text: model.binding(\.name), prompt: "Name (optional)", key: "name", focus: focus)
        }
    }

    private var yearCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Dein Zieljahr")
            VStack(alignment: .leading, spacing: Space.m) {
                DatePicker("Beginn", selection: startBinding, displayedComponents: .date)
                DatePicker("Ende", selection: endBinding, displayedComponents: .date)
                Picker("Rückblick-Woche", selection: reviewBinding) {
                    ForEach(model.reviewChoices, id: \.self) { week in
                        Text(week.label + " · " + week.rangeLabel).tag(week)
                    }
                }
                Text("Ein Zieljahr muss nicht im Januar beginnen. In der Rückblick-Woche schaust du aufs ganze Jahr zurück.")
                    .font(.hint)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .thaliaDateLocale()
            .thaliaCard()
        }
    }

    private var mottoCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Dein Motto")
            OnboardingTextField(label: "Motto", text: model.binding(\.motto), prompt: OnboardingDraft.defaultMotto, key: "motto",
                                focus: focus)
            Text("Steht oben im Zieljahr. Ohne eigenes Motto nimmt Thalia „\(OnboardingDraft.defaultMotto)“.")
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var startBinding: Binding<Date> {
        Binding(
            get: { model.draft.goalYearStart.startDate() },
            set: { model.setGoalYearStart(DayKey(date: $0)) }
        )
    }

    private var endBinding: Binding<Date> {
        Binding(
            get: { model.draft.goalYearEnd.startDate() },
            set: { model.setGoalYearEnd(DayKey(date: $0)) }
        )
    }

    private var reviewBinding: Binding<WeekKey> {
        model.binding(\.reviewWeek)
    }
}

// MARK: - Step 3: Ziele

struct OnboardingGoalsStep: View {
    @Bindable var model: OnboardingModel
    var focus: FocusState<String?>.Binding
    @Environment(AppModel.self) private var app
    @State private var renaming: OnboardingRename?
    @State private var newTitle = ""
    @State private var addsOwn = false
    @State private var full = false

    /// Top-aligned, so the cards of a row start on one line.
    private let columns: [GridItem] = [GridItem(.adaptive(minimum: 160), spacing: Space.m, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            InfoNote("Wähl die Ziele für dein Zieljahr – höchstens \(OnboardingDraft.maxGoals).",
                     detail: "Tipp auf eine Karte, um sie zu wählen. Ein gewähltes Ziel benennst du mit dem Stift um. In den nächsten Schritten legst du fest, was du für jedes Ziel festhältst.")
            countLine
            LazyVGrid(columns: columns, alignment: .leading, spacing: Space.m) {
                ForEach(StarterLibrary.goals) { starter in
                    OnboardingStarterCard(starter: starter, chosen: model.goal(from: starter), toggle: {
                        toggle(starter)
                    }, rename: {
                        if let goal = model.goal(from: starter) { rename(goal) }
                    })
                }
            }
            ownGoals
            addButtons
        }
        .alert("Eigenes Ziel", isPresented: $addsOwn) {
            TextField("Titel", text: $newTitle)
            Button("Hinzufügen") {
                model.addGoal(title: newTitle)
                newTitle = ""
            }
            Button("Abbrechen", role: .cancel) { newTitle = "" }
        } message: {
            Text("Zum Beispiel „Musik machen“ oder „Mehr draußen sein“.")
        }
        .alert("Ziel umbenennen", isPresented: renameShown) {
            TextField("Titel", text: $newTitle)
            Button("Sichern") {
                if let renaming { model.renameGoal(renaming.goalID, to: newTitle) }
                newTitle = ""
            }
            Button("Abbrechen", role: .cancel) { newTitle = "" }
        }
        .alert("Höchstens \(OnboardingDraft.maxGoals) Ziele", isPresented: $full) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Nimm ein Ziel ab, bevor du ein neues wählst. Weniger Ziele sind oft leichter zu halten.")
        }
        .sheet(isPresented: $model.showsDescribe) {
            OnboardingDescribeSheet(model: model)
                .thaliaLocalSheet(app)
        }
    }

    private var countLine: some View {
        let count: Int = model.draft.liveGoals.count
        let text: String = count == 0 ? "Noch kein Ziel gewählt" : "\(count) von \(OnboardingDraft.maxGoals) Zielen gewählt"
        return Text(text)
            .font(.metricInline)
            .foregroundStyle(count == 0 ? Color.textSecondary : Brand.accent)
            .contentTransition(.numericText())
            .accessibilityAddTraits(.updatesFrequently)
    }

    /// Goals that came from no starter card (own ones, Claude's).
    @ViewBuilder
    private var ownGoals: some View {
        let own: [OnboardingDraft.Goal] = model.draft.goals.filter { $0.starterID == nil }
        if !own.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader("Eigene Ziele")
                VStack(spacing: 0) {
                    ForEach(own) { goal in
                        ownRow(goal)
                        if goal.id != own.last?.id {
                            Divider()
                        }
                    }
                }
                .thaliaCard(padding: Space.m)
            }
        }
    }

    private func ownRow(_ goal: OnboardingDraft.Goal) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: goal.symbol)
                .foregroundStyle(Brand.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(goal.title.isEmpty ? "Ohne Titel" : goal.title)
                .font(.rowTitle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                rename(goal)
            } label: {
                Image(systemName: "pencil")
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(goal.title) umbenennen")
            Button(role: .destructive) {
                withMotion(Motion.tap) { model.removeGoal(goal.id) }
            } label: {
                Image(systemName: "minus.circle")
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(goal.title) entfernen")
        }
        .padding(.vertical, Space.xs)
    }

    private var addButtons: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Button {
                guard model.draft.canAddGoal else {
                    full = true
                    return
                }
                newTitle = ""
                addsOwn = true
            } label: {
                Label("Eigenes Ziel", systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .thaliaSecondaryAction()
            .controlSize(.large)
            Button {
                model.showsDescribe = true
            } label: {
                Label(OnboardingDescribeText.buttonTitle, systemImage: ThaliaAI.settingsSymbol)
                    .frame(maxWidth: .infinity)
            }
            .thaliaSecondaryAction()
            .controlSize(.large)
        }
    }

    private var renameShown: Binding<Bool> {
        Binding(
            get: { renaming != nil },
            set: { shown in if !shown { renaming = nil } }
        )
    }

    private func toggle(_ starter: StarterGoal) {
        var fitted = true
        withMotion(Motion.tap) { fitted = model.toggle(starter) }
        if !fitted { full = true }
    }

    private func rename(_ goal: OnboardingDraft.Goal) {
        newTitle = goal.title
        renaming = OnboardingRename(goalID: goal.id)
    }
}

/// The goal being renamed.
struct OnboardingRename: Identifiable, Equatable {
    let goalID: String
    var id: String { goalID }
}

/// A starter goal: its symbol, title (the chosen goal's own title once renamed) and why; a check when chosen.
struct OnboardingStarterCard: View {
    let starter: StarterGoal
    let chosen: OnboardingDraft.Goal?
    let toggle: () -> Void
    let rename: () -> Void

    var body: some View {
        let isOn: Bool = chosen != nil
        let title: String = chosen?.title ?? starter.title
        let fill: AnyShapeStyle = isOn ? AnyShapeStyle(Color.accentFill.opacity(0.16)) : AnyShapeStyle(Color.surfaceCard)
        let edge: Color = isOn ? Color.accentFill : Color.primary.opacity(0.08)
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .top) {
                Image(systemName: starter.symbol)
                    .font(.title3)
                    .foregroundStyle(Brand.accent)
                    .accessibilityHidden(true)
                Spacer(minLength: Space.s)
                // A white check on the ocher circle (5.9:1 in both modes); a cut-out would show the card through it.
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(isOn ? Color.white : Color.textSecondary, isOn ? Color.accentFill : Color.textSecondary)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.cardTitle)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Text(starter.intent)
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .thaliaLineLimit(3)
            // Always laid out, so choosing a card doesn't change its height; hidden and tap-through while not chosen.
            Button(action: rename) {
                Label("Umbenennen", systemImage: "pencil")
                    .font(.rowMeta)
            }
            .buttonStyle(.borderless)
            .tint(Brand.accent)
            .disabled(!isOn)
            .opacity(isOn ? 1 : 0)
            .allowsHitTesting(isOn)
            .accessibilityHidden(!isOn)
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, minHeight: 160, alignment: .topLeading)
        .background(fill, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(edge, lineWidth: isOn ? 2 : 1)
        }
        .contentShape(.rect(cornerRadius: Radius.card, style: .continuous))
        .onTapGesture(perform: toggle)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityAction(named: "Umbenennen") { if isOn { rename() } }
    }
}

// MARK: - Step 5: Deine Woche

struct OnboardingWeekStep: View {
    @Bindable var model: OnboardingModel
    var focus: FocusState<String?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            workDaysCard
            powerHoursCard
            spendingCard
            rulesCard
        }
    }

    /// The work days and which categories are work – with or without power-hours (a work category's points count only on
    /// work days).
    private var workDaysCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Arbeitstage")
            VStack(alignment: .leading, spacing: Space.s) {
                OnboardingWeekdayPicker(mask: model.binding(\.workDays))
                Text("Punkte der Arbeitskategorien gibt es nur an diesen Tagen.")
                    .font(.hint)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                workCategories
            }
            .thaliaCard()
        }
    }

    private var powerHoursCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Arbeit")
            VStack(alignment: .leading, spacing: Space.m) {
                Toggle("Arbeit in Power-Hours zählen", isOn: model.binding(\.usesPowerHours))
                    .font(.rowTitle)
                Text("Eine Power-Hour ist ein Block konzentrierter Arbeit. Thalia zählt sie pro Woche.")
                    .font(.hint)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if model.draft.usesPowerHours {
                    Stepper(value: model.binding(\.powerHourMinutes), in: ThaliaProfile.powerHourMinuteRange, step: 5) {
                        Text("Eine Power-Hour: \(model.draft.powerHourMinutes) Minuten")
                            .monospacedDigit()
                    }
                    weeklyPowerHours
                }
            }
            .thaliaCard()
        }
    }

    @ViewBuilder
    private var workCategories: some View {
        let rows: [OnboardingCategoryRow] = model.categoryRows
        if rows.isEmpty {
            Text("Noch keine Kategorie – leg sie bei den Zielen an.")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
        } else {
            Divider()
            Text("Welche Kategorien sind Arbeit?")
                .font(.sectionTitle)
            ForEach(rows) { row in
                workRow(row)
            }
        }
    }

    private func workRow(_ row: OnboardingCategoryRow) -> some View {
        let isWork: Binding<Bool> = Binding(
            get: { row.category.isWork },
            set: { model.setWork($0, goalID: row.goalID, categoryID: row.id) }
        )
        return Toggle(isOn: isWork) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(row.category.title)
                    .font(.rowTitle)
                Text(row.goalTitle)
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
            }
        }
    }

    /// With power-hours: a weekly budget per work category (optional).
    @ViewBuilder
    private var weeklyPowerHours: some View {
        let rows: [OnboardingCategoryRow] = model.categoryRows.filter { $0.category.isWork }
        if rows.isEmpty {
            Text("Power-Hours werden in den Arbeitskategorien erfasst – wähl sie oben bei den Arbeitstagen.")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Divider()
            Text("Power-Hours pro Woche")
                .font(.sectionTitle)
            ForEach(rows) { row in
                weeklyRow(row)
            }
        }
    }

    private func weeklyRow(_ row: OnboardingCategoryRow) -> some View {
        let hours: Binding<Double?> = Binding(
            get: { row.category.powerHoursPerWeek },
            set: { model.setPowerHoursPerWeek($0, goalID: row.goalID, categoryID: row.id) }
        )
        return OnboardingNumberField(title: row.category.title, value: hours, unit: "PH")
            .font(.rowDetail)
    }

    private var spendingCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Ausgaben")
            VStack(alignment: .leading, spacing: Space.m) {
                Toggle("Ausgaben verfolgen?", isOn: spendingBinding)
                    .font(.rowTitle)
                if model.draft.spendingGoalID != nil {
                    Picker("Gehört zum Ziel", selection: spendingGoalBinding) {
                        ForEach(model.draft.liveGoals) { goal in
                            Text(goal.title).tag(goal.id)
                        }
                    }
                }
                Text(spendingHint)
                    .font(.hint)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .thaliaCard()
        }
    }

    private var spendingHint: String {
        if model.hasFinn {
            return "Thalia legt einen Messwert für Ausgaben an. Die Beträge können aus einer verbundenen App wie Finn kommen."
        }
        return "Thalia legt einen Messwert für Ausgaben an – du trägst die Beträge selbst ein."
    }

    private var spendingBinding: Binding<Bool> {
        Binding(
            get: { model.draft.spendingGoalID != nil },
            set: { model.setTracksSpending($0) }
        )
    }

    private var spendingGoalBinding: Binding<String> {
        Binding(
            get: { model.draft.spendingGoalID ?? "" },
            set: { id in model.edit { $0.spendingGoalID = id } }
        )
    }

    private var rulesCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Feste Wochenregeln")
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Was in jeder Woche gilt – Thalia hält es in der Planbasis fest und plant damit.")
                    .font(.hint)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(model.draft.weeklyRules.enumerated()), id: \.offset) { index, _ in
                    ruleRow(index)
                }
                Button {
                    model.addRule()
                    focus.wrappedValue = "rule-\(model.draft.weeklyRules.count - 1)"
                } label: {
                    Label("Regel hinzufügen", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .tint(Brand.accent)
            }
            .thaliaCard()
        }
    }

    private func ruleRow(_ index: Int) -> some View {
        let text: Binding<String> = Binding(
            get: { model.draft.weeklyRules.indices.contains(index) ? model.draft.weeklyRules[index] : "" },
            set: { model.setRule(index, $0) }
        )
        return HStack(alignment: .top, spacing: Space.s) {
            OnboardingTextField(label: "Regel \(index + 1)", text: text, prompt: "z. B. Dienstags kein Training", key: "rule-\(index)",
                                focus: focus)
            Button(role: .destructive) {
                model.removeRule(index)
            } label: {
                Image(systemName: "minus.circle")
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Regel \(index + 1) entfernen")
        }
    }
}

// MARK: - Step 6: Planen

struct OnboardingPlanningStep: View {
    @Bindable var model: OnboardingModel
    var focus: FocusState<String?>.Binding
    @Environment(AppModel.self) private var app
    @State private var showsSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            InfoNote("Wie willst du jede Woche planen?", detail: "Du kannst das jederzeit in den Einstellungen ändern. Jeder Plan kommt als Vorschlag – übernommen wird er erst, wenn du ihn prüfst.")
            VStack(spacing: Space.m) {
                option(.ai, title: "Mit Thalia (Claude, eigener Schlüssel)",
                       detail: "Claude schreibt den Wochenplan direkt in Thalia. Du brauchst einen eigenen Schlüssel von Anthropic.",
                       symbol: ThaliaAI.settingsSymbol)
                option(.prompt, title: "Prompt kopieren und in einer Chat-App einfügen",
                       detail: "Thalia schreibt den Auftrag, du fügst ihn in ChatGPT, Claude oder eine andere App ein und die Antwort zurück.",
                       symbol: "doc.on.clipboard")
                option(.manual, title: "Selbst eintragen",
                       detail: "Du planst jede Woche selbst – Thalia schlägt nichts vor.",
                       symbol: "pencil")
            }
            details
        }
        .sheet(isPresented: $showsSettings) {
            settingsSheet
        }
    }

    private func option(_ method: ThaliaProfile.PlanningMethod, title: String, detail: String, symbol: String) -> some View {
        let isOn: Bool = model.draft.planningMethod == method
        let fill: AnyShapeStyle = isOn ? AnyShapeStyle(Color.accentFill.opacity(0.16)) : AnyShapeStyle(Color.surfaceCard)
        let edge: Color = isOn ? Color.accentFill : Color.primary.opacity(0.08)
        return Button {
            withMotion(Motion.tap) { model.edit { $0.planningMethod = method } }
            // "Mit Thalia" opens the AI's settings right away while Claude isn't set up yet.
            if method == .ai && app.ai.readiness(choosing: nil) != .ready { showsSettings = true }
        } label: {
            HStack(alignment: .top, spacing: Space.m) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(Brand.accent)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title)
                        .font(.cardTitle)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail)
                        .font(.rowDetail)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // A white check on the ocher circle (5.9:1 in both modes); a cut-out would show the card through it.
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(isOn ? Color.white : Color.textSecondary, isOn ? Color.accentFill : Color.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(Space.m)
            .background(fill, in: .rect(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(edge, lineWidth: isOn ? 2 : 1)
            }
            .contentShape(.rect(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.thaliaPress(scale: PressScale.small))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder
    private var details: some View {
        switch model.draft.planningMethod {
        case .ai:
            aiDetails
        case .prompt:
            chatDetails
        case .manual:
            EmptyView()
        }
    }

    private var aiDetails: some View {
        let ready: Bool = app.ai.readiness(choosing: nil) == .ready
        return VStack(alignment: .leading, spacing: Space.m) {
            Label(ready ? "Claude ist eingerichtet." : "Claude ist noch nicht eingerichtet.",
                  systemImage: ready ? "checkmark.circle.fill" : "key")
                .font(.rowDetail)
                .foregroundStyle(ready ? Color.statusGreen : Color.textSecondary)
            Button {
                showsSettings = true
            } label: {
                Label(ready ? "KI-Einstellungen" : "KI einrichten …", systemImage: ThaliaAI.settingsSymbol)
                    .frame(maxWidth: .infinity)
            }
            .thaliaSecondaryAction()
            .controlSize(.large)
            Text("Das geht auch später unter Einstellungen → \(ThaliaAI.settingsTitle).")
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
        }
        .thaliaCard()
    }

    private var chatDetails: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Welche Chat-App?")
                .font(.sectionTitle)
            Picker("Chat-App", selection: model.binding(\.chatTarget)) {
                ForEach(ThaliaProfile.ChatTarget.allCases, id: \.self) { target in
                    Text(target.label).tag(target)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if model.draft.chatTarget == .other {
                OnboardingTextField(label: "Name der App", text: model.binding(\.chatName), prompt: "Name der App", key: "chat-name",
                                    focus: focus)
                OnboardingTextField(label: "Adresse", text: model.binding(\.chatURL), prompt: "https://…", key: "chat-url",
                                    focus: focus)
                    .onboardingURLField()
                if showsURLHint {
                    Label("Nur https-Adressen – sonst öffnet Thalia keine App.", systemImage: "exclamationmark.triangle")
                        .font(.rowMeta)
                        .foregroundStyle(Color.statusOrange)
                }
            }
        }
        .thaliaCard()
    }

    private var showsURLHint: Bool {
        let typed: String = model.draft.chatURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return !typed.isEmpty && ChatApp.safeURL(typed) == nil
    }

    private var settingsSheet: some View {
        NavigationStack {
            ThaliaAISettingsPage()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fertig") { showsSettings = false }
                    }
                }
        }
        .thaliaSheetFrame(width: 540, height: 720)
        .thaliaLocalSheet(app)
    }
}

// MARK: - Step 7: Zusammenfassung

struct OnboardingSummaryStep: View {
    @Bindable var model: OnboardingModel
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            BuddyCard(pose: .idle, title: "Fast geschafft", message: "Prüf, was Thalia anlegt. Danach kannst du alles ändern.")
            createsCard
            goalsCard
            weekCard
            checks
            Text(OnboardingText.finalNote)
                .font(.hint)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: model.firstWeek) { _, _ in
            model.prepareSummary(store: app.store)
        }
    }

    private var createsCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Das wird angelegt")
            VStack(alignment: .leading, spacing: Space.s) {
                if let summary = model.summary {
                    ForEach(summary.lines, id: \.self) { line in
                        Label(line, systemImage: "checkmark")
                            .font(.rowDetail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .thaliaCard()
        }
    }

    private var goalsCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Deine Ziele")
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(Array(model.draft.liveGoals.enumerated()), id: \.element.id) { index, goal in
                    goalRow(index + 1, goal)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .thaliaCard()
        }
    }

    private func goalRow(_ number: Int, _ goal: OnboardingDraft.Goal) -> some View {
        let categories: [String] = goal.categories.map(\.title).filter { !$0.isEmpty }
        let trackers: Int = goal.chosenTrackers.count
        let detail: String = categories.joined(separator: ", ") + " · " + Format.count(trackers, "Punkt", "Punkte")
        return HStack(alignment: .top, spacing: Space.m) {
            Text("\(number)")
                .font(.metricInline)
                .foregroundStyle(Brand.accent)
                .frame(width: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(goal.title)
                    .font(.rowTitle)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var weekCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Erste Woche")
            VStack(alignment: .leading, spacing: Space.s) {
                Picker("Erste Woche", selection: $model.firstWeek) {
                    ForEach(model.firstWeekChoices, id: \.self) { week in
                        Text(weekTitle(week)).tag(week)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(model.isApplying)
                Text(model.firstWeek.label + " · " + model.firstWeek.rangeLabel)
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
            }
            .thaliaCard()
        }
    }

    /// iCloud may still bring the data of another device (a manual start on a new device): said here, asked on the tap.
    private var showsSyncNote: Bool {
        !model.isDemo && model.startedEmpty && !model.didApply && OnboardingGate.iCloudMayStillLoad(app)
    }

    private func weekTitle(_ week: WeekKey) -> String {
        let current: WeekKey = model.today.week
        return week == current ? "Diese Woche" : "Nächste Woche"
    }

    /// The import's reading: warnings and notices (normally none), and a store that has goals already.
    @ViewBuilder
    private var checks: some View {
        if model.isChecking {
            HStack(spacing: Space.s) {
                ProgressView()
                    .controlSize(.small)
                Text("Wird geprüft …")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        let problems: [String] = model.previewProblems
        if !problems.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(problems, id: \.self) { problem in
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.rowMeta)
                        .foregroundStyle(Color.statusOrange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .thaliaCard(accent: Color.statusOrange)
        }
        if !model.isDemo && !model.existingGoalKeys.isEmpty {
            OnboardingNote(text: "Thalia hat schon Jahresziele. Ziele mit derselben Nummer werden überschrieben – „Widerrufen“ gibt es dann nicht.",
                           symbol: "exclamationmark.triangle")
        }
        if showsSyncNote {
            OnboardingNote(text: OnboardingText.syncWaitNote, symbol: "icloud.and.arrow.down")
        }
    }
}

// MARK: - Shared controls

/// A text field in a card's inset style, with a focus key ("Weiter" takes ⏎ only while none has the keyboard).
struct OnboardingTextField: View {
    let label: String
    @Binding var text: String
    var prompt: String = ""
    let key: String
    var focus: FocusState<String?>.Binding

    var body: some View {
        TextField(label, text: $text, prompt: Text(prompt), axis: .vertical)
            .font(.rowTitle)
            .lineLimit(1...3)
            .textFieldStyle(.plain)
            .padding(Space.m)
            .background(Color.surfaceInset, in: .rect(cornerRadius: Radius.control, style: .continuous))
            .focused(focus, equals: key)
            .submitLabel(.done)
    }
}

private extension View {
    /// A web address: no capitals, no corrections, the URL keyboard on the iPhone.
    @ViewBuilder
    func onboardingURLField() -> some View {
        #if os(iOS)
        self.keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        #else
        self.autocorrectionDisabled()
        #endif
    }
}
