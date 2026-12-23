import BabylogCore
import Foundation

extension DisplayUnit {
    var symbol: String {
        switch self {
        case .kilograms: String(localized: "kg", comment: "Unit symbol for kilograms")
        case .pounds: String(localized: "lb", comment: "Unit symbol for pounds")
        case .centimeters: String(localized: "cm", comment: "Unit symbol for centimeters")
        case .inches: String(localized: "in", comment: "Unit symbol for inches")
        case .milliliters: String(localized: "ml", comment: "Unit symbol for milliliters")
        case .fluidOunces: String(localized: "fl oz", comment: "Unit symbol for US fluid ounces")
        }
    }

    func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...fractionDigits)))
    }

    func formatted(metric: Double) -> String {
        String(localized: "\(number(value(fromMetric: metric))) \(symbol)", comment: "A value and its unit symbol")
    }
}

extension PoundsOunces {
    var formatted: String {
        let ounces = ounces.formatted(.number.precision(.fractionLength(0...Self.ounceFractionDigits)))
        return String(localized: "\(pounds) lb \(ounces) oz", comment: "A weight in pounds and ounces")
    }
}

extension UnitSystem {
    var title: LocalizedStringResource {
        switch self {
        case .metric: "Metric"
        case .imperial: "Imperial"
        }
    }

    func formatted(_ volume: Volume) -> String {
        self.volume.formatted(metric: volume.milliliters)
    }

    func formatted(_ measurement: BabyMeasurement) -> String {
        switch entryFormat(for: measurement.kind) {
        case .single(let unit): unit.formatted(metric: measurement.value)
        case .poundsOunces: PoundsOunces(kilograms: measurement.value).formatted
        }
    }
}

extension MeasurementKind {
    var title: LocalizedStringResource {
        switch self {
        case .weight: "Weight"
        case .height: "Height"
        case .headCircumference: "Head circumference"
        }
    }

    var shortTitle: LocalizedStringResource {
        switch self {
        case .weight: "Weight"
        case .height: "Height"
        case .headCircumference: "Head"
        }
    }
}

extension Percentile {
    var formatted: String {
        let value = value
        if value < 1 { return String(localized: "Below the 1st percentile") }
        if value > 99 { return String(localized: "Above the 99th percentile") }
        let ordinal = NumberFormatter.localizedString(from: NSNumber(value: Int(value.rounded())), number: .ordinal)
        return String(localized: "\(ordinal) percentile", comment: "A growth Percentile, such as 45th percentile")
    }
}

extension BabyAge {
    var formatted: String {
        switch self {
        case .beforeStart: String(localized: "Before the due date")
        case .newborn: String(localized: "Newborn")
        case .weeksAndDays, .monthsAndDays, .yearsAndMonths: formattedComponents() ?? ""
        }
    }
}
