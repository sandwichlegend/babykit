import BabylogCore
import Foundation

/// What has to reach iCloud.
public struct SyncPlan: Equatable, Sendable {
    /// Families this account owns that iCloud has no zone for yet.
    public var newFamilies: [FamilyID] = []
    public var saves: [RecordRef] = []
    public var deletes: [RecordRef] = []

    public init() {}

    public var isEmpty: Bool {
        newFamilies.isEmpty && saves.isEmpty && deletes.isEmpty
    }
}

/// A record as iCloud holds it, with the system fields that identify that version.
public struct CloudRecord: Hashable, Sendable {
    public var snapshot: RecordSnapshot
    public var systemFields: Data

    public init(snapshot: RecordSnapshot, systemFields: Data) {
        self.snapshot = snapshot
        self.systemFields = systemFields
    }
}

/// Every sync decision, with no CloudKit in it: what to send, what to do with what arrives, and what iCloud already has.
/// The app's adapter carries records between this and `CKSyncEngine`.
@MainActor
public final class StoreSync {
    public let store: BabyLog
    public private(set) var ledger: SyncLedger

    public init(store: BabyLog, ledger: SyncLedger = SyncLedger()) {
        self.store = store
        self.ledger = ledger
    }

    public func home(of family: FamilyID) -> FamilyHome? {
        ledger.homes[family]
    }

    /// Everything in the store that iCloud lacks or holds an older copy of. Safe to run at any time.
    ///
    /// A Family without a Baby is left out. Every install makes one before it has synced,
    /// and sending it would leave a second, empty Family on every device that already has the real one.
    public func reconcile() throws -> SyncPlan {
        var plan = SyncPlan()
        for family in try store.families() {
            let records = try store.records(in: family.id)
            if ledger.homes[family.id] == nil {
                guard records.contains(where: { $0.ref.type == .baby }) else { continue }
                ledger.setHome(.owned, for: family.id)
                plan.newFamilies.append(family.id)
            }
            let local = Set(records.map(\.ref))
            plan.saves += records.filter { !ledger.isSynced($0) }.map(\.ref)
            plan.deletes += ledger.refs(in: family.id).filter { !local.contains($0) }
        }
        return plan
    }

    /// What one change to the store adds to the plan.
    public func plan(for change: StoreChange) throws -> SyncPlan {
        guard change.origin == .local else { return SyncPlan() }
        let touched = change.saved.union(change.removed)
        if touched.contains(where: { ledger.homes[$0.familyID] == nil }) {
            return try reconcile()
        }
        var plan = SyncPlan()
        plan.saves = Array(change.saved)
        plan.deletes = change.removed.filter(ledger.holds)
        return plan
    }

    /// The record to send for `ref`, and the system fields of the copy iCloud holds if it has one.
    /// `nil` when the record is gone and there is nothing to send.
    public func outgoing(_ ref: RecordRef) throws -> (snapshot: RecordSnapshot, systemFields: Data?)? {
        guard let record = try store.record(for: ref) else { return nil }
        return (RecordSnapshot(record), ledger.systemFields(for: ref))
    }

    /// Notes that iCloud took `sent`. Returns `true` when the record changed again meanwhile and must go once more.
    @discardableResult
    public func didSend(_ sent: CloudRecord) -> Bool {
        guard let record = try? sent.snapshot.fieldRecord() else { return false }
        ledger.markSynced(record, systemFields: sent.systemFields)
        guard let local = try? store.record(for: record.ref) else { return false }
        return local != record
    }

    public func didDelete(_ ref: RecordRef) {
        ledger.forget(ref)
    }

    public struct Receipt: Equatable, Sendable {
        /// Records whose merged fields differ from iCloud and must be sent back.
        public var resend: [RecordRef] = []
        /// Records that matched iCloud after merging and have nothing left to send.
        public var settled: [RecordRef] = []
        /// Record names this version could not read. A later babylog wrote them.
        public var unreadable: [String] = []
    }

    /// Merges records fetched from iCloud into the store using `FieldRecord.merged(with:)` and drops `removing`.
    /// A save that iCloud refused because it holds a newer copy is settled the same way, by receiving that copy.
    @discardableResult
    public func receive(_ incoming: [CloudRecord], removing: [RecordRef] = [], from home: FamilyHome) throws -> Receipt {
        var receipt = Receipt()
        var records: [(record: FieldRecord, systemFields: Data)] = []
        for item in incoming {
            guard let record = try? item.snapshot.fieldRecord() else {
                receipt.unreadable.append(item.snapshot.recordName)
                continue
            }
            if ledger.holds(record.ref), try store.record(for: record.ref) == nil { continue }
            records.append((record, item.systemFields))
        }
        try store.apply(remote: records.map(\.record), removing: removing)
        for ref in removing { ledger.forget(ref) }
        for (record, systemFields) in records {
            ledger.setHome(home, for: record.ref.familyID)
            ledger.markSynced(record, systemFields: systemFields)
            if let local = try store.record(for: record.ref), local != record {
                receipt.resend.append(record.ref)
            } else {
                receipt.settled.append(record.ref)
            }
        }
        return receipt
    }

    /// Makes a Family one this account owns before it has a Baby, so it can be shared straight away.
    public func claim(_ family: FamilyID) {
        if ledger.homes[family] == nil { ledger.setHome(.owned, for: family) }
    }

    /// Adds a Member to a Family under a name nobody chose. It is stamped as the oldest possible edit,
    /// so a name the Member picked on any device wins over it when the two meet.
    public func addDefaultMember(_ member: Member) throws {
        let ref = RecordRef(familyID: member.familyID, type: .member, id: member.id.rawValue)
        guard try store.record(for: ref) == nil else { return }
        var record = FieldRecord(ref: ref)
        record.set(member.fields, at: .distantPast)
        try store.apply(remote: [record])
    }

    /// Replaces a Member's `displayName` when it is still an unchosen placeholder from `placeholders`.
    /// Stamped 1 ms past the placeholder's timestamp so it beats the placeholder on every synced device
    /// without overwriting a name the Member already chose later on another device.
    @discardableResult
    public func replaceDefaultMemberName(
        _ displayName: String,
        for memberID: MemberID,
        in familyID: FamilyID,
        ifIn placeholders: Set<String>
    ) throws -> Bool {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !placeholders.contains(trimmed) else { return false }
        let ref = RecordRef(familyID: familyID, type: .member, id: memberID.rawValue)
        guard var record = try store.record(for: ref) else { return false }
        let current = try record.decoded(as: Member.self)
        guard placeholders.contains(current.displayName), current.displayName != trimmed else { return false }
        let previousStamp = record.fieldModifiedAt[.displayName] ?? .distantPast
        record.fields[.displayName] = .string(trimmed)
        record.fieldModifiedAt[.displayName] = previousStamp.addingTimeInterval(0.001)
        try store.apply(remote: [record])
        return true
    }

    /// Takes a Family off this device without telling iCloud to delete its records.
    /// Used when the Family's zone is gone, or is about to be deleted whole.
    public func removeFamily(_ family: FamilyID) throws {
        ledger.forget(family)
        try store.apply(remote: [], removing: try store.records(in: family).map(\.ref))
    }

    /// Makes the next `reconcile()` send every record of a Family again, for when iCloud lost its copy.
    public func forgetRecords(in family: FamilyID) {
        ledger.forgetRecords(in: family)
    }

    /// Removes the Families made at first launch and never used, once a Family from iCloud is here.
    @discardableResult
    public func dropPlaceholderFamilies() throws -> [FamilyID] {
        let families = try store.families()
        guard families.contains(where: { ledger.homes[$0.id] != nil }) else { return [] }
        var dropped: [FamilyID] = []
        for family in families where ledger.homes[family.id] == nil {
            let records = try store.records(in: family.id)
            guard !records.contains(where: { $0.ref.type == .baby }) else { continue }
            try store.apply(remote: [], removing: records.map(\.ref))
            dropped.append(family.id)
        }
        return dropped
    }
}
