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
                feedbackCard(snapshot: snapshot, name: name)
                PartnerWeekBody(snapshot: snapshot)
                removeCard(name)
            } else if let problem = status.problem {
                SharingProblemCard(problem) { retry() }
                removeCard(name)
            } else {
                loadingCard(name, status: status)
            }
        }
        .confirmationDialog("\(name) nicht mehr folgen?", isPresented: $confirmsRemove, titleVisibility: .visible) {
            Button("Nicht mehr folgen", role: .destructive, action: remove)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Thalia löscht, was auf diesem Gerät von \(name) gespeichert ist. Mit dem Link kannst du jederzeit wieder folgen.")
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
            .disabled(weeks.count < 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard(padding: Space.m)
    }

    /// „Rückmeldung geben“ (the screen's one primary action) for the owner's running and last week.
    @ViewBuilder
    private func feedbackCard(snapshot: SharedWeekSnapshot, name: String) -> some View {
        let sharing: ShareService = app.sharing
        let slots: [WeekKey] = PartnerFeedbackWeeks.weeks(snapshot: snapshot, followed: sharing.followedShare(share))
        if slots.contains(snapshot.week) {
            let sent: ShareFeedback? = sharing.sentFeedback(share, week: snapshot.week)
            let hasSurvey: Bool = sharing.survey(of: share) != nil
            VStack(alignment: .leading, spacing: Space.m) {
                SharingCardHead(sent == nil ? "Rückmeldung an \(name)" : "Rückmeldung gesendet",
                                detail: sent.map { (feedback: ShareFeedback) -> String in "Gesendet \(SyncDevice.seenText(feedback.sentAt)) – du kannst sie ändern, solange die Woche offen ist." }
                                    ?? "\(name) hat ein paar Fragen zu \(snapshot.week.label) vorbereitet. Deine Antworten sieht nur \(name).")
                if hasSurvey {
                    NavigationLink {
                        ShareFeedbackForm(incomingID: share.id, week: snapshot.week)
                    } label: {
                        Label(sent == nil ? "Rückmeldung geben" : "Gesendet ✓ – ändern",
                              systemImage: sent == nil ? "text.bubble" : "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .thaliaPrimaryAction()
                } else {
                    Text("\(name) hat noch keine Fragen für Rückmeldungen – sobald es welche gibt, kannst du hier antworten.")
                        .font(.rowDetail)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .thaliaCard(accent: sent == nil ? Brand.accent : nil)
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
            Button(action: remove) {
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

/// The weeks feedback can go to: the owner's running week and the one before (`SharePublishPlan.feedbackSlots`) – the
/// owner's running week is the newest shared one.
enum PartnerFeedbackWeeks {
    static func weeks(snapshot: SharedWeekSnapshot, followed: FollowedShare?) -> [WeekKey] {
        let newest: WeekKey = followed?.allWeeks.first?.week ?? snapshot.week
        return SharePublishPlan.feedbackSlots(currentWeek: newest).compactMap { (slot: ShareSlot) -> WeekKey? in slot.week }
    }
}

// MARK: - Header

/// Name, week, state and the score ring – as the app's week page.
private struct PartnerWeekHeader: View {
    let snapshot: SharedWeekSnapshot
    let status: ShareStatus

    private var stateText: String {
        if snapshot.isExcused { return "Woche entschuldigt" }
        if snapshot.isClosed { return "Woche abgeschlossen" }
        return "Woche läuft · Stand \(snapshot.asOf.weekday.name)"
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
                Text(stateText)
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
                if !snapshot.allGoals {
                    Text("Wertung der geteilten Ziele")
                        .font(.rowMeta)
                        .foregroundStyle(Color.textSecondary)
                }
                SharingStatusLine(status: status)
                    .padding(.top, Space.xxs)
            }
            Spacer(minLength: Space.s)
            ScoreRing(score: snapshot.score, size: 84, lineWidth: 9, caption: snapshot.isClosed ? "Woche" : "bisher")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
    }
}

// MARK: - Body

/// Per goal its categories, then the week's measures, notes, the PH total.
private struct PartnerWeekBody: View {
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
                         detail: "Nicht alles passt in die geteilte Woche – ein paar Notizen oder Punkte fehlen hier.",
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

/// One category: its head (colour, name, score), each item's week and count, its measures and note.
private struct PartnerCategoryCard: View {
    let category: SharedCategory
    let snapshot: SharedWeekSnapshot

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
                PartnerDayLetters(days: snapshot.week.days)
                ForEach(category.items.indices, id: \.self) { (index: Int) in
                    PartnerItemRow(item: category.items[index], days: snapshot.week.days, asOf: snapshot.asOf, isClosed: snapshot.isClosed)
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

/// "M D M D F S S" above the day symbols.
private struct PartnerDayLetters: View {
    let days: [DayKey]

    var body: some View {
        HStack(spacing: Space.xxs) {
            Spacer(minLength: 0)
            ForEach(days, id: \.self) { (day: DayKey) in
                Text(day.weekday.letter)
                    .font(.rowMeta.weight(.semibold))
                    .foregroundStyle(Color.textTertiary)
                    .frame(width: PartnerItemRow.cell)
            }
            Color.clear.frame(width: PartnerItemRow.countWidth)
        }
        .accessibilityHidden(true)
    }
}

/// An item: its title, a symbol for each day ("Montag erledigt" for VoiceOver), "4 von 5".
private struct PartnerItemRow: View {
    static let cell: CGFloat = 24
    static let countWidth: CGFloat = 64

    let item: SharedItem
    let days: [DayKey]
    let asOf: DayKey
    let isClosed: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let states: [SharedMarkState] = item.states
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Space.xs) {
                    title
                    HStack(spacing: Space.xxs) {
                        cells(states)
                        Spacer(minLength: Space.s)
                        count
                    }
                }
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
            PartnerDayCell(state: states[index], isFuture: !isClosed && index < days.count && days[index] > asOf)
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

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(state.mark == nil ? Color.clear : state.mark.textColor.opacity(0.12))
            Text(state.symbol)
                .font(.rowTitle.weight(.semibold))
                .foregroundStyle(color)
        }
        .frame(width: PartnerItemRow.cell, height: PartnerItemRow.cell)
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
