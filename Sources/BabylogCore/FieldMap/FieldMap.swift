import Foundation

public struct FieldKey: RawRepresentable, Hashable, Codable, Sendable, CodingKeyRepresentable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }

    public var codingKey: any CodingKey { Name(stringValue: rawValue) }

    public init?<T: CodingKey>(codingKey: T) {
        self.rawValue = codingKey.stringValue
    }

    private struct Name: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}

public enum FieldValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case date(Date)
    case string(String)
    case data(Data)
}

public typealias FieldMap = [FieldKey: FieldValue]

extension FieldValue: Comparable {
    /// A total order used only to break merge ties the same way on every device.
    public static func < (lhs: FieldValue, rhs: FieldValue) -> Bool {
        switch (lhs, rhs) {
        case (.bool(let a), .bool(let b)): !a && b
        case (.int(let a), .int(let b)): a < b
        case (.double(let a), .double(let b)): a < b
        case (.date(let a), .date(let b)): a < b
        case (.string(let a), .string(let b)): a < b
        case (.data(let a), .data(let b)): a.lexicographicallyPrecedes(b)
        default: lhs.rank < rhs.rank
        }
    }

    private var rank: Int {
        switch self {
        case .null: 0
        case .bool: 1
        case .int: 2
        case .double: 3
        case .date: 4
        case .string: 5
        case .data: 6
        }
    }
}

extension FieldValue: Codable {
    private enum Tag: String, CodingKey {
        case null = "n"
        case bool = "b"
        case int = "i"
        case double = "d"
        case date = "t"
        case string = "s"
        case data = "x"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Tag.self)
        guard let tag = container.allKeys.first else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "FieldValue has no tag"))
        }
        switch tag {
        case .null: self = .null
        case .bool: self = .bool(try container.decode(Bool.self, forKey: tag))
        case .int: self = .int(try container.decode(Int.self, forKey: tag))
        case .double: self = .double(try container.decode(Double.self, forKey: tag))
        case .date: self = .date(try container.decode(Date.self, forKey: tag))
        case .string: self = .string(try container.decode(String.self, forKey: tag))
        case .data: self = .data(try container.decode(Data.self, forKey: tag))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Tag.self)
        switch self {
        case .null: try container.encode(true, forKey: .null)
        case .bool(let value): try container.encode(value, forKey: .bool)
        case .int(let value): try container.encode(value, forKey: .int)
        case .double(let value): try container.encode(value, forKey: .double)
        case .date(let value): try container.encode(value, forKey: .date)
        case .string(let value): try container.encode(value, forKey: .string)
        case .data(let value): try container.encode(value, forKey: .data)
        }
    }
}

public enum RecordType: String, Hashable, Codable, Sendable, CaseIterable {
    case family = "Family"
    case member = "Member"
    case baby = "Baby"
    case entry = "Entry"
    case customCategory = "CustomCategory"
    case medication = "Medication"
    case defaultDose = "DefaultDose"
    case pendingRole = "PendingRole"
    case editChange = "EditChange"
    case goal = "Goal"

    public var encryptedKeys: Set<FieldKey> {
        switch self {
        case .entry: [.notes]
        case .baby: [.name, .birthDate, .encryptedAvatar, .encryptedEmojiColor, .encryptedBirthTime]
        case .medication, .goal: [.name]
        case .editChange: [.encryptedDiffs]
        case .family, .member, .customCategory, .defaultDose, .pendingRole: []
        }
    }
}

public struct RecordRef: Hashable, Codable, Sendable {
    public var familyID: FamilyID
    public var type: RecordType
    public var id: String

    public init(familyID: FamilyID, type: RecordType, id: String) {
        self.familyID = familyID
        self.type = type
        self.id = id
    }
}

public enum FieldMapError: Error, Equatable {
    case missing(FieldKey)
    case wrongType(FieldKey)
    case invalid(FieldKey)
}

public protocol FieldMapConvertible: Sendable {
    static var recordType: RecordType { get }
    var recordID: String { get }
    var fields: FieldMap { get }
    init(recordID: String, familyID: FamilyID, fields: FieldMap) throws
}
