import Foundation

public enum EditTarget: Hashable, Sendable {
    case entry(EntryID)
    case medication(MedicationID)
    case defaultDose(medicationID: MedicationID, babyID: BabyID)

    public var recordType: RecordType {
        switch self {
        case .entry: .entry
        case .medication: .medication
        case .defaultDose: .defaultDose
        }
    }

    /// The Medication whose Edit history shows this change, for a Medication or one of its Default doses.
    var medicationID: MedicationID? {
        switch self {
        case .entry: nil
        case .medication(let id), .defaultDose(let id, _): id
        }
    }
}

public struct EditFieldDiff: Hashable, Codable, Sendable {
    public let key: FieldKey
    public let before: FieldValue
    public let after: FieldValue

    public init(key: FieldKey, before: FieldValue, after: FieldValue) {
        self.key = key
        self.before = before
        self.after = after
    }
}

public struct EditChange: Hashable, Sendable, Identifiable {
    public let id: EditChangeID
    public let familyID: FamilyID
    public let target: EditTarget
    public let editedBy: MemberID
    /// The Member's name when they made the change, so it still names them after they leave the Family.
    public let editedByName: String?
    public let editedAt: Date
    public let diffs: [EditFieldDiff]
    public let undoOf: EditChangeID?

    public init(
        id: EditChangeID = EditChangeID(),
        familyID: FamilyID,
        target: EditTarget,
        editedBy: MemberID,
        editedByName: String?,
        editedAt: Date,
        diffs: [EditFieldDiff],
        undoOf: EditChangeID? = nil
    ) {
        self.id = id
        self.familyID = familyID
        self.target = target
        self.editedBy = editedBy
        self.editedByName = editedByName
        self.editedAt = editedAt
        self.diffs = diffs
        self.undoOf = undoOf
    }

    public var isUndo: Bool { undoOf != nil }
}

public enum EditHistoryError: Error, Equatable {
    /// A detail the change touched has changed again since, so undoing it would throw away the later edit.
    case changedSince
    /// The Entry is in the Trash. Restore it first.
    case targetInTrash
}
