import BabylogCore
import BabylogSync
import BabylogTestSupport
import CloudKit
import Foundation
import Testing

/// Each record goes through CloudKit's archive of the whole record, the nearest thing to iCloud a Mac has offline.
@Suite("Records in CloudKit's own types")
struct CloudRecordCodingTests {
    static let records: [FieldRecord] = {
        var newer = Samples.record(Samples.babies[0])
        newer.set(
            ["twin": .bool(true), "birthOrder": .int(2), "apgar": .double(9), "encryptedAllergies": .string("peanuts")],
            at: Samples.fine
        )
        return Samples.records + [newer]
    }()

    func stored(_ record: FieldRecord, systemFields: Data? = nil) throws -> CKRecord {
        let snapshot = RecordSnapshot(record)
        let zone = FamilyHome.owned.zoneID(for: record.ref.familyID)
        let made = CKRecord.make(snapshot, systemFields: systemFields, id: CKRecord.ID(recordName: snapshot.recordName, zoneID: zone))
        let archived = try NSKeyedArchiver.archivedData(withRootObject: made, requiringSecureCoding: true)
        return try #require(try NSKeyedUnarchiver.unarchivedObject(ofClass: CKRecord.self, from: archived))
    }

    @Test("Every record comes back from a CKRecord exactly as it went in", arguments: records)
    func roundTrip(record: FieldRecord) throws {
        #expect(try stored(record).cloudRecord.snapshot.fieldRecord() == record)
    }

    @Test("Encrypted fields are set only through the record's encrypted values", arguments: records)
    func encryption(record: FieldRecord) throws {
        let encrypted = Set(RecordSnapshot(record).encryptedFields.filter { $0.value != .absent }.keys)

        let ckRecord = try stored(record)

        #expect(Set(ckRecord.encryptedValues.allKeys()) == encrypted)
        #expect(encrypted.allSatisfy { ckRecord.object(forKey: $0) == nil })
        #expect(Set(ckRecord.cloudRecord.snapshot.plainFields.keys).isDisjoint(with: encrypted))
    }

    @Test("A record rebuilt on the copy iCloud confirmed keeps that copy's identity and takes the new fields")
    func rebuildOnSystemFields() throws {
        var baby = Samples.record(Samples.babies[1])
        let confirmed = try stored(baby)
        baby.set([.dueDate: .null, .sex: .string("female")], at: Samples.nine)

        let rebuilt = try stored(baby, systemFields: confirmed.systemFields)

        #expect(rebuilt.recordID == confirmed.recordID)
        #expect(rebuilt.recordType == "Baby")
        #expect(try rebuilt.cloudRecord.snapshot.fieldRecord() == baby)
    }

    @Test("A detail that was removed is sent as a change, so iCloud clears it")
    func clearedFieldIsSent() {
        let baby = Samples.record(Samples.babies[0])
        let snapshot = RecordSnapshot(baby)
        let zone = FamilyHome.owned.zoneID(for: baby.ref.familyID)

        let made = CKRecord.make(snapshot, systemFields: nil, id: CKRecord.ID(recordName: snapshot.recordName, zoneID: zone))

        #expect(made.changedKeys().contains("dueDate"))
        #expect(made.object(forKey: "dueDate") == nil)
    }

    @Test("System fields saved for another record are not reused")
    func foreignSystemFields() throws {
        let other = try stored(Samples.record(Samples.members[0]))
        let baby = Samples.record(Samples.babies[0])
        let snapshot = RecordSnapshot(baby)
        let id = CKRecord.ID(recordName: snapshot.recordName, zoneID: FamilyHome.owned.zoneID(for: baby.ref.familyID))

        let made = CKRecord.make(snapshot, systemFields: other.systemFields, id: id)

        #expect(made.recordID == id)
        #expect(made.recordType == "Baby")
    }
}
