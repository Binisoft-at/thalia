import Foundation
import BinisoftKitCore
import ThaliaCore
#if os(iOS) || os(watchOS)
import WidgetKit
#endif

/// v8: sick and holiday days in the snapshot – read from `dayType`, so no new field is needed and
/// older snapshots stay readable.
extension TodaySummary {
    /// Today is "Krank" or "Urlaub" (`DayTypes.isExcused`): nothing is open, the day doesn't count.
    var isExcusedDay: Bool {
        isNewDay != true && DayTypes.isExcused(dayType ?? "")
    }

    /// "Krank" or "Urlaub".
    var excusedName: String {
        (dayType ?? "").lowercased().contains("krank") ? "Krank" : "Urlaub"
    }

    /// "Krank – zählt nicht".
    var excusedText: String { "\(excusedName) – zählt nicht" }

    /// v18 (WP28): the optimistic state after „Rückgängig“ in the widget – the ticked row comes back where it was, one
    /// more is open and the fill goes back by one due item (the reverse of `markingDone`). A row that is already open, or a
    /// snapshot without item keys, stays as it is.
    func reopening(itemKey: String, text: String, at index: Int) -> TodaySummary {
        var keys: [String] = openKeys ?? []
        guard !keys.contains(itemKey), keys.count == open.count else { return self }
        var copy = self
        let place: Int = min(max(0, index), keys.count)
        keys.insert(itemKey, at: place)
        copy.openKeys = keys
        copy.open.insert(text, at: place)
        copy.openCount = openCount + 1
        if let due = dueCount, due > 0 {
            copy.fill = max(0, fill - 1 / Double(due))
        }
        return copy
    }

    /// v18 (WP28): the measure chip titled `title` shows `amount` (optimistic „+“ and its „Rückgängig“); "–" without one.
    func settingMeasure(title: String, amount: Double?, unit: String) -> TodaySummary {
        guard !title.isEmpty, let index = measures.firstIndex(where: { $0.title == title }) else { return self }
        var copy = self
        let shown: String
        if let amount {
            shown = Format.measure(amount, unit: unit)
        } else {
            shown = "–"
        }
        copy.measures[index].value = shown
        return copy
    }
}

/// v18 (WP28): what the widget did last – a ✓ or a „+“ on a counter. The widgets show it as one slim line
/// „✓ 2.1 Atemübung · Rückgängig“ for 10 minutes. In a file of its own next to the snapshot
/// (`<group>/Thalia/widget-last-action.json`): `today-v3.json` stays as older widgets read it, and the app's snapshot
/// never overwrites it. Every field but the first five optional, so a file of another version still reads.
struct WidgetLastAction: Codable, Equatable, Sendable {
    static let fileName = "widget-last-action.json"
    /// ✓ on an open row.
    static let kindMark = "mark"
    /// „+“ on a counter chip.
    static let kindCounter = "counter"
    /// How long the widgets offer „Rückgängig“.
    static let lifetime: TimeInterval = 10 * 60

    var id: String
    /// `kindMark` or `kindCounter`.
    var kind: String
    /// "✓ 2.1 Atemübung" · "Wasser +0,25 l"
    var label: String
    /// "2026-11-16"
    var dayKey: String
    var at: Date
    /// A ✓: the item ("2026-W47|1.1-03"), the row's text and place before the tick (the undo puts it back).
    var itemKey: String? = nil
    var openText: String? = nil
    var openIndex: Int? = nil
    /// A ✓: whether an own mark (also one without a value) existed before – set by the app once it wrote the ✓; nil while
    /// the app hasn't (then „Rückgängig“ leaves the mark alone).
    var markExisted: Bool? = nil
    /// A „+“: the measure's code, the step added, and the entry the app created (`MeasureEntry.uuid`).
    var code: String? = nil
    var step: Double? = nil
    var entryID: String? = nil

    init(id: String = UUID().uuidString, kind: String, label: String, dayKey: String, at: Date = Date()) {
        self.id = id
        self.kind = kind
        self.label = label
        self.dayKey = dayKey
        self.at = at
    }

    /// When the line goes.
    var expiresAt: Date { at.addingTimeInterval(WidgetLastAction.lifetime) }

    /// The line shows at `date` (an entry of the widget's timeline).
    func isShown(at date: Date) -> Bool { date < expiresAt }

    var isMark: Bool { kind == WidgetLastAction.kindMark }
    var isCounter: Bool { kind == WidgetLastAction.kindCounter }

    /// What VoiceOver says: "2.1 Atemübung abgehakt" · "Wasser +0,25 l".
    var spoken: String {
        guard isMark else { return label }
        let text: String = label.hasPrefix("✓ ") ? String(label.dropFirst(2)) : label
        return "\(text) abgehakt"
    }
}

/// v18 (WP28): a widget action other than ✓, queued in `<group>/Thalia/pending-actions.json` until the app applies it –
/// „+“ on a counter, or „Rückgängig“ of an action the app has already applied. No dedupe: two taps on „+“ add two steps.
struct WidgetQueuedAction: Codable, Equatable, Sendable {
    static let kindCounter = "counter"
    static let kindUndo = "undo"

    /// A „+“: the id of its `WidgetLastAction` (so „Rückgängig“ finds it in the queue).
    var id: String
    /// `kindCounter` or `kindUndo`.
    var kind: String
    /// "2026-11-16"
    var dayKey: String
    var createdAt: Date
    /// A „+“: the measure's code and the step.
    var code: String? = nil
    var step: Double? = nil
    /// „Rückgängig“: the action it takes back.
    var undo: WidgetLastAction? = nil

    /// „+“ on the counter `code`.
    init(counter code: String, dayKey: String, step: Double, createdAt: Date = Date()) {
        self.id = UUID().uuidString
        self.kind = WidgetQueuedAction.kindCounter
        self.dayKey = dayKey
        self.createdAt = createdAt
        self.code = code
        self.step = step
    }

    /// „Rückgängig“ of `last`.
    init(undoing last: WidgetLastAction, createdAt: Date = Date()) {
        self.id = UUID().uuidString
        self.kind = WidgetQueuedAction.kindUndo
        self.dayKey = last.dayKey
        self.createdAt = createdAt
        self.undo = last
    }
}

/// The widget snapshot in the shared App Group: `<group>/Thalia/today.json`.
/// Only this small summary goes there – never the app's data. Ticks from the widget wait in
/// `<group>/Thalia/pending-marks.json` until the app applies them (R87).
/// Compiled into the app, the watch app and both widget extensions: Foundation, BinisoftKitCore,
/// ThaliaCore and WidgetKit only.
enum WidgetBridge {
    nonisolated(unsafe) private static var lastPublished: TodaySummary?
    /// v18 (WP21): the details file as written last (`writeDetails`).
    nonisolated(unsafe) private static var lastDetails: TodayDetails?

    static let pendingFileName = "pending-marks.json"

    /// v18 (WP21): the kind of the Control Center button „Tag abschließen“ (the widget extension's `CloseDayControl`;
    /// the app reloads it when the snapshot changes).
    static let closeDayControlKind = "ThaliaCloseDay"

    /// Widgets and complications show the new snapshot (iOS and watchOS, R86).
    static func reloadTimelines() {
        #if os(iOS) || os(watchOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    static var folder: URL? {
        guard let group = AppIdentifiers.main.sharedAppGroup,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return root.appendingPathComponent(AppInfo.name, isDirectory: true)
    }

    /// Writes the summary and reloads the widgets when something changed. v18 (WP21): true when it wrote.
    @discardableResult
    static func publish(_ summary: TodaySummary) -> Bool {
        guard !summary.hasSameContent(as: lastPublished), let folder else { return false }
        do {
            try SnapshotFile<TodaySummary>(folder: folder, name: TodaySummary.fileName).write(summary)
            lastPublished = summary
            reloadTimelines()
            return true
        } catch {
            AppLog.warning("Widget snapshot not written: \(error.localizedDescription)", category: "widgets")
            return false
        }
    }

    static func read() -> TodaySummary? {
        guard let folder else { return nil }
        return SnapshotFile<TodaySummary>(folder: folder, name: TodaySummary.fileName).read()
    }

    // MARK: Details (v18, WP21)

    /// Writes the details next to the snapshot (`<group>/Thalia/today-details-v1.json`) when they changed – a file of its
    /// own, so `today-v3.json` stays as older widgets read it. Doesn't reload the widgets: true tells the caller it wrote.
    @discardableResult
    static func writeDetails(_ details: TodayDetails) -> Bool {
        guard details != lastDetails, let folder else { return false }
        do {
            try SnapshotFile<TodayDetails>(folder: folder, name: TodayDetails.fileName).write(details)
            lastDetails = details
            return true
        } catch {
            AppLog.warning("Widget details not written: \(error.localizedDescription)", category: "widgets")
            return false
        }
    }

    /// The details as the app wrote them last; nil before the first write (the widgets then draw without them).
    static func readDetails() -> TodayDetails? {
        guard let folder else { return nil }
        return SnapshotFile<TodayDetails>(folder: folder, name: TodayDetails.fileName).read()
    }

    // MARK: Ticks from the widget (R87)

    private static func pendingFile() -> SnapshotFile<[WidgetMarkAction]>? {
        folder.map { SnapshotFile<[WidgetMarkAction]>(folder: $0, name: pendingFileName) }
    }

    /// Runs `body` while no other process (app, widget) writes the queue file.
    private static func coordinated(_ url: URL, _ body: () -> Void) {
        var error: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: [], error: &error) { _ in body() }
        if let error {
            AppLog.warning("Widget queue not coordinated: \(error.localizedDescription)", category: "widgets")
        }
    }

    /// Queues a tick for the app (when the widget's intent can't reach the app's data).
    static func enqueue(_ action: WidgetMarkAction) {
        guard let file = pendingFile() else { return }
        coordinated(file.url) {
            var queue = file.read() ?? []
            queue.removeAll { $0.itemKey == action.itemKey && $0.dayKey == action.dayKey }
            queue.append(action)
            do {
                try file.write(queue)
            } catch {
                AppLog.warning("Widget tick not queued: \(error.localizedDescription)", category: "widgets")
            }
        }
    }

    /// Reads and empties the queue (the app applies the ticks, oldest first).
    static func drainPending() -> [WidgetMarkAction] {
        guard let file = pendingFile() else { return [] }
        var queue: [WidgetMarkAction] = []
        coordinated(file.url) {
            queue = file.read() ?? []
            if FileManager.default.fileExists(atPath: file.url.path) {
                try? FileManager.default.removeItem(at: file.url)
            }
        }
        return queue.sorted { $0.createdAt < $1.createdAt }
    }

    /// Shows the tick right away: reads the snapshot, marks the item done, writes it back and
    /// reloads the widgets. The app's next snapshot replaces it with the real state.
    static func applyOptimistic(_ action: WidgetMarkAction) {
        guard let folder, var summary = read() else { return }
        if summary.dayKey == action.dayKey {
            summary = summary.markingDone(itemKey: action.itemKey)
        } else if let next = summary.nextDay?.first, next.dayKey == action.dayKey {
            summary.nextDay = [next.markingDone(itemKey: action.itemKey)]
        } else {
            return
        }
        do {
            try SnapshotFile<TodaySummary>(folder: folder, name: TodaySummary.fileName).write(summary)
            // The app's next snapshot must be written even if it equals the one before the tick.
            lastPublished = nil
            reloadTimelines()
        } catch {
            AppLog.warning("Widget snapshot not updated: \(error.localizedDescription)", category: "widgets")
        }
    }

    // MARK: „+“ on counters and „Rückgängig“ (v18, WP28)

    static let actionsFileName = "pending-actions.json"

    private static func actionsFile() -> SnapshotFile<[WidgetQueuedAction]>? {
        folder.map { SnapshotFile<[WidgetQueuedAction]>(folder: $0, name: actionsFileName) }
    }

    private static func lastActionFile() -> SnapshotFile<WidgetLastAction>? {
        folder.map { SnapshotFile<WidgetLastAction>(folder: $0, name: WidgetLastAction.fileName) }
    }

    /// The next `publish` and `writeDetails` write even when nothing changed: after a widget action the files may hold
    /// an optimistic state another process wrote.
    static func forgetWritten() {
        lastPublished = nil
        lastDetails = nil
    }

    /// Queues a „+“ or a „Rückgängig“ for the app – no dedupe (two taps on „+“ add two steps).
    static func enqueueAction(_ action: WidgetQueuedAction) {
        guard let file = actionsFile() else { return }
        coordinated(file.url) {
            var queue: [WidgetQueuedAction] = file.read() ?? []
            queue.append(action)
            do {
                try file.write(queue)
            } catch {
                AppLog.warning("Widget action not queued: \(error.localizedDescription)", category: "widgets")
            }
        }
    }

    /// Reads and empties `pending-actions.json` (the app applies them, oldest first).
    static func drainActions() -> [WidgetQueuedAction] {
        guard let file = actionsFile() else { return [] }
        var queue: [WidgetQueuedAction] = []
        coordinated(file.url) {
            queue = file.read() ?? []
            if FileManager.default.fileExists(atPath: file.url.path) {
                try? FileManager.default.removeItem(at: file.url)
            }
        }
        return queue.sorted { $0.createdAt < $1.createdAt }
    }

    /// Takes `last` out of its queue while the app hasn't applied it yet; true when it was still there – then nothing
    /// else is to undo.
    static func dropQueued(_ last: WidgetLastAction) -> Bool {
        if last.isMark {
            guard let itemKey = last.itemKey else { return false }
            return dropQueuedMark(itemKey: itemKey, dayKey: last.dayKey)
        }
        return dropQueuedAction(id: last.id)
    }

    private static func dropQueuedMark(itemKey: String, dayKey: String) -> Bool {
        guard let file = pendingFile() else { return false }
        var dropped: Bool = false
        coordinated(file.url) {
            var queue: [WidgetMarkAction] = file.read() ?? []
            let before: Int = queue.count
            queue.removeAll { $0.itemKey == itemKey && $0.dayKey == dayKey }
            guard queue.count != before else { return }
            dropped = true
            do {
                try file.write(queue)
            } catch {
                AppLog.warning("Widget queue not updated: \(error.localizedDescription)", category: "widgets")
            }
        }
        return dropped
    }

    private static func dropQueuedAction(id: String) -> Bool {
        guard let file = actionsFile() else { return false }
        var dropped: Bool = false
        coordinated(file.url) {
            var queue: [WidgetQueuedAction] = file.read() ?? []
            let before: Int = queue.count
            queue.removeAll { $0.id == id }
            guard queue.count != before else { return }
            dropped = true
            do {
                try file.write(queue)
            } catch {
                AppLog.warning("Widget queue not updated: \(error.localizedDescription)", category: "widgets")
            }
        }
        return dropped
    }

    /// The widget's last action (nil when there is none or it was taken back) – the widgets show it while it is younger
    /// than 10 minutes (`WidgetLastAction.isShown`).
    static func readLastAction() -> WidgetLastAction? {
        lastActionFile()?.read()
    }

    static func writeLastAction(_ action: WidgetLastAction) {
        guard let file = lastActionFile() else { return }
        coordinated(file.url) {
            do {
                try file.write(action)
            } catch {
                AppLog.warning("Widget action not noted: \(error.localizedDescription)", category: "widgets")
            }
        }
    }

    /// Removes the last action – only the one with `id` when given.
    static func clearLastAction(id: String? = nil) {
        guard let file = lastActionFile() else { return }
        coordinated(file.url) {
            if let id, let stored = file.read(), stored.id != id { return }
            if FileManager.default.fileExists(atPath: file.url.path) {
                try? FileManager.default.removeItem(at: file.url)
            }
        }
    }

    /// The app wrote the widget's ✓: notes whether an own mark existed before, so „Rückgängig“ can put it back exactly.
    static func noteMarkApplied(itemKey: String, dayKey: String, existed: Bool) {
        guard let file = lastActionFile() else { return }
        coordinated(file.url) {
            guard var last = file.read(), last.isMark, last.itemKey == itemKey, last.dayKey == dayKey,
                  last.markExisted == nil else { return }
            last.markExisted = existed
            try? file.write(last)
        }
    }

    /// The app wrote the widget's „+“: notes the entry it created, so „Rückgängig“ trashes exactly that one.
    static func noteCounterEntry(actionID: String, entryID: String) {
        guard let file = lastActionFile() else { return }
        coordinated(file.url) {
            guard var last = file.read(), last.id == actionID else { return }
            last.entryID = entryID
            try? file.write(last)
        }
    }

    /// The open row of `itemKey` on `dayKey` in the snapshot (today's or the one written ahead): its text and place.
    /// „2.1 Atemübung“ for an item of the details file's category lists (the „Bereich“ widget), nil when it isn't there.
    private static func categoryItemText(_ itemKey: String, dayKey: String) -> String? {
        guard let details = readDetails(), details.dayKey == dayKey else { return nil }
        for category in details.categories ?? [] {
            if let item = (category.items ?? []).first(where: { $0.id == itemKey }) {
                return "\(category.key) \(item.title)"
            }
        }
        return nil
    }

    private static func openPlace(of itemKey: String, dayKey: String, in summary: TodaySummary) -> (text: String, index: Int)? {
        let day: TodaySummary
        if summary.dayKey == dayKey {
            day = summary
        } else if let next = summary.nextDay?.first, next.dayKey == dayKey {
            day = next
        } else {
            return nil
        }
        guard let keys = day.openKeys, let index = keys.firstIndex(of: itemKey), index < day.open.count else { return nil }
        return (text: day.open[index], index: index)
    }

    /// ✓ in the widget: notes it as the last action („✓ 2.1 Atemübung“) – called before `applyOptimistic` takes the row
    /// out of the snapshot.
    static func noteMarkFromWidget(_ action: WidgetMarkAction) {
        let place: (text: String, index: Int)? = read().flatMap { openPlace(of: action.itemKey, dayKey: action.dayKey, in: $0) }
        // v18 (WP31): an item ticked in the „Bereich“ widget may lie past the snapshot's first open rows – its title
        // then comes from the details file's category lists („✓ 2.1 Atemübung“), not „✓ Punkt“.
        let text: String = place?.text ?? categoryItemText(action.itemKey, dayKey: action.dayKey) ?? "Punkt"
        var last = WidgetLastAction(kind: WidgetLastAction.kindMark, label: "✓ \(text)", dayKey: action.dayKey, at: action.createdAt)
        last.itemKey = action.itemKey
        last.openText = place?.text
        last.openIndex = place?.index
        writeLastAction(last)
    }

    /// „+“ in the widget: today's amount moves up by the step in the details file and on the measure chip, and the
    /// action becomes the last one („Wasser +0,25 l“). The app's next snapshot replaces it with the real state.
    static func applyOptimisticCounter(_ action: WidgetQueuedAction) {
        guard let code = action.code, let step = action.step else { return }
        var title: String = ""
        var unit: String = ""
        if let folder, var details = readDetails(), details.dayKey == action.dayKey, var measures = details.measures,
           let index = measures.firstIndex(where: { $0.code == code }) {
            var line: TodayDetails.MeasureDetail = measures[index]
            let amount: Double = (line.amount ?? 0) + step
            line.amount = amount
            measures[index] = line
            details.measures = measures
            title = line.title ?? ""
            unit = line.unit ?? ""
            writeOptimistic(details: details, folder: folder)
            if let summary = read(), summary.dayKey == action.dayKey {
                writeOptimistic(summary: summary.settingMeasure(title: title, amount: amount, unit: unit), folder: folder)
            }
        }
        let shownTitle: String = title.isEmpty ? "Zähler" : title
        var last = WidgetLastAction(id: action.id, kind: WidgetLastAction.kindCounter,
                                    label: "\(shownTitle) +\(Format.measure(step, unit: unit))", dayKey: action.dayKey,
                                    at: action.createdAt)
        last.code = code
        last.step = step
        writeLastAction(last)
        reloadTimelines()
    }

    /// „Rückgängig“ in the widget: the line goes, a ticked row comes back, a counter goes down by its step. The app's
    /// next snapshot replaces it with the real state.
    static func applyOptimisticUndo(_ last: WidgetLastAction) {
        clearLastAction(id: last.id)
        if let folder {
            if last.isMark {
                undoOptimisticMark(last, folder: folder)
            } else if last.isCounter {
                undoOptimisticCounter(last, folder: folder)
            }
        }
        reloadTimelines()
    }

    private static func undoOptimisticMark(_ last: WidgetLastAction, folder: URL) {
        guard let itemKey = last.itemKey, let text = last.openText, var summary = read() else { return }
        let index: Int = last.openIndex ?? 0
        if summary.dayKey == last.dayKey {
            summary = summary.reopening(itemKey: itemKey, text: text, at: index)
        } else if let next = summary.nextDay?.first, next.dayKey == last.dayKey {
            summary.nextDay = [next.reopening(itemKey: itemKey, text: text, at: index)]
        } else {
            return
        }
        writeOptimistic(summary: summary, folder: folder)
    }

    private static func undoOptimisticCounter(_ last: WidgetLastAction, folder: URL) {
        guard let code = last.code, let step = last.step, var details = readDetails(), details.dayKey == last.dayKey,
              var measures = details.measures, let index = measures.firstIndex(where: { $0.code == code }) else { return }
        var line: TodayDetails.MeasureDetail = measures[index]
        let rest: Double = (line.amount ?? 0) - step
        let amount: Double? = rest > 0.000_001 ? rest : nil
        line.amount = amount
        measures[index] = line
        details.measures = measures
        writeOptimistic(details: details, folder: folder)
        if let summary = read(), summary.dayKey == last.dayKey {
            writeOptimistic(summary: summary.settingMeasure(title: line.title ?? "", amount: amount, unit: line.unit ?? ""),
                            folder: folder)
        }
    }

    /// Writes an optimistic snapshot; the app's next one is written even if it equals the one before.
    private static func writeOptimistic(summary: TodaySummary, folder: URL) {
        do {
            try SnapshotFile<TodaySummary>(folder: folder, name: TodaySummary.fileName).write(summary)
            lastPublished = nil
        } catch {
            AppLog.warning("Widget snapshot not updated: \(error.localizedDescription)", category: "widgets")
        }
    }

    /// Writes optimistic details; the app's next ones are written even if they equal the ones before.
    private static func writeOptimistic(details: TodayDetails, folder: URL) {
        do {
            try SnapshotFile<TodayDetails>(folder: folder, name: TodayDetails.fileName).write(details)
            lastDetails = nil
        } catch {
            AppLog.warning("Widget details not updated: \(error.localizedDescription)", category: "widgets")
        }
    }
}
