import BabylogCore
import Foundation

/// A value in a type iCloud returns exactly as it was stored.
///
/// Dates and booleans are missing on purpose. iCloud rounds a date to the millisecond and returns a boolean
/// as an integer, so a snapshot stores both as numbers and keeps their real type in `RecordSnapshot.stampsField`.
public enum WireValue: Hashable, Sendable {
    /// The field has no value. A snapshot carries it so iCloud clears what it held before.
    case absent
    case string(String)
    case int(Int64)
    case double(Double)
    case bytes(Data)
}

/// A record in the shape iCloud stores it, with no CloudKit types.
/// The app's adapter copies a snapshot into a `CKRecord` and back without deciding anything.
public struct RecordSnapshot: Hashable, Sendable {
    public var recordType: String
    /// The record's type and ID, as `RecordRef.recordName` writes them.
    public var recordName: String
    /// One zone per Family, named by the Family's ID.
    public var zoneName: String
    public var plainFields: [String: WireValue]
    public var encryptedFields: [String: WireValue]

    public init(
        recordType: String,
        recordName: String,
        zoneName: String,
        plainFields: [String: WireValue],
        encryptedFields: [String: WireValue]
    ) {
        self.recordType = recordType
        self.recordName = recordName
        self.zoneName = zoneName
        self.plainFields = plainFields
        self.encryptedFields = encryptedFields
    }

    /// The plain field that holds every field's type and modification time. No record field may use this name.
    public static let stampsField = "fieldStamps"
}

public enum RecordSnapshotError: Error, Equatable {
    case unknownRecordType(String)
    case malformedStamps
    case wrongType(field: String)
}

extension RecordRef {
    /// iCloud refuses record names that start with an underscore, which every iCloud user record name does,
    /// so a Member's record could not be named by its ID alone.
    public var recordName: String { "\(type.rawValue).\(id)" }

    public init?(recordName: String, zoneName: String) {
        let parts = recordName.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let type = RecordType(rawValue: String(parts[0])) else { return nil }
        self.init(familyID: FamilyID(rawValue: zoneName), type: type, id: String(parts[1]))
    }
}

extension RecordType {
    /// A later babylog can add an encrypted field without this version leaking it:
    /// a field this version does not know stays encrypted when its name starts with `encrypted`.
    public func encrypts(_ key: FieldKey) -> Bool {
        encryptedKeys.contains(key) || key.rawValue.hasPrefix("encrypted")
    }
}

extension RecordSnapshot {
    public init(_ record: FieldRecord) {
        var plainFields: [String: WireValue] = [:]
        var encryptedFields: [String: WireValue] = [:]
        var stamps: [String: FieldStamp] = [:]
        for (key, value) in record.fields {
            if record.ref.type.encrypts(key) {
                encryptedFields[key.rawValue] = WireValue(value)
            } else {
                plainFields[key.rawValue] = WireValue(value)
            }
            stamps[key.rawValue] = FieldStamp(type: FieldType(value))
        }
        for (key, date) in record.fieldModifiedAt {
            stamps[key.rawValue, default: FieldStamp()].at = date.timeIntervalSinceReferenceDate
        }
        stamps[FieldKey.endedAt.rawValue]?.timerStop = record.timerStop
        plainFields[Self.stampsField] = .bytes(FieldStamp.encode(stamps))
        self.init(
            recordType: record.ref.type.rawValue,
            recordName: record.ref.recordName,
            zoneName: record.ref.familyID.rawValue,
            plainFields: plainFields,
            encryptedFields: encryptedFields
        )
    }

    public func fieldRecord() throws -> FieldRecord {
        guard let ref = RecordRef(recordName: recordName, zoneName: zoneName), ref.type.rawValue == recordType else {
            throw RecordSnapshotError.unknownRecordType(recordType)
        }
        guard case .bytes(let data)? = plainFields[Self.stampsField], let stamps = FieldStamp.decode(data) else {
            throw RecordSnapshotError.malformedStamps
        }
        var record = FieldRecord(ref: ref)
        record.timerStop = stamps[FieldKey.endedAt.rawValue]?.timerStop
        for (name, stamp) in stamps {
            let key = FieldKey(rawValue: name)
            if let at = stamp.at {
                record.fieldModifiedAt[key] = Date(timeIntervalSinceReferenceDate: at)
            }
            if let type = stamp.type {
                let wire = encryptedFields[name] ?? plainFields[name] ?? .absent
                guard let value = FieldValue(wire, as: type) else { throw RecordSnapshotError.wrongType(field: name) }
                record.fields[key] = value
            }
        }
        return record
    }
}

enum FieldType: String, Codable {
    case null = "n"
    case bool = "b"
    case int = "i"
    case double = "d"
    case date = "t"
    case string = "s"
    case data = "x"

    init(_ value: FieldValue) {
        self = switch value {
        case .null: .null
        case .bool: .bool
        case .int: .int
        case .double: .double
        case .date: .date
        case .string: .string
        case .data: .data
        }
    }
}

struct FieldStamp: Codable {
    var type: FieldType?
    /// Seconds since the reference date. A `Double` in JSON comes back bit for bit, which a CloudKit date does not.
    var at: Double?
    var timerStop: TimerStop?

    static func encode(_ stamps: [String: FieldStamp]) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try! encoder.encode(stamps)
    }

    static func decode(_ data: Data) -> [String: FieldStamp]? {
        try? JSONDecoder().decode([String: FieldStamp].self, from: data)
    }
}

extension WireValue {
    init(_ value: FieldValue) {
        self = switch value {
        case .null: .absent
        case .bool(let bool): .int(bool ? 1 : 0)
        case .int(let int): .int(Int64(int))
        case .double(let double): .double(double)
        case .date(let date): .double(date.timeIntervalSinceReferenceDate)
        case .string(let string): .string(string)
        case .data(let data): .bytes(data)
        }
    }
}

extension FieldValue {
    init?(_ wire: WireValue, as type: FieldType) {
        switch (type, wire) {
        case (.null, _), (_, .absent): self = .null
        case (.bool, .int(let int)): self = .bool(int != 0)
        case (.int, .int(let int)): self = .int(Int(int))
        case (.double, .double(let double)): self = .double(double)
        case (.double, .int(let int)): self = .double(Double(int))
        case (.date, .double(let seconds)): self = .date(Date(timeIntervalSinceReferenceDate: seconds))
        case (.date, .int(let seconds)): self = .date(Date(timeIntervalSinceReferenceDate: Double(seconds)))
        case (.string, .string(let string)): self = .string(string)
        case (.data, .bytes(let data)): self = .data(data)
        default: return nil
        }
    }
}
