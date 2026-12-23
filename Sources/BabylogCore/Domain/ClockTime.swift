import Foundation

/// A wall-clock time of day, to the minute, with no date or time zone.
public struct ClockTime: Hashable, Sendable, Comparable {
    public static let minutesPerDay = 24 * 60

    /// Always in `0..<1440`.
    public let minutesFromMidnight: Int

    public init(minutesFromMidnight: Int) {
        self.minutesFromMidnight = (minutesFromMidnight % Self.minutesPerDay + Self.minutesPerDay) % Self.minutesPerDay
    }

    public init(hour: Int, minute: Int = 0) {
        self.init(minutesFromMidnight: hour * 60 + minute)
    }

    public init(from date: Date, in calendar: Calendar) {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        self.init(hour: components.hour ?? 0, minute: components.minute ?? 0)
    }

    public var hour: Int { minutesFromMidnight / 60 }
    public var minute: Int { minutesFromMidnight % 60 }

    /// This time on the calendar day of `day`. A time a DST change skips moves forward to the next one that exists.
    public func date(on day: Date, in calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: day)
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start, matchingPolicy: .nextTime)
            ?? start.addingTimeInterval(TimeInterval(minutesFromMidnight * 60))
    }

    public static func < (lhs: ClockTime, rhs: ClockTime) -> Bool {
        lhs.minutesFromMidnight < rhs.minutesFromMidnight
    }
}

extension ClockTime: Codable {
    public init(from decoder: any Decoder) throws {
        self.init(minutesFromMidnight: try decoder.singleValueContainer().decode(Int.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(minutesFromMidnight)
    }
}

/// A date on the calendar with no time, so it names the same day in every time zone.
public struct CalendarDay: Hashable, Sendable, Codable, Comparable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, in calendar: Calendar) {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: components.year ?? 1, month: components.month ?? 1, day: components.day ?? 1)
    }

    // Noon, because some time zones skip midnight on the day their clocks change.
    private func noon(in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    public func startOfDay(in calendar: Calendar) -> Date {
        calendar.startOfDay(for: noon(in: calendar))
    }

    public func adding(days: Int, in calendar: Calendar) -> CalendarDay {
        CalendarDay(calendar.date(byAdding: .day, value: days, to: noon(in: calendar))!, in: calendar)
    }

    /// How many days after `other` it is, negative when it comes before.
    public func days(since other: CalendarDay, in calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: other.noon(in: calendar), to: noon(in: calendar)).day!
    }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

/// The Family's Overnight: the clock window that makes a Sleep night sleep and bounds Overnight Goals.
/// Daytime is the rest of the day. Each Overnight belongs to the evening it starts.
public struct OvernightWindow: Hashable, Sendable, Codable {
    public var start: ClockTime
    public var end: ClockTime

    public init(start: ClockTime, end: ClockTime) {
        self.start = start
        self.end = end
    }

    public static let `default` = OvernightWindow(start: ClockTime(hour: 19), end: ClockTime(hour: 7))

    public var crossesMidnight: Bool { start > end }

    // A window that starts and ends at the same time has no length, so it reads as the default instead.
    private var effective: OvernightWindow { start == end ? .default : self }

    public func contains(_ date: Date, in calendar: Calendar) -> Bool {
        let window = effective
        let time = ClockTime(from: date, in: calendar)
        return window.crossesMidnight
            ? window.start <= time || time < window.end
            : window.start <= time && time < window.end
    }

    /// The Overnight that starts on the evening of `day`.
    public func interval(anchoredToEveningOf day: Date, in calendar: Calendar) -> DateInterval {
        let window = effective
        let start = window.start.date(on: day, in: calendar)
        let endDay = window.end > window.start ? day : calendar.date(byAdding: .day, value: 1, to: day)!
        return DateInterval(start: start, end: window.end.date(on: endDay, in: calendar))
    }

    /// The Daytime that starts when the Overnight ends on `day`.
    public func daytimeInterval(on day: Date, in calendar: Calendar) -> DateInterval {
        let window = effective
        let start = window.end.date(on: day, in: calendar)
        let endDay = window.start > window.end ? day : calendar.date(byAdding: .day, value: 1, to: day)!
        return DateInterval(start: start, end: window.start.date(on: endDay, in: calendar))
    }

    /// The latest Overnight that has started by `now`: the one running, else the last one to end.
    public func currentOvernightInterval(at now: Date, in calendar: Calendar) -> (anchorDay: Date, interval: DateInterval) {
        latest(at: now, in: calendar) { interval(anchoredToEveningOf: $0, in: calendar) }
    }

    /// The latest Daytime that has started by `now`: the one running, else the last one to end.
    public func currentDaytimeInterval(at now: Date, in calendar: Calendar) -> (anchorDay: Date, interval: DateInterval) {
        latest(at: now, in: calendar) { daytimeInterval(on: $0, in: calendar) }
    }

    // Every window starts within its anchor day, so today's has started or yesterday's has.
    private func latest(
        at now: Date,
        in calendar: Calendar,
        _ interval: (Date) -> DateInterval
    ) -> (anchorDay: Date, interval: DateInterval) {
        let today = calendar.startOfDay(for: now)
        let todays = interval(today)
        if todays.start <= now { return (today, todays) }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        return (yesterday, interval(yesterday))
    }
}
