import BabylogCore
import BabylogSync
import BabylogTestSupport
import Foundation
import Testing

@Suite("Record snapshots")
struct RecordSnapshotTests {
    @Test("Every kind of Entry comes back from iCloud exactly as it went in", arguments: Samples.entries)
    func entryRoundTrip(entry: Entry) throws {
        let original = Samples.record(entry)

        let restored = try RecordSnapshot(original).asStored.fieldRecord()

        #expect(restored == original)
        #expect(try restored.decoded(as: Entry.self) == entry)
    }

    @Test("A Family, with and without its Family defaults, comes back exactly", arguments: Samples.families)
    func familyRoundTrip(family: Family) throws {
        let restored = try RecordSnapshot(Samples.record(family)).asStored.fieldRecord()

        #expect(restored == Samples.record(family))
        #expect(try restored.decoded(as: Family.self) == family)
    }

    @Test("A Member comes back exactly, though an iCloud user's ID starts with an underscore")
    func memberRoundTrip() throws {
        let member = Samples.members[0]
        let snapshot = RecordSnapshot(Samples.record(member))

        let restored = try snapshot.asStored.fieldRecord()

        #expect(!snapshot.recordName.hasPrefix("_"))
        #expect(restored == Samples.record(member))
        #expect(try restored.decoded(as: Member.self) == member)
    }

    @Test("A Baby, with and without a due date, emoji, or photo, comes back exactly", arguments: Samples.babies)
    func babyRoundTrip(baby: Baby) throws {
        let restored = try RecordSnapshot(Samples.record(baby)).asStored.fieldRecord()

        #expect(restored == Samples.record(baby))
        #expect(try restored.decoded(as: Baby.self) == baby)
    }

    @Test("A Custom category, timed or a moment, comes back exactly", arguments: Samples.categories)
    func customCategoryRoundTrip(category: CustomCategory) throws {
        let restored = try RecordSnapshot(Samples.record(category)).asStored.fieldRecord()

        #expect(restored == Samples.record(category))
        #expect(try restored.decoded(as: CustomCategory.self) == category)
    }

    @Test("A Medication, with a listed or Other unit, with or without an icon, Archived or not, comes back exactly", arguments: Samples.medications)
    func medicationRoundTrip(medication: Medication) throws {
        let restored = try RecordSnapshot(Samples.record(medication)).asStored.fieldRecord()

        #expect(restored == Samples.record(medication))
        #expect(try restored.decoded(as: Medication.self) == medication)
    }

    @Test("A Medication's name travels encrypted")
    func medicationNameEncrypted() {
        let snapshot = RecordSnapshot(Samples.record(Samples.medications[0]))

        #expect(snapshot.encryptedFields["name"] == .string("Tylenol"))
        #expect(snapshot.plainFields["name"] == nil)
    }

    @Test("A Default dose comes back exactly", arguments: Samples.defaultDoses)
    func defaultDoseRoundTrip(dose: DefaultDose) throws {
        let restored = try RecordSnapshot(Samples.record(dose)).asStored.fieldRecord()

        #expect(restored == Samples.record(dose))
        #expect(try restored.decoded(as: DefaultDose.self) == dose)
    }

    @Test("A change in Edit history comes back exactly", arguments: Samples.editChanges)
    func editChangeRoundTrip(change: EditChange) throws {
        let restored = try RecordSnapshot(Samples.record(change)).asStored.fieldRecord()

        #expect(restored == Samples.record(change))
        #expect(try restored.decoded(as: EditChange.self) == change)
    }

    @Test("A change to an Entry's notes or a Medication's name travels encrypted, and the rest of a change travels plain")
    func editChangeEncryption() throws {
        func diffs(_ value: WireValue?) throws -> [EditFieldDiff] {
            guard case .bytes(let data)? = value else { return [] }
            return try JSONDecoder().decode([EditFieldDiff].self, from: data)
        }
        let entryChange = RecordSnapshot(Samples.record(Samples.editChanges[0]))
        let medicationChange = RecordSnapshot(Samples.record(Samples.editChanges[1]))

        #expect(Set(entryChange.encryptedFields.keys) == ["encryptedDiffs"])
        #expect(try diffs(entryChange.encryptedFields["encryptedDiffs"]).map(\.key) == [.notes])
        #expect(try diffs(entryChange.plainFields["plainDiffs"]).map(\.key) == [.diaperContents, .startedAt])
        #expect(entryChange.plainFields["encryptedDiffs"] == nil)
        #expect(try diffs(medicationChange.encryptedFields["encryptedDiffs"]).map(\.key) == [.name])
        #expect(medicationChange.plainFields["plainDiffs"] == .absent)
        for case .bytes(let data) in Array(entryChange.plainFields.values) + medicationChange.plainFields.values {
            #expect(data.range(of: Data("rash".utf8)) == nil)
            #expect(data.range(of: Data("Calpol".utf8)) == nil)
        }
    }

    @Test("Modification times finer than a millisecond survive, each field keeping its own")
    func modificationTimesAreExact() throws {
        var record = Samples.record(Samples.entries[0], at: Samples.nine)
        let later = Date(timeIntervalSinceReferenceDate: 794_826_123.000_000_4)
        record.set([.notes: .string("rash")], at: later)

        let restored = try RecordSnapshot(record).asStored.fieldRecord()

        #expect(restored.fieldModifiedAt[.notes] == later)
        #expect(restored.fieldModifiedAt[.notes] != Date(timeIntervalSinceReferenceDate: 794_826_123))
        #expect(restored.fieldModifiedAt[.diaperContents] == Samples.nine)
        #expect(restored.fieldModifiedAt == record.fieldModifiedAt)
    }

    @Test("A snapshot holds only what iCloud returns exactly: no date and no boolean")
    func snapshotAvoidsLossyTypes() throws {
        let entry = Samples.entries[0]

        let snapshot = RecordSnapshot(Samples.record(entry))

        #expect(snapshot.plainFields["startedAt"] == .double(Samples.fine.timeIntervalSinceReferenceDate))
        #expect(snapshot.plainFields["isImported"] == .int(1))
        #expect(try snapshot.asStored.fieldRecord().fields[.isImported] == .bool(true))
        #expect(try snapshot.asStored.fieldRecord().fields[.startedAt] == .date(Samples.fine))
    }

    @Test("An Entry's notes are encrypted and nothing else in it is", arguments: Samples.entries)
    func entryEncryption(entry: Entry) {
        let snapshot = RecordSnapshot(Samples.record(entry))

        #expect(snapshot.encryptedFields == ["notes": .string(entry.notes)])
        #expect(snapshot.plainFields["notes"] == nil)
    }

    @Test("A Baby's name, birth date, and avatar are encrypted")
    func babyEncryption() {
        let baby = Samples.babies[1]

        let snapshot = RecordSnapshot(Samples.record(baby))

        #expect(snapshot.encryptedFields == [
            "name": .string("Robin"),
            "birthDate": .double(baby.birthDate.timeIntervalSinceReferenceDate),
            "encryptedAvatar": .absent,
            "encryptedEmojiColor": .absent,
            "encryptedBirthTime": .absent,
        ])
        #expect(Set(snapshot.plainFields.keys) == ["sex", "dueDate", RecordSnapshot.stampsField])
    }

    @Test("A Baby's emoji or photo travels encrypted in one tagged field")
    func babyAvatarEncryption() {
        #expect(RecordSnapshot(Samples.record(Samples.babies[2])).encryptedFields["encryptedAvatar"] == .bytes(Data([0x01]) + Data("🐣".utf8)))
        #expect(RecordSnapshot(Samples.record(Samples.babies[3])).encryptedFields["encryptedAvatar"] == .bytes(Data([0x02, 0xFF, 0xD8, 0xFF, 0xD9])))
        #expect(RecordSnapshot(Samples.record(Samples.babies[3])).plainFields["encryptedAvatar"] == nil)
    }

    @Test("A Baby's emoji with a picked color keeps 0x01 avatar bytes and sends its color encrypted separately")
    func babyColoredAvatarEncryption() {
        var baby = Samples.babies[2]
        baby.avatar = .emoji("🐣", color: .sky)

        let snapshot = RecordSnapshot(Samples.record(baby))
        #expect(snapshot.encryptedFields["encryptedAvatar"] == .bytes(Data([0x01]) + Data("🐣".utf8)))
        #expect(snapshot.encryptedFields["encryptedEmojiColor"] == .string("sky"))
        #expect(snapshot.plainFields["encryptedEmojiColor"] == nil)
    }

    @Test("A Family, a Member, and a Custom category encrypt nothing")
    func plainRecords() {
        #expect(RecordSnapshot(Samples.record(Samples.families[1])).encryptedFields.isEmpty)
        #expect(RecordSnapshot(Samples.record(Samples.members[0])).encryptedFields.isEmpty)
        #expect(RecordSnapshot(Samples.record(Samples.categories[1])).encryptedFields.isEmpty)
    }

    @Test("A detail that was removed is sent as cleared, and comes back as none")
    func clearedField() throws {
        let baby = Samples.babies[0]

        let snapshot = RecordSnapshot(Samples.record(baby))

        #expect(snapshot.plainFields["dueDate"] == .absent)
        #expect(try snapshot.asStored.fieldRecord().fields[.dueDate] == .null)
    }

    @Test("Fields from a newer babylog pass through with their types intact")
    func unknownFields() throws {
        var record = Samples.record(Samples.babies[0])
        let newer: FieldMap = [
            "photo": .data(Data([0, 255, 7])),
            "twin": .bool(false),
            "birthOrder": .int(2),
            "apgar": .double(9),
            "weaned": .date(Samples.fine),
            "nickname": .string("Bean"),
            "allergy": .null,
        ]
        record.set(newer, at: Samples.nine)

        let restored = try RecordSnapshot(record).asStored.fieldRecord()

        #expect(restored == record)
    }

    @Test("A field from a newer babylog whose name starts with encrypted stays encrypted")
    func unknownEncryptedField() throws {
        var record = Samples.record(Samples.babies[0])
        record.set(["encryptedAllergies": .string("peanuts")], at: Samples.nine)

        let snapshot = RecordSnapshot(record)

        #expect(snapshot.encryptedFields["encryptedAllergies"] == .string("peanuts"))
        #expect(snapshot.plainFields["encryptedAllergies"] == nil)
        #expect(try snapshot.asStored.fieldRecord() == record)
    }

    @Test("A record type from a newer babylog is refused")
    func unknownRecordType() {
        let snapshot = RecordSnapshot(recordType: "Photo", recordName: "Photo.1", zoneName: "family", plainFields: [:], encryptedFields: [:])

        #expect(throws: RecordSnapshotError.unknownRecordType("Photo")) {
            try snapshot.fieldRecord()
        }
    }

    @Test("A record without readable modification times is refused")
    func malformedStamps() {
        var snapshot = RecordSnapshot(Samples.record(Samples.members[0]))
        snapshot.plainFields[RecordSnapshot.stampsField] = .bytes(Data("not json".utf8))

        #expect(throws: RecordSnapshotError.malformedStamps) {
            try snapshot.fieldRecord()
        }
    }

    @Test("A field holding another type than it should is refused")
    func wrongType() {
        var snapshot = RecordSnapshot(Samples.record(Samples.members[0]))
        snapshot.plainFields["displayName"] = .int(7)

        #expect(throws: RecordSnapshotError.wrongType(field: "displayName")) {
            try snapshot.fieldRecord()
        }
    }
}
