import Foundation

// Kv12 wave 3, the second way: "Wochenbericht per Nachricht" – the shared week as plain German text that a messenger
// shows well (short lines, "•" bullets, no Markdown tables), built from the same `SharedWeekSnapshot` the live share
// sends, so both ways show the same numbers and only the shared scope.

public enum ShareReportText {
    /// The line that explains the day symbols.
    public static let legend = "✓ erledigt · ½ teilweise · ✗ nicht erledigt · – entfällt · ○ offen"
    /// The last line.
    public static let footer = "Geteilt aus Thalia"

    /// "Wochenbericht KW52 von Alex" – the share sheet's subject.
    public static func subject(_ snapshot: SharedWeekSnapshot) -> String {
        let name = WeekPlanningText.clean(snapshot.ownerName)
        return "Wochenbericht \(snapshot.week.label)" + (name.isEmpty ? "" : " von \(name)")
    }

    /// The week's text: the head with the score, per goal its categories with items (count and day symbols) and measures,
    /// the power-hours, the notes – each only when shared.
    public static func text(_ snapshot: SharedWeekSnapshot) -> String {
        var blocks: [[String]] = []
        blocks.append(head(snapshot))

        var used = Set<String>()
        for goal in snapshot.goals {
            let categories = snapshot.categories(ofGoal: goal.key)
            used.formUnion(categories.map(\.key))
            var block = ["\(goal.name) – \(scoreText(goal.score))"]
            if categories.isEmpty { block.append("Keine Kategorien in dieser Woche.") }
            blocks.append(block)
            for category in categories { blocks.append(categoryLines(category, snapshot: snapshot)) }
        }
        for category in snapshot.categories where !used.contains(category.key) {
            blocks.append(categoryLines(category, snapshot: snapshot))
        }
        if !snapshot.measures.isEmpty {
            blocks.append(["Weitere Messwerte:"] + snapshot.measures.map { "• \($0.name): \($0.line)" })
        }
        if let total = snapshot.workTotal { blocks.append(["Power-Hours: \(Format.powerHours(total))"]) }
        if let note = snapshot.weekNote { blocks.append(["Motto: \(WeekPlanningText.clean(note))"]) }
        if let notes = snapshot.dayNotes, !notes.isEmpty {
            blocks.append(["Notizen zum Tag:"] + notes.map { "• \($0.day.weekday.short): \(WeekPlanningText.clean($0.text))" })
        }
        if snapshot.truncated { blocks.append(["Gekürzt: Nicht alles passte in den Bericht."]) }
        blocks.append([footer])
        return blocks.map { $0.joined(separator: "\n") }.joined(separator: "\n\n") + "\n"
    }

    /// "Wochenbericht KW52 · 21.–27. Dez. – Alex", the status and the score, the legend.
    static func head(_ snapshot: SharedWeekSnapshot) -> [String] {
        let name = WeekPlanningText.clean(snapshot.ownerName)
        var lines = ["Wochenbericht \(snapshot.title)" + (name.isEmpty ? "" : " – \(name)")]
        let status = snapshot.isClosed ? "Woche abgeschlossen" : "Woche läuft (Stand \(snapshot.asOf.shortLabel))"
        let label = snapshot.allGoals ? "Wochenwertung" : "Wertung der geteilten Ziele"
        if snapshot.isExcused, snapshot.score == nil {
            lines.append("\(status) · \(WeekScore.excusedText)")
        } else if let score = snapshot.score {
            lines.append("\(status) · \(label) \(Format.score(score, outOf: true))")
        } else {
            lines.append("\(status) · noch keine Wertung")
        }
        lines.append(legend)
        return lines
    }

    /// The category's head, one line per item, the measures, the notes.
    static func categoryLines(_ category: SharedCategory, snapshot: SharedWeekSnapshot) -> [String] {
        var lines = ["\(category.name) – \(scoreText(category.score))"]
        for item in category.items { lines.append(itemLine(item, snapshot: snapshot)) }
        if category.items.isEmpty { lines.append("• Keine Punkte in dieser Woche.") }
        if !category.measures.isEmpty {
            lines.append("Messwerte:")
            lines.append(contentsOf: category.measures.map { "• \($0.name): \($0.line)" })
        }
        if let note = category.note {
            lines.append("Notizen:")
            lines.append(contentsOf: WeekPlanningText.lines(of: note).map { "• \($0)" })
        }
        return lines
    }

    /// "• Spaziergang gemacht – 4 von 5: Mo ✓ Di ✓ Mi ✗ Do ✓ Fr ✓" – days it isn't planned on, and open days still to
    /// come, left out; a progress item says how far its weekly target is.
    static func itemLine(_ item: SharedItem, snapshot: SharedWeekSnapshot) -> String {
        var head = "• \(item.title)"
        if item.isSecondary { head += " (Nebensache)" }
        var parts: [String] = []
        if let progress = item.progress {
            parts.append("Wochenziel zu \(Int((min(max(progress, 0), 1) * 100).rounded())) %")
        } else if item.planned > 0 || item.done > 0 {
            parts.append(item.countText)
        }
        let days = snapshot.week.days
        let symbols = days.indices.compactMap { index -> String? in
            let state = item.state(at: index)
            switch state {
            case .notPlanned: return nil
            case .open: return days[index] > snapshot.asOf && !snapshot.isClosed ? nil : "\(days[index].weekday.short) \(state.symbol)"
            default: return "\(days[index].weekday.short) \(state.symbol)"
            }
        }
        var line = head
        if !parts.isEmpty { line += " – " + parts.joined(separator: ", ") }
        if !symbols.isEmpty { line += ": " + symbols.joined(separator: " ") }
        return line
    }

    /// "8,2/10", "noch keine Wertung".
    static func scoreText(_ score: Double?) -> String {
        guard let score else { return "noch keine Wertung" }
        return Format.score(score, outOf: true)
    }
}
