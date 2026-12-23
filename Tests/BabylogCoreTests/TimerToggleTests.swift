import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Toggling a timer from a widget or Shortcuts action")
struct TimerToggleTests {
    @Test("Toggling Sleep starts it when none runs, then ends it")
    func sleepStartsThenEnds() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 13))
        let baby = try phone.addBaby()

        let started = try phone.log.toggleTimer(.sleep, for: baby.id)
        phone.clock.advance(by: .seconds(45 * 60))
        let ended = try phone.log.toggleTimer(.sleep, for: baby.id)

        guard case .started(let start) = started, case .ended(let end) = ended else {
            Issue.record("Expected a start then an end, got \(started) and \(ended)")
            return
        }
        #expect(end.id == start.id)
        #expect(end.sleep == Sleep(start: utc(2026, 3, 10, 13), end: utc(2026, 3, 10, 13, 45)))
        #expect(try phone.log.runningEntries(for: baby.id).isEmpty)
    }

    @Test("Toggling a Breastfeed with no Side starts on the suggested next Side")
    func breastfeedStartsOnNextSide() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.startSide(.left, for: baby.id)
        phone.clock.advance(by: .seconds(600))
        try phone.log.endTimer(.side, for: baby.id)
        phone.clock.set(utc(2026, 3, 10, 12))

        let toggled = try phone.log.toggleTimer(.side, for: baby.id)

        guard case .started(let entry) = toggled else {
            Issue.record("Expected a start, got \(toggled)")
            return
        }
        #expect(entry.breastfeed?.timing.timer?.sides == [Side(breast: .right, start: utc(2026, 3, 10, 12))])
    }

    @Test("Toggling a Breastfeed with a Side starts on that Side")
    func breastfeedStartsOnChosenSide() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()

        let toggled = try phone.log.toggleTimer(.side, for: baby.id, on: .right)

        guard case .started(let entry) = toggled else {
            Issue.record("Expected a start, got \(toggled)")
            return
        }
        #expect(entry.breastfeed?.timing.timer?.sides == [Side(breast: .right, start: utc(2026, 3, 10, 9))])
    }

    @Test("Toggling a running Breastfeed ends it, even when a Side is named")
    func breastfeedEndsWhenRunning() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startSide(.left, for: baby.id)
        phone.clock.advance(by: .seconds(600))

        let toggled = try phone.log.toggleTimer(.side, for: baby.id, on: .right)

        guard case .ended(let entry) = toggled else {
            Issue.record("Expected an end, got \(toggled)")
            return
        }
        #expect(entry.id == feed.id)
        #expect(entry.breastfeed == Breastfeed(
            sides: [Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 10))],
            endedAt: utc(2026, 3, 10, 9, 10)
        ))
    }

    @Test("Toggling Pumping on a breast starts the session on that breast")
    func pumpingStartsOnRequestedBreast() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()

        guard case .started(let session) = try phone.log.toggleTimer(.pumping, for: baby.id, on: .right) else {
            Issue.record("Expected a Pumping session to start")
            return
        }

        #expect(session.pumping?.timing.timer?.sides.map(\.breast) == [.right])
    }

    @Test("Toggling one Baby's Sleep leaves another Baby's Sleep running")
    func otherBabyUntouched() throws {
        let phone = try Phone()
        let robin = try phone.addBaby("Robin")
        let sam = try phone.addBaby("Sam")
        _ = try phone.log.startSleep(for: sam.id)

        let toggled = try phone.log.toggleTimer(.sleep, for: robin.id)

        guard case .started = toggled else {
            Issue.record("Expected Robin's Sleep to start, got \(toggled)")
            return
        }
        #expect(try phone.log.runningTimer(.sleep, for: sam.id) != nil)
        #expect(try phone.log.runningTimer(.sleep, for: robin.id) != nil)
    }

    @Test("Toggling a timed Custom category starts its timer, then ends it")
    func timedCustomCategory() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let tummyTime = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)

        let started = try phone.log.toggleTimer(.custom(tummyTime.id), for: baby.id)
        phone.clock.advance(by: .seconds(300))
        let ended = try phone.log.toggleTimer(.custom(tummyTime.id), for: baby.id)

        guard case .started = started, case .ended(let entry) = ended else {
            Issue.record("Expected a start then an end, got \(started) and \(ended)")
            return
        }
        #expect(entry.payload == .custom(CustomEntry(
            categoryID: tummyTime.id,
            timing: .timed(start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 5))
        )))
    }

    @Test("A moment Custom category has no timer to toggle")
    func momentCategoryIsNotATimer() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let solids = try phone.log.createCustomCategory(in: phone.family.id, name: "Solids", mode: .moment)

        #expect(throws: TimerError.notATimer) {
            try phone.log.toggleTimer(.custom(solids.id), for: baby.id)
        }
        #expect(try phone.log.entries(for: baby.id).isEmpty)
    }
}
