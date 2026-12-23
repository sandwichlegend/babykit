import BabylogCore
import BabylogSync
import CloudKit

extension CKRecord {
    /// The record's CloudKit system fields. They carry the change tag iCloud checks the next save against.
    var systemFields: Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    var cloudRecord: CloudRecord {
        CloudRecord(
            snapshot: RecordSnapshot(
                recordType: recordType,
                recordName: recordID.recordName,
                zoneName: recordID.zoneID.zoneName,
                plainFields: wireValues(in: self),
                encryptedFields: wireValues(in: encryptedValues)
            ),
            systemFields: systemFields
        )
    }

    static func make(_ snapshot: RecordSnapshot, systemFields: Data?, id: CKRecord.ID) -> CKRecord {
        let record = systemFields.flatMap { known(from: $0, id: id) } ?? CKRecord(recordType: snapshot.recordType, recordID: id)
        for (key, value) in snapshot.plainFields { record.set(value, forKey: key) }
        for (key, value) in snapshot.encryptedFields { record.encryptedValues.set(value, forKey: key) }
        return record
    }

    private static func known(from systemFields: Data, id: CKRecord.ID) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: systemFields) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        guard let record = CKRecord(coder: coder), record.recordID == id else { return nil }
        return record
    }

    private func wireValues(in container: any CKRecordKeyValueSetting) -> [String: WireValue] {
        var values: [String: WireValue] = [:]
        for key in container.allKeys() {
            switch container.object(forKey: key) {
            case let string as NSString: values[key] = .string(string as String)
            case let data as NSData: values[key] = .bytes(data as Data)
            case let number as NSNumber:
                values[key] = CFNumberIsFloatType(number) ? .double(number.doubleValue) : .int(number.int64Value)
            default: break
            }
        }
        return values
    }
}

extension CKRecordKeyValueSetting {
    fileprivate func set(_ value: WireValue, forKey key: String) {
        switch value {
        // An explicit nil, because iCloud keeps a field a save does not mention.
        case .absent: setObject(nil, forKey: key)
        case .string(let string): setObject(string as NSString, forKey: key)
        case .int(let int): setObject(NSNumber(value: int), forKey: key)
        case .double(let double): setObject(NSNumber(value: double), forKey: key)
        case .bytes(let data): setObject(data as NSData, forKey: key)
        }
    }
}

extension FamilyHome {
    func zoneID(for family: FamilyID) -> CKRecordZone.ID {
        switch self {
        case .owned: CKRecordZone.ID(zoneName: family.rawValue, ownerName: CKCurrentUserDefaultName)
        case .joined(let owner): CKRecordZone.ID(zoneName: family.rawValue, ownerName: owner)
        }
    }
}

extension CKRecord.ID {
    var ref: RecordRef? {
        RecordRef(recordName: recordName, zoneName: zoneID.zoneName)
    }
}

extension CKRecordZone.ID {
    var familyID: FamilyID {
        FamilyID(rawValue: zoneName)
    }
}
