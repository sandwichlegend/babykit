import BabylogCore
import BabylogSync
import Foundation

public func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

public let mum = MemberID(rawValue: "_mum")
public let dad = MemberID(rawValue: "_dad")

extension RecordSnapshot {
    /// The snapshot as iCloud hands it back: a field that was cleared is simply not there.
    public var asStored: RecordSnapshot {
        var stored = self
        stored.plainFields = plainFields.filter { $0.value != .absent }
        stored.encryptedFields = encryptedFields.filter { $0.value != .absent }
        return stored
    }
}

public final class FakeCloud {
    public init() {}

    public enum SaveResult {
        case saved(CloudRecord)
        case conflict(CloudRecord)
        case gone
    }

    private struct Stored {
        var snapshot: RecordSnapshot
        var tag: Int
    }

    private var records: [RecordRef: Stored] = [:]
    private var feed: [(sequence: Int, ref: RecordRef)] = []
    private var sequence = 0

    private static func systemFields(_ tag: Int) -> Data { Data("\(tag)".utf8) }

    private func touch(_ ref: RecordRef) -> Int {
        sequence += 1
        feed.removeAll { $0.ref == ref }
        feed.append((sequence, ref))
        return sequence
    }

    public func save(_ snapshot: RecordSnapshot, systemFields: Data?) -> SaveResult {
        let ref = RecordRef(recordName: snapshot.recordName, zoneName: snapshot.zoneName)!
        let stored = records[ref]
        if let stored, Self.systemFields(stored.tag) != systemFields {
            return .conflict(CloudRecord(snapshot: stored.snapshot, systemFields: Self.systemFields(stored.tag)))
        }
        if stored == nil, systemFields != nil { return .gone }

        var merged = stored?.snapshot ?? snapshot
        for (name, value) in snapshot.plainFields { merged.plainFields[name] = value == .absent ? nil : value }
        for (name, value) in snapshot.encryptedFields { merged.encryptedFields[name] = value == .absent ? nil : value }
        let tag = touch(ref)
        records[ref] = Stored(snapshot: merged.asStored, tag: tag)
        return .saved(CloudRecord(snapshot: snapshot.asStored, systemFields: Self.systemFields(tag)))
    }

    public func delete(_ ref: RecordRef) {
        guard records.removeValue(forKey: ref) != nil else { return }
        _ = touch(ref)
    }

    public func changes(since token: Int) -> (saved: [CloudRecord], deleted: [RecordRef], token: Int) {
        var saved: [CloudRecord] = []
        var deleted: [RecordRef] = []
        for change in feed where change.sequence > token {
            if let stored = records[change.ref] {
                saved.append(CloudRecord(snapshot: stored.snapshot, systemFields: Self.systemFields(stored.tag)))
            } else {
                deleted.append(change.ref)
            }
        }
        return (saved, deleted, sequence)
    }

    public func record(_ ref: RecordRef) -> FieldRecord? {
        try? records[ref]?.snapshot.fieldRecord()
    }

    public var allRecords: Set<FieldRecord> {
        Set(records.values.compactMap { try? $0.snapshot.fieldRecord() })
    }
}

@MainActor
public final class Device {
    public let clock: FakeClock
    public let log: BabyLog
    public private(set) var sync: StoreSync
    private var token = 0

    public init(member: MemberID, now: Date = utc(2026, 3, 10, 9)) throws {
        clock = FakeClock(now: now)
        log = BabyLog(container: try BabyLog.inMemoryContainer(), clock: clock, currentMemberID: member)
        sync = StoreSync(store: log)
        _ = try log.ensureFamily(named: "My Family", memberDisplayName: "Parent")
    }

    public var family: Family {
        get throws { try log.families().first! }
    }

    public func relaunch() throws {
        let saved = try PropertyListEncoder().encode(sync.ledger)
        sync = StoreSync(store: log, ledger: try PropertyListDecoder().decode(SyncLedger.self, from: saved))
    }

    public func push(to cloud: FakeCloud) throws {
        let plan = try sync.reconcile()
        var saves = plan.saves
        while let ref = saves.popLast() {
            guard let outgoing = try sync.outgoing(ref) else { continue }
            switch cloud.save(outgoing.snapshot, systemFields: outgoing.systemFields) {
            case .saved(let record):
                if sync.didSend(record) { saves.append(ref) }
            case .conflict(let server):
                saves += try sync.receive([server], from: .owned).resend
            case .gone:
                try sync.receive([], removing: [ref], from: .owned)
            }
        }
        for ref in plan.deletes {
            cloud.delete(ref)
            sync.didDelete(ref)
        }
    }

    public func pull(from cloud: FakeCloud) throws {
        let changes = cloud.changes(since: token)
        try sync.receive(changes.saved, removing: changes.deleted, from: .owned)
        token = changes.token
        try sync.dropPlaceholderFamilies()
    }

    public func sync(with cloud: FakeCloud) throws {
        try pull(from: cloud)
        try push(to: cloud)
    }

    public func records() throws -> Set<FieldRecord> {
        Set(try log.families().flatMap { try log.records(in: $0.id) })
    }
}

@MainActor
public struct Household {
    public let cloud = FakeCloud()
    public let mums: Device
    public let dads: Device
    public let baby: Baby
    public let entry: Entry

    public init() throws {
        mums = try Device(member: mum)
        dads = try Device(member: dad)
        baby = try mums.log.addBaby(to: try mums.family.id, name: "Robin", birthDate: utc(2026, 1, 5), sex: .female)
        entry = try mums.log.logDiaperChange(for: baby.id, contents: .wet)
        try mums.sync(with: cloud)
        try dads.sync(with: cloud)
    }

    public var entryRef: RecordRef {
        get throws { RecordRef(familyID: try mums.family.id, type: .entry, id: entry.id.rawValue) }
    }

    public func settle() throws {
        for _ in 0..<3 {
            try mums.sync(with: cloud)
            try dads.sync(with: cloud)
        }
    }
}
