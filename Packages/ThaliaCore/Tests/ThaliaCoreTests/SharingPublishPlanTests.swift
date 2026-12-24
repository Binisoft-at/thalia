import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 3: when the owner's device writes and deletes public records – the 10-minute debounce, forced runs, the
// closed week, at most 8 week records, an ended share that only deletes, a report share that writes nothing.

enum ShrPlanFixture {
    static let current = WeekKey(year: 2027, week: 3)
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func share(mode: OutgoingShare.Mode = .live, ended: Bool = false) -> OutgoingShare {
        OutgoingShare(id: "s1", partnerLabel: "Sam", ownerName: "Alex", token: ShrInviteFixture.token, key: ShrInviteFixture.key, mode: mode,
                      createdAt: now.addingTimeInterval(-86_400), endedAt: ended ? now.addingTimeInterval(-60) : nil)
    }

    static func weeks(back count: Int, from week: WeekKey = current) -> [WeekKey] {
        (1...count).map { week.adding(weeks: -$0) }
    }
}

@Suite("Kv12 sharing: the publish plan")
struct SharingPublishPlanTests {
    @Test func theFirstRunWritesNowTheWeekAndMeta() {
        let plan = SharePublishPlan.make(share: ShrPlanFixture.share(), currentWeek: ShrPlanFixture.current, published: [],
                                         now: ShrPlanFixture.now, lastPublished: nil, forced: false)
        #expect(plan.publish && plan.writes == [.now, .week(ShrPlanFixture.current), .meta] && plan.deletes.isEmpty)
        #expect(plan.weeks == [ShrPlanFixture.current] && plan.notBefore == nil)
    }

    @Test func atMostEveryTenMinutesUnlessForced() {
        let share = ShrPlanFixture.share()
        let recent = ShrPlanFixture.now.addingTimeInterval(-5 * 60)
        let waiting = SharePublishPlan.make(share: share, currentWeek: ShrPlanFixture.current, published: [ShrPlanFixture.current],
                                            now: ShrPlanFixture.now, lastPublished: recent, forced: false)
        #expect(!waiting.publish && waiting.writes.isEmpty && waiting.deletes.isEmpty && waiting.weeks == [ShrPlanFixture.current])
        #expect(waiting.notBefore == recent.addingTimeInterval(10 * 60) && SharePublishPlan.debounce == 600)
        let forced = SharePublishPlan.make(share: share, currentWeek: ShrPlanFixture.current, published: [], now: ShrPlanFixture.now,
                                           lastPublished: recent, forced: true)
        #expect(forced.publish && forced.writes.count == 3)
        let due = SharePublishPlan.make(share: share, currentWeek: ShrPlanFixture.current, published: [], now: ShrPlanFixture.now,
                                        lastPublished: ShrPlanFixture.now.addingTimeInterval(-10 * 60), forced: false)
        #expect(due.publish)
        // A clock set back is no reason to wait.
        let future = SharePublishPlan.make(share: share, currentWeek: ShrPlanFixture.current, published: [], now: ShrPlanFixture.now,
                                           lastPublished: ShrPlanFixture.now.addingTimeInterval(3_600), forced: false)
        #expect(future.publish)
    }

    @Test func weekCloseWritesTheClosedWeekToo() {
        let closed = ShrPlanFixture.current.adding(weeks: -1)
        let plan = SharePublishPlan.make(share: ShrPlanFixture.share(), currentWeek: ShrPlanFixture.current, closedWeek: closed,
                                         published: [closed], now: ShrPlanFixture.now, lastPublished: nil, forced: true)
        #expect(plan.writes == [.now, .week(ShrPlanFixture.current), .week(closed), .meta] && plan.weeks == [ShrPlanFixture.current, closed])
        // The closed week being the current one is written once.
        let same = SharePublishPlan.make(share: ShrPlanFixture.share(), currentWeek: ShrPlanFixture.current, closedWeek: ShrPlanFixture.current,
                                         published: [], now: ShrPlanFixture.now, lastPublished: nil, forced: true)
        #expect(same.writes == [.now, .week(ShrPlanFixture.current), .meta])
    }

    @Test func keepsEightWeekRecords() {
        let older = ShrPlanFixture.weeks(back: 9)
        let plan = SharePublishPlan.make(share: ShrPlanFixture.share(), currentWeek: ShrPlanFixture.current, published: older + [older[0]],
                                         now: ShrPlanFixture.now, lastPublished: nil, forced: false)
        #expect(plan.weeks.count == SharePublishPlan.keptWeeks && plan.weeks.first == ShrPlanFixture.current)
        #expect(plan.weeks == [ShrPlanFixture.current] + Array(older.prefix(7)))
        // The two oldest go, oldest first.
        #expect(plan.deletes == [.week(older[8]), .week(older[7])])
        // Exactly eight: nothing to delete.
        let eight = SharePublishPlan.make(share: ShrPlanFixture.share(), currentWeek: ShrPlanFixture.current,
                                          published: [ShrPlanFixture.current] + ShrPlanFixture.weeks(back: 7), now: ShrPlanFixture.now,
                                          lastPublished: nil, forced: false)
        #expect(eight.deletes.isEmpty && eight.weeks.count == 8)
        // At week close an old closed week still stays (written weeks are kept).
        let late = ShrPlanFixture.current.adding(weeks: -12)
        let catchUp = SharePublishPlan.make(share: ShrPlanFixture.share(), currentWeek: ShrPlanFixture.current, closedWeek: late,
                                            published: ShrPlanFixture.weeks(back: 8), now: ShrPlanFixture.now, lastPublished: nil, forced: true)
        #expect(catchUp.weeks.count == 8 && catchUp.weeks.contains(late) && catchUp.weeks.contains(ShrPlanFixture.current))
        #expect(!catchUp.deletes.contains(.week(late)) && catchUp.deletes.count == 2)
    }

    @Test func anEndedShareOnlyDeletes() {
        let published = [ShrPlanFixture.current.adding(weeks: -20), ShrPlanFixture.current]
        let plan = SharePublishPlan.make(share: ShrPlanFixture.share(ended: true), currentWeek: ShrPlanFixture.current, published: published,
                                         now: ShrPlanFixture.now, lastPublished: ShrPlanFixture.now.addingTimeInterval(-30), forced: false)
        #expect(plan.publish && plan.writes.isEmpty && plan.weeks.isEmpty)
        #expect(plan.deletes.first == .now && plan.deletes.last == .meta)
        // The device's weeks and the last eight (another device may have written them), each once.
        let weeks = plan.deletes.compactMap(\.week)
        #expect(weeks.count == 9 && Set(weeks).count == 9 && weeks.contains(ShrPlanFixture.current.adding(weeks: -20)))
        #expect(weeks.contains(ShrPlanFixture.current.adding(weeks: -7)) && !weeks.contains(ShrPlanFixture.current.adding(weeks: -8)))
        #expect(!plan.deletes.contains { if case .feedback = $0 { return true } else { return false } })
        // A deleted share too.
        var deleted = ShrPlanFixture.share()
        deleted.deletedAt = ShrPlanFixture.now
        #expect(SharePublishPlan.make(share: deleted, currentWeek: ShrPlanFixture.current, published: [], now: ShrPlanFixture.now,
                                      lastPublished: nil, forced: false).writes.isEmpty)
    }

    @Test func aReportShareWritesNothing() {
        let plan = SharePublishPlan.make(share: ShrPlanFixture.share(mode: .report), currentWeek: ShrPlanFixture.current, published: [],
                                         now: ShrPlanFixture.now, lastPublished: nil, forced: true)
        #expect(!plan.publish && plan.writes.isEmpty && plan.deletes.isEmpty)
    }

    @Test func feedbackAndRefreshTimes() {
        #expect(SharePublishPlan.feedbackSlots(currentWeek: ShrPlanFixture.current)
            == [.feedback(ShrPlanFixture.current), .feedback(WeekKey(year: 2027, week: 2))])
        #expect(SharePublishPlan.feedbackSlots(currentWeek: WeekKey(year: 2027, week: 1)).last == .feedback(WeekKey(year: 2026, week: 53)))
        let now = ShrPlanFixture.now
        #expect(SharePublishPlan.isDue(last: nil, now: now, interval: SharePublishPlan.feedbackInterval))
        #expect(!SharePublishPlan.isDue(last: now.addingTimeInterval(-29 * 60), now: now, interval: SharePublishPlan.feedbackInterval))
        #expect(SharePublishPlan.isDue(last: now.addingTimeInterval(-30 * 60), now: now, interval: SharePublishPlan.feedbackInterval))
        #expect(SharePublishPlan.isDue(last: now.addingTimeInterval(60), now: now, interval: SharePublishPlan.refreshInterval))
        #expect(SharePublishPlan.refreshInterval == 15 * 60)
    }
}
