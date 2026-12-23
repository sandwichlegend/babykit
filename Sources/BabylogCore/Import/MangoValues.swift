import Foundation

enum MangoValue {
    static func time(_ text: String) -> Date? {
        let iso = text.replacingOccurrences(of: " ", with: "T", options: [], range: text.range(of: " "))
        for style in [Date.ISO8601FormatStyle(includingFractionalSeconds: true), Date.ISO8601FormatStyle()] {
            if let date = try? style.parse(iso) { return date }
        }
        return nil
    }

    /// `4m 14s`, `1h 5m 3s`, `0s`, `1 hr 5 min`, or `1:05:03`.
    static func duration(_ text: String) -> TimeInterval? {
        let text = text.lowercased()
        if text.contains(":") {
            let parts = text.split(separator: ":").map { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard (2...3).contains(parts.count), parts.allSatisfy({ $0 != nil }) else { return nil }
            return parts.reduce(0) { $0 * 60 + $1! }
        }
        return sum(text, units: [
            "h": 3600, "hr": 3600, "hrs": 3600, "hour": 3600, "hours": 3600,
            "m": 60, "min": 60, "mins": 60, "minute": 60, "minutes": 60,
            "s": 1, "sec": 1, "secs": 1, "second": 1, "seconds": 1,
        ], bare: nil)
    }

    /// Kilograms from `6 lbs 13 oz`, `7.5 lb`, `3.1 kg`, or `3100 g`.
    static func mass(_ text: String) -> Double? {
        sum(text.lowercased(), units: [
            "lb": 0.45359237, "lbs": 0.45359237, "pound": 0.45359237, "pounds": 0.45359237,
            "oz": 0.028349523125, "ounce": 0.028349523125, "ounces": 0.028349523125,
            "kg": 1, "kgs": 1, "g": 0.001,
        ], bare: nil)
    }

    /// Centimeters from `19.75 in`, `50 cm`, or `500 mm`.
    static func length(_ text: String) -> Double? {
        sum(text.lowercased().replacingOccurrences(of: "\"", with: " in"), units: [
            "in": 2.54, "inch": 2.54, "inches": 2.54, "cm": 1, "mm": 0.1,
        ], bare: nil)
    }

    /// Milliliters from `4 oz`, `4 fl oz`, `120 ml`, or `120 mL`. A plain number is read as milliliters.
    static func volume(_ text: String) -> Double? {
        sum(text.lowercased().replacingOccurrences(of: "fl oz", with: "oz"), units: [
            "oz": 29.5735295625, "ml": 1, "l": 1000,
        ], bare: 1)
    }

    /// Degrees Celsius from `37.2 °C`, `99.1 °F`, `99.1F`, or a plain number, read as Fahrenheit above 50.
    static func temperature(_ text: String) -> Double? {
        let text = text.lowercased().replacingOccurrences(of: "°", with: "")
        guard let value = number(in: text) else { return nil }
        if text.contains("f") || (!text.contains("c") && value > 50) { return (value - 32) * 5 / 9 }
        return value
    }

    static func amount(_ text: String) -> (value: Double, unit: String?)? {
        guard let value = number(in: text) else { return nil }
        let unit = text.drop { $0.isNumber || $0 == "." || $0 == "," || $0.isWhitespace }.trimmingCharacters(in: .whitespaces)
        return (value, unit.isEmpty ? nil : unit)
    }

    static func medicationUnit(_ text: String) -> MedicationUnit {
        medicationUnits[text.lowercased()] ?? .other(text)
    }

    private static let medicationUnits: [String: MedicationUnit] = [
        "ml": .milliliters, "milliliter": .milliliters, "milliliters": .milliliters, "millilitre": .milliliters, "millilitres": .milliliters,
        "mg": .milligrams, "milligram": .milligrams, "milligrams": .milligrams,
        "drop": .drops, "drops": .drops,
        "tablet": .tablets, "tablets": .tablets, "tab": .tablets, "tabs": .tablets,
        "sachet": .sachets, "sachets": .sachets,
        "puff": .puffs, "puffs": .puffs,
        "spray": .sprays, "sprays": .sprays,
        "unit": .units, "units": .units, "iu": .units,
    ]

    private static func number(in text: String) -> Double? {
        let digits = text.prefix { $0.isNumber || $0 == "." || $0 == "," || $0.isWhitespace }
            .trimmingCharacters(in: .whitespaces)
        return Double(digits.contains(".") ? digits.replacingOccurrences(of: ",", with: "") : digits.replacingOccurrences(of: ",", with: "."))
    }

    private static func sum(_ text: String, units: [String: Double], bare: Double?) -> Double? {
        let scanner = Scanner(string: text.replacingOccurrences(of: ",", with: "."))
        scanner.charactersToBeSkipped = .whitespaces
        var total = 0.0
        var found = false
        while !scanner.isAtEnd {
            guard let value = scanner.scanDouble() else { return nil }
            let unit = scanner.scanCharacters(from: .letters)
            guard let factor = unit.map({ units[$0] }) ?? bare else { return nil }
            total += value * factor
            found = true
        }
        return found && total.isFinite ? total : nil
    }
}
