import Foundation

public enum GoalStatusState: String, Hashable, Sendable {
    case met
    /// Inside a Range's band while its window is still open.
    case inRange
    /// Under an At most cap while its window is still open.
    case onTrack
    case inProgress
    case missed
    case over
}

/// Which window a result covers, for the app to put in words.
public enum GoalWindowLabel: Hashable, Sendable {
    /// Day 1 of an age-stepped Goal for a Baby with a Birth time.
    case firstTwentyFourHours
    case ageDay(Int)
    case today
    /// A calendar day other than today, or the Daytime of a past one. Only a custom Goal labels days still to come.
    case day(CalendarDay)
    /// The Overnight running now.
    case overnight
    /// The Overnight that ended most recently, shown until the next one starts.
    case lastNight
    /// A past Overnight, by the evening it started.
    case night(CalendarDay)
    case last24Hours
    /// A past 24 hours ending at this time.
    case twentyFourHoursEnding(Date)
    /// The current N-day window: a daily average or a per-Entry average.
    case rollingDays(RollingDayCount)
    /// The N-day window as of a past day.
    case rollingDaysEnding(RollingDayCount, CalendarDay)
}

public struct GoalWindowResult: Hashable, Sendable {
    /// In the metric's canonical unit.
    public let actual: Double
    public let target: GoalComparison
    public let state: GoalStatusState
    public let interval: DateInterval
    public let isComplete: Bool
    public let label: GoalWindowLabel
    /// The day of the Baby's life, for an age-stepped Goal.
    public let dayNumber: Int?
    /// The Entries behind `actual`, or for a daily average the completed days it averages.
    public let sampleCount: Int
}

/// Where a Goal is in its schedule. Only a custom Goal can be upcoming, and a steady one is always active.
public enum GoalSchedulePhase: Hashable, Sendable {
    /// Its first day is still to come, so there is nothing to judge yet.
    case upcoming
    case active
    /// Its last day is over.
    case ended
}

public struct GoalEvaluation: Hashable, Sendable {
    public let goal: Goal
    /// The window running now, the first one of an upcoming Goal, or the last one of an ended Goal.
    public let current: GoalWindowResult
    public let phase: GoalSchedulePhase

    public var isScheduleEnded: Bool { phase == .ended }
}

public struct GoalSeries: Sendable {
    public let goal: Goal
    public let results: [GoalWindowResult]
    public let current: Int
    public let ended: Bool

    public enum WindowID: Hashable, Sendable {
        case rolling24HoursBack(Int)
        case label(GoalWindowLabel)
    }

    public func windowID(at index: Int) -> WindowID {
        if case .steady(.rolling24Hours, _) = goal.schedule { return .rolling24HoursBack(current - index) }
        return .label(results[index].label)
    }

    public func index(for selection: WindowID?) -> Int {
        guard let selection else { return current }
        return results.indices.first { windowID(at: $0) == selection } ?? current
    }

    public static func forDetail(_ goals: [Goal], baby: Baby, settings: FamilySettings, entries: [Entry], now: Date, calendar: Calendar) -> [GoalSeries] {
        let lastStep = goals.compactMap { $0.schedule.lastStepDay }.max()
        return goals.compactMap {
            GoalSeries(goal: $0, baby: baby, settings: settings, entries: entries, now: now, calendar: calendar, throughStep: lastStep)
        }
    }

    public init?(goal: Goal, baby: Baby, settings: FamilySettings, entries: [Entry], now: Date, calendar: Calendar, throughStep: Int? = nil) {
        self.goal = goal
        switch goal.schedule {
        case .steady:
            results = GoalEvaluator.history(for: goal, baby: baby, settings: settings, entries: entries, now: now, calendar: calendar)
            guard let last = results.indices.last else { return nil }
            current = last
            ended = false
        case .custom:
            results = GoalEvaluator.customDays(for: goal, baby: baby, settings: settings, entries: entries, now: now, calendar: calendar)
            guard let last = results.last else { return nil }
            current = results.lastIndex { $0.interval.start <= now } ?? 0
            ended = last.interval.end <= now
        case .ageStepped:
            let context = Context(goal: goal, baby: baby, settings: settings, entries: entries, now: now, calendar: calendar)
            guard let position = context.agePosition, let last = goal.schedule.lastStepDay else { return nil }
            let lastStep = max(last, throughStep ?? last)
            let historyLength = goal.preset?.kind == .newbornDiaperChart ? 7 : 14
            let recent = (max(1, position.day - historyLength + 1)...position.day).filter { $0 > lastStep }
            let days = Array(1...lastStep) + recent
            results = days.compactMap { context.ageResult(day: $0) }
            guard let index = results.firstIndex(where: { $0.dayNumber == position.day }) else { return nil }
            current = index
            ended = position.ended
        }
    }
}

extension GoalComparison {
    public func state(for actual: Double, isComplete: Bool) -> GoalStatusState {
        switch self {
        case .atLeast(let minimum):
            Self.reaches(actual, minimum) ? .met : isComplete ? .missed : .inProgress
        case .atMost(let maximum):
            Self.exceeds(actual, maximum) ? .over : isComplete ? .met : .onTrack
        case .range(let minimum, let maximum):
            if Self.exceeds(actual, maximum) {
                .over
            } else if Self.reaches(actual, minimum) {
                isComplete ? .met : .inRange
            } else {
                isComplete ? .missed : .inProgress
            }
        }
    }

    // Targets entered in fluid ounces are stored in milliliters, so sums that match in ounces can miss by a rounding error.
    private static func tolerance(_ target: Double) -> Double { 1e-9 * max(1, abs(target)) }
    private static func reaches(_ actual: Double, _ target: Double) -> Bool { actual >= target - tolerance(target) }
    private static func exceeds(_ actual: Double, _ target: Double) -> Bool { actual > target + tolerance(target) }
}

/// Judges a Goal against a Baby's Entries. Deleted Entries and other Babies' Entries never count.
public enum GoalEvaluator {
    public static func contributingEntries(for goal: Goal, window: GoalWindowResult, entries: [Entry], now: Date) -> [Entry] {
        guard window.interval.start <= now else { return [] }
        return entries.filter { entry in
            guard let sample = Sample(entry, goal: goal, now: now) else { return false }
            return sample.value(for: goal.metric, in: window.interval) != nil
        }
    }

    /// The Goal's current window. `nil` when it has no target to judge by.
    public static func evaluate(
        _ goal: Goal,
        baby: Baby,
        settings: FamilySettings,
        entries: [Entry],
        now: Date,
        calendar: Calendar = .current
    ) -> GoalEvaluation? {
        let context = Context(goal: goal, baby: baby, settings: settings, entries: entries, now: now, calendar: calendar)
        switch goal.schedule {
        case .steady(let window, _):
            return context.steadyResult(window, offset: 0).map { GoalEvaluation(goal: goal, current: $0, phase: .active) }
        case .ageStepped:
            guard let position = context.agePosition, let current = context.ageResult(day: position.day) else { return nil }
            return GoalEvaluation(goal: goal, current: current, phase: position.ended ? .ended : .active)
        case .custom(let start, let targets):
            let last = start.adding(days: targets.count - 1, in: calendar)
            let today = CalendarDay(now, in: calendar)
            let phase: GoalSchedulePhase = today < start ? .upcoming : today > last ? .ended : .active
            return context.dayResult(max(start, min(today, last))).map { GoalEvaluation(goal: goal, current: $0, phase: phase) }
        }
    }

    /// The last `days` windows, oldest first, ending with the current one.
    /// An age-stepped Goal's run to the current day of life, or to its last step once it has ended.
    /// A custom Goal has no history before its start and includes only dates within its schedule.
    public static func history(
        for goal: Goal,
        baby: Baby,
        settings: FamilySettings,
        entries: [Entry],
        days: Int = 14,
        now: Date,
        calendar: Calendar = .current
    ) -> [GoalWindowResult] {
        guard days > 0 else { return [] }
        let context = Context(goal: goal, baby: baby, settings: settings, entries: entries, now: now, calendar: calendar)
        switch goal.schedule {
        case .steady(let window, _):
            return (0..<days).reversed().compactMap { context.steadyResult(window, offset: $0) }
        case .ageStepped:
            guard let last = context.agePosition?.day else { return [] }
            return (max(1, last - days + 1)...last).compactMap { context.ageResult(day: $0) }
        case .custom(let start, let targets):
            let started = min(targets.count, CalendarDay(now, in: calendar).days(since: start, in: calendar) + 1)
            guard started > 0 else { return [] }
            return (max(0, started - days)..<started).compactMap { context.dayResult(start.adding(days: $0, in: calendar)) }
        }
    }

    /// Every day of a custom Goal, first to last, days still to come included. Empty for any other schedule.
    public static func customDays(
        for goal: Goal,
        baby: Baby,
        settings: FamilySettings,
        entries: [Entry],
        now: Date,
        calendar: Calendar = .current
    ) -> [GoalWindowResult] {
        guard case .custom(let start, let targets) = goal.schedule else { return [] }
        let context = Context(goal: goal, baby: baby, settings: settings, entries: entries, now: now, calendar: calendar)
        return targets.indices.compactMap { context.dayResult(start.adding(days: $0, in: calendar)) }
    }

    /// Day 1 through `throughDay` of an age-stepped Goal, days still to come included, for a day-by-day grid.
    /// Leaves out days after the last step of a Goal that ends there. Empty for any other schedule.
    public static func ageSteppedGrid(
        for goal: Goal,
        baby: Baby,
        settings: FamilySettings,
        entries: [Entry],
        throughDay: Int,
        now: Date,
        calendar: Calendar = .current
    ) -> [GoalWindowResult] {
        guard case .ageStepped = goal.schedule, throughDay >= 1 else { return [] }
        let context = Context(goal: goal, baby: baby, settings: settings, entries: entries, now: now, calendar: calendar)
        return (1...throughDay).compactMap { context.ageResult(day: $0) }
    }
}

private struct Context {
    let goal: Goal
    let baby: Baby
    let overnight: OvernightWindow
    let samples: [Sample]
    let firstDay: Date?
    let now: Date
    let calendar: Calendar
    let today: Date

    init(goal: Goal, baby: Baby, settings: FamilySettings, entries: [Entry], now: Date, calendar: Calendar) {
        self.goal = goal
        self.baby = baby
        overnight = settings.overnight
        samples = entries.compactMap { Sample($0, goal: goal, now: now) }
        firstDay = samples.map(\.start).min().map { calendar.startOfDay(for: $0) }
        self.now = now
        self.calendar = calendar
        today = calendar.startOfDay(for: now)
    }

    func day(_ offset: Int, from day: Date) -> Date {
        calendar.date(byAdding: .day, value: offset, to: day)!
    }

    func calendarDay(_ date: Date) -> CalendarDay {
        CalendarDay(date, in: calendar)
    }

    func dayResult(_ day: CalendarDay) -> GoalWindowResult? {
        let start = day.startOfDay(in: calendar)
        let interval = DateInterval(start: start, end: day.adding(days: 1, in: calendar).startOfDay(in: calendar))
        return result(interval, label: start == today ? .today : .day(day), on: day)
    }

    // MARK: Steady

    /// The window `offset` windows before the current one.
    func steadyResult(_ window: GoalWindow, offset: Int) -> GoalWindowResult? {
        switch window {
        case .calendarDay:
            return dayResult(calendarDay(day(-offset, from: today)))
        case .overnight:
            let evening = day(-offset, from: overnight.currentOvernightInterval(at: now, in: calendar).anchorDay)
            let interval = overnight.interval(anchoredToEveningOf: evening, in: calendar)
            let label: GoalWindowLabel = offset > 0 ? .night(calendarDay(evening)) : interval.end <= now ? .lastNight : .overnight
            return result(interval, label: label, on: calendarDay(evening))
        case .daytime:
            let anchor = day(-offset, from: overnight.currentDaytimeInterval(at: now, in: calendar).anchorDay)
            let label: GoalWindowLabel = anchor == today ? .today : .day(calendarDay(anchor))
            return result(overnight.daytimeInterval(on: anchor, in: calendar), label: label, on: calendarDay(anchor))
        case .rolling24Hours:
            let end = now.addingTimeInterval(-Double(offset) * 86_400)
            let label: GoalWindowLabel = offset == 0 ? .last24Hours : .twentyFourHoursEnding(end)
            return result(DateInterval(start: end.addingTimeInterval(-86_400), end: end), label: label, on: calendarDay(end))
        case .rollingDays(let count):
            let last = day(-offset, from: today)
            let label: GoalWindowLabel = offset == 0 ? .rollingDays(count) : .rollingDaysEnding(count, calendarDay(last))
            if goal.metric.isDailyAverage { return dailyAverage(over: count, asOf: last, label: label) }
            let interval = DateInterval(start: day(1 - count.rawValue, from: last), end: day(1, from: last))
            return result(interval, label: label, on: calendarDay(last))
        }
    }

    func result(_ interval: DateInterval, label: GoalWindowLabel, on targetDay: CalendarDay) -> GoalWindowResult? {
        guard let target = goal.schedule.target(for: targetDay, calendar: calendar) else { return nil }
        return result(interval, label: label, target: target)
    }

    func result(_ interval: DateInterval, label: GoalWindowLabel, target: GoalComparison, dayNumber: Int? = nil) -> GoalWindowResult {
        let (actual, count) = measure(in: interval)
        let isComplete = interval.end <= now
        return GoalWindowResult(
            actual: actual,
            target: target,
            state: target.state(for: actual, isComplete: isComplete),
            interval: interval,
            isComplete: isComplete,
            label: label,
            dayNumber: dayNumber,
            sampleCount: goal.metric.isDailyAverage && isComplete ? min(count, 1) : count
        )
    }

    /// The mean daily total over the completed days before `asOf`, from the first day with a matching Entry.
    /// With no such day yet, the total so far on `asOf`.
    func dailyAverage(over count: RollingDayCount, asOf last: Date, label: GoalWindowLabel) -> GoalWindowResult? {
        guard let target = goal.schedule.target(for: calendarDay(last), calendar: calendar) else { return nil }
        let first = max(day(-count.rawValue, from: last), firstDay ?? last)
        var totals: [Double] = []
        var start = first
        while start < last {
            let next = day(1, from: start)
            totals.append(measure(in: DateInterval(start: start, end: next)).value)
            start = next
        }
        guard !totals.isEmpty else {
            return result(DateInterval(start: last, end: day(1, from: last)), label: label, target: target)
        }
        let actual = totals.reduce(0, +) / Double(totals.count)
        return GoalWindowResult(
            actual: actual,
            target: target,
            state: target.state(for: actual, isComplete: true),
            interval: DateInterval(start: first, end: last),
            isComplete: true,
            label: label,
            dayNumber: nil,
            sampleCount: totals.count
        )
    }

    // MARK: Age-stepped

    /// The day of life an age-stepped Goal is on, held at its last step once it has ended.
    /// Past the last step it counts calendar days, as `ageResult` does.
    var agePosition: (day: Int, ended: Bool)? {
        guard case .ageStepped(_, let endsAfterLastStep) = goal.schedule, let lastStep = goal.schedule.lastStepDay else { return nil }
        let block = baby.ageDayNumber(at: now, in: calendar)
        let current = max(1, block > lastStep ? baby.ageDayNumber(at: now, fromBirthTime: false, in: calendar) : block)
        let ended = endsAfterLastStep && current > lastStep
        return (ended ? lastStep : current, ended)
    }

    func ageResult(day number: Int) -> GoalWindowResult? {
        guard let target = goal.schedule.target(forAgeDay: number) else { return nil }
        let label: GoalWindowLabel = number == 1 && baby.birthTime != nil ? .firstTwentyFourHours : .ageDay(number)
        // Birth-time blocks matter for the steps. Once the last target just holds, a Member reads it as a calendar day.
        let fromBirthTime = number <= (goal.schedule.lastStepDay ?? number)
        return result(baby.ageDayInterval(number, fromBirthTime: fromBirthTime, in: calendar), label: label, target: target, dayNumber: number)
    }

    // MARK: Measuring

    /// The metric's value in `interval`, and how many Entries it came from.
    func measure(in interval: DateInterval) -> (value: Double, count: Int) {
        guard interval.start <= now else { return (0, 0) }
        let values = samples.compactMap { $0.value(for: goal.metric, in: interval) }
        let actual: Double = switch goal.metric.aggregation {
        case .total, .dailyAverage: values.reduce(0, +)
        case .longest: values.max() ?? 0
        case .perEntryAverage: values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
        }
        return (actual, values.count)
    }
}

/// One Entry a Goal measures, reduced to what it can be measured by.
private struct Sample {
    let start: Date
    /// When it was active, up to now.
    let spans: [DateInterval]
    /// Its whole time once ended. `nil` for a Moment or while it runs.
    let duration: TimeInterval?
    let volume: Double?
    let number: Double?

    init(start: Date, stretches: [(start: Date, end: Date?)] = [], isEnded: Bool = true, now: Date, volume: Double? = nil, number: Double? = nil) {
        self.start = start
        spans = stretches.compactMap { stretch in
            let end = min(stretch.end ?? now, now)
            return stretch.start < end ? DateInterval(start: stretch.start, end: end) : nil
        }
        let time = spans.reduce(0) { $0 + $1.duration }
        duration = isEnded && time > 0 ? time : nil
        self.volume = volume
        self.number = number
    }

    init<Choice>(start: Date, timing: SideTiming<Choice>, now: Date, volume: Double? = nil) {
        let stretches = (timing.timer?.sides ?? []).map { (start: $0.start, end: $0.end ?? timing.endedAt) }
        self.init(start: start, stretches: stretches, isEnded: !timing.isRunning, now: now, volume: volume)
    }

    init?(_ entry: Entry, goal: Goal, now: Date) {
        guard entry.deletedAt == nil, entry.babyID == goal.babyID else { return nil }
        let start = entry.startedAt
        switch (goal.subject, entry.payload) {
        case (.feed, .breastfeed(let feed)), (.breastfeed, .breastfeed(let feed)):
            self.init(start: start, timing: feed.timing, now: now)
        case (.feed, .bottle(let bottle)):
            self.init(start: start, bottle: bottle, now: now)
        case (.bottle(let filter), .bottle(let bottle)) where filter.matches(bottle.contents):
            self.init(start: start, bottle: bottle, now: now)
        case (.pumping, .pumping(let session)):
            let volume = session.amounts.isEmpty ? nil : session.amounts.values.reduce(0) { $0 + $1.milliliters }
            self.init(start: start, timing: session.timing, now: now, volume: volume)
        case (.diaper(let filter), .diaper(let change)) where filter.matches(change.contents):
            self.init(start: start, now: now)
        case (.sleep, .sleep(let sleep)):
            self.init(start: start, stretches: [(sleep.start, sleep.end)], isEnded: sleep.end != nil, now: now)
        case (.custom(let id), .custom(let logged)) where logged.categoryID == id:
            switch logged.timing {
            case .moment:
                self.init(start: start, now: now, number: logged.value)
            case .timed(let begin, let end):
                self.init(start: start, stretches: [(begin, end)], isEnded: end != nil, now: now, number: logged.value)
            }
        default:
            return nil
        }
    }

    private init(start: Date, bottle: BottleFeed, now: Date) {
        let stretches: [(start: Date, end: Date?)] = if let begin = bottle.start, let end = bottle.end { [(begin, end)] } else { [] }
        self.init(start: start, stretches: stretches, now: now, volume: bottle.amount?.milliliters)
    }

    func value(for metric: GoalMetric, in interval: DateInterval) -> Double? {
        let clipsTimeToWindow = metric.unitKind == .duration && !metric.isPerEntryAverage
        if clipsTimeToWindow {
            let time = spans.reduce(0) { $0 + max(0, min($1.end, interval.end).timeIntervalSince(max($1.start, interval.start))) }
            return time > 0 ? time : nil
        }
        guard interval.start <= start, start < interval.end else { return nil }
        return switch metric.unitKind {
        case .count: 1
        case .duration: duration
        case .volume: volume
        case .customNumber: number
        }
    }
}

extension Baby {
    // Exact 24-hour blocks from the Birth time, else whole calendar days from the birth date.
    func ageDayInterval(_ dayNumber: Int, fromBirthTime: Bool = true, in calendar: Calendar) -> DateInterval {
        if fromBirthTime, let birthTime {
            let birth = birthTime.date(on: birthDate, in: calendar)
            return DateInterval(start: birth.addingTimeInterval(Double(dayNumber - 1) * 86_400), duration: 86_400)
        }
        let start = calendar.date(byAdding: .day, value: dayNumber - 1, to: calendar.startOfDay(for: birthDate))!
        return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start)!)
    }

    /// Day 1 is the first 24 hours, or the birth date without a Birth time. Zero or less before birth.
    func ageDayNumber(at date: Date, fromBirthTime: Bool = true, in calendar: Calendar) -> Int {
        if fromBirthTime, let birthTime {
            let elapsed = date.timeIntervalSince(birthTime.date(on: birthDate, in: calendar))
            return Int((elapsed / 86_400).rounded(.down)) + 1
        }
        let birthDay = calendar.startOfDay(for: birthDate)
        return (calendar.dateComponents([.day], from: birthDay, to: calendar.startOfDay(for: date)).day ?? 0) + 1
    }
}
