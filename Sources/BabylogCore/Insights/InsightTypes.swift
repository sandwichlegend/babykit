import Foundation

/// The routines a Highlight can describe, in the order they win: Diaper changes first, Sleep last.
public enum HighlightRoutine: Int, Hashable, Sendable, Codable, CaseIterable, Comparable {
    case diapers
    case feeding
    case pumping
    case sleep

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Whether a measure is sampled once per calendar day or once per Overnight, attributed to the evening it starts.
public enum HighlightPeriod: String, Hashable, Sendable, Codable {
    case day
    case night
}

/// One thing a Highlight can compare. Declared in the order a routine's measures win ties.
public enum HighlightMeasure: String, Hashable, Sendable, Codable, CaseIterable {
    case wetDiapers
    case dirtyDiapers
    case totalDiapers
    case totalFeeds
    case breastfeeds
    case bottleFeeds
    case overnightBreastfeeds
    case overnightBottles
    case breastfeedInterval
    case bottleInterval
    case bottleAmount
    case breastfeedTime
    case bottleTime
    case pumpedVolume
    case firstOvernightSleep
    case dailySleep

    public var routine: HighlightRoutine {
        switch self {
        case .wetDiapers, .dirtyDiapers, .totalDiapers: .diapers
        case .totalFeeds, .breastfeeds, .bottleFeeds, .overnightBreastfeeds, .overnightBottles, .breastfeedInterval, .bottleInterval, .bottleAmount, .breastfeedTime, .bottleTime: .feeding
        case .pumpedVolume: .pumping
        case .firstOvernightSleep, .dailySleep: .sleep
        }
    }

    func change(from reference: Double, to value: Double) -> Double {
        let difference = value - reference
        return switch self {
        case .breastfeedTime, .bottleTime: difference.remainder(dividingBy: InsightTime.day)
        default: difference
        }
    }

    public var period: HighlightPeriod {
        switch self {
        case .overnightBreastfeeds, .overnightBottles, .firstOvernightSleep: .night
        default: .day
        }
    }
}

public enum HighlightDirection: String, Hashable, Sendable, Codable {
    case up
    case down
}

/// One day or night of a measure. `value` is `nil` when that period wasn't logged well enough to count, never a zero.
public struct HighlightSample: Hashable, Sendable, Codable {
    /// The start of the calendar day, or of the day whose evening the Overnight starts.
    public var day: Date
    public var value: Double?
    /// One of the last four periods, rather than the week before them.
    public var isRecent: Bool
    /// Recent, and outside the usual range in the observation's direction.
    public var standsOut: Bool
    public var label: String?
}

/// One measure that changed on at least three of the last four days or nights, with the values a chart needs to show it.
public struct HighlightObservation: Hashable, Sendable, Codable, Identifiable {
    public var measure: HighlightMeasure
    public var direction: HighlightDirection
    /// Oldest first: the seven baseline periods, then the four recent ones.
    public var samples: [HighlightSample]
    public var usualLow: Double
    public var usualHigh: Double
    /// The median of the recent values that were logged, which a later dismissal compares against.
    public var recentLevel: Double
    /// How far past the usual range a value has to be to stand out, in the measure's own unit.
    public var margin: Double
    /// Such as "Fewer wet diapers".
    public var title: String
    /// Such as "4 a day on 3 of the last 4 days, against a usual 6–8".
    public var detail: String
    /// Such as "6–8 a day".
    public var usualLabel: String
    public var destination: InsightDestination { measure.destination }

    public var id: String { "\(measure.rawValue).\(direction.rawValue)" }
}

public enum InsightFeedingKind: String, Hashable, Sendable, Codable, CaseIterable {
    case breastfeed
    case bottle
    case pumping
}

/// Where opening a Highlight's evidence goes.
public enum InsightDestination: Hashable, Sendable, Codable {
    case feedingDetail(InsightFeedingKind)
    case chart(EntryKind)
}

/// The one recurring change Data shows at its top. The first observation won the ranking; the rest changed on the same days.
public struct Highlight: Hashable, Sendable, Codable, Identifiable {
    public var lead: HighlightObservation
    public var related: [HighlightObservation]
    public var observations: [HighlightObservation] { [lead] + related }
    /// Changes on the same days the observations already cover without naming, such as fewer Feeds behind fewer Breastfeeds.
    public var implied: [HighlightObservation]
    /// Such as "Fewer wet diapers and fewer Breastfeeds".
    public var headline: String
    /// Observational sentences with the numbers, never a cause.
    public var summary: String
    /// Such as "Mar 6 – Mar 9 vs. Feb 27 – Mar 5".
    public var windowLabel: String

    public var routine: HighlightRoutine { lead.measure.routine }
    public var id: String { observations.map(\.id).joined(separator: "+") }
}

/// A shift a Member dismissed on this device. It keeps hiding the same shift, but not a reversal or a further shift past it.
public struct HighlightDismissal: Hashable, Sendable, Codable {
    public var measure: HighlightMeasure
    public var direction: HighlightDirection
    public var level: Double
    public var lastChangedDay: Date
    public var margin: Double

    /// One for each change the Highlight names or implies, so dismissing it doesn't promote one of them in its place.
    public static func all(in highlight: Highlight) -> [HighlightDismissal] {
        (highlight.observations + highlight.implied).compactMap { observation in
            guard let day = observation.samples.last(where: \.standsOut)?.day else { return nil }
            return HighlightDismissal(
                measure: observation.measure, direction: observation.direction, level: observation.recentLevel,
                lastChangedDay: day, margin: observation.margin
            )
        }
    }

    func hides(_ observation: HighlightObservation) -> Bool {
        guard observation.measure == measure, observation.direction == direction,
              let start = observation.samples.first?.day, start <= lastChangedDay else { return false }
        let threshold = max(margin, observation.margin)
        let beyond = observation.samples.filter { sample in
            guard sample.standsOut, let value = sample.value else { return false }
            let change = measure.change(from: level, to: value)
            return (direction == .up ? change : -change) >= threshold
        }
        return beyond.count < InsightTimeline.recurrence
    }
}

public struct InsightReport: Hashable, Sendable, Codable {
    public var babyID: BabyID
    public var generatedAt: Date
    /// Changes when the Baby's structured Entries, the Family's Overnight, or the day change, so a cached report knows it is stale.
    public var fingerprint: String
    /// `nil` when nothing qualifies, or everything that does was dismissed.
    public var highlight: Highlight?
}
