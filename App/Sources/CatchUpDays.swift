import SwiftUI
import ThaliaCore

// v15 (TASKS-v15 §2): "Tage nachtragen" in "Woche abschließen" – every day of the week up to today with what is still
// open; a tap opens the day as one list (points and values by category) to fill in late, "Weiter" goes to the next open
// day and finally back to the closing.

/// The section in `CloseWeekForm`: one row per day, shown while the week is open and a day still has something open.
struct CatchUpDaysSection: View {
    let context: WeekContext
    @Binding var selection: DayKey?

    var body: some View {
        let days: [DayKey] = CatchUp.days(of: context.week, today: context.today)
        let open: [DayKey] = CatchUp.openDays(days, overall: context.score.days)
        if !open.isEmpty {
            Section {
                ForEach(days, id: \.self) { day in
                    CatchUpDayRow(context: context, day: day) { selection = day }
                }
            } header: {
                SectionHeader("Tage nachtragen")
            } footer: {
                InfoNote(CatchUp.summary(openDays: open.count) + " – ein Tipp öffnet den Tag.",
                         detail: "Für Tage, an denen du nicht zum Eintragen gekommen bist: Ein Tipp öffnet den Tag mit allen Punkten und Werten nach Kategorien. „Weiter“ führt zum nächsten offenen Tag, danach zurück zum Abschluss. Die Wertung oben rechnet sofort mit.")
            }
        }
    }
}

/// "Mo, 7. Dez. · 6 offen" with the day's ring; days with nothing to fill in can't be opened.
private struct CatchUpDayRow: View {
    let context: WeekContext
    let day: DayKey
    let open: () -> Void

    var body: some View {
        let overall: DayOverall? = context.score.days[day]
        let status: CatchUp.Status = CatchUp.status(overall)
        Button(action: open) {
            HStack(spacing: Space.m) {
                FillRing(fill: overall?.coverage ?? 0, score: nil, size: 28,
                         excusedSymbol: status == .excused ? DayTypes.symbol(for: context.dayType(day)) : nil)
                VStack(alignment: .leading, spacing: 1) {
                    Text(day.shortLabel)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    if context.isClosed(day) {
                        Text("Tag abgeschlossen")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: Space.s)
                Text(status == .excused ? context.excusedName(day) : status.label)
                    .font(.subheadline.weight(isOpen(status) ? .semibold : .regular))
                    .foregroundStyle(isOpen(status) ? Color.statusOrange : Color.secondary)
                    .thaliaNumber()
                if status.opens {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!status.opens)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(day.longLabel), \(status == .excused ? context.excusedName(day) : status.label)")
        .accessibilityHint(status.opens ? "Öffnet den Tag zum Nachtragen" : "")
    }

    private func isOpen(_ status: CatchUp.Status) -> Bool {
        if case .open = status { return true }
        return false
    }
}

/// The day pushed from "Tage nachtragen" – reads the week itself, so every mark and value shows at once.
struct CatchUpDayView: View {
    let week: WeekKey
    let day: DayKey
    @Binding var selection: DayKey?
    @Environment(AppModel.self) private var app

    var body: some View {
        WeekReader(week: week, today: app.today) { context in
            CatchUpDayList(context: context, day: day, selection: $selection)
        }
    }
}

/// One day as a list: head with ring, "Alle offenen Punkte …", then each category with its points and values, then
/// "Weiter".
private struct CatchUpDayList: View {
    let context: WeekContext
    let day: DayKey
    @Binding var selection: DayKey?
    @Environment(AppModel.self) private var app
    @Environment(HealthService.self) private var health
    /// The spending being changed in an input row (R46).
    @State private var editingExpense: MeasureEntry?

    /// The day's points of a category as Today shows them first: not derived, not secondary, not met elsewhere.
    private func items(_ category: TrackCategory) -> [PlanItem] {
        context.items(in: category, on: day).filter {
            !context.isDerived($0) && !$0.isSecondary && !context.isQuotaMetElsewhere($0, on: day)
        }
    }

    var body: some View {
        let categories: [TrackCategory] = context.todayCategories(day)
        List {
            Section {
                head
            }
            ForEach(categories, id: \.key) { category in
                categorySection(category)
            }
            Section {
                nextButton
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        }
        .compactListSections()
        .navigationTitle(day.shortLabel)
        .inlineNavigationTitle()
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: day) { _, _ in editingExpense = nil }
        .task(id: day) {
            await health.load(day: day, measures: context.measures.compactMap(\.record))
        }
    }

    // MARK: Head

    private var head: some View {
        let overall: DayOverall? = context.score.days[day]
        let status: CatchUp.Status = CatchUp.status(overall)
        let tickable: [PlanItem] = context.tickable(context.items(on: day).filter { !$0.isSecondary && !context.isQuotaMetElsewhere($0, on: day) }, on: day)
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.l) {
                FillRing(fill: overall?.coverage ?? 0, score: nil, size: 52, lineWidth: 6, showsValue: true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(day.longLabel)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(headSentence(status))
                        .font(.rowDetail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            if tickable.contains(where: { context.mark($0, on: day) == nil }) {
                QuickAllMenu(items: tickable, day: day, context: context, scope: day.shortLabel, title: "Alle offenen Punkte des Tages …")
            }
        }
        .padding(.vertical, Space.xs)
    }

    /// "6 Punkte sind noch offen." · "Alles erfasst."
    private func headSentence(_ status: CatchUp.Status) -> String {
        switch status {
        case .open(let count): return count == 1 ? "1 Punkt ist noch offen." : "\(count) Punkte sind noch offen."
        case .complete: return "Alles erfasst."
        case .excused: return "\(context.excusedName(day)) – der Tag zählt nicht."
        case .nothingDue: return "Für diesen Tag ist nichts geplant."
        }
    }

    // MARK: Categories

    @ViewBuilder
    private func categorySection(_ category: TrackCategory) -> some View {
        let points: [PlanItem] = items(category)
        let groups = context.measureGroups(categoryKey: category.key, on: day)
        if !points.isEmpty || !groups.isEmpty {
            Section {
                ForEach(points) { item in
                    ItemMarkRow(item: item, context: context, day: day)
                }
                ForEach(groups, id: \.group) { group in
                    ForEach(group.measures) { measure in
                        measureRow(measure)
                    }
                }
            } header: {
                categoryHeader(category)
            }
        }
    }

    private func categoryHeader(_ category: TrackCategory) -> some View {
        let blank: Int = context.score.category(category.key, on: day).blank
        return HStack {
            Text("\(category.key) \(category.title)")
            Spacer(minLength: Space.s)
            if blank > 0 {
                Text("\(blank) offen")
                    .foregroundStyle(Color.statusOrange)
            }
        }
    }

    @ViewBuilder
    private func measureRow(_ measure: MeasureDefinition) -> some View {
        if context.isExpense(measure) {
            ExpenseInputRow(measure: measure, context: context, day: day, editing: $editingExpense)
            ForEach(context.expenseEntries(measure, on: day)) { expense in
                ExpenseEntryRow(entry: expense, onEdit: { editingExpense = expense })
            }
            AppExpenseRows(context: context, measure: measure, day: day)
        } else {
            // No "Erfassen" for power-hours here – it would open another sheet over the closing.
            MeasureRow(measure: measure, context: context, day: day,
                       healthSuggestion: context.dayValue(measure, on: day) == nil ? health.suggestion(code: measure.code, day: day) : nil,
                       offersWorkButton: false)
        }
    }

    // MARK: Weiter

    /// "Weiter: Di, 8. Dez." to the next day with something open; after the last: back to the closing.
    private var nextButton: some View {
        let days: [DayKey] = CatchUp.days(of: context.week, today: context.today)
        let next: DayKey? = CatchUp.next(after: day, days: days, overall: context.score.days)
        return Button {
            withAnimation(.snappy) { selection = next }
        } label: {
            HStack(spacing: Space.xs) {
                Text(next.map { "Weiter: \($0.shortLabel)" } ?? "Zurück zum Abschluss")
                    .lineLimit(1)
                Image(systemName: next == nil ? "flag.checkered" : "chevron.right")
                    .font(.caption.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
        .thaliaSecondaryAction()
        .controlSize(.large)
    }
}
