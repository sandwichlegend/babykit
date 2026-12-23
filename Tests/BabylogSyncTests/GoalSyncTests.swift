import BabylogCore
import BabylogSync
import BabylogTestSupport
import Foundation
import Testing

private let utcCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

@MainActor
@Suite("Goals, Overnight, and Birth time sync between two phones")
struct GoalSyncTests {
    func wetDiapers(_ home: Household, name: String? = nil) throws -> Goal {
        Goal(
            familyID: try home.mums.family.id,
            babyID: home.baby.id,
            name: name,
            subject: .diaper(.wet),
            metric: .totalCount,
            schedule: .steady(window: .calendarDay, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 9), comparison: .atLeast(6))]),
            createdAt: home.mums.log.now
        )
    }

    func snapshot(of ref: RecordRef, on device: Device) throws -> RecordSnapshot {
        RecordSnapshot(try #require(try device.log.record(for: ref)))
    }

    @Test("The Newborn diaper chart and a steady Goal with two targets set up on one phone appear on the other")
    func goalsArrive() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let pair = try home.mums.log.addGoals(GoalPresets.newbornDiaperChart(familyID: family, babyID: home.baby.id, now: home.mums.log.now))
        let steady = try home.mums.log.addGoal(try wetDiapers(home, name: "Wets"))
        home.mums.clock.set(utc(2026, 3, 11, 9))
        let revised = try home.mums.log.updateGoalTarget(steady.id, comparison: .atLeast(8), updatePastDays: false, calendar: utcCalendar)

        try home.settle()

        #expect(Set(try home.dads.log.goals(for: home.baby.id)) == Set(pair + [revised]))
        #expect(Set(try home.dads.log.goals(for: home.baby.id).compactMap(\.preset?.groupID)).count == 1)
        #expect(try home.dads.log.goal(steady.id)?.schedule == revised.schedule)
        #expect(try home.dads.records() == home.mums.records())
    }

    @Test("Moving and shortening a custom schedule on another phone preserves its daily limits")
    func customScheduleSyncs() throws {
        let home = try Household()
        let start = CalendarDay(year: 2026, month: 3, day: 12)
        let goal = try home.mums.log.addGoal(Goal(
            familyID: home.mums.family.id, babyID: home.baby.id, subject: .bottle(.breastMilk), metric: .totalVolume,
            schedule: .custom(start: start, targets: [.atMost(600), .atMost(500), .atMost(400)]),
            createdAt: home.mums.log.now
        ))
        try home.settle()
        #expect(try home.dads.log.goal(goal.id) == goal)

        home.dads.clock.set(utc(2026, 3, 10, 9, 5))
        let edited = try home.dads.log.updateGoal(goal.id) {
            $0.schedule = .custom(start: CalendarDay(year: 2026, month: 3, day: 13), targets: [.atMost(550), .atMost(450)])
        }
        try home.settle()
        #expect(try home.mums.log.goal(goal.id) == edited)
        #expect(try home.dads.records() == home.mums.records())
    }

    @Test("A Goal's name travels encrypted, and what it measures does not")
    func nameIsEncrypted() throws {
        let home = try Household()
        let goal = try home.mums.log.addGoal(try wetDiapers(home, name: "Wets"))
        let ref = RecordRef(familyID: try home.mums.family.id, type: .goal, id: goal.id.rawValue)

        let snapshot = try snapshot(of: ref, on: home.mums)

        #expect(snapshot.encryptedFields == ["name": .string("Wets")])
        #expect(snapshot.plainFields["name"] == nil)
        #expect(snapshot.plainFields["subjectKind"] == .string("diaper"))
        #expect(snapshot.plainFields["filter"] == .string("wet"))
    }

    @Test("Archiving on one phone archives on the other, bringing it back does too, and deleting removes it from both")
    func archiveAndDeleteSync() throws {
        let home = try Household()
        let goal = try home.mums.log.addGoal(try wetDiapers(home))
        try home.settle()

        home.dads.clock.set(utc(2026, 3, 10, 9, 5))
        try home.dads.log.archiveGoal(goal.id)
        try home.settle()

        #expect(try home.mums.log.goals(for: home.baby.id).isEmpty)
        #expect(try home.mums.log.goal(goal.id)?.archivedAt == utc(2026, 3, 10, 9, 5))

        home.mums.clock.set(utc(2026, 3, 10, 9, 10))
        try home.mums.log.unarchiveGoal(goal.id)
        try home.settle()

        #expect(try home.dads.log.goals(for: home.baby.id).map(\.id) == [goal.id])

        try home.dads.log.deleteGoal(goal.id)
        try home.settle()

        #expect(try home.mums.log.goal(goal.id) == nil)
        #expect(home.cloud.allRecords.filter { $0.ref.type == .goal }.isEmpty)
    }

    @Test("A new Overnight set on one phone reaches the other")
    func overnightSyncs() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let overnight = OvernightWindow(start: ClockTime(hour: 20, minute: 30), end: ClockTime(hour: 6))
        #expect(try home.dads.log.family(family)?.settings.overnight == .default)

        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.updateFamily(family) { $0.settings.overnight = overnight }
        try home.settle()

        #expect(try home.dads.log.family(family)?.settings.overnight == overnight)
    }

    @Test("A Birth time set on one phone travels encrypted and reaches the other, and a Baby without one stays without")
    func birthTimeSyncs() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let sky = try home.mums.log.addBaby(to: family, name: "Sky", birthDate: utc(2026, 3, 1), sex: .male)

        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.updateBaby(home.baby.id) { $0.birthTime = ClockTime(hour: 7, minute: 25) }
        try home.settle()

        #expect(try home.dads.log.baby(home.baby.id)?.birthTime == ClockTime(hour: 7, minute: 25))
        #expect(try home.dads.log.baby(sky.id)?.birthTime == nil)
        let snapshot = try snapshot(of: RecordRef(familyID: family, type: .baby, id: home.baby.id.rawValue), on: home.dads)
        #expect(snapshot.encryptedFields["encryptedBirthTime"] == .int(445))
        #expect(snapshot.plainFields["encryptedBirthTime"] == nil)
    }

    @Test("A rename on one phone and a new target on the other both survive on both")
    func concurrentEditsMerge() throws {
        let home = try Household()
        let goal = try home.mums.log.addGoal(try wetDiapers(home))
        try home.settle()

        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.updateGoal(goal.id) { $0.name = "Wets" }
        home.dads.clock.set(utc(2026, 3, 10, 9, 6))
        try home.dads.log.updateGoalTarget(goal.id, comparison: .atLeast(8), updatePastDays: true, calendar: utcCalendar)
        try home.settle()

        for phone in [home.mums, home.dads] {
            let merged = try #require(try phone.log.goal(goal.id))
            #expect(merged.name == "Wets")
            #expect(merged.schedule.target(for: CalendarDay(year: 2026, month: 3, day: 10)) == .atLeast(8))
        }
        #expect(try home.dads.records() == home.mums.records())
    }

    @Test("Two phones changing the same Goal's targets end with the later schedule whole on both")
    func concurrentScheduleEditsKeepTheLaterOne() throws {
        let home = try Household()
        let goal = try home.mums.log.addGoal(try wetDiapers(home))
        try home.settle()

        home.mums.clock.set(utc(2026, 3, 10, 9, 6))
        let later = try home.mums.log.updateGoalTarget(goal.id, comparison: .atLeast(7), updatePastDays: false, calendar: utcCalendar)
        home.dads.clock.set(utc(2026, 3, 10, 9, 5))
        try home.dads.log.updateGoalTarget(goal.id, comparison: .range(min: 4, max: 9), updatePastDays: true, calendar: utcCalendar)
        try home.settle()

        #expect(try home.mums.log.goal(goal.id)?.schedule == later.schedule)
        #expect(try home.dads.log.goal(goal.id)?.schedule == later.schedule)
    }
}
