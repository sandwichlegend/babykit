import BabylogCore
import Foundation
import Testing

@Suite("Units")
struct UnitsTests {
    @Test("A weight entered as 6 lb 13 oz reads back as 6 lb 13 oz")
    func poundsOuncesRoundTrip() {
        let stored = PoundsOunces(pounds: 6, ounces: 13).kilograms

        #expect(abs(stored - 3.0901) < 0.0001)
        #expect(PoundsOunces(kilograms: stored) == PoundsOunces(pounds: 6, ounces: 13))
    }

    @Test("Every weight entered in pounds and hundredths of an ounce reads back unchanged", arguments: 0...20)
    func everyPoundsOuncesRoundTrips(pounds: Int) {
        for hundredths in 0..<1600 {
            let entered = PoundsOunces(pounds: pounds, ounces: Double(hundredths) / 100)
            #expect(PoundsOunces(kilograms: entered.kilograms) == entered)
        }
    }

    @Test("A metric weight reads in pounds and ounces, carrying a rounded 16 oz into the pounds")
    func kilogramsToPoundsOunces() {
        #expect(PoundsOunces(kilograms: 3.5) == PoundsOunces(pounds: 7, ounces: 11.46))
        #expect(PoundsOunces(kilograms: 3.6287) == PoundsOunces(pounds: 8, ounces: 0))
        #expect(PoundsOunces(kilograms: 3.4) == PoundsOunces(pounds: 7, ounces: 7.93))
        #expect(PoundsOunces(kilograms: 0) == PoundsOunces(pounds: 0, ounces: 0))
    }

    @Test("Lengths convert between centimeters and inches both ways")
    func lengths() {
        #expect(DisplayUnit.inches.value(fromMetric: 50) == 19.69)
        #expect(abs(DisplayUnit.inches.metric(from: 20) - 50.8) < 1e-9)
        #expect(DisplayUnit.centimeters.value(fromMetric: 52.07) == 52.07)
        #expect(DisplayUnit.centimeters.value(fromMetric: 52.074) == 52.07)
        for hundredths in stride(from: 1000, through: 4000, by: 7) {
            let inches = Double(hundredths) / 100
            #expect(DisplayUnit.inches.value(fromMetric: DisplayUnit.inches.metric(from: inches)) == inches)
        }
        for hundredths in stride(from: 3000, through: 10000, by: 7) {
            let centimeters = Double(hundredths) / 100
            #expect(DisplayUnit.centimeters.value(fromMetric: DisplayUnit.centimeters.metric(from: centimeters)) == centimeters)
        }
    }

    @Test("Volumes convert between milliliters and fluid ounces both ways")
    func volumes() {
        #expect(Volume(milliliters: 120).value(in: .fluidOunces) == 4.06)
        #expect(abs(Volume(4, .fluidOunces).milliliters - 118.29411825) < 1e-9)
        #expect(Volume(4.5, .fluidOunces).value(in: .fluidOunces) == 4.5)
        #expect(Volume(125, .milliliters).value(in: .milliliters) == 125)
    }

    @Test("Every volume entered in hundredths of a fluid ounce reads back unchanged")
    func fluidOuncesRoundTrip() {
        #expect(Volume(1.75, .fluidOunces).value(in: .fluidOunces) == 1.75)
        #expect(Volume(1.25, .fluidOunces).value(in: .fluidOunces) == 1.25)
        #expect(Volume(1.05, .fluidOunces).value(in: .fluidOunces) == 1.05)
        for hundredths in 0...1200 {
            let ounces = Double(hundredths) / 100
            #expect(Volume(ounces, .fluidOunces).value(in: .fluidOunces) == ounces)
        }
    }

    @Test("Imperial weight is entered as pounds and ounces and charted in pounds")
    func entryFormats() {
        #expect(UnitSystem.imperial.entryFormat(for: .weight) == .poundsOunces)
        #expect(UnitSystem.imperial.chartUnit(for: .weight) == .pounds)
        #expect(UnitSystem.imperial.entryFormat(for: .headCircumference) == .single(.inches))
        #expect(UnitSystem.metric.entryFormat(for: .weight) == .single(.kilograms))
        #expect(UnitSystem.metric.entryFormat(for: .height) == .single(.centimeters))
        #expect(UnitSystem.metric.volume == .milliliters)
        #expect(UnitSystem.imperial.volume == .fluidOunces)
    }

    @Test("Each Member's units are their own, and start from the device's region")
    func unitsPerMember() throws {
        let suite = "units-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = UnitPreferences(defaults: defaults, locale: Locale(identifier: "en_US"))
        #expect(preferences.unitSystem(for: mum) == .imperial)
        #expect(UnitPreferences(defaults: defaults, locale: Locale(identifier: "fr_FR")).unitSystem(for: mum) == .metric)

        preferences.setUnitSystem(.metric, for: mum)

        #expect(preferences.unitSystem(for: mum) == .metric)
        #expect(preferences.unitSystem(for: dad) == .imperial)
    }
}
