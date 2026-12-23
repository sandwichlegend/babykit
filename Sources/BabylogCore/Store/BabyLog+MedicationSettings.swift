import Foundation

public struct MedicationList: Equatable, Sendable {
    public var current: [MedicationListItem]
    public var archived: [MedicationListItem]
}

public struct MedicationListItem: Equatable, Sendable, Identifiable {
    public let medication: Medication
    public let hasDoses: Bool

    public var id: MedicationID { medication.id }
    public var canDelete: Bool { !hasDoses }
    public var canArchive: Bool { hasDoses && !medication.isArchived }
}

/// A Medication being added or edited, with a Default dose row for each of the Family's Babies.
/// Saving writes only what changed since it was opened, so another Member's edits in the meantime stay.
public struct MedicationDraft: Equatable, Sendable {
    public enum UnitChoice: Hashable, Sendable {
        case listed(MedicationUnit)
        case other
    }

    public struct DefaultDoseRow: Equatable, Sendable, Identifiable {
        public enum Title: Equatable, Sendable {
            /// The Family has one Baby, so the row needs no name.
            case defaultDose
            case baby(String)
        }

        public let babyID: BabyID
        public let title: Title
        public var amount: Double?
        let openedAmount: Double?

        public var id: BabyID { babyID }
    }

    public let medicationID: MedicationID?
    public let isUnitLocked: Bool
    public var name: String
    public var unitChoice: UnitChoice
    public var otherUnit: String
    /// `nil` shows the unit's glyph.
    public var symbol: String?
    public var defaultDoses: [DefaultDoseRow]
    let openedName: String
    let openedUnit: MedicationUnit?
    let openedSymbol: String?

    /// The chosen unit, or `nil` while Other has no text.
    public var unit: MedicationUnit? {
        switch unitChoice {
        case .listed(let unit): unit
        case .other: otherUnit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .other(otherUnit).normalized
        }
    }

    public var hasInvalidDefaultDose: Bool {
        defaultDoses.contains { $0.amount.map { !($0 > 0) } ?? false }
    }

    public var canSave: Bool {
        !trimmedName.isEmpty && unit != nil && !hasInvalidDefaultDose
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension BabyLog {
    public func medicationList(in familyID: FamilyID) throws -> MedicationList {
        let items = try medications(in: familyID, includeArchived: true).map {
            MedicationListItem(medication: $0, hasDoses: try hasDoses(of: $0.id, in: familyID))
        }
        return MedicationList(current: items.filter { !$0.medication.isArchived }, archived: items.filter(\.medication.isArchived))
    }

    public func medicationDraft(editing medicationID: MedicationID? = nil, in familyID: FamilyID) throws -> MedicationDraft {
        let medication = try medicationID.flatMap(medication)
        let babies = try babies(in: familyID)
        let unit = medication?.unit ?? .milliliters
        let otherUnit = if case .other(let name) = unit { name } else { "" }
        return MedicationDraft(
            medicationID: medication?.id,
            isUnitLocked: try medication.map { try hasDoses(of: $0.id, in: familyID) } ?? false,
            name: medication?.name ?? "",
            unitChoice: unit == .other(otherUnit) ? .other : .listed(unit),
            otherUnit: otherUnit,
            symbol: medication?.symbol,
            defaultDoses: try babies.map { baby in
                let amount = try medication.flatMap { try defaultDose(of: $0.id, for: baby.id) }
                return MedicationDraft.DefaultDoseRow(
                    babyID: baby.id,
                    title: babies.count == 1 ? .defaultDose : .baby(baby.name),
                    amount: amount,
                    openedAmount: amount
                )
            },
            openedName: medication?.name ?? "",
            openedUnit: medication?.unit,
            openedSymbol: medication?.symbol
        )
    }

    /// Creates the draft's Medication, or writes only what the draft changed.
    @discardableResult
    public func save(_ draft: MedicationDraft, in familyID: FamilyID) throws -> Medication {
        guard let unit = draft.unit else { preconditionFailure("Save a Medication draft only when canSave") }
        return try transaction {
            let medication = if let id = draft.medicationID {
                try updateMedication(id) {
                    if draft.trimmedName != draft.openedName { $0.name = draft.trimmedName }
                    if unit != draft.openedUnit { $0.unit = unit }
                    if draft.symbol != draft.openedSymbol { $0.symbol = draft.symbol }
                }
            } else {
                try createMedication(in: familyID, name: draft.name, unit: unit, symbol: draft.symbol)
            }
            for row in draft.defaultDoses where row.amount != row.openedAmount {
                try setDefaultDose(row.amount, of: medication.id, for: row.babyID)
            }
            return medication
        }
    }
}
