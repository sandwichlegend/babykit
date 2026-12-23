import BabylogCore
import BabylogSync
import CloudKit
import OSLog

@MainActor
final class DatabaseSync: CKSyncEngineDelegate {
    enum Scope: String, Sendable {
        case owned
        case joined
    }

    let scope: Scope
    private let sync: StoreSync
    private let files: SyncFiles
    private unowned let host: CloudSync
    private let logger = Logger(subsystem: AppConfig.logSubsystem, category: "sync")
    private var engine: CKSyncEngine?
    /// Counts fetched batches that changed something, so a fetch can tell whether anything arrived.
    private var arrivals = 0
    private var failures = SyncProblemTracker()

    var problem: SyncProblem? { failures.problem }

    var hasPendingChanges: Bool {
        guard let state = engine?.state else { return false }
        return !state.pendingRecordZoneChanges.isEmpty || !state.pendingDatabaseChanges.isEmpty
    }

    init(scope: Scope, database: CKDatabase, sync: StoreSync, files: SyncFiles, host: CloudSync) {
        self.scope = scope
        self.sync = sync
        self.files = files
        self.host = host
        engine = CKSyncEngine(CKSyncEngine.Configuration(
            database: database,
            stateSerialization: files.loadEngineState(scope),
            delegate: self
        ))
    }

    /// Stops syncing. Events still in flight for the old engine are ignored.
    ///
    /// The cancel is not awaited. A sign-out arrives as an event from this same engine,
    /// and waiting inside its handler for the engine to wind down could wait forever.
    func stop() {
        guard let stopped = engine else { return }
        engine = nil
        Task { await stopped.cancelOperations() }
    }

    func save(zone: CKRecordZone.ID) {
        engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zone))])
    }

    func delete(zone: CKRecordZone.ID) {
        engine?.state.add(pendingDatabaseChanges: [.deleteZone(zone)])
    }

    func add(_ changes: [CKSyncEngine.PendingRecordZoneChange]) {
        guard !changes.isEmpty else { return }
        engine?.state.add(pendingRecordZoneChanges: changes)
    }

    /// Fetches what iCloud has. Returns whether anything arrived.
    @discardableResult
    func fetch() async throws -> Bool {
        let before = arrivals
        try await engine?.fetchChanges()
        return arrivals != before
    }

    func forget(_ family: FamilyID) {
        failures.clear(family)
        host.problemsChanged()
    }

    func forget(_ ref: RecordRef) {
        failures.succeeded(ref.failureKey)
        host.problemsChanged()
    }

    func pruneFailures(keeping pendingRecords: Set<SyncProblemTracker.Key>) {
        failures.prune(keeping: pendingRecords)
        host.problemsChanged()
    }

    func send() async throws {
        try await engine?.sendChanges()
    }

    private func home(of zone: CKRecordZone.ID) -> FamilyHome {
        switch scope {
        case .owned: .owned
        case .joined: .joined(owner: zone.ownerName)
        }
    }

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard syncEngine === engine else { return }
        switch event {
        case .stateUpdate(let update):
            files.save(update.stateSerialization, for: scope)
        case .accountChange(let change):
            if case .signIn(let current) = change.changeType, host.account == .signedIn(user: current.recordName) { return }
            host.accountChanged()
        case .fetchedDatabaseChanges(let changes):
            if !changes.deletions.isEmpty { arrivals += 1 }
            for deletion in changes.deletions { zoneDeleted(deletion) }
        case .fetchedRecordZoneChanges(let changes):
            if !changes.modifications.isEmpty || !changes.deletions.isEmpty { arrivals += 1 }
            received(changes)
        case .sentDatabaseChanges(let sent):
            sentZones(sent)
        case .sentRecordZoneChanges(let sent):
            sentRecords(sent)
        case .willFetchChanges, .willSendChanges:
            host.activity(began: true)
        case .didSendChanges:
            host.activity(began: false)
        case .didFetchChanges:
            host.activity(began: false)
            host.fetchFinished()
        case .willFetchRecordZoneChanges, .didFetchRecordZoneChanges:
            break
        @unknown default:
            break
        }
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        guard syncEngine === engine, !pending.isEmpty else { return nil }
        var batch = await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { id in
            await self.record(for: id, syncEngine: syncEngine)
        }
        guard syncEngine === engine else { return nil }
        // Records merge one by one, so a record iCloud rejects shouldn't hold back the rest of its Family's zone.
        batch?.atomicByZone = false
        return batch
    }

    private func record(for id: CKRecord.ID, syncEngine: CKSyncEngine) -> CKRecord? {
        guard syncEngine === engine else { return nil }
        guard let ref = id.ref, let outgoing = try? sync.outgoing(ref) else {
            syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
            failures.succeeded(id.failureKey)
            host.problemsChanged()
            return nil
        }
        return CKRecord.make(outgoing.snapshot, systemFields: outgoing.systemFields, id: id)
    }

    private func received(_ changes: CKSyncEngine.Event.FetchedRecordZoneChanges) {
        var saved: [CKRecordZone.ID: [CloudRecord]] = [:]
        var removed: [CKRecordZone.ID: [RecordRef]] = [:]
        for modification in changes.modifications {
            let record = modification.record
            if let share = record as? CKShare {
                host.remember(share, for: record.recordID.zoneID.familyID)
            } else {
                saved[record.recordID.zoneID, default: []].append(record.cloudRecord)
            }
        }
        for deletion in changes.deletions {
            if deletion.recordType == CKRecord.SystemType.share {
                host.remember(nil, for: deletion.recordID.zoneID.familyID)
            } else if let ref = deletion.recordID.ref {
                removed[deletion.recordID.zoneID, default: []].append(ref)
            }
        }
        for zone in Set(saved.keys).union(removed.keys) {
            receive(saved[zone] ?? [], removing: removed[zone] ?? [], in: zone)
        }
    }

    private func receive(_ records: [CloudRecord], removing: [RecordRef] = [], in zone: CKRecordZone.ID) {
        do {
            let receipt = try sync.receive(records, removing: removing, from: home(of: zone))
            for name in receipt.unreadable {
                logger.notice("Skipped \(name), which a later babylog wrote")
            }
            for ref in receipt.settled + removing {
                failures.succeeded(ref.failureKey)
            }
            host.problemsChanged()
            add(receipt.resend.map { .saveRecord(CKRecord.ID(recordName: $0.recordName, zoneID: zone)) })
        } catch {
            logger.error("Could not store records from iCloud: \(error)")
        }
        host.ledgerChanged()
    }

    private func sentZones(_ sent: CKSyncEngine.Event.SentDatabaseChanges) {
        for zone in sent.savedZones {
            failures.succeeded(zone.zoneID.failureKey)
        }
        for zone in sent.deletedZoneIDs {
            failures.clear(zone.familyID)
        }
        for failed in sent.failedZoneSaves {
            logger.error("Could not save zone \(failed.zone.zoneID.zoneName): \(failed.error)")
            failures.record(SendFailure(failed.error.code), for: failed.zone.zoneID.failureKey)
        }
        for (zone, error) in sent.failedZoneDeletes {
            logger.error("Could not delete zone \(zone.zoneName): \(error)")
        }
        host.problemsChanged()
    }

    private func sentRecords(_ sent: CKSyncEngine.Event.SentRecordZoneChanges) {
        for record in sent.savedRecords {
            failures.succeeded(record.recordID.failureKey)
        }
        for record in sent.savedRecords where !(record is CKShare) {
            if sync.didSend(record.cloudRecord) { add([.saveRecord(record.recordID)]) }
        }
        for id in sent.deletedRecordIDs {
            failures.succeeded(id.failureKey)
            if let ref = id.ref { sync.didDelete(ref) }
        }
        for (id, error) in sent.failedRecordDeletes {
            failures.record(SendFailure(error.code), for: id.failureKey)
            if error.code == .unknownItem, let ref = id.ref {
                sync.didDelete(ref)
            } else {
                logger.error("Could not delete \(id.recordName): \(error)")
            }
        }
        for failed in sent.failedRecordSaves {
            failures.record(SendFailure(failed.error.code), for: failed.record.recordID.failureKey)
            saveFailed(failed.record.recordID, error: failed.error)
        }
        host.problemsChanged()
        host.ledgerChanged()
    }

    private func saveFailed(_ id: CKRecord.ID, error: CKError) {
        switch error.code {
        case .serverRecordChanged:
            // iCloud holds a newer copy. Merge it in, and the merged record goes back if it still differs.
            guard let server = error.serverRecord else { return }
            receive([server.cloudRecord], in: id.zoneID)
        case .unknownItem:
            // Another device removed the record for good after this one last saw it.
            guard let ref = id.ref else { return }
            receive([], removing: [ref], in: id.zoneID)
        case .zoneNotFound where scope == .owned && sync.ledger.refs(in: id.zoneID.familyID).isEmpty:
            // Nothing of this Family ever reached iCloud, so its zone was never made. A zone that held records
            // and is gone was deleted on another device, and falls through to losing the Family here too.
            save(zone: id.zoneID)
            add([.saveRecord(id)])
        case .zoneNotFound, .userDeletedZone:
            host.familyLost(id.zoneID.familyID)
        case .batchRequestFailed:
            add([.saveRecord(id)])
        default:
            // The engine retries what it can on its own. Anything it drops is found again by the next reconcile.
            logger.error("Could not save \(id.recordName): \(error)")
        }
    }

    private func zoneDeleted(_ deletion: CKDatabase.DatabaseChange.Deletion) {
        let family = deletion.zoneID.familyID
        switch (deletion.reason, scope) {
        case (.encryptedDataReset, .owned):
            // The account's encryption keys were reset and iCloud dropped the data. This device still has it.
            failures.clear(family)
            host.problemsChanged()
            sync.forgetRecords(in: family)
            save(zone: deletion.zoneID)
            host.reconcile()
        default:
            host.familyLost(family)
        }
    }
}

extension CKRecord.ID {
    fileprivate var failureKey: SyncProblemTracker.Key {
        SyncProblemTracker.Key(family: zoneID.familyID, recordName: recordName)
    }
}

extension CKRecordZone.ID {
    fileprivate var failureKey: SyncProblemTracker.Key {
        SyncProblemTracker.Key(family: familyID)
    }
}

extension RecordRef {
    fileprivate var failureKey: SyncProblemTracker.Key {
        SyncProblemTracker.Key(family: familyID, recordName: recordName)
    }
}
