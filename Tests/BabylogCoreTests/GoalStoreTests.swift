import BabylogCore
import Foundation
import Testing

private let gran = MemberID(rawValue: "gran")

@MainActor
@Suite("Goals in the store")
struct GoalStoreTests {
    let phone: Phone
    let robin: Baby

    init() throws {
        phone = try Phone(now: utc(2026, 3, 10, 9))
        robin = try phone.addBaby(born: utc(2026, 3, 8))
    }

    var log: BabyLog { phone.log }

    func wetDiapers(
        atLeast target: Double = 6,
        from day: CalendarDay = CalendarDay(year: 2026, month: 3, day: 10),
        for baby: BabyID? = nil,
        name: String? = nil
    ) -> Goal {
        Goal(
            familyID: phone.family.id,
            babyID: baby ?? robin.id,
            name: name,
            subject: .diaper(.wet),
            metric: .totalCount,
            schedule: .steady(window: .calendarDay, revisions: [GoalTargetRevision(effectiveDay: day, comparison: .atLeast(target))]),
            createdAt: log.now
        )
    }

    func targets(_ goal: Goal) throws -> [GoalComparison] {
        try log.goalHistory(for: goal.id, days: 3, calendar: .utc).map(\.target)
    }

    // MARK: Adding and reading

    @Test("A Goal added for a Baby is there with its name trimmed, and a blank name falls back to the generated one")
    func addAndRead() throws {
        let named = try log.addGoal(wetDiapers(name: "  Wets  "))
        phone.clock.advance(by: .seconds(60))
        let unnamed = try log.addGoal(wetDiapers(atLeast: 4, name: "   "))

        #expect(named.name == "Wets")
        #expect(unnamed.name == nil)
        #expect(unnamed.displayName() == "Wet diapers")
        #expect(try log.goal(named.id) == named)
        #expect(try log.goals(for: robin.id) == [named, unnamed])
        #expect(try log.goals(in: phone.family.id) == [named, unnamed])
    }

    @Test("Goals list oldest first, and each Baby's list holds only their own")
    func perBabyLists() throws {
        let sky = try phone.addBaby("Sky", born: utc(2026, 2, 1))
        phone.clock.set(utc(2026, 3, 10, 10))
        let later = try log.addGoal(wetDiapers())
        phone.clock.set(utc(2026, 3, 10, 9))
        let earlier = try log.addGoal(wetDiapers())
        let skys = try log.addGoal(wetDiapers(for: sky.id))

        #expect(try log.goals(for: robin.id) == [earlier, later])
        #expect(try log.goals(for: sky.id) == [skys])
        let nineOClock = [earlier, skys].sorted { $0.id.rawValue < $1.id.rawValue }
        #expect(try log.goals(in: phone.family.id) == nineOClock + [later])
    }

    @Test("The Newborn diaper chart adds its Wet and Dirty Goals together, sharing one preset group")
    func newbornDiaperChart() throws {
        let pair = GoalPresets.newbornDiaperChart(familyID: phone.family.id, babyID: robin.id, now: log.now)

        let added = try log.addGoals(pair)

        let goals = try log.goals(for: robin.id)
        #expect(Set(goals) == Set(added))
        #expect(Set(goals.map(\.subject)) == [.diaper(.wet), .diaper(.dirty)])
        #expect(Set(goals.compactMap(\.preset)).count == 1)
        #expect(goals.allSatisfy { $0.preset?.kind == .newbornDiaperChart })
    }

    @Test("Adding several Goals adds none when one of them is invalid")
    func addGoalsIsAtomic() throws {
        let pair = GoalPresets.newbornDiaperChart(familyID: phone.family.id, babyID: robin.id, now: log.now)
        var broken = pair[1]
        broken.schedule = .ageStepped(steps: [], endsAfterLastStep: false)

        #expect(throws: GoalError.emptySchedule) { try log.addGoals([pair[0], broken]) }
        #expect(try log.goals(in: phone.family.id, includeArchived: true).isEmpty)
    }

    // MARK: Archiving and deleting

    @Test("An Archived Goal leaves the lists until it is brought back, and keeps when it was Archived")
    func archive() throws {
        let goal = try log.addGoal(wetDiapers())
        phone.clock.set(utc(2026, 3, 11, 9))

        try log.archiveGoal(goal.id)
        phone.clock.set(utc(2026, 3, 12, 9))
        try log.archiveGoal(goal.id)

        #expect(try log.goals(for: robin.id).isEmpty)
        #expect(try log.goals(in: phone.family.id).isEmpty)
        #expect(try log.goals(for: robin.id, includeArchived: true).map(\.archivedAt) == [utc(2026, 3, 11, 9)])
        #expect(try log.goalEvaluations(for: robin.id, calendar: .utc).isEmpty)
        #expect(try log.goalEvaluations(for: robin.id, includeArchived: true, calendar: .utc).count == 1)

        try log.unarchiveGoal(goal.id)

        #expect(try log.goals(for: robin.id) == [goal])
    }

    @Test("A deleted Goal is gone for good, and its Entries stay")
    func delete() throws {
        let goal = try log.addGoal(wetDiapers())
        let diaper = try log.logDiaperChange(for: robin.id, contents: .wet)

        try log.deleteGoal(goal.id)

        #expect(try log.goal(goal.id) == nil)
        #expect(try log.goals(for: robin.id, includeArchived: true).isEmpty)
        #expect(try log.entry(diaper.id) == diaper)
        #expect(throws: StoreError.notFound(.goal, id: goal.id.rawValue)) { try log.deleteGoal(goal.id) }
        #expect(throws: StoreError.notFound(.goal, id: goal.id.rawValue)) { try log.archiveGoal(goal.id) }
        #expect(throws: StoreError.notFound(.goal, id: goal.id.rawValue)) { try log.updateGoal(goal.id) { $0.name = "x" } }
    }

    // MARK: Changing the target

    @Test("A new target applies from today on, and past days keep the old one")
    func targetChangeIsForwardOnly() throws {
        let goal = try log.addGoal(wetDiapers(atLeast: 6))
        phone.clock.set(utc(2026, 3, 12, 9))

        try log.updateGoalTarget(goal.id, comparison: .atLeast(8), updatePastDays: false, calendar: .utc)

        #expect(try targets(goal) == [.atLeast(6), .atLeast(6), .atLeast(8)])
    }

    @Test("Changing the target twice in a day keeps only the last one for that day")
    func sameDayChangeOverwrites() throws {
        let goal = try log.addGoal(wetDiapers(atLeast: 6))
        phone.clock.set(utc(2026, 3, 12, 9))

        try log.updateGoalTarget(goal.id, comparison: .atLeast(8), updatePastDays: false, calendar: .utc)
        phone.clock.set(utc(2026, 3, 12, 15))
        let edited = try log.updateGoalTarget(goal.id, comparison: .atLeast(9), updatePastDays: false, calendar: .utc)

        #expect(edited.schedule == .steady(window: .calendarDay, revisions: [
            GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 10), comparison: .atLeast(6)),
            GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 12), comparison: .atLeast(9)),
        ]))
        #expect(try log.goal(goal.id) == edited)
    }

    @Test("Updating past days too puts the new target on every day")
    func updatePastDays() throws {
        let goal = try log.addGoal(wetDiapers(atLeast: 6))
        phone.clock.set(utc(2026, 3, 11, 9))
        try log.updateGoalTarget(goal.id, comparison: .atLeast(8), updatePastDays: false, calendar: .utc)
        phone.clock.set(utc(2026, 3, 12, 9))

        try log.updateGoalTarget(goal.id, comparison: .range(min: 5, max: 7), updatePastDays: true, calendar: .utc)

        #expect(try targets(goal) == Array(repeating: .range(min: 5, max: 7), count: 3))
    }

    @Test("A Goal's name, Baby, and schedule can be edited")
    func edit() throws {
        let sky = try phone.addBaby("Sky", born: utc(2026, 2, 1))
        let goal = try log.addGoal(wetDiapers())

        let edited = try log.updateGoal(goal.id) {
            $0.name = " Sky's wets "
            $0.babyID = sky.id
            $0.schedule = .ageStepped(steps: [GoalAgeStep(dayNumber: 1, comparison: .atLeast(1))], endsAfterLastStep: true)
        }

        #expect(edited.name == "Sky's wets")
        #expect(try log.goals(for: sky.id) == [edited])
        #expect(try log.goals(for: robin.id).isEmpty)
    }

    // MARK: Validation

    @Test("A Goal is refused when its schedule has no target")
    func emptySchedule() throws {
        var steady = wetDiapers()
        steady.schedule = .steady(window: .calendarDay, revisions: [])
        var stepped = wetDiapers()
        stepped.schedule = .ageStepped(steps: [], endsAfterLastStep: false)

        var custom = wetDiapers()
        custom.schedule = .custom(start: CalendarDay(year: 2026, month: 3, day: 10), targets: [])

        #expect(throws: GoalError.emptySchedule) { try log.addGoal(steady) }
        #expect(throws: GoalError.emptySchedule) { try log.addGoal(stepped) }
        #expect(throws: GoalError.emptySchedule) { try log.addGoal(custom) }
    }

    @Test("A target below zero, not a number, an upside-down Range, or a step before Day 1 is refused", arguments: [
        GoalSchedule.steady(window: .calendarDay, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 10), comparison: .atLeast(-1))]),
        .steady(window: .calendarDay, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 10), comparison: .atMost(.nan))]),
        .steady(window: .calendarDay, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 10), comparison: .atMost(.infinity))]),
        .steady(window: .calendarDay, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 10), comparison: .range(min: 8, max: 6))]),
        .ageStepped(steps: [GoalAgeStep(dayNumber: 0, comparison: .atLeast(1))], endsAfterLastStep: false),
        .ageStepped(steps: [GoalAgeStep(dayNumber: 1, comparison: .atLeast(-2))], endsAfterLastStep: false),
        .custom(start: CalendarDay(year: 2026, month: 3, day: 10), targets: [.atMost(6), .range(min: 8, max: 6)]),
    ])
    func invalidTarget(schedule: GoalSchedule) throws {
        var goal = wetDiapers()
        goal.schedule = schedule

        #expect(throws: GoalError.invalidTarget) { try log.addGoal(goal) }
    }

    @Test("A metric the subject can't be measured by is refused")
    func invalidMetric() throws {
        let temperature = try log.createCustomCategory(in: phone.family.id, name: "Temperature", mode: .moment)
        var volume = wetDiapers()
        volume.metric = .totalVolume
        var number = wetDiapers()
        number.subject = .custom(temperature.id)
        number.metric = .totalCustomNumber

        #expect(throws: GoalError.invalidMetricForSubject) { try log.addGoal(volume) }
        #expect(throws: GoalError.invalidMetricForSubject) { try log.addGoal(number) }
    }

    @Test("A window the metric can't be judged over is refused")
    func invalidWindow() throws {
        let day = CalendarDay(year: 2026, month: 3, day: 10)
        var dailyAverageByDay = wetDiapers()
        dailyAverageByDay.metric = .dailyAverageCount
        var totalOverWeek = wetDiapers()
        totalOverWeek.schedule = .steady(window: .rollingDays(.seven), revisions: [GoalTargetRevision(effectiveDay: day, comparison: .atLeast(1))])
        var steppedAverage = wetDiapers()
        steppedAverage.metric = .dailyAverageCount
        steppedAverage.schedule = .ageStepped(steps: [GoalAgeStep(dayNumber: 1, comparison: .atLeast(1))], endsAfterLastStep: false)

        #expect(throws: GoalError.invalidWindowForMetric) { try log.addGoal(dailyAverageByDay) }
        #expect(throws: GoalError.invalidWindowForMetric) { try log.addGoal(totalOverWeek) }
        var customAverage = wetDiapers()
        customAverage.metric = .dailyAverageCount
        customAverage.schedule = .custom(start: day, targets: [.atLeast(1)])
        #expect(throws: GoalError.invalidWindowForMetric) { try log.addGoal(steppedAverage) }
        #expect(throws: GoalError.invalidWindowForMetric) { try log.addGoal(customAverage) }
    }

    @Test("A Goal for a Custom category is checked against how that category logs")
    func customCategoryGoal() throws {
        let temperature = try log.createCustomCategory(in: phone.family.id, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°C")
        var goal = wetDiapers()
        goal.subject = .custom(temperature.id)
        goal.metric = .averageCustomNumberPerEntry
        goal.schedule = .steady(
            window: .calendarDay,
            revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 10), comparison: .range(min: 36.5, max: 37.5))]
        )

        let added = try log.addGoal(goal)

        #expect(try log.goal(added.id)?.subject == .custom(temperature.id))
        var unknown = goal
        unknown.subject = .custom(CustomCategoryID(rawValue: "gone"))
        #expect(throws: StoreError.notFound(.customCategory, id: "gone")) { try log.addGoal(unknown) }
    }

    @Test("A Goal is refused for a Baby who isn't in its Family")
    func unknownBaby() throws {
        let other = try Phone()
        let stranger = try other.addBaby("Stranger")

        #expect(throws: StoreError.notFound(.baby, id: "nobody")) { try log.addGoal(wetDiapers(for: BabyID(rawValue: "nobody"))) }
        // The other phone's store has its own Family, so its Baby can't take a Goal from this one.
        let foreign = Goal(familyID: phone.family.id, babyID: stranger.id, subject: .sleep, metric: .totalDuration,
                           schedule: wetDiapers().schedule, createdAt: log.now)
        #expect(throws: StoreError.notFound(.baby, id: stranger.id.rawValue)) { try other.log.addGoal(foreign) }
    }

    @Test("An edit that makes a Goal invalid changes nothing")
    func invalidEditChangesNothing() throws {
        let goal = try log.addGoal(wetDiapers())

        #expect(throws: GoalError.invalidMetricForSubject) { try log.updateGoal(goal.id) { $0.metric = .totalVolume } }
        #expect(throws: GoalError.invalidTarget) {
            try log.updateGoalTarget(goal.id, comparison: .atLeast(-1), updatePastDays: false, calendar: .utc)
        }
        #expect(try log.goal(goal.id) == goal)
    }

    // MARK: Evaluating

    @Test("The store judges each Goal against the Baby's Entries, Family Overnight, and Birth time")
    func evaluations() throws {
        let pair = try log.addGoals(GoalPresets.newbornDiaperChart(familyID: phone.family.id, babyID: robin.id, now: log.now))
        let wet = try #require(pair.first { $0.subject == .diaper(.wet) })
        try log.logDiaperChange(for: robin.id, contents: .wet, at: utc(2026, 3, 10, 6))
        try log.logDiaperChange(for: robin.id, contents: .both, at: utc(2026, 3, 10, 8))

        let current = try #require(try log.evaluateGoal(wet.id, calendar: .utc)).current

        #expect(current.label == .ageDay(3))
        #expect(current.actual == 2)
        #expect(current.target == .atLeast(3))
        #expect(current.state == .inProgress)
        #expect(try log.goalEvaluations(for: robin.id, calendar: .utc).count == 2)
        #expect(try log.goalAgeSteppedGrid(for: wet.id, throughDay: 7, calendar: .utc).map(\.target)
            == [1, 2, 3, 5, 6, 6, 6].map { GoalComparison.atLeast($0) })
        #expect(try log.goalHistory(for: wet.id, days: 14, calendar: .utc).map(\.dayNumber) == [1, 2, 3])

        try log.updateBaby(robin.id) { $0.birthTime = ClockTime(hour: 10) }

        // Born 8 March at 10:00, so 9:00 on 10 March is still Day 2.
        #expect(try log.evaluateGoal(wet.id, calendar: .utc)?.current.label == .ageDay(2))
        #expect(try log.goalAgeSteppedGrid(for: wet.id, throughDay: 1, calendar: .utc).first?.label == .firstTwentyFourHours)
    }

    @Test("A custom Goal is listed before it starts, and an edit to its days is judged from then on")
    func customGoal() throws {
        var goal = wetDiapers()
        goal.schedule = .custom(start: CalendarDay(year: 2026, month: 3, day: 11), targets: [.atLeast(1), .atLeast(2)])
        let added = try log.addGoal(goal)

        #expect(try log.goalEvaluations(for: robin.id, calendar: .utc).map(\.phase) == [.upcoming])
        #expect(try log.goalHistory(for: added.id, calendar: .utc).isEmpty)

        try log.updateGoal(added.id) {
            $0.schedule = .custom(start: CalendarDay(year: 2026, month: 3, day: 10), targets: [.atMost(3), .atMost(2), .atMost(1)])
        }

        let evaluation = try #require(try log.evaluateGoal(added.id, calendar: .utc))
        #expect(evaluation.phase == .active)
        #expect(evaluation.current.target == .atMost(3))
        #expect(try log.goalCustomDays(for: added.id, calendar: .utc).map(\.target) == [.atMost(3), .atMost(2), .atMost(1)])
    }

    @Test("A gone Goal has no evaluation or history")
    func goneGoal() throws {
        let id = GoalID(rawValue: "gone")

        #expect(try log.evaluateGoal(id) == nil)
        #expect(try log.goalHistory(for: id).isEmpty)
        #expect(try log.goalAgeSteppedGrid(for: id, throughDay: 7).isEmpty)
    }

    @Test("A Daily chart draws the line of a Goal that measures exactly its bars")
    func chartOverlays() throws {
        var anyDiapers = wetDiapers(atLeast: 8)
        anyDiapers.subject = .diaper(.any)
        let drawn = try log.addGoal(anyDiapers)
        try log.addGoal(wetDiapers())
        let days = [utc(2026, 3, 9), utc(2026, 3, 10)]

        let overlays = try log.goalChartOverlays(for: robin.id, subject: .diaper(.any), measure: .count, days: days, calendar: .utc)

        #expect(overlays.map(\.goal) == [drawn])
        #expect(overlays.first?.points.map(\.comparison) == [.atLeast(8), .atLeast(8)])
        #expect(try log.goalChartOverlays(for: robin.id, subject: .diaper(.any), measure: .volume, days: days, calendar: .utc).isEmpty)
    }

    // MARK: Birth time and Overnight

    @Test("A Baby gets a Birth time when added or edited, and has none otherwise")
    func birthTime() throws {
        let sky = try log.addBaby(to: phone.family.id, name: "Sky", birthDate: utc(2026, 3, 1), sex: .male, birthTime: ClockTime(hour: 7, minute: 25))

        #expect(try log.baby(robin.id)?.birthTime == nil)
        #expect(try log.baby(sky.id)?.birthTime == ClockTime(hour: 7, minute: 25))

        try log.updateBaby(robin.id) { $0.birthTime = ClockTime(hour: 23, minute: 59) }
        try log.updateBaby(sky.id) { $0.birthTime = nil }

        #expect(try log.baby(robin.id)?.birthTime == ClockTime(hour: 23, minute: 59))
        #expect(try log.baby(sky.id)?.birthTime == nil)
    }

    @Test("The Family's Overnight starts as 7 PM to 7 AM, and a new one decides which Sleeps are night sleep")
    func overnight() throws {
        let nineThirty = Sleep(start: utc(2026, 3, 10, 21, 30))
        let sixAM = Sleep(start: utc(2026, 3, 10, 6))
        #expect(try log.family(phone.family.id)?.settings.overnight == .default)

        try log.updateFamily(phone.family.id) { $0.settings.overnight = OvernightWindow(start: ClockTime(hour: 22), end: ClockTime(hour: 5, minute: 30)) }

        let overnight = try #require(try log.family(phone.family.id)?.settings.overnight)
        #expect(overnight == OvernightWindow(start: ClockTime(hour: 22), end: ClockTime(hour: 5, minute: 30)))
        #expect(nineThirty.period(overnight: overnight, in: .utc) == .nap)
        #expect(sixAM.period(overnight: overnight, in: .utc) == .nap)
        #expect(Sleep(start: utc(2026, 3, 10, 23)).period(overnight: overnight, in: .utc) == .night)
    }

    // MARK: Roles

    @Test("A Caregiver can add, edit, Archive, and delete Goals")
    func caregiverManagesGoals() throws {
        try log.joinAsCaregiver()

        let goal = try log.addGoal(wetDiapers())
        try log.updateGoalTarget(goal.id, comparison: .atLeast(7), updatePastDays: true, calendar: .utc)
        try log.updateGoal(goal.id) { $0.name = "Gran's" }
        try log.archiveGoal(goal.id)
        try log.unarchiveGoal(goal.id)

        #expect(try log.goals(for: robin.id).map(\.name) == ["Gran's"])
        try log.deleteGoal(goal.id)
        #expect(try log.goals(for: robin.id, includeArchived: true).isEmpty)
    }

    @Test("A Caregiver can't change the Family's Overnight or a Baby's Birth time")
    func caregiverCantChangeOvernightOrBirthTime() throws {
        try log.joinAsCaregiver()

        #expect(throws: PermissionError.parentOnly) {
            try log.updateFamily(phone.family.id) { $0.settings.overnight = OvernightWindow(start: ClockTime(hour: 20), end: ClockTime(hour: 6)) }
        }
        #expect(throws: PermissionError.parentOnly) { try log.updateBaby(robin.id) { $0.birthTime = ClockTime(hour: 4) } }
        #expect(throws: PermissionError.parentOnly) {
            try log.addBaby(to: phone.family.id, name: "Sky", birthDate: utc(2026, 3, 1), sex: .male, birthTime: ClockTime(hour: 4))
        }
        #expect(try log.family(phone.family.id)?.settings.overnight == .default)
        #expect(try log.baby(robin.id)?.birthTime == nil)
    }
}

extension BabyLog {
    /// Gran joins the Family with no role picked, so as a Caregiver, and uses this store from then on.
    fileprivate func joinAsCaregiver() throws {
        let family = try #require(try families().first)
        currentMemberID = gran
        try joinFamily(family.id, displayName: "Gran")
    }
}
