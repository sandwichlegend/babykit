import Foundation

/// The Box-Cox parameters a growth reference publishes for one age: power `l`, median `m`, and coefficient of variation `s`.
public struct LMS: Hashable, Sendable {
    public var l: Double
    public var m: Double
    public var s: Double

    public init(l: Double, m: Double, s: Double) {
        self.l = l
        self.m = m
        self.s = s
    }

    public func zScore(of value: Double) -> Double {
        if l == 0 { return log(value / m) / s }
        return (pow(value / m, l) - 1) / (l * s)
    }

    public func value(atZScore z: Double) -> Double {
        if l == 0 { return m * exp(s * z) }
        return m * pow(1 + l * s * z, 1 / l)
    }
}

/// Where a Measurement falls among babies of the same age and sex. Computed when shown, never stored.
public struct Percentile: Hashable, Sendable {
    public let zScore: Double

    public init(zScore: Double) {
        self.zScore = zScore
    }

    /// Between 0 and 100.
    public var value: Double {
        50 * erfc(-zScore / 2.squareRoot())
    }
}

/// A percentile line drawn on a growth chart.
public struct ReferenceCurve: Hashable, Sendable, Identifiable {
    public struct Point: Hashable, Sendable {
        public let ageInDays: Double
        /// Metric, like stored Measurements.
        public let value: Double
    }

    public let percentile: Int
    public let points: [Point]

    public var id: Int { percentile }
}

public enum GrowthStandard: String, Hashable, Sendable {
    /// WHO Child Growth Standards, used below 24 months.
    case who
    /// CDC 2000 growth charts, used from 24 months.
    case cdc
}

/// The bundled WHO and CDC LMS tables. See `References/README.md` for where they come from.
public struct GrowthReferences: Sendable {
    public static let daysPerMonth = 30.4375
    static let whoUntilDays = 24 * daysPerMonth

    public static let chartedPercentiles: [(percentile: Int, zScore: Double)] = [
        (3, -1.880794), (15, -1.036433), (50, 0), (85, 1.036433), (97, 1.880794),
    ]

    public static let bundled: GrowthReferences = {
        guard let directory = Bundle.module.url(forResource: "References", withExtension: nil) else {
            fatalError("BabylogCore was built without its growth reference tables")
        }
        do {
            return try GrowthReferences(directory: directory)
        } catch {
            fatalError("The bundled growth reference tables are unreadable: \(error)")
        }
    }()

    private struct TableKey: Hashable {
        var standard: GrowthStandard
        var kind: MeasurementKind
        var sex: Sex
    }

    private let tables: [TableKey: LMSTable]

    init(directory: URL) throws {
        var tables: [TableKey: LMSTable] = [:]
        for standard in [GrowthStandard.who, .cdc] {
            for kind in MeasurementKind.allCases {
                for sex in Sex.allCases {
                    let url = directory.appending(path: "\(standard.rawValue)-\(kind.rawValue)-\(sex.rawValue).csv")
                    tables[TableKey(standard: standard, kind: kind, sex: sex)] = try LMSTable(csv: String(contentsOf: url, encoding: .utf8))
                }
            }
        }
        self.tables = tables
    }

    /// WHO below 24 months, CDC from 24 months. `nil` before birth and past the end of the tables.
    public func standard(atAgeInDays age: Double) -> GrowthStandard? {
        guard age >= 0 else { return nil }
        return age < Self.whoUntilDays ? .who : .cdc
    }

    public func lms(for kind: MeasurementKind, sex: Sex, ageInDays age: Double) -> LMS? {
        guard let standard = standard(atAgeInDays: age) else { return nil }
        return tables[TableKey(standard: standard, kind: kind, sex: sex)]?.lms(atAgeInDays: age)
    }

    /// `value` is metric: kilograms or centimeters.
    public func percentile(of value: Double, kind: MeasurementKind, sex: Sex, ageInDays age: Double) -> Percentile? {
        guard value > 0, let lms = lms(for: kind, sex: sex, ageInDays: age) else { return nil }
        return Percentile(zScore: lms.zScore(of: value))
    }

    public func curves(for kind: MeasurementKind, sex: Sex, ageInDays ages: ClosedRange<Double>, step: Double = 7) -> [ReferenceCurve] {
        var samples = Array(stride(from: ages.lowerBound, to: ages.upperBound, by: step)) + [ages.upperBound]
        if ages.contains(Self.whoUntilDays) {
            samples += [Self.whoUntilDays.nextDown, Self.whoUntilDays]
            samples.sort()
        }
        let lms = samples.compactMap { age in lms(for: kind, sex: sex, ageInDays: age).map { (age, $0) } }
        return Self.chartedPercentiles.map { line in
            ReferenceCurve(percentile: line.percentile, points: lms.map { age, lms in
                ReferenceCurve.Point(ageInDays: age, value: lms.value(atZScore: line.zScore))
            })
        }
    }
}

struct LMSTable: Sendable {
    private let ages: [Double]
    private let rows: [LMS]

    struct Malformed: Error {
        var line: String
    }

    init(csv: String) throws {
        var lines = csv.split(whereSeparator: \.isNewline).makeIterator()
        let header = lines.next()?.split(separator: ",").first
        let daysPerAgeUnit = header == "month" ? GrowthReferences.daysPerMonth : 1
        var ages: [Double] = []
        var rows: [LMS] = []
        while let line = lines.next() {
            let columns = line.split(separator: ",").compactMap { Double($0) }
            guard columns.count == 4 else { throw Malformed(line: String(line)) }
            ages.append(columns[0] * daysPerAgeUnit)
            rows.append(LMS(l: columns[1], m: columns[2], s: columns[3]))
        }
        guard !ages.isEmpty, zip(ages, ages.dropFirst()).allSatisfy(<) else { throw Malformed(line: String(header ?? "")) }
        self.ages = ages
        self.rows = rows
    }

    func lms(atAgeInDays age: Double) -> LMS? {
        guard let first = ages.first, let last = ages.last, age >= first, age <= last else { return nil }
        let upper = ages.partitioningIndex { $0 >= age }
        if ages[upper] == age || upper == 0 { return rows[upper] }
        let lower = upper - 1
        let t = (age - ages[lower]) / (ages[upper] - ages[lower])
        let (a, b) = (rows[lower], rows[upper])
        return LMS(l: a.l + (b.l - a.l) * t, m: a.m + (b.m - a.m) * t, s: a.s + (b.s - a.s) * t)
    }
}

extension Array {
    fileprivate func partitioningIndex(where belongsInSecondPartition: (Element) -> Bool) -> Int {
        var low = startIndex
        var high = endIndex
        while low < high {
            let middle = low + (high - low) / 2
            if belongsInSecondPartition(self[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}
