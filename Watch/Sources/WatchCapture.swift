import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore

/// v18: what the hero's "+" opens – capture on the wrist in one place. "Wiederholen · 1 PH · 3.2 · Aufgabe" books the
/// last block again after one confirmation (the banner offers "Widerrufen"), "Power-Hours" opens the area picker (both
/// hidden while the power-hours come from the apps), "Messwert" the day's counters and values.
struct WatchCaptureView: View {
    let context: WeekContext
    /// The saved block (for "Widerrufen"), its power-hours and the area's title – WatchHomeView's banner.
    let onSaved: (WorkBlock, Double, String) -> Void
    @Environment(\.modelContext) private var modelContext
    @State private var last: WatchLastWork?
    @State private var loaded = false
    @State private var confirmsRepeat = false

    static let title = "Erfassen"
    /// v13 §1.3.1: the power-hours come from the apps – the watch offers no own entry.
    static let workFromAppsText = "Power-Hours kommen aus Theo"

    /// The last block, while its area is still in the week's plan.
    private var repeatable: WatchLastWork? {
        guard let last, context.category(last.categoryKey) != nil, !last.task.isEmpty else { return nil }
        return last
    }

    var body: some View {
        let workFromApps: Bool = context.workFromApps
        let work: WatchLastWork? = repeatable
        List {
            if workFromApps {
                Section {
                    Text(WatchCaptureView.workFromAppsText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                } header: {
                    Text("Power-Hours")
                }
            } else {
                Section {
                    if let work {
                        WatchRepeatRow(work: work) {
                            confirmsRepeat = true
                        }
                    }
                    NavigationLink(value: WatchRoute.powerHours) {
                        Label("Power-Hours", systemImage: "bolt")
                            .frame(minHeight: WatchTokens.rowHeight)
                    }
                    .accessibilityHint("Bereich, Menge und Wofür wählen")
                } header: {
                    Text("Power-Hours")
                }
            }
            Section {
                NavigationLink(value: WatchRoute.measures) {
                    Label("Messwert", systemImage: "plusminus.circle")
                        .frame(minHeight: WatchTokens.rowHeight)
                }
                .accessibilityHint("Zähler und Werte von heute")
            }
        }
        .navigationTitle(WatchCaptureView.title)
        .confirmationDialog(WatchCaptureView.confirmTitle(work), isPresented: $confirmsRepeat, titleVisibility: .visible) {
            Button("Buchen") {
                book()
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(work?.task ?? "")
        }
        .onAppear { load() }
    }

    /// "1 PH für 3.2 buchen?"
    static func confirmTitle(_ work: WatchLastWork?) -> String {
        guard let work else { return "Buchen?" }
        return "\(Format.powerHours(work.amount)) für \(work.categoryKey) buchen?"
    }

    /// "1 PH · 3.2 · Aufgabe"
    static func repeatText(_ work: WatchLastWork) -> String {
        "\(Format.powerHours(work.amount)) · \(work.categoryKey) · \(work.task)"
    }

    /// The block booked on this watch last; before the first one, the newest of the last 60 days (any device).
    private func load() {
        guard !loaded else { return }
        loaded = true
        if let stored = WatchLastWork.load() {
            last = stored
            return
        }
        guard let combo = TrackerStore(context: modelContext).recentWorkCombos(limit: 1).first else { return }
        last = WatchLastWork(categoryKey: combo.categoryKey, task: combo.task, amount: combo.powerHours)
    }

    /// Books the block again for today; WatchHomeView goes back to the hero with "+1 PH · Bereich – Widerrufen".
    private func book() {
        guard let work = repeatable, let category = context.category(work.categoryKey) else { return }
        let hours: Double = WatchPowerHourAmount.snap(work.amount)
        let store = TrackerStore(context: modelContext)
        let block: WorkBlock = store.addWork(day: context.today, categoryKey: work.categoryKey, task: work.task, powerHours: hours)
        WatchLastWork(categoryKey: work.categoryKey, task: work.task, amount: hours).remember()
        onSaved(block, hours, category.title)
    }
}

/// "Wiederholen" and below it "1 PH · 3.2 · Aufgabe".
private struct WatchRepeatRow: View {
    let work: WatchLastWork
    let action: () -> Void

    var body: some View {
        let detail: String = WatchCaptureView.repeatText(work)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Label("Wiederholen", systemImage: "arrow.clockwise")
                    .font(.footnote.weight(.semibold))
                Text(detail)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(minHeight: WatchTokens.rowHeight)
        }
        .accessibilityLabel("Wiederholen · \(detail)")
        .accessibilityHint("Bucht es nach einer Rückfrage noch einmal für heute")
    }
}

/// v18 "Messwert": today's counters (with − / +) and the other values (crown editor) in one list.
struct WatchMeasureList: View {
    let context: WeekContext

    static let title = "Messwert"
    static let emptyText = "Heute gibt es keine Werte zu erfassen."

    /// The counters first, then the other values entered on the watch (`WatchPages.isPageValue`).
    static func values(_ context: WeekContext) -> [MeasureDefinition] {
        context.measures.filter { WatchPages.isPageValue($0, in: context) }
    }

    /// CI "value-editor": the first value the crown editor can change today (not from a connected app).
    static func firstEditable(_ context: WeekContext) -> MeasureDefinition? {
        let all: [MeasureDefinition] = WatchPages.counters(context) + values(context)
        return all.first { measure in
            WatchMeasureKind.of(measure, in: context) == .value && context.valueSource(measure, on: context.today) == nil
        }
    }

    var body: some View {
        let counters: [MeasureDefinition] = WatchPages.counters(context)
        let values: [MeasureDefinition] = WatchMeasureList.values(context)
        List {
            if counters.isEmpty && values.isEmpty {
                Text(WatchMeasureList.emptyText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !counters.isEmpty {
                Section {
                    ForEach(counters) { measure in
                        WatchMeasureRow(measure: measure, context: context)
                    }
                } header: {
                    Text("Zähler")
                }
            }
            if !values.isEmpty {
                Section {
                    ForEach(values) { measure in
                        WatchMeasureRow(measure: measure, context: context)
                    }
                } header: {
                    Text("Werte")
                }
            }
        }
        .navigationTitle(WatchMeasureList.title)
    }
}
