import Foundation

public struct GoalChartTargetPoint: Hashable, Sendable {
    /// The start of the day.
    public let day: Date
    public let comparison: GoalComparison
}

/// A Goal's target on each day of a Daily chart.
public struct GoalChartOverlay: Hashable, Sendable, Identifiable {
    public let goal: Goal
    /// Oldest first. Days without a target are left out.
    public let points: [GoalChartTargetPoint]

    public var id: GoalID { goal.id }

    /// The overlays for a Daily chart of `subject` measured by `measure`. A Goal draws only when it measures exactly the chart's bars:
    /// the same unfiltered subject, a daily total or daily average in the same unit, judged by calendar day.
    public static func matching(
        goals: [Goal],
        subject: GoalSubject,
        measure: DailyMeasure,
        days: [Date],
        baby: Baby,
        calendar: Calendar
    ) -> [GoalChartOverlay] {
        goals.compactMap { goal in
            guard !goal.isArchived, goal.babyID == baby.id, goal.subject == subject,
                  [.total, .dailyAverage].contains(goal.metric.aggregation),
                  goal.metric.unitKind.dailyMeasure == measure,
                  let target = dailyTarget(of: goal, baby: baby, calendar: calendar)
            else { return nil }
            let points = days.compactMap { day in target(day).map { GoalChartTargetPoint(day: day, comparison: $0) } }
            return points.isEmpty ? nil : GoalChartOverlay(goal: goal, points: points)
        }
    }

    /// The target on a day, for a Goal judged by calendar day. `nil` for one whose windows don't line up with the chart's days.
    private static func dailyTarget(of goal: Goal, baby: Baby, calendar: Calendar) -> ((Date) -> GoalComparison?)? {
        switch goal.schedule {
        case .steady(.calendarDay, _), .custom:
            return { goal.schedule.target(for: CalendarDay($0, in: calendar), calendar: calendar) }
        case .steady(.rollingDays, _) where goal.metric.isDailyAverage:
            return { goal.schedule.target(for: CalendarDay($0, in: calendar), calendar: calendar) }
        case .ageStepped where baby.birthTime == nil:
            return { goal.schedule.target(forAgeDay: baby.ageDayNumber(at: $0, in: calendar)) }
        case .steady, .ageStepped:
            return nil
        }
    }
}

extension GoalUnitKind {
    var dailyMeasure: DailyMeasure {
        switch self {
        case .count: .count
        case .duration: .time
        case .volume: .volume
        case .customNumber: .number
        }
    }
}
