#if os(iOS)
import Foundation
import AppIntents
import ThaliaCore

/// R87: ✓ for an open item straight from the medium and large widget. A `LiveActivityIntent`, so
/// `perform()` runs in the app's process: the app's handler writes the mark. Should it run in the
/// widget extension after all (no handler), the tick waits in the App Group queue until the app
/// starts. Either way the widget shows the tick at once (optimistic snapshot).
/// Compiled into the iOS app and the iOS widget extension.
struct MarkDoneFromWidgetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Punkt erledigt"
    static let isDiscoverable: Bool = false

    /// "2026-W47|1.1-03"
    @Parameter(title: "Punkt")
    var itemKey: String

    /// "2026-11-16"
    @Parameter(title: "Tag")
    var dayKey: String

    init() {}

    init(itemKey: String, dayKey: String) {
        self.itemKey = itemKey
        self.dayKey = dayKey
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let action = WidgetMarkAction(itemKey: itemKey, dayKey: dayKey)
        // v18 (WP28): „✓ 2.1 Atemübung · Rückgängig“ for 10 minutes – noted while the row is still in the snapshot.
        WidgetBridge.noteMarkFromWidget(action)
        // The optimistic row first, so a real snapshot written by the handler is never overwritten.
        WidgetBridge.applyOptimistic(action)
        if let handler = WidgetActions.handler {
            handler(action)
        } else {
            WidgetBridge.enqueue(action)
        }
        return .result()
    }
}

/// v18 (WP28): „+“ on a counter chip of the medium and large widget – adds one step (water 0,25 l, pages 5 …) to the day.
/// Like ✓ a `LiveActivityIntent`: the widget shows the new amount at once (optimistic details and snapshot), the app's
/// handler writes the entry, or the action waits in `pending-actions.json` (no dedupe: two taps add two steps).
struct AddToCounterFromWidgetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Zähler erhöhen"
    static let isDiscoverable: Bool = false

    /// The measure's code.
    @Parameter(title: "Messwert")
    var code: String

    /// "2026-11-16"
    @Parameter(title: "Tag")
    var dayKey: String

    /// "0.25"
    @Parameter(title: "Schritt")
    var step: Double

    init() {}

    init(code: String, day: String, step: Double) {
        self.code = code
        self.dayKey = day
        self.step = step
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard step.isFinite, step > 0, !code.isEmpty else { return .result() }
        let action = WidgetQueuedAction(counter: code, dayKey: dayKey, step: step)
        // The optimistic amount first, so a real snapshot written by the handler is never overwritten.
        WidgetBridge.applyOptimisticCounter(action)
        if let handler = WidgetActions.counterHandler {
            handler(action)
        } else {
            WidgetBridge.enqueueAction(action)
        }
        return .result()
    }
}

/// v18 (WP28): „Rückgängig“ on the widget's slim line after ✓ or „+“ (10 minutes). Still queued, the action just leaves
/// the queue; else the app's handler takes it back (a ✓ only while it is still the widget's, a „+“ by trashing its entry),
/// or the undo waits in `pending-actions.json`.
struct UndoWidgetActionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Widget-Aktion rückgängig"
    static let isDiscoverable: Bool = false

    /// The `WidgetLastAction`'s id.
    @Parameter(title: "Aktion")
    var actionID: String

    init() {}

    init(id: String) {
        self.actionID = id
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let last = WidgetBridge.readLastAction(), last.id == actionID else {
            // Another action came in between (or this one is gone): the widgets draw what is there.
            WidgetBridge.reloadTimelines()
            return .result()
        }
        WidgetBridge.applyOptimisticUndo(last)
        if WidgetBridge.dropQueued(last) {
            return .result()
        }
        if let handler = WidgetActions.undoHandler {
            handler(last)
        } else {
            WidgetBridge.enqueueAction(WidgetQueuedAction(undoing: last))
        }
        return .result()
    }
}

/// Set by the app at launch (P2): applies a widget tick to the store. v18 (WP28): also „+“ on a counter and
/// „Rückgängig“.
@MainActor
enum WidgetActions {
    static var handler: ((WidgetMarkAction) -> Void)?
    static var counterHandler: ((WidgetQueuedAction) -> Void)?
    static var undoHandler: ((WidgetLastAction) -> Void)?
}
#endif
