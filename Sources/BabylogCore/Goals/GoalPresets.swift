import Foundation

/// The starter Goals a Member can add in one tap.
public enum GoalPresets {
    /// Daily minimums from the standard hospital newborn log: first 24 hours 1 wet / 1 dirty,
    /// Day 2 2 / 1, Day 3 3 / 2, Day 4 5 / 2, Days 5–7 6 / 3.
    static let newbornWetMinimums: [Double] = [1, 2, 3, 5, 6, 6, 6]
    static let newbornDirtyMinimums: [Double] = [1, 1, 2, 2, 3, 3, 3]

    public static let defaultOvernightStretch: TimeInterval = 4 * 60 * 60
    public static let defaultDailyMilkMilliliters = Volume(24, .fluidOunces).milliliters

    /// A Wet diapers Goal and a Dirty diapers Goal, Day 1 to Day 7, that hold Day 7's minimums afterwards.
    public static func newbornDiaperChart(
        familyID: FamilyID,
        babyID: BabyID,
        now: Date,
        groupID: String = UUID().uuidString
    ) -> [Goal] {
        let tag = GoalPresetTag(groupID: groupID, kind: .newbornDiaperChart)
        return [(DiaperGoalFilter.wet, newbornWetMinimums), (.dirty, newbornDirtyMinimums)].map { filter, minimums in
            let steps = minimums.enumerated().map { GoalAgeStep(dayNumber: $0.offset + 1, comparison: .atLeast($0.element)) }
            return Goal(
                familyID: familyID,
                babyID: babyID,
                subject: .diaper(filter),
                metric: .totalCount,
                schedule: .ageStepped(steps: steps, endsAfterLastStep: false),
                preset: tag,
                createdAt: now
            )
        }
    }

    /// The longest single Sleep each Overnight, at least `targetSeconds`.
    public static func overnightSleepStretch(
        familyID: FamilyID,
        babyID: BabyID,
        now: Date,
        calendar: Calendar = .current,
        targetSeconds: TimeInterval = defaultOvernightStretch
    ) -> Goal {
        Goal(
            familyID: familyID,
            babyID: babyID,
            subject: .sleep,
            metric: .longestDuration,
            schedule: .steady(window: .overnight, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(now, in: calendar), comparison: .atLeast(targetSeconds))]),
            preset: GoalPresetTag(groupID: UUID().uuidString, kind: .overnightSleepStretch),
            createdAt: now
        )
    }

    /// Bottle feeds of any contents averaging at least `targetMilliliters` a day over the last 7 days.
    public static func dailyMilkAverage(
        familyID: FamilyID,
        babyID: BabyID,
        now: Date,
        calendar: Calendar = .current,
        targetMilliliters: Double = defaultDailyMilkMilliliters
    ) -> Goal {
        Goal(
            familyID: familyID,
            babyID: babyID,
            subject: .bottle(.any),
            metric: .dailyAverageVolume,
            schedule: .steady(
                window: .rollingDays(.seven),
                revisions: [GoalTargetRevision(effectiveDay: CalendarDay(now, in: calendar), comparison: .atLeast(targetMilliliters))]
            ),
            preset: GoalPresetTag(groupID: UUID().uuidString, kind: .dailyMilkAverage),
            createdAt: now
        )
    }
}
