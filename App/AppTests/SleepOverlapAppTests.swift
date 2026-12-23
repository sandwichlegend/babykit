import BabylogCore
import Foundation
import SwiftUI
import Testing
@testable import babylog

@MainActor
@Suite("Overlapping Sleeps on iPhone")
struct SleepOverlapAppTests {
    private static let parent = MemberID(rawValue: "member-alex")
    private static let gran = MemberID(rawValue: "member-gran")
    private let now = Date(timeIntervalSince1970: 1_781_704_800)

    private func makeModel() throws -> (AppModel, Baby) {
        let suite = "app-tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let store = BabyLog(container: try BabyLog.inMemoryContainer(), clock: FakeClock(now: now), currentMemberID: Self.parent)
        let model = try AppModel(store: store, defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        let robin = try store.addBaby(to: model.familyID, name: "Robin", birthDate: now.addingTimeInterval(-90 * 86_400), sex: .female)
        return (model, robin)
    }

    private func sleep(_ model: AppModel, _ baby: Baby, minutesAgo start: Double, until end: Double? = nil) throws -> Entry {
        let sleep = Sleep(start: now.addingTimeInterval(-start * 60), end: end.map { now.addingTimeInterval(-$0 * 60) })
        return try model.store.log(.sleep(sleep), for: baby.id)
    }

    private func becomeGran(_ model: AppModel) throws {
        model.store.currentMemberID = Self.gran
        _ = try model.store.joinFamily(model.familyID, displayName: "Gran")
    }

    @Test(
        "Two independently logged Sleeps that share time are flagged with both IDs, start times, and Members",
        arguments: [(nil, nil), (nil, 30.0), (20.0, 30.0)] as [(Double?, Double?)]
    )
    func flagsBothSleeps(firstEnd: Double?, secondEnd: Double?) throws {
        let (model, robin) = try makeModel()
        let parents = try sleep(model, robin, minutesAgo: 90, until: firstEnd)
        try becomeGran(model)
        let grans = try sleep(model, robin, minutesAgo: 60, until: secondEnd)

        let groups = try model.store.overlappingSleepGroups(for: robin.id)
        let group = try #require(groups.first)
        #expect(groups.count == 1)
        #expect(group.entryIDs == [parents.id, grans.id])
        #expect(group.entries.map(\.startedAt) == [parents.startedAt, grans.startedAt])
        #expect(group.entries.map(\.loggedBy) == [Self.parent, Self.gran])
        #expect(try model.store.overlappingSleepIDs(in: model.familyID) == [parents.id, grans.id])
        #expect(try model.store.entries(for: robin.id, kind: .sleep).count == 2)
    }

    @Test("Editing one Sleep's times so they no longer overlap clears the flag")
    func editClears() throws {
        let (model, robin) = try makeModel()
        let first = try sleep(model, robin, minutesAgo: 90)
        _ = try sleep(model, robin, minutesAgo: 60)
        #expect(try model.store.overlappingSleepIDs(in: model.familyID).count == 2)

        try model.store.updateEntry(first.id) {
            $0.payload = .sleep(Sleep(start: now.addingTimeInterval(-90 * 60), end: now.addingTimeInterval(-60 * 60)))
        }

        #expect(try model.store.overlappingSleepGroups(for: robin.id).isEmpty)
        #expect(try model.store.overlappingSleepIDs(in: model.familyID).isEmpty)
    }

    @Test("A Caregiver may delete their own overlapping Sleep to clear the flag, but not another Member's")
    func caregiverDeletes() throws {
        let (model, robin) = try makeModel()
        let parents = try sleep(model, robin, minutesAgo: 90)
        try becomeGran(model)
        let grans = try sleep(model, robin, minutesAgo: 60)
        #expect(model.permissions.role == .caregiver)

        #expect(!model.permissions.canDelete(parents))
        model.delete(parents)
        #expect(model.hasFailure)
        model.hasFailure = false
        #expect(try model.store.overlappingSleepIDs(in: model.familyID) == [parents.id, grans.id])

        #expect(model.permissions.canDelete(grans))
        model.delete(grans)
        #expect(!model.hasFailure)
        #expect(try model.store.overlappingSleepIDs(in: model.familyID).isEmpty)
        #expect(try model.store.entry(parents.id)?.deletedAt == nil)
    }

    @Test("A Timer bar card redraws when its Sleep starts or stops overlapping")
    func timerBarCardEquality() throws {
        let (model, robin) = try makeModel()
        let entry = try sleep(model, robin, minutesAgo: 30)
        let timer = try #require(RunningTimer(entry))
        let card = { (overlap: Bool) in
            TimerBarCard(timer: timer, placement: .alone, hasSleepOverlap: overlap, isExpanded: .constant(false))
        }

        #expect(card(false) == card(false))
        #expect(card(true) == card(true))
        #expect(card(false) != card(true))
    }
}
