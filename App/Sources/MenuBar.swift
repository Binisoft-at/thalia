/// Thalia in the Mac menu bar (R96): today's status, today's open points to mark (v18), power-hours and a spending
/// without opening the window. On by default, switch in Settings. (The key is known on every platform, because
/// AppModel reads it.)
enum MenuBarSettings {
    static let enabledKey = "menubar.enabled"
}

#if os(macOS)
import SwiftUI
import SwiftData
import AppKit
import BinisoftKit
import ThaliaCore

/// The label in the menu bar: the symbol and "73 %" / "7,5" – only the symbol without a plan.
/// Deliberately just text and an image (no query): that is what the menu bar shows reliably.
struct MenuBarLabel: View {
    let title: String

    var body: some View {
        if title.isEmpty {
            Image(systemName: "sun.max")
        } else {
            HStack(spacing: 4) {
                Image(systemName: "sun.max")
                Text(title)
                    .monospacedDigit()
            }
        }
    }
}

/// The menu bar window.
struct MenuBarContent: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    @State private var combos: [WorkCombo] = []
    @State private var categories: [MenuBarCategory] = []
    @State private var categoryKey = ""
    @State private var powerHours: Double = 1
    @State private var task = ""
    @State private var amountText = ""
    @State private var purpose = ""
    /// v11 P4.7: the toast of the last power-hours or spending saved here – its line with "Widerrufen" shows
    /// while that toast is the current one (the toast center clears it after 4.5 s).
    @State private var lastToastID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // v11 P4.18: a lasting sync problem.
            SyncProblemBar(compact: true)
            // v11 P2.14: the day's line needs no goal year.
            WeekReader(week: app.today.week, today: app.today, goalYear: false) { context in
                captureContent(context)
            }
            confirmationRow
            Divider()
            HStack {
                Button("Thalia öffnen", systemImage: "macwindow") { openMain() }
                Spacer()
                Button("Tag abschließen…", systemImage: "moon.stars") { closeDay() }
            }
            Button("Einstellungen…", systemImage: "gearshape") { openThaliaSettings() }
                .buttonStyle(.borderless)
                .font(Font.thaliaCaption)
        }
        .padding(14)
        .frame(width: MenuBarContent.width)
        .onAppear {
            reload()
            // v11 P4.15: a Mac used only through the menu bar notes itself in "Geräte im Abgleich".
            app.recordDeviceSeen()
        }
        // Areas and "recent" combos from other devices (R96).
        .onChange(of: app.syncTick) { _, _ in reload() }
    }

    /// The day's status, then power-hours and a spending – v13 (TASKS-v13 §1.3): neither while a connected app
    /// delivers it (Theo the power-hours, Finn the spending: then Finn's "eingetragen").
    private func captureContent(_ context: WeekContext) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MenuBarStatus(context: context, day: app.today)
            // v18: today's open points with ✓ ½ ✗ – not on a sick or holiday day (nothing is due).
            if context.hasPlan && !context.isExcused(app.today) {
                Divider()
                MenuBarOpenSection(context: context, day: app.today) { openToday() }
            }
            // Kv12 wave 2: not with power-hours off („Mein Tracking“).
            if !context.workFromApps && context.tracking.usesPowerHours {
                Divider()
                workSection
            }
            if !context.spendingInFinn {
                Divider()
                expenseSection
            } else if context.finnDeliversSpending {
                // v14 (TASKS-v14 §1.2): Finn's amounts of today and the week.
                Divider()
                Label(AppDayTexts.finnLine(context, day: app.today), systemImage: "eurosign.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if let logged = context.finnLogged(on: app.today) {
                Divider()
                Label(GlanceText.finnLine(logged, day: app.today, today: app.today),
                      systemImage: logged ? "checkmark.circle.fill" : "circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// v11 P4.7: "1 PH · Wofür" with "Widerrufen" while its toast is current – then it goes by itself.
    @ViewBuilder
    private var confirmationRow: some View {
        if let toast = app.toasts.current, toast.id == lastToastID {
            HStack(spacing: 8) {
                Label(toast.message, systemImage: "checkmark.circle.fill")
                    .font(Font.thaliaCaption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                if toast.undo != nil {
                    Button("Widerrufen") {
                        app.toasts.performUndo()
                        reload()
                    }
                    .font(Font.thaliaCaption.weight(.semibold))
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    // MARK: Power-hours

    private var workSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Power-Hours")
                .font(.subheadline.weight(.semibold))
            ForEach(combos) { combo in
                Button {
                    fill(combo)
                } label: {
                    Text(comboText(combo))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .help("Füllt Bereich, Menge und Wofür")
            }
            Picker("Bereich", selection: $categoryKey) {
                Text("Bereich wählen").tag("")
                ForEach(categories) { category in
                    Text(category.label).tag(category.key)
                }
            }
            .pickerStyle(.menu)
            // v11 P4.7: the range of the power-hours sheet (a recent 10 PH stays 10).
            Stepper(value: $powerHours, in: MenuBarContent.powerHoursRange, step: 0.25) {
                Text("Menge: \(Format.powerHours(powerHours))")
                    .monospacedDigit()
            }
            HStack {
                TextField("Wofür?", text: $task)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(saveWork)
                Button("Erfassen", action: saveWork)
                    .disabled(!canSaveWork)
            }
        }
    }

    private var canSaveWork: Bool {
        !categoryKey.isEmpty && !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func comboText(_ combo: WorkCombo) -> String {
        "\(combo.categoryKey) · \(combo.task) · \(Format.powerHours(combo.powerHours))"
    }

    /// v11 P4.7: power-hours in the menu bar – the same range as the power-hours sheet.
    static let powerHoursRange: ClosedRange<Double> = 0.25...16

    /// A tap fills the form; "Erfassen" saves it (the area stays a deliberate choice, K1).
    private func fill(_ combo: WorkCombo) {
        categoryKey = combo.categoryKey
        powerHours = min(max(combo.powerHours, MenuBarContent.powerHoursRange.lowerBound), MenuBarContent.powerHoursRange.upperBound)
        task = combo.task
    }

    private func saveWork() {
        guard canSaveWork else { return }
        let what: String = task.trimmingCharacters(in: .whitespacesAndNewlines)
        app.addPowerHours(powerHours, categoryKey: categoryKey, task: what, day: app.today)
        lastToastID = app.toasts.current?.id
        task = ""
        reload()
    }

    // MARK: Spending

    private var expenseSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ausgabe")
                .font(.subheadline.weight(.semibold))
            HStack {
                TextField("Betrag", text: $amountText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 76)
                Text("€")
                    .foregroundStyle(.secondary)
                TextField("Wofür?", text: $purpose)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(saveExpense)
                Button("Erfassen", action: saveExpense)
                    .disabled(!canSaveExpense)
            }
        }
    }

    private var amount: Double? {
        guard let value = Format.parse(amountText), value > 0, value.isFinite else { return nil }
        return value
    }

    private var canSaveExpense: Bool {
        amount != nil && !purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Every spending with what it was for (K2); creates the week's spending measurement if needed (R97).
    private func saveExpense() {
        guard canSaveExpense, let amount else { return }
        let day: DayKey = app.today
        guard let measure = app.store.expenseMeasure(week: day.week, create: true) else { return }
        let what: String = purpose.trimmingCharacters(in: .whitespacesAndNewlines)
        app.addExpense(amount, what: what, measure: measure, day: day)
        lastToastID = app.toasts.current?.id
        amountText = ""
        purpose = ""
    }

    // MARK: Window

    /// v18: the panel's width – room for six open points with their three marks.
    static let width: CGFloat = 340

    private func openMain() {
        MainWindow.show(openWindow)
    }

    /// v18: „+3 weitere in Thalia“ – the main window on Heute, today (not while a window there holds typed input).
    private func openToday() {
        openMain()
        guard !app.blocksSheetCommands else { return }
        app.goToToday()
    }

    /// v11 P4.7: Thalia's settings window, in front.
    private func openThaliaSettings() {
        openSettings()
        NSApp.activate()
    }

    private func closeDay() {
        openMain()
        guard !app.blocksSheetCommands else { return }
        app.sheet = .closeDay(app.dayToClose())
    }

    private func reload() {
        let store = app.store
        combos = store.recentWorkCombos(limit: 3)
        categories = Array(store.liveCategories().latest(by: \.key, modified: \.modifiedAt).values)
            .sorted { CategoryRecord.sortKey($0.key).lexicographicallyPrecedes(CategoryRecord.sortKey($1.key)) }
            .map { MenuBarCategory(key: $0.key, title: $0.title) }
    }
}

/// An area in the menu: "3.2 Titel".
struct MenuBarCategory: Identifiable {
    let key: String
    let title: String
    var id: String { key }
    var label: String { title.isEmpty ? key : "\(key) \(title)" }
}

/// v18: today's open points (`WeekContext.openToDo`, as many as the ring counts) – the first six with ✓ ½ ✗ (the marks
/// the point allows), then „+3 weitere in Thalia“. A marked point leaves the list; its line offers „Widerrufen“ for a
/// few seconds. Nothing open: „Alles Wichtige ist erfasst“.
private struct MenuBarOpenSection: View {
    let context: WeekContext
    let day: DayKey
    let openMore: () -> Void
    @Environment(AppModel.self) private var app
    /// The point marked last here – its line with „Widerrufen“.
    @State private var lastMarked: MenuBarMarked?

    /// How many points the panel lists.
    static let limit = 6

    var body: some View {
        let open: [PlanItem] = context.openToDo(on: day)
        VStack(alignment: .leading, spacing: Space.s) {
            Text(MenuBarOpenSection.header(count: open.count))
                .font(.sectionTitle)
                .monospacedDigit()
            if open.isEmpty {
                Label("Alles Wichtige ist erfasst", systemImage: "checkmark.seal")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
            } else {
                ForEach(Array(open.prefix(MenuBarOpenSection.limit))) { (item: PlanItem) in
                    MenuBarOpenRow(item: item, marks: marks(for: item)) { mark in
                        apply(mark, item: item)
                    }
                }
                if open.count > MenuBarOpenSection.limit {
                    Button("+\(open.count - MenuBarOpenSection.limit) weitere in Thalia") { openMore() }
                        .buttonStyle(.borderless)
                        .font(Font.thaliaCaption.weight(.semibold))
                        .help("Öffnet Heute im Hauptfenster")
                }
            }
            if let lastMarked {
                MenuBarMarkedRow(marked: lastMarked) { undo(lastMarked) }
            }
        }
        .task(id: lastMarked?.id) {
            // The line with „Widerrufen“ goes after a few seconds.
            guard lastMarked != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            lastMarked = nil
        }
    }

    /// ✓ ½ ✗ – those the point allows on the day (a weekly point may lose one); none for a point its measurement marks.
    private func marks(for item: PlanItem) -> [Mark] {
        guard !context.isDerived(item) else { return [] }
        let allowed: [Mark] = context.options(item, on: day)
        return [Mark.done, Mark.partial, Mark.missed].filter { allowed.contains($0) }
    }

    /// „Noch offen · 9“.
    static func header(count: Int) -> String {
        count == 0 ? "Noch offen" : "Noch offen · \(count)"
    }

    private func apply(_ mark: Mark, item: PlanItem) {
        let previous: Mark? = context.mark(item, on: day)
        app.setMark(mark, item: item, day: day)
        lastMarked = MenuBarMarked(item: item, day: day, mark: mark, previous: previous)
    }

    private func undo(_ marked: MenuBarMarked) {
        app.setMark(marked.previous, item: marked.item, day: marked.day)
        lastMarked = nil
    }
}

/// v18: a point marked in the menu bar, for „Widerrufen“.
private struct MenuBarMarked {
    let id = UUID()
    let item: PlanItem
    let day: DayKey
    let mark: Mark
    let previous: Mark?
}

/// v18: „1.1 Titel  ✓ ½ ✗“ – one open point in the menu bar.
private struct MenuBarOpenRow: View {
    let item: PlanItem
    let marks: [Mark]
    let onMark: (Mark) -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            KeyBadge(key: item.categoryKey)
            Text(item.title)
                .font(.rowDetail)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(item.title)
            ForEach(marks, id: \.self) { mark in
                MenuBarMarkButton(mark: mark, title: item.title, isProgress: isProgress) {
                    onMark(mark)
                }
            }
        }
    }

    /// Progress points say „Gearbeitet“ (R43).
    private var isProgress: Bool { item.schedule == .progress }
}

/// v18: one of ✓ ½ ✗ – the symbol in the mark's readable colour, the word as help and for VoiceOver.
private struct MenuBarMarkButton: View {
    let mark: Mark
    let title: String
    let isProgress: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: MenuBarMarkButton.symbol(mark))
                .font(Font.body.weight(.semibold))
                .foregroundStyle(MenuBarMarkButton.color(mark))
                .frame(width: 24, height: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .help(word)
        .accessibilityLabel("\(word): \(title)")
    }

    private var word: String { mark.label(progress: isProgress) }

    /// ✓ ½ ✗ as SF Symbols, as Today's mark buttons draw them.
    static func symbol(_ mark: Mark) -> String {
        switch mark {
        case .done: return "checkmark"
        case .partial: return "circle.lefthalf.filled"
        case .missed: return "xmark"
        case .notApplicable: return "minus"
        }
    }

    static func color(_ mark: Mark) -> Color {
        switch mark {
        case .done: return Color.statusGreen
        case .partial: return Color.statusOrange
        case .missed: return Color.statusRed
        case .notApplicable: return Color.textSecondary
        }
    }
}

/// v18: „✓ Titel“ with „Widerrufen“ after a mark in the menu bar.
private struct MenuBarMarkedRow: View {
    let marked: MenuBarMarked
    let undo: () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            // The mark itself leads („✗ Titel“) – no checkmark symbol next to a ✗.
            Text(text)
                .font(Font.thaliaCaption)
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
            Spacer(minLength: Space.xs)
            Button("Widerrufen", action: undo)
                .font(Font.thaliaCaption.weight(.semibold))
                .buttonStyle(.borderless)
        }
    }

    /// „✓ Titel“.
    private var text: String { marked.mark.symbol + " " + marked.item.title }
}

/// "Heute · Mo, 16. Nov." and "73 % erfasst · 11 offen".
private struct MenuBarStatus: View {
    let context: WeekContext
    let day: DayKey

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Heute · \(day.shortLabel)")
                .font(.headline)
            Text(line)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var line: String {
        guard context.hasPlan else { return "Kein Plan" }
        // v8: "Krank – zählt nicht" names the day type.
        return GlanceText.dayLine(context.score.days[day], closed: context.isClosed(day), open: context.openCount(on: day),
                                  type: context.dayType(day))
    }
}
#endif
