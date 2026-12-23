import BabylogCore
import Foundation
import Testing

private let home = FamilyID(rawValue: "home")
private let robin = Baby(id: BabyID(rawValue: "robin"), familyID: home, name: "Robin", birthDate: utc(2026, 3, 1), sex: .female)
private let sam = BabyID(rawValue: "sam")
private func march(_ day: Int) -> CalendarDay { CalendarDay(year: 2026, month: 3, day: day) }

private func entry(_ payload: EntryPayload, for baby: BabyID = robin.id, deleted: Bool = false) -> Entry {
    Entry(
        babyID: baby,
        payload: payload,
        loggedBy: mum,
        lastEditedBy: mum,
        deletedAt: deleted ? utc(2026, 3, 10) : nil,
        createdAt: payload.startedAt ?? utc(2026, 3, 1)
    )
}

private func diaper(_ contents: DiaperContents, _ at: Date) -> Entry {
    entry(.diaper(DiaperChange(at: at, contents: contents)))
}

private func bottle(_ milliliters: Double?, _ contents: BottleContents? = nil, at: Date) -> Entry {
    entry(.bottle(BottleFeed(at: at, amount: milliliters.map { Volume(milliliters: $0) }, contents: contents)))
}

private func sleep(_ start: Date, _ end: Date?) -> Entry {
    entry(.sleep(Sleep(start: start, end: end)))
}

private func steady(
    _ subject: GoalSubject,
    _ metric: GoalMetric,
    _ window: GoalWindow,
    _ comparison: GoalComparison,
    from day: CalendarDay = march(10)
) -> Goal {
    Goal(
        familyID: home,
        babyID: robin.id,
        subject: subject,
        metric: metric,
        schedule: .steady(window: window, revisions: [GoalTargetRevision(effectiveDay: day, comparison: comparison)]),
        createdAt: utc(2026, 3, 10)
    )
}

private func stepped(_ subject: GoalSubject, minimums: [Double], endsAfterLastStep: Bool = false) -> Goal {
    let steps = minimums.enumerated().map { GoalAgeStep(dayNumber: $0.offset + 1, comparison: .atLeast($0.element)) }
    return Goal(
        familyID: home,
        babyID: robin.id,
        subject: subject,
        metric: .totalCount,
        schedule: .ageStepped(steps: steps, endsAfterLastStep: endsAfterLastStep),
        createdAt: utc(2026, 3, 1)
    )
}

private func weaning(
    _ maximums: [Double] = [600, 500, 400],
    subject: GoalSubject = .bottle(.breastMilk),
    from start: CalendarDay = march(12)
) -> Goal {
    Goal(
        familyID: home,
        babyID: robin.id,
        subject: subject,
        metric: .totalVolume,
        schedule: .custom(start: start, targets: maximums.map { .atMost($0) }),
        createdAt: utc(2026, 3, 10)
    )
}

private func evaluate(
    _ goal: Goal,
    _ entries: [Entry],
    now: Date,
    baby: Baby = robin,
    settings: FamilySettings = FamilySettings()
) throws -> GoalEvaluation {
    try #require(GoalEvaluator.evaluate(goal, baby: baby, settings: settings, entries: entries, now: now, calendar: .utc))
}

@Suite("Goal presets")
struct GoalPresetTests {
    @Test("The Newborn diaper chart pairs Wet and Dirty minimums for Day 1 to 7 and holds Day 7's after")
    func newbornDiaperChart() throws {
        let goals = GoalPresets.newbornDiaperChart(familyID: home, babyID: robin.id, now: utc(2026, 3, 1), groupID: "chart")
        let wet = try #require(goals.first { $0.subject == .diaper(.wet) })
        let dirty = try #require(goals.first { $0.subject == .diaper(.dirty) })

        #expect(goals.count == 2)
        #expect(goals.allSatisfy { $0.metric == .totalCount && $0.preset == GoalPresetTag(groupID: "chart", kind: .newbornDiaperChart) })
        #expect((1...8).map { wet.schedule.target(forAgeDay: $0) } == [1, 2, 3, 5, 6, 6, 6, 6].map { GoalComparison.atLeast($0) })
        #expect((1...8).map { dirty.schedule.target(forAgeDay: $0) } == [1, 1, 2, 2, 3, 3, 3, 3].map { GoalComparison.atLeast($0) })
        #expect(wet.schedule.target(forAgeDay: 60) == .atLeast(6))
        #expect(wet.displayName() == "Wet diapers")
        #expect(dirty.displayName() == "Dirty diapers")
    }

    @Test("Overnight sleep stretch wants one Sleep of at least 4 hours each Overnight")
    func overnightSleepStretch() {
        let goal = GoalPresets.overnightSleepStretch(familyID: home, babyID: robin.id, now: utc(2026, 3, 10, 9), calendar: .utc)

        #expect(goal.subject == .sleep)
        #expect(goal.metric == .longestDuration)
        #expect(goal.schedule == .steady(window: .overnight, revisions: [GoalTargetRevision(effectiveDay: march(10), comparison: .atLeast(4 * 3600))]))
        #expect(goal.preset?.kind == .overnightSleepStretch)
        #expect(goal.displayName() == "Overnight sleep stretch")
    }

    @Test("Daily milk average wants Bottle feeds of any contents to average 24 fl oz a day over 7 days")
    func dailyMilkAverage() {
        let goal = GoalPresets.dailyMilkAverage(familyID: home, babyID: robin.id, now: utc(2026, 3, 10, 9), calendar: .utc)

        #expect(goal.subject == .bottle(.any))
        #expect(goal.metric == .dailyAverageVolume)
        #expect(goal.schedule == .steady(window: .rollingDays(.seven), revisions: [GoalTargetRevision(effectiveDay: march(10), comparison: .atLeast(24 * 29.5735295625))]))
        #expect(goal.preset?.kind == .dailyMilkAverage)
        #expect(goal.displayName() == "Daily milk average")
    }

    @Test("A Member's own name wins over the generated one, unless it is blank")
    func names() {
        var goal = steady(.custom(CustomCategoryID(rawValue: "tummy")), .totalDuration, .calendarDay, .atLeast(600))
        let tummy = CustomCategory(id: CustomCategoryID(rawValue: "tummy"), familyID: home, name: "Tummy time", mode: .timed)
        #expect(goal.displayName(customCategories: [tummy]) == "Tummy time")
        goal.name = "  "
        #expect(goal.displayName(customCategories: [tummy]) == "Tummy time")
        goal.name = " Floor play "
        #expect(goal.displayName(customCategories: [tummy]) == "Floor play")
        #expect(steady(.diaper(.any), .totalCount, .calendarDay, .atLeast(8)).displayName() == "Diaper changes")
    }
}

@Suite("Goal choices")
struct GoalChoiceTests {
    @Test("Each subject offers the metrics its Entries can be measured by")
    func metrics() {
        #expect(GoalMetric.validMetrics(for: .diaper(.wet)) == [.totalCount, .dailyAverageCount])
        #expect(GoalMetric.validMetrics(for: .sleep).contains(.longestDuration))
        #expect(!GoalMetric.validMetrics(for: .sleep).contains(.totalVolume))
        #expect(GoalMetric.validMetrics(for: .bottle(.any)).contains(.averageVolumePerEntry))
        #expect(!GoalMetric.validMetrics(for: .feed).contains(.totalVolume))

        let counter = CustomCategory(familyID: home, name: "Vitamin D", mode: .moment)
        let timedNumber = CustomCategory(familyID: home, name: "Bath", mode: .timed, unit: "°C", tracksNumber: true)
        #expect(GoalMetric.validMetrics(for: .custom(counter.id), customCategory: counter) == [.totalCount, .dailyAverageCount])
        #expect(Set(GoalMetric.validMetrics(for: .custom(timedNumber.id), customCategory: timedNumber)) == Set(GoalMetric.allCases.filter { $0.unitKind != .volume }))
    }

    @Test("Daily averages run over 7, 14, or 30 days; totals and longest stretches over one window")
    func windows() {
        let rolling: [GoalWindow] = [.rollingDays(.seven), .rollingDays(.fourteen), .rollingDays(.thirty)]
        let short: [GoalWindow] = [.calendarDay, .overnight, .daytime, .rolling24Hours]
        #expect(GoalWindow.validWindows(for: .dailyAverageVolume) == rolling)
        #expect(GoalWindow.validWindows(for: .averageVolumePerEntry) == short + rolling)
        #expect(GoalWindow.validWindows(for: .totalCount) == short)
        #expect(GoalWindow.validWindows(for: .longestDuration) == short)
    }

    @Test(
        "Status follows the comparison and whether the window has closed",
        arguments: [
            (GoalComparison.atLeast(6), 6.0, false, GoalStatusState.met),
            (.atLeast(6), 5, false, .inProgress),
            (.atLeast(6), 5, true, .missed),
            (.atMost(4), 4, false, .onTrack),
            (.atMost(4), 4, true, .met),
            (.atMost(4), 4.5, false, .over),
            (.range(min: 700, max: 950), 800, false, .inRange),
            (.range(min: 700, max: 950), 800, true, .met),
            (.range(min: 700, max: 950), 600, false, .inProgress),
            (.range(min: 700, max: 950), 600, true, .missed),
            (.range(min: 700, max: 950), 960, false, .over),
        ]
    )
    func status(comparison: GoalComparison, actual: Double, isComplete: Bool, state: GoalStatusState) {
        #expect(comparison.state(for: actual, isComplete: isComplete) == state)
    }

    @Test("Six 4 fl oz bottles meet a 24 fl oz target despite rounding in milliliters")
    func ouncesMeetOunceTarget() throws {
        let fourOunces = Volume(4, .fluidOunces).milliliters
        let bottles = (0..<6).map { bottle(fourOunces, at: utc(2026, 3, 10, 2 + $0)) }
        let goal = steady(.bottle(.any), .totalVolume, .calendarDay, .atLeast(Volume(24, .fluidOunces).milliliters))

        #expect(try evaluate(goal, bottles, now: utc(2026, 3, 10, 9)).current.state == .met)
    }
}

@Suite("Goal target revisions")
struct GoalRevisionTests {
    @Test("A new Goal's first target judges the days before it too")
    func initialTargetIsRetroactive() throws {
        let goal = steady(.diaper(.any), .totalCount, .calendarDay, .atLeast(8))
        let history = GoalEvaluator.history(
            for: goal,
            baby: robin,
            settings: FamilySettings(),
            entries: [diaper(.wet, utc(2026, 3, 7, 10))],
            days: 4,
            now: utc(2026, 3, 10, 9),
            calendar: .utc
        )

        #expect(goal.schedule.target(for: march(1)) == .atLeast(8))
        #expect(history.map(\.label) == [.day(march(7)), .day(march(8)), .day(march(9)), .today])
        #expect(history.map(\.actual) == [1, 0, 0, 0])
        #expect(history.map(\.state) == [.missed, .missed, .missed, .inProgress])
    }

    @Test("A new target applies from its day on and leaves earlier days on the old one")
    func editIsForwardOnly() throws {
        var goal = steady(.bottle(.any), .totalVolume, .calendarDay, .atLeast(600))
        goal.schedule.applySteadyTarget(.atLeast(800), on: march(12), updatePastDays: false)

        #expect(goal.schedule.target(for: march(11)) == .atLeast(600))
        #expect(goal.schedule.target(for: march(12)) == .atLeast(800))
        #expect(goal.schedule.target(for: march(20)) == .atLeast(800))

        let entries = [bottle(700, at: utc(2026, 3, 11, 10)), bottle(700, at: utc(2026, 3, 12, 10))]
        let history = GoalEvaluator.history(for: goal, baby: robin, settings: FamilySettings(), entries: entries, days: 3, now: utc(2026, 3, 13, 9), calendar: .utc)
        #expect(history.map(\.target) == [.atLeast(600), .atLeast(800), .atLeast(800)])
        #expect(history.map(\.state) == [.met, .missed, .inProgress])
    }

    @Test("Changing the target twice in a day keeps only the last change")
    func sameDayOverwrites() {
        var goal = steady(.bottle(.any), .totalVolume, .calendarDay, .atLeast(600))
        goal.schedule.applySteadyTarget(.atLeast(800), on: march(12), updatePastDays: false)
        goal.schedule.applySteadyTarget(.atLeast(750), on: march(12), updatePastDays: false)

        #expect(
            goal.schedule
                == .steady(
                    window: .calendarDay,
                    revisions: [
                        GoalTargetRevision(effectiveDay: march(10), comparison: .atLeast(600)),
                        GoalTargetRevision(effectiveDay: march(12), comparison: .atLeast(750)),
                    ]
                )
        )
    }

    @Test("Update past days too replaces every earlier target")
    func updatePastDays() {
        var goal = steady(.bottle(.any), .totalVolume, .calendarDay, .atLeast(600))
        goal.schedule.applySteadyTarget(.atLeast(800), on: march(12), updatePastDays: false)
        goal.schedule.applySteadyTarget(.atLeast(900), on: march(14), updatePastDays: true)

        #expect(goal.schedule == .steady(window: .calendarDay, revisions: [GoalTargetRevision(effectiveDay: march(10), comparison: .atLeast(900))]))
        #expect(goal.schedule.target(for: march(1)) == .atLeast(900))
    }

    @Test("A Goal with no target has nothing to judge")
    func noTarget() {
        let goal = Goal(familyID: home, babyID: robin.id, subject: .sleep, metric: .totalDuration, schedule: .steady(window: .calendarDay, revisions: []), createdAt: utc(2026, 3, 1))
        #expect(GoalEvaluator.evaluate(goal, baby: robin, settings: FamilySettings(), entries: [], now: utc(2026, 3, 10), calendar: .utc) == nil)
    }
}

@Suite("Goal evaluation")
struct GoalEvaluationTests {
    let now = utc(2026, 3, 10, 21)

    @Test("Deleted Entries and other Babies' Entries never count")
    func skipsDeletedAndOtherBabies() throws {
        let entries = [
            diaper(.wet, utc(2026, 3, 10, 8)),
            entry(.diaper(DiaperChange(at: utc(2026, 3, 10, 9), contents: .wet)), deleted: true),
            entry(.diaper(DiaperChange(at: utc(2026, 3, 10, 10), contents: .wet)), for: sam),
        ]
        let result = try evaluate(steady(.diaper(.any), .totalCount, .calendarDay, .atLeast(6)), entries, now: now).current

        #expect(result.actual == 1)
        #expect(result.label == .today)
        #expect(result.interval == DateInterval(start: utc(2026, 3, 10), end: utc(2026, 3, 11)))
        #expect(!result.isComplete)
    }

    @Test("A mixed Diaper change counts as one wet and one dirty")
    func mixedDiapers() throws {
        let entries = [diaper(.wet, utc(2026, 3, 10, 1)), diaper(.dirty, utc(2026, 3, 10, 2)), diaper(.both, utc(2026, 3, 10, 3))]
        let count = { (filter: DiaperGoalFilter) in
            try evaluate(steady(.diaper(filter), .totalCount, .calendarDay, .atLeast(1)), entries, now: self.now).current.actual
        }

        #expect(try count(.wet) == 2)
        #expect(try count(.dirty) == 2)
        #expect(try count(.any) == 3)
    }

    @Test("A mixed Bottle feed counts toward breast milk and formula; one with no contents only toward any")
    func bottleContents() throws {
        let entries = [
            bottle(60, .breastMilk, at: utc(2026, 3, 10, 1)),
            bottle(90, .formula, at: utc(2026, 3, 10, 4)),
            bottle(30, .mixed, at: utc(2026, 3, 10, 7)),
            bottle(50, nil, at: utc(2026, 3, 10, 10)),
        ]
        let volume = { (filter: BottleGoalFilter) in
            try evaluate(steady(.bottle(filter), .totalVolume, .calendarDay, .atLeast(1)), entries, now: self.now).current.actual
        }

        #expect(try volume(.any) == 230)
        #expect(try volume(.breastMilk) == 90)
        #expect(try volume(.formula) == 120)
    }

    @Test("Feeds count Breastfeeds and Bottle feeds together")
    func combinedFeeds() throws {
        let entries = [
            entry(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 2), sides: [.left])))),
            bottle(90, at: utc(2026, 3, 10, 5)),
            entry(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 6), sides: [.both]), amounts: [.both: Volume(milliliters: 100)]))),
        ]

        #expect(try evaluate(steady(.feed, .totalCount, .calendarDay, .atLeast(8)), entries, now: now).current.actual == 2)
        #expect(try evaluate(steady(.breastfeed, .totalCount, .calendarDay, .atLeast(8)), entries, now: now).current.actual == 1)
    }

    @Test("A running Sleep counts up to now")
    func runningSleep() throws {
        let goal = steady(.sleep, .longestDuration, .overnight, .atLeast(4 * 3600))
        let entries = [sleep(utc(2026, 3, 10, 20), nil)]

        let result = try evaluate(goal, entries, now: utc(2026, 3, 10, 23, 30)).current
        #expect(result.actual == 3.5 * 3600)
        #expect(result.state == .inProgress)
        #expect(result.label == .overnight)

        #expect(try evaluate(goal, entries, now: utc(2026, 3, 11, 0, 30)).current.state == .met)
    }

    @Test("A late nap counts toward the Overnight only from 7 PM, and the rest toward Daytime")
    func lateNapClipped() throws {
        let entries = [sleep(utc(2026, 3, 10, 17), utc(2026, 3, 10, 19, 30))]
        let at = utc(2026, 3, 10, 22)

        #expect(try evaluate(steady(.sleep, .totalDuration, .overnight, .atLeast(1)), entries, now: at).current.actual == 30 * 60)
        #expect(try evaluate(steady(.sleep, .longestDuration, .overnight, .atLeast(1)), entries, now: at).current.actual == 30 * 60)
        #expect(try evaluate(steady(.sleep, .totalDuration, .daytime, .atMost(4 * 3600)), entries, now: at).current.actual == 2 * 3600)
    }

    @Test("Night sleep past 7 AM counts toward that Daytime only from 7 AM")
    func morningSleepClipped() throws {
        let entries = [sleep(utc(2026, 3, 11, 5), utc(2026, 3, 11, 8))]
        let at = utc(2026, 3, 11, 12)
        let daytime = try evaluate(steady(.sleep, .totalDuration, .daytime, .atMost(4 * 3600)), entries, now: at).current
        let overnight = try evaluate(steady(.sleep, .totalDuration, .overnight, .atLeast(1)), entries, now: at).current

        #expect(daytime.actual == 3600)
        #expect(daytime.state == .onTrack)
        #expect(daytime.label == .today)
        #expect(overnight.actual == 2 * 3600)
    }

    @Test("The longest stretch is one Sleep, never two joined across a short wake")
    func longestIsOneEntry() throws {
        let entries = [sleep(utc(2026, 3, 10, 20), utc(2026, 3, 10, 22)), sleep(utc(2026, 3, 10, 22, 5), utc(2026, 3, 11, 1, 5))]
        let result = try evaluate(steady(.sleep, .longestDuration, .overnight, .atLeast(4 * 3600)), entries, now: utc(2026, 3, 11, 9)).current

        #expect(result.actual == 3 * 3600)
        #expect(result.sampleCount == 2)
        #expect(result.state == .missed)
    }

    @Test("The morning after shows last night's result until the next Overnight starts")
    func lastNightInTheMorning() throws {
        let goal = steady(.sleep, .longestDuration, .overnight, .atLeast(4 * 3600))
        let entries = [sleep(utc(2026, 3, 10, 22), utc(2026, 3, 11, 3))]

        let morning = try evaluate(goal, entries, now: utc(2026, 3, 11, 9)).current
        #expect(morning.label == .lastNight)
        #expect(morning.isComplete)
        #expect(morning.interval == DateInterval(start: utc(2026, 3, 10, 19), end: utc(2026, 3, 11, 7)))
        #expect(morning.state == .met)

        let evening = try evaluate(goal, entries, now: utc(2026, 3, 11, 19, 30)).current
        #expect(evening.label == .overnight)
        #expect(evening.interval.start == utc(2026, 3, 11, 19))
        #expect(evening.state == .inProgress)
    }

    @Test("Overnight Goals follow the Family's Overnight")
    func familyOvernight() throws {
        let settings = FamilySettings(overnight: OvernightWindow(start: ClockTime(hour: 21), end: ClockTime(hour: 6)))
        let entries = [sleep(utc(2026, 3, 10, 20), utc(2026, 3, 11, 2))]
        let result = try evaluate(steady(.sleep, .longestDuration, .overnight, .atLeast(4 * 3600)), entries, now: utc(2026, 3, 11, 9), settings: settings).current

        #expect(result.interval == DateInterval(start: utc(2026, 3, 10, 21), end: utc(2026, 3, 11, 6)))
        #expect(result.actual == 5 * 3600)
    }

    @Test("Rolling 24 hours counts what started in the 24 hours up to now")
    func rolling24Hours() throws {
        let goal = steady(.diaper(.any), .totalCount, .rolling24Hours, .atLeast(6))
        let entries = [diaper(.wet, utc(2026, 3, 9, 11)), diaper(.wet, utc(2026, 3, 9, 13)), diaper(.dirty, utc(2026, 3, 10, 11))]
        let at = utc(2026, 3, 10, 12)

        let current = try evaluate(goal, entries, now: at).current
        #expect(current.actual == 2)
        #expect(current.label == .last24Hours)
        #expect(current.interval == DateInterval(start: utc(2026, 3, 9, 12), end: at))

        let history = GoalEvaluator.history(for: goal, baby: robin, settings: FamilySettings(), entries: entries, days: 2, now: at, calendar: .utc)
        #expect(history.map(\.actual) == [1, 2])
        #expect(history.first?.label == .twentyFourHoursEnding(utc(2026, 3, 9, 12)))
    }

    @Test("A daily average leaves out today and the days before the first Bottle feed, but keeps empty days after it")
    func dailyAverageOverCompletedDays() throws {
        let goal = steady(.bottle(.any), .dailyAverageVolume, .rollingDays(.seven), .atLeast(700))
        let entries = [
            bottle(600, at: utc(2026, 3, 7, 10)),
            bottle(900, at: utc(2026, 3, 9, 10)),
            bottle(500, at: utc(2026, 3, 10, 7)),
        ]
        let result = try evaluate(goal, entries, now: utc(2026, 3, 10, 9)).current

        #expect(result.actual == 500)
        #expect(result.sampleCount == 3)
        #expect(result.interval == DateInterval(start: utc(2026, 3, 7), end: utc(2026, 3, 10)))
        #expect(result.isComplete)
        #expect(result.state == .missed)
        #expect(result.label == .rollingDays(.seven))
    }

    @Test("A daily average uses only the last N completed days")
    func dailyAverageWindowLength() throws {
        let goal = steady(.diaper(.any), .dailyAverageCount, .rollingDays(.seven), .atLeast(6))
        let entries = (1...9).map { diaper(.wet, utc(2026, 3, $0, 10)) } + [diaper(.wet, utc(2026, 3, 9, 11))]
        let result = try evaluate(goal, entries, now: utc(2026, 3, 10, 9)).current

        #expect(result.sampleCount == 7)
        #expect(result.actual == 8.0 / 7)
        #expect(result.interval.start == utc(2026, 3, 3))
    }

    @Test("With no completed day yet, a daily average shows today's total so far")
    func dailyAverageFallsBackToToday() throws {
        let entries = [bottle(200, at: utc(2026, 3, 10, 6))]
        let atLeast = try evaluate(steady(.bottle(.any), .dailyAverageVolume, .rollingDays(.seven), .atLeast(700)), entries, now: utc(2026, 3, 10, 9)).current
        let atMost = try evaluate(steady(.bottle(.any), .dailyAverageVolume, .rollingDays(.seven), .atMost(900)), entries, now: utc(2026, 3, 10, 9)).current

        #expect(atLeast.actual == 200)
        #expect(!atLeast.isComplete)
        #expect(atLeast.state == .inProgress)
        #expect(atMost.state == .onTrack)
        #expect(try evaluate(steady(.sleep, .dailyAverageDuration, .rollingDays(.seven), .atLeast(1)), [], now: utc(2026, 3, 10, 9)).current.actual == 0)
    }

    @Test("A daily average of time splits a Sleep across the days it runs through")
    func dailyAverageSplitsTime() throws {
        let goal = steady(.sleep, .dailyAverageDuration, .rollingDays(.seven), .atLeast(12 * 3600))
        let result = try evaluate(goal, [sleep(utc(2026, 3, 8, 22), utc(2026, 3, 9, 6))], now: utc(2026, 3, 10, 9)).current

        #expect(result.actual == 4 * 3600)
        #expect(result.sampleCount == 2)
    }

    @Test("An average per Entry leaves out Entries with nothing to measure")
    func perEntryAverageSkipsUnmeasured() throws {
        let bottles = [bottle(120, at: utc(2026, 3, 10, 1)), bottle(nil, at: utc(2026, 3, 10, 4)), bottle(180, at: utc(2026, 3, 10, 7))]
        let perBottle = try evaluate(steady(.bottle(.any), .averageVolumePerEntry, .calendarDay, .atLeast(120)), bottles, now: now).current
        #expect(perBottle.actual == 150)
        #expect(perBottle.sampleCount == 2)

        let feeds = [
            entry(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 1), sides: [.left])))),
            entry(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: utc(2026, 3, 10, 2), end: utc(2026, 3, 10, 2, 10))], endedAt: utc(2026, 3, 10, 2, 10)))),
            entry(.breastfeed(Breastfeed(sides: [Side(breast: .right, start: utc(2026, 3, 10, 5), end: utc(2026, 3, 10, 5, 20))], endedAt: utc(2026, 3, 10, 5, 20)))),
            entry(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: utc(2026, 3, 10, 20, 50))]))),
        ]
        let perFeed = try evaluate(steady(.breastfeed, .averageDurationPerEntry, .calendarDay, .atLeast(600)), feeds, now: now).current
        #expect(perFeed.actual == 15 * 60)
        #expect(perFeed.sampleCount == 2)

        let pumping = [
            entry(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 3), sides: [.both]), amounts: [.left: Volume(milliliters: 40), .right: Volume(milliliters: 60)]))),
            entry(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 6), sides: [.both])))),
        ]
        #expect(try evaluate(steady(.pumping, .averageVolumePerEntry, .calendarDay, .atLeast(1)), pumping, now: now).current.actual == 100)

        let weigh = CustomCategoryID(rawValue: "weigh")
        let custom = [
            entry(.custom(CustomEntry(categoryID: weigh, timing: .moment(at: utc(2026, 3, 10, 3)), value: 30))),
            entry(.custom(CustomEntry(categoryID: weigh, timing: .moment(at: utc(2026, 3, 10, 6))))),
            entry(.custom(CustomEntry(categoryID: CustomCategoryID(rawValue: "other"), timing: .moment(at: utc(2026, 3, 10, 6)), value: 90))),
        ]
        #expect(try evaluate(steady(.custom(weigh), .averageCustomNumberPerEntry, .calendarDay, .atLeast(1)), custom, now: now).current.actual == 30)
    }

    @Test("An average per Entry over 7 days covers today and the 6 days before")
    func perEntryAverageOverDays() throws {
        let goal = steady(.bottle(.any), .averageVolumePerEntry, .rollingDays(.seven), .atLeast(100))
        let entries = [bottle(60, at: utc(2026, 3, 3, 10)), bottle(120, at: utc(2026, 3, 4, 10)), bottle(180, at: utc(2026, 3, 10, 7))]
        let result = try evaluate(goal, entries, now: utc(2026, 3, 10, 9)).current

        #expect(result.actual == 150)
        #expect(result.interval == DateInterval(start: utc(2026, 3, 4), end: utc(2026, 3, 11)))
        #expect(result.state == .met)
    }

    @Test("With a Birth time, Day 1 is the first 24 hours from birth")
    func ageStepsFromBirthTime() throws {
        let born = Baby(id: robin.id, familyID: home, name: "Robin", birthDate: utc(2026, 3, 1), sex: .female, birthTime: ClockTime(hour: 14, minute: 30))
        let goal = stepped(.diaper(.wet), minimums: [1, 2, 3])
        let entries = [diaper(.wet, utc(2026, 3, 1, 14)), diaper(.wet, utc(2026, 3, 1, 15)), diaper(.wet, utc(2026, 3, 2, 15))]

        let first = try evaluate(goal, entries, now: utc(2026, 3, 2, 10), baby: born).current
        #expect(first.label == .firstTwentyFourHours)
        #expect(first.dayNumber == 1)
        #expect(first.interval == DateInterval(start: utc(2026, 3, 1, 14, 30), end: utc(2026, 3, 2, 14, 30)))
        #expect(first.actual == 1)
        #expect(first.state == .met)

        let second = try evaluate(goal, entries, now: utc(2026, 3, 2, 16), baby: born).current
        #expect(second.label == .ageDay(2))
        #expect(second.actual == 1)
        #expect(second.target == .atLeast(2))
        #expect(second.state == .inProgress)
    }

    @Test("With a Birth time, days past the last step follow the calendar")
    func heldDaysFollowTheCalendar() throws {
        let born = Baby(id: robin.id, familyID: home, name: "Robin", birthDate: utc(2026, 3, 1), sex: .female, birthTime: ClockTime(hour: 14, minute: 30))
        let goal = stepped(.diaper(.wet), minimums: [1, 2, 3, 5, 6, 6, 6])
        let morning = (0..<5).map { diaper(.wet, utc(2026, 3, 16, 2 * $0 + 1)) } + [diaper(.both, utc(2026, 3, 16, 11))]
        let afternoon = [diaper(.wet, utc(2026, 3, 16, 15)), diaper(.wet, utc(2026, 3, 16, 18)), diaper(.both, utc(2026, 3, 16, 20))]

        let evening = try evaluate(goal, morning + afternoon, now: utc(2026, 3, 16, 21, 31), baby: born).current
        #expect(evening.dayNumber == 16)
        #expect(evening.interval == DateInterval(start: utc(2026, 3, 16), end: utc(2026, 3, 17)))
        #expect(evening.actual == 9)

        let early = try evaluate(goal, morning, now: utc(2026, 3, 16, 12), baby: born).current
        #expect(early.dayNumber == 16)
        #expect(early.actual == 6)

        let lastBlock = try evaluate(goal, [], now: utc(2026, 3, 8, 8), baby: born).current
        #expect(lastBlock.dayNumber == 7)
        #expect(lastBlock.interval == DateInterval(start: utc(2026, 3, 7, 14, 30), end: utc(2026, 3, 8, 14, 30)))
    }

    @Test("Without a Birth time, each day of life is a calendar day from the birth date")
    func ageStepsFromBirthDate() throws {
        let goal = stepped(.diaper(.wet), minimums: [1, 2, 3])
        let result = try evaluate(goal, [diaper(.wet, utc(2026, 3, 1, 23)), diaper(.wet, utc(2026, 3, 2, 1))], now: utc(2026, 3, 2, 10)).current

        #expect(result.label == .ageDay(2))
        #expect(result.interval == DateInterval(start: utc(2026, 3, 2), end: utc(2026, 3, 3)))
        #expect(result.actual == 1)
    }

    @Test("An age-stepped Goal holds its last target, or ends after it when set to")
    func afterLastStep() throws {
        let hold = try evaluate(stepped(.diaper(.dirty), minimums: [1, 1, 2]), [], now: utc(2026, 3, 10, 9))
        #expect(!hold.isScheduleEnded)
        #expect(hold.current.dayNumber == 10)
        #expect(hold.current.target == .atLeast(2))

        let end = try evaluate(stepped(.diaper(.dirty), minimums: [1, 1, 2], endsAfterLastStep: true), [], now: utc(2026, 3, 10, 9))
        #expect(end.isScheduleEnded)
        #expect(end.current.dayNumber == 3)
        #expect(end.current.isComplete)
        #expect(end.current.state == .missed)
    }

    @Test("The day-by-day grid shows every step, days still to come included")
    func ageSteppedGrid() {
        let goal = stepped(.diaper(.wet), minimums: [1, 2, 3, 4, 6, 6, 6])
        let entries = [diaper(.wet, utc(2026, 3, 1, 10)), diaper(.both, utc(2026, 3, 2, 10)), diaper(.wet, utc(2026, 3, 2, 12))]
        let grid = GoalEvaluator.ageSteppedGrid(for: goal, baby: robin, settings: FamilySettings(), entries: entries, throughDay: 7, now: utc(2026, 3, 3, 9), calendar: .utc)

        #expect(grid.map(\.dayNumber) == Array(1...7))
        #expect(grid.map(\.actual) == [1, 2, 0, 0, 0, 0, 0])
        #expect(grid.map(\.state) == [.met, .met, .inProgress, .inProgress, .inProgress, .inProgress, .inProgress])
        #expect(grid.map(\.isComplete) == [true, true, false, false, false, false, false])

        let history = GoalEvaluator.history(for: goal, baby: robin, settings: FamilySettings(), entries: entries, now: utc(2026, 3, 3, 9), calendar: .utc)
        #expect(history.map(\.dayNumber) == [1, 2, 3])

        let ending = stepped(.diaper(.wet), minimums: [1, 2], endsAfterLastStep: true)
        #expect(GoalEvaluator.ageSteppedGrid(for: ending, baby: robin, settings: FamilySettings(), entries: [], throughDay: 7, now: utc(2026, 3, 3), calendar: .utc).count == 2)
    }
}

@Suite("Custom Goal schedule")
struct CustomGoalScheduleTests {
    func history(_ goal: Goal, _ entries: [Entry] = [], days: Int = 14, now: Date) -> [GoalWindowResult] {
        GoalEvaluator.history(for: goal, baby: robin, settings: FamilySettings(), entries: entries, days: days, now: now, calendar: .utc)
    }

    func customDays(_ goal: Goal, _ entries: [Entry] = [], now: Date, calendar: Calendar = .utc) -> [GoalWindowResult] {
        GoalEvaluator.customDays(for: goal, baby: robin, settings: FamilySettings(), entries: entries, now: now, calendar: calendar)
    }

    @Test("Each calendar day has its own target, and days outside the schedule have none")
    func targets() {
        let schedule = weaning().schedule
        #expect((11...15).map { schedule.target(for: march($0), calendar: .utc) } == [nil, .atMost(600), .atMost(500), .atMost(400), nil])
    }

    @Test("Before it starts, it is upcoming on its first day with no history")
    func upcoming() throws {
        let evening = utc(2026, 3, 11, 23)
        let entries = [bottle(300, .breastMilk, at: utc(2026, 3, 11, 8)), bottle(700, .breastMilk, at: utc(2026, 3, 12, 8))]
        let evaluation = try evaluate(weaning(), entries, now: evening)

        #expect(evaluation.phase == .upcoming)
        #expect(evaluation.current.label == .day(march(12)))
        #expect(evaluation.current.target == .atMost(600))
        #expect(evaluation.current.actual == 0)
        #expect(history(weaning(), now: evening).isEmpty)
    }

    @Test("While it runs, today is judged against today's own target")
    func active() throws {
        let entries = [bottle(550, .breastMilk, at: utc(2026, 3, 12, 8)), bottle(550, .breastMilk, at: utc(2026, 3, 13, 8)), bottle(900, .formula, at: utc(2026, 3, 13, 9))]
        let evaluation = try evaluate(weaning(), entries, now: utc(2026, 3, 13, 12))

        #expect(evaluation.phase == .active)
        #expect(evaluation.current.label == .today)
        #expect(evaluation.current.target == .atMost(500))
        #expect(evaluation.current.state == .over)
        #expect(history(weaning(), entries, now: utc(2026, 3, 13, 12)).map(\.state) == [.met, .over])
        #expect(history(weaning(), entries, days: 1, now: utc(2026, 3, 13, 12)).map(\.label) == [.today])
    }

    @Test("It runs through the whole last day, then ends showing that day")
    func ended() throws {
        let entries = [bottle(350, .breastMilk, at: utc(2026, 3, 14, 23)), bottle(800, .breastMilk, at: utc(2026, 3, 15, 1))]
        #expect(try evaluate(weaning(), entries, now: utc(2026, 3, 14, 23, 59)).phase == .active)

        let evaluation = try evaluate(weaning(), entries, now: utc(2026, 3, 20, 9))
        #expect(evaluation.phase == .ended)
        #expect(evaluation.current.label == .day(march(14)))
        #expect(evaluation.current.actual == 350)
        #expect(evaluation.current.state == .met)
        #expect(history(weaning(), entries, now: utc(2026, 3, 20, 9)).map(\.label) == [.day(march(12)), .day(march(13)), .day(march(14))])
        #expect(history(weaning(), entries, days: 2, now: utc(2026, 3, 20, 9)).map(\.label) == [.day(march(13)), .day(march(14))])
    }

    @Test("Its day by day lists every day, the ones still to come included")
    func dayByDay() {
        let days = customDays(weaning(), now: utc(2026, 3, 13, 12))
        #expect(days.map(\.label) == [.day(march(12)), .today, .day(march(14))])
        #expect(days.map(\.target) == [.atMost(600), .atMost(500), .atMost(400)])
        #expect(customDays(steady(.bottle(.any), .totalVolume, .calendarDay, .atMost(600)), now: utc(2026, 3, 13, 12)).isEmpty)
    }

    @Test("A Birth time doesn't move its days")
    func ignoresBirthTime() throws {
        let born = Baby(id: robin.id, familyID: home, name: "Robin", birthDate: utc(2026, 3, 12), sex: .female, birthTime: ClockTime(hour: 14, minute: 30))
        let result = try evaluate(weaning(), [bottle(100, .breastMilk, at: utc(2026, 3, 12, 1))], now: utc(2026, 3, 12, 9), baby: born).current

        #expect(result.interval == DateInterval(start: utc(2026, 3, 12), end: utc(2026, 3, 13)))
        #expect(result.actual == 100)
    }

    @Test("Days stay whole calendar days when the clocks change", arguments: [
        ("America/New_York", CalendarDay(year: 2026, month: 3, day: 7), [24.0, 23, 24]),
        ("America/New_York", CalendarDay(year: 2026, month: 10, day: 31), [24, 25, 24]),
        ("Africa/Cairo", CalendarDay(year: 2026, month: 4, day: 23), [24, 23, 24]),
    ])
    func clockChange(zone: String, start: CalendarDay, hours: [Double]) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        let goal = weaning(from: start)
        let lastDay = start.adding(days: 2, in: calendar)
        let lastMinute = lastDay.adding(days: 1, in: calendar).startOfDay(in: calendar).addingTimeInterval(-60)
        let days = customDays(goal, now: lastMinute, calendar: calendar)

        #expect(days.map { $0.interval.duration / 3600 } == hours)
        #expect(days.last?.label == .today)
        let evaluation = try #require(
            GoalEvaluator.evaluate(goal, baby: robin, settings: FamilySettings(), entries: [], now: lastMinute, calendar: calendar)
        )
        #expect(evaluation.phase == .active)
        #expect(evaluation.current.target == .atMost(400))
    }
}

@Suite("Goal chart overlay")
struct GoalChartOverlayTests {
    let days = (8...10).map { utc(2026, 3, $0) }

    func overlays(_ goals: [Goal], _ subject: GoalSubject, _ measure: DailyMeasure, baby: Baby = robin) -> [GoalChartOverlay] {
        GoalChartOverlay.matching(goals: goals, subject: subject, measure: measure, days: days, baby: baby, calendar: .utc)
    }

    @Test("A daily total Goal draws its target on each day, stepping where it changed")
    func steppedRevisions() throws {
        var goal = steady(.diaper(.any), .totalCount, .calendarDay, .range(min: 6, max: 10), from: march(8))
        goal.schedule.applySteadyTarget(.range(min: 8, max: 12), on: march(10), updatePastDays: false)
        let overlay = try #require(overlays([goal], .diaper(.any), .count).first)

        #expect(overlay.id == goal.id)
        #expect(overlay.points.map(\.day) == days)
        #expect(overlay.points.map(\.comparison) == [.range(min: 6, max: 10), .range(min: 6, max: 10), .range(min: 8, max: 12)])
    }

    @Test("A daily average Goal draws on its chart in the same unit")
    func dailyAverage() {
        let goal = steady(.bottle(.any), .dailyAverageVolume, .rollingDays(.fourteen), .atLeast(700))
        #expect(overlays([goal], .bottle(.any), .volume).first?.points.count == 3)
    }

    @Test("An age-stepped Goal draws by calendar day only without a Birth time")
    func ageStepped() {
        let goal = stepped(.diaper(.any), minimums: Array(repeating: 8, count: 8) + [10])
        let late = Baby(id: robin.id, familyID: home, name: "Robin", birthDate: utc(2026, 3, 9), sex: .female)

        #expect(overlays([goal], .diaper(.any), .count).first?.points.map(\.comparison) == [.atLeast(8), .atLeast(10), .atLeast(10)])
        #expect(overlays([goal], .diaper(.any), .count, baby: late).first?.points.map(\.day) == [utc(2026, 3, 9), utc(2026, 3, 10)])

        var timed = late
        timed.birthTime = ClockTime(hour: 14)
        #expect(overlays([goal], .diaper(.any), .count, baby: timed).isEmpty)
    }

    @Test("A custom Goal draws only on its own days, whatever the Birth time, and nothing outside them")
    func custom() {
        var born = robin
        born.birthTime = ClockTime(hour: 14)
        let overlay = overlays([weaning([600, 500], subject: .bottle(.any), from: march(9))], .bottle(.any), .volume, baby: born).first
        #expect(overlay?.points.map(\.day) == [utc(2026, 3, 9), utc(2026, 3, 10)])
        #expect(overlay?.points.map(\.comparison) == [.atMost(600), .atMost(500)])

        #expect(overlays([weaning([600, 500], subject: .bottle(.any), from: march(5))], .bottle(.any), .volume).isEmpty)
        #expect(overlays([weaning(subject: .bottle(.any), from: march(11))], .bottle(.any), .volume).isEmpty)
    }

    @Test("Goals that don't measure the chart's exact bars draw nothing")
    func mismatches() {
        var archived = steady(.diaper(.any), .totalCount, .calendarDay, .atLeast(6))
        archived.archivedAt = utc(2026, 3, 9)

        #expect(overlays([steady(.diaper(.wet), .totalCount, .calendarDay, .atLeast(6))], .diaper(.any), .count).isEmpty)
        #expect(overlays([steady(.bottle(.formula), .totalVolume, .calendarDay, .atLeast(600))], .bottle(.any), .volume).isEmpty)
        #expect(overlays([steady(.feed, .totalCount, .calendarDay, .atLeast(8))], .breastfeed, .count).isEmpty)
        #expect(overlays([steady(.sleep, .longestDuration, .calendarDay, .atLeast(3600))], .sleep, .time).isEmpty)
        #expect(overlays([steady(.bottle(.any), .averageVolumePerEntry, .calendarDay, .atLeast(120))], .bottle(.any), .volume).isEmpty)
        #expect(overlays([steady(.bottle(.any), .totalCount, .calendarDay, .atLeast(8))], .bottle(.any), .volume).isEmpty)
        #expect(overlays([archived], .diaper(.any), .count).isEmpty)
        for window in [GoalWindow.overnight, .daytime, .rolling24Hours] {
            #expect(overlays([steady(.sleep, .totalDuration, window, .atLeast(3600))], .sleep, .time).isEmpty)
        }
        #expect(overlays([steady(.sleep, .totalDuration, .calendarDay, .atLeast(3600))], .sleep, .time).count == 1)
    }
}

@Suite("Entries behind a Goal window")
struct GoalWindowEntriesTests {
    @Test("A bottle limit lists only matching feeds with an amount on the selected day")
    func bottleLimit() throws {
        let goal = weaning()
        let now = utc(2026, 3, 13, 12)
        let milk = bottle(90, .breastMilk, at: utc(2026, 3, 12))
        let entries = [
            milk, bottle(nil, .breastMilk, at: utc(2026, 3, 12, 8)),
            bottle(50, .formula, at: utc(2026, 3, 12, 10)),
            bottle(40, .breastMilk, at: utc(2026, 3, 13)),
            entry(milk.payload, for: sam), entry(milk.payload, deleted: true),
        ]
        let days = GoalEvaluator.customDays(for: goal, baby: robin, settings: FamilySettings(), entries: entries, now: now, calendar: .utc)
        #expect(GoalEvaluator.contributingEntries(for: goal, window: days[0], entries: entries, now: now) == [milk])
        #expect(GoalEvaluator.contributingEntries(for: goal, window: days[2], entries: entries, now: now).isEmpty)
    }

    @Test("A stretch crossing midnight counts toward both days' time, but only the first day's per-entry average")
    func durationWindows() throws {
        let now = utc(2026, 3, 10, 12)
        let previous = sleep(utc(2026, 3, 9, 20), utc(2026, 3, 10, 2))
        let today = sleep(utc(2026, 3, 10, 7), utc(2026, 3, 10, 8))
        let entries = [previous, today]
        for metric in [GoalMetric.longestDuration, .totalDuration, .averageDurationPerEntry] {
            let goal = steady(.sleep, metric, .calendarDay, .atLeast(3600))
            let window = try evaluate(goal, entries, now: now).current
            let contributing = GoalEvaluator.contributingEntries(for: goal, window: window, entries: entries, now: now)
            #expect(contributing == (metric == .averageDurationPerEntry ? [today] : entries))
        }
    }
}

@Suite("Goal chart windows")
struct GoalSeriesTests {
    @Test("A ramp-down opens on today's limit, with past amounts and future targets in order")
    func plan() throws {
        let milk = bottle(90, .breastMilk, at: utc(2026, 3, 12, 8))
        for (day, index) in [(11, 0), (13, 1), (15, 2)] {
            let series = try #require(GoalSeries(goal: weaning(), baby: robin, settings: FamilySettings(), entries: [milk], now: utc(2026, 3, day, 12), calendar: .utc))
            #expect(series.current == index)
            #expect(series.results.map(\.target) == [.atMost(600), .atMost(500), .atMost(400)])
            #expect(series.results.first?.actual == (day == 11 ? 0 : 90))
            #expect(series.ended == (day == 15))
        }
    }

    @Test("A rolling selection stays the same number of windows back after a refresh")
    func rollingSelection() throws {
        let goal = steady(.diaper(.wet), .totalCount, .rolling24Hours, .atLeast(6))
        let now = utc(2026, 3, 18, 12)
        let first = try #require(GoalSeries(goal: goal, baby: robin, settings: FamilySettings(), entries: [], now: now, calendar: .utc))
        let later = try #require(GoalSeries(goal: goal, baby: robin, settings: FamilySettings(), entries: [], now: now.addingTimeInterval(60), calendar: .utc))
        let selected = first.windowID(at: first.current - 3)
        #expect(later.index(for: selected) == later.current - 3)
    }

    @Test("The first logged day counts once in a daily average, even with five entries")
    func firstAverage() throws {
        let goal = steady(.diaper(.any), .dailyAverageCount, .rollingDays(.seven), .atLeast(6))
        let entries = (0..<5).map { diaper(.wet, utc(2026, 3, 16, 8 + $0)) }
        let history = GoalEvaluator.history(for: goal, baby: robin, settings: FamilySettings(), entries: entries, days: 4, now: utc(2026, 3, 18), calendar: .utc)
        #expect(history.map(\.sampleCount) == [0, 1, 1, 2])
        #expect(history.map(\.actual) == [0, 5, 5, 2.5])
    }

    @Test("An age-stepped goal keeps the initial steps alongside later history")
    func heldAgeSteps() throws {
        let goal = stepped(.diaper(.any), minimums: [1, 2, 3])
        let series = try #require(GoalSeries(goal: goal, baby: robin, settings: FamilySettings(), entries: [], now: utc(2026, 3, 30), calendar: .utc))
        #expect(series.results.prefix(3).map(\.target) == [.atLeast(1), .atLeast(2), .atLeast(3)])
        #expect(series.results[series.current].dayNumber == 30)
    }

    @Test("Extending Dirty to Day 8 still includes Wet's held target and entries that day")
    func extendedPair() throws {
        var goals = GoalPresets.newbornDiaperChart(familyID: home, babyID: robin.id, now: utc(2026, 3, 1))
        goals[1].schedule = .ageStepped(steps: [GoalAgeStep(dayNumber: 8, comparison: .atLeast(3))], endsAfterLastStep: false)
        let entries = [diaper(.wet, utc(2026, 3, 8, 8))]
        let pair = GoalSeries.forDetail(goals, baby: robin, settings: FamilySettings(), entries: entries, now: utc(2026, 3, 18), calendar: .utc)
        let wetDay = try #require(pair.first?.results.first { $0.dayNumber == 8 })
        #expect(wetDay.target == .atLeast(6))
        #expect(wetDay.actual == 1)
        #expect(pair.first?.results.map(\.dayNumber) == pair.last?.results.map(\.dayNumber))
    }

    @Test("The newborn chart keeps the first week and the last seven days without repeating a day")
    func newbornHistory() throws {
        let wet = try #require(GoalPresets.newbornDiaperChart(familyID: home, babyID: robin.id, now: utc(2026, 3, 1)).first)
        for day in [4, 8, 18] {
            let series = try #require(GoalSeries(goal: wet, baby: robin, settings: FamilySettings(), entries: [], now: utc(2026, 3, day), calendar: .utc))
            let expected = day == 18 ? Array(1...7) + Array(12...18) : Array(1...max(7, day))
            #expect(series.results.compactMap(\.dayNumber) == expected)
            #expect(series.results[series.current].dayNumber == day)
        }
    }
}
