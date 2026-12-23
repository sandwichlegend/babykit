import Foundation

/// A Baby's age on one day, in whole days, and the Corrected age when it applies.
public struct GrowthAge: Hashable, Sendable {
    public let days: Int
    /// Set for a Baby born more than 3 weeks before the due date, while younger than 24 months.
    /// Negative before the due date.
    public let correctedDays: Int?

    public init(days: Int, correctedDays: Int? = nil) {
        self.days = days
        self.correctedDays = correctedDays
    }

    /// The age growth is charted and compared at.
    public var chartedDays: Int { correctedDays ?? days }
}

extension Baby {
    static let bornEarlyAfterDays = 21

    /// How many days before the due date the Baby was born, when that is more than 3 weeks.
    public func daysBornEarly(calendar: Calendar = .current) -> Int? {
        guard let dueDate else { return nil }
        let early = Self.days(from: birthDate, to: dueDate, calendar: calendar)
        return early > Self.bornEarlyAfterDays ? early : nil
    }

    /// Ages count whole calendar days. Birth and due dates hold whatever time of day they were picked at,
    /// so both ends are taken to the start of their day first.
    public func growthAge(at date: Date, calendar: Calendar = .current) -> GrowthAge {
        let days = Self.days(from: birthDate, to: date, calendar: calendar)
        guard let early = daysBornEarly(calendar: calendar), Double(days) < GrowthReferences.whoUntilDays else {
            return GrowthAge(days: days)
        }
        return GrowthAge(days: days, correctedDays: days - early)
    }

    public func percentile(
        of measurement: BabyMeasurement,
        calendar: Calendar = .current,
        references: GrowthReferences = .bundled
    ) -> Percentile? {
        references.percentile(
            of: measurement.value,
            kind: measurement.kind,
            sex: sex,
            ageInDays: Double(growthAge(at: measurement.at, calendar: calendar).chartedDays)
        )
    }

    private static func days(from start: Date, to end: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
    }
}
