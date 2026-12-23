import BabylogCore
import SwiftUI
import XCTest
@testable import babylog

@MainActor
final class GoalSnapshotTests: XCTestCase {
    func testDataGoals() throws {
        let fixture = try Fixture()
        try addDailyGoals(in: fixture)
        try logMorningFeeds(in: fixture)
        _ = try fixture.store.addGoals([bottlePlan(in: fixture), pumpingRange(in: fixture)])
        assertScreen(fixture, height: .tall(2400)) { DataScreen(baby: fixture.baby) }
    }

    func testBottlePlan() throws {
        let fixture = try Fixture()
        try assertDetail(bottlePlan(in: fixture), in: fixture)
    }

    func testPumpingRange() throws {
        let fixture = try Fixture()
        try assertDetail(pumpingRange(in: fixture), in: fixture)
    }

    func testArchivedGoals() throws {
        let fixture = try Fixture()
        let goals = try fixture.store.addGoals([bottlePlan(in: fixture), pumpingRange(in: fixture)])
        for goal in goals { try fixture.store.archiveGoal(goal.id) }
        assertScreen(fixture) { NavigationStack { ArchivedGoalsScreen(baby: fixture.baby) } }
    }

    func testGoalEditor() throws {
        let fixture = try Fixture()
        assertScreen(fixture, height: .tall(1400)) { GoalEditorSheet(mode: .create(baby: fixture.baby), now: Fixture.now) }
    }

    private func assertDetail(_ goal: Goal, in fixture: Fixture, testName: String = #function) throws {
        try logMorningFeeds(in: fixture)
        _ = try fixture.store.addGoals([goal])
        assertScreen(fixture, height: .tall(1200), testName: testName) {
            NavigationStack { GoalDetailScreen(destination: .single(goal.id), baby: fixture.baby) }
        }
    }

    private func logMorningFeeds(in fixture: Fixture) throws {
        for offset in [-7200.0, -900.0] {
            let feed = BottleFeed(at: Fixture.now.addingTimeInterval(offset), amount: Volume(2, .fluidOunces), contents: .breastMilk)
            try fixture.store.log(.bottle(feed), for: fixture.baby.id)
        }
        let pump = PumpingSession(.moment(at: Fixture.now.addingTimeInterval(-3600), sides: [.both]), amounts: [.both: Volume(6, .fluidOunces)])
        try fixture.store.log(.pumping(pump), for: fixture.baby.id)
    }

    private func bottlePlan(in fixture: Fixture) -> Goal {
        let start = CalendarDay(Fixture.now, in: Fixture.calendar).adding(days: -1, in: Fixture.calendar)
        return Goal(
            familyID: fixture.baby.familyID, babyID: fixture.baby.id, name: "Bottle ramp-down", subject: .bottle(.any), metric: .totalVolume,
            schedule: .custom(start: start, targets: [11, 10, 9, 8, 8].map { .atMost(Volume($0, .fluidOunces).milliliters) }),
            createdAt: Fixture.now.addingTimeInterval(-180)
        )
    }

    private func pumpingRange(in fixture: Fixture) -> Goal {
        let target = GoalTargetRevision(effectiveDay: CalendarDay(Fixture.now, in: Fixture.calendar), comparison: .range(min: 120, max: 240))
        return Goal(
            familyID: fixture.baby.familyID, babyID: fixture.baby.id, name: "Pumping range", subject: .pumping, metric: .totalVolume,
            schedule: .steady(window: .calendarDay, revisions: [target]), createdAt: Fixture.now.addingTimeInterval(-120)
        )
    }

    /// The Daily charts alone, since the Bottle and Diaper target lines sit below what one Data screen can render.
    func testDailyChartTargetLines() throws {
        let fixture = try Fixture()
        try addDailyGoals(in: fixture)
        let model = fixture.model
        let babyID = fixture.baby.id
        let range = model.dataChartRange
        assertScreen(fixture, height: .tall(2400)) {
            List {
                DailyChartsSection(
                    charts: model.read(nil) { try model.store.dailyCharts(for: babyID, range: range) },
                    range: .constant(range),
                    unitSystem: model.unitSystem,
                    open: { _ in },
                    milkFlow: nil,
                    openMilkFlow: {},
                    goalOverlays: { subject, measure, days in
                        model.read([]) { try model.store.goalChartOverlays(for: babyID, subject: subject, measure: measure, days: days) }
                    }
                )
            }
        }
    }

    func testNewbornDiaperChartDetail() throws {
        let fixture = try Fixture()
        let baby = try newborn(in: fixture)
        try assertDiaperChart(baby, in: fixture)
    }

    func testRecentDiaperDays() throws {
        let fixture = try Fixture(.empty)
        let calendar = Fixture.calendar
        let birth = calendar.date(byAdding: .day, value: -17, to: calendar.startOfDay(for: Fixture.now))!
        let baby = try fixture.store.updateBaby(fixture.baby.id) { $0.birthDate = birth }
        let dailyCounts = [(6, 3), (8, 4), (7, 3), (6, 4), (7, 2)]
        for (index, counts) in dailyCounts.enumerated() {
            let day = calendar.date(byAdding: .day, value: 13 + index, to: birth)!
            for change in 0..<(counts.0 + counts.1) {
                try fixture.store.logDiaperChange(for: baby.id, contents: change < counts.0 ? .wet : .dirty, at: day.addingTimeInterval(Double(change) * 1200))
            }
        }
        try assertDiaperChart(baby, in: fixture)
    }

    func testWetGoalEnded() throws {
        let fixture = try Fixture()
        let baby = fixture.baby
        var chart = GoalPresets.newbornDiaperChart(familyID: baby.familyID, babyID: baby.id, now: Fixture.now)
        chart[0].schedule = .ageStepped(steps: [GoalAgeStep(dayNumber: 7, comparison: .atLeast(6))], endsAfterLastStep: true)
        _ = try fixture.store.addGoals(chart)
        let destination = GoalDetailDestination.newbornDiaperPair(wetID: chart[0].id, dirtyID: chart[1].id)
        assertScreen(fixture) {
            NavigationStack { GoalDetailScreen(destination: destination, baby: baby) }
        }
    }

    private func assertDiaperChart(_ baby: Baby, in fixture: Fixture, testName: String = #function) throws {
        let chart = try fixture.store.addGoals(GoalPresets.newbornDiaperChart(familyID: baby.familyID, babyID: baby.id, now: Fixture.now))
        let destination = GoalDetailDestination.newbornDiaperPair(wetID: chart[0].id, dirtyID: chart[1].id)
        assertScreen(fixture, height: .tall(1400), testName: testName) {
            NavigationStack { GoalDetailScreen(destination: destination, baby: baby) }
        }
    }

    /// Born four days before the fixture's now, so the Newborn diaper chart is mid-week with the seeded diapers filling its days.
    private func newborn(in fixture: Fixture) throws -> Baby {
        let birth = Fixture.calendar.date(byAdding: .day, value: -4, to: Fixture.calendar.startOfDay(for: Fixture.now))!
        return try fixture.store.updateBaby(fixture.baby.id) { $0.birthDate = birth }
    }

    /// A Diaper changes total and a Daily milk average, which each draw a target line on their Daily chart.
    /// Diaper changes is stamped earlier so `(createdAt, id)` order never depends on random GoalIDs.
    private func addDailyGoals(in fixture: Fixture) throws {
        let baby = fixture.baby
        let diaperTotal = Goal(
            familyID: baby.familyID,
            babyID: baby.id,
            subject: .diaper(.any),
            metric: .totalCount,
            schedule: .steady(window: .calendarDay, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(Fixture.now, in: Fixture.calendar), comparison: .atLeast(8))]),
            createdAt: Fixture.now.addingTimeInterval(-60)
        )
        _ = try fixture.store.addGoals([
            diaperTotal,
            GoalPresets.dailyMilkAverage(familyID: baby.familyID, babyID: baby.id, now: Fixture.now, calendar: Fixture.calendar),
        ])
    }
}
