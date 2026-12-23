import BabylogCore
import CryptoKit
import Foundation

/// Which iCloud database a Family syncs through.
public enum FamilyHome: Hashable, Codable, Sendable {
    /// This iCloud account is the Family owner. The Family lives in its private database.
    case owned
    /// Another account owns the Family. It reaches this one through the shared database.
    case joined(owner: String)
}

/// What this device knows iCloud holds: each Family's home, and for each record the copy iCloud last confirmed.
///
/// Pending uploads are worked out from it and the store, never remembered on their own,
/// so an Entry logged while nothing was listening still goes out at the next launch.
public struct SyncLedger: Codable, Equatable, Sendable {
    struct Synced: Codable, Equatable, Sendable {
        var digest: Data
        /// The record's CloudKit system fields, which carry the change tag iCloud checks a save against.
        var systemFields: Data
    }

    public private(set) var homes: [FamilyID: FamilyHome] = [:]
    private var synced: [RecordRef: Synced] = [:]

    public init() {}

    public mutating func setHome(_ home: FamilyHome, for family: FamilyID) {
        homes[family] = home
    }

    public mutating func markSynced(_ record: FieldRecord, systemFields: Data) {
        synced[record.ref] = Synced(digest: record.digest, systemFields: systemFields)
    }

    public mutating func forget(_ ref: RecordRef) {
        synced[ref] = nil
    }

    /// Forgets what iCloud holds of a Family while keeping its home, so everything in it is sent again.
    public mutating func forgetRecords(in family: FamilyID) {
        synced = synced.filter { $0.key.familyID != family }
    }

    public mutating func forget(_ family: FamilyID) {
        forgetRecords(in: family)
        homes[family] = nil
    }

    public func systemFields(for ref: RecordRef) -> Data? {
        synced[ref]?.systemFields
    }

    public func isSynced(_ record: FieldRecord) -> Bool {
        synced[record.ref]?.digest == record.digest
    }

    public func holds(_ ref: RecordRef) -> Bool {
        synced[ref] != nil
    }

    public func refs(in family: FamilyID) -> [RecordRef] {
        synced.keys.filter { $0.familyID == family }
    }
}

extension FieldRecord {
    var digest: Data {
        var hash = SHA256()
        func add(_ data: some DataProtocol) {
            withUnsafeBytes(of: UInt64(data.count)) { hash.update(bufferPointer: $0) }
            hash.update(data: data)
        }
        func add(_ bits: UInt64) {
            withUnsafeBytes(of: bits) { hash.update(bufferPointer: $0) }
        }
        let keys = Set(fields.keys).union(fieldModifiedAt.keys).sorted { $0.rawValue < $1.rawValue }
        for key in keys {
            add(Data(key.rawValue.utf8))
            switch fields[key] {
            case nil: add(0)
            case .null: add(1)
            case .bool(let bool): add(2); add(bool ? 1 : 0)
            case .int(let int): add(3); add(UInt64(bitPattern: Int64(int)))
            case .double(let double): add(4); add(double.bitPattern)
            case .date(let date): add(5); add(date.timeIntervalSinceReferenceDate.bitPattern)
            case .string(let string): add(6); add(Data(string.utf8))
            case .data(let data): add(7); add(data)
            }
            if let modifiedAt = fieldModifiedAt[key] {
                add(1)
                add(modifiedAt.timeIntervalSinceReferenceDate.bitPattern)
            } else {
                add(0)
            }
        }
        if let timerStop {
            add(timerStop.run.timeIntervalSinceReferenceDate.bitPattern)
            add(timerStop.resolvedConflict ? 1 : 0)
            if let saved = timerStop.beforeSwitch {
                add(saved.data)
                add(saved.modifiedAt.timeIntervalSinceReferenceDate.bitPattern)
                add(saved.end.timeIntervalSinceReferenceDate.bitPattern)
            }
        }
        return Data(hash.finalize())
    }
}
