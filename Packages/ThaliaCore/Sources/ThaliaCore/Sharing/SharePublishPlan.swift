import Foundation

// Kv12 wave 3: when and what the owner's device writes to the public database – pure, so it is tested here. The App
// asks for a plan when the app goes to the background, after "Tag abschließen" and "Woche abschließen" and with "Jetzt
// aktualisieren" (forced), and keeps the week records it wrote on the device (`published`, `weeks` after the plan).
// Never on the watch, in the demo, in the tour or before consent – the App doesn't ask there.
//   - only for a share this build fully understands (`OutgoingShare.publishes`: live, not from a newer build, a
//     readable scope) – anything else writes nothing
//   - at most every 10 minutes unless forced
//   - writes `now` (the running week), `week-<current>`, at week close also `week-<closed>`, then `meta`
//   - keeps at most 8 week records: older ones are deleted – the ones this device wrote, the ones the last fetched `meta`
//     lists (another device of the owner wrote them), and in a new week the 8 weeks before the window (whoever wrote them)
//   - after the share changed (`rescope`: a narrower scope, another name) every kept week is written again, not only the
//     running one – what was shared before under the wider scope doesn't stay readable in the older weeks
//   - an ended share writes nothing and deletes everything it can have written (now, meta, every week since it started),
//     once: after that clean-up ran on the device it plans nothing more

/// What one publish run writes and deletes.
public struct SharePublishPlan: Equatable, Sendable {
    /// Publishing at most this often unless forced (seconds).
    public static let debounce: TimeInterval = 10 * 60
    /// Week records kept per share.
    public static let keptWeeks = 8
    /// Ending a share deletes the week records of at most this many weeks back (five years).
    public static let cleanUpWeeks = 260

    /// Something to write or delete now.
    public var publish: Bool
    /// The slots to write, in order (`meta` last, so its list of weeks matches what was written).
    public var writes: [ShareSlot]
    /// The slots to delete (records missing already are fine). Ending a share can give a few hundred: the App sends
    /// them in batches CloudKit takes (at most 400 per operation).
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
    ///   - listed: the weeks of the share's `meta` as last fetched (other devices of the owner wrote some of them); they
    ///     are kept or deleted like the device's own.
    ///   - lastPublished: when this device last ran a plan of the share (also an ended share's clean-up); nil: never.
    ///   - forced: "Jetzt aktualisieren", "Tag/Woche abschließen" – no debounce.
    ///   - rescope: the share changed since this device last wrote all its weeks (scope, the owner's name): every kept week
    ///     is written again with the new scope, at once (no debounce).
    public static func make(share: OutgoingShare, currentWeek: WeekKey, closedWeek: WeekKey? = nil, published: [WeekKey],
                            listed: [WeekKey] = [], now: Date, lastPublished: Date?, forced: Bool, rescope: Bool = false) -> SharePublishPlan {
        let known = Array(Set(published + listed)).sorted(by: >)
        // The week the share started (a week earlier, so no time zone loses one).
        let firstWeek = DayKey(date: share.createdAt, timeZone: TimeZone(identifier: "UTC") ?? .current).week.adding(weeks: -1)
        if !share.isActive {
            // A report share never wrote a record.
            if share.modeText == OutgoingShare.Mode.report.rawValue { return SharePublishPlan(publish: false) }
            // The clean-up ran on this device after the end (its list is empty since): nothing more to do.
            let end = [share.endedAt, share.deletedAt].compactMap { $0 }.min() ?? now
            if !forced, let lastPublished, lastPublished >= end, published.isEmpty { return SharePublishPlan(publish: false) }
            // Everything this share can have written, by any device of the owner: now, meta and every week since it started
            // (at most five years back), the weeks of the lists too.
            let oldest = max(firstWeek, currentWeek.adding(weeks: -cleanUpWeeks))
            var weeks = Set(known + [closedWeek].compactMap { $0 })
            var week = currentWeek
            while week >= oldest {
                weeks.insert(week)
                week = week.adding(weeks: -1)
            }
            return SharePublishPlan(publish: true, deletes: [.now] + weeks.sorted().map { ShareSlot.week($0) } + [.meta], weeks: [])
        }
        // A report share, a mode or version of a newer build, an unreadable scope: nothing is written.
        guard share.publishes else { return SharePublishPlan(publish: false, weeks: known) }
        if !forced, !rescope, let lastPublished {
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
        var dropped = Set(known.filter { !keptSet.contains($0) })
        // A new week (in no list yet) or a week close: the weeks that left the window – also ones no list knows (another
        // device wrote them, or the device's list was lost).
        if !known.contains(currentWeek) || closedWeek != nil {
            for back in keptWeeks..<(2 * keptWeeks) {
                let week = currentWeek.adding(weeks: -back)
                if week >= firstWeek, !keptSet.contains(week) { dropped.insert(week) }
            }
        }
        // A changed share: every week kept is written again (newest first), so no older week keeps the old scope.
        if rescope {
            for week in kept where !writtenSet.contains(week) { written.append(week) }
        }
        let writes: [ShareSlot] = [.now] + written.map { ShareSlot.week($0) } + [.meta]
        return SharePublishPlan(publish: true, writes: writes, deletes: dropped.sorted().map { ShareSlot.week($0) }, weeks: kept)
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
