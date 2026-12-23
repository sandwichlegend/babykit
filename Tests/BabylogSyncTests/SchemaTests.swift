import BabylogCore
import BabylogSync
import BabylogTestSupport
import Foundation
import Testing

/// `App/CloudKit/schema.ckdb` is what gets deployed to iCloud's Production environment, where a field the schema
/// lacks cannot be saved. These tests fail when a field is added to a record without adding it to that file.
@Suite("iCloud schema")
struct SchemaTests {
    struct Field: Hashable, CustomStringConvertible {
        var recordType: String
        var name: String
        var type: String

        var description: String { "\(recordType).\(name) \(type)" }
    }

    static let schema: Set<Field> = {
        let file = URL(filePath: #filePath).appending(path: "../../../App/CloudKit/schema.ckdb").standardized
        var fields: Set<Field> = []
        var recordType = ""
        for line in try! String(contentsOf: file, encoding: .utf8).split(separator: "\n") {
            let words = line.split(separator: " ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\",")) }
            if words.starts(with: ["RECORD", "TYPE"]) {
                recordType = words[2]
            } else if words.count >= 2, !words[0].hasPrefix("___"), !["GRANT", "DEFINE", ");"].contains(words[0]) {
                fields.insert(Field(recordType: recordType, name: words[0], type: words[1...].joined(separator: " ")))
            }
        }
        return fields
    }()

    static func written(by record: FieldRecord) -> Set<Field> {
        let snapshot = RecordSnapshot(record)
        func fields(_ values: [String: WireValue], encrypted: Bool) -> [Field] {
            values.compactMap { name, value in
                let type: String? = switch value {
                case .absent: nil
                case .string: "STRING"
                case .int: "INT64"
                case .double: "DOUBLE"
                case .bytes: "BYTES"
                }
                return type.map { Field(recordType: snapshot.recordType, name: name, type: encrypted ? "ENCRYPTED \($0)" : $0) }
            }
        }
        return Set(fields(snapshot.plainFields, encrypted: false) + fields(snapshot.encryptedFields, encrypted: true))
    }

    @Test("The schema declares every field babylog writes, with the type and encryption it writes")
    func schemaCoversEveryField() {
        let written = Samples.records.reduce(into: Set<Field>()) { $0.formUnion(Self.written(by: $1)) }

        #expect(written.subtracting(Self.schema).sorted { $0.description < $1.description } == [])
    }

    @Test("The schema declares nothing babylog no longer writes")
    func schemaHasNoStaleFields() {
        let written = Samples.records.reduce(into: Set<Field>()) { $0.formUnion(Self.written(by: $1)) }
        let own = Self.schema.filter { RecordType(rawValue: $0.recordType) != nil }

        #expect(own.subtracting(written).sorted { $0.description < $1.description } == [])
    }

    @Test("The schema declares the record a Family is shared through")
    func schemaDeclaresTheShare() {
        #expect(Self.schema.contains(Field(recordType: "cloudkit.share", name: "cloudkit.title", type: "STRING")))
    }

    @Test("The samples the schema is checked against include every kind of Entry and every record type")
    func samplesAreComplete() {
        #expect(Set(Samples.entries.map(\.kind)) == Set(EntryKind.allCases))
        #expect(Set(Samples.records.map(\.ref.type)) == Set(RecordType.allCases))
    }
}
