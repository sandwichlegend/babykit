import Foundation

struct FieldWriter {
    private(set) var fields: FieldMap = [:]

    mutating func set(_ key: FieldKey, _ value: String?) {
        fields[key] = value.map(FieldValue.string) ?? .null
    }

    mutating func set(_ key: FieldKey, _ value: Date?) {
        fields[key] = value.map(FieldValue.date) ?? .null
    }

    mutating func set(_ key: FieldKey, _ value: Int?) {
        fields[key] = value.map(FieldValue.int) ?? .null
    }

    mutating func set(_ key: FieldKey, _ value: Double?) {
        fields[key] = value.map(FieldValue.double) ?? .null
    }

    mutating func set(_ key: FieldKey, _ value: Data?) {
        fields[key] = value.map(FieldValue.data) ?? .null
    }

    mutating func set(_ key: FieldKey, _ value: Bool) {
        fields[key] = .bool(value)
    }

    mutating func set(_ key: FieldKey, _ value: Duration?) {
        set(key, value?.timeInterval)
    }

    mutating func set(_ key: FieldKey, encoding value: some Encodable) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        fields[key] = .data(try! encoder.encode(value))
    }
}

struct FieldReader {
    let fields: FieldMap

    private func value(_ key: FieldKey) -> FieldValue? {
        switch fields[key] {
        case nil, .null: nil
        case let value?: value
        }
    }

    private func required<T>(_ key: FieldKey, _ optional: T?) throws -> T {
        guard let optional else { throw FieldMapError.missing(key) }
        return optional
    }

    func optionalString(_ key: FieldKey) throws -> String? {
        guard let value = value(key) else { return nil }
        guard case .string(let string) = value else { throw FieldMapError.wrongType(key) }
        return string
    }

    func string(_ key: FieldKey) throws -> String {
        try required(key, optionalString(key))
    }

    func optionalDate(_ key: FieldKey) throws -> Date? {
        guard let value = value(key) else { return nil }
        guard case .date(let date) = value else { throw FieldMapError.wrongType(key) }
        return date
    }

    func date(_ key: FieldKey) throws -> Date {
        try required(key, optionalDate(key))
    }

    func optionalData(_ key: FieldKey) throws -> Data? {
        guard let value = value(key) else { return nil }
        guard case .data(let data) = value else { throw FieldMapError.wrongType(key) }
        return data
    }

    func optionalInt(_ key: FieldKey) throws -> Int? {
        guard let value = value(key) else { return nil }
        guard case .int(let int) = value else { throw FieldMapError.wrongType(key) }
        return int
    }

    func optionalDouble(_ key: FieldKey) throws -> Double? {
        guard let value = value(key) else { return nil }
        switch value {
        case .double(let double): return double
        case .int(let int): return Double(int)
        default: throw FieldMapError.wrongType(key)
        }
    }

    func double(_ key: FieldKey) throws -> Double {
        try required(key, optionalDouble(key))
    }

    func bool(_ key: FieldKey) throws -> Bool {
        guard let value = value(key) else { throw FieldMapError.missing(key) }
        guard case .bool(let bool) = value else { throw FieldMapError.wrongType(key) }
        return bool
    }

    func optionalDuration(_ key: FieldKey) throws -> Duration? {
        try optionalDouble(key).map { .seconds($0) }
    }

    func optionalEnum<E: RawRepresentable>(_ key: FieldKey, _ type: E.Type = E.self) throws -> E? where E.RawValue == String {
        guard let raw = try optionalString(key) else { return nil }
        guard let value = E(rawValue: raw) else { throw FieldMapError.invalid(key) }
        return value
    }

    func `enum`<E: RawRepresentable>(_ key: FieldKey, _ type: E.Type = E.self) throws -> E where E.RawValue == String {
        try required(key, optionalEnum(key))
    }

    func decoding<T: Decodable>(_ key: FieldKey, _ type: T.Type = T.self) throws -> T {
        guard let value = value(key) else { throw FieldMapError.missing(key) }
        guard case .data(let data) = value else { throw FieldMapError.wrongType(key) }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw FieldMapError.invalid(key)
        }
    }
}
