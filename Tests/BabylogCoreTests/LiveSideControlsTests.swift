import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Live Side controls in the editor")
struct LiveSideControlsTests {
    typealias SideTime = TimerReading.SideTime

    private func minutes(_ count: Int) -> Duration { .seconds(count * 60) }

    private func reading(_ phone: Phone, _ id: EntryID) throws -> TimerReading {
        let entry = try #require(try phone.log.entry(id))
        return try #require(TimerReading(entry.payload))
    }

    @Test("There is no last started Side before the first Breastfeed")
    func noLastStartedSide() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        #expect(try phone.log.lastStartedSide(for: baby.id) == nil)
    }

    @Test("The last started Side is the first Side of the newest finished Breastfeed")
    func lastStartedIsFirstSide() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let start = utc(2026, 3, 10, 8)
        try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .right, start: start, end: start + 5 * 60),
            Side(breast: .left, start: start + 5 * 60, end: start + 15 * 60),
        ], endedAt: start + 15 * 60)), for: baby.id)

        #expect(try phone.log.lastStartedSide(for: baby.id) == .right)
    }

    @Test("A Moment counts, and a running Breastfeed does not")
    func momentCountsRunningDoesNot() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 8), sides: [.left, .right]))), for: baby.id)
        _ = try phone.log.startBreastfeed(for: baby.id, on: .right)

        #expect(try phone.log.lastStartedSide(for: baby.id) == .left)
    }

    @Test("Excluding an Entry skips it when finding the previous started Side")
    func lastStartedExcludesCurrentEntry() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 8), sides: [.right]))), for: baby.id)
        let latest = try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 10, 8, 30), end: utc(2026, 3, 10, 8, 45)),
        ], endedAt: utc(2026, 3, 10, 8, 45))), for: baby.id)

        #expect(try phone.log.lastStartedSide(for: baby.id, excluding: latest.id) == .right)
    }

    @Test("Starting, switching, pausing, and continuing a Breastfeed shows each Side's own time")
    func breastfeedSideTimes() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry

        phone.clock.advance(by: minutes(4))
        try phone.log.switchSide(feed.id, to: .breastfeed(.right))
        var shown = try reading(phone, feed.id)
        #expect(shown.left == SideTime(finished: 4 * 60, runningStart: nil))
        #expect(shown.right == SideTime(finished: 0, runningStart: phone.clock.now))
        #expect(shown.total.totalStart == utc(2026, 3, 10, 9))

        phone.clock.advance(by: minutes(6))
        try phone.log.perform(.end, on: feed.id)
        let paused = try #require(try phone.log.entry(feed.id))
        #expect(TimerReading(paused.payload) == nil)
        let stopped = try #require(TimerReading.ended(paused.payload))
        #expect(stopped.isEnded)
        #expect(stopped.left == SideTime(finished: 4 * 60, runningStart: nil))
        #expect(stopped.right == SideTime(finished: 6 * 60, runningStart: nil))
        #expect(stopped.total == SideTime(finished: 10 * 60, runningStart: nil))

        phone.clock.advance(by: minutes(2))
        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.left))
        shown = try reading(phone, feed.id)
        #expect(shown.left == SideTime(finished: 4 * 60, runningStart: phone.clock.now))
        #expect(shown.left.totalStart == phone.clock.now - 4 * 60)
        #expect(shown.total.totalStart == phone.clock.now - 10 * 60)

        try phone.log.perform(.end, on: feed.id)
        let ended = try #require(try phone.log.entry(feed.id))
        #expect(TimerReading(ended.payload) == nil)
    }

    @Test("Pumping on Both keeps its own time apart from Left and Right")
    func pumpingBothSideTime() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let session = try phone.log.startPumping(for: baby.id, on: .left).entry

        phone.clock.advance(by: minutes(3))
        try phone.log.switchSide(session.id, to: .pumping(.both))
        phone.clock.advance(by: minutes(5))
        let shown = try reading(phone, session.id)

        #expect(shown.left == SideTime(finished: 3 * 60, runningStart: nil))
        #expect(shown.right == SideTime(finished: 0, runningStart: nil))
        #expect(shown.both == SideTime(finished: 0, runningStart: utc(2026, 3, 10, 9) + 3 * 60))
        #expect(shown.sideTime(for: .both).isRunning)
    }
}
