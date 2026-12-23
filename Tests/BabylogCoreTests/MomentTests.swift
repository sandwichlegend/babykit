import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Moments")
struct MomentTests {
    @Test("A Breastfeed logged as a Moment keeps its time and ordered Sides, and never runs")
    func breastfeedMoment() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()

        let entry = try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 20, 30), sides: [.left, .right]))), for: baby.id)

        let stored = try #require(try phone.log.entry(entry.id))
        #expect(stored.breastfeed?.timing == .moment(at: utc(2026, 3, 10, 20, 30), sides: [.left, .right]))
        #expect(stored.startedAt == utc(2026, 3, 10, 20, 30))
        #expect(!stored.payload.isRunning)
        #expect(stored.payload.timerKind == nil)
        #expect(try phone.log.runningEntries(for: baby.id).isEmpty)
        #expect(try phone.log.runningTimer(.side, for: baby.id) == nil)
    }

    @Test("A Pumping session logged as a Moment keeps a Both Side and its amounts")
    func pumpingMoment() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        let moment = PumpingSession(.moment(at: utc(2026, 3, 10, 20), sides: [.both]), amounts: [.left: Volume(milliliters: 60), .right: Volume(milliliters: 50)])

        let entry = try phone.log.log(.pumping(moment), for: baby.id)

        #expect(try phone.log.entry(entry.id)?.payload == .pumping(moment))
        #expect(try phone.log.runningEntries(for: baby.id).isEmpty)
    }

    @Test("A timed Custom category logs a Moment that never runs, and its timer still starts")
    func timedCustomMoment() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let bath = try phone.log.createCustomCategory(in: phone.family.id, name: "Bath", mode: .timed, timerLimit: .seconds(60))

        let entry = try phone.log.logCustomMoment(bath.id, for: baby.id, at: utc(2026, 3, 10, 8))

        #expect(entry.payload == .custom(CustomEntry(categoryID: bath.id, timing: .moment(at: utc(2026, 3, 10, 8)))))
        #expect(try phone.log.runningEntries(for: baby.id).isEmpty)
        let toggled = try phone.log.toggleTimer(.custom(bath.id), for: baby.id)
        guard case .started(let timer) = toggled else { Issue.record("expected the Bath timer to start"); return }
        #expect(timer.id != entry.id)
    }

    @Test("A Moment needs a Side and a time that isn't in the future")
    func momentValidation() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()

        #expect(throws: TimerError.noSides) {
            try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 8), sides: []))), for: baby.id)
        }
        #expect(throws: TimerError.inFuture) {
            try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 9, 1), sides: [.left]))), for: baby.id)
        }
    }

    @Test("A Moment has no timer: it can't be started, ended, or switched, and never gets a Timer limit check-in")
    func momentHasNoTimer() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.updateFamily(phone.family.id) {
            $0.settings.timerLimits.side = .seconds(60)
            $0.settings.timerLimits.pumping = .seconds(60)
        }
        let feed = Breastfeed(.moment(at: utc(2026, 3, 10, 9), sides: [.left]))
        let pumping = try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 9), sides: [.both]))), for: baby.id)
        let breastfeed = try phone.log.log(.breastfeed(feed), for: baby.id)

        phone.clock.advance(by: .seconds(3 * 3600))

        #expect(try phone.log.checkIns(in: phone.family.id).isEmpty)
        #expect(throws: TimerError.notATimer) { try phone.log.startTimer(.breastfeed(feed), for: baby.id) }
        #expect(throws: TimerError.notATimer) { try phone.log.perform(.end, on: breastfeed.id) }
        #expect(throws: TimerError.notATimer) { try phone.log.switchPumping(pumping.id, to: .left) }
    }

    @Test("A Moment shows in the 7-day log at its time and counts as the last Feed")
    func momentInLogAndGlance() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 19))), for: baby.id)
        let moment = try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 20, 30), sides: [.left, .right]))), for: baby.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 9, 7), sides: [.both]))), for: baby.id)

        let days = try phone.log.recentDays(for: baby.id, calendar: .utc)

        #expect(days.map(\.day) == [utc(2026, 3, 10), utc(2026, 3, 9)])
        #expect(days[0].entries.first?.id == moment.id)
        #expect(try phone.log.glance(for: baby.id).lastFeed?.id == moment.id)
    }

    @Test("The next Side after a Breastfeed Moment is its last Side")
    func nextSideAfterMoment() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(
            sides: [Side(breast: .left, start: utc(2026, 3, 10, 17), end: utc(2026, 3, 10, 17, 20))],
            endedAt: utc(2026, 3, 10, 17, 20)
        )), for: baby.id)

        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 20), sides: [.left, .right]))), for: baby.id)
        #expect(try phone.log.nextSide(for: baby.id) == .right)

        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 20, 30), sides: [.left]))), for: baby.id)
        #expect(try phone.log.nextSide(for: baby.id) == .left)
        #expect(try phone.log.glance(for: baby.id).nextSide == .left)
    }

    @Test("Turning a timed Breastfeed into a Moment keeps its start and its Sides in order, without times")
    func timedToMoment() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(5 * 60))
        try phone.log.perform(.end, on: feed.id)
        phone.clock.advance(by: .seconds(60))
        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.left))
        phone.clock.advance(by: .seconds(5 * 60))
        try phone.log.perform(.switchSide, on: feed.id)
        phone.clock.advance(by: .seconds(5 * 60))
        try phone.log.perform(.end, on: feed.id)

        let moment = try phone.log.updateEntry(feed.id) { entry in
            guard case .breastfeed(var breastfeed) = entry.payload else { return }
            breastfeed.timing = breastfeed.timing.asMoment
            entry.payload = .breastfeed(breastfeed)
        }

        #expect(moment.breastfeed?.timing == .moment(at: utc(2026, 3, 10, 9), sides: [.left, .right]))
        #expect(try phone.log.entry(feed.id) == moment)
    }

    @Test("Adding times to a Moment times its Sides one after another from its time, ending no later than now")
    func momentToTimed() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        let earlier = try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 20), sides: [.left, .both]))), for: baby.id)
        let justNow = try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 20, 55), sides: [.right, .left]))), for: baby.id)

        let pumping = try phone.log.updateEntry(earlier.id) { entry in
            guard case .pumping(var pumping) = entry.payload else { return }
            pumping.timing = pumping.timing.timed(sideLength: 10 * 60, now: phone.clock.now)
            entry.payload = .pumping(pumping)
        }
        let breastfeed = try phone.log.updateEntry(justNow.id) { entry in
            guard case .breastfeed(var breastfeed) = entry.payload else { return }
            breastfeed.timing = breastfeed.timing.timed(sideLength: 10 * 60, now: phone.clock.now)
            entry.payload = .breastfeed(breastfeed)
        }

        #expect(pumping.pumping?.timing == .timed(SideTimer(
            sides: [
                Side(breast: .left, start: utc(2026, 3, 10, 20), end: utc(2026, 3, 10, 20, 10)),
                Side(breast: .both, start: utc(2026, 3, 10, 20, 10), end: utc(2026, 3, 10, 20, 20)),
            ],
            endedAt: utc(2026, 3, 10, 20, 20)
        )))
        #expect(breastfeed.breastfeed?.timing == .timed(SideTimer(
            sides: [
                Side(breast: .right, start: utc(2026, 3, 10, 20, 40), end: utc(2026, 3, 10, 20, 50)),
                Side(breast: .left, start: utc(2026, 3, 10, 20, 50), end: utc(2026, 3, 10, 21)),
            ],
            endedAt: utc(2026, 3, 10, 21)
        )))
        #expect(try phone.log.runningEntries(for: baby.id).isEmpty)
    }

    @Test("A timed Custom Entry switches to a Moment at its start, and back with a length ending no later than now")
    func customSwitchesBothWays() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let timed = CustomTiming.timed(start: utc(2026, 3, 10, 8), end: utc(2026, 3, 10, 8, 20))

        #expect(timed.asMoment == .moment(at: utc(2026, 3, 10, 8)))
        #expect(timed.asMoment.timed(length: 30 * 60, now: phone.clock.now) == .timed(start: utc(2026, 3, 10, 8), end: utc(2026, 3, 10, 8, 30)))
        #expect(CustomTiming.moment(at: utc(2026, 3, 10, 8, 50)).timed(length: 30 * 60, now: phone.clock.now)
            == .timed(start: utc(2026, 3, 10, 8, 30), end: utc(2026, 3, 10, 9)))
    }
}
