import Foundation
import SwiftData

@Model
final class EntryRow {
    #Unique<EntryRow>([\.familyID, \.recordID])
    #Index<EntryRow>([\.babyID, \.startedAt], [\.recordID])

    var familyID: String
    var recordID: String
    var body: Data
    var babyID: String
    var kind: String
    var startedAt: Date
    var endedAt: Date?
    var deletedAt: Date?
    var isRunning: Bool

    init(_ record: FieldRecord) throws {
        familyID = record.ref.familyID.rawValue
        recordID = record.ref.id
        body = Data()
        babyID = ""
        kind = ""
        startedAt = .distantPast
        isRunning = false
        try write(record)
    }

    func write(_ record: FieldRecord) throws {
        body = try RowBody(record).encoded()
        let entry = try? record.decoded(as: Entry.self)
        babyID = entry?.babyID.rawValue ?? ""
        kind = entry?.kind.rawValue ?? ""
        startedAt = entry?.startedAt ?? .distantPast
        endedAt = entry?.payload.endedAt
        deletedAt = entry?.deletedAt
        isRunning = entry?.payload.isRunning ?? false
    }
}

@Model
final class RecordRow {
    #Unique<RecordRow>([\.familyID, \.recordType, \.recordID])

    var familyID: String
    var recordType: String
    var recordID: String
    var body: Data

    init(_ record: FieldRecord) throws {
        familyID = record.ref.familyID.rawValue
        recordType = record.ref.type.rawValue
        recordID = record.ref.id
        body = try RowBody(record).encoded()
    }

    func write(_ record: FieldRecord) throws {
        body = try RowBody(record).encoded()
    }
}

struct RowBody: Codable {
    var fields: FieldMap
    var fieldModifiedAt: [FieldKey: Date]
    var timerStop: TimerStop?

    init(_ record: FieldRecord) {
        fields = record.fields
        fieldModifiedAt = record.fieldModifiedAt
        timerStop = record.timerStop
    }

    init(decoding data: Data, using decoder: PropertyListDecoder = PropertyListDecoder()) throws {
        self = try decoder.decode(RowBody.self, from: data)
    }

    func encoded() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(self)
    }

    func record(_ ref: RecordRef) -> FieldRecord {
        var record = FieldRecord(ref: ref, fields: fields, fieldModifiedAt: fieldModifiedAt)
        record.timerStop = timerStop
        return record
    }
}

extension EntryRow {
    var ref: RecordRef {
        RecordRef(familyID: FamilyID(rawValue: familyID), type: .entry, id: recordID)
    }
}
