import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("The last 7 days")
struct RecentDaysTests {
    @Test("Entries are grouped by day, newest day and newest Entry first")
    func groupedByDay() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        let yesterdayMorning = try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 9, 6))
        let todayMorning = try phone.log.logDiaperChange(for: baby.id, contents: .dirty, at: utc(2026, 3, 10, 7))
        let todayEvening = try phone.log.logDiaperChange(for: baby.id, contents: .both, at: utc(2026, 3, 10, 20))

        let days = try phone.log.recentDays(for: baby.id, calendar: .utc)

        #expect(days == [
            DayEntries(day: utc(2026, 3, 10), entries: [todayEvening, todayMorning]),
            DayEntries(day: utc(2026, 3, 9), entries: [yesterdayMorning]),
        ])
    }

    @Test("The list reaches back to the start of the day 6 days ago and no further")
    func sevenDayWindow() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        let firstMinute = try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 4, 0, 0))
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 3, 23, 59))

        let days = try phone.log.recentDays(for: baby.id, calendar: .utc)

        #expect(days == [DayEntries(day: utc(2026, 3, 4), entries: [firstMinute])])
    }

    @Test("The window moves forward as days pass")
    func windowFollowsTheClock() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 4, 12))

        phone.clock.set(utc(2026, 3, 11, 0, 1))

        #expect(try phone.log.recentDays(for: baby.id, calendar: .utc).isEmpty)
    }

    @Test("Days follow the calendar they are asked in")
    func daysFollowCalendar() throws {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        let entry = try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 16))

        let days = try phone.log.recentDays(for: baby.id, calendar: tokyo)

        #expect(days == [DayEntries(day: utc(2026, 3, 10, 15), entries: [entry])])
    }

    @Test("Each Baby has its own list")
    func perBaby() throws {
        let phone = try Phone()
        let robin = try phone.addBaby("Robin")
        let sam = try phone.addBaby("Sam")
        let robins = try phone.log.logDiaperChange(for: robin.id, contents: .wet)

        #expect(try phone.log.recentDays(for: robin.id, calendar: .utc).flatMap(\.entries) == [robins])
        #expect(try phone.log.recentDays(for: sam.id, calendar: .utc).isEmpty)
    }

    @Test("The list holds every kind of Entry")
    func everyKind() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        let sleep = try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 13), end: utc(2026, 3, 10, 14))), for: baby.id)
        let diaper = try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 12))

        #expect(try phone.log.recentDays(for: baby.id, calendar: .utc).flatMap(\.entries) == [sleep, diaper])
    }

    @Test("A deleted Entry is left out")
    func deletedEntriesAreLeftOut() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let entry = try phone.log.logDiaperChange(for: baby.id, contents: .wet)

        try phone.log.updateEntry(entry.id) { $0.deletedAt = phone.log.now }

        #expect(try phone.log.recentDays(for: baby.id, calendar: .utc).isEmpty)
    }

    @Test("Running Timed entries are listed until they end")
    func runningEntries() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        let sleep = try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 20))), for: baby.id)
        try phone.log.logDiaperChange(for: baby.id, contents: .wet)

        #expect(try phone.log.runningEntries(for: baby.id) == [sleep])

        try phone.log.updateEntry(sleep.id) { $0.payload = .sleep(Sleep(start: utc(2026, 3, 10, 20), end: utc(2026, 3, 10, 21))) }

        #expect(try phone.log.runningEntries(for: baby.id).isEmpty)
    }

    @Test("A running timer stays out of the log until it ends")
    func runningTimersJoinTheLogWhenTheyEnd() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 21))
        let baby = try phone.addBaby()
        let diaper = try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 20))
        guard case .started(let sleep) = try phone.log.startTimer(.sleep(Sleep(start: utc(2026, 3, 10, 21))), for: baby.id) else {
            Issue.record("Sleep did not start")
            return
        }

        #expect(try phone.log.recentDays(for: baby.id, calendar: .utc) == [DayEntries(day: utc(2026, 3, 10), entries: [diaper])])

        phone.clock.set(utc(2026, 3, 10, 22))
        let ended = try phone.log.perform(.end, on: sleep.id)

        #expect(try phone.log.recentDays(for: baby.id, calendar: .utc) == [DayEntries(day: utc(2026, 3, 10), entries: [ended, diaper])])
    }
}
