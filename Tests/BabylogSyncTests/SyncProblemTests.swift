import BabylogCore
import BabylogSync
import BabylogTestSupport
import CloudKit
import Foundation
import Testing

@Suite("Settings shows sync failures until they're fixed")
struct SyncProblemTests {
    let family = FamilyID(rawValue: "family-a")
    let other = FamilyID(rawValue: "family-b")

    func key(_ name: String, in family: FamilyID? = nil) -> SyncProblemTracker.Key {
        SyncProblemTracker.Key(family: family ?? self.family, recordName: name)
    }

    @Test("Nothing failed, nothing to show")
    func empty() {
        #expect(SyncProblemTracker().problem == nil)
    }

    @Test("Saving one record leaves another record's failure standing")
    func unrelatedSaveKeepsFailure() {
        var tracker = SyncProblemTracker()
        tracker.record(.persistent(.couldNotSync), for: key("entry-1"))
        tracker.succeeded(key("entry-2"))
        #expect(tracker.problem == .couldNotSync)
    }

    @Test("The failed record going through clears its failure")
    func ownSaveClears() {
        var tracker = SyncProblemTracker()
        tracker.record(.persistent(.couldNotSync), for: key("entry-1"))
        tracker.succeeded(key("entry-1"))
        #expect(tracker.problem == nil)
    }

    @Test("A conflict or missing record that sync handles clears the earlier failure")
    func handledClears() {
        var tracker = SyncProblemTracker()
        tracker.record(.persistent(.couldNotSync), for: key("entry-1"))
        tracker.record(SendFailure(.serverRecordChanged), for: key("entry-1"))
        #expect(tracker.problem == nil)

        tracker.record(.persistent(.couldNotSync), for: key("entry-2"))
        tracker.record(SendFailure(.unknownItem), for: key("entry-2"))
        #expect(tracker.problem == nil)
    }

    @Test("A network hiccup neither adds nor clears a failure")
    func transientLeavesState() {
        var tracker = SyncProblemTracker()
        tracker.record(SendFailure(.networkUnavailable), for: key("entry-1"))
        #expect(tracker.problem == nil)

        tracker.record(.persistent(.couldNotSync), for: key("entry-1"))
        tracker.record(SendFailure(.requestRateLimited), for: key("entry-1"))
        #expect(tracker.problem == .couldNotSync)
    }

    @Test("Full iCloud storage outranks other failures")
    func storageFullWins() {
        var tracker = SyncProblemTracker()
        tracker.record(.persistent(.couldNotSync), for: key("entry-1"))
        tracker.record(SendFailure(.quotaExceeded), for: key("entry-2"))
        #expect(tracker.problem == .storageFull)

        tracker.succeeded(key("entry-2"))
        #expect(tracker.problem == .couldNotSync)
    }

    @Test("A zone that fails to save stays a problem until the zone saves")
    func zoneFailure() {
        var tracker = SyncProblemTracker()
        let zone = SyncProblemTracker.Key(family: family)
        tracker.record(SendFailure(.permissionFailure), for: zone)
        tracker.succeeded(key("entry-1"))
        #expect(tracker.problem == .couldNotSync)

        tracker.succeeded(zone)
        #expect(tracker.problem == nil)
    }

    @Test("Losing a Family drops its failures and keeps other Families'")
    func clearFamily() {
        var tracker = SyncProblemTracker()
        tracker.record(.persistent(.storageFull), for: key("entry-1"))
        tracker.record(.persistent(.couldNotSync), for: SyncProblemTracker.Key(family: family))
        tracker.record(.persistent(.couldNotSync), for: key("entry-9", in: other))

        tracker.clear(family)
        #expect(tracker.problem == .couldNotSync)

        tracker.clear(other)
        #expect(tracker.problem == nil)
    }

    @Test("Pruning drops failures for records no longer pending while keeping still-pending records and zone failures")
    func pruneDropsSettledAndPurgedRecords() {
        var tracker = SyncProblemTracker()
        let pending = key("entry-pending")
        let purged = key("entry-purged")
        let zone = SyncProblemTracker.Key(family: family)
        tracker.record(.persistent(.couldNotSync), for: pending)
        tracker.record(.persistent(.storageFull), for: purged)
        tracker.record(.persistent(.couldNotSync), for: zone)

        tracker.prune(keeping: [pending])
        #expect(tracker.problem == .couldNotSync)

        tracker.prune(keeping: [])
        #expect(tracker.problem == .couldNotSync)

        tracker.succeeded(zone)
        #expect(tracker.problem == nil)
    }

    @MainActor
    @Test("Receiving a remote edit settles a superseded record, but skips a record with a pending local delete")
    func receiveSettledRespectsPendingDelete() throws {
        let home = try Household()
        let entryRef = try home.entryRef
        let key = SyncProblemTracker.Key(family: entryRef.familyID, recordName: entryRef.recordName)

        // Superseding remote edit settles the record and clears its failure.
        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.updateEntry(home.entry.id) { $0.notes = "local" }
        home.dads.clock.set(utc(2026, 3, 10, 9, 6))
        try home.dads.log.updateEntry(home.entry.id) { $0.notes = "remote" }
        try home.dads.sync(with: home.cloud)

        var tracker = SyncProblemTracker()
        tracker.record(.persistent(.couldNotSync), for: key)
        let remoteRecord = try #require(home.cloud.record(entryRef))
        let settledReceipt = try home.mums.sync.receive(
            [CloudRecord(snapshot: RecordSnapshot(remoteRecord), systemFields: Data())],
            from: .owned
        )
        for ref in settledReceipt.settled {
            tracker.succeeded(SyncProblemTracker.Key(family: ref.familyID, recordName: ref.recordName))
        }
        #expect(settledReceipt.settled == [entryRef])
        #expect(tracker.problem == nil)

        // Pending local purge skips an incoming remote edit, so its delete failure stays.
        try home.mums.log.purge([entryRef])
        home.dads.clock.set(utc(2026, 3, 10, 9, 7))
        try home.dads.log.updateEntry(home.entry.id) { $0.notes = "remote-2" }
        try home.dads.sync(with: home.cloud)

        tracker.record(.persistent(.couldNotSync), for: key)
        let skippedRecord = try #require(home.cloud.record(entryRef))
        let skippedReceipt = try home.mums.sync.receive(
            [CloudRecord(snapshot: RecordSnapshot(skippedRecord), systemFields: Data())],
            from: .owned
        )
        for ref in skippedReceipt.settled {
            tracker.succeeded(SyncProblemTracker.Key(family: ref.familyID, recordName: ref.recordName))
        }
        #expect(skippedReceipt.settled.isEmpty)
        #expect(tracker.problem == .couldNotSync)
    }

    @Test(
        "Rejections sync can't get past show as Couldn't sync",
        arguments: [CKError.Code.invalidArguments, .serverRejectedRequest, .permissionFailure, .incompatibleVersion, .badContainer]
    )
    func persistentCodes(_ code: CKError.Code) {
        #expect(SendFailure(code) == .persistent(.couldNotSync))
    }

    @Test(
        "Failures the engine retries on its own aren't shown",
        arguments: [
            CKError.Code.batchRequestFailed, .networkUnavailable, .networkFailure, .serviceUnavailable,
            .requestRateLimited, .zoneBusy, .operationCancelled,
        ]
    )
    func transientCodes(_ code: CKError.Code) {
        #expect(SendFailure(code) == .transient)
    }

    @Test(
        "Failures sync resolves itself count as handled",
        arguments: [CKError.Code.serverRecordChanged, .unknownItem, .zoneNotFound, .userDeletedZone]
    )
    func handledCodes(_ code: CKError.Code) {
        #expect(SendFailure(code) == .handled)
    }
}
