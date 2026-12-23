import Foundation

extension BabyLog {
    nonisolated public static let editHistoryRetention: Duration = .seconds(30 * 24 * 60 * 60)

    public func editChange(_ id: EditChangeID, in familyID: FamilyID) throws -> EditChange? {
        try value(EditChange.ref(id, in: familyID))
    }

    /// An Entry's changes from the last 30 days, newest first.
    public func editHistory(for entryID: EntryID) throws -> [EditChange] {
        try recentEditChanges(in: nil).filter { $0.target == .entry(entryID) }
    }

    /// A Medication's changes from the last 30 days, its Default doses' included, newest first.
    public func editHistory(for medicationID: MedicationID) throws -> [EditChange] {
        try recentEditChanges(in: nil).filter { $0.target.medicationID == medicationID }
    }

    /// Every change in the Family from the last 30 days, newest first. Changes to an Entry in the Trash
    /// are left out until it's restored.
    public func editHistory(in familyID: FamilyID) throws -> [EditChange] {
        let changes = try recentEditChanges(in: familyID)
        let entryIDs = changes.compactMap { if case .entry(let id) = $0.target { id.rawValue } else { nil } }
        let family = familyID.rawValue
        let shown = Set(try entries(matching: #Predicate {
            $0.familyID == family && $0.deletedAt == nil && entryIDs.contains($0.recordID)
        }).map(\.id))
        return changes.filter { change in
            if case .entry(let id) = change.target { shown.contains(id) } else { true }
        }
    }

    /// Removes every change older than 30 days. Any device may run it, and running it twice is harmless.
    public func purgeEditHistory() throws {
        let cutoff = now - Self.editHistoryRetention.timeInterval
        let expired = try values(of: EditChange.self).filter { $0.editedAt <= cutoff }
        guard !expired.isEmpty else { return }
        try purge(expired.map(\.ref))
    }

    private func recentEditChanges(in familyID: FamilyID?) throws -> [EditChange] {
        let cutoff = now - Self.editHistoryRetention.timeInterval
        return try values(of: EditChange.self, in: familyID)
            .filter { $0.editedAt > cutoff }
            .sorted { ($0.editedAt, $0.id.rawValue) > ($1.editedAt, $1.id.rawValue) }
    }

    func editChanges(targeting matches: (EditTarget) -> Bool, in familyID: FamilyID? = nil) throws -> [EditChange] {
        try values(of: EditChange.self, in: familyID).filter { matches($0.target) }
    }

    func recordEdit(of target: EditTarget, from before: FieldMap, to after: FieldMap, in familyID: FamilyID) throws {
        let diffs = EditFieldDiff.diffs(from: before, to: after, tracking: target.recordType)
        guard !diffs.isEmpty else { return }
        try insertEditChange(target, diffs: diffs, undoOf: nil, in: familyID)
    }

    @discardableResult
    private func insertEditChange(_ target: EditTarget, diffs: [EditFieldDiff], undoOf: EditChangeID?, in familyID: FamilyID) throws -> EditChange {
        let change = EditChange(
            familyID: familyID,
            target: target,
            editedBy: currentMemberID,
            editedByName: try member(currentMemberID, in: familyID)?.displayName,
            editedAt: now,
            diffs: diffs,
            undoOf: undoOf
        )
        try insert(change, in: familyID)
        return change
    }
}

extension BabyLog {
    /// Puts back what a change replaced, leaving later edits to other details alone, and records the undo as a change of its own.
    /// Throws `EditHistoryError.changedSince`, changing nothing, when a detail the change touched has changed again since.
    @discardableResult
    public func undoEdit(_ changeID: EditChangeID, in familyID: FamilyID) throws -> EditChange {
        try transaction {
            guard let change = try editChange(changeID, in: familyID) else { throw StoreError.notFound(.editChange, id: changeID.rawValue) }
            guard try permissions(in: familyID).canUndo(change) else { throw PermissionError.notYoursToUndo }
            switch change.target {
            case .entry(let id): try undo(change, toEntry: id)
            case .medication(let id): try undo(change, toMedication: id)
            case .defaultDose(let medicationID, let babyID): try undo(change, toDefaultDoseOf: medicationID, for: babyID)
            }
            let reversed = change.diffs.map { EditFieldDiff(key: $0.key, before: $0.after, after: $0.before) }
            return try insertEditChange(change.target, diffs: reversed, undoOf: change.id, in: familyID)
        }
    }

    private func undo(_ change: EditChange, toEntry id: EntryID) throws {
        guard let ref = try entryRef(id), ref.familyID == change.familyID else { throw StoreError.notFound(.entry, id: id.rawValue) }
        try update(ref, as: Entry.self) { entry in
            guard entry.deletedAt == nil else { throw EditHistoryError.targetInTrash }
            guard !entry.payload.isRunning else { throw EditHistoryError.changedSince }
            var restored = try Entry(recordID: ref.id, familyID: ref.familyID, fields: try change.restoring(entry.fields))
            if let medicationID = restored.payload.medicationID {
                guard try medication(medicationID)?.familyID == ref.familyID else { throw EditHistoryError.changedSince }
            }
            do {
                try restored.payload.validateTimes(now: now)
            } catch {
                throw EditHistoryError.changedSince
            }
            restored.lastEditedBy = currentMemberID
            entry = restored
        }
    }

    private func undo(_ change: EditChange, toMedication id: MedicationID) throws {
        guard let medication = try medication(id), medication.familyID == change.familyID else {
            throw StoreError.notFound(.medication, id: id.rawValue)
        }
        let restored = try Medication(recordID: id.rawValue, familyID: medication.familyID, fields: try change.restoring(medication.fields)).normalized
        if restored.name != medication.name { try checkNameFree(restored) }
        if restored.unit != medication.unit, try hasDoses(of: id, in: medication.familyID) { throw MedicationError.unitLocked }
        try update(medication.ref) { (edited: inout Medication) in edited = restored }
    }

    private func undo(_ change: EditChange, toDefaultDoseOf medicationID: MedicationID, for babyID: BabyID) throws {
        guard try medication(medicationID)?.familyID == change.familyID else {
            throw StoreError.notFound(.medication, id: medicationID.rawValue)
        }
        let ref = DefaultDose.ref(of: medicationID, for: babyID, in: change.familyID)
        let current = try value(ref, as: DefaultDose.self)?.fields ?? [:]
        switch try change.restoring(current)[.amount] {
        case .double(let amount)?:
            if current.isEmpty {
                try insert(DefaultDose(medicationID: medicationID, babyID: babyID, amount: amount), in: change.familyID)
            } else {
                try update(ref) { (dose: inout DefaultDose) in dose.amount = amount }
            }
        default:
            try remove(ref)
        }
    }
}

extension EditChange {
    static func ref(_ id: EditChangeID, in familyID: FamilyID) -> RecordRef {
        RecordRef(familyID: familyID, type: .editChange, id: id.rawValue)
    }

    var ref: RecordRef { Self.ref(id, in: familyID) }

    /// `current` with every detail this change touched put back as it was before. Throws `EditHistoryError.changedSince`
    /// when any of those details no longer holds what this change left in it.
    func restoring(_ current: FieldMap) throws -> FieldMap {
        var restored = current
        for diff in diffs {
            guard (current[diff.key] ?? .null) == diff.after else { throw EditHistoryError.changedSince }
            restored[diff.key] = diff.before
        }
        return restored
    }
}

extension EditFieldDiff {
    /// Details that say who did what and when rather than what happened, so changing them isn't an edit.
    private static let untrackedEntryKeys: Set<FieldKey> = [
        .babyID, .kind, .loggedBy, .lastEditedBy, .isImported, .deletedAt, .deletedBy, .createdAt, .checkInDismissedFor,
    ]

    /// The details of `recordType` that changed from `before` to `after`, sorted by key. A missing detail and an empty one are the same.
    static func diffs(from before: FieldMap, to after: FieldMap, tracking recordType: RecordType) -> [EditFieldDiff] {
        let keys: Set<FieldKey> = switch recordType {
        case .entry: Set(before.keys).union(after.keys).subtracting(untrackedEntryKeys)
        case .medication: [.name, .unit, .symbol, .archivedAt]
        case .defaultDose: [.amount]
        case .family, .member, .baby, .customCategory, .pendingRole, .editChange, .goal: []
        }
        return keys.sorted { $0.rawValue < $1.rawValue }.compactMap { key in
            let old = before[key] ?? .null
            let new = after[key] ?? .null
            return old == new ? nil : EditFieldDiff(key: key, before: old, after: new)
        }
    }
}
