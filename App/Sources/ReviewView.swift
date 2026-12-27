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
            // v8: several weeks as one PDF. v18: on iPhone and iPad before "⋯", so the shared capsule reads [PDF | ⋯]
            // and "⋯" stays outermost (`.primaryAction` put it after "⋯"); the Mac keeps its place.
            #if os(iOS)
            ToolbarItem(placement: .topBarTrailing) {
                pdfButton
            }
            #else
            ToolbarItem(placement: .primaryAction) {
                pdfButton
            }
            #endif
            MainToolbar()
        }
    }

    private var pdfButton: some View {
        Button {
            app.sheet = .rangePDF
        } label: {
            Label("PDF-Bericht", systemImage: "doc.richtext")
        }
        .reviewToolbarLabelStyle()
        .help("Mehrere Wochen als PDF (⌥⌘P)")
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
struct ClosedWeekFacts: Equatable {
    var excused: Set<String> = []
    /// "2026-W45" → the goals that counted that week (`WeekScore.goalsTotal`).
    var goalsTotal: [String: Int] = [:]
}

/// v18 (WP09): what the past weeks need from a week of their own, read in `.task(id:)` once per change of the weeks –
/// not in every body (each running score of a week never closed is a whole week built).
private struct ReviewPastFacts: Equatable {
    /// The weeks never closed, with their running score (R70).
    var open: [String: UnclosedWeek] = [:]
    var closed: ClosedWeekFacts = ClosedWeekFacts()
    /// The archive weeks without items (v9).
    var archived: Set<String> = []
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
    /// v18 (WP09): the past weeks' scores for the head, read once per `pastSignature` – the previous ones stay on
    /// screen while a new read runs.
    @State private var cache: PastWeeksCache = PastWeeksCache()
    /// v18 (WP09): the unclosed, excused and archive weeks, read together with `cache`.
    @State private var pastFacts: ReviewPastFacts = ReviewPastFacts()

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
    /// with their running score. v11 P6.10: each week without the goal year (only its score and `isExcused` are
    /// read). v18: read in `loadPastFacts`, not in the body.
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
    /// as in the PDF report (a week with items is scored by them). v11 P6.10: the weeks with items among them in one
    /// fetch, not one per week. v18: read in `loadPastFacts`, not in the body.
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
        // v11 P6.10: the weeks once per body, handed to every helper. v18 (WP09): what needs a week of its own (unclosed,
        // excused and archive weeks, the head's scores) comes from `pastFacts` and `cache`, read in `loadPastFacts`.
        let weeks: [WeekPlan] = self.weeks
        let signature: String = pastSignature(weeks)
        let facts: ReviewPastFacts = pastFacts
        let points: [ScorePoint] = chartPoints(weeks, open: facts.open, excused: facts.closed.excused)
        let starts: [ReviewSegmentStart] = segmentStarts(points)
        let summary: PastWeeksSummary = cache.summary
        List {
            if !weeks.isEmpty {
                heroSection(summary)
            }
            // Kv13: „Thalia-Analyse“ – with a key or a saved analysis only.
            AIAnalysisSection()
            if points.count > 0 {
                chartSection(points: points, starts: starts, summary: summary)
            }
            weeksSection(weeks, facts: facts)
            // v18 (WP09): the ideas after the weeks, so "Wochen" doesn't start below the fold.
            ideasSection
        }
        .thaliaCanvas()
        .screenSubtitle(ReviewContent.subtitle(current))
        // v18 (WP09): read on every appearance (a week edited elsewhere shows its new running score) and whenever the
        // signature changes; the previous facts stay on screen meanwhile.
        .onAppear { loadPastFacts(signature, force: true) }
        .task(id: signature) { loadPastFacts(signature, force: false) }
        .sheet(item: $rangeStart) { start in
            RangePDFSheet(from: start.week)
                .environment(app)
                .toastHost(app)
        }
    }

    // MARK: v18 (WP09) – the past weeks, read outside the body

    /// Changes when what `loadPastFacts` reads may have changed: the number of weeks, the sync counter, each past week's
    /// state (closed, paper score, last change), the archive settings, today, the current week and segment and the
    /// number of goals. Marks in the current week leave it alone.
    private func pastSignature(_ weeks: [WeekPlan]) -> String {
        let newestSetting: Double = settings.map { $0.modifiedAt.timeIntervalSince1970 }.max() ?? 0
        let segmentStart: String = current.currentSegment?.startWeek.string ?? ""
        var text: String = "\(weeks.count)|\(app.syncTick)|\(app.today.string)|\(current.week.string)|\(segmentStart)"
        text += "|\(current.goals.count)|\(settings.count):\(newestSetting)"
        for plan in weeks {
            guard let week = plan.week, week < current.week else { continue }
            let closed: String = plan.isClosed ? "c" : "o"
            let paper: String = plan.recordedScore == nil ? "" : "p"
            let changed: Double = plan.modifiedAt.timeIntervalSince1970
            text += "|\(plan.weekKey)\(closed)\(paper)\(changed)"
        }
        return text
    }

    /// Reads the past weeks once for `signature`: the unclosed, excused and archive weeks and the head's scores.
    /// `force`: also for the same signature (on appearing).
    private func loadPastFacts(_ signature: String, force: Bool) {
        guard force || cache.signature != signature else { return }
        let weeks: [WeekPlan] = self.weeks
        let open: [String: UnclosedWeek] = unclosed(weeks)
        let closed: ClosedWeekFacts = closedFacts(weeks)
        let facts = ReviewPastFacts(open: open, closed: closed, archived: archivedWeeks)
        let fresh = PastWeeksCache(signature: signature, scores: pastScores(weeks, open: open, excused: closed.excused))
        if facts != pastFacts { pastFacts = facts }
        if fresh != cache { cache = fresh }
    }

    /// The head's scores: the past weeks of the current segment – closed weeks with their final score, weeks never
    /// closed with their running one (the summary leaves those out). Sick/holiday weeks and weeks before KW42 (another
    /// model) stay out.
    private func pastScores(_ weeks: [WeekPlan], open: [String: UnclosedWeek], excused: Set<String>) -> [PastWeekScore] {
        let start: WeekKey? = current.currentSegment?.startWeek
        var result: [PastWeekScore] = []
        for plan in weeks {
            guard let week = plan.week, week < current.week, !plan.isOldScoring else { continue }
            if let start, week < start { continue }
            if let info = open[week.string] {
                if !info.isExcused, let score = info.score {
                    result.append(PastWeekScore(week: week, score: score, isClosed: false))
                }
                continue
            }
            guard !excused.contains(week.string), let score = plan.historyScore else { continue }
            result.append(PastWeekScore(week: week, score: score, isClosed: true))
        }
        return result
    }

    // MARK: Sections

    /// v18 (WP09): the head – the segment's mean of closed weeks, since when, its best week and the last four.
    private func heroSection(_ summary: PastWeeksSummary) -> some View {
        Section {
            ReviewHero(title: heroTitle, summary: summary)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }
    }

    /// The current segment's title ("Abschnitt 2"); with one segment "Rückblick".
    private var heroTitle: String {
        guard current.segments.hasSeveral, let segment = current.currentSegment else { return "Rückblick" }
        return segment.title
    }

    private func chartSection(points: [ScorePoint], starts: [ReviewSegmentStart], summary: PastWeeksSummary) -> some View {
        Section {
            // v13 (R1): rounded columns with a one-colour gradient, a calm legend of the series shown. v18 (WP09): the
            // mean as a dashed line; numbers only on the highest, the lowest, the last closed and the running week.
            ReviewScoreChart(points: points, starts: starts, summary: summary)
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

    private func weeksSection(_ weeks: [WeekPlan], facts: ReviewPastFacts) -> some View {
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
                    let info: UnclosedWeek? = facts.open[week.string]
                    let weekExcused: Bool = isExcused(week, open: info, excused: facts.closed.excused)
                    Button {
                        app.sheet = .report(week)
                    } label: {
                        WeekHistoryRow(plan: plan, week: week,
                                       liveScore: liveScore(week, unclosed: info),
                                       isCurrent: week == current.week, isUnclosed: info != nil, isExcused: weekExcused,
                                       isArchive: facts.archived.contains(week.string), goalsTotal: facts.closed.goalsTotal[week.string])
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        if info != nil {
                            Button {
                                app.sheet = .closeWeek(week)
                            } label: {
                                Label("Woche abschließen", systemImage: "flag.checkered")
                            }
                            .tint(Color.statusOrange)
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

    /// The parked ideas, newest first (R95). v18 (WP09): after the weeks; three shown, the rest behind "Alle n".
    private var ideasSection: some View {
        let ideas: [DayNote] = sortedIdeas
        return Section {
            if ideas.isEmpty {
                InfoNote("Noch keine geparkten Ideen.",
                         detail: "Notizen der Art „Idee“ sammeln sich hier bis zur Zielüberprüfung.")
            }
            ForEach(Array(ideas.prefix(3))) { note in
                ReviewIdeaRow(date: ideaDate(note), text: note.text)
            }
            if ideas.count > 3 {
                DisclosureGroup("Alle \(ideas.count)") {
                    ForEach(Array(ideas.dropFirst(3))) { note in
                        ReviewIdeaRow(date: ideaDate(note), text: note.text)
                    }
                }
            }
        } header: {
            SectionHeader("Geparkte Ideen")
        }
    }

    /// The observed ideas sorted like `TrackerStore.parkedIdeas()` (same filter) – v18: no extra fetch per body.
    private var sortedIdeas: [DayNote] {
        ideaNotes.sorted { ($0.dayKey, $0.createdAt) > ($1.dayKey, $1.createdAt) }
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
/// v18 (WP09): calmer – the segment's mean as a dashed line "Ø 7,0", numbers with one decimal only on the highest, the
/// lowest, the last closed and the running week; VoiceOver reads each column's week and value.
private struct ReviewScoreChart: View {
    let points: [ScorePoint]
    let starts: [ReviewSegmentStart]
    /// v18: the head's summary – its mean is the dashed line (none without a closed week), `spoken` the chart's value.
    var summary: PastWeeksSummary = PastWeeksSummary.empty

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

    /// The mean line's value; nil without a closed week.
    private var mean: Double? {
        guard summary.count > 0, summary.mean.isFinite else { return nil }
        return summary.mean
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

    /// The number above a column, always one decimal (v18, was "6" next to "8,39"); "–" over a sick/holiday week.
    static func barLabel(_ point: ScorePoint) -> String {
        point.isExcused ? "–" : Format.chartScore(point.score)
    }

    /// v18: the columns that carry their number – the highest, the lowest, the last closed and the running week
    /// (`PastWeeks.labelledWeeks`); sick/holiday weeks never.
    static func labelled(_ points: [ScorePoint]) -> Set<WeekKey> {
        let scored: [ScorePoint] = points.filter { !$0.isExcused }
        let scores: [PastWeekScore] = scored.map { point in
            PastWeekScore(week: point.week, score: point.score, isClosed: !point.isLive && !point.isUnclosed)
        }
        let live: WeekKey? = scored.first(where: { $0.isLive })?.week
        return PastWeeks.labelledWeeks(scores, live: live)
    }

    /// v18: what VoiceOver says for a column – "8,4", "7,3, laufend", "entschuldigt".
    static func spokenValue(_ point: ScorePoint) -> String {
        if point.isExcused { return WeekScore.excusedLabel }
        let value: String = Format.chartScore(point.score)
        let series: String = point.series
        return series == "gleich gewichtet" ? value : value + ", " + series
    }

    var body: some View {
        let labelled: Set<WeekKey> = ReviewScoreChart.labelled(points)
        VStack(alignment: .leading, spacing: Space.m) {
            chart(labelled: labelled, mean: mean)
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
                // v18: one container "Wochenwerte" with the mean and the best week; the columns stay readable inside.
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Wochenwerte")
                .accessibilityValue(summary.spoken)
            legend
        }
    }

    private func chart(labelled: Set<WeekKey>, mean: Double?) -> some View {
        Chart {
            ForEach(points) { point in
                BarMark(x: .value("Woche", point.label), y: .value("Wertung", point.score), width: .ratio(0.66))
                    .cornerRadius(6)
                    .foregroundStyle(by: .value("Modell", point.series))
                    .annotation(position: .top, spacing: 3) {
                        ReviewBarLabel(text: ReviewScoreChart.barLabel(point), isShown: labelled.contains(point.week))
                    }
                    .accessibilityLabel(Text(point.label))
                    .accessibilityValue(Text(ReviewScoreChart.spokenValue(point)))
            }
            // v18: the segment's mean of closed weeks, dashed, its value at the leading end.
            if let mean {
                RuleMark(y: .value("Schnitt", mean))
                    .foregroundStyle(Brand.accent.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .annotation(position: .top, alignment: .leading, spacing: 2,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Text("Ø " + Format.chartScore(mean))
                            .font(Font.reviewChartNumber)
                            .monospacedDigit()
                            .foregroundStyle(Brand.accent)
                            .padding(.horizontal, Space.xs)
                            .background(Color.surfaceCard.opacity(0.85), in: Capsule())
                    }
                    .accessibilityLabel(Text("Schnitt"))
                    .accessibilityValue(Text(Format.chartScore(mean)))
            }
            // CI run 56: the name stays inside the chart – above it, it was cut off at the chart's top edge.
            ForEach(starts) { start in
                RuleMark(x: .value("Woche", start.label))
                    .foregroundStyle(Color.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .annotation(position: .top, alignment: .leading, spacing: 2,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Text(start.title)
                            .font(Font.thaliaCaption2)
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

/// v18 (WP09): a column's number – only on the labelled columns (nothing on the others).
private struct ReviewBarLabel: View {
    let text: String
    let isShown: Bool

    var body: some View {
        if isShown {
            Text(text)
                .font(Font.reviewChartNumber)
                .monospacedDigit()
                .foregroundStyle(Color.secondary)
        }
    }
}

/// v18 (WP09): the Rückblick's head – the segment's mean of closed weeks in the ring, since when and how many weeks,
/// the best week and the last four.
private struct ReviewHero: View {
    let title: String
    let summary: PastWeeksSummary

    var body: some View {
        HeroCard(title: title, subtitle: summary.subtitle, value: summary.valueText, caption: "Ø",
                 progress: summary.progress, facts: summary.facts)
    }
}

/// A parked idea: its day and its text (R95).
private struct ReviewIdeaRow: View {
    let date: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(date)
                .font(.rowMeta.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 90, alignment: .leading)
            Text(text)
                .font(.rowDetail)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private extension Font {
    /// v18: a small rounded number in the Rückblick (chart labels, a week's score lines) – caption2 on iPhone and iPad,
    /// 11 pt on the Mac like `Font.thaliaCaption2` (caption2 is 10 pt there).
    static var reviewChartNumber: Font {
        #if os(macOS)
        return .system(.subheadline, design: .rounded, weight: .semibold)
        #else
        return .system(.caption2, design: .rounded, weight: .semibold)
        #endif
    }

    /// v18: the same size, regular weight.
    static var reviewSmallNumber: Font {
        #if os(macOS)
        return .system(.subheadline, design: .rounded)
        #else
        return .system(.caption2, design: .rounded)
        #endif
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
struct UnclosedWeek: Equatable {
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
                    .thaliaLineLimit(1)
                if let scoresLine {
                    Text(scoresLine)
                        .font(Font.reviewSmallNumber)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if let goalsLine {
                    Text(goalsLine)
                        .font(Font.reviewSmallNumber.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(goalsColor)
                }
            }
            Spacer(minLength: Space.s)
            Image(systemName: "chevron.right")
                .font(Font.thaliaCaption.weight(.semibold))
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
                    .font(Font.thaliaCaption)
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
                // Kv12 wave 2: the week's chat app (legacy "Text für ChatGPT", as before).
                DisclosureGroup("Text \(context.tracking.chat.forPhrase)") {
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
