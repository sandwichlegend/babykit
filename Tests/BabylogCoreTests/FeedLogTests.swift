import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Feed logs")
struct FeedLogTests {
    @Test("Rows are grouped by day, newest day first and newest row first, across all history")
    func groupedByDay() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        for start in [utc(2026, 3, 10, 7), utc(2026, 3, 10, 8), utc(2026, 1, 2, 6)] {
            try phone.log.log(.bottle(BottleFeed(at: start, amount: Volume(milliliters: 90))), for: baby.id)
        }

        let log = try phone.log.bottleLog(for: baby.id, range: .sevenDays, calendar: .utc)

        #expect(log.days.map(\.day) == [utc(2026, 3, 10), utc(2026, 1, 2)])
        #expect(log.days[0].rows.map(\.startedAt) == [utc(2026, 3, 10, 8), utc(2026, 3, 10, 7)])
    }

    @Test("A timed Breastfeed keeps each Side's time in the order fed, a Continue's repeat Side included, and a running one runs to now")
    func breastfeedSides() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(
            .breastfeed(
                Breastfeed(
                    sides: [
                        Side(breast: .left, start: utc(2026, 3, 10, 6), end: utc(2026, 3, 10, 6, 10)),
                        Side(breast: .right, start: utc(2026, 3, 10, 6, 10), end: utc(2026, 3, 10, 6, 15)),
                        Side(breast: .left, start: utc(2026, 3, 10, 6, 30), end: utc(2026, 3, 10, 6, 36)),
                    ], endedAt: utc(2026, 3, 10, 6, 36))), for: baby.id)
        _ = try phone.log.startBreastfeed(for: baby.id, on: .right, at: utc(2026, 3, 10, 8, 48))
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 3), sides: [.right, .left]))), for: baby.id)

        let rows = try phone.log.breastfeedLog(for: baby.id, range: .sevenDays, calendar: .utc).days.flatMap(\.rows)

        #expect(
            rows.map(\.content) == [
                .timed(segments: [SideSegment(breast: .right, duration: minutes(12))], total: minutes(12), isRunning: true),
                .timed(
                    segments: [
                        SideSegment(breast: .left, duration: minutes(10)),
                        SideSegment(breast: .right, duration: minutes(5)),
                        SideSegment(breast: .left, duration: minutes(6)),
                    ],
                    total: minutes(21),
                    isRunning: false
                ),
                .moment(sides: [.right, .left]),
            ])
    }

    @Test("Stats cover the range, leaving Moments and a running feed out of the times, while the log keeps all history")
    func breastfeedStats() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(
            .breastfeed(
                Breastfeed(
                    sides: [
                        Side(breast: .left, start: utc(2026, 3, 10, 6), end: utc(2026, 3, 10, 6, 10)),
                        Side(breast: .right, start: utc(2026, 3, 10, 6, 10), end: utc(2026, 3, 10, 6, 15)),
                    ], endedAt: utc(2026, 3, 10, 6, 15))), for: baby.id)
        try phone.log.log(
            .breastfeed(
                Breastfeed(
                    sides: [
                        Side(breast: .right, start: utc(2026, 3, 8, 6), end: utc(2026, 3, 8, 6, 25))
                    ], endedAt: utc(2026, 3, 8, 6, 25))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 9, 3), sides: [.left]))), for: baby.id)
        try phone.log.log(
            .breastfeed(
                Breastfeed(
                    sides: [
                        Side(breast: .left, start: utc(2026, 2, 20, 6), end: utc(2026, 2, 20, 7))
                    ], endedAt: utc(2026, 2, 20, 7))), for: baby.id)
        _ = try phone.log.startBreastfeed(for: baby.id, on: .left, at: utc(2026, 3, 10, 8, 30))

        let week = try phone.log.breastfeedLog(for: baby.id, range: .sevenDays, calendar: .utc)

        #expect(week.stats.feeds == 4)
        #expect(week.stats.averageDuration == minutes(20))
        #expect(week.stats.longestDuration == minutes(25))
        #expect(week.stats.leftTotal == minutes(10))
        #expect(week.stats.rightTotal == minutes(30))
        #expect(week.days.flatMap(\.rows).count == 5)

        let month = try phone.log.breastfeedLog(for: baby.id, range: .thirtyDays, calendar: .utc)
        #expect(month.stats.feeds == 5)
        #expect(month.stats.longestDuration == hours(1))
    }

    @Test("Bars share the longest feed of the last 30 days as full width, so an older, longer one runs past it")
    func thirtyDayScale() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        for (start, length) in [(utc(2026, 1, 5, 6), 60.0), (utc(2026, 3, 9, 6), 20.0), (utc(2026, 3, 10, 6), 15.0)] {
            try phone.log.log(
                .breastfeed(
                    Breastfeed(
                        sides: [
                            Side(breast: .left, start: start, end: start.addingTimeInterval(minutes(length)))
                        ], endedAt: start.addingTimeInterval(minutes(length)))), for: baby.id)
        }
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 1, 5, 6), amount: Volume(milliliters: 150))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 9, 6), amount: Volume(milliliters: 90))), for: baby.id)

        let breastfeed = try phone.log.breastfeedLog(for: baby.id, range: .sevenDays, calendar: .utc)
        let bottle = try phone.log.bottleLog(for: baby.id, range: .sevenDays, calendar: .utc)

        #expect(breastfeed.scaleMax == minutes(20))
        #expect(breastfeed.days.last?.rows.first?.content == .timed(segments: [SideSegment(breast: .left, duration: hours(1))], total: hours(1), isRunning: false))
        #expect(bottle.scaleMaxMilliliters == 90)

        let quiet = try phone.addBaby("Sky")
        try phone.log.log(
            .breastfeed(
                Breastfeed(
                    sides: [
                        Side(breast: .left, start: utc(2026, 1, 5, 6), end: utc(2026, 1, 5, 6, 25))
                    ], endedAt: utc(2026, 1, 5, 6, 25))), for: quiet.id)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 9, 3), sides: [.left]))), for: quiet.id)

        #expect(try phone.log.breastfeedLog(for: quiet.id, range: .sevenDays, calendar: .utc).scaleMax == minutes(25))
        #expect(try phone.log.bottleLog(for: quiet.id, range: .sevenDays, calendar: .utc).scaleMaxMilliliters == 0)
    }

    @Test("A Bottle feed with no amount, or an amount of zero, is a row with no amount, left out of the averages")
    func bottleWithoutAmount() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 1), amount: Volume(milliliters: 120), contents: .formula)), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 4), amount: Volume(milliliters: 90))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 6), contents: .breastMilk)), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 7), amount: Volume(milliliters: 0))), for: baby.id)

        let log = try phone.log.bottleLog(for: baby.id, range: .sevenDays, calendar: .utc)

        #expect(log.stats.feeds == 4)
        #expect(log.stats.averageVolume == Volume(milliliters: 105))
        #expect(log.stats.largestVolume == Volume(milliliters: 120))
        #expect(log.days[0].rows.map(\.amount) == [nil, nil, Volume(milliliters: 90), Volume(milliliters: 120)])
        #expect(log.days[0].rows.map(\.contents) == [nil, .breastMilk, nil, .formula])
    }

    @Test("Deleted Entries and another Baby's are left out, and notes come along")
    func deletedAndNotes() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let sibling = try phone.addBaby("Sky")
        let kept = try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 1), amount: Volume(milliliters: 120))), for: baby.id)
        try phone.log.updateEntry(kept.id) { $0.notes = "Spat up a little" }
        let deleted = try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 2), amount: Volume(milliliters: 60))), for: baby.id)
        try phone.log.updateEntry(deleted.id) { $0.deletedAt = phone.log.now }
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 3), amount: Volume(milliliters: 30))), for: sibling.id)

        let rows = try phone.log.bottleLog(for: baby.id, range: .sevenDays, calendar: .utc).days.flatMap(\.rows)

        #expect(rows.map(\.id) == [kept.id])
        #expect(rows.first?.notes == "Spat up a little")
    }

    @Test("A Pumping row has each breast's amount, Left, Right, then Both, and each Side's time in the order pumped")
    func pumpingRows() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(
            .pumping(
                PumpingSession(
                    sides: [
                        Side(breast: .right, start: utc(2026, 3, 10, 5), end: utc(2026, 3, 10, 5, 10)),
                        Side(breast: .left, start: utc(2026, 3, 10, 5, 10), end: utc(2026, 3, 10, 5, 22)),
                        Side(breast: .both, start: utc(2026, 3, 10, 5, 30), end: utc(2026, 3, 10, 5, 35)),
                    ],
                    amounts: [.both: Volume(milliliters: 20), .right: Volume(milliliters: 50), .left: Volume(milliliters: 60)],
                    endedAt: utc(2026, 3, 10, 5, 35)
                )), for: baby.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 7), sides: [.both]), amounts: [.both: Volume(milliliters: 90)])), for: baby.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 8), sides: [.left]))), for: baby.id)

        let rows = try phone.log.pumpingLog(for: baby.id, range: .sevenDays, calendar: .utc).days.flatMap(\.rows)

        #expect(rows.map(\.totalAmount) == [nil, Volume(milliliters: 90), Volume(milliliters: 130)])
        #expect(
            rows[2].amounts == [
                PumpingLog.AmountSegment(breast: .left, volume: Volume(milliliters: 60)),
                PumpingLog.AmountSegment(breast: .right, volume: Volume(milliliters: 50)),
                PumpingLog.AmountSegment(breast: .both, volume: Volume(milliliters: 20)),
            ])
        #expect(
            rows[2].timing
                == .timed(
                    segments: [
                        SideSegment(breast: .right, duration: minutes(10)),
                        SideSegment(breast: .left, duration: minutes(12)),
                        SideSegment(breast: .both, duration: minutes(5)),
                    ],
                    total: minutes(27),
                    isRunning: false
                ))
        #expect(rows[1].timing == .moment(sides: [.both]))
        #expect(rows[1].amounts == [PumpingLog.AmountSegment(breast: .both, volume: Volume(milliliters: 90))])
        #expect(rows[0].amounts.isEmpty)
    }

    @Test("Pumping stats cover the range, and its amount and time bars each take the largest of the last 30 days as full width")
    func pumpingStatsAndScales() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        func session(_ start: Date, minutes length: Double, milliliters: Double?) throws {
            let end = start.addingTimeInterval(minutes(length))
            try phone.log.log(
                .pumping(
                    PumpingSession(
                        sides: [Side(breast: .both, start: start, end: end)],
                        amounts: milliliters.map { [.both: Volume(milliliters: $0)] } ?? [:],
                        endedAt: end
                    )), for: baby.id)
        }
        try session(utc(2026, 1, 5, 6), minutes: 40, milliliters: 200)
        try session(utc(2026, 2, 20, 6), minutes: 30, milliliters: 80)
        try session(utc(2026, 3, 9, 6), minutes: 20, milliliters: 120)
        try session(utc(2026, 3, 10, 6), minutes: 10, milliliters: nil)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 7), sides: [.left]), amounts: [.left: Volume(milliliters: 60)])), for: baby.id)

        let log = try phone.log.pumpingLog(for: baby.id, range: .sevenDays, calendar: .utc)

        #expect(log.stats.sessions == 3)
        #expect(log.stats.averageVolume == Volume(milliliters: 90))
        #expect(log.stats.largestVolume == Volume(milliliters: 120))
        #expect(log.stats.averageDuration == minutes(15))
        #expect(log.stats.longestDuration == minutes(20))
        #expect(log.volumeScaleMaxMilliliters == 120)
        #expect(log.durationScaleMax == minutes(30))
        #expect(log.days.flatMap(\.rows).count == 5)
    }
}

private func hours(_ count: Double) -> TimeInterval { count * 3600 }

private func minutes(_ count: Double) -> TimeInterval { count * 60 }
