import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Timer limits and check-ins")
struct CheckInTests {
    @Test("A Family starts with limits of 45 minutes per Side, 40 per Pumping session, 4 hours per Sleep, and none for Custom categories")
    func familyDefaults() throws {
        let phone = try Phone()

        #expect(try phone.log.timerLimit(.side, in: phone.family.id) == .seconds(45 * 60))
        #expect(try phone.log.timerLimit(.pumping, in: phone.family.id) == .seconds(40 * 60))
        #expect(try phone.log.timerLimit(.sleep, in: phone.family.id) == .seconds(4 * 60 * 60))
        #expect(try phone.log.timerLimit(.custom(CustomCategoryID()), in: phone.family.id) == nil)
    }

    @Test("A running Side's check-in falls due when the Side reaches the Timer limit")
    func sideCheckInDue() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry

        let checkIns = try phone.log.checkIns(in: phone.family.id)

        #expect(checkIns.map(\.entryID) == [feed.id])
        #expect(checkIns.first?.due == utc(2026, 3, 10, 9, 45))
        #expect(checkIns.first?.breast == .left)
        #expect(checkIns.first?.endedAgo == .seconds(22 * 60))
    }

    @Test("Switching Sides measures the limit from the new Side's start")
    func switchingSidesMovesTheCheckIn() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(20 * 60))
        try phone.log.perform(.switchSide, on: feed.id)

        let checkIn = try #require(try phone.log.checkIns(in: phone.family.id).first)

        #expect(checkIn.due == utc(2026, 3, 10, 10, 5))
        #expect(checkIn.breast == .right)
    }

    @Test("A stopped Breastfeed has no check-in")
    func stoppedHasNone() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(60))
        try phone.log.perform(.end, on: feed.id)
        #expect(try phone.log.checkIns(in: phone.family.id).isEmpty)
    }

    @Test("Answering 'ended X minutes ago' ends the Breastfeed X minutes before the parent tapped")
    func endedEarlierAnswer() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(60 * 60))
        let checkIn = try #require(try phone.log.checkIns(in: phone.family.id).first)
        #expect(checkIn.due < phone.clock.now)

        try phone.log.answer(.endedAgo(checkIn.endedAgo), toCheckInFor: checkIn.entryID, since: checkIn.since)

        let ended = try #require(try phone.log.entry(feed.id)?.breastfeed?.timing.timer)
        #expect(ended.sides == [Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 38))])
        #expect(ended.endedAt == utc(2026, 3, 10, 9, 38))
        #expect(try phone.log.checkIns(in: phone.family.id).isEmpty)
    }

    @Test("A Pumping check-in answered long after it fell due ends the session X minutes before the tap")
    func lateAnswerCountsBackFromTheTap() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let session = try phone.log.startPumping(for: baby.id, on: .left).entry
        let checkIn = try #require(try phone.log.checkIns(in: phone.family.id).first)
        phone.clock.advance(by: .seconds(100 * 60))

        try phone.log.answer(.endedAgo(checkIn.endedAgo), toCheckInFor: checkIn.entryID, since: checkIn.since)

        let ended = try #require(try phone.log.entry(session.id)?.pumping?.timing.timer)
        #expect(ended.endedAt == utc(2026, 3, 10, 10, 20))
    }

    @Test("A Pumping session on Both checks in at its Timer limit, and 'ended X ago' ends the Both Side")
    func bothCheckIn() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let session = try phone.log.startPumping(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(10 * 60))
        try phone.log.switchPumping(session.id, to: .both)

        let checkIn = try #require(try phone.log.checkIns(in: phone.family.id).first)
        #expect(checkIn.entryID == session.id)
        #expect(checkIn.due == utc(2026, 3, 10, 9, 40))
        #expect(checkIn.breast == nil)

        phone.clock.advance(by: .seconds(60 * 60))
        try phone.log.answer(.endedAgo(checkIn.endedAgo), toCheckInFor: checkIn.entryID, since: checkIn.since)

        let ended = try #require(try phone.log.entry(session.id)?.pumping?.timing.timer)
        #expect(ended.sides.last == Side(breast: .both, start: utc(2026, 3, 10, 9, 10), end: utc(2026, 3, 10, 9, 50)))
        #expect(ended.endedAt == utc(2026, 3, 10, 9, 50))
    }

    @Test("'Ended X minutes ago' never ends a Pumping session before its running Side started")
    func endedAgoStopsAtTheRunningSide() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let session = try phone.log.startPumping(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(35 * 60))
        try phone.log.perform(.switchSide, on: session.id)
        phone.clock.advance(by: .seconds(6 * 60))
        let checkIn = try #require(try phone.log.checkIns(in: phone.family.id).first)

        try phone.log.answer(.endedAgo(checkIn.endedAgo), toCheckInFor: checkIn.entryID, since: checkIn.since)

        let ended = try #require(try phone.log.entry(session.id)?.pumping?.timing.timer)
        #expect(ended.endedAt == utc(2026, 3, 10, 9, 35))
        #expect(ended.sides.first == Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 35)))
    }

    @Test("Answering 'still going' keeps the timer running and that check-in does not come back")
    func stillGoingAnswer() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(50 * 60))
        let checkIn = try #require(try phone.log.checkIns(in: phone.family.id).first)

        try phone.log.answer(.stillGoing, toCheckInFor: checkIn.entryID, since: checkIn.since)
        phone.clock.advance(by: .seconds(60 * 60))

        #expect(try phone.log.checkIns(in: phone.family.id).isEmpty)
        #expect(try phone.log.entry(feed.id)?.breastfeed?.timing.timer?.state == .running(Side(breast: .left, start: utc(2026, 3, 10, 9))))
    }

    @Test("After 'still going', the next Side gets its own check-in")
    func stillGoingIsPerSide() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(50 * 60))
        let first = try #require(try phone.log.checkIns(in: phone.family.id).first)
        try phone.log.answer(.stillGoing, toCheckInFor: first.entryID, since: first.since)

        try phone.log.perform(.switchSide, on: feed.id)

        let next = try #require(try phone.log.checkIns(in: phone.family.id).first)
        #expect(next.breast == .right)
        #expect(next.due == utc(2026, 3, 10, 10, 35))
    }

    @Test("A check-in that fired and was cleared does not return on refresh or relaunch, while a new Side or timer still notifies")
    func clearedCheckInDoesNotReturnAfterRelaunch() throws {
        let suite = "checkin-schedule.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let phone = try Phone(now: utc(2026, 3, 10, 9).addingTimeInterval(0.427))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry

        var schedule = CheckInSchedule.load(from: defaults)
        let first = try phone.log.checkIns(in: phone.family.id)
        let initial = schedule.reconcile(checkIns: first, pendingIDs: [], deliveredIDs: [], authorized: true)
        #expect(initial.schedule == first)
        for checkIn in initial.schedule { schedule.markScheduled(checkIn) }
        schedule.save(to: defaults)

        phone.clock.advance(by: .seconds(50 * 60))
        var afterRelaunch = CheckInSchedule.load(from: defaults)
        let afterClear = afterRelaunch.reconcile(
            checkIns: try phone.log.checkIns(in: phone.family.id),
            pendingIDs: [],
            deliveredIDs: [],
            authorized: true
        )
        #expect(afterClear.schedule.isEmpty)

        try phone.log.perform(.switchSide, on: feed.id)
        let nextSide = try phone.log.checkIns(in: phone.family.id)
        let switched = afterRelaunch.reconcile(checkIns: nextSide, pendingIDs: [], deliveredIDs: [], authorized: true)
        #expect(switched.schedule == nextSide)
        for checkIn in switched.schedule { afterRelaunch.markScheduled(checkIn) }
        afterRelaunch.save(to: defaults)

        let sleep = try phone.log.startSleep(for: baby.id).entry
        let both = try phone.log.checkIns(in: phone.family.id)
        let withNewTimer = afterRelaunch.reconcile(checkIns: both, pendingIDs: [], deliveredIDs: [], authorized: true)
        #expect(withNewTimer.schedule.map(\.entryID) == [sleep.id])
    }

    @Test("Changing a Timer limit reschedules a pending check-in, and an unscheduled check-in still fires once")
    func changedLimitAndDeferredScheduling() throws {
        let suite = "checkin-schedule.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        _ = try phone.log.startBreastfeed(for: baby.id, on: .left)
        let initialCheckIns = try phone.log.checkIns(in: phone.family.id)

        var schedule = CheckInSchedule.load(from: defaults)
        let unauthorized = schedule.reconcile(checkIns: initialCheckIns, pendingIDs: [], deliveredIDs: [], authorized: false)
        #expect(unauthorized.schedule.isEmpty)
        #expect(schedule.recorded.isEmpty)

        let failedAttempt = schedule.reconcile(checkIns: initialCheckIns, pendingIDs: [], deliveredIDs: [], authorized: true)
        #expect(failedAttempt.schedule == initialCheckIns)

        phone.clock.advance(by: .seconds(50 * 60))
        let retry = schedule.reconcile(checkIns: initialCheckIns, pendingIDs: [], deliveredIDs: [], authorized: true)
        #expect(retry.schedule == initialCheckIns)
        for checkIn in retry.schedule { schedule.markScheduled(checkIn) }
        schedule.save(to: defaults)

        #expect(schedule.reconcile(checkIns: initialCheckIns, pendingIDs: [], deliveredIDs: [], authorized: true).schedule.isEmpty)

        try phone.log.updateFamily(phone.family.id) { $0.settings.timerLimits.side = .seconds(60 * 60) }
        let updated = try phone.log.checkIns(in: phone.family.id)
        let moved = schedule.reconcile(checkIns: updated, pendingIDs: [], deliveredIDs: [], authorized: true)
        #expect(moved.schedule == updated)
        for checkIn in moved.schedule { schedule.markScheduled(checkIn) }
        #expect(schedule.reconcile(checkIns: updated, pendingIDs: [], deliveredIDs: [], authorized: true).schedule.isEmpty)
    }

    @Test("Check-in records prune ended timers, survive unavailable-store clears for fired alerts, and capture already-delivered alerts")
    func pruningUnavailableClearAndDeliveredCapture() throws {
        let suite = "checkin-schedule.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        let sleep = try phone.log.startSleep(for: baby.id).entry
        let checkIns = try phone.log.checkIns(in: phone.family.id)
        let feedCheckIn = try #require(checkIns.first { $0.entryID == feed.id })
        let sleepCheckIn = try #require(checkIns.first { $0.entryID == sleep.id })

        var schedule = CheckInSchedule.load(from: defaults)
        let captured = schedule.reconcile(
            checkIns: checkIns,
            pendingIDs: [],
            deliveredIDs: [feedCheckIn.id],
            authorized: true
        )
        #expect(captured.schedule == [sleepCheckIn])
        schedule.markScheduled(sleepCheckIn)
        schedule.save(to: defaults)

        schedule.clearPending([sleepCheckIn.id])
        schedule.save(to: defaults)

        var recovered = CheckInSchedule.load(from: defaults)
        let afterRecovery = recovered.reconcile(checkIns: checkIns, pendingIDs: [], deliveredIDs: [], authorized: true)
        #expect(afterRecovery.schedule == [sleepCheckIn])
        recovered.markScheduled(sleepCheckIn)

        try phone.log.perform(.end, on: feed.id)
        try phone.log.perform(.end, on: sleep.id)
        let ended = recovered.reconcile(checkIns: [], pendingIDs: [sleepCheckIn.id], deliveredIDs: [feedCheckIn.id], authorized: true)
        #expect(ended.removePending == [sleepCheckIn.id])
        #expect(ended.removeDelivered == [feedCheckIn.id])
        #expect(recovered.recorded.isEmpty)
        recovered.save(to: defaults)
        #expect(defaults.object(forKey: CheckInSchedule.storageKey) == nil)
    }

    @Test("An answer to a check-in for a Side that already ended changes nothing")
    func staleAnswer() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(50 * 60))
        let checkIn = try #require(try phone.log.checkIns(in: phone.family.id).first)
        let switched = try phone.log.perform(.switchSide, on: feed.id)

        try phone.log.answer(.endedAgo(checkIn.endedAgo), toCheckInFor: checkIn.entryID, since: checkIn.since)

        #expect(try phone.log.entry(feed.id) == switched)
    }

    @Test("A Pumping session checks in 40 minutes after it started, across Sides")
    func pumpingCheckIn() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let session = try phone.log.startPumping(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(15 * 60))
        try phone.log.perform(.switchSide, on: session.id)

        let checkIn = try #require(try phone.log.checkIns(in: phone.family.id).first)
        #expect(checkIn.due == utc(2026, 3, 10, 9, 40))

        phone.clock.advance(by: .seconds(40 * 60))
        try phone.log.answer(.endedAgo(checkIn.endedAgo), toCheckInFor: checkIn.entryID, since: checkIn.since)
        let ended = try #require(try phone.log.entry(session.id)?.pumping?.timing.timer)
        #expect(ended.endedAt == utc(2026, 3, 10, 9, 35))
    }

    @Test("A Sleep checks in after 4 hours, and 'ended X ago' stops it 2 hours before the tap")
    func sleepCheckIn() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 20))
        let baby = try phone.addBaby()
        let sleep = try phone.log.startSleep(for: baby.id).entry
        phone.clock.advance(by: .seconds(5 * 60 * 60))

        let checkIn = try #require(try phone.log.checkIns(in: phone.family.id).first)
        #expect(checkIn.due == utc(2026, 3, 11, 0))
        #expect(checkIn.endedAgo == .seconds(2 * 60 * 60))
        try phone.log.answer(.endedAgo(checkIn.endedAgo), toCheckInFor: checkIn.entryID, since: checkIn.since)

        #expect(try phone.log.entry(sleep.id)?.sleep?.end == utc(2026, 3, 10, 23))
    }

    @Test("A changed Family limit moves the check-in, and no limit means no check-in")
    func familyChangesLimit() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        _ = try phone.log.startBreastfeed(for: baby.id, on: .left)

        try phone.log.updateFamily(phone.family.id) { $0.settings.timerLimits.side = .seconds(30 * 60) }
        #expect(try phone.log.checkIns(in: phone.family.id).first?.due == utc(2026, 3, 10, 9, 30))

        try phone.log.updateFamily(phone.family.id) { $0.settings.timerLimits.side = nil }
        #expect(try phone.log.checkIns(in: phone.family.id).isEmpty)
    }

    @Test("A timed Custom entry checks in only when its category sets a limit")
    func customCategoryLimit() {
        let tummyTime = CustomCategoryID()
        let start = utc(2026, 3, 10, 9)
        let entry = Entry(
            babyID: BabyID(),
            payload: .custom(CustomEntry(categoryID: tummyTime, timing: .timed(start: start, end: nil))),
            loggedBy: mum,
            lastEditedBy: mum,
            createdAt: start
        )

        #expect(CheckIn.pending(for: [entry]) { _ in nil }.isEmpty)
        let checkIns = CheckIn.pending(for: [entry]) { $0 == .custom(tummyTime) ? .seconds(20 * 60) : nil }
        #expect(checkIns.map(\.due) == [utc(2026, 3, 10, 9, 20)])
    }

    @Test("Check-ins go to the Member who started the timer")
    func onlyTheStarterIsAsked() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        _ = try phone.log.startBreastfeed(for: baby.id, on: .left)

        phone.log.currentMemberID = dad

        #expect(try phone.log.checkIns(in: phone.family.id).isEmpty)
    }

    @Test("Every running timer of every Baby has its own check-in, soonest first")
    func checkInsAcrossKindsAndBabies() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try phone.addBaby("Robin")
        let sparrow = try phone.addBaby("Sparrow")
        let sleep = try phone.log.startSleep(for: sparrow.id).entry
        let feed = try phone.log.startBreastfeed(for: robin.id, on: .left).entry
        let session = try phone.log.startPumping(for: robin.id, on: .right).entry

        let checkIns = try phone.log.checkIns(in: phone.family.id)

        #expect(checkIns.map(\.entryID) == [session.id, feed.id, sleep.id])
        #expect(checkIns.map(\.babyID) == [robin.id, robin.id, sparrow.id])
    }
}
