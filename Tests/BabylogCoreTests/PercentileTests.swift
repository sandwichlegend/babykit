import BabylogCore
import Foundation
import Testing

@Suite("Percentiles")
struct PercentileTests {
    struct ReferencePoint: CustomTestStringConvertible, Sendable {
        var standard: String
        var kind: MeasurementKind
        var sex: Sex
        var ageInDays: Double
        var p3: Double
        var p50: Double
        var p97: Double

        var testDescription: String { "\(standard) \(kind) \(sex) at \(ageInDays) days" }
    }

    static let month = GrowthReferences.daysPerMonth

    /// P3, P50, and P97 as the WHO expanded percentile tables and the CDC data files print them.
    static let published: [ReferencePoint] = [
        ReferencePoint(standard: "WHO", kind: .weight, sex: .male, ageInDays: 0, p3: 2.507, p50: 3.346, p97: 4.350),
        ReferencePoint(standard: "WHO", kind: .weight, sex: .male, ageInDays: 100, p3: 5.262, p50: 6.570, p97: 8.138),
        ReferencePoint(standard: "WHO", kind: .weight, sex: .female, ageInDays: 183, p3: 5.816, p50: 7.302, p97: 9.204),
        ReferencePoint(standard: "WHO", kind: .height, sex: .male, ageInDays: 365, p3: 71.270, p50: 75.739, p97: 80.208),
        ReferencePoint(standard: "WHO", kind: .headCircumference, sex: .female, ageInDays: 600, p3: 43.927, p50: 46.533, p97: 49.140),
        ReferencePoint(standard: "WHO", kind: .headCircumference, sex: .male, ageInDays: 60, p3: 36.878, p50: 39.083, p97: 41.289),
        ReferencePoint(standard: "CDC", kind: .weight, sex: .male, ageInDays: 30.5 * month, p3: 11.12786972, p50: 13.56088113, p97: 16.80719583),
        ReferencePoint(standard: "CDC", kind: .height, sex: .female, ageInDays: 48.5 * month, p3: 93.06861913, p50: 101.033927, p97: 109.5171624),
        ReferencePoint(standard: "CDC", kind: .headCircumference, sex: .female, ageInDays: 30.5 * month, p3: 45.31181411, p50: 48.18961365, p97: 50.88731003),
    ]

    @Test("Published 3rd, 50th, and 97th percentile values come back as about 3, 50, and 97", arguments: published)
    func publishedPercentiles(point: ReferencePoint) throws {
        let references = GrowthReferences.bundled
        func percentile(_ value: Double) throws -> Double {
            try #require(references.percentile(of: value, kind: point.kind, sex: point.sex, ageInDays: point.ageInDays)).value
        }

        #expect(abs(try percentile(point.p3) - 3) < 0.1)
        #expect(abs(try percentile(point.p50) - 50) < 0.1)
        #expect(abs(try percentile(point.p97) - 97) < 0.1)
    }

    @Test("The charted 3rd and 97th percentile lines pass through the published values", arguments: published)
    func chartedCurves(point: ReferencePoint) throws {
        let curves = GrowthReferences.bundled.curves(for: point.kind, sex: point.sex, ageInDays: point.ageInDays...(point.ageInDays + 7))

        #expect(curves.map(\.percentile) == [3, 15, 50, 85, 97])
        let p3 = try #require(curves.first?.points.first)
        let p97 = try #require(curves.last?.points.first)
        #expect(p3.ageInDays == point.ageInDays)
        #expect(abs(p3.value - point.p3) / point.p3 < 0.001)
        #expect(abs(p97.value - point.p97) / point.p97 < 0.001)
    }

    @Test("A WHO median is the 50th percentile")
    func whoMedian() throws {
        let percentile = try #require(GrowthReferences.bundled.percentile(of: 6.3457, kind: .weight, sex: .male, ageInDays: 90))
        #expect(abs(percentile.value - 50) < 1e-9)
    }

    @Test("Between two CDC rows the reference is interpolated")
    func interpolatesBetweenRows() throws {
        let median = (13.56088113 + 13.69737858) / 2
        let percentile = try #require(GrowthReferences.bundled.percentile(of: median, kind: .weight, sex: .male, ageInDays: 31 * Self.month))
        #expect(abs(percentile.value - 50) < 0.01)
    }

    @Test("WHO applies below 24 months and CDC from 24 months")
    func standardByAge() {
        let references = GrowthReferences.bundled
        #expect(references.standard(atAgeInDays: 0) == .who)
        #expect(references.standard(atAgeInDays: 730) == .who)
        #expect(references.standard(atAgeInDays: 24 * Self.month) == .cdc)
        #expect(references.standard(atAgeInDays: -1) == nil)
    }

    @Test("There is no Percentile before birth or past the end of the reference tables")
    func outsideTheTables() {
        let references = GrowthReferences.bundled
        #expect(references.percentile(of: 3, kind: .weight, sex: .female, ageInDays: -1) == nil)
        #expect(references.percentile(of: 50, kind: .headCircumference, sex: .female, ageInDays: 37 * Self.month) == nil)
        #expect(references.percentile(of: 0, kind: .weight, sex: .female, ageInDays: 10) == nil)
    }
}

@Suite("Corrected age")
struct CorrectedAgeTests {
    let family = FamilyID()

    func baby(born: Date, due: Date?, sex: Sex = .male) -> Baby {
        Baby(familyID: family, name: "Robin", birthDate: born, sex: sex, dueDate: due)
    }

    @Test("A Baby born 6 weeks early is measured against babies of the Corrected age")
    func premature() throws {
        let robin = baby(born: utc(2026, 1, 1, 14, 20), due: utc(2026, 2, 12, 9))
        let measured = utc(2026, 5, 13, 7)

        let age = robin.growthAge(at: measured, calendar: .utc)
        #expect(age == GrowthAge(days: 132, correctedDays: 90))
        #expect(age.chartedDays == 90)

        let medianAtCorrectedAge = BabyMeasurement(at: measured, kind: .weight, value: 6.3457)
        let percentile = try #require(robin.percentile(of: medianAtCorrectedAge, calendar: .utc))
        #expect(abs(percentile.value - 50) < 1e-9)

        let atBirthAge = try #require(baby(born: utc(2026, 1, 1), due: nil).percentile(of: medianAtCorrectedAge, calendar: .utc))
        #expect(atBirthAge.value < 20)
    }

    @Test("A Baby born 3 weeks early or less uses the age from birth")
    func notPremature() {
        #expect(baby(born: utc(2026, 1, 1), due: utc(2026, 1, 22)).growthAge(at: utc(2026, 3, 1), calendar: .utc) == GrowthAge(days: 59))
        #expect(baby(born: utc(2026, 1, 1), due: utc(2026, 1, 23)).growthAge(at: utc(2026, 3, 1), calendar: .utc) == GrowthAge(days: 59, correctedDays: 37))
        #expect(baby(born: utc(2026, 1, 1), due: utc(2025, 12, 25)).growthAge(at: utc(2026, 3, 1), calendar: .utc) == GrowthAge(days: 59))
    }

    @Test("Corrected age stops at 24 months")
    func correctionEnds() {
        let robin = baby(born: utc(2026, 1, 1), due: utc(2026, 2, 12))
        #expect(robin.growthAge(at: utc(2027, 12, 31), calendar: .utc).correctedDays == 687)
        #expect(robin.growthAge(at: utc(2028, 1, 1), calendar: .utc) == GrowthAge(days: 730, correctedDays: 688))
        #expect(robin.growthAge(at: utc(2028, 1, 2), calendar: .utc) == GrowthAge(days: 731))
    }

    @Test("A Measurement before the due date of a Baby born early has no Percentile")
    func beforeDueDate() {
        let robin = baby(born: utc(2026, 1, 1), due: utc(2026, 2, 12))
        let measurement = BabyMeasurement(at: utc(2026, 1, 20), kind: .weight, value: 2.4)

        #expect(robin.growthAge(at: measurement.at, calendar: .utc).correctedDays == -23)
        #expect(robin.percentile(of: measurement, calendar: .utc) == nil)
    }

    @Test("Age counts calendar days, whatever time of day the birth date was picked at")
    func birthTimeOfDayIgnored() {
        let robin = baby(born: utc(2026, 1, 1, 23, 50), due: nil)
        #expect(robin.growthAge(at: utc(2026, 1, 2, 0, 10), calendar: .utc).days == 1)
        #expect(robin.growthAge(at: utc(2026, 1, 1, 0, 10), calendar: .utc).days == 0)
    }
}
