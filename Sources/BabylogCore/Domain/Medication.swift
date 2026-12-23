import Foundation

public enum MedicationUnit: Hashable, Sendable {
    case milliliters
    case milligrams
    case drops
    case tablets
    case sachets
    case puffs
    case sprays
    case units
    case other(String)

    public static let listed: [MedicationUnit] = [.milliliters, .milligrams, .drops, .tablets, .sachets, .puffs, .sprays, .units]
}

extension MedicationUnit: RawRepresentable {
    private static let otherPrefix = "other:"

    public init?(rawValue: String) {
        if rawValue.hasPrefix(Self.otherPrefix) {
            self = .other(String(rawValue.dropFirst(Self.otherPrefix.count)))
        } else if let unit = Self.listed.first(where: { $0.rawValue == rawValue }) {
            self = unit
        } else {
            return nil
        }
    }

    public var rawValue: String {
        switch self {
        case .milliliters: "milliliters"
        case .milligrams: "milligrams"
        case .drops: "drops"
        case .tablets: "tablets"
        case .sachets: "sachets"
        case .puffs: "puffs"
        case .sprays: "sprays"
        case .units: "units"
        case .other(let name): Self.otherPrefix + name
        }
    }
}

public struct Medication: Hashable, Sendable, Identifiable {
    public let id: MedicationID
    public let familyID: FamilyID
    public var name: String
    public var unit: MedicationUnit
    /// The SF Symbol a Member picked. `nil` shows the unit's glyph.
    public var symbol: String?
    public var archivedAt: Date?

    public init(
        id: MedicationID = MedicationID(),
        familyID: FamilyID,
        name: String,
        unit: MedicationUnit,
        symbol: String? = nil,
        archivedAt: Date? = nil
    ) {
        self.id = id
        self.familyID = familyID
        self.name = name
        self.unit = unit
        self.symbol = symbol
        self.archivedAt = archivedAt
    }

    public var isArchived: Bool { archivedAt != nil }
}

public struct DefaultDose: Hashable, Sendable {
    public let medicationID: MedicationID
    public let babyID: BabyID
    public var amount: Double

    public init(medicationID: MedicationID, babyID: BabyID, amount: Double) {
        self.medicationID = medicationID
        self.babyID = babyID
        self.amount = amount
    }

    static func recordID(of medicationID: MedicationID, for babyID: BabyID) -> String {
        "\(medicationID.rawValue).\(babyID.rawValue)"
    }
}

/// The Dose editor's offer to set the Baby's Default dose of a Medication.
public enum DefaultDoseBanner: Hashable, Sendable {
    /// "Set a Default dose for Lily": the Baby has none and no amount is typed.
    case setDefault(babyName: String)
    /// "Save 2.5 mL as Lily's Default dose": the typed amount isn't the Baby's Default dose.
    case saveAsDefault(amount: Double, unit: MedicationUnit, babyName: String)

    /// `nil` when the typed amount is the Default dose, or nothing is typed and the Baby has a Default dose.
    /// An amount of zero or less counts as nothing typed.
    public init?(typed amount: Double?, defaultDose: Double?, unit: MedicationUnit, babyName: String) {
        switch (amount.flatMap { $0 > 0 ? $0 : nil }, defaultDose) {
        case (let typed?, let current) where typed != current: self = .saveAsDefault(amount: typed, unit: unit, babyName: babyName)
        case (nil, nil): self = .setDefault(babyName: babyName)
        default: return nil
        }
    }
}
