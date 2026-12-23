import BabylogCore
import Foundation
import Testing

extension Entry {
    var pumping: PumpingSession? {
        if case .pumping(let pumping) = payload { pumping } else { nil }
    }

    var sleep: Sleep? {
        if case .sleep(let sleep) = payload { sleep } else { nil }
    }
}

@MainActor
@Suite("Pumping sessions")
struct PumpingSessionTests {
    @Test("A Pumping session tracks each breast as its own Side")
    func perBreastTimes() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let session = try phone.log.startPumping(for: baby.id, on: .right).entry

        phone.clock.advance(by: .seconds(12 * 60))
        try phone.log.perform(.switchSide, on: session.id)
        phone.clock.advance(by: .seconds(10 * 60))
        let ended = try phone.log.perform(.end, on: session.id)

        let pumping = try #require(ended.pumping?.timing.timer)
        #expect(pumping.sides == [
            Side(breast: .right, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 12)),
            Side(breast: .left, start: utc(2026, 3, 10, 9, 12), end: utc(2026, 3, 10, 9, 22)),
        ])
        #expect(pumping.endedAt == utc(2026, 3, 10, 9, 22))
        #expect(pumping.elapsed(on: .right, at: phone.clock.now) == 12 * 60)
        #expect(pumping.elapsed(on: .left, at: phone.clock.now) == 10 * 60)
    }

    @Test("A Pumping session can run on both breasts at once")
    func bothSide() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let session = try phone.log.startPumping(for: baby.id, on: .both).entry
        #expect(session.pumping?.timing.timer?.state == .running(Side(breast: .both, start: utc(2026, 3, 10, 9))))

        phone.clock.advance(by: .seconds(15 * 60))
        let ended = try phone.log.perform(.end, on: session.id)

        let pumping = try #require(ended.pumping?.timing.timer)
        #expect(pumping.sides == [Side(breast: .both, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 15))])
        #expect(pumping.elapsed(on: .both, at: phone.clock.now) == 15 * 60)
        #expect(pumping.elapsed(on: .left, at: phone.clock.now) == 0)
    }

    @Test("A Pumping session can go from one breast to both and back, but needs a named Side to leave Both")
    func mixedSession() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let session = try phone.log.startPumping(for: baby.id, on: .left).entry

        phone.clock.advance(by: .seconds(5 * 60))
        try phone.log.switchPumping(session.id, to: .both)
        phone.clock.advance(by: .seconds(10 * 60))
        #expect(throws: TimerError.noOtherSide) { try phone.log.perform(.switchSide, on: session.id) }
        try phone.log.switchPumping(session.id, to: .right)
        phone.clock.advance(by: .seconds(3 * 60))
        let ended = try phone.log.perform(.end, on: session.id)

        #expect(ended.pumping?.timing.timer?.sides == [
            Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 5)),
            Side(breast: .both, start: utc(2026, 3, 10, 9, 5), end: utc(2026, 3, 10, 9, 15)),
            Side(breast: .right, start: utc(2026, 3, 10, 9, 15), end: utc(2026, 3, 10, 9, 18)),
        ])
        #expect(throws: TimerError.alreadyEnded) { try phone.log.switchPumping(session.id, to: .both) }
    }

    @Test("Start or end Pumping starts a new session on the Side given")
    func toggleOnBoth() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()

        guard case .started(let session) = try phone.log.togglePumping(for: baby.id, on: .both) else {
            Issue.record("the first toggle should start a Pumping session")
            return
        }
        #expect(session.pumping?.timing.timer?.sides == [Side(breast: .both, start: utc(2026, 3, 10, 9))])
        #expect(try phone.log.togglePumping(for: baby.id, on: .both) == .ended(try #require(try phone.log.entry(session.id))))
    }

    @Test("Amounts per breast are optional and kept per breast")
    func amountsPerBreast() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let session = try phone.log.startPumping(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(15 * 60))
        let ended = try phone.log.perform(.end, on: session.id)
        #expect(ended.pumping?.amounts == [:])

        try phone.log.updateEntry(session.id) {
            guard case .pumping(var pumping) = $0.payload else { return }
            pumping.amounts[.left] = Volume(milliliters: 90)
            $0.payload = .pumping(pumping)
        }

        let stored = try #require(try phone.log.entry(session.id)?.pumping)
        #expect(stored.amounts == [.left: Volume(milliliters: 90)])
    }

    @Test("An amount entered in fl oz is stored in milliliters and reads back as entered")
    func amountInFluidOunces() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let session = try phone.log.startPumping(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(15 * 60))
        try phone.log.perform(.end, on: session.id)

        try phone.log.updateEntry(session.id) {
            guard case .pumping(var pumping) = $0.payload else { return }
            pumping.amounts[.left] = Volume(4, .fluidOunces)
            pumping.amounts[.right] = Volume(2.5, .fluidOunces)
            $0.payload = .pumping(pumping)
        }

        let stored = try #require(try phone.log.entry(session.id)?.pumping)
        let left = try #require(stored.amounts[.left])
        let right = try #require(stored.amounts[.right])
        #expect(abs(left.milliliters - 118.29411825) < 1e-9)
        #expect(abs(right.milliliters - 73.93382390625) < 1e-9)
        #expect(left.value(in: .fluidOunces) == 4)
        #expect(right.value(in: .fluidOunces) == 2.5)
        #expect(left.value(in: .milliliters) == 118)
    }

    @Test("A running Pumping session's start can be edited, and so can every time after it ends")
    func editTimes() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let session = try phone.log.startPumping(for: baby.id, on: .left).entry

        try phone.log.updateEntry(session.id) {
            $0.payload = .pumping(PumpingSession(sides: [Side(breast: .left, start: utc(2026, 3, 10, 8, 55))]))
        }
        phone.clock.advance(by: .seconds(10 * 60))
        try phone.log.perform(.end, on: session.id)
        let fixed = PumpingSession(
            sides: [Side(breast: .left, start: utc(2026, 3, 10, 8, 50), end: utc(2026, 3, 10, 9, 5))],
            amounts: [.left: Volume(milliliters: 60)],
            endedAt: utc(2026, 3, 10, 9, 5)
        )
        try phone.log.updateEntry(session.id) { $0.payload = .pumping(fixed) }

        #expect(try phone.log.entry(session.id)?.pumping == fixed)
    }

    @Test("Only one Pumping session runs per Baby, and it may overlap a Breastfeed")
    func oneRunningAndOverlap() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left)
        let session = try phone.log.startPumping(for: baby.id, on: .right)
        guard case .started = feed, case .started(let pumping) = session else {
            Issue.record("a Breastfeed and a Pumping session should run together")
            return
        }

        #expect(try phone.log.startPumping(for: baby.id, on: .left) == .alreadyRunning(pumping))
        #expect(try phone.log.runningEntries(for: baby.id).count == 2)
    }
}

@MainActor
@Suite("Sleep")
struct SleepTests {
    @Test("A Sleep runs from its start until it is stopped, with an optional location")
    func startAndStop() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 13))
        let baby = try phone.addBaby()
        let sleep = try phone.log.startSleep(for: baby.id, location: .stroller).entry
        #expect(sleep.payload.isRunning)

        phone.clock.advance(by: .seconds(90 * 60))
        let stopped = try phone.log.perform(.end, on: sleep.id)

        #expect(stopped.sleep == Sleep(start: utc(2026, 3, 10, 13), end: utc(2026, 3, 10, 14, 30), location: .stroller))
        #expect(try phone.log.runningEntries(for: baby.id).isEmpty)
    }

    @Test("A Sleep's start and end can be edited while it runs and after")
    func editTimes() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 13))
        let baby = try phone.addBaby()
        let sleep = try phone.log.startSleep(for: baby.id).entry

        try phone.log.updateEntry(sleep.id) { $0.payload = .sleep(Sleep(start: utc(2026, 3, 10, 12, 40))) }
        #expect(try phone.log.entry(sleep.id)?.sleep == Sleep(start: utc(2026, 3, 10, 12, 40)))

        phone.clock.advance(by: .seconds(60 * 60))
        try phone.log.perform(.end, on: sleep.id)
        try phone.log.updateEntry(sleep.id) {
            $0.payload = .sleep(Sleep(start: utc(2026, 3, 10, 12, 45), end: utc(2026, 3, 10, 13, 50), location: .crib))
        }
        #expect(try phone.log.entry(sleep.id)?.sleep == Sleep(start: utc(2026, 3, 10, 12, 45), end: utc(2026, 3, 10, 13, 50), location: .crib))

        #expect(throws: TimerError.endsBeforeStart) {
            try phone.log.updateEntry(sleep.id) {
                $0.payload = .sleep(Sleep(start: utc(2026, 3, 10, 12, 45), end: utc(2026, 3, 10, 12, 30)))
            }
        }
    }

    @Test("A Sleep has no Sides to switch")
    func noSides() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let sleep = try phone.log.startSleep(for: baby.id).entry

        #expect(throws: TimerError.hasNoSides) { try phone.log.perform(.switchSide, on: sleep.id) }
    }

    @Test("Only one Sleep runs per Baby, and it overlaps a Breastfeed and a Pumping session")
    func oneRunningAndOverlap() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        _ = try phone.log.startBreastfeed(for: baby.id, on: .left)
        _ = try phone.log.startPumping(for: baby.id, on: .right)
        let sleep = try phone.log.startSleep(for: baby.id)
        guard case .started(let running) = sleep else { Issue.record("Sleep should start alongside feeding"); return }

        #expect(try phone.log.startSleep(for: baby.id) == .alreadyRunning(running))
        #expect(try phone.log.runningEntries(for: baby.id).count == 3)
    }

    @Test(
        "A Sleep that starts from 19:00 up to 07:00 is night sleep, any other is a nap",
        arguments: [
            (6, 59, SleepPeriod.night),
            (7, 0, .nap),
            (13, 30, .nap),
            (18, 59, .nap),
            (19, 0, .night),
            (23, 30, .night),
            (2, 0, .night),
        ]
    )
    func napOrNight(hour: Int, minute: Int, period: SleepPeriod) {
        #expect(Sleep(start: utc(2026, 3, 10, hour, minute)).period(overnight: .default, in: .utc) == period)
    }
}

@MainActor
@Suite("Timed Custom entries")
struct TimedCustomEntryTests {
    @Test("One Timed entry runs per Custom category per Baby, and different categories overlap")
    func oneRunningPerCategory() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let tummyTime = CustomCategoryID()
        let bath = CustomCategoryID()
        let timed = { (category: CustomCategoryID) in
            EntryPayload.custom(CustomEntry(categoryID: category, timing: .timed(start: phone.clock.now, end: nil)))
        }

        let first = try phone.log.startTimer(timed(tummyTime), for: baby.id)
        let other = try phone.log.startTimer(timed(bath), for: baby.id)
        let second = try phone.log.startTimer(timed(tummyTime), for: baby.id)

        guard case .started(let running) = first, case .started = other else {
            Issue.record("each Custom category should start its own timer")
            return
        }
        #expect(second == .alreadyRunning(running))
    }

    @Test("A moment cannot be started as a timer")
    func momentIsNotATimer() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        #expect(throws: TimerError.notATimer) {
            try phone.log.startTimer(.custom(CustomEntry(categoryID: CustomCategoryID(), timing: .moment(at: phone.clock.now))), for: baby.id)
        }
    }
}
