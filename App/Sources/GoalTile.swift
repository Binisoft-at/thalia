import SwiftUI
import BinisoftKit
import ThaliaCore

/// v18 (WP08): one annual goal as a tile of the iPhone's two-column Ziele grid – colour dot and key, this week's ring,
/// the title, a 5-pt capsule per category for the week, the last weeks as a small line. A tap opens the goal page
/// (zooming out of the tile); iPad (wide) and the Mac keep `GoalCard`.
/// Named `GoalGridTile`: the PDF report has a private `GoalTile` of its own (PDFExport.swift), and two types of one
/// name in the module don't compile.
struct GoalGridTile: View {
    let goal: AnnualGoal
    let context: WeekContext
    let history: [ScorePoint]
    /// R93: mean of the last four closed weeks, shown while this week is "–".
    var recentAverage: Double? = nil

    /// A week without a score yet shows how many categories are scored, with a thin arc (R68).
    private var pending: GoalWeek? {
        guard let week = context.score.goalWeek[goal.key], week.score == nil, week.categoriesTotal > 0 else { return nil }
        return week
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            head
            Text(goal.title)
                .font(.headline)
                .thaliaLineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            categoryBars
            Spacer(minLength: 0)
            if history.count > 1 {
                GoalScoreSparkline(points: history, tint: goal.color, height: 28, showsWeekAxis: false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .thaliaCard(padding: Space.m)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// The ring on the left; the goal's dot and key with this week's state beside it.
    private var head: some View {
        HStack(alignment: .center, spacing: Space.s) {
            ring
            VStack(alignment: .leading, spacing: Space.xxs) {
                keyLine
                stateLines
            }
            Spacer(minLength: 0)
        }
    }

    /// This week's score in the goal colour; a thin arc while its categories are still being scored (R68).
    @ViewBuilder
    private var ring: some View {
        if let pending {
            CategoriesArc(scored: pending.categoriesScored, total: pending.categoriesTotal, tint: goal.color, size: 56)
        } else {
            ScoreRing(score: context.score.goalWeek[goal.key]?.score, size: 56, lineWidth: 6, tint: goal.color)
        }
    }

    /// "● Ziel 3" – the dot in the goal colour, the key in its readable ink.
    private var keyLine: some View {
        HStack(spacing: Space.xs) {
            Circle()
                .fill(goal.color)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text("Ziel \(goal.key)")
                .font(.eyebrow)
                .foregroundStyle(GoalPalette.ink(goal: goal.key))
                .lineLimit(1)
                // The narrowest iPhones leave the key a little under 60 pt beside the ring.
                .minimumScaleFactor(0.8)
        }
    }

    /// "1 von 2 bewertet" or "entschuldigt", and "Ø 4 Wo. 7,9" while this week has no score.
    @ViewBuilder
    private var stateLines: some View {
        if let state = stateText {
            Text(state)
                .font(.rowMeta)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        if let recentAverage {
            Text("Ø 4 Wo. \(Format.score(recentAverage))")
                .font(.rowMeta.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(GoalPalette.ink(goal: goal.key))
                .lineLimit(1)
        }
    }

    private var stateText: String? {
        if let pending {
            return "\(pending.categoriesScored) von \(pending.categoriesTotal) bewertet"
        }
        if context.isGoalExcused(goal) {
            return WeekScore.excusedLabel
        }
        return nil
    }

    /// Per category: its key, the week's score as a 5-pt capsule in the goal colour, the value.
    private var categoryBars: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(context.categories(of: goal)) { category in
                categoryBar(category)
            }
        }
    }

    private func categoryBar(_ category: TrackCategory) -> some View {
        let score: Double? = context.score.categoryWeek[category.key]
        return HStack(spacing: Space.s) {
            KeyBadge(key: category.key)
            GoalsCapsuleBar(progress: (score ?? 0) / 10, tint: goal.color, height: 5, spokenLabel: nil)
            Text(Format.score(score, outOf: false))
                .font(.metricInline)
                .lineLimit(1)
                .fixedSize()
        }
    }
}
