import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Shortcuts actions and widgets")
struct HandsFreeTests {
    @Test("An Entry logged from a Shortcuts action is credited to the Member using this phone")
    func creditsCurrentMember() throws {
        let phone = try Phone(member: dad)
        let baby = try phone.addBaby()

        let diaper = try phone.log.logDiaperChange(for: baby.id, contents: .dirty)
        let bottle = try phone.log.logBottleFeed(for: baby.id, amount: Volume(milliliters: 90))
        let feed = try phone.log.startSide(nil, for: baby.id)
        phone.clock.advance(by: .seconds(600))
        let ended = try #require(try phone.log.endTimer(.side, for: baby.id))

        for id in [diaper.id, bottle.id, feed.id] {
            let entry = try #require(try phone.log.entry(id))
            #expect(entry.loggedBy == dad)
            #expect(entry.lastEditedBy == dad)
        }
        #expect(ended.id == feed.id)
    }

    @Test("Starting a Side with no Breastfeed running starts one on the suggested next Side")
    func startOnNextSide() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.startSide(.left, for: baby.id)
        phone.clock.advance(by: .seconds(600))
        try phone.log.endTimer(.side, for: baby.id)
        phone.clock.set(utc(2026, 3, 10, 12))

        let entry = try phone.log.startSide(nil, for: baby.id)

        #expect(entry.breastfeed?.timing.timer?.sides == [Side(breast: .right, start: utc(2026, 3, 10, 12))])
    }

    @Test("Starting a Side after only a Breastfeed Moment starts on the Moment's last Side")
    func startAfterMoment() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 9), sides: [.left, .right]))), for: baby.id)

        let entry = try phone.log.startSide(nil, for: baby.id)

        #expect(entry.breastfeed?.timing.timer?.sides == [Side(breast: .right, start: utc(2026, 3, 10, 12))])
    }

    @Test("Starting the other Side while a Breastfeed runs switches to it, and starting the same Side changes nothing")
    func switchWhileRunning() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let first = try phone.log.startSide(.left, for: baby.id)
        phone.clock.advance(by: .seconds(300))

        let same = try phone.log.startSide(.left, for: baby.id)
        let switched = try phone.log.startSide(.right, for: baby.id)

        #expect(same.breastfeed?.timing.timer?.sides == [Side(breast: .left, start: utc(2026, 3, 10, 9))])
        #expect(switched.id == first.id)
        #expect(switched.breastfeed?.timing.timer?.sides == [
            Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 5)),
            Side(breast: .right, start: utc(2026, 3, 10, 9, 5)),
        ])
    }

    @Test("Ending Sleep when none runs changes nothing")
    func endWithNothingRunning() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        #expect(try phone.log.endTimer(.sleep, for: baby.id) == nil)
    }

    @Test("A Bottle feed from a Shortcuts action takes the last amount unless one is given")
    func bottleAmount() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        try phone.log.logBottleFeed(for: baby.id, amount: Volume(milliliters: 120))

        let again = try phone.log.logBottleFeed(for: baby.id)

        guard case .bottle(let bottle) = again.payload else { Issue.record("expected a Bottle feed"); return }
        #expect(bottle.amount == Volume(milliliters: 120))
    }

    @Test("A glance shows the newest Feed of either kind, the last Breastfeed, the next Side, and the last Diaper change")
    func glance() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.startSide(.left, for: baby.id)
        phone.clock.advance(by: .seconds(1200))
        let breastfeed = try #require(try phone.log.endTimer(.side, for: baby.id))
        let diaper = try phone.log.logDiaperChange(for: baby.id, contents: .wet)
        phone.clock.set(utc(2026, 3, 10, 11))
        let bottle = try phone.log.logBottleFeed(for: baby.id, amount: Volume(milliliters: 60))
        guard case .started(let sleep) = try phone.log.startSleep(for: baby.id) else {
            Issue.record("expected a Sleep to start")
            return
        }
        try phone.log.togglePumping(for: baby.id, on: .both)
        phone.clock.advance(by: .seconds(600))
        let pumping = try #require(try phone.log.endTimer(.pumping, for: baby.id))

        let glance = try phone.log.glance(for: baby.id)

        #expect(glance.lastFeed?.id == bottle.id)
        #expect(glance.lastBreastfeed?.id == breastfeed.id)
        #expect(glance.nextSide == .right)
        #expect(glance.lastDiaperChange?.id == diaper.id)
        #expect(glance.lastBottle?.id == bottle.id)
        #expect(glance.lastSleep?.id == sleep.id)
        #expect(glance.lastPumping?.id == pumping.id)
        #expect(WidgetClock(glance.lastSleep).isRunning)
        #expect(WidgetClock(glance.lastPumping) == .since(utc(2026, 3, 10, 11)))
    }

    @Test("A Baby with nothing logged has an empty glance")
    func emptyGlance() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        #expect(try phone.log.glance(for: baby.id) == Glance())
    }
}
