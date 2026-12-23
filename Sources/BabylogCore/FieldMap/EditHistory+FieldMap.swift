import Foundation

extension FieldKey {
    public static let targetKind: FieldKey = "targetKind"
    public static let targetID: FieldKey = "targetID"
    public static let targetSecondaryID: FieldKey = "targetSecondaryID"
    public static let editedBy: FieldKey = "editedBy"
    public static let editedByName: FieldKey = "editedByName"
    public static let editedAt: FieldKey = "editedAt"
    public static let plainDiffs: FieldKey = "plainDiffs"
    public static let encryptedDiffs: FieldKey = "encryptedDiffs"
    public static let undoOf: FieldKey = "undoOf"
}

extension EditChange: FieldMapConvertible {
    public static let recordType = RecordType.editChange

    public var recordID: String { id.rawValue }

    /// A diff of a detail its record encrypts, such as an Entry's notes or a Medication's name, travels encrypted too.
    public var fields: FieldMap {
        var writer = FieldWriter()
        writer.set(.targetKind, target.recordType.rawValue)
        switch target {
        case .entry(let id):
            writer.set(.targetID, id.rawValue)
            writer.set(.targetSecondaryID, nil as String?)
        case .medication(let id):
            writer.set(.targetID, id.rawValue)
            writer.set(.targetSecondaryID, nil as String?)
        case .defaultDose(let medicationID, let babyID):
            writer.set(.targetID, medicationID.rawValue)
            writer.set(.targetSecondaryID, babyID.rawValue)
        }
        writer.set(.editedBy, editedBy.rawValue)
        writer.set(.editedByName, editedByName)
        writer.set(.editedAt, editedAt)
        let encrypted = target.recordType.encryptedKeys
        let secret = diffs.filter { encrypted.contains($0.key) }
        let plain = diffs.filter { !encrypted.contains($0.key) }
        if plain.isEmpty { writer.set(.plainDiffs, nil as Data?) } else { writer.set(.plainDiffs, encoding: plain) }
        if secret.isEmpty { writer.set(.encryptedDiffs, nil as Data?) } else { writer.set(.encryptedDiffs, encoding: secret) }
        writer.set(.undoOf, undoOf?.rawValue)
        return writer.fields
    }

    public init(recordID: String, familyID: FamilyID, fields: FieldMap) throws {
        let reader = FieldReader(fields: fields)
        let targetID = try reader.string(.targetID)
        let target: EditTarget = switch try reader.enum(.targetKind, RecordType.self) {
        case .entry: .entry(EntryID(rawValue: targetID))
        case .medication: .medication(MedicationID(rawValue: targetID))
        case .defaultDose: .defaultDose(medicationID: MedicationID(rawValue: targetID), babyID: BabyID(rawValue: try reader.string(.targetSecondaryID)))
        case .family, .member, .baby, .customCategory, .pendingRole, .editChange, .goal: throw FieldMapError.invalid(.targetKind)
        }
        let plain: [EditFieldDiff] = try reader.optionalData(.plainDiffs) == nil ? [] : try reader.decoding(.plainDiffs)
        let secret: [EditFieldDiff] = try reader.optionalData(.encryptedDiffs) == nil ? [] : try reader.decoding(.encryptedDiffs)
        self.init(
            id: EditChangeID(rawValue: recordID),
            familyID: familyID,
            target: target,
            editedBy: MemberID(rawValue: try reader.string(.editedBy)),
            editedByName: try reader.optionalString(.editedByName),
            editedAt: try reader.date(.editedAt),
            diffs: (plain + secret).sorted { $0.key.rawValue < $1.key.rawValue },
            undoOf: try reader.optionalString(.undoOf).map(EditChangeID.init(rawValue:))
        )
    }
}
