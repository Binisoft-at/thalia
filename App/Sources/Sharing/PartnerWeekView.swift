import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 3 (A7): what someone shares with this person, read only – their name, the week and its score ring; per
// category the items with a symbol for each day (`SharedMarkState`), the counts, the measures and, when shared, the
// notes; a week picker over the last 8 weeks; „Rückmeldung geben“ (the owner's own questions) → „Gesendet ✓ – ändern“.
// Refreshed on opening, by pulling down and at most every 15 minutes while it is shown. `-DemoScreen share-partner`.

/// A followed person's week (pushed from „Geteilt mit mir“, or in `PartnerWeekSheet`).
struct PartnerWeekView: View {
    let incomingID: String
    @Environment(AppModel.self) private var app
    /// The week picked; nil the newest.
    @State private var week: WeekKey?

    var body: some View {
        let sharing: ShareService = app.sharing
        let share: IncomingShare? = sharing.incomingShare(id: incomingID)
        SharingScroll {
            if let share {
                PartnerWeekContent(share: share, week: $week)
            } else {
                SharingEmptyCard(symbol: "person.crop.circle.badge.questionmark", title: "Nicht mehr da",
                                 text: "Du folgst dieser Person nicht mehr – vielleicht wurde es auf einem anderen Gerät entfernt.")
            }
        }
        .navigationTitle(share.map { (shown: IncomingShare) -> String in sharing.ownerName(of: shown) } ?? "Geteilt mit mir")
        .inlineNavigationTitle()
        .refreshable {
            if let share { await sharing.refresh(share, force: true) }
        }
        #if os(macOS)
        // The Mac has no pull to refresh: „Aktualisieren“ (⌘R).
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                SharingRefreshButton {
                    if let current = sharing.incomingShare(id: incomingID) { await sharing.refresh(current, force: true) }
                }
            }
        }
        #endif
        .task(id: incomingID) {
            await keepFresh()
        }
    }

    /// On opening, then at most every 15 minutes while shown (the task ends when the view goes).
    private func keepFresh() async {
        let sharing: ShareService = app.sharing
        guard let first = sharing.incomingShare(id: incomingID) else { return }
        await sharing.refresh(first, force: true)
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(SharePublishPlan.refreshInterval))
            if Task.isCancelled { return }
            guard let share = sharing.incomingShare(id: incomingID) else { return }
            await sharing.refresh(share, force: false)
        }
    }
}

/// The cards of a followed person's week.
private struct PartnerWeekContent: View {
    let share: IncomingShare
    @Binding var week: WeekKey?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsRemove = false

    var body: some View {
        let sharing: ShareService = app.sharing
        let followed: FollowedShare? = sharing.followedShare(share)
        let snapshot: SharedWeekSnapshot? = followed?.snapshot(week)
        let status: ShareStatus = sharing.status(of: share)
        let name: String = sharing.ownerName(of: share)
        VStack(alignment: .leading, spacing: Space.l) {
            if sharing.isEnded(share) {
                endedCard(name)
            } else if let followed, let snapshot {
                PartnerWeekHeader(snapshot: snapshot, status: status)
                if let problem = status.problem {
                    SharingProblemCard(problem) { retry() }
                }
                weekPicker(followed, selected: snapshot.week)
                feedbackCard(followed, name: name)
                PartnerWeekBody(snapshot: snapshot)
                removeCard(name)
            } else if let problem = status.problem {
                SharingProblemCard(problem) { retry() }
                removeCard(name)
            } else {
                loadingCard(name, status: status)
            }
        }
        .confirmationDialog(sharing.isEnded(share) ? "Eintrag von \(name) entfernen?" : "\(name) nicht mehr folgen?",
                            isPresented: $confirmsRemove, titleVisibility: .visible) {
            Button(sharing.isEnded(share) ? "Entfernen" : "Nicht mehr folgen", role: .destructive, action: remove)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Thalia löscht, was auf diesem Gerät von \(name) gespeichert ist, und deine Rückmeldungen an \(name). Mit dem Link kannst du jederzeit wieder folgen.")
        }
    }

    // MARK: Pieces

    private func weekPicker(_ followed: FollowedShare, selected: WeekKey) -> some View {
        let weeks: [SharedWeekSnapshot] = followed.allWeeks
        let binding = Binding<WeekKey>(get: { selected }, set: { (value: WeekKey) in week = value })
        return HStack(spacing: Space.m) {
            Text("Woche")
                .font(.rowTitle)
            Spacer(minLength: Space.s)
            Picker("Woche", selection: binding) {
                ForEach(weeks, id: \.week) { (shown: SharedWeekSnapshot) in
                    Text(shown.title).tag(shown.week)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            // iOS 26 squeezed the menu and wrapped its title mid-date („KW52 · 21.–“ / „27. Dez.“).
            .fixedSize()
            .disabled(weeks.count < 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    /// „Rückmeldung geben“ (the screen's one primary action) for the owner's running week and the one before – both
    /// listed with their state, the week that needs it first (after the owner closed last week: that one).
    @ViewBuilder
    private func feedbackCard(_ followed: FollowedShare, name: String) -> some View {
        let sharing: ShareService = app.sharing
        let newest: WeekKey = followed.allWeeks.first?.week ?? DayKey.today().week
        let slots: [WeekKey] = ShareFeedbackWeeks.slots(newest: newest)
        let sentWeeks: [WeekKey] = slots.filter { (week: WeekKey) -> Bool in sharing.sentFeedback(share, week: week) != nil }
        let first: WeekKey = ShareFeedbackWeeks.suggested(newest: newest, previous: followed.snapshot(newest.adding(weeks: -1)),
                                                          current: followed.snapshot(newest), sent: sentWeeks)
        let others: [WeekKey] = slots.filter { (week: WeekKey) -> Bool in week != first }
        VStack(alignment: .leading, spacing: Space.m) {
            SharingCardHead("Rückmeldung an \(name)",
                            detail: "\(name) hat ein paar Fragen zur Woche vorbereitet. Deine Antworten gehen an \(name) und fließen in die Wochenplanung von \(name) ein. Plant \(name) mit einer KI, gehen sie dafür auch an den KI-Dienst.")
            if sharing.survey(of: share) != nil {
                feedbackLink(first, primary: true)
                ForEach(others, id: \.self) { (week: WeekKey) in
                    feedbackLink(week, primary: false)
                }
                Text("Gesendete Antworten kannst du noch ändern, bis die Woche danach vorbei ist.")
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("\(name) hat noch keine Fragen für Rückmeldungen – sobald es welche gibt, kannst du hier antworten.")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard(accent: sentWeeks.contains(first) ? nil : Brand.accent)
    }

    /// „Rückmeldung zu KW51 geben“ – or, sent: „KW51: Gesendet ✓ – ändern“.
    @ViewBuilder
    private func feedbackLink(_ week: WeekKey, primary: Bool) -> some View {
        let sent: Bool = app.sharing.sentFeedback(share, week: week) != nil
        let title: String = sent ? "\(week.label): Gesendet ✓ – ändern" : "Rückmeldung zu \(week.label) geben"
        let link = NavigationLink {
            ShareFeedbackForm(incomingID: share.id, week: week)
        } label: {
            Label(title, systemImage: sent ? "checkmark.circle.fill" : "text.bubble")
                .frame(maxWidth: primary ? CGFloat.infinity : nil)
        }
        if primary {
            link.thaliaPrimaryAction()
        } else {
            link.thaliaSecondaryAction()
        }
    }

    private func loadingCard(_ name: String, status: ShareStatus) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                ProgressView()
                Text("Thalia holt die Woche von \(name) …")
                    .font(.rowTitle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Das braucht iCloud. Ist gerade keine Verbindung da, versucht Thalia es beim nächsten Öffnen wieder.")
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private func endedCard(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Label(ShareTexts.ended, systemImage: "person.crop.circle.badge.xmark")
                .font(.cardTitle)
                .foregroundStyle(Color.textSecondary)
            Text("\(name) teilt nichts mehr mit dir. Du kannst den Eintrag entfernen.")
                .font(.rowDetail)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                confirmsRemove = true
            } label: {
                Label("Entfernen", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .thaliaPrimaryAction()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }

    private func removeCard(_ name: String) -> some View {
        Button(role: .destructive) {
            confirmsRemove = true
        } label: {
            Label("\(name) nicht mehr folgen", systemImage: "person.crop.circle.badge.minus")
                .font(.rowDetail)
        }
        .buttonStyle(.borderless)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, Space.s)
    }

    // MARK: Actions

    private func retry() {
        let sharing: ShareService = app.sharing
        let shown: IncomingShare = share
        Task { @MainActor in await sharing.refresh(shown, force: true) }
    }

    private func remove() {
        let sharing: ShareService = app.sharing
        let shown: IncomingShare = share
        let name: String = sharing.ownerName(of: share)
        Task { @MainActor in
            await sharing.removeIncoming(shown)
            app.toasts.show("\(name) entfernt", symbol: "person.crop.circle.badge.minus")
        }
        dismiss()
    }
}

// MARK: - Header

/// Name, week, state and the score ring – as the app's week page. The update line says when the owner's Thalia last
/// uploaded the week (`generatedAt`), not when this device fetched it.
struct PartnerWeekHeader: View {
    let snapshot: SharedWeekSnapshot
    /// The fetch on this device (its spinner); nil: the owner's own preview („So sieht es Sam“).
    let status: ShareStatus?

    /// Closed or excused; nil while the week runs (then `runningState`).
    private var finishedText: String? {
        if snapshot.isExcused { return "Woche entschuldigt" }
        if snapshot.isClosed { return "Woche abgeschlossen" }
        return nil
    }

    /// „Woche läuft · eingetragen bis Donnerstag“ on one line where it fits (Mac), else two lines – never a „·“ left
    /// hanging at a line end next to the ring. „Stand“ stays the update line's word only.
    private var runningState: some View {
        let day: String = snapshot.asOf.weekday.name
        return ViewThatFits(in: .horizontal) {
            Text("Woche läuft · eingetragen bis \(day)")
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Woche läuft")
                Text("Eingetragen bis \(day)")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(ShareTexts.displayName(snapshot.ownerName))
                    .font(.displayTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(snapshot.title)
                    .font(.rowTitle)
                    .fixedSize(horizontal: false, vertical: true)
                Group {
                    if let finishedText {
                        Text(finishedText)
                    } else {
                        runningState
                    }
                }
                .font(.rowDetail)
                .foregroundStyle(Color.textSecondary)
                if !snapshot.allGoals {
                    Text("Wertung der geteilten Ziele")
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                }
                if let status {
                    PartnerUpdateLine(snapshot: snapshot, status: status)
                        .padding(.top, Space.xxs)
                }
            }
            Spacer(minLength: Space.s)
            ScoreRing(score: snapshot.score, size: 84, lineWidth: 9, caption: snapshot.isClosed ? "Woche" : "bisher")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }
}

/// „Stand von Kim: vor 2 Std.“ – when the owner uploaded the week; a spinner while this device fetches.
struct PartnerUpdateLine: View {
    let snapshot: SharedWeekSnapshot
    let status: ShareStatus

    var body: some View {
        HStack(spacing: Space.xs) {
            if status.isWorking {
                ProgressView()
                    .controlSize(.small)
            }
            Text(status.isWorking ? "Wird aktualisiert …" : PartnerUpdateLine.text(snapshot))
                .font(.rowMeta)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// „Stand von Kim: gestern, 21:14“
    static func text(_ snapshot: SharedWeekSnapshot, now: Date = Date()) -> String {
        "Stand von \(ShareTexts.displayName(snapshot.ownerName)): \(SyncDevice.seenText(snapshot.generatedAt, now: now))"
    }
}

// MARK: - Body

/// Per goal its categories, then the week's measures, notes, the PH total.
struct PartnerWeekBody: View {
    let snapshot: SharedWeekSnapshot

    /// The goals in the snapshot's order, then categories that belong to none.
    private var groups: [(goal: SharedGoal?, categories: [SharedCategory])] {
        var result: [(goal: SharedGoal?, categories: [SharedCategory])] = []
        var seen = Set<String>()
        for goal in snapshot.goals {
            let categories: [SharedCategory] = snapshot.categories(ofGoal: goal.key)
            seen.formUnion(categories.map(\.key))
            if !categories.isEmpty { result.append((goal: goal, categories: categories)) }
        }
        let rest: [SharedCategory] = snapshot.categories.filter { !seen.contains($0.key) }
        if !rest.isEmpty { result.append((goal: nil, categories: rest)) }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if snapshot.categories.isEmpty {
                SharingEmptyCard(symbol: "tray", title: "Noch nichts in dieser Woche",
                                 text: "Für die geteilten Ziele gibt es diese Woche keine Punkte.")
            }
            ForEach(groups.indices, id: \.self) { (index: Int) in
                goalGroup(groups[index].goal, categories: groups[index].categories)
            }
            if !snapshot.measures.isEmpty {
                PartnerMeasuresCard(title: "Messwerte der Woche", measures: snapshot.measures)
            }
            notesCard
            if let total = snapshot.workTotal {
                HStack {
                    Label("Power-Hours der Woche", systemImage: "bolt.fill")
                        .font(.rowTitle)
                    Spacer()
                    Text(Format.powerHours(total))
                        .font(.metricInline)
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .thaliaCard()
                .accessibilityElement(children: .combine)
            }
            if snapshot.truncated {
                InfoNote("Nicht alles passt in die geteilte Woche.",
                         detail: "Nicht alles passt in die geteilte Woche. Ein paar Notizen oder Punkte fehlen hier.",
                         symbol: "scissors")
            }
            legend
        }
    }

    @ViewBuilder
    private func goalGroup(_ goal: SharedGoal?, categories: [SharedCategory]) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let goal {
                HStack(spacing: Space.s) {
                    Circle()
                        .fill(SharingColor.color(name: goal.colorName, goalKey: goal.key))
                        .frame(width: 10, height: 10)
                        .accessibilityHidden(true)
                    Text("\(goal.key) \(goal.name)")
                        .font(.sectionTitle)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Space.s)
                    if let score = goal.score {
                        Text(Format.score(score, outOf: true))
                            .font(.metricInline)
                            .monospacedDigit()
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                .padding(.horizontal, Space.xs)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            ForEach(categories, id: \.key) { (category: SharedCategory) in
                PartnerCategoryCard(category: category, snapshot: snapshot)
            }
        }
    }

    @ViewBuilder
    private var notesCard: some View {
        let dayNotes: [SharedDayNote] = snapshot.dayNotes ?? []
        if snapshot.weekNote != nil || !dayNotes.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                SharingCardHead("Notizen")
                if let note = snapshot.weekNote {
                    Text("Motto: \(note)")
                        .font(.rowDetail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(dayNotes, id: \.day) { (note: SharedDayNote) in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(note.day.weekday.name)
                            .font(.rowMeta.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                        Text(note.text)
                            .font(.rowDetail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .thaliaCard()
        }
    }

    private var legend: some View {
        Text(ShareReportText.legend)
            .font(.rowMeta)
            .foregroundStyle(Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.xs)
    }
}

/// One category: its head (colour, name, score), each item's week and count, its measures and note. On the iPhone and
/// at large text sizes each item takes two lines (its title, then the seven days and the count) – side by side the
/// title would be squeezed to a few letters.
private struct PartnerCategoryCard: View {
    let category: SharedCategory
    let snapshot: SharedWeekSnapshot

    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    /// A day's cell, growing with the text size.
    @ScaledMetric(relativeTo: .body) private var cell: CGFloat = 24

    private var twoLines: Bool {
        if typeSize >= .xLarge { return true }
        #if os(iOS)
        return sizeClass != .regular
        #else
        return false
        #endif
    }

    var body: some View {
        let tint: Color = SharingColor.color(name: category.colorName, goalKey: category.goalKey)
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(tint)
                    .frame(width: 4, height: 18)
                    .accessibilityHidden(true)
                Text(category.label)
                    .font(.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.s)
                if let score = category.score {
                    Text(Format.score(score, outOf: true))
                        .font(.metricInline)
                        .monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
            if !category.items.isEmpty {
                if !twoLines {
                    PartnerDayLetters(days: snapshot.week.days, cell: cell, leading: false)
                }
                ForEach(category.items.indices, id: \.self) { (index: Int) in
                    PartnerItemRow(item: category.items[index], days: snapshot.week.days, asOf: snapshot.asOf, isClosed: snapshot.isClosed,
                                   cell: cell, twoLines: twoLines)
                }
            }
            if !category.measures.isEmpty {
                Divider()
                PartnerMeasureLines(measures: category.measures)
            }
            if let note = category.note {
                Text(note)
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }
}

/// "M D M D F S S" above the day symbols – trailing over the side-by-side rows, leading (under each title) in the
/// two-line layout.
private struct PartnerDayLetters: View {
    let days: [DayKey]
    let cell: CGFloat
    let leading: Bool

    var body: some View {
        HStack(spacing: Space.xxs) {
            if !leading {
                Spacer(minLength: 0)
            }
            ForEach(days, id: \.self) { (day: DayKey) in
                Text(day.weekday.letter)
                    .font(.rowMeta.weight(.semibold))
                    .foregroundStyle(Color.textTertiary)
                    .frame(width: cell)
            }
            if leading {
                Spacer(minLength: 0)
            } else {
                Color.clear.frame(width: PartnerItemRow.countWidth)
            }
        }
        .accessibilityHidden(true)
    }
}

/// An item: its title, a symbol for each day ("Montag erledigt" for VoiceOver), "4 von 5".
private struct PartnerItemRow: View {
    static let countWidth: CGFloat = 64

    let item: SharedItem
    let days: [DayKey]
    let asOf: DayKey
    let isClosed: Bool
    let cell: CGFloat
    /// The title on its own line, the days and the count under it (with the day letters above them).
    let twoLines: Bool

    var body: some View {
        let states: [SharedMarkState] = item.states
        Group {
            if twoLines {
                VStack(alignment: .leading, spacing: Space.xs) {
                    title
                    PartnerDayLetters(days: days, cell: cell, leading: true)
                    HStack(spacing: Space.xxs) {
                        cells(states)
                        Spacer(minLength: Space.s)
                        count
                    }
                }
                .padding(.vertical, Space.xxs)
            } else {
                HStack(spacing: Space.xxs) {
                    title
                    Spacer(minLength: Space.s)
                    cells(states)
                    count
                        .frame(width: PartnerItemRow.countWidth, alignment: .trailing)
                }
            }
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(states))
    }

    private var title: some View {
        HStack(spacing: Space.xxs) {
            Text(item.title)
                .font(.rowTitle)
                .foregroundStyle(item.isSecondary ? Color.textSecondary : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
            if let progress = item.progress {
                Text(verbatim: "\(Int((progress * 100).rounded())) %")
                    .font(.rowMeta)
                    .foregroundStyle(Color.textSecondary)
                    .monospacedDigit()
            }
        }
    }

    private var count: some View {
        Text(item.countText)
            .font(.rowMeta)
            .foregroundStyle(Color.textSecondary)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    private func cells(_ states: [SharedMarkState]) -> some View {
        ForEach(0..<7, id: \.self) { (index: Int) in
            PartnerDayCell(state: index < states.count ? states[index] : SharedMarkState.notPlanned,
                           isFuture: !isClosed && index < days.count && days[index] > asOf, size: cell)
        }
    }

    /// "Lesen, 4 von 5: Montag erledigt, Dienstag teilweise, …" – days not planned are left out.
    private func spoken(_ states: [SharedMarkState]) -> String {
        var parts: [String] = []
        for (index, day) in days.enumerated() where index < states.count {
            let state: SharedMarkState = states[index]
            if state == .notPlanned { continue }
            parts.append("\(day.weekday.name) \(state.label.lowercased())")
        }
        let head: String = "\(item.title), \(item.countText)"
        return parts.isEmpty ? head : head + ": " + parts.joined(separator: ", ")
    }
}

/// One day's symbol in the mark's colour; an open day still to come is faint, a day not planned empty.
private struct PartnerDayCell: View {
    let state: SharedMarkState
    let isFuture: Bool
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(state.mark == nil ? Color.clear : state.mark.textColor.opacity(0.12))
            Text(state.symbol)
                .font(.rowTitle.weight(.semibold))
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
    }

    private var color: Color {
        if let mark = state.mark { return Optional(mark).textColor }
        if isFuture { return Color.textTertiary.opacity(0.6) }
        return Color.textTertiary
    }
}

/// The week's measures as a card.
private struct PartnerMeasuresCard: View {
    let title: String
    let measures: [SharedMeasure]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SharingCardHead(title)
            PartnerMeasureLines(measures: measures)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }
}

/// Measures as lines: "Schritte: 52.000 von 70.000" – Apple Health values: "nicht geteilt".
private struct PartnerMeasureLines: View {
    let measures: [SharedMeasure]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(measures.indices, id: \.self) { (index: Int) in
                line(measures[index])
            }
        }
    }

    private func line(_ measure: SharedMeasure) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: symbol(measure))
                .foregroundStyle(tint(measure))
                .accessibilityHidden(true)
            Text("\(measure.name): \(measure.line)")
                .font(.rowDetail)
                .foregroundStyle(measure.notShared ? Color.textSecondary : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func symbol(_ measure: SharedMeasure) -> String {
        if measure.notShared { return "heart.slash" }
        switch measure.met {
        case true?: return "checkmark.circle.fill"
        case false?: return "circle.dashed"
        case nil: return "ruler"
        }
    }

    private func tint(_ measure: SharedMeasure) -> Color {
        if measure.notShared { return Color.textSecondary }
        switch measure.met {
        case true?: return Color.statusGreen
        case false?: return Color.statusOrange
        case nil: return Color.textSecondary
        }
    }
}

// MARK: - The owner's preview

/// „So sieht es Sam“: one of this person's shares as the other person sees it – built here from this or last week with
/// the share's scope (`ShareService.snapshot(for:week:)`, the same path the upload takes), read only, without the
/// feedback card. Works with one Apple ID too.
struct SharePreviewView: View {
    let shareID: String
    @Environment(AppModel.self) private var app
    @State private var week: WeekKey?
    /// The week as built for the share (built again when the week or the share changes).
    @State private var built: SharedWeekSnapshot?

    var body: some View {
        let share: OutgoingShare? = app.sharing.outgoingShare(id: shareID)
        SharingScroll {
            if let share {
                content(share)
            } else {
                SharingEmptyCard(symbol: "questionmark.circle", title: "Nicht mehr da", text: "Diese Freigabe gibt es nicht mehr.")
            }
        }
        .navigationTitle(share.map { (shown: OutgoingShare) -> String in "So sieht es \(ShareTexts.displayName(shown.partnerLabel))" } ?? "Vorschau")
        .inlineNavigationTitle()
        .task(id: buildKey(share)) {
            guard let share else { return }
            built = app.sharing.snapshot(for: share, week: shownWeek)
        }
    }

    private var shownWeek: WeekKey { week ?? app.today.week }

    private func buildKey(_ share: OutgoingShare?) -> String {
        "\(shareID)|\(shownWeek.string)|\(share?.modifiedAt.timeIntervalSince1970 ?? 0)"
    }

    private func content(_ share: OutgoingShare) -> some View {
        let thisWeek: WeekKey = app.today.week
        let lastWeek: WeekKey = thisWeek.adding(weeks: -1)
        let selection = Binding<WeekKey>(get: { shownWeek }, set: { (value: WeekKey) in week = value })
        return VStack(alignment: .leading, spacing: Space.l) {
            InfoNote("Eine Vorschau – so sieht \(ShareTexts.displayName(share.partnerLabel)) die Woche in Thalia.", symbol: "eye")
            Picker("Woche", selection: selection) {
                Text("Diese Woche (\(thisWeek.label))").tag(thisWeek)
                Text("Letzte Woche (\(lastWeek.label))").tag(lastWeek)
            }
            .pickerStyle(.segmented)
            if let built, built.week == shownWeek {
                PartnerWeekHeader(snapshot: built, status: nil)
                PartnerWeekBody(snapshot: built)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
    }
}
