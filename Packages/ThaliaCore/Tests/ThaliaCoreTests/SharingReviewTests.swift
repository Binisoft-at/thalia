import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 3 review: a narrower scope takes back what the older weeks showed (`rescope`, `ShareMeta.scopedAt`), a meta
// never seen is "waiting" and not "ended", answers changed on the device are the owner's own, feedback is signed with the
// owner's label, the week "Rückmeldung geben" offers first, and the consent sheet's two lists. Neutral sample names only.

enum ShrReviewFixture {
    static func snapshot(_ week: WeekKey, closed: Bool = false, closedDays: Int = 0, at date: Date = ShrPlanFixture.now) -> SharedWeekSnapshot {
        let days: [SharedDay] = week.days.enumerated().map { pair in SharedDay(day: pair.element, closed: pair.offset < closedDays) }
        return SharedWeekSnapshot(ownerName: "Alex", week: week, generatedAt: date, isClosed: closed, days: days)
    }
}

@Suite("Kv12 sharing: review fixes")
struct SharingReviewTests {
    @Test func aChangedShareWritesEveryKeptWeekAgainAtOnce() {
        let share = ShrPlanFixture.share()
        let older = ShrPlanFixture.weeks(back: 3)
        let recent = ShrPlanFixture.now.addingTimeInterval(-60)
        let plan = SharePublishPlan.make(share: share, currentWeek: ShrPlanFixture.current, published: older, listed: [older[2]],
                                         now: ShrPlanFixture.now, lastPublished: recent, forced: false, rescope: true)
        // No 10-minute wait, and every kept week again (newest first) – not only the running one.
        #expect(plan.publish && plan.deletes.isEmpty && plan.weeks == [ShrPlanFixture.current] + older)
        #expect(plan.writes == [.now, .week(ShrPlanFixture.current)] + older.map { ShareSlot.week($0) } + [.meta])
        // Without the flag only the running week, as before.
        let plain = SharePublishPlan.make(share: share, currentWeek: ShrPlanFixture.current, published: older, now: ShrPlanFixture.now,
                                          lastPublished: nil, forced: true)
        #expect(plain.writes == [.now, .week(ShrPlanFixture.current), .meta])
        // A week leaving the window is deleted, not written again.
        let nine = ShrPlanFixture.weeks(back: 8)
        let full = SharePublishPlan.make(share: share, currentWeek: ShrPlanFixture.current, published: nine, now: ShrPlanFixture.now,
                                         lastPublished: nil, forced: true, rescope: true)
        #expect(full.writes.count == 8 + 2 && full.deletes.contains(.week(nine[7])) && !full.writes.contains(.week(nine[7])))
        // An ended share only deletes, whatever the flag says.
        let ended = SharePublishPlan.make(share: ShrPlanFixture.share(ended: true), currentWeek: ShrPlanFixture.current, published: older,
                                          now: ShrPlanFixture.now, lastPublished: nil, forced: true, rescope: true)
        #expect(ended.writes.isEmpty && ended.deletes.contains(.meta))
    }

    @Test func theMetaCarriesWhenTheShareLastChanged() throws {
        var share = OutgoingShare(partnerLabel: "Sam", ownerName: "Alex", token: ShrInviteFixture.token, key: ShrInviteFixture.key,
                                  createdAt: ShrFixture.now)
        share.modifiedAt = ShrFixture.now.addingTimeInterval(3_600)
        let meta = ShareMeta.make(share: share, survey: nil, goals: [], weeks: [ShrFixture.week], now: ShrFixture.now.addingTimeInterval(3_700))
        #expect(meta.scopedAt == share.modifiedAt)
        let read = try ShareMeta.decode(try meta.jsonData())
        #expect(read == meta && read.scopedAt == share.modifiedAt)
        // A week made before the change is stale (fetched again); one made after it isn't.
        #expect(meta.isStale(ShrReviewFixture.snapshot(ShrFixture.week, at: ShrFixture.now)))
        #expect(!meta.isStale(ShrReviewFixture.snapshot(ShrFixture.week, at: ShrFixture.now.addingTimeInterval(3_700))))
        // A meta of an older build has no stamp: nothing is stale.
        let old = try ShareMeta.decode(Data(#"{"v":1,"ownerName":"Alex","weeks":["2026-W52"]}"#.utf8))
        #expect(old.scopedAt == nil && !old.isStale(ShrReviewFixture.snapshot(ShrFixture.week, at: ShrFixture.now)))
        // A new stamp or other scope lines: every week again.
        var later = meta
        later.scopedAt = meta.scopedAt?.addingTimeInterval(60)
        #expect(ShareMeta.scopeChanged(from: meta, to: later) && !ShareMeta.scopeChanged(from: meta, to: meta))
        var narrower = meta
        narrower.scopeSummary = ["Ziele: Fitness"]
        #expect(ShareMeta.scopeChanged(from: meta, to: narrower) && !ShareMeta.scopeChanged(from: nil, to: meta))
    }

    @Test func aMetaNeverSeenIsWaitingNotEnded() {
        let meta = ShareMeta(ownerName: "Kim", generatedAt: ShrFixture.now)
        #expect(ShareMeta.followState(nil, seenBefore: false) == .waiting)
        #expect(ShareMeta.followState(nil, seenBefore: true) == .ended)
        #expect(ShareMeta.followState(meta, seenBefore: false) == .active)
        var ended = meta
        ended.endedAt = ShrFixture.now
        #expect(ShareMeta.followState(ended, seenBefore: false) == .ended)
    }

    @Test func answersChangedOnTheDeviceAreTheOwnersOwn() throws {
        var stored = try #require(ShrFeedbackFixture.record(ShrFeedbackFixture.feedback(score: 6)))
        stored.takeAsOwn()
        #expect(stored.source == .here && stored.respondent == "Sam")
        // The same person's newer feedback is only offered now – never stored over the changes.
        let later = ShrFeedbackFixture.feedback(score: 9, sentAt: ShrFeedbackFixture.sent.addingTimeInterval(3_600))
        #expect(ShrFeedbackFixture.merge(later, into: stored) == .offer(try #require(ShrFeedbackFixture.record(later))))
        // Own answers stay own.
        var own = ShrFeedbackFixture.here()
        own.takeAsOwn()
        #expect(own.source == .here)
    }

    @Test func feedbackIsSignedWithTheOwnersLabel() throws {
        // Share A (labelled "Sam") brought Sam's answers; someone invited through share B signs as "Sam" too.
        let stored = try #require(ShrFeedbackFixture.record(ShrFeedbackFixture.feedback(from: "Sam").signed(as: "Sam")))
        let impostor = ShrFeedbackFixture.feedback(from: "Sam", score: 1, sentAt: ShrFeedbackFixture.now).signed(as: "Kim")
        #expect(impostor.fromName == "Kim")
        #expect(ShrFeedbackFixture.merge(impostor, into: stored) == .offer(try #require(ShrFeedbackFixture.record(impostor))))
        // No label: the sender's name stays.
        #expect(ShrFeedbackFixture.feedback(from: "Alex").signed(as: "  ").fromName == "Alex")
    }

    @Test func feedbackGoesToTheWeekThatWasJustClosed() {
        let newest = ShrPlanFixture.current
        let before = newest.adding(weeks: -1)
        #expect(ShareFeedbackWeeks.slots(newest: newest) == [newest, before])
        // Monday: last week closed, nothing sent, no day of the new week closed – last week first.
        let closed = ShrReviewFixture.snapshot(before, closed: true)
        let fresh = ShrReviewFixture.snapshot(newest)
        #expect(ShareFeedbackWeeks.suggested(newest: newest, previous: closed, current: fresh, sent: []) == before)
        // Sent already, the new week under way, or last week still open: the running week.
        #expect(ShareFeedbackWeeks.suggested(newest: newest, previous: closed, current: fresh, sent: [before]) == newest)
        #expect(ShareFeedbackWeeks.suggested(newest: newest, previous: closed, current: ShrReviewFixture.snapshot(newest, closedDays: 2),
                                             sent: []) == newest)
        #expect(ShareFeedbackWeeks.suggested(newest: newest, previous: ShrReviewFixture.snapshot(before), current: fresh, sent: []) == newest)
        #expect(ShareFeedbackWeeks.suggested(newest: newest, previous: nil, current: fresh, sent: []) == newest)
    }

    @Test func theConsentSheetListsWhatIsSeenAndWhatStays() {
        let lines = ShareScope().consentLines(goals: ShrFixture.goals, live: true)
        // Also what every share carries: the goals' and categories' names, the marks and score, the questions, expenses.
        #expect(lines.shown.first == "Alle Jahresziele" && lines.shown.contains("Die Namen der Ziele und Kategorien"))
        #expect(lines.shown.contains("Deine Fragen aus „Rückmeldung“") && lines.shown.contains { $0.contains("Ausgaben in €") })
        #expect(lines.shown.contains("Punkte als „Punkt 1, Punkt 2 …“") && !lines.shown.contains { $0.hasPrefix("Notizen") })
        // What is off, and what is never shared, stays – never in the list of what the person sees.
        #expect(lines.kept.contains("Notizen") && lines.kept.contains("Die Namen der Punkte") && lines.kept.last == ShareTexts.neverShared)
        #expect(!lines.shown.contains(ShareTexts.neverShared))
        let report = ShareScope(allGoals: false, goalKeys: ["1"], itemNames: true, notes: true, measures: false, workTotals: false)
            .consentLines(goals: ShrFixture.goals, live: false)
        #expect(report.shown.first == "Ziele: Fitness" && report.shown.contains("Punkte mit Namen") && !report.shown.contains { $0.contains("Rückmeldung") })
        #expect(report.kept == ["Die anderen Ziele", "Messwerte", "Power-Hours", ShareTexts.neverShared])
        // The meta's lines stay as they were.
        #expect(ShareScope().summaryLines(goals: ShrFixture.goals).last == ShareTexts.neverShared)
    }
}
