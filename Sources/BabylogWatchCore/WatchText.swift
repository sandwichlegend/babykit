import BabylogCore
import Foundation

/// The short English lines the Watch shows and Siri speaks for an Entry.
enum WatchText {
    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }

    static func dose(_ amount: Double, _ unit: MedicationUnit) -> String {
        "\(number(amount)) \(medicationUnit(unit))"
    }

    static func medicationUnit(_ unit: MedicationUnit) -> String {
        switch unit {
        case .milliliters: "mL"
        case .milligrams: "mg"
        case .drops: "drops"
        case .tablets: "tablets"
        case .sachets: "sachets"
        case .puffs: "puffs"
        case .sprays: "sprays"
        case .units: "units"
        case .other(let name): name
        }
    }

    static func volume(milliliters: Double, units: UnitSystem) -> String {
        switch units.volume {
        case .fluidOunces: "\(number(Volume(milliliters: milliliters).value(in: .fluidOunces))) fl oz"
        default: "\(number(Volume(milliliters: milliliters).value(in: .milliliters))) mL"
        }
    }

    static func bottle(milliliters: Double, contents: BottleContents?, units: UnitSystem) -> String {
        [volume(milliliters: milliliters, units: units), contents.map(bottleContents)].compactMap(\.self).joined(separator: " · ")
    }

    static func bottleContents(_ contents: BottleContents) -> String {
        switch contents {
        case .breastMilk: "Breast milk"
        case .formula: "Formula"
        case .mixed: "Mixed"
        }
    }

    static func diaper(_ contents: DiaperContents) -> String {
        switch contents {
        case .wet: "Wet"
        case .dirty: "Dirty"
        case .both: "Mixed"
        }
    }

    static func side(_ breast: Breast) -> String {
        switch breast {
        case .left: "Left"
        case .right: "Right"
        }
    }

    static func side(_ breast: PumpingBreast) -> String {
        switch breast {
        case .left: "Left"
        case .right: "Right"
        case .both: "Both"
        }
    }

    static func measurement(_ measurement: BabyMeasurement, units: UnitSystem) -> String {
        let name =
            switch measurement.kind {
            case .weight: "Weight"
            case .height: "Height"
            case .headCircumference: "Head"
            }
        let value: String
        switch units.entryFormat(for: measurement.kind) {
        case .poundsOunces:
            let weight = PoundsOunces(kilograms: measurement.value)
            value = "\(weight.pounds) lb \(number(weight.ounces)) oz"
        case .single(let unit):
            value = "\(number(unit.value(fromMetric: measurement.value))) \(unitSymbol(unit))"
        }
        return "\(name) \(value)"
    }

    static func unitSymbol(_ unit: DisplayUnit) -> String {
        switch unit {
        case .kilograms: "kg"
        case .pounds: "lb"
        case .centimeters: "cm"
        case .inches: "in"
        case .milliliters: "mL"
        case .fluidOunces: "fl oz"
        }
    }

    /// One line for an Entry, such as "Wet diaper" or "Bottle · 120 mL · Formula".
    static func summary(
        of payload: EntryPayload,
        notes: String,
        categoryName: String?,
        medication: (name: String, unit: MedicationUnit)?,
        units: UnitSystem
    ) -> String {
        switch payload {
        case .diaper(let change):
            return "\(diaper(change.contents)) diaper"
        case .breastfeed(let breastfeed):
            return (["Breastfeed"] + breastfeed.timing.breasts.suffix(1).map(side)).joined(separator: " · ")
        case .bottle(let bottle):
            return (["Bottle"] + [bottle.amount.map { volume(milliliters: $0.milliliters, units: units) }, bottle.contents.map(bottleContents)].compactMap(\.self))
                .joined(separator: " · ")
        case .pumping(let pumping):
            return (["Pumping"] + pumping.timing.breasts.suffix(1).map(side)).joined(separator: " · ")
        case .sleep:
            return "Sleep"
        case .measurement(let measurement):
            return self.measurement(measurement, units: units)
        case .custom(let custom):
            let name = categoryName ?? "Custom"
            return custom.value.map { "\(name) · \(number($0))" } ?? name
        case .dose(let dose):
            let name = medication?.name ?? "Dose"
            guard let amount = dose.amount, let unit = medication?.unit else { return name }
            return "\(name) · \(self.dose(amount, unit))"
        case .note:
            return notes.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// What was logged, without naming its kind or length, for a row that already shows the kind's icon.
    static func detail(
        of payload: EntryPayload,
        notes: String,
        categoryName: String?,
        medication: (name: String, unit: MedicationUnit)?,
        units: UnitSystem
    ) -> String {
        switch payload {
        case .diaper(let change):
            diaper(change.contents)
        case .breastfeed(let breastfeed):
            Set(breastfeed.timing.breasts).count > 1 ? side(PumpingBreast.both) : breastfeed.timing.breasts.last.map(side) ?? ""
        case .bottle(let bottle):
            bottle.amount.map { volume(milliliters: $0.milliliters, units: units) } ?? bottle.contents.map(bottleContents) ?? "Bottle"
        case .pumping(let pumping):
            if pumping.amounts.isEmpty {
                Set(pumping.timing.breasts).count > 1 ? side(PumpingBreast.both) : pumping.timing.breasts.last.map(side) ?? ""
            } else {
                volume(milliliters: pumping.amounts.values.reduce(0) { $0 + $1.milliliters }, units: units)
            }
        case .sleep:
            ""
        case .note:
            notes.contains { !$0.isWhitespace } ? summary(of: payload, notes: notes, categoryName: nil, medication: nil, units: units) : "Note"
        case .measurement, .custom, .dose:
            summary(of: payload, notes: notes, categoryName: categoryName, medication: medication, units: units)
        }
    }

    static func ago(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval / 60))
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes) minute\(minutes == 1 ? "" : "s") ago" }
        let hours = minutes / 60
        let rest = minutes % 60
        let hourText = "\(hours) hour\(hours == 1 ? "" : "s")"
        return rest == 0 ? "\(hourText) ago" : "\(hourText) \(rest) minute\(rest == 1 ? "" : "s") ago"
    }
}
