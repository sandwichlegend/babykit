import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Continuing a Breastfeed or Pumping session after a break")
struct ContinueTimerTests {
    private let nine = utc(2026, 3, 10, 9)

    private func at(_ minute: Int, _ second: Int = 0) -> Date {
        nine + TimeInterval(minute * 60 + second)
    }

    /// A Breastfeed on Left from 9:00 to 9:10, ended.
    private func endedFeed(_ phone: Phone, _ baby: Baby) throws -> Entry {
        try phone.log.log(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: at(0), end: at(10))], endedAt: at(10))), for: baby.id)
    }

    /// A Pumping session on Both from 9:00 to 9:10, ended.
    private func endedPumping(_ phone: Phone, _ baby: Baby) throws -> Entry {
        try phone.log.log(.pumping(PumpingSession(sides: [Side(breast: .both, start: at(0), end: at(10))], endedAt: at(10))), for: baby.id)
    }

    @Test("Continuing an ended Breastfeed reopens it with a new running Side, on the same or the other Side")
    func continueBreastfeed() throws {
        let phone = try Phone(now: at(15))
        let baby = try phone.addBaby()
        let feed = try endedFeed(phone, baby)

        let start = try phone.log.continueTimer(feed.id, on: .breastfeed(.left))

        guard case .started(let continued) = start else { Issue.record("expected a started Breastfeed"); return }
        let timer = try #require(try phone.log.entry(feed.id)?.breastfeed?.timing.timer)
        #expect(continued.id == feed.id)
        #expect(timer.endedAt == nil)
        #expect(timer.sides == [Side(breast: .left, start: at(0), end: at(10)), Side(breast: .left, start: at(15), continued: true)])
        #expect(timer.hasContinued)

        phone.clock.advance(by: .seconds(5 * 60))
        try phone.log.perform(.end, on: feed.id)
        phone.clock.advance(by: .seconds(60))
        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.right))

        let again = try #require(try phone.log.entry(feed.id)?.breastfeed?.timing.timer)
        #expect(again.sides.map(\.breast) == [.left, .left, .right])
        #expect(again.sides.last == Side(breast: .right, start: at(21), continued: true))
    }

    @Test("Continuing an ended Pumping session works on Both, Left, or Right")
    func continuePumping() throws {
        for breast in PumpingBreast.allCases {
            let phone = try Phone(now: at(12))
            let baby = try phone.addBaby()
            let session = try endedPumping(phone, baby)

            _ = try phone.log.continueTimer(session.id, on: .pumping(breast))

            let timer = try #require(try phone.log.entry(session.id)?.pumping?.timing.timer)
            #expect(timer.endedAt == nil)
            #expect(timer.sides.last == Side(breast: breast, start: at(12), continued: true))
        }
    }

    @Test("Total leaves out the break, in the timer and in its running reading")
    func totalExcludesTheBreak() throws {
        let phone = try Phone(now: at(25))
        let baby = try phone.addBaby()
        let feed = try endedFeed(phone, baby)
        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.right))
        phone.clock.advance(by: .seconds(5 * 60))

        let entry = try #require(try phone.log.entry(feed.id))
        let timer = try #require(entry.breastfeed?.timing.timer)
        #expect(timer.elapsed(at: phone.clock.now) == 15 * 60)
        #expect(timer.elapsed(on: .left, at: phone.clock.now) == 10 * 60)
        #expect(timer.elapsed(on: .right, at: phone.clock.now) == 5 * 60)

        let reading = try #require(TimerReading(entry.payload))
        #expect(reading.finished == 10 * 60)
        #expect(reading.totalStart == at(25) - 10 * 60)
        #expect(reading.right == TimerReading.SideTime(finished: 0, runningStart: at(25)))
    }

    @Test("Data tab durations leave out the break")
    func dataTabExcludesTheBreak() throws {
        let phone = try Phone(now: at(20))
        let baby = try phone.addBaby()
        let feed = try endedFeed(phone, baby)
        let session = try endedPumping(phone, baby)
        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.right))
        _ = try phone.log.continueTimer(session.id, on: .pumping(.left))
        phone.clock.advance(by: .seconds(5 * 60))
        try phone.log.perform(.end, on: feed.id)
        try phone.log.perform(.end, on: session.id)
        phone.clock.advance(by: .seconds(60 * 60))

        let summary = try phone.log.last24Hours(for: baby.id)
        #expect(summary.breastfeedTime == [Breast.left: minutes(10), Breast.right: minutes(5)])
        #expect(summary.breastfeedTotal == minutes(15))

        let charts = try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc)
        #expect(charts.breastfeed?.points.last?.total == minutes(15))
        #expect(charts.pumping?.points.last?.total == minutes(15))

        let events = try phone.log.dailyPatterns(for: baby.id, calendar: .utc).days[6].events
        let details = events.map(\.detail)
        let feedDetail = PatternDetail.breastfeed(duration: minutes(15), left: minutes(10), right: minutes(5), sides: [.left, .right])
        let pumpingDetail = PatternDetail.pumping(duration: minutes(15), amount: nil, sides: [.both, .left])
        #expect(details.contains(feedDetail))
        #expect(details.contains(pumpingDetail))
    }

    @Test("A continued Side can't start before the last Side ended")
    func sidesCannotOverlap() throws {
        let phone = try Phone(now: at(15))
        let baby = try phone.addBaby()
        let feed = try endedFeed(phone, baby)

        #expect(throws: TimerError.sidesOverlap) {
            try phone.log.continueTimer(feed.id, on: .breastfeed(.right), at: at(9))
        }
        #expect(try phone.log.entry(feed.id) == feed)

        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.right), at: at(10))
        let continued = try #require(try phone.log.entry(feed.id))
        #expect(continued.breastfeed?.timing.timer?.sides.last == Side(breast: .right, start: at(10), continued: true))
        #expect(continued.payload.isContinuedSideTimer)
    }

    @Test("Ordinary Side switches are distinguished from Continue even with a zero-second break")
    func ordinarySwitchVsContinue() throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry

        phone.clock.advance(by: .seconds(5 * 60))
        let switched = try phone.log.switchSide(feed.id, to: .breastfeed(.right))
        #expect(!switched.payload.isContinuedSideTimer)
        #expect(switched.breastfeed?.timing.timer?.hasContinued == false)

        phone.clock.advance(by: .seconds(5 * 60))
        try phone.log.perform(.end, on: feed.id)
        let continued = try phone.log.continueTimer(feed.id, on: .breastfeed(.left)).entry
        #expect(continued.payload.isContinuedSideTimer)
        #expect(continued.breastfeed?.timing.timer?.hasContinued == true)
    }

    @Test("A Moment, a running timer, or a mismatched Side can't be continued")
    func refusals() throws {
        let phone = try Phone(now: at(15))
        let baby = try phone.addBaby()
        let moment = try phone.log.log(.breastfeed(Breastfeed(.moment(at: at(0), sides: [.left]))), for: baby.id)
        let pumpingMoment = try phone.log.log(.pumping(PumpingSession(.moment(at: at(1), sides: [.both]))), for: baby.id)

        #expect(throws: TimerError.notATimer) { try phone.log.continueTimer(moment.id, on: .breastfeed(.left)) }
        #expect(throws: TimerError.notATimer) { try phone.log.continueTimer(pumpingMoment.id, on: .pumping(.left)) }

        let feed = try endedFeed(phone, baby)
        #expect(throws: TimerError.hasNoSides) { try phone.log.continueTimer(feed.id, on: .pumping(.left)) }

        let running = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        #expect(throws: TimerError.notEnded) { try phone.log.continueTimer(running.id, on: .breastfeed(.right)) }
    }

    @Test("While a timer of the same kind runs, continuing leaves the ended one alone and hands back the running one")
    func alreadyRunning() throws {
        let phone = try Phone(now: at(15))
        let baby = try phone.addBaby()
        let feed = try endedFeed(phone, baby)
        let running = try phone.log.startBreastfeed(for: baby.id, on: .right).entry

        let start = try phone.log.continueTimer(feed.id, on: .breastfeed(.left))

        #expect(start == .alreadyRunning(running))
        #expect(try phone.log.entry(feed.id) == feed)
    }

    @Test("Any Member's feed can be continued, and it stays credited to the Member who logged it")
    func anyMember() throws {
        let phone = try Phone(now: at(15))
        let baby = try phone.addBaby()
        let feed = try endedFeed(phone, baby)
        phone.log.currentMemberID = dad

        #expect(try phone.log.continuableEntry(.breastfeed, for: baby.id)?.id == feed.id)
        let continued = try phone.log.continueTimer(feed.id, on: .breastfeed(.right)).entry

        #expect(continued.loggedBy == mum)
        #expect(continued.lastEditedBy == dad)
        #expect(continued.payload.isRunning)
    }

    @Test("A Quick action offers the last ended feed up to 30 minutes after it ended, not a second later")
    func windowBoundary() throws {
        let phone = try Phone(now: at(10))
        let baby = try phone.addBaby()
        let feed = try endedFeed(phone, baby)
        let session = try endedPumping(phone, baby)

        phone.clock.advance(by: .seconds(29 * 60 + 59))
        #expect(try phone.log.continuableEntry(.breastfeed, for: baby.id)?.id == feed.id)
        phone.clock.advance(by: .seconds(1))
        #expect(try phone.log.continuableEntry(.breastfeed, for: baby.id)?.id == feed.id)
        #expect(try phone.log.continuableEntry(.pumping, for: baby.id)?.id == session.id)
        phone.clock.advance(by: .seconds(1))
        #expect(try phone.log.continuableEntry(.breastfeed, for: baby.id) == nil)
        #expect(try phone.log.continuableEntry(.pumping, for: baby.id) == nil)
    }

    @Test("Nothing is offered when the newest feed is a Moment, a timer of the kind runs, or the Quick action has no Sides")
    func nothingToOffer() throws {
        let phone = try Phone(now: at(15))
        let baby = try phone.addBaby()
        _ = try endedFeed(phone, baby)
        _ = try endedPumping(phone, baby)

        #expect(try phone.log.continuableEntry(.sleep, for: baby.id) == nil)
        #expect(try phone.log.continuableEntry(.bottle, for: baby.id) == nil)

        try phone.log.log(.breastfeed(Breastfeed(.moment(at: at(12), sides: [.right]))), for: baby.id)
        #expect(try phone.log.continuableEntry(.breastfeed, for: baby.id) == nil)

        _ = try phone.log.startPumping(for: baby.id, on: .left)
        #expect(try phone.log.continuableEntry(.pumping, for: baby.id) == nil)
    }

    @Test("Continuing brings back the running timer and its check-in, timed from the continued Side")
    func restartsRunningAndCheckIns() throws {
        let phone = try Phone(now: at(15))
        let baby = try phone.addBaby()
        let feed = try endedFeed(phone, baby)
        let session = try endedPumping(phone, baby)
        try phone.log.updateEntry(session.id) { $0.checkInDismissedFor = at(0) }
        #expect(try phone.log.runningEntries(for: baby.id).isEmpty)
        #expect(try phone.log.checkIns(in: phone.family.id).isEmpty)

        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.right))
        _ = try phone.log.continueTimer(session.id, on: .pumping(.both))

        #expect(Set(try phone.log.runningEntries(for: baby.id).map(\.id)) == [feed.id, session.id])
        let checkIns = try phone.log.checkIns(in: phone.family.id)
        #expect(checkIns.map(\.entryID) == [session.id, feed.id])
        #expect(checkIns.map(\.since) == [at(15), at(15)])
        #expect(checkIns.first { $0.entryID == feed.id }?.breast == .right)
        #expect(try phone.log.entry(session.id)?.checkInDismissedFor == nil)
    }

    @Test("When another Member continues a feed, its check-in still goes to the Member who logged it")
    func checkInsAfterAnotherMemberContinues() throws {
        let phone = try Phone(now: at(15))
        let baby = try phone.addBaby()
        let feed = try endedFeed(phone, baby)
        phone.log.currentMemberID = dad
        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.left))

        #expect(try phone.log.checkIns(in: phone.family.id).isEmpty)
        phone.log.currentMemberID = mum
        #expect(try phone.log.checkIns(in: phone.family.id).map(\.entryID) == [feed.id])
    }

    @Test("A Pumping session's check-in still counts across Sides switched with no break")
    func pumpingCheckInAcrossSides() throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        let session = try phone.log.startPumping(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(10 * 60))
        try phone.log.switchPumping(session.id, to: .right)

        #expect(try phone.log.checkIns(in: phone.family.id).first?.since == at(0))
    }

    @Test("A tap, long-press, or Side button asks to continue; a Moment, a Side switch, or no ended feed doesn't")
    func continuePrompt() throws {
        let phone = try Phone(now: at(15))
        let baby = try phone.addBaby()
        let feed = try endedFeed(phone, baby)
        let session = try endedPumping(phone, baby)
        let timers = LoggingStyle()
        var moments = LoggingStyle()
        moments[.breastfeed] = .moment

        let tap = QuickLog.openEditor
        #expect(tap.continuePrompt(for: feed) == ContinuePrompt(ended: feed, side: nil, new: tap))

        let longPress = try phone.log.longPress(.breastfeed, style: timers, for: baby.id)
        #expect(longPress.continuePrompt(for: feed) == ContinuePrompt(ended: feed, side: .breastfeed(.right), new: longPress))

        let left = QuickSide.breastfeed(.left).tap(running: nil, style: timers, at: phone.clock.now)
        #expect(left.continuePrompt(for: feed) == ContinuePrompt(ended: feed, side: .breastfeed(.left), new: left))

        let both = QuickSide.pumping(.both).tap(running: nil, style: timers, at: phone.clock.now)
        #expect(both.continuePrompt(for: session) == ContinuePrompt(ended: session, side: .pumping(.both), new: both))

        #expect(left.continuePrompt(for: nil) == nil)
        #expect(left.continuePrompt(for: session) == nil)
        #expect(try phone.log.longPress(.breastfeed, style: moments, for: baby.id).continuePrompt(for: feed) == nil)
        #expect(QuickLog.switchSide(feed.id, to: .breastfeed(.right)).continuePrompt(for: feed) == nil)
    }

    @Test("Continuing an ended Sleep or timed Custom entry reopens it and brings back running state and check-ins")
    func continueSleepAndCustom() throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        let sleep = try phone.log.startSleep(for: baby.id, location: .crib).entry
        let tummy = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed, timerLimit: .seconds(15 * 60))
        let custom = try phone.log.startTimer(.custom(CustomEntry(categoryID: tummy.id, timing: .timed(start: at(0), end: nil), value: 1)), for: baby.id).entry

        phone.clock.advance(by: .seconds(minutes(10)))
        try phone.log.perform(.end, on: sleep.id)
        try phone.log.perform(.end, on: custom.id)
        #expect(try phone.log.runningEntries(for: baby.id).isEmpty)

        phone.clock.advance(by: .seconds(minutes(5)))
        let reopenedSleep = try phone.log.continueTimer(sleep.id).entry
        let reopenedCustom = try phone.log.continueTimer(custom.id).entry

        #expect(reopenedSleep.payload == .sleep(Sleep(start: at(0), end: nil, location: .crib)))
        #expect(reopenedCustom.payload == .custom(CustomEntry(categoryID: tummy.id, timing: .timed(start: at(0), end: nil), value: 1)))
        #expect(Set(try phone.log.runningEntries(for: baby.id).map(\.id)) == [sleep.id, custom.id])
        #expect(Set(try phone.log.checkIns(in: phone.family.id).map(\.entryID)) == [sleep.id, custom.id])

        #expect(throws: TimerError.notEnded) {
            _ = try phone.log.continueTimer(sleep.id)
        }
        let moment = try phone.log.log(.custom(CustomEntry(categoryID: tummy.id, timing: .moment(at: at(15)))), for: baby.id)
        #expect(throws: TimerError.notATimer) {
            _ = try phone.log.continueTimer(moment.id)
        }
    }

    @Test("Continuing an ended Sleep refuses when another Sleep already runs")
    func continueSleepConflict() throws {
        let phone = try Phone(now: at(15))
        let baby = try phone.addBaby()
        let first = try phone.log.log(.sleep(Sleep(start: at(0), end: at(10))), for: baby.id)
        let second = try phone.log.startSleep(for: baby.id, at: at(15)).entry

        let outcome = try phone.log.continueTimer(first.id)
        #expect(outcome == .alreadyRunning(second))
        #expect(try phone.log.entry(first.id)?.payload.isRunning == false)
    }
}

private func minutes(_ count: Double) -> TimeInterval { count * 60 }
