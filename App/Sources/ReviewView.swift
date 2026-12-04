import SwiftUI
import SwiftData
import Charts
import BinisoftKit
import ThaliaCore

/// "Rückblick": every week's score and the reality behind it. Scores before KW42 2026 used another
/// model and are shown apart – they aren't directly comparable.
struct ReviewView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WeekReader(week: app.today.week, today: app.today) { context in
            ReviewContent(current: context)
        }
        .navigationTitle("Rückblick")
        .toolbar {
            // v8: several weeks as one PDF.
            ToolbarItem(placement: .primaryAction) {
                Button {
                    app.sheet = .rangePDF
                } label: {
                    Label("PDF-Bericht", systemImage: "doc.richtext")
                }
                .reviewToolbarLabelStyle()
                .help("Mehrere Wochen als PDF (⌥⌘P)")
            }
            MainToolbar()
        }
    }
}

private extension View {
    /// v12 (M2): the Mac's toolbar button as a symbol with its tooltip, like Erfassen (was: with its text, P6.15).
    @ViewBuilder
    func reviewToolbarLabelStyle() -> some View {
        #if os(macOS)
        labelStyle(.iconOnly)
        #else
        self
        #endif
    }
}

/// v11 P6.3, P6.10: what the closed weeks need from a week of their own, read in one pass – the weeks scored
/// without a score because they were all sick or holiday days, and how many goals counted where fewer were scored
/// than there are goals.
struct ClosedWeekFacts {
    var excused: Set<String> = []
    /// "2026-W45" → the goals that counted that week (`WeekScore.goalsTotal`).
    var goalsTotal: [String: Int] = [:]
}

struct ReviewContent: View {
    let current: WeekContext
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<WeekPlan> { $0.deletedAt == nil }, sort: \WeekPlan.weekKey, order: .reverse) private var plans: [WeekPlan]
    /// Observed so "Geparkte Ideen" follows new ideas ("idee" = `NoteKind.idea.rawValue`) (R95).
    @Query(filter: #Predicate<DayNote> { $0.kindRaw == "idee" && $0.deletedAt == nil }) private var ideaNotes: [DayNote]
    /// v8: "PDF-Bericht ab dieser Woche" from a row's context menu.
    @State private var rangeStart: RangeStart?
    /// v9: the archive settings (`archive.<week>`), observed so the "Archiv" tag follows an import.
    /// v10 (§1.1.2): read with a prefix predicate – the synced inbox and the records stay out.
    @Query private var settings: [AppSetting]

    init(current: WeekContext) {
        self.current = current
        let prefix = ArchiveWeek.settingPrefix
        _settings = Query(filter: #Predicate<AppSetting> { $0.key.starts(with: prefix) })
    }

    /// v10 (§1.4.3): where a later segment begins among the chart's weeks – a line with its name.
    private func segmentStarts(_ points: [ScorePoint]) -> [ReviewSegmentStart] {
        guard current.segments.hasSeveral else { return [] }
        let labels: Set<String> = Set(points.map(\.label))
        return current.segments.spans.dropFirst().compactMap { span -> ReviewSegmentStart? in
            let label: String = span.startWeek.label
            return labels.contains(label) ? ReviewSegmentStart(label: label, title: span.title) : nil
        }
    }

    private var weeks: [WeekPlan] {
        Array(plans.latest(by: \.weekKey, modified: \.modifiedAt).values).sorted { $0.weekKey > $1.weekKey }
    }

    /// R70: weeks before this one with a plan that were never closed and have no paper score –
    /// with their running score. v11 P6.10: the weeks read once per body; each week without the goal year
    /// (only its score and `isExcused` are read).
    private func unclosed(_ weeks: [WeekPlan]) -> [String: UnclosedWeek] {
        var result: [String: UnclosedWeek] = [:]
        for plan in weeks {
            guard let week = plan.week, week < current.week, !plan.isClosed, plan.recordedScore == nil else { continue }
            let context: WeekContext = app.store.weekContext(for: week, today: app.today, goalYear: false)
            guard context.hasPlan else { continue }
            result[week.string] = UnclosedWeek(score: context.score.overall, isExcused: context.score.isExcused)
        }
        return result
    }

    /// v8: closed weeks without a score because every day with something planned was a sick or
    /// holiday day – shown as "entschuldigt", not as a gap. v11 P6.3: closed weeks that scored fewer goals than
    /// there are get the number that counted that week ("9/9" isn't a gap – a goal can be excused or new). Only
    /// these few weeks are read, each once and without the goal year (P6.10).
    private func closedFacts(_ weeks: [WeekPlan]) -> ClosedWeekFacts {
        var facts = ClosedWeekFacts()
        let goalCount: Int = current.goals.count
        for plan in weeks {
            guard let week = plan.week, week < current.week, plan.isClosed else { continue }
            let needsExcused: Bool = plan.historyScore == nil
            let needsTotal: Bool = plan.finalGoalsScored > 0 && plan.finalGoalsScored < goalCount
            guard needsExcused || needsTotal else { continue }
            let score: WeekScore = app.store.weekContext(for: week, today: app.today, goalYear: false).score
            if needsExcused && score.isExcused { facts.excused.insert(week.string) }
            if needsTotal { facts.goalsTotal[week.string] = score.goalsTotal }
        }
        return facts
    }

    private func chartPoints(_ weeks: [WeekPlan], open: [String: UnclosedWeek], excused: Set<String>) -> [ScorePoint] {
        var result: [ScorePoint] = weeks.compactMap { plan -> ScorePoint? in
            guard let week = plan.week, week != current.week else { return nil }
            if let info = open[week.string] {
                if info.isExcused { return ScorePoint(week: week, score: 10, isExcused: true) }
                guard let score = info.score else { return nil }
                return ScorePoint(week: week, score: score, isUnclosed: true)
            }
            if excused.contains(week.string) { return ScorePoint(week: week, score: 10, isExcused: true) }
            guard let score = plan.historyScore else { return nil }
            return ScorePoint(week: week, score: score, isOld: plan.isOldScoring)
        }
        if let live = current.score.overall {
            result.append(ScorePoint(week: current.week, score: live, isLive: true))
        } else if current.score.isExcused {
            result.append(ScorePoint(week: current.week, score: 10, isExcused: true))
        }
        return Array(result.sorted { $0.week < $1.week }.suffix(16))
    }

    /// v9: weeks without items whose archive setting holds grades – their rows say "Archiv" (decision 9),
    /// as in the PDF report (a week with items is scored by them). Read once per body. v11 P6.10: the weeks
    /// with items among them in one fetch, not one per week.
    private var archivedWeeks: Set<String> {
        var graded: Set<String> = []
        let stored = settings.filter { $0.key.hasPrefix(ArchiveWeek.settingPrefix) }.latest(by: \.key, modified: \.modifiedAt)
        for (key, setting) in stored {
            guard let week = ArchiveWeek.week(settingKey: key) else { continue }
            if ArchiveWeek(csv: setting.value, week: week).hasGrades { graded.insert(week.string) }
        }
        guard !graded.isEmpty else { return [] }
        let keys: [String] = Array(graded)
        let planned = app.store.fetch(FetchDescriptor<PlanItem>(predicate: #Predicate<PlanItem> { keys.contains($0.weekKey) && $0.deletedAt == nil }))
        return graded.subtracting(planned.map(\.weekKey))
    }

    /// v8: the week was all sick or holiday days.
    private func isExcused(_ week: WeekKey, open: UnclosedWeek?, excused: Set<String>) -> Bool {
        if week == current.week { return current.score.isExcused }
        if let open { return open.isExcused }
        return excused.contains(week.string)
    }

    var body: some View {
        // v11 P6.10: the weeks once per body, handed to every helper.
        let weeks: [WeekPlan] = self.weeks
        let open: [String: UnclosedWeek] = unclosed(weeks)
        let facts: ClosedWeekFacts = closedFacts(weeks)
        let excused: Set<String> = facts.excused
        let archived: Set<String> = archivedWeeks
        let points: [ScorePoint] = chartPoints(weeks, open: open, excused: excused)
        let starts: [ReviewSegmentStart] = segmentStarts(points)
        List {
            if points.count > 0 {
                Section {
                    // v13 (R1): rounded columns with a one-colour gradient, a calm legend of the series shown.
                    ReviewScoreChart(points: points, starts: starts)
                        .padding(.vertical, Space.s)
                } header: {
                    // v12 (R1): one head form; the long reading aid moved into "Wie wird gerechnet?".
                    SectionHeader("Wochenwertungen", action: (title: "Wie wird gerechnet?", run: showScoring))
                } footer: {
                    // v13 (D15): one line, the model change behind "Mehr".
                    InfoNote("Krank- und Urlaubswochen zählen nicht.",
                             detail: "Vor KW42 galt ein anderes Modell – diese Wochen stehen grau daneben und sind nicht direkt vergleichbar.")
                }
            }

            Section {
                let ideas: [DayNote] = ideaNotes.isEmpty ? [] : app.store.parkedIdeas()
                if ideas.isEmpty {
                    InfoNote("Noch keine geparkten Ideen.",
                             detail: "Notizen der Art „Idee“ sammeln sich hier bis zur Zielüberprüfung.")
                }
                ForEach(ideas) { note in
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        Text(ideaDate(note))
                            .font(.rowMeta.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .leading)
                        Text(note.text)
                            .font(.rowDetail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } header: {
                SectionHeader("Geparkte Ideen")
            }

            Section {
                if weeks.isEmpty {
                    InfoNote("Noch keine Wochen.",
                             detail: "Importiere einen Wochenplan – oder trage vergangene Wochen nach: abgehakt, mit Krank/Urlaub-Tagen oder nur mit der Wochenwertung.")
                    // v8: past weeks from paper, photos or tables.
                    Button {
                        app.sheet = .importPast(nil)
                    } label: {
                        Label("Vergangene Woche nachtragen…", systemImage: "clock.arrow.circlepath")
                    }
                }
                ForEach(weeks) { plan in
                    if let week = plan.week {
                        let info: UnclosedWeek? = open[week.string]
                        let weekExcused: Bool = isExcused(week, open: info, excused: excused)
                        Button {
                            app.sheet = .report(week)
                        } label: {
                            WeekHistoryRow(plan: plan, week: week,
                                           liveScore: liveScore(week, unclosed: info),
                                           isCurrent: week == current.week, isUnclosed: info != nil, isExcused: weekExcused,
                                           isArchive: archived.contains(week.string), goalsTotal: facts.goalsTotal[week.string])
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            if info != nil {
                                Button {
                                    app.sheet = .closeWeek(week)
                                } label: {
                                    Label("Woche abschließen", systemImage: "flag.checkered")
                                }
                                .tint(.orange)
                            }
                        }
                        .contextMenu {
                            if info != nil {
                                Button("Woche abschließen", systemImage: "flag.checkered") { app.sheet = .closeWeek(week) }
                            }
                            Button("Im Wochenblatt öffnen", systemImage: "tablecells") {
                                app.selectedWeek = week
                                app.tab = .week
                                app.sidebar = .week
                            }
                            Button("Bericht", systemImage: "doc.text") { app.sheet = .report(week) }
                            Button("PDF-Bericht ab dieser Woche", systemImage: "doc.richtext") {
                                rangeStart = RangeStart(week: week)
                            }
                        }
                    }
                }
            } header: {
                SectionHeader("Wochen")
            }
        }
        .screenSubtitle(ReviewContent.subtitle(current))
        .sheet(item: $rangeStart) { start in
            RangePDFSheet(from: start.week)
                .environment(app)
                .toastHost(app)
        }
    }

    /// v12 (K1): the title's second line – "Abschnitt 2 · seit KW50", with one segment "Zieljahr · Woche 5 von 53".
    static func subtitle(_ context: WeekContext) -> String {
        if context.segments.hasSeveral, let segment = context.currentSegment { return segment.label }
        let period: GoalPeriod = context.goalPeriod
        return "Zieljahr · Woche \(max(1, period.weekNumber(of: context.week))) von \(period.totalWeeks)"
    }

    /// v12 (R1): "Wie wird gerechnet?" from the chart's head.
    private func showScoring() {
        app.sheet = .explainer(.scoring)
    }

    /// "Mo, 2. Nov." for a parked idea (R95).
    private func ideaDate(_ note: DayNote) -> String {
        DayKey(note.dayKey)?.shortLabel ?? note.dayKey
    }

    /// The running score for this week and for weeks that were never closed (R70).
    private func liveScore(_ week: WeekKey, unclosed: UnclosedWeek?) -> Double? {
        if week == current.week { return current.score.overall }
        return unclosed?.score
    }
}

/// v13 (R1): the week scores as rounded columns. Each series has its own one-colour gradient (light at the base, full
/// at the top): scored weeks in the accent, the running week the soft accent, weeks before KW42 neutral, weeks never
/// closed in the status orange, sick/holiday weeks a pale full column. The legend lists only the series on the chart;
/// a later segment's start is a dashed line with its name, inside the chart.
private struct ReviewScoreChart: View {
    let points: [ScorePoint]
    let starts: [ReviewSegmentStart]

    /// The legend's order, oldest model first (`ScorePoint.series`).
    static let order: [String] = ["vor KW42", "gleich gewichtet", "laufend", "nicht abgeschlossen", WeekScore.excusedLabel]

    /// The series that occur among the points, in legend order.
    private var series: [String] {
        let present: Set<String> = Set(points.map(\.series))
        return ReviewScoreChart.order.filter { present.contains($0) }
    }

    private var styles: [LinearGradient] {
        series.map { ReviewScoreChart.style($0) }
    }

    /// A column's gradient: `base` at the bottom, `top` at the top.
    static func column(_ base: Color, _ top: Color) -> LinearGradient {
        LinearGradient(colors: [base, top], startPoint: .bottom, endPoint: .top)
    }

    static func style(_ series: String) -> LinearGradient {
        let accent: Color = Brand.accent
        let orange: Color = StatusTint(kind: .behind).color
        switch series {
        case "gleich gewichtet": return column(accent.mix(with: .white, by: 0.3), accent)
        case "laufend": return column(accent.opacity(0.28), accent.opacity(0.5))
        case "nicht abgeschlossen": return column(orange.mix(with: .white, by: 0.3), orange)
        case "vor KW42": return column(Color.secondary.opacity(0.28), Color.secondary.opacity(0.45))
        default: return column(Color.secondary.opacity(0.16), Color.secondary.opacity(0.16))
        }
    }

    /// The number above a column; "–" over a sick/holiday week (its column is a pale full one).
    static func barLabel(_ point: ScorePoint) -> String {
        point.isExcused ? "–" : Format.score(point.score)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            chart
                .chartForegroundStyleScale(domain: series, range: styles)
                .chartLegend(.hidden)
                .chartYScale(domain: 0...10)
                .chartXAxis {
                    // v12 (R2): "45" instead of "KW45", so 16 weeks fit an iPhone without overlapping.
                    AxisMarks { value in
                        AxisValueLabel {
                            if let label = value.as(String.self) { Text(GoalScoreSparkline.axisWeek(label)) }
                        }
                        .font(.hint)
                    }
                }
                .chartYAxis {
                    AxisMarks(values: [0.0, 5.0, 10.0]) { _ in
                        AxisGridLine()
                        AxisValueLabel()
                            .font(.hint)
                    }
                }
                .frame(height: 200)
            legend
        }
    }

    private var chart: some View {
        Chart {
            ForEach(points) { point in
                BarMark(x: .value("Woche", point.label), y: .value("Wertung", point.score), width: .ratio(0.66))
                    .cornerRadius(6)
                    .foregroundStyle(by: .value("Modell", point.series))
                    .annotation(position: .top, spacing: 3) {
                        Text(ReviewScoreChart.barLabel(point))
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
            }
            // CI run 56: the name stays inside the chart – above it, it was cut off at the chart's top edge.
            ForEach(starts) { start in
                RuleMark(x: .value("Woche", start.label))
                    .foregroundStyle(Color.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .annotation(position: .top, alignment: .leading, spacing: 2,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Text(start.title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
            }
        }
    }

    /// A small dot in the series' gradient and its name – quieter than the chart's own legend.
    private var legend: some View {
        WrapLayout(spacing: Space.m) {
            ForEach(series, id: \.self) { name in
                HStack(spacing: Space.xs) {
                    Circle()
                        .fill(ReviewScoreChart.style(name))
                        .frame(width: 8, height: 8)
                    Text(name)
                        .font(.rowMeta)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// v10 (§1.4.3): a segment's first week in the Rückblick chart.
private struct ReviewSegmentStart: Identifiable {
    let label: String
    let title: String
    var id: String { label }
}

/// v8: the first week of a "PDF-Bericht ab dieser Woche".
private struct RangeStart: Identifiable {
    let week: WeekKey
    var id: String { week.string }
}

/// A past week with a plan that was never closed: its running score (R70).
struct UnclosedWeek {
    let score: Double?
    /// v8: every day with something planned was a sick or holiday day – no score on purpose.
    var isExcused = false
}

struct WeekHistoryRow: View {
    let plan: WeekPlan
    let week: WeekKey
    let liveScore: Double?
    let isCurrent: Bool
    /// R70: a past week with a plan that was never closed – orange with "nicht abgeschlossen".
    var isUnclosed = false
    /// v8: the week was all sick or holiday days – "entschuldigt" instead of a missing score.
    var isExcused = false
    /// v9: the week has archive grades – tagged "Archiv"; its ring shows the value laut Unterlagen.
    var isArchive = false
    /// v11 P6.3: the goals that counted in this closed week (excused and new goals change it); nil when every
    /// goal was scored or the week wasn't read.
    var goalsTotal: Int? = nil

    private var ringScore: Double? { liveScore ?? plan.historyScore }

    /// v11 P6.3: "3/9 Ziele bewertet" – only when fewer goals were scored than counted that week.
    private var goalsLine: String? {
        let scored: Int = plan.finalGoalsScored
        guard scored > 0, let total = goalsTotal, scored < total else { return nil }
        return "\(scored)/\(total) Ziele bewertet"
    }

    /// v9 (decision 5): both scores where a week has both, clearly named; nil otherwise.
    private var scoresLine: String? {
        guard !isCurrent, let recorded = plan.recordedScore, let computed = plan.finalScore else { return nil }
        return "Laut Unterlagen \(Format.score(recorded)) · \(ImportWeekSummary.recalculatedLabel) \(Format.score(computed))"
    }

    /// "3/9 Ziele bewertet" – orange for a planned week; for an archive week a plain fact about its grades.
    private var goalsColor: Color { isArchive ? Color.secondary : StatusTint(kind: .behind).color }

    private var ringTint: Color { isUnclosed ? StatusTint(kind: .behind).color : Brand.accent }

    /// "30. Nov. – 6. Dez. · Wiederholen statt steigern".
    private var rangeText: String {
        plan.title.isEmpty ? week.rangeLabel : "\(week.rangeLabel) · \(plan.title)"
    }

    /// v13 (R2): the week's ring on the left (signature), "KW49 2026" in `cardTitle`, the range in `rowMeta`, status as
    /// pills; the numbers in rounded tabular digits.
    var body: some View {
        HStack(spacing: Space.m) {
            ScoreRing(score: ringScore, size: 40, lineWidth: 4, tint: ringTint)
            VStack(alignment: .leading, spacing: Space.xxs) {
                titleLine
                Text(rangeText)
                    .font(.rowMeta)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let scoresLine {
                    Text(scoresLine)
                        .font(.system(.caption2, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if let goalsLine {
                    Text(goalsLine)
                        .font(.system(.caption2, design: .rounded, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(goalsColor)
                }
            }
            Spacer(minLength: Space.s)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, Space.xxs)
        .contentShape(.rect)
    }

    /// "KW49 2026" and its pills – "läuft", the closed seal, "nicht abgeschlossen", "vor KW42", "Archiv", "entschuldigt".
    private var titleLine: some View {
        HStack(spacing: Space.s) {
            Text(week.longLabel)
                .font(.cardTitle)
                .monospacedDigit()
                .lineLimit(1)
                .layoutPriority(1)
            // v12 (R3): the status words as pills of one form.
            if isCurrent {
                StatusPill("läuft", tint: StatusTint(kind: .onPlan))
            } else if plan.isClosed {
                Image(systemName: "checkmark.seal.fill")
                    .font(.caption)
                    .foregroundStyle(Brand.accent)
                    .accessibilityLabel("abgeschlossen")
            } else if isUnclosed {
                StatusPill("nicht abgeschlossen", tint: StatusTint(kind: .behind))
            }
            if plan.isOldScoring {
                StatusPill("vor KW42", tint: StatusTint(kind: .noValue))
            }
            if isArchive {
                ArchiveTag()
            }
            if isExcused {
                // v13: a neutral pill like "Archiv".
                StatusPill(WeekScore.excusedLabel, tint: StatusTint(kind: .noValue))
                    .accessibilityLabel(WeekScore.excusedText)
            }
        }
    }
}

/// The week report: a designed overview to read (R57); the Markdown for the next planning
/// conversation is folded away and copied in full with "Text kopieren".
struct ReportView: View {
    let week: WeekKey
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var sharing: ShareRequest?
    @State private var showsPDF = false
    /// v8: "Mehrere Wochen als PDF…" from the share menu.
    @State private var showsRangePDF = false
    /// v10 (§1.2.5): the block "Jahresziel-Ergebnisse", read once when the sheet opens.
    @State private var resultLines: [GoalResultLine] = []
    /// v12 (§1.4.5): one line per period rule touching the week, read once when the sheet opens.
    @State private var ruleLines: [String] = []

    var body: some View {
        NavigationStack {
            WeekReader(week: week, today: app.today) { context in
                content(context)
            }
            .task {
                resultLines = app.store.resultLines(today: app.today)
                ruleLines = app.store.periodRuleReportLines(for: week, today: app.today)
            }
            .navigationTitle("Wochenbericht \(week.label)")
            .inlineNavigationTitle()
            .sheet(item: $sharing) { request in
                ShareSheet(content: request.content)
                    .environment(app)
                    .toastHost(app)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showsRangePDF) {
            RangePDFSheet()
                .environment(app)
                .toastHost(app)
        }
        .thaliaSheetFrame(width: 620, height: 640)
    }

    private func content(_ context: WeekContext) -> some View {
        let text: String = WeekReport.markdown(context.reportInput(results: resultLines, ruleLines: ruleLines))
        return Form {
            WeekSummarySections(context: context)
            Section {
                DisclosureGroup("Text für ChatGPT") {
                    Text(text)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                Text("„Text kopieren“ kopiert den ganzen Bericht für das nächste Planungsgespräch.")
            }
        }
        .formStyle(.grouped)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Clipboard.copy(text)
                    copied = true
                } label: {
                    Label(copied ? "Kopiert" : "Text kopieren", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ShareLink(item: text, subject: Text("Wochenbericht \(week.longLabel)")) {
                        Label("Text teilen", systemImage: "text.alignleft")
                    }
                    Button {
                        showsPDF = true
                    } label: {
                        Label("Woche als PDF", systemImage: "doc.richtext")
                    }
                    Button {
                        showsRangePDF = true
                    } label: {
                        Label("Mehrere Wochen als PDF…", systemImage: "rectangle.stack")
                    }
                    Button {
                        sharing = ShareRequest(content: .week(context))
                    } label: {
                        Label("Als Bild teilen", systemImage: "photo")
                    }
                } label: {
                    Label("Teilen", systemImage: "square.and.arrow.up")
                }
            }
        }
        .sheet(isPresented: $showsPDF) {
            PDFPreviewSheet(kind: .week(week), context: context)
                .environment(app)
                .toastHost(app)
        }
    }
}
