import SwiftUI
import ThaliaCore

// v15 (TASKS-v15 §2): "Tage nachtragen" in "Woche abschließen" – every day of the week up to today with what is still
// open; a tap opens the day as one list (points and values by category) to fill in late, "Weiter" goes to the next open
// day and finally back to the closing.

/// The section in `CloseWeekForm`: one row per day, shown while the week is open and a day still has something open.
struct CatchUpDaysSection: View {
    let context: WeekContext
    @Binding var selection: DayKey?
    /// Kv12: true when the first row comes on screen, false when it leaves – the closing's step bar tracks
    /// "Nachtragen" with it (on that one row only: one insert and one remove per step).
    var onFirstRow: (Bool) -> Void = { _ in }

    var body: some View {
        let days: [DayKey] = CatchUp.days(of: context.week, today: context.today)
        let open: [DayKey] = CatchUp.openDays(days, overall: context.score.days)
        if !open.isEmpty {
            Section {
                ForEach(days, id: \.self) { day in
                    let isFirst: Bool = day == days.first
                    CatchUpDayRow(context: context, day: day) { selection = day }
                        .onAppear { if isFirst { onFirstRow(true) } }
                        .onDisappear { if isFirst { onFirstRow(false) } }
                }
            } header: {
                SectionHeader("Tage nachtragen")
            } footer: {
                InfoNote(CatchUp.summary(openDays: open.count) + " – jede Zeile öffnet ihren Tag.",
                         detail: "Für Tage, an denen du nicht zum Eintragen gekommen bist: Jede Zeile öffnet ihren Tag mit allen Punkten und Werten nach Kategorien. „Weiter“ führt zum nächsten offenen Tag, danach zurück zum Abschluss. Die Wertung oben rechnet sofort mit.")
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
                        .font(.rowTitle.weight(.semibold))
                        .foregroundStyle(.primary)
                    if context.isClosed(day) {
                        Text("Tag abgeschlossen")
                            .font(.rowMeta)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: Space.s)
                Text(status == .excused ? context.excusedName(day) : status.label)
                    .font(.rowDetail.weight(isOpen(status) ? .semibold : .regular))
                    .foregroundStyle(isOpen(status) ? Color.statusOrange : Color.secondary)
                    .thaliaNumber()
                if status.opens {
                    Image(systemName: "chevron.right")
                        .font(.thaliaCaption.weight(.bold))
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

/// v18: "Offen" shows only what was open when the day opened; "Alle" every point and value.
private enum CatchUpFilter: Hashable {
    case open, all
}

/// One day as a list: head with ring, "Offen | Alle", "Alle offenen …", then each category with its points and values;
/// "Weiter" floats at the bottom, always in reach.
private struct CatchUpDayList: View {
    let context: WeekContext
    let day: DayKey
    @Binding var selection: DayKey?
    @Environment(AppModel.self) private var app
    @Environment(HealthService.self) private var health
    /// The spending being changed in an input row (R46).
    @State private var editingExpense: MeasureEntry?
    /// v18: "Offen" by default.
    @State private var filter: CatchUpFilter = .open
    /// v18: what was open as the day opened (points without a mark, values without a value) – a row stays while it is
    /// filled in, so nothing jumps away under the finger.
    @State private var openAtStart: Set<String> = []
    /// The day `openAtStart` belongs to; until it is set the open rows are read live.
    @State private var openDay: DayKey?

    /// The day's points of a category as Today shows them first: not derived, not secondary, not met elsewhere.
    private func items(_ category: TrackCategory) -> [PlanItem] {
        context.items(in: category, on: day).filter {
            !context.isDerived($0) && !$0.isSecondary && !context.isQuotaMetElsewhere($0, on: day)
        }
    }

    /// The day's values of a category in their groups' order.
    private func measures(_ category: TrackCategory) -> [MeasureDefinition] {
        context.measureGroups(categoryKey: category.key, on: day).flatMap { $0.measures }
    }

    private static func itemKey(_ item: PlanItem) -> String { "i|" + item.code }
    private static func measureKey(_ measure: MeasureDefinition) -> String { "m|" + measure.code }

    /// What is open right now: points without a mark, values still missing.
    private func currentOpen() -> Set<String> {
        var keys: Set<String> = []
        for category in context.todayCategories(day) {
            for item in items(category) where context.mark(item, on: day) == nil {
                keys.insert(CatchUpDayList.itemKey(item))
            }
            for measure in measures(category) where context.countsAsMissing(measure, on: day) {
                keys.insert(CatchUpDayList.measureKey(measure))
            }
        }
        return keys
    }

    /// The rows "Offen" shows: as the day opened, read live until then.
    private var shownOpen: Set<String> {
        openDay == day ? openAtStart : currentOpen()
    }

    var body: some View {
        let categories: [TrackCategory] = context.todayCategories(day)
        let open: Set<String> = shownOpen
        let showsAll: Bool = filter == .all
        let visible: [TrackCategory] = showsAll ? categories : categories.filter { hasOpenRows($0, open: open) }
        let complete: Bool = CatchUp.status(context.score.days[day]) == .complete
        let onlyOpen: Set<String>? = showsAll ? nil : open
        List {
            Section {
                head
                Picker("", selection: $filter) {
                    Text("Offen").tag(CatchUpFilter.open)
                    Text("Alle").tag(CatchUpFilter.all)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Zeigen")
            }
            if !showsAll && visible.isEmpty {
                Section {
                    allDone
                }
            }
            ForEach(visible, id: \.key) { category in
                categorySection(category, open: onlyOpen)
            }
        }
        .compactListSections()
        .safeAreaInset(edge: .bottom) {
            nextButton
                .padding(.horizontal, Space.l)
                .padding(.bottom, Space.s)
        }
        .navigationTitle(day.shortLabel)
        .inlineNavigationTitle()
        .scrollDismissesKeyboard(.interactively)
        .sensoryFeedback(.success, trigger: complete) { old, new in !old && new }
        .onAppear { remember(day) }
        .onChange(of: day) { _, newDay in
            editingExpense = nil
            remember(newDay)
        }
        .task(id: day) {
            await health.load(day: day, measures: context.measures.compactMap(\.record))
        }
    }

    /// v18: the open rows of a newly shown day, read once.
    private func remember(_ shown: DayKey) {
        guard openDay != shown else { return }
        openAtStart = currentOpen()
        openDay = shown
    }

    private func hasOpenRows(_ category: TrackCategory, open: Set<String>) -> Bool {
        items(category).contains { open.contains(CatchUpDayList.itemKey($0)) }
            || measures(category).contains { open.contains(CatchUpDayList.measureKey($0)) }
    }

    /// v18: "Offen" with nothing (left) to fill in.
    private var allDone: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label("Alles erfasst", systemImage: "checkmark.circle.fill")
                .font(.rowTitle.weight(.semibold))
                .foregroundStyle(Color.statusGreen)
            Text("„Alle“ zeigt jeden Punkt und Wert des Tages.")
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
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
                        .font(.cardTitle)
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
                QuickAllMenu(items: tickable, day: day, context: context, scope: day.shortLabel, title: "Alle offenen …")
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

    /// `open`: only these rows ("Offen"); nil: every row ("Alle").
    @ViewBuilder
    private func categorySection(_ category: TrackCategory, open: Set<String>?) -> some View {
        let points: [PlanItem] = items(category).filter { item in
            open.map { $0.contains(CatchUpDayList.itemKey(item)) } ?? true
        }
        let values: [MeasureDefinition] = measures(category).filter { measure in
            open.map { $0.contains(CatchUpDayList.measureKey(measure)) } ?? true
        }
        if !points.isEmpty || !values.isEmpty {
            Section {
                ForEach(points) { item in
                    ItemMarkRow(item: item, context: context, day: day)
                }
                ForEach(values) { measure in
                    measureRow(measure)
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

    /// "Weiter: Di, 8. Dez." to the next day with something open; after the last: back to the closing. v18: floats at
    /// the bottom, always in reach.
    private var nextButton: some View {
        let days: [DayKey] = CatchUp.days(of: context.week, today: context.today)
        let next: DayKey? = CatchUp.next(after: day, days: days, overall: context.score.days)
        return Button {
            withMotion(.snappy) { selection = next }
        } label: {
            HStack(spacing: Space.xs) {
                Text(next.map { "Weiter: \($0.shortLabel)" } ?? "Zurück zum Abschluss")
                    .thaliaLineLimit(1)
                Image(systemName: next == nil ? "flag.checkered" : "chevron.right")
                    .font(.thaliaCaption.weight(.bold))
            }
            .font(.rowDetail.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .tint(Color.accentFill)
        .controlSize(.large)
    }
}
