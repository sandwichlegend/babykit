import Foundation

public enum GoalError: Error, Equatable {
    /// A steady Goal needs a target revision, an age-stepped one a step, and a custom one a day.
    case emptySchedule
    /// A target must be a finite number, zero or more, and a Range's minimum can't be over its maximum.
    case invalidTarget
    case invalidMetricForSubject
    case invalidWindowForMetric
}

/// Any Member can manage Goals, as with Medications.
extension BabyLog {
    @discardableResult
    public func addGoal(_ goal: Goal) throws -> Goal {
        try addGoals([goal])[0]
    }

    /// Adds Goals together, as a preset's pair, so another phone never sees one without the other.
    @discardableResult
    public func addGoals(_ goals: [Goal]) throws -> [Goal] {
        try transaction {
            try goals.map { goal in
                let goal = try validated(goal)
                try insert(goal, in: goal.familyID)
                return goal
            }
        }
    }

    /// Oldest first.
    public func goals(for babyID: BabyID, includeArchived: Bool = false) throws -> [Goal] {
        try sortedGoals(values(of: Goal.self).filter { $0.babyID == babyID }, includeArchived: includeArchived)
    }

    /// Oldest first.
    public func goals(in familyID: FamilyID, includeArchived: Bool = false) throws -> [Goal] {
        try sortedGoals(values(of: Goal.self, in: familyID), includeArchived: includeArchived)
    }

    /// A Goal, Archived or not.
    public func goal(_ id: GoalID) throws -> Goal? {
        try values(of: Goal.self).first { $0.id == id }
    }

    @discardableResult
    public func updateGoal(_ id: GoalID, _ change: (inout Goal) throws -> Void) throws -> Goal {
        guard let goal = try goal(id) else { throw StoreError.notFound(.goal, id: id.rawValue) }
        return try update(goal.ref) { (edited: inout Goal) in
            try change(&edited)
            edited = try validated(edited)
        }
    }

    /// Sets a steady Goal's target from today on, or on every day with `updatePastDays`. Changes nothing on any other schedule.
    @discardableResult
    public func updateGoalTarget(
        _ id: GoalID,
        comparison: GoalComparison,
        updatePastDays: Bool,
        calendar: Calendar = .current
    ) throws -> Goal {
        let today = CalendarDay(now, in: calendar)
        return try updateGoal(id) { $0.schedule.applySteadyTarget(comparison, on: today, updatePastDays: updatePastDays) }
    }

    // Archiving skips validation, so a Goal whose Custom category stopped tracking a number can still be put away.
    public func archiveGoal(_ id: GoalID) throws {
        guard let goal = try goal(id) else { throw StoreError.notFound(.goal, id: id.rawValue) }
        let archivedAt = now
        try update(goal.ref) { (edited: inout Goal) in if edited.archivedAt == nil { edited.archivedAt = archivedAt } }
    }

    public func unarchiveGoal(_ id: GoalID) throws {
        guard let goal = try goal(id) else { throw StoreError.notFound(.goal, id: id.rawValue) }
        try update(goal.ref) { (edited: inout Goal) in edited.archivedAt = nil }
    }

    /// Removes a Goal for good. Its Entries stay.
    public func deleteGoal(_ id: GoalID) throws {
        guard let goal = try goal(id) else { throw StoreError.notFound(.goal, id: id.rawValue) }
        try remove(goal.ref)
    }

    private func sortedGoals(_ goals: [Goal], includeArchived: Bool) -> [Goal] {
        goals
            .filter { includeArchived || !$0.isArchived }
            .sorted { ($0.createdAt, $0.id.rawValue) < ($1.createdAt, $1.id.rawValue) }
    }

    private func validated(_ goal: Goal) throws -> Goal {
        guard let baby = try baby(goal.babyID), baby.familyID == goal.familyID else {
            throw StoreError.notFound(.baby, id: goal.babyID.rawValue)
        }
        var category: CustomCategory?
        if case .custom(let id) = goal.subject {
            guard let found = try customCategory(id), found.familyID == goal.familyID else {
                throw StoreError.notFound(.customCategory, id: id.rawValue)
            }
            category = found
        }
        guard GoalMetric.validMetrics(for: goal.subject, customCategory: category).contains(goal.metric) else {
            throw GoalError.invalidMetricForSubject
        }
        switch goal.schedule {
        case .steady(let window, let revisions):
            guard !revisions.isEmpty else { throw GoalError.emptySchedule }
            guard GoalWindow.validWindows(for: goal.metric).contains(window) else { throw GoalError.invalidWindowForMetric }
            guard revisions.allSatisfy({ $0.comparison.isValid }) else { throw GoalError.invalidTarget }
        case .ageStepped(let steps, _):
            guard !steps.isEmpty else { throw GoalError.emptySchedule }
            // A daily average runs over rolling days, which a day of life can't hold.
            guard !goal.metric.isDailyAverage else { throw GoalError.invalidWindowForMetric }
            guard steps.allSatisfy({ $0.dayNumber >= 1 && $0.comparison.isValid }) else { throw GoalError.invalidTarget }
        case .custom(_, let targets):
            guard !targets.isEmpty else { throw GoalError.emptySchedule }
            guard !goal.metric.isDailyAverage else { throw GoalError.invalidWindowForMetric }
            guard targets.allSatisfy(\.isValid) else { throw GoalError.invalidTarget }
        }
        var goal = goal
        goal.name = goal.name.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        return goal
    }
}

extension BabyLog {
    /// The current window of each of the Baby's Goals, oldest Goal first. A Goal with no target to judge by is left out.
    public func goalEvaluations(for babyID: BabyID, includeArchived: Bool = false, calendar: Calendar = .current) throws -> [GoalEvaluation] {
        guard let inputs = try evaluationInputs(for: babyID) else { return [] }
        return try goals(for: babyID, includeArchived: includeArchived).compactMap {
            GoalEvaluator.evaluate($0, baby: inputs.baby, settings: inputs.settings, entries: inputs.entries, now: now, calendar: calendar)
        }
    }

    /// `nil` when the Goal is gone or has no target to judge by.
    public func evaluateGoal(_ id: GoalID, calendar: Calendar = .current) throws -> GoalEvaluation? {
        guard let goal = try goal(id), let inputs = try evaluationInputs(for: goal.babyID) else { return nil }
        return GoalEvaluator.evaluate(goal, baby: inputs.baby, settings: inputs.settings, entries: inputs.entries, now: now, calendar: calendar)
    }

    /// The last `days` windows, oldest first, ending with the current one.
    public func goalHistory(for id: GoalID, days: Int = 14, calendar: Calendar = .current) throws -> [GoalWindowResult] {
        guard let goal = try goal(id), let inputs = try evaluationInputs(for: goal.babyID) else { return [] }
        return GoalEvaluator.history(
            for: goal, baby: inputs.baby, settings: inputs.settings, entries: inputs.entries, days: days, now: now, calendar: calendar
        )
    }

    /// Every day of a custom Goal, first to last, days still to come included. Empty for any other schedule.
    public func goalCustomDays(for id: GoalID, calendar: Calendar = .current) throws -> [GoalWindowResult] {
        guard let goal = try goal(id), let inputs = try evaluationInputs(for: goal.babyID) else { return [] }
        return GoalEvaluator.customDays(for: goal, baby: inputs.baby, settings: inputs.settings, entries: inputs.entries, now: now, calendar: calendar)
    }

    /// Day 1 through `throughDay` of an age-stepped Goal. Empty for any other schedule.
    public func goalAgeSteppedGrid(for id: GoalID, throughDay: Int, calendar: Calendar = .current) throws -> [GoalWindowResult] {
        guard let goal = try goal(id), let inputs = try evaluationInputs(for: goal.babyID) else { return [] }
        return GoalEvaluator.ageSteppedGrid(
            for: goal, baby: inputs.baby, settings: inputs.settings, entries: inputs.entries, throughDay: throughDay, now: now, calendar: calendar
        )
    }

    /// The target lines the Baby's Goals draw on a Daily chart of `subject` measured by `measure`.
    public func goalChartOverlays(
        for babyID: BabyID,
        subject: GoalSubject,
        measure: DailyMeasure,
        days: [Date],
        calendar: Calendar = .current
    ) throws -> [GoalChartOverlay] {
        guard let baby = try baby(babyID) else { return [] }
        return GoalChartOverlay.matching(goals: try goals(for: babyID), subject: subject, measure: measure, days: days, baby: baby, calendar: calendar)
    }

    private func evaluationInputs(for babyID: BabyID) throws -> (baby: Baby, settings: FamilySettings, entries: [Entry])? {
        guard let baby = try baby(babyID), let family = try family(baby.familyID) else { return nil }
        return (baby, family.settings, try entries(for: babyID))
    }
}

extension Goal {
    var ref: RecordRef { RecordRef(familyID: familyID, type: .goal, id: id.rawValue) }
}

extension GoalComparison {
    var isValid: Bool {
        func valid(_ value: Double) -> Bool { value.isFinite && value >= 0 }
        return switch self {
        case .atLeast(let value), .atMost(let value): valid(value)
        case .range(let minimum, let maximum): valid(minimum) && valid(maximum) && minimum <= maximum
        }
    }
}
