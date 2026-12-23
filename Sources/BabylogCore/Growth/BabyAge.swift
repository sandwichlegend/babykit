import Foundation

/// How old a Baby is on one day, in the units parents count in: weeks and days under 3 months,
/// months and days under 2 years, then years and months.
public enum BabyAge: Hashable, Sendable {
    case beforeStart
    case newborn
    case weeksAndDays(weeks: Int, days: Int)
    case monthsAndDays(months: Int, days: Int)
    case yearsAndMonths(years: Int, months: Int)

    /// Counts calendar months, which end early in a short month: a Baby born Jan 31 turns 3 months on Apr 30.
    public init(from start: Date, to end: Date, calendar: Calendar = .current) {
        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.startOfDay(for: end)
        guard endDay > startDay else {
            self = endDay == startDay ? .newborn : .beforeStart
            return
        }
        let components = calendar.dateComponents([.year, .month, .day], from: startDay, to: endDay)
        let years = components.year ?? 0
        let months = years * 12 + (components.month ?? 0)
        if months < 3 {
            let days = calendar.dateComponents([.day], from: startDay, to: endDay).day ?? 0
            self = .weeksAndDays(weeks: days / 7, days: days % 7)
        } else if years < 2 {
            self = .monthsAndDays(months: months, days: components.day ?? 0)
        } else {
            self = .yearsAndMonths(years: years, months: components.month ?? 0)
        }
    }

    /// The age in words with zero units left out, such as "6 weeks, 2 days" or "2 years". `nil` before the start and on day 0.
    public func formattedComponents(calendar: Calendar = .current) -> String? {
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        formatter.zeroFormattingBehavior = .dropAll
        switch self {
        case .beforeStart, .newborn:
            return nil
        case .weeksAndDays(let weeks, let days):
            formatter.allowedUnits = [.weekOfMonth, .day]
            return formatter.string(from: DateComponents(day: days, weekOfMonth: weeks))
        case .monthsAndDays(let months, let days):
            formatter.allowedUnits = [.month, .day]
            return formatter.string(from: DateComponents(month: months, day: days))
        case .yearsAndMonths(let years, let months):
            formatter.allowedUnits = [.year, .month]
            return formatter.string(from: DateComponents(year: years, month: months))
        }
    }
}

extension Baby {
    public func age(at date: Date, calendar: Calendar = .current) -> BabyAge {
        BabyAge(from: birthDate, to: date, calendar: calendar)
    }

    /// The Corrected age, counted from the due date, for a Baby born more than 3 weeks early and younger than 24 months.
    public func correctedAge(at date: Date, calendar: Calendar = .current) -> BabyAge? {
        guard let dueDate, growthAge(at: date, calendar: calendar).correctedDays != nil else { return nil }
        return BabyAge(from: dueDate, to: date, calendar: calendar)
    }
}
