import SwiftUI
import BinisoftKit
import ThaliaCore

// Small building blocks shared by the screens. Content sits on plain cards; glass is left to
// floating controls (BinisoftKit theme rules).

extension Optional where Wrapped == Mark {
    var symbolName: String {
        switch self {
        case .done?: "checkmark.circle.fill"
        case .partial?: "circle.lefthalf.filled"
        case .missed?: "xmark.circle.fill"
        case .notApplicable?: "minus.circle"
        case nil: "circle.dashed"
        }
    }

    var color: Color {
        switch self {
        case .done?: .green
        case .partial?: .orange
        case .missed?: .red
        case .notApplicable?: .secondary
        case nil: Color.secondary.opacity(0.6)
        }
    }

    var accessibilityText: String {
        self?.label ?? "Nicht erfasst"
    }
}

/// All marks as menu entries (context menus, the item sheet).
struct MarkMenu: View {
    let current: Mark?
    var options: [Mark] = Mark.allCases
    let onSet: (Mark?) -> Void

    var body: some View {
        ForEach(options, id: \.self) { mark in
            Button {
                onSet(mark)
            } label: {
                Label("\(mark.symbol)  \(mark.label)", systemImage: Optional(mark).symbolName)
            }
            .disabled(current == mark)
        }
        // Clearing only where there is something to clear (R9).
        if current != nil {
            Divider()
            Button {
                onSet(nil)
            } label: {
                Label("Leeren (nicht erfasst)", systemImage: "circle.dashed")
            }
        }
    }
}

/// A compact cell for the weekly sheet.
struct MarkCell: View {
    let mark: Mark?
    let applies: Bool
    var isToday = false
    var suggestion: Mark?
    /// The marks this item allows that day (no "Entfällt" once a weekly quota needs the day; none on free
    /// days and for automatic items).
    var options: [Mark] = Mark.allCases
    /// R65: the mark has a note – a small dot in the corner.
    var hasNote = false
    /// R66: read before the mark ("Mittwoch, Fahrrad fahren").
    var accessibilityPrefix = ""
    /// R63: tooltip ("Mi, 18. Nov. · Erledigt").
    var help = ""
    /// R9: automatic items – a tap opens the value behind them instead of marking.
    var onOpenValue: (() -> Void)? = nil
    /// R65: "Notiz erfassen…" in the context menu.
    var onAddNote: (() -> Void)? = nil
    /// v8: a mark recorded on a sick or holiday day – kept but not counted, shown dimmed.
    var dimmedMark: Mark? = nil
    /// v8: "Krank" on a sick or holiday day (read out: "zählt nicht").
    var excusedName: String? = nil
    /// v18 (WP16): the keyboard cursor of the Mac and iPad week table stands on this cell – a ring in the accent.
    var isCursor = false
    let onSet: (Mark?) -> Void

    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Nothing to mark and nothing to open: dimmed, no tap, no menu (R9).
    private var isInert: Bool { options.isEmpty && onOpenValue == nil }

    /// Automatic item: the tap opens its value.
    private var opensValue: Bool { options.isEmpty && onOpenValue != nil }

    /// Click: the next allowed mark, after the last one empty again.
    private var next: Mark? {
        guard let mark, let index = options.firstIndex(of: mark) else { return mark == nil ? options.first : nil }
        return index + 1 < options.count ? options[index + 1] : nil
    }

    /// v12 (W4): hairlines instead of grey frames; today in the accent.
    private var borderColor: Color {
        if isToday { return Brand.accent }
        if hovering { return Brand.accent.opacity(0.6) }
        return Color.hairline
    }

    /// v12 (W4): today on the accent's soft surface, planned days on the card, unplanned ones clear.
    private var cellFill: Color {
        guard applies else { return Color.clear }
        return isToday ? Brand.accent.soft() : Color.cardBackground
    }

    /// Nothing planned and nothing recorded: one small dot instead of a dashed frame.
    private var showsUnplannedDot: Bool {
        !applies && mark == nil && dimmedMark == nil && suggestion == nil
    }

    private var borderWidth: CGFloat {
        isToday || hovering ? 1.5 : 1
    }

    private var dimming: Double {
        if isInert { return 0.35 }
        return opensValue ? 0.6 : 1
    }

    private var spokenText: String {
        var parts: [String] = []
        if accessibilityPrefix.isEmpty {
            parts.append(mark.accessibilityText)
        } else {
            // R66: "Mittwoch, Fahrrad fahren, nicht erfasst".
            parts.append(accessibilityPrefix)
            parts.append(mark.accessibilityText.lowercased())
        }
        if let excusedName { parts.append("\(excusedName), zählt nicht") }
        if let dimmedMark { parts.append("eingetragen war \(dimmedMark.label)") }
        if !applies { parts.append("nicht geplant") }
        if opensValue { parts.append("automatisch") }
        if hasNote { parts.append("mit Notiz") }
        return parts.joined(separator: ", ")
    }

    private var hintText: String {
        opensValue ? "Öffnet den Wert" : ""
    }

    /// v13 (W4): the mark the cell shows – one recorded before the day became sick (dimmed), the recorded one, else
    /// the suggestion.
    private var shownMark: Mark? {
        if let dimmedMark { return dimmedMark }
        if let mark { return mark }
        return suggestion
    }

    /// v13 (W4): the same symbols as Today's mark buttons, in one image – a new mark replaces the old symbol.
    private var glyphName: String? {
        guard let shown = shownMark else { return nil }
        return MarkCell.glyph(for: shown)
    }

    private var glyphColor: Color {
        if dimmedMark != nil { return Color.secondary.opacity(0.5) }
        if mark != nil { return mark.textColor }
        return suggestion.color.opacity(0.45)
    }

    /// A recorded mark bold, a suggestion smaller.
    private var glyphFont: Font {
        let recorded: Bool = dimmedMark != nil || mark != nil
        return recorded ? Font.callout.weight(.bold) : Font.thaliaCaption.weight(.semibold)
    }

    private var glyphAnimation: Animation? {
        reduceMotion ? nil : Motion.tap
    }

    /// v13 (W4): ✓ ½ ✗ – as SF Symbols, like the mark buttons in Today ("½" is the half-filled circle there too).
    static func glyph(for mark: Mark) -> String {
        switch mark {
        case .done: "checkmark"
        case .partial: "circle.lefthalf.filled"
        case .missed: "xmark"
        case .notApplicable: "minus"
        }
    }

    var body: some View {
        if isInert {
            face
                .opacity(dimming)
                .overlay { cursorRing }
                .help(help)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenText)
        } else {
            Button(action: tap) {
                face
            }
            // v17: a cell gives a little under the finger before its mark changes.
            .buttonStyle(.thaliaPress(scale: 0.88))
            .opacity(dimming)
            // v18 (WP16): the cursor at full strength, also on a dimmed cell.
            .overlay { cursorRing }
            .onHover { hovering = $0 }
            .help(help)
            .contextMenu { menu }
            // v13 (W4): setting a mark answers with a light tap (DESIGN-v13 §2 "Bewegung").
            .sensoryFeedback(.impact(weight: .light), trigger: mark)
            .accessibilityLabel(spokenText)
            .accessibilityHint(hintText)
        }
    }

    private func tap() {
        if opensValue, let onOpenValue {
            onOpenValue()
        } else {
            onSet(next)
        }
    }

    private var face: some View {
        ZStack(alignment: .topTrailing) {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.cell, style: .continuous)
                    .fill(cellFill)
                if applies || hovering || isToday {
                    RoundedRectangle(cornerRadius: Radius.cell, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: borderWidth)
                }
                if showsUnplannedDot {
                    Circle()
                        .fill(Color.secondary.opacity(0.4))
                        .frame(width: 3, height: 3)
                        .accessibilityHidden(true)
                }
                // v8: a mark recorded before the day became sick / holiday doesn't count – dimmed.
                if let glyphName {
                    Image(systemName: glyphName)
                        .font(glyphFont)
                        .foregroundStyle(glyphColor)
                        .contentTransition(.symbolEffect(.replace))
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .animation(glyphAnimation, value: shownMark)
            if hasNote {
                Circle()
                    .fill(Brand.accent)
                    .frame(width: 4, height: 4)
                    .padding(3)
                    .accessibilityHidden(true)
            }
        }
        .frame(minWidth: 30, minHeight: 30)
        .contentShape(.rect)
    }

    /// v18 (WP16): the keyboard cursor – a 2-pt ring in the accent just outside the cell, so it reads apart from
    /// today's frame. VoiceOver reads the cell as before.
    @ViewBuilder
    private var cursorRing: some View {
        if isCursor {
            RoundedRectangle(cornerRadius: Radius.cell + 1.5, style: .continuous)
                .stroke(Brand.accent, lineWidth: 2)
                .padding(-1.5)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var menu: some View {
        if !options.isEmpty {
            MarkMenu(current: mark, options: options, onSet: onSet)
        }
        if let onOpenValue {
            Button("Wert eintragen…", systemImage: "square.and.pencil", action: onOpenValue)
        }
        if let onAddNote {
            Divider()
            Button(noteTitle, systemImage: "note.text", action: onAddNote)
        }
    }

    private var noteTitle: String {
        hasNote ? "Notiz bearbeiten…" : "Notiz erfassen…"
    }
}

extension MarkCell {
    /// R9: where a tap on an automatic item leads – the value behind it (work → power-hours with the
    /// area, spending → the spending sheet, else the measurement). nil for items you mark yourself.
    static func valueSheet(for item: PlanItem, context: WeekContext, day: DayKey) -> AppSheet? {
        guard context.isDerived(item) else { return nil }
        guard let measure = context.measure(code: item.measureCode) else {
            return .measure(code: item.measureCode, day: day)
        }
        return valueSheet(for: measure, context: context, day: day)
    }

    /// The sheet that records a measurement's value on a day (R9, R85).
    static func valueSheet(for measure: MeasureDefinition, context: WeekContext, day: DayKey) -> AppSheet {
        if let record = measure.record, case .work(let category) = record.source {
            // v13 (TASKS-v13 §1.3.1): power-hours from Theo aren't captured here – Fokus shows them.
            if context.workFromApps { return .focus(day) }
            let area: String = category.isEmpty ? measure.categoryKey : category
            return .work(WorkDraft(day: day, categoryKey: area))
        }
        if context.isExpense(measure) { return .expenses(day) }
        return .measure(code: measure.code, day: day)
    }
}

/// Score 0–10 as a ring; the inner thin ring shows how much of the day is recorded.
struct ScoreRing: View {
    let score: Double?
    var coverage: Double?
    var size: CGFloat = 84
    var lineWidth: CGFloat = 9
    var caption: String?
    /// R68: the goal's colour where the ring belongs to a goal.
    var tint: Color = Brand.accent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// v18: a new score moves the number only without "Bewegung reduzieren".
    private var scoreAnimation: Animation? { reduceMotion ? nil : Animation.snappy }

    var body: some View {
        ZStack {
            // v13: the signature ring (gradient arc, fills on appear).
            ProgressRing(progress: (score ?? 0) / 10, tint: tint, lineWidth: lineWidth)
            if let coverage {
                Circle()
                    .trim(from: 0, to: CGFloat(coverage))
                    .stroke(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(lineWidth + 3)
            }
            VStack(spacing: 0) {
                Text(Format.score(score, outOf: false))
                    .font(.system(size: size * 0.27, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, lineWidth)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if let caption {
                    // v18: never below 11 pt – "Ø" in the small rings was hard to read.
                    Text(caption)
                        .font(.system(size: max(11, size * 0.11)))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .animation(scoreAnimation, value: score)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.map { "Wertung \(Format.score($0)) von 10" } ?? "Noch keine Wertung")
    }
}

/// The annual goals as equal-width bars: they count equally in the week. v13 (W2): slim capsules in the goal colour
/// with a one-colour gradient (lighter top → full), growing from zero on appear; a goal without a score is a dotted
/// track.
struct GoalBars: View {
    let scores: [Double?]
    var height: CGFloat = 38
    /// R68: the goals' keys, parallel to `scores` – bars in the goal colours. Empty: accent colour.
    var keys: [String] = []
    /// v13: grow from zero on appear (off for images rendered off screen).
    var animatesIn = true
    /// v18: a tap on a goal's bar (its key) – the iPhone week jumps to the goal's categories. nil: the bars are a
    /// picture only, read by VoiceOver as one element.
    var onSelect: ((String) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    /// v13: a bar's one-colour gradient – lighter at the start, the full colour at the end (DESIGN-v13 §2). Also the
    /// fill of `WeekCapsuleBar`.
    static func ramp(_ color: Color, from start: UnitPoint, to end: UnitPoint) -> LinearGradient {
        let light: Color = color.mix(with: .white, by: 0.28)
        return LinearGradient(colors: [light, color], startPoint: start, endPoint: end)
    }

    private func color(at index: Int) -> Color {
        keys.indices.contains(index) ? GoalPalette.color(goal: keys[index]) : Brand.accent
    }

    private func label(at index: Int) -> String {
        keys.indices.contains(index) ? keys[index] : "\(index + 1)"
    }

    /// v13: a slim capsule – 10 pt at the week's 28 pt, 14 pt at 48 pt.
    private var barWidth: CGFloat { min(14, max(8, height * 0.36)) }

    private var isRevealed: Bool { appeared || !animatesIn || reduceMotion }

    /// The filled height: at least a round dot for any score above zero; zero before the bars grow in.
    private func fillHeight(_ score: Double?) -> CGFloat {
        guard let score, isRevealed else { return 0 }
        let fraction: CGFloat = CGFloat(min(1, max(0, score / 10)))
        guard fraction > 0 else { return 0 }
        return max(barWidth, height * fraction)
    }

    /// v13: the bars grow one after the other, a few hundredths apart.
    private func reveal(at index: Int) -> Animation? {
        guard !reduceMotion else { return nil }
        return Motion.reveal.delay(Double(index) * 0.03)
    }

    /// v13: VoiceOver reads every goal's score ("1: 8,5, 2: keine Wertung, …").
    private var spokenScores: String {
        var parts: [String] = []
        for (index, score) in scores.enumerated() {
            let value: String = score.map { Format.score($0) } ?? "keine Wertung"
            parts.append("\(label(at: index)): \(value)")
        }
        return parts.joined(separator: ", ")
    }

    /// v18: one goal's score as VoiceOver reads it on its own button.
    private func spokenScore(_ score: Double?) -> String {
        guard let score else { return "keine Wertung" }
        return Format.score(score)
    }

    var body: some View {
        if onSelect == nil {
            columns
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Jahresziele, gleich gewichtet")
                .accessibilityValue(spokenScores)
        } else {
            // v18: every bar is a button of its own.
            columns
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Jahresziele, gleich gewichtet")
        }
    }

    private var columns: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(scores.enumerated()), id: \.offset) { index, score in
                column(score, at: index)
            }
        }
        .onAppear { appeared = true }
    }

    /// One goal's column; a button when the bars lead somewhere (`onSelect`).
    @ViewBuilder
    private func column(_ score: Double?, at index: Int) -> some View {
        if let onSelect, keys.indices.contains(index) {
            let key: String = keys[index]
            Button {
                onSelect(key)
            } label: {
                columnFace(score, at: index)
            }
            .buttonStyle(.thaliaPress(scale: 0.9))
            .accessibilityLabel("Ziel \(key): \(spokenScore(score))")
            .accessibilityHint("Zu den Kategorien springen")
        } else {
            columnFace(score, at: index)
        }
    }

    private func columnFace(_ score: Double?, at index: Int) -> some View {
        VStack(spacing: 2) {
            bar(score, at: index)
                .animation(reveal(at: index), value: fillHeight(score))
            Text(label(at: index))
                .font(.system(.caption2, design: .rounded).weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(.secondary)
        }
        .contentShape(.rect)
    }

    /// One goal: its track in the goal colour at 16 % (like the ring's), the score as the gradient capsule; without a
    /// score only a dotted outline.
    @ViewBuilder
    private func bar(_ score: Double?, at index: Int) -> some View {
        let tint: Color = color(at: index)
        ZStack(alignment: .bottom) {
            if score == nil {
                Capsule()
                    .strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            } else {
                Capsule()
                    .fill(tint.opacity(0.16))
                Capsule()
                    .fill(GoalBars.ramp(tint, from: .top, to: .bottom))
                    .frame(height: fillHeight(score))
            }
        }
        .frame(width: barWidth, height: height)
        .frame(maxWidth: .infinity)
    }
}

/// v18: a status symbol where colour alone would say it ("Ohne Farbe unterscheiden") – above a chart's bar, in the
/// corner of a week cell; nothing when `isShown` is false. Hidden from VoiceOver: the value says the same in words.
struct StatusSymbolMark: View {
    let symbol: String
    let color: Color
    let isShown: Bool

    var body: some View {
        if isShown {
            Image(systemName: symbol)
                .font(.badgeLabel)
                .imageScale(.small)
                .foregroundStyle(color)
                .accessibilityHidden(true)
        }
    }
}

/// "1.1" in a small capsule. v12 (A3): the goal's ink on its soft surface; `filled` white on the goal's fill – both
/// ≥ 4.5:1 in light and dark mode.
struct KeyBadge: View {
    let key: String
    var filled = false
    /// v18: one width for the keys of a column ("1.1" … "9.9"), so the titles after them line up (the iPhone week's
    /// category heads). A longer key ("10.1") still gets the room it needs.
    var aligned = false
    /// R67: the capsule grows with the text; identical at the standard size.
    @ScaledMetric(relativeTo: .caption2) private var horizontalPadding: CGFloat = 6
    @ScaledMetric(relativeTo: .caption2) private var verticalPadding: CGFloat = 2
    @ScaledMetric(relativeTo: .caption) private var alignedWidth: CGFloat = 30

    init(key: String, filled: Bool = false, aligned: Bool = false) {
        self.key = key
        self.filled = filled
        self.aligned = aligned
    }

    private var textColor: Color { filled ? Color.white : GoalPalette.ink(goal: key) }
    private var surface: Color { filled ? GoalPalette.fill(goal: key) : GoalPalette.soft(goal: key) }

    var body: some View {
        if aligned {
            padded
                .frame(minWidth: alignedWidth)
                .background(surface, in: .capsule)
                .foregroundStyle(textColor)
        } else {
            padded
                .background(surface, in: .capsule)
                .foregroundStyle(textColor)
        }
    }

    private var padded: some View {
        Text(key)
            .font(.system(.caption2, design: .rounded).weight(.bold))
            .monospacedDigit()
            .lineLimit(1)
            // v13: a key never breaks ("1.⏎1" in the week's category heads, CI run 57).
            .fixedSize()
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
    }
}

/// "Arbeitstag" chip with its symbol.
struct DayTypeChip: View {
    let type: String
    /// Only the symbol (narrow columns).
    var compact = false

    var body: some View {
        Label(type.isEmpty ? "Tagestyp" : type, systemImage: DayTypes.symbol(for: type))
            .labelStyle(DayTypeLabelStyle(compact: compact))
            .font(.thaliaCaption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.secondary.opacity(0.12), in: .capsule)
    }
}

/// v8: the day type as a quick choice – Krank and Urlaub on top (they don't count in the week's
/// score), then the other presets and "Eigener Typ…" (the day editor). Used in Today's title
/// menu, the week's day heads and closing the day. `app` is passed in so the menu works in
/// context menus, too.
struct DayTypeMenu: View {
    let app: AppModel
    let day: DayKey
    let current: String
    var title: String = "Tagestyp"
    /// "Tagestyp: Krank" in the label; off for "Typ ändern".
    var showsCurrent = true

    private var labelText: String {
        showsCurrent && !current.isEmpty ? "\(title): \(current)" : title
    }

    private var otherPresets: [String] {
        DayTypes.presets.filter { !DayTypes.excusedPresets.contains($0) }
    }

    var body: some View {
        Menu {
            Section {
                ForEach(DayTypes.excusedPresets, id: \.self) { type in
                    choice(type)
                }
            } header: {
                Text("Zählt nicht in die Wochenwertung")
            }
            Section {
                ForEach(otherPresets, id: \.self) { type in
                    choice(type)
                }
            }
            // No "clear" entry on purpose: an empty type can come back from an offline copy (the
            // newest non-empty type wins when duplicates merge) – "Arbeitstag" undoes "Krank".
            Section {
                Button("Eigener Typ…", systemImage: "pencil") { app.sheet = .dayInfo(day) }
            }
        } label: {
            Label(labelText, systemImage: DayTypes.symbol(for: current))
        }
    }

    @ViewBuilder
    private func choice(_ type: String) -> some View {
        if type == current {
            Button(type, systemImage: "checkmark") { }
                .disabled(true)
        } else {
            Button(type, systemImage: DayTypes.symbol(for: type)) { app.setDayType(type, day: day) }
        }
    }
}

/// v8: on a sick or holiday day – "Krank – dieser Tag zählt nicht in die Wochenwertung" with
/// "Typ ändern" (Today, closing the day).
struct ExcusedDayCard: View {
    let app: AppModel
    let day: DayKey
    let type: String

    private var name: String { WeekContext.excusedName(for: type) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: DayTypes.symbol(for: type))
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(name) – dieser Tag zählt nicht in die Wochenwertung")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text("Nichts ist fällig. Werte lassen sich trotzdem eintragen. Bei „n× pro Woche“ zählt, was deshalb fehlt, halb.")
                    .font(.thaliaCaption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                DayTypeMenu(app: app, day: day, current: type, title: "Typ ändern", showsCurrent: false)
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .thaliaCard(padding: Space.m)
    }
}

private struct DayTypeLabelStyle: LabelStyle {
    let compact: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            if !compact { configuration.title }
        }
    }
}

// MARK: v7 building blocks

/// R64: how an item counts ("Nebensache", "automatisch", "3× pro Woche") – takes
/// `context.kindLabel(item)` directly; nil or empty shows nothing.
struct KindBadge: View {
    let text: String?

    init(text: String?) {
        self.text = text
    }

    var body: some View {
        if let text, !text.isEmpty {
            // v12 (A7): a neutral pill of the same form as `StatusPill`.
            Text(text)
                .font(.badgeLabel)
                .lineLimit(1)
                .padding(.horizontal, Space.s)
                .padding(.vertical, Space.xxs)
                .foregroundStyle(.secondary)
                .background(.surfaceInset, in: .capsule)
        }
    }
}

/// R90: the plan's note for the day ("Besonderheit: …"); nothing for an empty note.
struct DayNoteLabel: View {
    let note: String

    init(note: String) {
        self.note = note
    }

    private var trimmed: String {
        note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        if !trimmed.isEmpty {
            Label {
                Text("Besonderheit: \(trimmed)")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "pin.fill")
            }
            .font(.thaliaCaption)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }
}

/// R32: earlier answers as one-tap chips – those containing what was typed (any case), without the
/// one already chosen, at most `limit`.
struct SuggestionChips: View {
    let suggestions: [String]
    let typed: String
    let selected: String
    var limit: Int = 6
    let onPick: (String) -> Void

    init(suggestions: [String], typed: String, selected: String, limit: Int = 6, onPick: @escaping (String) -> Void) {
        self.suggestions = suggestions
        self.typed = typed
        self.selected = selected
        self.limit = limit
        self.onPick = onPick
    }

    /// The chips shown, in the order given (most used first).
    static func filtered(_ suggestions: [String], typed: String, selected: String, limit: Int) -> [String] {
        let query: String = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen: String = selected.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen: Set<String> = []
        var result: [String] = []
        for suggestion in suggestions {
            guard result.count < limit else { break }
            let text: String = suggestion.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if !query.isEmpty && !text.localizedCaseInsensitiveContains(query) { continue }
            if !chosen.isEmpty && text.localizedCaseInsensitiveCompare(chosen) == .orderedSame { continue }
            guard seen.insert(text.lowercased()).inserted else { continue }
            result.append(text)
        }
        return result
    }

    var body: some View {
        let shown: [String] = Self.filtered(suggestions, typed: typed, selected: selected, limit: limit)
        if !shown.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(shown, id: \.self) { suggestion in
                        ChipButton(title: suggestion, isSelected: false) { onPick(suggestion) }
                    }
                }
                .padding(.vertical, 2)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Vorschläge")
        }
    }
}

/// R41: "Tag: Heute · Gestern · Datum" at the top of every capture sheet, with an orange hint as
/// soon as the entry counts for another day.
struct CaptureDayRow: View {
    @Binding var day: DayKey
    let today: DayKey
    /// v18: "Anderer Tag…" shows the calendar in a popover.
    @State private var picksDay = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(day: Binding<DayKey>, today: DayKey) {
        self._day = day
        self.today = today
    }

    private var yesterday: DayKey { today.adding(days: -1) }

    /// v18: a day the chips don't name – shown as a chip of its own ("Mo, 14. Dez.").
    private var isOtherDay: Bool { day != today && day != yesterday }

    /// Choosing a day in the calendar takes it and closes the popover.
    private var date: Binding<Date> {
        Binding<Date>(get: { day.startDate() }, set: { (newValue: Date) in
            day = DayKey(date: newValue)
            picksDay = false
        })
    }

    /// The last moment of today: nothing is captured for a day still to come.
    private var latestDate: Date {
        today.adding(days: 1).startDate().addingTimeInterval(-1)
    }

    private var dayAnimation: Animation? { reduceMotion ? nil : Animation.snappy }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WrapLayout(spacing: 6) {
                Text("Tag:")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                ChipButton(title: "Heute", isSelected: day == today) { day = today }
                ChipButton(title: "Gestern", isSelected: day == yesterday) { day = yesterday }
                if isOtherDay {
                    ChipButton(title: day.shortLabel, isSelected: true) { picksDay = true }
                }
                ChipButton(title: "Anderer Tag…", isSelected: false, symbol: "calendar") { picksDay = true }
                    .popover(isPresented: $picksDay) {
                        dayPicker
                    }
            }
            if day != today {
                Label("Zählt für \(day.shortLabel) – nicht für heute", systemImage: "exclamationmark.circle.fill")
                    .font(.thaliaCaption.weight(.semibold))
                    .foregroundStyle(Color.statusOrange)
            }
        }
        .animation(dayAnimation, value: day)
    }

    /// v18: the month as a calendar, up to today.
    private var dayPicker: some View {
        DatePicker("Tag", selection: date, in: ...latestDate, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .thaliaDateLocale()
            .padding()
            .presentationCompactAdaptation(.popover)
    }
}

/// R41: "Power-Hours" for today, "Power-Hours · So, 15. Nov." for another day.
func captureTitle(_ base: String, day: DayKey, today: DayKey) -> String {
    day == today ? base : "\(base) · \(day.shortLabel)"
}

/// R33/R78: chips that wrap into further lines instead of being cut off.
struct WrapLayout: Layout {
    var spacing: CGFloat

    init(spacing: CGFloat = 8) {
        self.spacing = spacing
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth: CGFloat = proposal.width ?? .infinity
        let (rows, _) = arrange(maxWidth: maxWidth, subviews: subviews)
        let width: CGFloat = rows.map(\.width).max() ?? 0
        let gaps: CGFloat = spacing * CGFloat(max(0, rows.count - 1))
        let height: CGFloat = rows.reduce(CGFloat(0)) { $0 + $1.height } + gaps
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (rows, sizes) = arrange(maxWidth: bounds.width, subviews: subviews)
        var y: CGFloat = bounds.minY
        for row in rows {
            var x: CGFloat = bounds.minX
            for index in row.indices {
                let size: CGSize = sizes[index]
                let top: CGFloat = y + (row.height - size.height) / 2
                subviews[index].place(at: CGPoint(x: x, y: top), anchor: .topLeading,
                                      proposal: ProposedViewSize(width: size.width, height: size.height))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    /// Fills each line as far as it goes; a view wider than a line gets a line of its own.
    private func arrange(maxWidth: CGFloat, subviews: Subviews) -> ([Row], [CGSize]) {
        var sizes: [CGSize] = []
        for subview in subviews {
            var size: CGSize = subview.sizeThatFits(.unspecified)
            if maxWidth.isFinite && size.width > maxWidth {
                size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
                size.width = min(size.width, maxWidth)
            }
            sizes.append(size)
        }
        var rows: [Row] = []
        var current = Row()
        for (index, size) in sizes.enumerated() {
            let needed: CGFloat = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > maxWidth && !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return (rows, sizes)
    }
}

/// v11 P1.7, P1.16: how a weekly target reads on screen and in the PDF – one place for Week, the Mac panel,
/// "Heute im Blick", the weekly-goals sheet and the week's PDF.
extension WeeklyTarget {
    /// Where the target stands, by the report's rule (`PaceStatus.of`): a limit "im Rahmen" / "überschritten"; met
    /// "erreicht" (a range or "=" compares both ways); else the pace – "im Plan", "hinter dem Plan", "noch offen"
    /// (last planned day), "nicht erreicht" (the week is over or closed).
    var shownStatus: PaceStatus {
        PaceStatus.of(target: target, value: value, pace: pace)
    }

    /// The unit the amounts are rounded and written with: "PH" for work, else the measure's own (times, €).
    var amountUnit: String { unit == "PH" ? "PH" : measure.unit }

    /// " PH", " Stk.", " €" after the amounts; nothing for times.
    var amountSuffix: String {
        if Units.isTime(amountUnit) { return "" }
        if Units.normalized(amountUnit) == "€" { return " €" }
        return unit.isEmpty ? "" : " " + unit
    }

    /// "6 von 8 PH", "150 von 86 Stk.", "32,50 von ≤ 50 €" – rounded for the screen, the target in the direction of
    /// its comparison (`Format.amount`); "erreicht" still comes from the exact values.
    func amountsText(joiner: String = " von ") -> String {
        let value: String = Format.amount(self.value, unit: amountUnit)
        let goal: String = Format.amount(target: target, unit: amountUnit)
        return value + joiner + goal + amountSuffix
    }
}

/// R16/R47: one weekly target – a bar in the goal's colour with the even-pace marker ("Soll bis
/// heute") and "6 von 8 PH – im Plan". v11 P1.16: the status word and its colour from `PaceStatus` and
/// `StatusTint` alone (a limit kept in the accent, exceeded in red).
struct WeeklyTargetRow: View {
    let target: WeeklyTarget
    var onOpen: (() -> Void)?
    /// v13 (W5): the row's own "Ziel 86 statt 100 Stk. – 1 Tag krank" line; off where the list names the shared
    /// reason once (`WeeklyTargetsList`). VoiceOver reads it in either case.
    var showsScaledHint: Bool

    init(target: WeeklyTarget, onOpen: (() -> Void)? = nil, showsScaledHint: Bool = true) {
        self.target = target
        self.onOpen = onOpen
        self.showsScaledHint = showsScaledHint
    }

    private var tint: Color { GoalPalette.color(category: target.measure.categoryKey) }

    private var title: String { target.item?.title ?? target.measure.title }

    /// "6 von 8 PH – im Plan", "12 von 12,8 PH – noch offen" – the short word next to "x von y" (KR2-12).
    private var status: String { "\(target.amountsText()) – \(target.shownStatus.label)" }

    /// v13 (W5): the bar always in the status colour – one bar style for every target (limits included).
    private var statusColor: Color { StatusTint(target.shownStatus).color }

    /// The line under the bar, if this row shows it.
    private var shownHint: String? {
        guard showsScaledHint else { return nil }
        return target.scaledHint
    }

    /// Where an even pace stands today, 0…1 of the bar; nil once reached.
    private var marker: Double? {
        let pace: Pace = target.pace
        guard pace.target > 0, pace.expected > 0, !pace.isReached, target.shownStatus != .reached else { return nil }
        return min(1, pace.expected / pace.target)
    }

    var body: some View {
        if let onOpen {
            Button(action: onOpen) {
                content
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet die Erfassung")
        } else {
            content
        }
    }

    /// v12 (S4): the title alone on its line, below it "0 von 86 Stk." and the status as a pill – nothing breaks
    /// into a right-aligned second line any more.
    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Circle()
                    .fill(tint)
                    .frame(width: 8, height: 8)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Spacer(minLength: 6)
                if onOpen != nil {
                    Image(systemName: "chevron.right")
                        .font(.thaliaCaption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(target.amountsText())
                    .font(.metricInline)
                    .foregroundStyle(.primary)
                    .thaliaNumber()
                StatusPill(target.shownStatus.label, tint: StatusTint(target.shownStatus))
                Spacer(minLength: 0)
            }
            WeekCapsuleBar(fraction: target.pace.fraction, tint: statusColor, marker: marker)
            if let hint = shownHint {
                // v8: the target counts only for the days that aren't sick or holiday days.
                Label("Ziel \(hint)", systemImage: "calendar.badge.minus")
                    .font(.rowMeta)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenText)
    }

    private var spokenText: String {
        guard let hint = target.scaledHint else { return "\(title): \(status)" }
        return "\(title): \(status), Ziel \(hint)"
    }
}

/// v13 (W5): the one horizontal progress bar of the week – a capsule track in the tint at 16 % (like the ring's), the
/// fill as a one-colour gradient (lighter → full), optionally a thin tick for the even pace. Fills from zero on appear
/// and follows a new value with `Motion.reveal`; nothing moves with "Bewegung reduzieren".
struct WeekCapsuleBar: View {
    /// 0…1; clamped.
    let fraction: Double
    let tint: Color
    /// 0…1 of the bar where the tick stands ("Soll bis heute"); nil for none.
    var marker: Double?
    var height: CGFloat = 8
    /// Off for images rendered off screen.
    var animatesIn = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    init(fraction: Double, tint: Color, marker: Double? = nil, height: CGFloat = 8, animatesIn: Bool = true) {
        self.fraction = fraction
        self.tint = tint
        self.marker = marker
        self.height = height
        self.animatesIn = animatesIn
    }

    private var clamped: Double { min(1, max(0, fraction.isFinite ? fraction : 0)) }

    private var isRevealed: Bool { appeared || !animatesIn || reduceMotion }

    private var shown: Double { isRevealed ? clamped : 0 }

    private var revealAnimation: Animation? { reduceMotion ? nil : Motion.reveal }

    /// At least a round dot once there is anything; nothing at zero.
    private func fillWidth(in width: CGFloat) -> CGFloat {
        guard clamped > 0 else { return 0 }
        return max(height, width * CGFloat(shown))
    }

    /// The tick's leading edge, kept inside the bar.
    private func tickOffset(_ value: Double, in width: CGFloat) -> CGFloat {
        let x: CGFloat = width * CGFloat(min(1, max(0, value))) - 0.75
        return min(max(0, x), max(0, width - 1.5))
    }

    var body: some View {
        GeometryReader { geometry in
            let width: CGFloat = geometry.size.width
            Capsule()
                .fill(tint.opacity(0.16))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(GoalBars.ramp(tint, from: .leading, to: .trailing))
                        .frame(width: fillWidth(in: width))
                }
                .overlay(alignment: .leading) {
                    if let marker {
                        Capsule()
                            .fill(Color.primary.opacity(0.55))
                            .frame(width: 1.5, height: height + 6)
                            .offset(x: tickOffset(marker, in: width))
                    }
                }
        }
        .frame(height: height)
        .animation(revealAnimation, value: shown)
        .onAppear { appeared = true }
        .accessibilityHidden(true)
    }
}

/// R16: the one list of weekly targets (the content of a section) – Week, the Mac panel, "Heute im
/// Blick" and the weekly-goals sheet all show this.
struct WeeklyTargetsList: View {
    let context: WeekContext
    var limit: Int?
    var onOpen: ((MeasureDefinition) -> Void)?

    init(context: WeekContext, limit: Int? = nil, onOpen: ((MeasureDefinition) -> Void)? = nil) {
        self.context = context
        self.limit = limit
        self.onOpen = onOpen
    }

    private func shown(_ all: [WeeklyTarget]) -> [WeeklyTarget] {
        guard let limit else { return all }
        return Array(all.prefix(max(0, limit)))
    }

    private func opener(for target: WeeklyTarget) -> (() -> Void)? {
        guard let onOpen else { return nil }
        let measure: MeasureDefinition = target.measure
        return { onOpen(measure) }
    }

    /// v13 (W5): the reason ("1 Tag krank") when at least two shown targets were scaled for the same sick or holiday
    /// days – then the list says it once instead of under every row; nil otherwise.
    static func sharedReason(_ targets: [WeeklyTarget]) -> String? {
        let scaled: [WeeklyTarget] = targets.filter { $0.scaledHint != nil }
        guard scaled.count >= 2 else { return nil }
        let reasons: Set<String> = Set(scaled.map(\.excusedText))
        guard reasons.count == 1, let reason = reasons.first, !reason.isEmpty else { return nil }
        return reason
    }

    /// "86 statt 100 Stk." – a scaled hint without its reason (the shared note names that).
    private static func scaledAmounts(_ target: WeeklyTarget) -> String? {
        guard let hint = target.scaledHint else { return nil }
        let suffix: String = " – " + target.excusedText
        guard !target.excusedText.isEmpty, hint.hasSuffix(suffix) else { return hint }
        return String(hint.dropLast(suffix.count))
    }

    /// One line per scaled target: "Seiten: Ziel 86 statt 100 Stk." – nothing of the rows' lines is lost.
    private static func scaledDetail(_ targets: [WeeklyTarget]) -> String {
        let lines: [String] = targets.compactMap { (target: WeeklyTarget) -> String? in
            guard let amounts = scaledAmounts(target) else { return nil }
            let title: String = target.item?.title ?? target.measure.title
            return "\(title): Ziel \(amounts)"
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        let targets: [WeeklyTarget] = shown(context.weeklyTargets)
        let reason: String? = WeeklyTargetsList.sharedReason(targets)
        if targets.isEmpty {
            Text("Keine Wochenziele in dieser Woche")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            ForEach(targets) { target in
                WeeklyTargetRow(target: target, onOpen: opener(for: target), showsScaledHint: reason == nil)
            }
            if let reason {
                // v13 (W5): "Ziel 86 statt 100 Stk. – 1 Tag krank" once for the list; the amounts behind "Mehr".
                InfoNote("Ziele angepasst – \(reason)", detail: WeeklyTargetsList.scaledDetail(targets),
                         symbol: "calendar.badge.minus")
            }
        }
    }
}
