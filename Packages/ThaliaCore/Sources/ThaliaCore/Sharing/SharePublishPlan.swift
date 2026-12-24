import Foundation

// Kv12 wave 3: when and what the owner's device writes to the public database – pure, so it is tested here. The App
// asks for a plan when the app goes to the background, after "Tag abschließen" and "Woche abschließen" and with "Jetzt
// aktualisieren" (forced), and keeps the week records it wrote on the device (`published`, `weeks` after the plan).
// Never on the watch, in the demo, in the tour or before consent – the App doesn't ask there.
//   - at most every 10 minutes unless forced
//   - writes `now` (the running week), `week-<current>`, at week close also `week-<closed>`, then `meta`
//   - keeps at most 8 week records: older ones it wrote are deleted
//   - an ended share writes nothing and deletes everything it can have written (now, meta, the weeks)

/// What one publish run writes and deletes.
public struct SharePublishPlan: Equatable, Sendable {
    /// Publishing at most this often unless forced (seconds).
    public static let debounce: TimeInterval = 10 * 60
    /// Week records kept per share.
    public static let keptWeeks = 8

    /// Something to write or delete now.
    public var publish: Bool
    /// The slots to write, in order (`meta` last, so its list of weeks matches what was written).
    public var writes: [ShareSlot]
    /// The slots to delete (records missing already are fine).
    public var deletes: [ShareSlot]
    /// The week records kept after this run, newest first – the device's new `published` list and `ShareMeta.weeks`.
    public var weeks: [WeekKey]
    /// Too soon: the earliest time the next unforced run publishes.
    public var notBefore: Date?

    public init(publish: Bool, writes: [ShareSlot] = [], deletes: [ShareSlot] = [], weeks: [WeekKey] = [], notBefore: Date? = nil) {
        self.publish = publish
        self.writes = writes
        self.deletes = deletes
        self.weeks = weeks
        self.notBefore = notBefore
    }

    /// The plan for `share`.
    /// - Parameters:
    ///   - currentWeek: the running week (`now` and its `week-<key>`).
    ///   - closedWeek: at "Woche abschließen", the week just closed (written too); nil otherwise.
    ///   - published: the week records this device wrote for the share (device-local).
    ///   - lastPublished: when this device last published the share; nil: never.
    ///   - forced: "Jetzt aktualisieren", "Tag/Woche abschließen" – no debounce.
    public static func make(share: OutgoingShare, currentWeek: WeekKey, closedWeek: WeekKey? = nil, published: [WeekKey], now: Date,
                            lastPublished: Date?, forced: Bool) -> SharePublishPlan {
        let known = Array(Set(published)).sorted(by: >)
        // A report share has no records.
        guard share.mode == .live else { return SharePublishPlan(publish: false, weeks: known) }
        if !share.isActive {
            // Everything this share can have written: the device's weeks and the last 8 weeks (another device of the owner
            // may have written them), now and meta.
            let recent = (0..<keptWeeks).map { currentWeek.adding(weeks: -$0) }
            let weeks = Array(Set(known + recent + [closedWeek].compactMap { $0 })).sorted()
            return SharePublishPlan(publish: true, deletes: [.now] + weeks.map { ShareSlot.week($0) } + [.meta], weeks: [])
        }
        if !forced, let lastPublished {
            let elapsed = now.timeIntervalSince(lastPublished)
            if elapsed >= 0, elapsed < debounce {
                return SharePublishPlan(publish: false, weeks: known, notBefore: lastPublished.addingTimeInterval(debounce))
            }
        }
        var written: [WeekKey] = [currentWeek]
        if let closedWeek, closedWeek != currentWeek { written.append(closedWeek) }
        let writtenSet = Set(written)
        let others = known.filter { !writtenSet.contains($0) }
        let room = max(0, keptWeeks - written.count)
        let kept = Array(Set(written + others.prefix(room))).sorted(by: >)
        let keptSet = Set(kept)
        let dropped = known.filter { !keptSet.contains($0) }.sorted()
        let writes: [ShareSlot] = [.now] + written.map { ShareSlot.week($0) } + [.meta]
        return SharePublishPlan(publish: true, writes: writes, deletes: dropped.map { ShareSlot.week($0) }, weeks: kept)
    }

    /// Feedback to fetch for an active share: the current and the last week (`fb-<week>`).
    public static func feedbackSlots(currentWeek: WeekKey) -> [ShareSlot] {
        [.feedback(currentWeek), .feedback(currentWeek.adding(weeks: -1))]
    }

    /// The owner's device fetches feedback at most this often outside the sharing page and the planning (seconds).
    public static let feedbackInterval: TimeInterval = 30 * 60
    /// The other side refreshes at most this often while the screen is shown (seconds).
    public static let refreshInterval: TimeInterval = 15 * 60

    /// Whether a background fetch is due: never fetched, or `interval` passed (a clock set back counts as due).
    public static func isDue(last: Date?, now: Date, interval: TimeInterval) -> Bool {
        guard let last else { return true }
        let elapsed = now.timeIntervalSince(last)
        return elapsed < 0 || elapsed >= interval
    }
}
