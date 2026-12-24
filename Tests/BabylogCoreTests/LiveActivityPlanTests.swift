import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Keeping a Live Activity in step with its Timed entry")
struct LiveActivityPlanTests {
    private let nine = utc(2026, 3, 10, 9)

    private func at(_ minute: Int, _ second: Int = 0) -> Date {
        nine + TimeInterval(minute * 60 + second)
    }

    private func startFeed(_ phone: Phone, _ baby: Baby) throws -> Entry {
        guard case .started(let feed) = try phone.log.startBreastfeed(for: baby.id, on: .left) else {
            throw TimerError.notATimer
        }
        return feed
    }

    /// The directive for an activity in `phase` showing `state`, against the phone's store as it is now.
    private func directive(
        _ phone: Phone,
        _ id: EntryID,
        _ phase: LiveActivitySnapshot.Phase,
        showing state: TimerReading,
        staleDate: Date? = nil
    ) throws -> LiveActivityDirective {
        var running: [Entry] = []
        for baby in try phone.log.babies(in: phone.family.id) {
            running += try phone.log.runningEntries(for: baby.id)
        }
        return LiveActivityPlan.directive(
            for: LiveActivitySnapshot(phase: phase, state: state, staleDate: staleDate),
            entry: try phone.log.entry(id),
            running: running,
            stoppedControlsUntil: phone.log.stoppedTimerExpiry(for: id),
            now: phone.clock.now
        )
    }

    private func reading(_ phone: Phone, _ id: EntryID) throws -> TimerReading {
        let entry = try #require(try phone.log.entry(id))
        return try #require(TimerReading(entry.payload))
    }

    private func endedReading(_ phone: Phone, _ id: EntryID) throws -> TimerReading {
        let entry = try #require(try phone.log.entry(id))
        return try #require(TimerReading.ended(entry.payload))
    }

    @Test("Ended Live Activities go after 5 minutes, while Continue stays offered for 30")
    func delays() {
        #expect(LiveActivityPlan.dismissalDelay == .seconds(5 * 60))
        #expect(BabyLog.continueWindow == .seconds(30 * 60))
    }

    @Test("Editing a running category updates its Live Activity without restarting the timer")
    func categoryAppearanceChanges() throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        let bath = try phone.log.createCustomCategory(in: phone.family.id, name: "Bath", mode: .timed)
        let entry = try phone.log.log(.custom(bath.newEntry(at: at(0))), for: baby.id)
        let original = try reading(phone, entry.id)
        let updated = try phone.log.updateCustomCategory(bath.id) {
            $0.iconSymbol = "bathtub"
            $0.colorName = "blue"
        }
        var expected = original
        expected.categoryAppearance = .init(updated)
        let change = LiveActivityPlan.directive(
            for: LiveActivitySnapshot(phase: .active, state: original),
            entry: entry, running: [entry], categoryAppearance: .init(updated), stoppedControlsUntil: nil, now: at(1)
        )
        #expect(change == .update(expected))
    }

    @Test("A running entry keeps an up-to-date activity and updates one showing an older reading", arguments: [
        LiveActivitySnapshot.Phase.active, .stale, .pending,
    ])
    func runningEntry(phase: LiveActivitySnapshot.Phase) throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        let feed = try startFeed(phone, baby)
        let started = try reading(phone, feed.id)

        #expect(try directive(phone, feed.id, phase, showing: started) == .keep)
        #expect(try directive(phone, feed.id, phase, showing: started, staleDate: at(5)) == .update(started, staleDate: nil))

        phone.clock.advance(by: .seconds(60))
        _ = try phone.log.switchSide(feed.id, to: .breastfeed(.right))
        let switched = try reading(phone, feed.id)
        #expect(try directive(phone, feed.id, phase, showing: started) == .update(switched, staleDate: nil))
    }

    @Test("A paused Breastfeed keeps its Live Activity active with a 5-minute staleDate so Continue buttons stay tappable", arguments: [
        LiveActivitySnapshot.Phase.active, .stale, .pending,
    ])
    func justPausedBreastfeed(phase: LiveActivitySnapshot.Phase) throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        let feed = try startFeed(phone, baby)
        let started = try reading(phone, feed.id)
        phone.clock.advance(by: .seconds(10 * 60))
        try phone.log.perform(.end, on: feed.id)
        phone.clock.advance(by: .seconds(4 * 60 + 59))

        let final = try endedReading(phone, feed.id)
        #expect(final.isEnded)
        #expect(try directive(phone, feed.id, phase, showing: started) == .update(final, staleDate: at(15)))
        #expect(try directive(phone, feed.id, phase, showing: final, staleDate: at(15)) == .keep)

        phone.clock.advance(by: .seconds(1))
        #expect(try directive(phone, feed.id, phase, showing: final, staleDate: at(15)) == .dismiss)
    }

    @Test("Dismissing a stopped Breastfeed in the app dismisses its Live Activity immediately")
    func dismissedStoppedBreastfeed() throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        let feed = try startFeed(phone, baby)
        phone.clock.advance(by: .seconds(10 * 60))
        try phone.log.perform(.end, on: feed.id)
        let final = try endedReading(phone, feed.id)

        phone.log.dismissStoppedTimer(feed.id)
        #expect(try directive(phone, feed.id, .active, showing: final, staleDate: at(15)) == .dismiss)
        #expect(try directive(phone, feed.id, .ended, showing: final) == .dismiss)
    }

    @Test("An ended Sleep keeps the passive 5-minute ended Live Activity", arguments: [
        LiveActivitySnapshot.Phase.active, .stale, .pending,
    ])
    func endedSleep(phase: LiveActivitySnapshot.Phase) throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        guard case .started(let sleep) = try phone.log.startSleep(for: baby.id) else {
            Issue.record("No Sleep started")
            return
        }
        let started = try reading(phone, sleep.id)
        phone.clock.advance(by: .seconds(10 * 60))
        try phone.log.perform(.end, on: sleep.id)
        let final = try endedReading(phone, sleep.id)

        phone.clock.advance(by: .seconds(4 * 60))
        #expect(try directive(phone, sleep.id, phase, showing: started) == .end(final, dismissAt: at(15)))
        #expect(try directive(phone, sleep.id, .ended, showing: final) == .keep)

        phone.clock.advance(by: .seconds(60))
        #expect(try directive(phone, sleep.id, .ended, showing: final) == .dismiss)
    }

    @Test("A deleted entry's activity goes at once, ended or not")
    func deleted() throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        let feed = try startFeed(phone, baby)
        let started = try reading(phone, feed.id)
        phone.clock.advance(by: .seconds(10 * 60))
        try phone.log.perform(.end, on: feed.id)
        let final = try endedReading(phone, feed.id)
        phone.clock.advance(by: .seconds(60))
        try phone.log.deleteEntry(feed.id)

        #expect(try directive(phone, feed.id, .active, showing: started) == .dismiss)
        #expect(try directive(phone, feed.id, .ended, showing: final) == .dismiss)
    }

    @Test("A new timer of the same kind for the same Baby replaces the ended activity at once")
    func replacedBySameKind() throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        let feed = try startFeed(phone, baby)
        phone.clock.advance(by: .seconds(10 * 60))
        try phone.log.perform(.end, on: feed.id)
        let final = try endedReading(phone, feed.id)
        phone.clock.advance(by: .seconds(60))
        _ = try startFeed(phone, baby)

        #expect(try directive(phone, feed.id, .ended, showing: final) == .dismiss)
        #expect(try directive(phone, feed.id, .active, showing: final) == .dismiss)
    }

    @Test("A timer for another Baby or of another kind leaves the ended activity up")
    func otherTimersLeaveItUp() throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        let sibling = try phone.addBaby("Sam")
        let feed = try startFeed(phone, baby)
        phone.clock.advance(by: .seconds(10 * 60))
        try phone.log.perform(.end, on: feed.id)
        let final = try endedReading(phone, feed.id)
        phone.clock.advance(by: .seconds(60))
        _ = try startFeed(phone, sibling)
        _ = try phone.log.startSleep(for: baby.id)

        #expect(try directive(phone, feed.id, .active, showing: final, staleDate: at(15)) == .keep)
        #expect(try directive(phone, feed.id, .active, showing: final) == .update(final, staleDate: at(15)))
    }

    @Test("Continuing a paused entry updates its active Live Activity in place, and replaces an ended one")
    func continued() throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        let feed = try startFeed(phone, baby)
        phone.clock.advance(by: .seconds(10 * 60))
        try phone.log.perform(.end, on: feed.id)
        let final = try endedReading(phone, feed.id)
        phone.clock.advance(by: .seconds(2 * 60))
        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.right))
        let resumed = try reading(phone, feed.id)

        #expect(try directive(phone, feed.id, .active, showing: final, staleDate: at(15)) == .update(resumed, staleDate: nil))
        let replaced = try directive(phone, feed.id, .ended, showing: final)
        #expect(replaced == .replace)
        #expect(!replaced.keepsActivity)
    }

    @Test("An OS-ended activity still showing a running timer is dismissed once the entry stops")
    func osEndedRunningActivityDismissesOnStop() throws {
        let phone = try Phone(now: at(0))
        let baby = try phone.addBaby()
        guard case .started(let sleep) = try phone.log.startSleep(for: baby.id) else {
            Issue.record("No Sleep started")
            return
        }
        let running = try #require(TimerReading(sleep.payload))
        phone.clock.advance(by: .seconds(8 * 3600 + 60))
        try phone.log.perform(.end, on: sleep.id)

        #expect(try directive(phone, sleep.id, .ended, showing: running) == .dismiss)
    }
}
