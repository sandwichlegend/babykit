import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Day summary")
struct DaySummaryTests {
    @Test("Each kind is counted, with Breastfeeds, Bottle feeds, 3-way Diapers, and Custom categories apart")
    func countsEachKind() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        let category = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .moment)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 6), sides: [.left]))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(sides: [Side(breast: .right, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 20))], endedAt: utc(2026, 3, 10, 9, 20))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 12))), for: baby.id)
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 7))
        try phone.log.logDiaperChange(for: baby.id, contents: .dirty, at: utc(2026, 3, 10, 13))
        try phone.log.logDiaperChange(for: baby.id, contents: .both, at: utc(2026, 3, 10, 16))
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 8), sides: [.both]), amounts: [.both: Volume(milliliters: 110)])), for: baby.id)
        try phone.log.log(.measurement(BabyMeasurement(at: utc(2026, 3, 10, 10), kind: .weight, value: 4.2)), for: baby.id)
        try phone.log.log(.custom(CustomEntry(categoryID: category.id, timing: .moment(at: utc(2026, 3, 10, 11)))), for: baby.id)
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 14), end: utc(2026, 3, 10, 15, 30))), for: baby.id)
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 9, 20))

        let summaries = try phone.log.daySummaries(for: baby.id, calendar: .utc)

        var expectedCustom = CustomCategorySummary(category: category)
        expectedCustom.count = 1
        let today = try #require(summaries[utc(2026, 3, 10)])
        #expect(today == DaySummary(
            breastfeeds: 2,
            breastfeedDuration: 20 * 60,
            bottleFeeds: 1,
            wetDiapers: 1,
            dirtyDiapers: 1,
            bothDiapers: 1,
            pumpingSessions: 1,
            pumpedVolume: Volume(milliliters: 110),
            measurements: 1,
            customEntries: 1,
            custom: [expectedCustom],
            sleepCount: 1,
            sleep: 90 * 60
        ))
        #expect(today.diaperChanges == 3)
        #expect(summaries[utc(2026, 3, 9)] == DaySummary(wetDiapers: 1))
    }

    @Test("A day's Bottle feed amounts add up to its Bottle volume, to the hundredth of a fluid ounce")
    func bottleVolumeSums() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        for (hour, ounces) in [(6, 1.75), (9, 1.5), (12, 1.25)] {
            try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, hour), amount: Volume(ounces, .fluidOunces))), for: baby.id)
        }
        for (hour, ounces) in [(6, 1.75), (9, 1.5)] {
            try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 9, hour), amount: Volume(ounces, .fluidOunces))), for: baby.id)
        }

        let summaries = try phone.log.daySummaries(for: baby.id, calendar: .utc)

        let today = try #require(summaries[utc(2026, 3, 10)])
        #expect(today.bottleFeeds == 3)
        #expect(today.bottleVolume?.value(in: .fluidOunces) == 4.5)
        let yesterday = try #require(summaries[utc(2026, 3, 9)])
        #expect(yesterday.bottleFeeds == 2)
        #expect(yesterday.bottleVolume?.value(in: .fluidOunces) == 3.25)
    }

    @Test("Bottle feeds with no amount are counted but leave no Bottle volume")
    func bottleFeedsWithoutAmounts() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 6))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 9))), for: baby.id)

        let summaries = try phone.log.daySummaries(for: baby.id, calendar: .utc)

        #expect(summaries[utc(2026, 3, 10)] == DaySummary(bottleFeeds: 2))
    }

    @Test("Every Bottle feed is counted, and only the recorded amounts add up")
    func bottleFeedsWithSomeAmounts() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 6), amount: Volume(milliliters: 90))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 9))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 12), amount: Volume(milliliters: 30))), for: baby.id)

        let summaries = try phone.log.daySummaries(for: baby.id, calendar: .utc)

        #expect(summaries[utc(2026, 3, 10)] == DaySummary(bottleFeeds: 3, bottleVolume: Volume(milliliters: 120)))
    }

    @Test("A Bottle feed with an amount of zero leaves no Bottle volume")
    func zeroBottleAmount() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 6), amount: Volume(milliliters: 0))), for: baby.id)

        let summaries = try phone.log.daySummaries(for: baby.id, calendar: .utc)

        #expect(summaries[utc(2026, 3, 10)] == DaySummary(bottleFeeds: 1))
    }

    @Test("A Sleep across midnight counts toward each day only for its time in that day")
    func sleepSplitsAtMidnight() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 9, 21), end: utc(2026, 3, 10, 6, 30))), for: baby.id)

        let summaries = try phone.log.daySummaries(for: baby.id, calendar: .utc)

        #expect(summaries[utc(2026, 3, 9)] == DaySummary(sleepCount: 1, sleep: 3 * 3600))
        #expect(summaries[utc(2026, 3, 10)] == DaySummary(sleepCount: 1, sleep: 6.5 * 3600))
    }

    @Test("The oldest day counts a Sleep that started the night before it")
    func oldestDayCountsTheNightBefore() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 3, 22), end: utc(2026, 3, 4, 5))), for: baby.id)

        let summaries = try phone.log.daySummaries(for: baby.id, calendar: .utc)

        #expect(summaries.count == 7)
        #expect(summaries[utc(2026, 3, 4)] == DaySummary(sleepCount: 1, sleep: 5 * 3600))
    }

    @Test("A Sleep across two midnights counts toward the oldest day")
    func sleepAcrossTwoMidnightsCountsOnOldestDay() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 2, 23), end: utc(2026, 3, 4, 5))), for: baby.id)

        let summaries = try phone.log.daySummaries(for: baby.id, calendar: .utc)

        #expect(summaries[utc(2026, 3, 4)] == DaySummary(sleepCount: 1, sleep: 5 * 3600))
    }

    @Test("A Sleep over several days counts toward each day it covers")
    func sleepOverSeveralDays() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 1, 20), end: utc(2026, 3, 7, 2))), for: baby.id)

        let summaries = try phone.log.daySummaries(for: baby.id, calendar: .utc)

        #expect(summaries[utc(2026, 3, 4)] == DaySummary(sleepCount: 1, sleep: 24 * 3600))
        #expect(summaries[utc(2026, 3, 5)] == DaySummary(sleepCount: 1, sleep: 24 * 3600))
        #expect(summaries[utc(2026, 3, 6)] == DaySummary(sleepCount: 1, sleep: 24 * 3600))
        #expect(summaries[utc(2026, 3, 7)] == DaySummary(sleepCount: 1, sleep: 2 * 3600))
        #expect(summaries[utc(2026, 3, 8)] == DaySummary())
    }

    @Test("Running timers and deleted Entries are left out")
    func runningAndDeletedAreLeftOut() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 20))), for: baby.id)
        let diaper = try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 19))
        try phone.log.updateEntry(diaper.id) { $0.deletedAt = phone.log.now }

        #expect(try phone.log.daySummaries(for: baby.id, calendar: .utc)[utc(2026, 3, 10)] == DaySummary())
    }

    @Test("Days follow the calendar they are asked in")
    func daysFollowCalendar() throws {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 13), end: utc(2026, 3, 10, 17))), for: baby.id)

        let summaries = try phone.log.daySummaries(for: baby.id, calendar: tokyo)

        #expect(summaries[utc(2026, 3, 9, 15)] == DaySummary(sleepCount: 1, sleep: 2 * 3600))
        #expect(summaries[utc(2026, 3, 10, 15)] == DaySummary(sleepCount: 1, sleep: 2 * 3600))
    }

    @Test("A Breastfeed counts once on first pause, stays counted through Continue, and grows excluding breaks")
    func breastfeedCountedOnceThroughContinue() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let day = utc(2026, 3, 10)

        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(5 * 60))
        try phone.log.switchSide(feed.id, to: .breastfeed(.right))
        phone.clock.advance(by: .seconds(3 * 60))

        #expect(try phone.log.daySummaries(for: baby.id, calendar: .utc)[day] == DaySummary())

        try phone.log.perform(.end, on: feed.id)
        let afterFirstPause = try #require(try phone.log.daySummaries(for: baby.id, calendar: .utc)[day])
        #expect(afterFirstPause.breastfeeds == 1)
        #expect(afterFirstPause.breastfeedDuration == 8 * 60)

        phone.clock.advance(by: .seconds(10 * 60))
        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.left))
        phone.clock.advance(by: .seconds(4 * 60))

        let homeWhileContinued = try phone.log.homeLog(for: baby.id, calendar: .utc)
        let duringContinue = try #require(homeWhileContinued.summaries[day])
        #expect(duringContinue.breastfeeds == 1)
        #expect(duringContinue.breastfeedDuration == 12 * 60)
        #expect(homeWhileContinued.days.map(\.day) == [day])

        try phone.log.perform(.end, on: feed.id)
        let afterSecondPause = try #require(try phone.log.daySummaries(for: baby.id, calendar: .utc)[day])
        #expect(afterSecondPause.breastfeeds == 1)
        #expect(afterSecondPause.breastfeedDuration == 12 * 60)
    }

    @Test("A Pumping session counts once on first pause and stays counted through Continue")
    func pumpingCountedOnceThroughContinue() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let day = utc(2026, 3, 10)

        let session = try phone.log.startPumping(for: baby.id, on: .both).entry
        phone.clock.advance(by: .seconds(6 * 60))
        #expect(try phone.log.daySummaries(for: baby.id, calendar: .utc)[day]?.pumpingSessions == 0)

        try phone.log.perform(.end, on: session.id)
        try phone.log.updateEntry(session.id) {
            if case .pumping(var pumping) = $0.payload {
                pumping.amounts[.both] = Volume(milliliters: 90)
                $0.payload = .pumping(pumping)
            }
        }
        #expect(try phone.log.daySummaries(for: baby.id, calendar: .utc)[day]?.pumpingSessions == 1)
        #expect(try phone.log.daySummaries(for: baby.id, calendar: .utc)[day]?.pumpedVolume == Volume(milliliters: 90))

        _ = try phone.log.continueTimer(session.id, on: .pumping(.both))
        let duringContinue = try #require(try phone.log.daySummaries(for: baby.id, calendar: .utc)[day])
        #expect(duringContinue.pumpingSessions == 1)
        #expect(duringContinue.pumpedVolume == Volume(milliliters: 90))
    }
}
