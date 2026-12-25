import Foundation

/// The units a Member reads and enters values in. Values are always stored in metric.
public enum UnitSystem: String, Hashable, Sendable, CaseIterable, Codable {
    case metric
    case imperial

    /// The system a Member starts with before choosing one.
    public init(locale: Locale) {
        self = locale.measurementSystem == .us ? .imperial : .metric
    }

    public var volume: DisplayUnit {
        switch self {
        case .metric: .milliliters
        case .imperial: .fluidOunces
        }
    }

    public func entryFormat(for kind: MeasurementKind) -> MeasurementEntryFormat {
        switch (self, kind) {
        case (.metric, .weight): .single(.kilograms)
        case (.imperial, .weight): .poundsOunces
        case (.metric, .height), (.metric, .headCircumference): .single(.centimeters)
        case (.imperial, .height), (.imperial, .headCircumference): .single(.inches)
        }
    }

    public func chartUnit(for kind: MeasurementKind) -> DisplayUnit {
        switch entryFormat(for: kind) {
        case .single(let unit): unit
        case .poundsOunces: .pounds
        }
    }
}

public enum MeasurementEntryFormat: Hashable, Sendable {
    case single(DisplayUnit)
    /// Whole pounds plus ounces, the way baby scales read in imperial.
    case poundsOunces
}

/// A unit values are shown in. Each converts to and from the metric unit its quantity is stored in:
/// kilograms for weight, centimeters for lengths, milliliters for volumes.
public enum DisplayUnit: String, Hashable, Sendable, CaseIterable, Codable {
    case kilograms
    case pounds
    case centimeters
    case inches
    case milliliters
    case fluidOunces

    var metricPerUnit: Double {
        switch self {
        case .kilograms, .centimeters, .milliliters: 1
        case .pounds: PoundsOunces.kilogramsPerPound
        case .inches: 2.54
        case .fluidOunces: 29.5735295625
        }
    }

    /// The precision values are shown and entered with.
    public var fractionDigits: Int {
        switch self {
        case .kilograms: 3
        case .pounds, .inches, .centimeters, .fluidOunces: 2
        case .milliliters: 0
        }
    }

    /// A stored metric value in this unit, rounded to the precision it is shown with.
    public func value(fromMetric metric: Double) -> Double {
        (metric / metricPerUnit).rounded(toFractionDigits: fractionDigits)
    }

    /// A value entered in this unit, converted to metric for storage without rounding.
    public func metric(from value: Double) -> Double {
        value * metricPerUnit
    }
}

public struct PoundsOunces: Hashable, Sendable {
    static let kilogramsPerPound = 0.45359237
    static let ouncesPerPound = 16.0
    public static let ounceFractionDigits = 2

    public var pounds: Int
    public var ounces: Double

    public init(pounds: Int, ounces: Double) {
        self.pounds = pounds
        self.ounces = ounces
    }

    /// A stored weight as pounds and ounces. Ounces are rounded to a hundredth before they carry into pounds,
    /// so a weight entered as 6 lb 13 oz reads back as 6 lb 13 oz, never 6 lb 12.99999 oz.
    public init(kilograms: Double) {
        let ounces = (kilograms / Self.kilogramsPerPound * Self.ouncesPerPound).rounded(toFractionDigits: Self.ounceFractionDigits)
        let pounds = (ounces / Self.ouncesPerPound).rounded(.down)
        self.init(pounds: Int(pounds), ounces: (ounces - pounds * Self.ouncesPerPound).rounded(toFractionDigits: Self.ounceFractionDigits))
    }

    public var kilograms: Double {
        (Double(pounds) + ounces / Self.ouncesPerPound) * Self.kilogramsPerPound
    }
}

extension Volume {
    public init(_ value: Double, _ unit: DisplayUnit) {
        self.init(milliliters: unit.metric(from: value))
    }

    public func value(in unit: DisplayUnit) -> Double {
        unit.value(fromMetric: milliliters)
    }
}

extension Double {
    func rounded(toFractionDigits digits: Int) -> Double {
        let scale = pow(10, Double(digits))
        return (self * scale).rounded() / scale
    }
}

/// Each Member's units on this device. Kept out of the store so it never syncs and never changes another Member's units.
public struct UnitPreferences: @unchecked Sendable {
    private let defaults: UserDefaults
    private let locale: Locale

    public init(defaults: UserDefaults, locale: Locale = .current) {
        self.defaults = defaults
        self.locale = locale
    }

    public func unitSystem(for member: MemberID) -> UnitSystem {
        defaults.string(forKey: key(member)).flatMap(UnitSystem.init(rawValue:)) ?? UnitSystem(locale: locale)
    }

    public func setUnitSystem(_ system: UnitSystem, for member: MemberID) {
        defaults.set(system.rawValue, forKey: key(member))
    }

    public func copy(from source: MemberID, to destination: MemberID) {
        guard source != destination else { return }
        let destinationKey = key(destination)
        guard defaults.object(forKey: destinationKey) == nil, let value = defaults.object(forKey: key(source)) else { return }
        defaults.set(value, forKey: destinationKey)
    }

    private func key(_ member: MemberID) -> String {
        "unitSystem.\(member.rawValue)"
    }
}
