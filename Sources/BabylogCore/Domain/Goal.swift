import Foundation

public enum DiaperGoalFilter: String, Hashable, Sendable, Codable, CaseIterable {
    case any
    case wet
    case dirty

    /// A mixed Diaper change counts as both wet and dirty, the way hospital charts tally it.
    public func matches(_ contents: DiaperContents) -> Bool {
        switch self {
        case .any: true
        case .wet: contents != .dirty
        case .dirty: contents != .wet
        }
    }
}

public enum BottleGoalFilter: String, Hashable, Sendable, Codable, CaseIterable {
    case any
    case breastMilk
    case formula

    /// A mixed Bottle feed counts toward both, as in Milk flow. One with no contents counts only toward any.
    public func matches(_ contents: BottleContents?) -> Bool {
        switch (self, contents) {
        case (.any, _): true
        case (.breastMilk, .breastMilk), (.breastMilk, .mixed): true
        case (.formula, .formula), (.formula, .mixed): true
        case (.breastMilk, _), (.formula, _): false
        }
    }
}

/// The Entries a Goal measures.
public enum GoalSubject: Hashable, Sendable, Codable {
    /// Breastfeeds and Bottle feeds together.
    case feed
    case breastfeed
    case bottle(BottleGoalFilter)
    case pumping
    case diaper(DiaperGoalFilter)
    case sleep
    case custom(CustomCategoryID)

    /// What this subject's Entries can be measured in. A Custom category's depend on how it logs.
    public func unitKinds(customCategory: CustomCategory? = nil) -> Set<GoalUnitKind> {
        switch self {
        case .feed, .breastfeed, .sleep: return [.count, .duration]
        case .bottle, .pumping: return [.count, .volume, .duration]
        case .diaper: return [.count]
        case .custom:
            var kinds: Set<GoalUnitKind> = [.count]
            if customCategory?.mode == .timed { kinds.insert(.duration) }
            if customCategory?.tracksNumber == true { kinds.insert(.customNumber) }
            return kinds
        }
    }
}

/// What a Goal's value is measured in. Stored canonically: a count, seconds, milliliters, or the Custom category's own number.
public enum GoalUnitKind: String, Hashable, Sendable, CaseIterable {
    case count
    case duration
    case volume
    case customNumber
}

/// How a Goal combines the Entries in its window.
public enum GoalAggregation: String, Hashable, Sendable, CaseIterable {
    case total
    /// The single Entry with the most time in the window.
    case longest
    /// The mean over measured Entries; one without a value is left out, not counted as zero.
    case perEntryAverage
    /// The mean total per completed calendar day.
    case dailyAverage
}

public enum GoalMetric: String, Hashable, Sendable, Codable, CaseIterable {
    case totalCount
    case totalDuration
    case totalVolume
    case totalCustomNumber
    case longestDuration
    case averageDurationPerEntry
    case averageVolumePerEntry
    case averageCustomNumberPerEntry
    case dailyAverageCount
    case dailyAverageDuration
    case dailyAverageVolume
    case dailyAverageCustomNumber

    public var unitKind: GoalUnitKind {
        switch self {
        case .totalCount, .dailyAverageCount: .count
        case .totalDuration, .longestDuration, .averageDurationPerEntry, .dailyAverageDuration: .duration
        case .totalVolume, .averageVolumePerEntry, .dailyAverageVolume: .volume
        case .totalCustomNumber, .averageCustomNumberPerEntry, .dailyAverageCustomNumber: .customNumber
        }
    }

    public var aggregation: GoalAggregation {
        switch self {
        case .totalCount, .totalDuration, .totalVolume, .totalCustomNumber: .total
        case .longestDuration: .longest
        case .averageDurationPerEntry, .averageVolumePerEntry, .averageCustomNumberPerEntry: .perEntryAverage
        case .dailyAverageCount, .dailyAverageDuration, .dailyAverageVolume, .dailyAverageCustomNumber: .dailyAverage
        }
    }

    public var isTotal: Bool { aggregation == .total }
    public var isDailyAverage: Bool { aggregation == .dailyAverage }
    public var isPerEntryAverage: Bool { aggregation == .perEntryAverage }

    /// The metrics `subject` can be measured by, in display order. Without its category, a Custom subject offers only counts.
    public static func validMetrics(for subject: GoalSubject, customCategory: CustomCategory? = nil) -> [GoalMetric] {
        let kinds = subject.unitKinds(customCategory: customCategory)
        return allCases.filter { kinds.contains($0.unitKind) }
    }
}

/// The target, in the metric's canonical unit.
public enum GoalComparison: Hashable, Sendable, Codable {
    case atLeast(Double)
    case atMost(Double)
    case range(min: Double, max: Double)
}

public enum RollingDayCount: Int, Hashable, Sendable, Codable, CaseIterable {
    case seven = 7
    case fourteen = 14
    case thirty = 30
}

/// The stretch of time a steady Goal measures, repeated.
public enum GoalWindow: Hashable, Sendable, Codable {
    case calendarDay
    /// The Family's Overnight, belonging to the evening it starts.
    case overnight
    /// The rest of the day outside the Overnight.
    case daytime
    case rolling24Hours
    case rollingDays(RollingDayCount)

    private static let rolling: [GoalWindow] = RollingDayCount.allCases.map { .rollingDays($0) }
    private static let shortWindows: [GoalWindow] = [.calendarDay, .overnight, .daytime, .rolling24Hours]

    public static func validWindows(for metric: GoalMetric) -> [GoalWindow] {
        switch metric.aggregation {
        case .dailyAverage: rolling
        case .perEntryAverage: shortWindows + rolling
        case .total, .longest: shortWindows
        }
    }
}

/// A steady Goal's target from `effectiveDay` on, until a later revision.
public struct GoalTargetRevision: Hashable, Sendable, Codable {
    public var effectiveDay: CalendarDay
    public var comparison: GoalComparison

    public init(effectiveDay: CalendarDay, comparison: GoalComparison) {
        self.effectiveDay = effectiveDay
        self.comparison = comparison
    }
}

/// An age-stepped Goal's target from Day `dayNumber` of the Baby's life, until a later step.
public struct GoalAgeStep: Hashable, Sendable, Codable {
    /// Day 1 is the day of birth, or the first 24 hours when the Baby has a Birth time.
    public var dayNumber: Int
    public var comparison: GoalComparison

    public init(dayNumber: Int, comparison: GoalComparison) {
        self.dayNumber = dayNumber
        self.comparison = comparison
    }
}

public enum GoalSchedule: Hashable, Sendable, Codable {
    /// The same window every day, with targets that change from a day on.
    case steady(window: GoalWindow, revisions: [GoalTargetRevision])
    /// A target per day of the Baby's life. The last step's target holds afterwards unless the Goal ends after it.
    case ageStepped(steps: [GoalAgeStep], endsAfterLastStep: Bool)
    /// A target for each calendar day from `start`, whatever the Baby's age. The Goal ends with the last one.
    case custom(start: CalendarDay, targets: [GoalComparison])

    /// A steady or custom Goal's target on `day`. A steady Goal's earliest target also covers the days before it, so a new one
    /// judges past history. `nil` outside a custom Goal's days, for an age-stepped Goal, and for one with no target.
    public func target(for day: CalendarDay, calendar: Calendar = .current) -> GoalComparison? {
        switch self {
        case .steady(_, let revisions):
            let current = revisions.filter { $0.effectiveDay <= day }.max { $0.effectiveDay < $1.effectiveDay }
            return (current ?? revisions.min { $0.effectiveDay < $1.effectiveDay })?.comparison
        case .custom(let start, let targets):
            let index = day.days(since: start, in: calendar)
            return targets.indices.contains(index) ? targets[index] : nil
        case .ageStepped:
            return nil
        }
    }

    /// An age-stepped Goal's target on Day `dayNumber`. The first step's target covers any days before it.
    /// `nil` before birth, after the last step of a Goal that ends there, and for any other schedule.
    public func target(forAgeDay dayNumber: Int) -> GoalComparison? {
        guard case .ageStepped(let steps, let endsAfterLastStep) = self, dayNumber >= 1,
              let lastDay = lastStepDay
        else { return nil }
        if endsAfterLastStep, dayNumber > lastDay { return nil }
        let current = steps.filter { $0.dayNumber <= dayNumber }.max { $0.dayNumber < $1.dayNumber }
        return (current ?? steps.min { $0.dayNumber < $1.dayNumber })?.comparison
    }

    /// The day of an age-stepped Goal's last step. `nil` for any other schedule or one with no steps.
    public var lastStepDay: Int? {
        guard case .ageStepped(let steps, _) = self else { return nil }
        return steps.map(\.dayNumber).max()
    }

    /// Sets a steady Goal's target from `day` on, keeping earlier days' targets, or replacing every target with `updatePastDays`.
    /// Changes nothing on any other schedule.
    public mutating func applySteadyTarget(_ comparison: GoalComparison, on day: CalendarDay, updatePastDays: Bool) {
        guard case .steady(let window, var revisions) = self else { return }
        if updatePastDays {
            let earliest = revisions.map(\.effectiveDay).min()
            revisions = [GoalTargetRevision(effectiveDay: earliest ?? day, comparison: comparison)]
        } else if let index = revisions.firstIndex(where: { $0.effectiveDay == day }) {
            revisions[index].comparison = comparison
        } else {
            revisions.append(GoalTargetRevision(effectiveDay: day, comparison: comparison))
            revisions.sort { $0.effectiveDay < $1.effectiveDay }
        }
        self = .steady(window: window, revisions: revisions)
    }
}

public enum GoalPresetKind: String, Hashable, Sendable, Codable {
    case newbornDiaperChart
    case overnightSleepStretch
    case dailyMilkAverage
}

/// Which starter preset made a Goal. Goals a preset makes together share a `groupID`, so they can show as one.
public struct GoalPresetTag: Hashable, Sendable, Codable {
    public var groupID: String
    public var kind: GoalPresetKind

    public init(groupID: String, kind: GoalPresetKind) {
        self.groupID = groupID
        self.kind = kind
    }
}

public struct Goal: Hashable, Sendable, Identifiable {
    public let id: GoalID
    public let familyID: FamilyID
    public var babyID: BabyID
    /// A Member's own name for the Goal. `nil` uses the generated one.
    public var name: String?
    public var subject: GoalSubject
    public var metric: GoalMetric
    public var schedule: GoalSchedule
    public var preset: GoalPresetTag?
    public let createdAt: Date
    public var archivedAt: Date?

    public init(
        id: GoalID = GoalID(),
        familyID: FamilyID,
        babyID: BabyID,
        name: String? = nil,
        subject: GoalSubject,
        metric: GoalMetric,
        schedule: GoalSchedule,
        preset: GoalPresetTag? = nil,
        createdAt: Date,
        archivedAt: Date? = nil
    ) {
        self.id = id
        self.familyID = familyID
        self.babyID = babyID
        self.name = name
        self.subject = subject
        self.metric = metric
        self.schedule = schedule
        self.preset = preset
        self.createdAt = createdAt
        self.archivedAt = archivedAt
    }

    public var isArchived: Bool { archivedAt != nil }

    /// The Member's name for the Goal, else one generated from its preset or subject.
    public func displayName(customCategories: [CustomCategory] = []) -> String {
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        switch preset?.kind {
        case .overnightSleepStretch: return "Overnight sleep stretch"
        case .dailyMilkAverage: return "Daily milk average"
        case .newbornDiaperChart, nil: break
        }
        switch subject {
        case .feed: return "Feeds"
        case .breastfeed: return "Breastfeeds"
        case .bottle(.any): return "Bottle feeds"
        case .bottle(.breastMilk): return "Breast milk bottles"
        case .bottle(.formula): return "Formula bottles"
        case .pumping: return "Pumping"
        case .diaper(.any): return "Diaper changes"
        case .diaper(.wet): return "Wet diapers"
        case .diaper(.dirty): return "Dirty diapers"
        case .sleep: return "Sleep"
        case .custom(let id): return customCategories.first { $0.id == id }?.name ?? "Custom"
        }
    }
}
