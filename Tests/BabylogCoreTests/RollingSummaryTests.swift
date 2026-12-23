import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Last 24 hours")
struct RollingSummaryTests {
    @Test("The window is the 24 hours up to now, not since midnight")
    func rollingWindow() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 9, 12))
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 2))
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 9, 8))

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.window == DateInterval(start: utc(2026, 3, 9, 9), end: utc(2026, 3, 10, 9)))
        #expect(summary.diaperChanges == 2)
    }

    @Test("A Moment logged right now counts, and one from exactly 24 hours ago does not")
    func windowEdges() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 9))
        try phone.log.logDiaperChange(for: baby.id, contents: .dirty, at: utc(2026, 3, 9, 9))

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.wetDiapers == 1)
        #expect(summary.dirtyDiapers == 0)
    }

    @Test("Totals move with the clock")
    func windowMovesWithTheClock() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 9, 10))
        #expect(try phone.log.last24Hours(for: baby.id).diaperChanges == 1)

        phone.clock.advance(by: .seconds(2 * 3600))

        #expect(try phone.log.last24Hours(for: baby.id).diaperChanges == 0)
    }

    @Test("Feeds add up Breastfeeds and Bottle feeds, with the Bottle feed amounts summed")
    func feeds() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 6), sides: [.left, .right]))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 1), amount: Volume(1.75, .fluidOunces))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 4), amount: Volume(2.5, .fluidOunces))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 7))), for: baby.id)

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.breastfeeds == 1)
        #expect(summary.bottleFeeds == 3)
        #expect(summary.feeds == 4)
        #expect(summary.bottleVolume?.value(in: .fluidOunces) == 4.25)
        #expect(summary.breastfeedTime.isEmpty)
    }

    @Test("Bottle feeds with no amount leave no Bottle volume")
    func bottleWithoutAmount() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 1))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 2), amount: Volume(milliliters: 0))), for: baby.id)

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.bottleFeeds == 2)
        #expect(summary.bottleVolume == nil)
    }

    @Test("A timed Bottle feed that ends inside the window counts")
    func timedBottleAcrossTheStart() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let bottle = BottleFeed(at: utc(2026, 3, 9, 8, 50), amount: Volume(milliliters: 120), start: utc(2026, 3, 9, 8, 50), end: utc(2026, 3, 9, 9, 10))
        try phone.log.log(.bottle(bottle), for: baby.id)

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.bottleFeeds == 1)
        #expect(summary.bottleVolume == Volume(milliliters: 120))
    }

    @Test("Breastfeed time is kept per Side, counting only the part inside the window")
    func breastfeedSidesClipAtTheStart() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 9, 8, 40), end: utc(2026, 3, 9, 9, 10)),
            Side(breast: .right, start: utc(2026, 3, 9, 9, 10), end: utc(2026, 3, 9, 9, 25)),
        ], endedAt: utc(2026, 3, 9, 9, 25))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .right, start: utc(2026, 3, 10, 6), end: utc(2026, 3, 10, 6, 12)),
            Side(breast: .left, start: utc(2026, 3, 10, 6, 12), end: utc(2026, 3, 10, 6, 20)),
        ], endedAt: utc(2026, 3, 10, 6, 20))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 9, 7), end: utc(2026, 3, 9, 7, 30)),
        ], endedAt: utc(2026, 3, 9, 7, 30))), for: baby.id)

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.breastfeeds == 2)
        #expect(summary.breastfeedTime[.left] == TimeInterval(18 * 60))
        #expect(summary.breastfeedTime[.right] == TimeInterval(27 * 60))
        #expect(summary.breastfeedTotal == 45 * 60)
    }

    @Test("A running Breastfeed counts each Side up to now")
    func runningBreastfeed() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        guard case .started(let feed) = try phone.log.startBreastfeed(for: baby.id, on: .left, at: utc(2026, 3, 10, 8, 40)) else {
            Issue.record("No Breastfeed started")
            return
        }
        try phone.log.perform(.switchSide, on: feed.id, at: utc(2026, 3, 10, 8, 50))

        #expect(try phone.log.last24Hours(for: baby.id).breastfeedTime[.left] == TimeInterval(10 * 60))
        #expect(try phone.log.last24Hours(for: baby.id).breastfeedTime[.right] == TimeInterval(10 * 60))

        phone.clock.advance(by: .seconds(5 * 60))

        let summary = try phone.log.last24Hours(for: baby.id)
        #expect(summary.breastfeeds == 1)
        #expect(summary.breastfeedTime[.left] == TimeInterval(10 * 60))
        #expect(summary.breastfeedTime[.right] == TimeInterval(15 * 60))
    }

    @Test("A stopped Breastfeed counts only its finished Sides")
    func pausedBreastfeed() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        guard case .started(let feed) = try phone.log.startBreastfeed(for: baby.id, on: .right, at: utc(2026, 3, 10, 8, 30)) else {
            Issue.record("No Breastfeed started")
            return
        }
        try phone.log.perform(.end, on: feed.id, at: utc(2026, 3, 10, 8, 45))
        phone.clock.advance(by: .seconds(3600))

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.breastfeeds == 1)
        #expect(summary.breastfeedTime[.right] == TimeInterval(15 * 60))
        #expect(summary.breastfeedTime[.left] == nil)
    }

    @Test("A timer started right now counts with no time yet")
    func timerStartedNow() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        _ = try phone.log.startBreastfeed(for: baby.id, on: .left)
        _ = try phone.log.startPumping(for: baby.id, on: .both)

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.breastfeeds == 1)
        #expect(summary.breastfeedTime.isEmpty)
        #expect(summary.pumpingSessions == 1)
    }

    @Test("Each Diaper change counts once under wet, dirty, or mixed, adding up to the total")
    func diapers() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        for (hour, contents) in [(1, DiaperContents.wet), (2, .wet), (3, .dirty), (4, .both), (5, .wet)] {
            try phone.log.logDiaperChange(for: baby.id, contents: contents, at: utc(2026, 3, 10, hour))
        }

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect((summary.wetDiapers, summary.dirtyDiapers, summary.bothDiapers) == (3, 1, 1))
        #expect(summary.diaperChanges == 5)
    }

    @Test("A Sleep that started before the window counts only its time inside it")
    func sleepClipsAtTheStart() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 9, 6), end: utc(2026, 3, 9, 10, 30))), for: baby.id)
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 9, 20), end: utc(2026, 3, 10, 6))), for: baby.id)
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 9, 2), end: utc(2026, 3, 9, 5))), for: baby.id)

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.sleep == 11.5 * 3600)
    }

    @Test("A running Sleep counts up to now")
    func runningSleep() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        _ = try phone.log.startSleep(for: baby.id, at: utc(2026, 3, 10, 7))

        #expect(try phone.log.last24Hours(for: baby.id).sleep == 2 * 3600)

        phone.clock.advance(by: .seconds(30 * 60))

        #expect(try phone.log.last24Hours(for: baby.id).sleep == 2.5 * 3600)
    }

    @Test("A running Sleep longer than 24 hours fills the window")
    func runningSleepFillsTheWindow() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        _ = try phone.log.startSleep(for: baby.id, at: utc(2026, 3, 8, 9))

        #expect(try phone.log.last24Hours(for: baby.id).sleep == 24 * 3600)
    }

    @Test("Each Sleep that touches the window counts once")
    func sleepCount() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 9, 6), end: utc(2026, 3, 9, 10, 30))), for: baby.id)
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 9, 2), end: utc(2026, 3, 9, 5))), for: baby.id)
        _ = try phone.log.startSleep(for: baby.id, at: utc(2026, 3, 10, 7))

        #expect(try phone.log.last24Hours(for: baby.id).sleeps == 2)
    }

    @Test("A Sleep started right now counts with no time yet")
    func sleepStartedNow() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        _ = try phone.log.startSleep(for: baby.id)

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.sleeps == 1)
        #expect(summary.sleep == 0)
        #expect(!summary.isEmpty)
    }

    @Test("A Sleep that ended before the window does not count")
    func sleepBeforeTheWindow() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 9, 2), end: utc(2026, 3, 9, 9))), for: baby.id)

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.sleeps == 0)
        #expect(summary.isEmpty)
    }

    @Test("The summary is empty until something is logged in the window, and an unused Custom category keeps it empty")
    func isEmpty() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        _ = try phone.log.createCustomCategory(in: phone.family.id, name: "Bath", mode: .moment)
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 9, 8))

        #expect(try phone.log.last24Hours(for: baby.id).isEmpty)
    }

    @Test("Any one logged activity makes the summary not empty", arguments: [
        EntryPayload.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 6), sides: [.left]))),
        .bottle(BottleFeed(at: utc(2026, 3, 10, 6))),
        .diaper(DiaperChange(at: utc(2026, 3, 10, 6), contents: .dirty)),
        .sleep(Sleep(start: utc(2026, 3, 10, 5), end: utc(2026, 3, 10, 6))),
        .pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 6), sides: [.right]))),
    ])
    func notEmpty(payload: EntryPayload) throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(payload, for: baby.id)

        #expect(try !phone.log.last24Hours(for: baby.id).isEmpty)
    }

    @Test("A logged Custom category makes the summary not empty")
    func customNotEmpty() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let bath = try phone.log.createCustomCategory(in: phone.family.id, name: "Bath", mode: .moment)
        try phone.log.logCustomMoment(bath.id, for: baby.id, at: utc(2026, 3, 10, 7))

        #expect(try !phone.log.last24Hours(for: baby.id).isEmpty)
    }

    @Test("Pumping sessions are counted, timed or Moments, with their amounts summed")
    func pumping() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.pumping(PumpingSession(
            sides: [Side(breast: .both, start: utc(2026, 3, 10, 5), end: utc(2026, 3, 10, 5, 20))],
            amounts: [.left: Volume(milliliters: 60), .right: Volume(milliliters: 50)],
            endedAt: utc(2026, 3, 10, 5, 20)
        )), for: baby.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 1), sides: [.left]), amounts: [.left: Volume(milliliters: 40)])), for: baby.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 9, 1), sides: [.left]), amounts: [.left: Volume(milliliters: 80)])), for: baby.id)
        _ = try phone.log.startPumping(for: baby.id, on: .left, at: utc(2026, 3, 10, 8, 50))

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.pumpingSessions == 3)
        #expect(summary.pumpedVolume == Volume(milliliters: 150))
    }

    @Test("Pumping sessions with no amount leave no pumped volume")
    func pumpingWithoutAmount() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 1), sides: [.both]))), for: baby.id)

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.pumpingSessions == 1)
        #expect(summary.pumpedVolume == nil)
    }

    @Test("Deleted Entries and Measurements are left out")
    func deletedAndMeasurementsLeftOut() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let diaper = try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 7))
        try phone.log.updateEntry(diaper.id) { $0.deletedAt = phone.log.now }
        let sleep = try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 1), end: utc(2026, 3, 10, 3))), for: baby.id)
        try phone.log.updateEntry(sleep.id) { $0.deletedAt = phone.log.now }
        try phone.log.log(.measurement(BabyMeasurement(at: utc(2026, 3, 10, 8), kind: .weight, value: 4.2)), for: baby.id)

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary == RollingSummary(window: summary.window))
    }

    @Test("Another Baby's Entries are left out")
    func otherBabyLeftOut() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let sibling = try phone.addBaby("Sky")
        try phone.log.logDiaperChange(for: sibling.id, contents: .wet, at: utc(2026, 3, 10, 7))

        #expect(try phone.log.last24Hours(for: baby.id).diaperChanges == 0)
    }

    @Test("Each Custom category logged in the window shows its count, time inside the window, and numbers added up")
    func customCategories() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let vitamin = try phone.log.createCustomCategory(in: phone.family.id, name: "Vitamin D", mode: .moment, tracksNumber: true, unit: "drops")
        let tummy = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)
        let bath = try phone.log.createCustomCategory(in: phone.family.id, name: "Bath", mode: .moment)
        try phone.log.logCustomMoment(vitamin.id, for: baby.id, value: 1, at: utc(2026, 3, 10, 7))
        try phone.log.logCustomMoment(vitamin.id, for: baby.id, value: 1.5, at: utc(2026, 3, 9, 19))
        try phone.log.logCustomMoment(vitamin.id, for: baby.id, value: 4, at: utc(2026, 3, 9, 7))
        try phone.log.log(.custom(CustomEntry(categoryID: tummy.id, timing: .timed(start: utc(2026, 3, 9, 8, 50), end: utc(2026, 3, 9, 9, 15)))), for: baby.id)
        try phone.log.log(.custom(CustomEntry(categoryID: tummy.id, timing: .timed(start: utc(2026, 3, 10, 8, 40), end: nil))), for: baby.id)

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.custom.map(\.category.name) == ["Tummy time", "Vitamin D"])
        let byID = Dictionary(uniqueKeysWithValues: summary.custom.map { ($0.id, $0) })
        #expect(byID[bath.id] == nil)
        #expect(byID[tummy.id]?.count == 2)
        #expect(byID[tummy.id]?.duration == TimeInterval(35 * 60))
        #expect(byID[tummy.id]?.totalValue == nil)
        #expect(byID[vitamin.id]?.count == 2)
        #expect(byID[vitamin.id]?.totalValue == 2.5)
    }

    @Test("A deleted Custom category shows only while it has Entries in the window")
    func deletedCustomCategory() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let used = try phone.log.createCustomCategory(in: phone.family.id, name: "Swaddle", mode: .moment)
        let unused = try phone.log.createCustomCategory(in: phone.family.id, name: "Massage", mode: .moment)
        try phone.log.logCustomMoment(used.id, for: baby.id, at: utc(2026, 3, 10, 7))
        try phone.log.deleteCustomCategory(used.id)
        try phone.log.deleteCustomCategory(unused.id)

        let summary = try phone.log.last24Hours(for: baby.id)

        #expect(summary.custom.map(\.id) == [used.id])
        #expect(summary.custom.first?.count == 1)
    }
}
