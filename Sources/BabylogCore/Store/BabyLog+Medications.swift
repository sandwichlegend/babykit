import Foundation

public enum MedicationError: Error, Equatable {
    /// The unit can't change once the Medication has a Dose, Trash included.
    case unitLocked
    /// Only a Medication with no Doses, Trash included, can be deleted.
    case hasDoses
    case archived
    /// A Default dose must be more than zero. Clear it with `nil` instead.
    case invalidDefaultDose
    /// Another Medication in the Family has this name, ignoring case and surrounding spaces.
    /// When that one is Archived, unarchive it instead of adding another.
    case nameTaken(existing: String, isArchived: Bool)
}

/// Why a Dose of a Medication given by name, as a Shortcut does, wasn't logged.
public enum NamedDoseError: Error, Equatable {
    case unknownMedication(name: String)
    /// More than one Medication that isn't Archived has the name, as when two phones each add it offline.
    case ambiguous(name: String)
    case archived(medication: String)
    case noDefaultDose(medication: String, baby: String)
    /// A given amount must be more than zero.
    case invalidAmount
}

extension BabyLog {
    @discardableResult
    public func createMedication(in familyID: FamilyID, name: String, unit: MedicationUnit, symbol: String? = nil) throws -> Medication {
        try transaction {
            guard try family(familyID) != nil else { throw StoreError.notFound(.family, id: familyID.rawValue) }
            let medication = Medication(familyID: familyID, name: name, unit: unit, symbol: symbol).normalized
            try checkNameFree(medication)
            try insert(medication, in: familyID)
            return medication
        }
    }

    /// The Family's Medications by name, Archived ones only when asked for.
    public func medications(in familyID: FamilyID, includeArchived: Bool = false) throws -> [Medication] {
        try values(of: Medication.self, in: familyID)
            .filter { includeArchived || !$0.isArchived }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// A Medication, Archived or not.
    public func medication(_ id: MedicationID) throws -> Medication? {
        try values(of: Medication.self).first { $0.id == id }
    }

    /// Edits a Medication. Throws `MedicationError.unitLocked` when the unit changes and the Medication has a Dose,
    /// and `MedicationError.nameTaken` when the new name is another Medication's.
    @discardableResult
    public func updateMedication(_ id: MedicationID, _ change: (inout Medication) throws -> Void) throws -> Medication {
        guard let medication = try medication(id) else { throw StoreError.notFound(.medication, id: id.rawValue) }
        return try transaction {
            let edited = try update(medication.ref) { (edited: inout Medication) in
                try change(&edited)
                edited = edited.normalized
                if edited.name != medication.name { try checkNameFree(edited) }
                if edited.unit != medication.unit, try hasDoses(of: id, in: medication.familyID) { throw MedicationError.unitLocked }
            }
            try recordEdit(of: .medication(id), from: medication.fields, to: edited.fields, in: medication.familyID)
            return edited
        }
    }

    private func medications(named name: String, in familyID: FamilyID) throws -> [Medication] {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return try medications(in: familyID, includeArchived: true).filter { $0.name.caseInsensitiveCompare(wanted) == .orderedSame }
    }

    func checkNameFree(_ medication: Medication) throws {
        guard let taken = try medications(named: medication.name, in: medication.familyID).first(where: { $0.id != medication.id }) else { return }
        throw MedicationError.nameTaken(existing: taken.name, isArchived: taken.isArchived)
    }

    public func archiveMedication(_ id: MedicationID) throws {
        let archivedAt = now
        try updateMedication(id) { if $0.archivedAt == nil { $0.archivedAt = archivedAt } }
    }

    public func unarchiveMedication(_ id: MedicationID) throws {
        try updateMedication(id) { $0.archivedAt = nil }
    }

    /// Removes a Medication and its Default doses for good. Throws `MedicationError.hasDoses` when it has any Dose.
    public func deleteMedication(_ id: MedicationID) throws {
        try transaction {
            guard let medication = try medication(id) else { throw StoreError.notFound(.medication, id: id.rawValue) }
            guard try !hasDoses(of: id, in: medication.familyID) else { throw MedicationError.hasDoses }
            for dose in try values(of: DefaultDose.self, in: medication.familyID) where dose.medicationID == id {
                try remove(DefaultDose.ref(of: id, for: dose.babyID, in: medication.familyID))
            }
            for change in try editChanges(targeting: { $0.medicationID == id }, in: medication.familyID) {
                try remove(change.ref)
            }
            try remove(medication.ref)
        }
    }

    /// Sets the amount a Baby usually gets of a Medication. `nil` clears it.
    /// Throws `MedicationError.invalidDefaultDose` for zero or less.
    public func setDefaultDose(_ amount: Double?, of medicationID: MedicationID, for babyID: BabyID) throws {
        if let amount, !(amount > 0) { throw MedicationError.invalidDefaultDose }
        try transaction {
            guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
            guard let medication = try medication(medicationID), medication.familyID == baby.familyID else {
                throw StoreError.notFound(.medication, id: medicationID.rawValue)
            }
            let ref = DefaultDose.ref(of: medicationID, for: babyID, in: baby.familyID)
            let previous = try value(ref, as: DefaultDose.self)
            switch (amount, previous) {
            case (nil, nil): return
            case (nil, _?): try remove(ref)
            case (let amount?, nil): try insert(DefaultDose(medicationID: medicationID, babyID: babyID, amount: amount), in: baby.familyID)
            case (let amount?, _?): try update(ref) { (dose: inout DefaultDose) in dose.amount = amount }
            }
            try recordEdit(
                of: .defaultDose(medicationID: medicationID, babyID: babyID),
                from: [.amount: previous.map { .double($0.amount) } ?? .null],
                to: [.amount: amount.map(FieldValue.double) ?? .null],
                in: baby.familyID
            )
        }
    }

    public func defaultDose(of medicationID: MedicationID, for babyID: BabyID) throws -> Double? {
        guard let baby = try baby(babyID) else { return nil }
        return try value(DefaultDose.ref(of: medicationID, for: babyID, in: baby.familyID), as: DefaultDose.self)?.amount
    }

    /// Logs a Dose. Throws `MedicationError.archived` for an Archived Medication.
    @discardableResult
    public func logDose(
        _ medicationID: MedicationID,
        for babyID: BabyID,
        amount: Double? = nil,
        at: Date? = nil,
        notes: String = ""
    ) throws -> Entry {
        try log(.dose(Dose(medicationID: medicationID, at: at ?? now, amount: amount)), for: babyID, notes: notes)
    }

    /// The Baby's latest Dose of a Medication outside the Trash. Its `loggedBy` is the Member who gave it.
    public func lastDose(of medicationID: MedicationID, for babyID: BabyID) throws -> Entry? {
        try entries(for: babyID, kind: .dose).first { $0.payload.medicationID == medicationID }
    }

    /// The Baby's most recent Dose of any Medication outside the Trash, Archived Medications included,
    /// because medicine already given still counts.
    public func latestDose(for babyID: BabyID) throws -> Entry? {
        try entries(for: babyID, kind: .dose).first
    }

    /// Logs a Dose of the Family's Medication called `name`, ignoring case: `amount`, or else the Baby's Default dose.
    /// One that isn't Archived wins over an Archived one of the same name. Never guesses a Medication or an amount,
    /// so it throws `NamedDoseError.ambiguous` when several live ones match, and `.noDefaultDose` when neither amount is there.
    @discardableResult
    public func logDose(named name: String, amount: Double?, for babyID: BabyID) throws -> (medication: Medication, entry: Entry) {
        guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = try medications(named: wanted, in: baby.familyID)
        let live = matches.filter { !$0.isArchived }
        guard live.count <= 1 else { throw NamedDoseError.ambiguous(name: wanted) }
        guard let medication = live.first ?? matches.first else { throw NamedDoseError.unknownMedication(name: wanted) }
        guard !medication.isArchived else { throw NamedDoseError.archived(medication: medication.name) }
        if let amount, !(amount > 0) { throw NamedDoseError.invalidAmount }
        guard let amount = try amount ?? defaultDose(of: medication.id, for: babyID) else {
            throw NamedDoseError.noDefaultDose(medication: medication.name, baby: baby.name)
        }
        return (medication, try logDose(medication.id, for: babyID, amount: amount))
    }

    func checkLoggable(_ medicationID: MedicationID, in familyID: FamilyID) throws {
        guard let medication = try medication(medicationID), medication.familyID == familyID else {
            throw StoreError.notFound(.medication, id: medicationID.rawValue)
        }
        guard !medication.isArchived else { throw MedicationError.archived }
    }

    public func hasDoses(of medicationID: MedicationID, in familyID: FamilyID) throws -> Bool {
        let family = familyID.rawValue
        let kind = EntryKind.dose.rawValue
        return try entries(matching: #Predicate { $0.familyID == family && $0.kind == kind })
            .contains { $0.payload.medicationID == medicationID }
    }
}

extension EntryPayload {
    /// The Medication a Dose gave. `nil` for any other kind.
    public var medicationID: MedicationID? {
        if case .dose(let dose) = self { dose.medicationID } else { nil }
    }
}

extension Medication {
    var ref: RecordRef { RecordRef(familyID: familyID, type: .medication, id: id.rawValue) }

    var normalized: Medication {
        var medication = self
        medication.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        medication.unit = unit.normalized
        medication.symbol = symbol.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        return medication
    }
}

extension MedicationUnit {
    var normalized: MedicationUnit {
        if case .other(let name) = self { .other(name.trimmingCharacters(in: .whitespacesAndNewlines)) } else { self }
    }
}

extension DefaultDose {
    static func ref(of medicationID: MedicationID, for babyID: BabyID, in familyID: FamilyID) -> RecordRef {
        RecordRef(familyID: familyID, type: .defaultDose, id: recordID(of: medicationID, for: babyID))
    }
}
