import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Daily patterns")
struct DailyPatternsTests {
    @Test("Seven days, oldest first, ending today, with now as today's minute")
    func days() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 14, 20))
        let baby = try phone.addBaby()

        let patterns = try phone.log.dailyPatterns(for: baby.id, calendar: .utc)

        #expect(patterns.days.map(\.day) == (4...10).map { utc(2026, 3, $0) })
        #expect(patterns.nowMinute == 14 * 60 + 20)
        #expect(patterns.isEmpty)
    }

    @Test("A Sleep across midnight ends at 1440 on the first day and starts at 0, continued, on the next")
    func sleepAcrossMidnight() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let sleep = try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 8, 21), end: utc(2026, 3, 9, 6, 30), location: .crib)), for: baby.id)

        let patterns = try phone.log.dailyPatterns(for: baby.id, calendar: .utc)

        let first = try #require(patterns.days[4].events.first)
        let second = try #require(patterns.days[5].events.first)
        #expect(first.mark == .timed(startMinute: 21 * 60, endMinute: 1440, continuedFromPreviousDay: false, isRunning: false))
        #expect(second.mark == .timed(startMinute: 0, endMinute: 6 * 60 + 30, continuedFromPreviousDay: true, isRunning: false))
        #expect(first.id != second.id)
        #expect([first, second].allSatisfy { $0.entryID == sleep.id && $0.kind == .sleep && $0.startedAt == utc(2026, 3, 8, 21) })
        #expect(first.detail == .sleep(duration: hours(9.5), location: .crib))
    }

    @Test("A Sleep that started before the first day shows only from that day's midnight")
    func sleepBeforeTheRange() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 3, 22), end: utc(2026, 3, 4, 5))), for: baby.id)
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 3, 1), end: utc(2026, 3, 3, 4))), for: baby.id)

        let patterns = try phone.log.dailyPatterns(for: baby.id, calendar: .utc)

        #expect(patterns.days[0].events.map(\.mark) == [.timed(startMinute: 0, endMinute: 5 * 60, continuedFromPreviousDay: true, isRunning: false)])
        #expect(patterns.days.dropFirst().allSatisfy { $0.events.isEmpty })
    }

    @Test("Running Sleep, Breastfeed, Pumping, and Custom timers run up to now, and only today's piece is running")
    func runningTimers() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let tummy = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)
        _ = try phone.log.startSleep(for: baby.id, at: utc(2026, 3, 9, 22))
        _ = try phone.log.startBreastfeed(for: baby.id, on: .left, at: utc(2026, 3, 10, 8, 30))
        _ = try phone.log.startPumping(for: baby.id, on: .both, at: utc(2026, 3, 10, 8, 45))
        try phone.log.log(.custom(CustomEntry(categoryID: tummy.id, timing: .timed(start: utc(2026, 3, 10, 8, 50), end: nil))), for: baby.id)

        let patterns = try phone.log.dailyPatterns(for: baby.id, calendar: .utc)

        #expect(patterns.days[5].events.map(\.mark) == [.timed(startMinute: 22 * 60, endMinute: 1440, continuedFromPreviousDay: false, isRunning: false)])
        let today = Dictionary(uniqueKeysWithValues: patterns.days[6].events.map { ($0.kind, $0) })
        #expect(today[.sleep]?.mark == .timed(startMinute: 0, endMinute: 540, continuedFromPreviousDay: true, isRunning: true))
        #expect(today[.breastfeed]?.mark == .timed(startMinute: 510, endMinute: 540, continuedFromPreviousDay: false, isRunning: true))
        #expect(today[.pumping]?.mark == .timed(startMinute: 525, endMinute: 540, continuedFromPreviousDay: false, isRunning: true))
        #expect(today[.custom]?.mark == .timed(startMinute: 530, endMinute: 540, continuedFromPreviousDay: false, isRunning: true))
        #expect(today[.sleep]?.detail == .sleep(duration: hours(11), location: nil))
        #expect(today[.breastfeed]?.detail == .breastfeed(duration: minutes(30), left: minutes(30), right: 0, sides: [.left]))
        #expect(today[.custom]?.detail == .custom(category: tummy, duration: minutes(10), value: nil))
    }

    @Test("A Breastfeed over two Sides draws as one stretch, and a paused one ends at its last Side")
    func breastfeedSides() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 10, 6), end: utc(2026, 3, 10, 6, 10)),
            Side(breast: .right, start: utc(2026, 3, 10, 6, 12), end: utc(2026, 3, 10, 6, 20)),
            Side(breast: .left, start: utc(2026, 3, 10, 6, 20), end: utc(2026, 3, 10, 6, 22)),
        ], endedAt: utc(2026, 3, 10, 6, 22))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(sides: [
            Side(breast: .right, start: utc(2026, 3, 10, 8), end: utc(2026, 3, 10, 8, 5)),
        ])), for: baby.id)

        let events = try phone.log.dailyPatterns(for: baby.id, calendar: .utc).days[6].events

        #expect(events.map(\.mark) == [
            .timed(startMinute: 360, endMinute: 382, continuedFromPreviousDay: false, isRunning: false),
            .timed(startMinute: 480, endMinute: 485, continuedFromPreviousDay: false, isRunning: false),
        ])
        #expect(events[0].detail == .breastfeed(duration: minutes(20), left: minutes(12), right: minutes(8), sides: [.left, .right]))
    }

    @Test("Moments and Timed entries of the same kind get dots and bars")
    func momentsAndTimed() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let baby = try phone.addBaby()
        let vitamin = try phone.log.createCustomCategory(in: phone.family.id, name: "Vitamin D", mode: .moment, tracksNumber: true, unit: "drop")
        let bath = try phone.log.createCustomCategory(in: phone.family.id, name: "Bath", mode: .timed)
        let half = Volume(milliliters: 60)
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 1), sides: [.left, .right, .left]))), for: baby.id)
        try phone.log.log(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: utc(2026, 3, 10, 2), end: utc(2026, 3, 10, 2, 15))], endedAt: utc(2026, 3, 10, 2, 15))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 3), amount: half, contents: .formula)), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 4), amount: half, start: utc(2026, 3, 10, 4), end: utc(2026, 3, 10, 4, 12))), for: baby.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 5), start: utc(2026, 3, 10, 5), end: utc(2026, 3, 10, 5))), for: baby.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 6), sides: [.both]), amounts: [.left: half, .right: half])), for: baby.id)
        try phone.log.log(.pumping(PumpingSession(sides: [Side(breast: .right, start: utc(2026, 3, 10, 7), end: utc(2026, 3, 10, 7, 20))], endedAt: utc(2026, 3, 10, 7, 20))), for: baby.id)
        try phone.log.logCustomMoment(vitamin.id, for: baby.id, value: 1, at: utc(2026, 3, 10, 8))
        try phone.log.log(.custom(CustomEntry(categoryID: bath.id, timing: .timed(start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 10)))), for: baby.id)
        try phone.log.logDiaperChange(for: baby.id, contents: .both, at: utc(2026, 3, 10, 10))

        let events = try phone.log.dailyPatterns(for: baby.id, calendar: .utc).days[6].events

        #expect(events.map(\.kind) == [.breastfeed, .breastfeed, .bottle, .bottle, .bottle, .pumping, .pumping, .custom, .custom, .diaper])
        #expect(events.map(\.mark) == [
            .moment(minute: 60),
            .timed(startMinute: 120, endMinute: 135, continuedFromPreviousDay: false, isRunning: false),
            .moment(minute: 180),
            .timed(startMinute: 240, endMinute: 252, continuedFromPreviousDay: false, isRunning: false),
            .moment(minute: 300),
            .moment(minute: 360),
            .timed(startMinute: 420, endMinute: 440, continuedFromPreviousDay: false, isRunning: false),
            .moment(minute: 480),
            .timed(startMinute: 540, endMinute: 550, continuedFromPreviousDay: false, isRunning: false),
            .moment(minute: 600),
        ])
        #expect(events.map(\.detail) == [
            .breastfeed(duration: nil, left: 0, right: 0, sides: [.left, .right]),
            .breastfeed(duration: minutes(15), left: minutes(15), right: 0, sides: [.left]),
            .bottle(duration: nil, amount: half, contents: .formula),
            .bottle(duration: minutes(12), amount: half, contents: nil),
            .bottle(duration: nil, amount: nil, contents: nil),
            .pumping(duration: nil, amount: Volume(milliliters: 120), sides: [.both]),
            .pumping(duration: minutes(20), amount: nil, sides: [.right]),
            .custom(category: vitamin, duration: nil, value: 1),
            .custom(category: bath, duration: minutes(10), value: nil),
            .diaper(.both),
        ])
    }

    @Test("Measurements, deleted Entries, and another Baby's Entries are left out")
    func leftOut() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let sibling = try phone.addBaby("Sky")
        try phone.log.log(.measurement(BabyMeasurement(at: utc(2026, 3, 10, 8), kind: .weight, value: 4.2)), for: baby.id)
        let diaper = try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 7))
        try phone.log.updateEntry(diaper.id) { $0.deletedAt = phone.log.now }
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 1), end: utc(2026, 3, 10, 3))), for: sibling.id)
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 3, 23, 59))

        #expect(try phone.log.dailyPatterns(for: baby.id, calendar: .utc).isEmpty)
        #expect(try !phone.log.dailyPatterns(for: sibling.id, calendar: .utc).isEmpty)
    }

    @Test("Minutes follow the calendar's wall clock, including across a 23-hour daylight saving day")
    func daylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        func local(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
        }
        let phone = try Phone(now: local(10, 9, 30))
        let baby = try phone.addBaby()
        try phone.log.log(.sleep(Sleep(start: local(7, 20), end: local(9, 1))), for: baby.id)
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: local(8, 4))

        let patterns = try phone.log.dailyPatterns(for: baby.id, calendar: calendar)

        #expect(patterns.days.last?.day == local(10, 0))
        #expect(patterns.nowMinute == 9 * 60 + 30)
        #expect(patterns.days[3].events.map(\.mark) == [.timed(startMinute: 20 * 60, endMinute: 1440, continuedFromPreviousDay: false, isRunning: false)])
        #expect(patterns.days[4].events.map(\.mark) == [
            .timed(startMinute: 0, endMinute: 1440, continuedFromPreviousDay: true, isRunning: false),
            .moment(minute: 4 * 60),
        ])
        #expect(patterns.days[5].events.map(\.mark) == [.timed(startMinute: 0, endMinute: 60, continuedFromPreviousDay: true, isRunning: false)])
        #expect(patterns.days[4].events.first?.detail == .sleep(duration: hours(28), location: nil))
    }
}

private func hours(_ count: Double) -> TimeInterval { count * 3600 }

private func minutes(_ count: Double) -> TimeInterval { count * 60 }
