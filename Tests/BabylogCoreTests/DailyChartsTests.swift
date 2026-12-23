import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Daily charts")
struct DailyChartsTests {
    @Test("Each range has one day per day, oldest first, ending today", arguments: ChartRange.allCases)
    func days(range: ChartRange) throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()

        let charts = try phone.log.dailyCharts(for: baby.id, range: range, calendar: .utc)

        #expect(charts.days.count == range.rawValue)
        #expect(charts.days.first == utc(2026, 3, 11 - range.rawValue))
        #expect(charts.days.last == utc(2026, 3, 10))
        #expect(charts.isEmpty)
    }

    @Test("Kinds with no Entries in range have no chart")
    func emptyKindsHidden() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 7))
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 3, 23, 59))), for: baby.id)
        try phone.log.log(.measurement(BabyMeasurement(at: utc(2026, 3, 10, 8), kind: .weight, value: 4.2)), for: baby.id)

        let charts = try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc)

        #expect(charts.diaper != nil)
        #expect(charts.breastfeed == nil)
        #expect(charts.bottle == nil)
        #expect(charts.sleep == nil)
        #expect(charts.pumping == nil)
        #expect(charts.custom.isEmpty)
        #expect(!charts.isEmpty)
    }

    @Test("Diaper changes are counted per day, stacked by wet, dirty, and both, with no average")
    func diapers() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        for (day, hour, contents) in [(10, 1, DiaperContents.wet), (10, 2, .wet), (10, 3, .both), (8, 0, .dirty), (4, 0, .wet)] {
            try phone.log.logDiaperChange(for: baby.id, contents: contents, at: utc(2026, 3, day, hour))
        }

        let diaper = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).diaper)

        #expect(diaper.measure == .count)
        #expect(diaper.points.map(\.total) == [1, 0, 0, 0, 1, 0, 3])
        #expect(diaper.points[6].parts == [.wet: 2, .both: 1])
        #expect(diaper.points[4].parts == [.dirty: 1])
        #expect(diaper.points[1].parts.isEmpty)
        #expect(diaper.dailyAverage == nil)
    }

    @Test("A Sleep across midnight is split between the two days")
    func sleepSplitsAtMidnight() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 8, 20), end: utc(2026, 3, 9, 6, 30))), for: baby.id)
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 9, 13), end: utc(2026, 3, 9, 14))), for: baby.id)

        let sleep = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).sleep)

        #expect(sleep.measure == .time)
        #expect(sleep.points.map(\.total) == [0, 0, 0, 0, hours(4), hours(7.5), 0])
        #expect(sleep.dailyAverage == hours(11.5) / 7)
    }

    @Test("A Sleep that started before the range counts only its time inside it")
    func sleepBeforeTheRange() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 3, 21), end: utc(2026, 3, 4, 5))), for: baby.id)
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 3, 1), end: utc(2026, 3, 3, 4))), for: baby.id)

        let sleep = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).sleep)

        #expect(sleep.points.map(\.total) == [hours(5), 0, 0, 0, 0, 0, 0])
    }

    @Test("A running Sleep fills each day it runs through and counts today up to now")
    func runningSleep() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        _ = try phone.log.startSleep(for: baby.id, at: utc(2026, 3, 8, 18))

        let sleep = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).sleep)
        #expect(sleep.points.suffix(3).map(\.total) == [hours(6), hours(24), hours(9)])

        phone.clock.advance(by: .seconds(minutes(30)))

        let later = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).sleep)
        #expect(later.points.last?.total == hours(9.5))
    }

    @Test("A Sleep started just now still shows its chart, with no time yet")
    func sleepStartedNow() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        _ = try phone.log.startSleep(for: baby.id)

        let sleep = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).sleep)

        #expect(sleep.measure == .time)
        #expect(sleep.total == 0)
    }

    @Test("Breastfeed time is stacked by Side and split at midnight, with a running Side counted up to now")
    func breastfeedTime() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 0, 20))
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 9, 23, 50), end: utc(2026, 3, 10, 0, 5)),
        ], endedAt: utc(2026, 3, 10, 0, 5))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 8, 6), sides: [.left, .right]))), for: baby.id)
        _ = try phone.log.startBreastfeed(for: baby.id, on: .right, at: utc(2026, 3, 10, 0, 12))

        let breastfeed = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).breastfeed)

        #expect(breastfeed.measure == .time)
        #expect(breastfeed.points[5].parts == [.left: minutes(10)])
        #expect(breastfeed.points[6].parts == [.left: minutes(5), .right: minutes(8)])
        #expect(breastfeed.points[4].total == 0)
        #expect(breastfeed.dailyAverage == minutes(23) / 7)
    }

    @Test("Breastfeeds logged only as Moments are counted per day, with no average")
    func breastfeedMoments() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 6), sides: [.left, .right]))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 8), sides: [.right]))), for: baby.id)

        let breastfeed = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).breastfeed)

        #expect(breastfeed.measure == .count)
        #expect(breastfeed.points.last?.total == 2)
        #expect(breastfeed.dailyAverage == nil)
    }

    @Test("A Breastfeed time chart counts each day's Moments, so a Moment-only day differs from an empty one")
    func breastfeedTimeWithMoments() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 10, 6), end: utc(2026, 3, 10, 6, 15)),
        ], endedAt: utc(2026, 3, 10, 6, 15))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 8), sides: [.right]))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 8, 3), sides: [.left]))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 8, 7), sides: [.left, .right]))), for: baby.id)
        _ = try phone.log.startBreastfeed(for: baby.id, on: .left, at: utc(2026, 3, 10, 8, 50))

        let breastfeed = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).breastfeed)

        #expect(breastfeed.measure == .time)
        #expect(breastfeed.points.map(\.moments) == [0, 0, 0, 0, 2, 0, 1])
        #expect(breastfeed.points[4].total == 0)
        #expect(breastfeed.points[5].total == 0)
        #expect(breastfeed.points[6].total == minutes(25))
        #expect(breastfeed.hasMoments)
        #expect(breastfeed.dailyAverage == minutes(25) / 7)
    }

    @Test("A time chart with no Moments in range has none")
    func timedOnlyHasNoMoments() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 10, 6), end: utc(2026, 3, 10, 6, 15)),
        ], endedAt: utc(2026, 3, 10, 6, 15))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 1, 8), sides: [.right]))), for: baby.id)

        let breastfeed = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).breastfeed)

        #expect(breastfeed.measure == .time)
        #expect(!breastfeed.hasMoments)
    }

    @Test("A Pumping time chart counts each day's Moments, and amounts still chart by volume")
    func pumpingWithMoments() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let timed = try phone.addBaby("A")
        try phone.log.log(.pumping(PumpingSession(
            sides: [Side(breast: .both, start: utc(2026, 3, 10, 5), end: utc(2026, 3, 10, 5, 20))],
            endedAt: utc(2026, 3, 10, 5, 20)
        )), for: timed.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 9, 1), sides: [.left]))), for: timed.id)

        let withAmounts = try phone.addBaby("B")
        try phone.log.log(.pumping(PumpingSession(
            sides: [Side(breast: .both, start: utc(2026, 3, 10, 5), end: utc(2026, 3, 10, 5, 20))],
            amounts: [.left: Volume(milliliters: 60)],
            endedAt: utc(2026, 3, 10, 5, 20)
        )), for: withAmounts.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 9, 1), sides: [.left]), amounts: [.left: Volume(milliliters: 30)])), for: withAmounts.id)

        let time = try #require(try phone.log.dailyCharts(for: timed.id, range: .sevenDays, calendar: .utc).pumping)
        #expect(time.measure == .time)
        #expect(time.points.suffix(2).map(\.total) == [0, minutes(20)])
        #expect(time.points.suffix(2).map(\.moments) == [1, 0])
        #expect(time.hasMoments)

        let volume = try #require(try phone.log.dailyCharts(for: withAmounts.id, range: .sevenDays, calendar: .utc).pumping)
        #expect(volume.measure == .volume)
        #expect(volume.points.suffix(2).map(\.total) == [30, 60])
    }

    @Test("Bottle feeds chart their amounts when any recorded one, else a count")
    func bottle() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 1), amount: Volume(milliliters: 120))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 9, 4), amount: Volume(milliliters: 90))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 9, 7))), for: baby.id)

        let bottle = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).bottle)
        #expect(bottle.measure == .volume)
        #expect(bottle.points.suffix(2).map(\.total) == [90, 120])
        #expect(bottle.dailyAverage == 30)

        let other = try phone.addBaby("Sky")
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 1))), for: other.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 2), amount: Volume(milliliters: 0))), for: other.id)

        let counted = try #require(try phone.log.dailyCharts(for: other.id, range: .sevenDays, calendar: .utc).bottle)
        #expect(counted.measure == .count)
        #expect(counted.points.last?.total == 2)
        #expect(counted.dailyAverage == nil)
    }

    @Test("Pumping charts amounts first, then time, then a count")
    func pumping() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let withAmounts = try phone.addBaby("A")
        try phone.log.log(.pumping(PumpingSession(
            sides: [Side(breast: .both, start: utc(2026, 3, 10, 5), end: utc(2026, 3, 10, 5, 20))],
            amounts: [.left: Volume(milliliters: 60), .right: Volume(milliliters: 50)],
            endedAt: utc(2026, 3, 10, 5, 20)
        )), for: withAmounts.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 9, 1), sides: [.left]), amounts: [.left: Volume(milliliters: 30)])), for: withAmounts.id)

        let timed = try phone.addBaby("B")
        try phone.log.log(.pumping(PumpingSession(
            sides: [Side(breast: .left, start: utc(2026, 3, 9, 23, 45), end: utc(2026, 3, 10, 0, 15))],
            endedAt: utc(2026, 3, 10, 0, 15)
        )), for: timed.id)

        let moments = try phone.addBaby("C")
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 1), sides: [.both]))), for: moments.id)

        let volume = try #require(try phone.log.dailyCharts(for: withAmounts.id, range: .sevenDays, calendar: .utc).pumping)
        #expect(volume.measure == .volume)
        #expect(volume.points.suffix(2).map(\.total) == [30, 110])
        #expect(volume.dailyAverage == 140.0 / 7)

        let time = try #require(try phone.log.dailyCharts(for: timed.id, range: .sevenDays, calendar: .utc).pumping)
        #expect(time.measure == .time)
        #expect(time.points.suffix(2).map(\.total) == [minutes(15), minutes(15)])

        let count = try #require(try phone.log.dailyCharts(for: moments.id, range: .sevenDays, calendar: .utc).pumping)
        #expect(count.measure == .count)
        #expect(count.points.last?.total == 1)
    }

    @Test("Each breast's average time is its time per ended Breastfeed that used it, leaving out a Continue's break, Moments, and a running feed")
    func breastfeedSideAverages() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 8, 30))
        let baby = try phone.addBaby()
        let feed = try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 10, 8), end: utc(2026, 3, 10, 8, 10)),
            Side(breast: .right, start: utc(2026, 3, 10, 8, 10), end: utc(2026, 3, 10, 8, 15)),
        ], endedAt: utc(2026, 3, 10, 8, 15))), for: baby.id)
        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.left))
        phone.clock.advance(by: .seconds(6 * 60))
        try phone.log.perform(.end, on: feed.id)
        try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 8, 7), end: utc(2026, 3, 8, 7, 4)),
        ], endedAt: utc(2026, 3, 8, 7, 4))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 9, 6), sides: [.left, .right]))), for: baby.id)
        _ = try phone.log.startBreastfeed(for: baby.id, on: .right)
        phone.clock.advance(by: .seconds(3 * 60))

        let charts = try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc)

        #expect(charts.breastfeedSides == [.left: minutes(10), .right: minutes(5)])
        #expect(charts.pumpingSides.isEmpty)
    }

    @Test("Each Pumping Side's average time counts Both as a Side of its own")
    func pumpingSideAverages() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let sessions: [[Side<PumpingBreast>]] = [
            [Side(breast: .both, start: utc(2026, 3, 10, 5), end: utc(2026, 3, 10, 5, 20))],
            [
                Side(breast: .left, start: utc(2026, 3, 9, 5), end: utc(2026, 3, 9, 5, 8)),
                Side(breast: .right, start: utc(2026, 3, 9, 5, 8), end: utc(2026, 3, 9, 5, 14)),
            ],
            [Side(breast: .left, start: utc(2026, 3, 8, 5), end: utc(2026, 3, 8, 5, 12))],
        ]
        for sides in sessions {
            try phone.log.log(.pumping(PumpingSession(sides: sides, endedAt: sides.last?.end)), for: baby.id)
        }

        let charts = try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc)

        #expect(charts.pumpingSides == [.left: minutes(10), .right: minutes(6), .both: minutes(20)])
        #expect(charts.breastfeedSides.isEmpty)
    }

    @Test("Each day averages the time per ended Breastfeed, leaving out a Continue's break, Moments, and a running feed")
    func breastfeedPerFeedAverage() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(
            .breastfeed(
                Breastfeed(
                    sides: [
                        Side(breast: .left, start: utc(2026, 3, 10, 6), end: utc(2026, 3, 10, 6, 5)),
                        Side(breast: .right, start: utc(2026, 3, 10, 6, 20), end: utc(2026, 3, 10, 6, 25)),
                    ], endedAt: utc(2026, 3, 10, 6, 25))), for: baby.id)
        try phone.log.log(
            .breastfeed(
                Breastfeed(
                    sides: [
                        Side(breast: .left, start: utc(2026, 3, 10, 7), end: utc(2026, 3, 10, 7, 20))
                    ], endedAt: utc(2026, 3, 10, 7, 20))), for: baby.id)
        _ = try phone.log.startBreastfeed(for: baby.id, on: .right, at: utc(2026, 3, 10, 8, 30))
        try phone.log.log(
            .breastfeed(
                Breastfeed(
                    sides: [
                        Side(breast: .right, start: utc(2026, 3, 9, 7), end: utc(2026, 3, 9, 7, 30))
                    ], endedAt: utc(2026, 3, 9, 7, 30))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 9, 3), sides: [.left]))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 8, 3), sides: [.right]))), for: baby.id)

        let breastfeed = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).breastfeed)

        #expect(breastfeed.measure == .time)
        #expect(breastfeed.points.suffix(3).map(\.perEntryAverage) == [nil, minutes(30), minutes(15)])
        #expect(breastfeed.points.suffix(3).map(\.entryCount) == [0, 1, 2])
        #expect(breastfeed.points.suffix(3).map(\.sessionCount) == [1, 2, 3])
        #expect(breastfeed.points.suffix(3).map(\.unmeasured) == [1, 1, 0])
        #expect(breastfeed.points[0].perEntryAverage == nil)
        #expect(breastfeed.perEntryAverage == minutes(20))
        #expect(breastfeed.hasUnmeasured)
    }

    @Test("A feed across midnight counts whole toward the day it started, while its bar splits at midnight")
    func perFeedAverageAcrossMidnight() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(
            .breastfeed(
                Breastfeed(
                    sides: [
                        Side(breast: .left, start: utc(2026, 3, 8, 23, 50), end: utc(2026, 3, 9, 0, 10))
                    ], endedAt: utc(2026, 3, 9, 0, 10))), for: baby.id)

        let breastfeed = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).breastfeed)

        #expect(breastfeed.points[4].total == minutes(10))
        #expect(breastfeed.points[5].total == minutes(10))
        #expect(breastfeed.points[4].sessionCount == 1)
        #expect(breastfeed.points[5].sessionCount == 0)
        #expect(breastfeed.points[4].perEntryAverage == minutes(20))
        #expect(breastfeed.points[5].perEntryAverage == nil)
        #expect(breastfeed.perEntryAverage == minutes(20))
        #expect(!breastfeed.hasUnmeasured)
    }

    @Test("Each day averages the amount per Bottle feed, and a feed with no amount is unmeasured instead")
    func bottlePerFeedAverage() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 1), amount: Volume(milliliters: 120))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 4), amount: Volume(milliliters: 90))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 7))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 9, 7), amount: Volume(milliliters: 0))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 8, 7), amount: Volume(milliliters: 60))), for: baby.id)

        let bottle = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).bottle)

        #expect(bottle.measure == .volume)
        #expect(bottle.points.suffix(3).map(\.perEntryAverage) == [60, nil, 105])
        #expect(bottle.points.suffix(3).map(\.entryCount) == [1, 0, 2])
        #expect(bottle.points.suffix(3).map(\.sessionCount) == [1, 1, 3])
        #expect(bottle.points.suffix(3).map(\.unmeasured) == [0, 1, 1])
        #expect(bottle.perEntryAverage == 90)
        #expect(bottle.hasUnmeasured)
    }

    @Test("Pumping averages the amount per session, Moments with an amount included, else the time per ended session")
    func pumpingPerSessionAverage() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let withAmounts = try phone.addBaby("A")
        try phone.log.log(
            .pumping(
                PumpingSession(
                    sides: [Side(breast: .both, start: utc(2026, 3, 10, 5), end: utc(2026, 3, 10, 5, 20))],
                    amounts: [.left: Volume(milliliters: 60), .right: Volume(milliliters: 50)],
                    endedAt: utc(2026, 3, 10, 5, 20)
                )), for: withAmounts.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 9, 1), sides: [.both]), amounts: [.both: Volume(milliliters: 30)])), for: withAmounts.id)
        try phone.log.log(
            .pumping(
                PumpingSession(
                    sides: [Side(breast: .left, start: utc(2026, 3, 9, 5), end: utc(2026, 3, 9, 5, 15))],
                    endedAt: utc(2026, 3, 9, 5, 15)
                )), for: withAmounts.id)

        let timed = try phone.addBaby("B")
        for (start, length) in [(utc(2026, 3, 10, 5), 20.0), (utc(2026, 3, 10, 7), 10.0)] {
            try phone.log.log(
                .pumping(
                    PumpingSession(
                        sides: [Side(breast: .left, start: start, end: start.addingTimeInterval(minutes(length)))],
                        endedAt: start.addingTimeInterval(minutes(length))
                    )), for: timed.id)
        }
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 9, 1), sides: [.left]))), for: timed.id)

        let volume = try #require(try phone.log.dailyCharts(for: withAmounts.id, range: .sevenDays, calendar: .utc).pumping)
        #expect(volume.measure == .volume)
        #expect(volume.points.suffix(2).map(\.perEntryAverage) == [30, 110])
        #expect(volume.points.suffix(2).map(\.entryCount) == [1, 1])
        #expect(volume.points.suffix(2).map(\.sessionCount) == [2, 1])
        #expect(volume.points.suffix(2).map(\.unmeasured) == [1, 0])
        #expect(volume.perEntryAverage == 70)

        let time = try #require(try phone.log.dailyCharts(for: timed.id, range: .sevenDays, calendar: .utc).pumping)
        #expect(time.measure == .time)
        #expect(time.points.suffix(2).map(\.perEntryAverage) == [nil, minutes(15)])
        #expect(time.points.suffix(2).map(\.entryCount) == [0, 2])
        #expect(time.points.suffix(2).map(\.sessionCount) == [1, 2])
        #expect(time.points.suffix(2).map(\.unmeasured) == [1, 0])
        #expect(time.perEntryAverage == minutes(15))
    }

    @Test("Session count matches every Entry started on a day, including count-only fallback and excluding pre-range spillover")
    func sessionCountEdgeCases() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let countOnly = try phone.addBaby("Count")
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 1))), for: countOnly.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 4), amount: Volume(milliliters: 0))), for: countOnly.id)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 9, 8), sides: [.left]))), for: countOnly.id)

        let countCharts = try phone.log.dailyCharts(for: countOnly.id, range: .sevenDays, calendar: .utc)
        let countedBottle = try #require(countCharts.bottle)
        #expect(countedBottle.measure == .count)
        #expect(countedBottle.points.suffix(2).map(\.sessionCount) == [0, 2])
        #expect(countedBottle.points.suffix(2).map(\.entryCount) == [0, 0])
        let countedBreastfeed = try #require(countCharts.breastfeed)
        #expect(countedBreastfeed.measure == .count)
        #expect(countedBreastfeed.points.suffix(2).map(\.sessionCount) == [1, 0])

        let spillover = try phone.addBaby("Spillover")
        try phone.log.log(
            .breastfeed(
                Breastfeed(
                    sides: [Side(breast: .left, start: utc(2026, 3, 3, 23, 50), end: utc(2026, 3, 4, 0, 15))],
                    endedAt: utc(2026, 3, 4, 0, 15)
                )), for: spillover.id)
        _ = try phone.log.startPumping(for: spillover.id, on: .both, at: utc(2026, 3, 10, 8, 45))

        let spilloverCharts = try phone.log.dailyCharts(for: spillover.id, range: .sevenDays, calendar: .utc)
        let breastfeed = try #require(spilloverCharts.breastfeed)
        #expect(breastfeed.points[0].total == minutes(15))
        #expect(breastfeed.points[0].sessionCount == 0)
        #expect(breastfeed.points[0].entryCount == 0)
        let runningPumping = try #require(spilloverCharts.pumping)
        #expect(runningPumping.measure == .time)
        #expect(runningPumping.points.last?.total == minutes(15))
        #expect(runningPumping.points.last?.sessionCount == 1)
        #expect(runningPumping.points.last?.entryCount == 0)
        #expect(runningPumping.points.last?.perEntryAverage == nil)
    }

    @Test("Counts, Diaper changes, and Sleep have no per-Entry average")
    func noPerEntryAverage() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 1))), for: baby.id)
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 7))
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 1), end: utc(2026, 3, 10, 3))), for: baby.id)

        let charts = try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc)

        #expect(charts.bottle?.measure == .count)
        #expect(charts.bottle?.perEntryAverage == nil)
        #expect(charts.diaper?.perEntryAverage == nil)
        #expect(charts.sleep?.perEntryAverage == nil)
        #expect(charts.sleep?.dailyAverage == hours(2) / 7)
    }

    @Test("Each Custom category charts its numbers, else its time, else a count, ordered by name")
    func customCategories() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let vitamin = try phone.log.createCustomCategory(in: phone.family.id, name: "Vitamin D", mode: .moment, tracksNumber: true, unit: "drops")
        let tummy = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)
        let bath = try phone.log.createCustomCategory(in: phone.family.id, name: "Bath", mode: .moment)
        let unused = try phone.log.createCustomCategory(in: phone.family.id, name: "Massage", mode: .moment)
        try phone.log.logCustomMoment(vitamin.id, for: baby.id, value: 1, at: utc(2026, 3, 10, 7))
        try phone.log.logCustomMoment(vitamin.id, for: baby.id, value: 1.5, at: utc(2026, 3, 10, 8))
        try phone.log.log(.custom(CustomEntry(categoryID: tummy.id, timing: .timed(start: utc(2026, 3, 9, 23, 50), end: utc(2026, 3, 10, 0, 10)))), for: baby.id)
        try phone.log.log(.custom(CustomEntry(categoryID: tummy.id, timing: .timed(start: utc(2026, 3, 10, 8, 40), end: nil))), for: baby.id)
        try phone.log.logCustomMoment(bath.id, for: baby.id, at: utc(2026, 3, 9, 18))

        let custom = try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).custom

        #expect(custom.map(\.category.name) == ["Bath", "Tummy time", "Vitamin D"])
        #expect(!custom.map(\.id).contains(unused.id))
        let byID = Dictionary(uniqueKeysWithValues: custom.map { ($0.id, $0.series) })
        #expect(byID[bath.id]?.measure == .count)
        #expect(byID[bath.id]?.points.suffix(2).map(\.total) == [1, 0])
        #expect(byID[tummy.id]?.measure == .time)
        #expect(byID[tummy.id]?.points.suffix(2).map(\.total) == [minutes(10), minutes(30)])
        #expect(byID[tummy.id]?.dailyAverage == minutes(40) / 7)
        #expect(byID[vitamin.id]?.measure == .number)
        #expect(byID[vitamin.id]?.points.last?.total == 2.5)
        #expect(byID[vitamin.id]?.dailyAverage == 2.5 / 7)
    }

    @Test("A timed Custom category counts each day's Moments")
    func customTimedWithMoments() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let tummy = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)
        try phone.log.log(.custom(CustomEntry(categoryID: tummy.id, timing: .timed(start: utc(2026, 3, 10, 7), end: utc(2026, 3, 10, 7, 10)))), for: baby.id)
        try phone.log.log(.custom(CustomEntry(categoryID: tummy.id, timing: .moment(at: utc(2026, 3, 10, 8)))), for: baby.id)
        try phone.log.log(.custom(CustomEntry(categoryID: tummy.id, timing: .moment(at: utc(2026, 3, 7, 8)))), for: baby.id)

        let series = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).custom.first?.series)

        #expect(series.measure == .time)
        #expect(series.points.map(\.moments) == [0, 0, 0, 1, 0, 0, 1])
        #expect(series.points[3].total == 0)
        #expect(series.points[6].total == minutes(10))
    }

    @Test("A number-tracking Custom category with no numbers recorded falls back to a count")
    func customWithoutNumbers() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let vitamin = try phone.log.createCustomCategory(in: phone.family.id, name: "Vitamin D", mode: .moment, tracksNumber: true, unit: "drops")
        try phone.log.logCustomMoment(vitamin.id, for: baby.id, at: utc(2026, 3, 10, 7))

        let series = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).custom.first?.series)

        #expect(series.measure == .count)
        #expect(series.dailyAverage == nil)
    }

    @Test("A deleted Custom category still charts its Entries in range")
    func deletedCustomCategory() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let swaddle = try phone.log.createCustomCategory(in: phone.family.id, name: "Swaddle", mode: .moment)
        try phone.log.logCustomMoment(swaddle.id, for: baby.id, at: utc(2026, 3, 10, 7))
        try phone.log.deleteCustomCategory(swaddle.id)

        let custom = try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).custom

        #expect(custom.map(\.id) == [swaddle.id])
    }

    @Test("Deleted Entries and another Baby's Entries are left out")
    func deletedAndOtherBabyLeftOut() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let sibling = try phone.addBaby("Sky")
        let diaper = try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 7))
        try phone.log.updateEntry(diaper.id) { $0.deletedAt = phone.log.now }
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 1), end: utc(2026, 3, 10, 3))), for: sibling.id)

        #expect(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).isEmpty)
    }

    @Test("Deleted Moments are left out of a time chart's Moments")
    func deletedMomentsLeftOut() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 10, 6), end: utc(2026, 3, 10, 6, 15)),
        ], endedAt: utc(2026, 3, 10, 6, 15))), for: baby.id)
        let moment = try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 9, 8), sides: [.right]))), for: baby.id)
        try phone.log.updateEntry(moment.id) { $0.deletedAt = phone.log.now }

        let breastfeed = try #require(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).breastfeed)

        #expect(breastfeed.measure == .time)
        #expect(!breastfeed.hasMoments)
    }

    @Test("A wider range reaches further back")
    func widerRange() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 1, 12))

        #expect(try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: .utc).diaper == nil)
        let diaper = try #require(try phone.log.dailyCharts(for: baby.id, range: .fourteenDays, calendar: .utc).diaper)
        #expect(diaper.points.first { $0.total > 0 }?.day == utc(2026, 3, 1))
    }

    @Test("Days follow the calendar's time zone, including a 23-hour daylight saving day")
    func calendarDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        func local(_ day: Int, _ hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
        }
        let phone = try Phone(now: local(10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: local(7, 20), end: local(9, 1))), for: baby.id)
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: local(9, 23))

        let charts = try phone.log.dailyCharts(for: baby.id, range: .sevenDays, calendar: calendar)

        #expect(charts.days.last == local(10, 0))
        #expect(charts.diaper?.points.suffix(2).map(\.total) == [1, 0])
        #expect(charts.sleep?.points.suffix(4).map(\.total) == [hours(4), hours(23), hours(1), 0])
    }
}

private func hours(_ count: Double) -> TimeInterval { count * 3600 }

private func minutes(_ count: Double) -> TimeInterval { count * 60 }
