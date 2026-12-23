import BabylogCore
import Foundation
import Testing

@Suite("Overnight window")
struct OvernightWindowTests {
    let newYork: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    func newYork(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        newYork.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test("A clock time wraps into one day and reads its hour and minute")
    func clockTime() throws {
        #expect(ClockTime(hour: 19, minute: 30).minutesFromMidnight == 1170)
        #expect(ClockTime(minutesFromMidnight: -30) == ClockTime(hour: 23, minute: 30))
        #expect(ClockTime(minutesFromMidnight: 1500) == ClockTime(hour: 1))
        #expect(ClockTime(hour: 6, minute: 45).hour == 6)
        #expect(ClockTime(hour: 6, minute: 45).minute == 45)
        #expect(ClockTime(hour: 7) < ClockTime(hour: 19))
        #expect(ClockTime(from: utc(2026, 3, 10, 21, 15), in: .utc) == ClockTime(hour: 21, minute: 15))
        #expect(ClockTime(hour: 21, minute: 15).date(on: utc(2026, 3, 10, 9), in: .utc) == utc(2026, 3, 10, 21, 15))

        let encoded = try JSONEncoder().encode(ClockTime(hour: 19))
        #expect(String(decoding: encoded, as: UTF8.self) == "1140")
        #expect(try JSONDecoder().decode(ClockTime.self, from: Data("1500".utf8)) == ClockTime(hour: 1))
    }

    @Test("A time the clocks skip moves forward to the next one that exists")
    func clockTimeInSpringForwardGap() {
        #expect(ClockTime(hour: 2, minute: 30).date(on: newYork(2026, 3, 8), in: newYork) == newYork(2026, 3, 8, 3))
    }

    @Test("A calendar day steps across months and years and starts at midnight")
    func calendarDay() {
        let day = CalendarDay(year: 2026, month: 12, day: 31)
        #expect(day.adding(days: 1, in: .utc) == CalendarDay(year: 2027, month: 1, day: 1))
        #expect(CalendarDay(year: 2026, month: 3, day: 1).adding(days: -1, in: .utc) == CalendarDay(year: 2026, month: 2, day: 28))
        #expect(day.startOfDay(in: .utc) == utc(2026, 12, 31))
        #expect(CalendarDay(utc(2026, 3, 10, 23, 59), in: .utc) == CalendarDay(year: 2026, month: 3, day: 10))
        #expect(CalendarDay(year: 2026, month: 3, day: 9) < CalendarDay(year: 2026, month: 3, day: 10))
    }

    @Test(
        "The default Overnight runs from 7 PM up to 7 AM",
        arguments: [(19, 0, true), (18, 59, false), (0, 0, true), (6, 59, true), (7, 0, false), (12, 0, false)]
    )
    func defaultContains(hour: Int, minute: Int, contained: Bool) {
        #expect(OvernightWindow.default.contains(utc(2026, 3, 10, hour, minute), in: .utc) == contained)
        #expect(OvernightWindow.default.crossesMidnight)
    }

    @Test("A same-day Overnight contains only the hours between its start and end")
    func sameDayContains() {
        let window = OvernightWindow(start: ClockTime(hour: 1), end: ClockTime(hour: 7))
        #expect(!window.crossesMidnight)
        #expect(window.contains(utc(2026, 3, 10, 1), in: .utc))
        #expect(window.contains(utc(2026, 3, 10, 6, 59), in: .utc))
        #expect(!window.contains(utc(2026, 3, 10, 0, 59), in: .utc))
        #expect(!window.contains(utc(2026, 3, 10, 7), in: .utc))
        #expect(!window.contains(utc(2026, 3, 10, 22), in: .utc))
    }

    @Test("An Overnight that starts and ends at the same time reads as the default")
    func zeroLengthWindow() {
        let window = OvernightWindow(start: ClockTime(hour: 8), end: ClockTime(hour: 8))
        #expect(window.contains(utc(2026, 3, 10, 22), in: .utc))
        #expect(!window.contains(utc(2026, 3, 10, 12), in: .utc))
        #expect(window.interval(anchoredToEveningOf: utc(2026, 3, 10), in: .utc) == DateInterval(start: utc(2026, 3, 10, 19), end: utc(2026, 3, 11, 7)))
        #expect(window.daytimeInterval(on: utc(2026, 3, 10), in: .utc) == DateInterval(start: utc(2026, 3, 10, 7), end: utc(2026, 3, 10, 19)))
    }

    @Test("Each Overnight belongs to the evening it starts, and Daytime fills the rest")
    func intervals() {
        let custom = OvernightWindow(start: ClockTime(hour: 20, minute: 30), end: ClockTime(hour: 6, minute: 15))
        #expect(custom.interval(anchoredToEveningOf: utc(2026, 3, 10, 15), in: .utc) == DateInterval(start: utc(2026, 3, 10, 20, 30), end: utc(2026, 3, 11, 6, 15)))
        #expect(custom.daytimeInterval(on: utc(2026, 3, 10), in: .utc) == DateInterval(start: utc(2026, 3, 10, 6, 15), end: utc(2026, 3, 10, 20, 30)))

        let sameDay = OvernightWindow(start: ClockTime(hour: 1), end: ClockTime(hour: 7))
        #expect(sameDay.interval(anchoredToEveningOf: utc(2026, 3, 10), in: .utc) == DateInterval(start: utc(2026, 3, 10, 1), end: utc(2026, 3, 10, 7)))
        #expect(sameDay.daytimeInterval(on: utc(2026, 3, 10), in: .utc) == DateInterval(start: utc(2026, 3, 10, 7), end: utc(2026, 3, 11, 1)))
    }

    @Test(
        "The current Overnight is the one running, else the last to end, until the next starts",
        arguments: [
            (utc(2026, 3, 10, 22), utc(2026, 3, 10)),
            (utc(2026, 3, 11, 3), utc(2026, 3, 10)),
            (utc(2026, 3, 11, 9), utc(2026, 3, 10)),
            (utc(2026, 3, 11, 18, 59), utc(2026, 3, 10)),
            (utc(2026, 3, 11, 19), utc(2026, 3, 11)),
        ]
    )
    func currentOvernight(now: Date, evening: Date) {
        let current = OvernightWindow.default.currentOvernightInterval(at: now, in: .utc)
        #expect(current.anchorDay == evening)
        #expect(current.interval == OvernightWindow.default.interval(anchoredToEveningOf: evening, in: .utc))
    }

    @Test(
        "The current Daytime is the one running, else the last to end, until the next starts",
        arguments: [
            (utc(2026, 3, 10, 9), utc(2026, 3, 10)),
            (utc(2026, 3, 10, 22), utc(2026, 3, 10)),
            (utc(2026, 3, 11, 3), utc(2026, 3, 10)),
            (utc(2026, 3, 11, 7), utc(2026, 3, 11)),
        ]
    )
    func currentDaytime(now: Date, day: Date) {
        let current = OvernightWindow.default.currentDaytimeInterval(at: now, in: .utc)
        #expect(current.anchorDay == day)
        #expect(current.interval == OvernightWindow.default.daytimeInterval(on: day, in: .utc))
    }

    @Test("An Overnight across a clock change keeps its wall-clock ends")
    func daylightSaving() {
        let fallBack = OvernightWindow.default.interval(anchoredToEveningOf: newYork(2026, 10, 31), in: newYork)
        #expect(fallBack.start == newYork(2026, 10, 31, 19))
        #expect(fallBack.end == newYork(2026, 11, 1, 7))
        #expect(fallBack.duration == 13 * 3600)

        let springForward = OvernightWindow.default.interval(anchoredToEveningOf: newYork(2026, 3, 7), in: newYork)
        #expect(springForward.duration == 11 * 3600)
        #expect(OvernightWindow.default.contains(newYork(2026, 3, 8, 3, 30), in: newYork))
    }

    @Test("A Sleep is night sleep when it starts in the Family's Overnight", arguments: [(19, 30, SleepPeriod.nap), (20, 0, .night), (5, 59, .night), (6, 0, .nap)])
    func sleepPeriod(hour: Int, minute: Int, period: SleepPeriod) {
        let overnight = OvernightWindow(start: ClockTime(hour: 20), end: ClockTime(hour: 6))
        #expect(Sleep(start: utc(2026, 3, 10, hour, minute)).period(overnight: overnight, in: .utc) == period)
    }

    @Test("A Family starts with the default Overnight, which still splits naps from night sleep")
    func defaultSettings() {
        #expect(FamilySettings().overnight == .default)
        #expect(Sleep(start: utc(2026, 3, 10, 19, 30)).period(overnight: FamilySettings().overnight, in: .utc) == .night)
    }
}
