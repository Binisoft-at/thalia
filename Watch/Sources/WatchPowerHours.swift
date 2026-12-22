import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore

/// Page 1's navigation (R48): value based, so "Sichern" can clear the whole stack at once. v18: power-hours in two
/// steps (amount with the crown, then "Wofür"), the "+" capture list, its value list and the value editor.
enum WatchRoute: Hashable {
    case powerHours
    /// v18: step 1 – the amount, the crown already on it.
    case powerHourAmount(categoryKey: String)
    /// v18: step 2 – what it was for; a recent description saves with one tap.
    case powerHourTask(categoryKey: String, amount: Double)
    /// v18: the hero's "+" (WatchCapture.swift).
    case capture
    /// v18: "Messwert" in the capture list – the day's counters and values.
    case measures
    /// v18: the crown editor of one measurement (CI "value-editor").
    case valueEditor(code: String)
}

/// The screens behind page 1's navigation path.
struct WatchRouteView: View {
    let route: WatchRoute
    let context: WeekContext
    /// v18: the next screen (the amount's "Weiter").
    let onPush: (WatchRoute) -> Void
    /// The saved block (for "Widerrufen", v11 P8.7), its power-hours and the area's title.
    let onSaved: (WorkBlock, Double, String) -> Void

    var body: some View {
        switch route {
        case .powerHours:
            WatchPowerHourPicker(context: context)
        case .powerHourAmount(let key):
            if let category = context.category(key) {
                WatchPowerHourAmount(category: category, context: context) { hours in
                    onPush(WatchRoute.powerHourTask(categoryKey: key, amount: hours))
                }
            } else {
                WatchRouteView.missingArea
            }
        case .powerHourTask(let key, let amount):
            if let category = context.category(key) {
                WatchPowerHourTask(category: category, day: context.today, amount: amount, onSaved: onSaved)
            } else {
                WatchRouteView.missingArea
            }
        case .capture:
            WatchCaptureView(context: context, onSaved: onSaved)
        case .measures:
            WatchMeasureList(context: context)
        case .valueEditor(let code):
            if let measure = context.measure(code: code) {
                WatchValueEditorScreen(measure: measure, context: context)
            } else {
                Text("Diesen Wert gibt es nicht mehr.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private static var missingArea: some View {
        Text("Diesen Bereich gibt es nicht mehr.")
            .font(.footnote)
            .multilineTextAlignment(.center)
    }
}

/// v18: the last block booked on this watch – "Wiederholen" in the capture list books it again. A local preference
/// (UserDefaults "watch.lastWork", JSON), never synced.
struct WatchLastWork: Codable, Equatable {
    var categoryKey: String
    var task: String
    var amount: Double

    static let defaultsKey = "watch.lastWork"

    static func load() -> WatchLastWork? {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(WatchLastWork.self, from: data)
    }

    func remember() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: WatchLastWork.defaultsKey)
    }
}

/// Area first – the business areas on top, each with its week (v11 P8.10); below, today's own power-hours with
/// "Löschen" (v11 P8.7).
struct WatchPowerHourPicker: View {
    let context: WeekContext
    @Environment(\.modelContext) private var modelContext

    /// v11 P8.11: no areas yet – the plan comes from the iPhone over iCloud.
    static let emptyText = "Noch keine Bereiche. Öffne Thalia am iPhone und warte kurz auf iCloud."

    var body: some View {
        let areas: [TrackCategory] = WatchPowerHourPicker.areas(context)
        let blocks: [WorkBlock] = WatchPowerHourPicker.todayBlocks(context)
        List {
            if areas.isEmpty {
                Text(WatchPowerHourPicker.emptyText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(areas) { category in
                NavigationLink(value: WatchRoute.powerHourAmount(categoryKey: category.key)) {
                    WatchAreaLabel(category: category, week: WatchPowerHourPicker.weekTarget(for: category, in: context))
                }
            }
            if !blocks.isEmpty {
                Section {
                    ForEach(blocks) { block in
                        Text(WatchPowerHourPicker.blockText(block))
                            .font(.footnote)
                            .lineLimit(2)
                            .swipeActions(edge: .trailing) {
                                Button("Löschen", role: .destructive) {
                                    delete(block)
                                }
                            }
                    }
                } header: {
                    Text("Heute erfasst")
                }
            }
        }
        .navigationTitle("Bereich")
    }

    /// The business areas (goal 3 without the morning routine), else all categories.
    static func areas(_ context: WeekContext) -> [TrackCategory] {
        let business = context.categories.filter { $0.goalKey == "3" && $0.key != "3.1" }
        return business.isEmpty ? context.categories : business
    }

    /// v11 P8.7: today's own power-hours, newest first – never the derived ones ("aus Theo", read only).
    static func todayBlocks(_ context: WeekContext) -> [WorkBlock] {
        context.work(on: context.today).sorted { $0.createdAt > $1.createdAt }
    }

    /// "1 PH · 3.2 · Aufgabe"
    static func blockText(_ block: WorkBlock) -> String {
        "\(Format.powerHours(block.hours)) · \(block.categoryKey) · \(block.task)"
    }

    /// v11 P8.10: the week's target of a measurement fed by this area's power-hours (`arbeit:<area>`), scaled for
    /// sick and holiday days like the widget; nil without one.
    static func weekTarget(for category: TrackCategory, in context: WeekContext) -> WeeklyTarget? {
        context.weeklyTargets.first { target in
            guard case .work(let key)? = context.record(target.measure)?.source else { return false }
            return key == category.key
        }
    }

    /// v11 P8.7: "Löschen" – the block goes to "Zuletzt gelöscht" (restorable there).
    private func delete(_ block: WorkBlock) {
        TrackerStore(context: modelContext).trash([block])
        WatchHaptic.click.play()
    }
}

/// An area in the picker: "3.2 Website" and, with a weekly target, "6/8 PH · Woche" (green once met, v11 P8.10).
private struct WatchAreaLabel: View {
    let category: TrackCategory
    let week: WeeklyTarget?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(category.key) \(category.title)")
            if let week {
                Text(WatchAreaLabel.weekText(week))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(WatchAreaLabel.weekColor(week))
            }
        }
    }

    /// "6/8 PH · Woche" – the value and the scaled target as screens show them (P1.7).
    static func weekText(_ week: WeeklyTarget) -> String {
        let value: String = Format.amount(week.value, unit: week.unit)
        let target: String = Format.amount(target: week.target, unit: week.unit)
        return "\(value)/\(target) \(week.unit) · Woche"
    }

    static func weekColor(_ week: WeeklyTarget) -> Color {
        week.isMet ? Color.green : Color.secondary
    }
}


/// v18 R48, step 1: the amount – the crown is on the number at once (0,25–8 PH in quarter steps, starts at 1 PH), quick
/// chips „0,5“ „1“ „2“, today's and the week's power-hours of the area below. "Weiter" (top right, also Double Tap)
/// goes on to "Wofür".
struct WatchPowerHourAmount: View {
    let category: TrackCategory
    let context: WeekContext
    let onNext: (Double) -> Void
    @State private var amount: Double = 1
    @FocusState private var crownFocused: Bool
    /// This screen is the top one – "Wofür" pushed above it owns Double Tap then (one per screen).
    @State private var isTop = false

    /// The quick amounts.
    static let chips: [Double] = [0.5, 1, 2]
    /// The ring's scale without a weekly target: the crown's whole range.
    static let maxHours: Double = 8

    /// Quarter steps between 0,25 and 8 PH.
    static func snap(_ value: Double) -> Double {
        min(maxHours, max(0.25, (value * 4).rounded() / 4))
    }

    /// Today's power-hours of the area so far.
    static func todayHours(_ category: TrackCategory, in context: WeekContext) -> Double {
        context.work(on: context.today).filter { $0.categoryKey == category.key }.reduce(0) { $0 + $1.hours }
    }

    /// "Heute 2 PH · Woche 6/8 PH"; the area's title when there is neither.
    static func caption(today: Double, week: WeeklyTarget?, title: String) -> String {
        var parts: [String] = []
        if today > 0 { parts.append("Heute \(Format.powerHours(today))") }
        if let week {
            let value: String = Format.amount(week.value, unit: week.unit)
            let target: String = Format.amount(target: week.target, unit: week.unit)
            parts.append("Woche \(value)/\(target) \(week.unit)")
        }
        return parts.isEmpty ? title : parts.joined(separator: " · ")
    }

    /// With a weekly target: the week after this entry; without: the amount on the crown's range.
    static func ringProgress(hours: Double, week: WeeklyTarget?) -> Double {
        guard let week, week.target.scaleMax > 0 else { return hours / maxHours }
        return (week.value + hours) / week.target.scaleMax
    }

    var body: some View {
        let hours: Double = WatchPowerHourAmount.snap(amount)
        let week: WeeklyTarget? = WatchPowerHourPicker.weekTarget(for: category, in: context)
        let today: Double = WatchPowerHourAmount.todayHours(category, in: context)
        let progress: Double = WatchPowerHourAmount.ringProgress(hours: hours, week: week)
        let caption: String = WatchPowerHourAmount.caption(today: today, week: week, title: category.title)
        VStack(spacing: 6) {
            WatchRing(progress: progress, label: Format.number(hours, decimals: 2), lineWidth: 7, tint: Brand.accent,
                      caption: "PH")
                .frame(width: 76, height: 76)
                .focusable()
                .focused($crownFocused)
                .digitalCrownRotation($amount, from: 0.25, through: WatchPowerHourAmount.maxHours, by: 0.25,
                                      sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Menge")
                .accessibilityValue(Format.powerHours(hours))
                .accessibilityHint("Mit der Krone einstellen")
            Text(caption)
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
            HStack(spacing: 4) {
                ForEach(WatchPowerHourAmount.chips, id: \.self) { chip in
                    WatchAmountChip(value: chip, isSelected: abs(hours - chip) < 0.001) {
                        amount = chip
                    }
                }
            }
        }
        .defaultFocus($crownFocused, true)
        .onAppear {
            isTop = true
            crownFocused = true
        }
        .onDisappear { isTop = false }
        .navigationTitle(category.key)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Weiter", systemImage: "arrow.right") {
                    onNext(hours)
                }
                .watchPrimaryAction(isTop)
                .accessibilityHint("Weiter zu „Wofür“")
            }
        }
    }
}

/// „0,5“, „1“, „2“ – the chosen amount filled, the others outlined.
private struct WatchAmountChip: View {
    let value: Double
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        if isSelected {
            chip.buttonStyle(.borderedProminent)
                .foregroundStyle(WatchTokens.onAccent)
        } else {
            chip.buttonStyle(.bordered)
        }
    }

    private var chip: some View {
        Button(action: action) {
            Text(Format.number(value, decimals: 2))
                .font(.footnote.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .tint(Brand.accent)
        .accessibilityLabel(Format.powerHours(value))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// v18 R48, step 2: "Wofür" (K1) – a recent description saves with one tap, a dictated one with "Sichern" (top right,
/// Double Tap once there is text). The block is remembered for "Wiederholen" (`WatchLastWork`).
struct WatchPowerHourTask: View {
    let category: TrackCategory
    let day: DayKey
    let amount: Double
    /// The saved block (v11 P8.7: "Widerrufen" on page 1), its power-hours and the area's title.
    let onSaved: (WorkBlock, Double, String) -> Void
    @Environment(\.modelContext) private var modelContext
    @State private var task = ""
    @State private var suggestions: [String] = []

    private var store: TrackerStore { TrackerStore(context: modelContext) }
    private var what: String { task.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let typed: String = what
        List {
            if !suggestions.isEmpty {
                Section {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button(suggestion) {
                            save(suggestion)
                        }
                    }
                } header: {
                    Text("Zuletzt")
                }
            }
            Section {
                TextField("Wofür? (diktieren)", text: $task)
            } header: {
                Text("\(Format.powerHours(amount)) · \(category.key)")
            }
        }
        .navigationTitle("Wofür")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Sichern", systemImage: "checkmark") {
                    save(typed)
                }
                .disabled(typed.isEmpty)
                .watchPrimaryAction(!typed.isEmpty)
            }
        }
        .onAppear {
            suggestions = store.workSuggestions(categoryKey: category.key, limit: 6)
        }
    }

    private func save(_ text: String) {
        let description = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !description.isEmpty else { return }
        let value: Double = WatchPowerHourAmount.snap(amount)
        // v11 P8.7: the block goes along, so the banner on page 1 can take it back.
        let block: WorkBlock = store.addWork(day: day, categoryKey: category.key, task: description, powerHours: value)
        WatchLastWork(categoryKey: category.key, task: description, amount: value).remember()
        onSaved(block, value, category.title)
    }
}
