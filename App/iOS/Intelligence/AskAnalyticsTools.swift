import BabylogCore
import Foundation
import FoundationModels

@Generable
struct StatisticsArguments {
    @Guide(.anyOf(AskAnalyticsQuery.Metric.allCases.map(\.rawValue)))
    var metric: String
    @Guide(description: "YYYY-MM-DD, inclusive")
    var startDate: String
    @Guide(description: "Final date named by the parent, inclusive YYYY-MM-DD. Same as start for one day.")
    var endDate: String
    @Guide(description: "Omit unless asked to exclude days by number of sessions")
    var minimumSessionsPerDay: Int?
    @Guide(description: "Omit for overall totals or averages. Only group when a breakdown is requested.", .anyOf(["none", "day", "weekday", "hour", "daypart", "session"]))
    var groupBy: String?
    @Guide(description: "For breast milk bottles use breastMilk", .anyOf(["breastMilk", "mixed", "formula"]))
    var bottleContents: String?
    @Guide(description: "Only if a side, clock hour, numeric threshold or amount range is requested")
    var limits: Limits?
}

@Generable
struct Limits {
    @Guide(.anyOf(["left", "right", "both"]))
    var side: String?
    @Guide(description: "Local time, inclusive", .range(0...23))
    var startHour: Int?
    @Guide(description: "Local time, exclusive", .range(1...24))
    var endHour: Int?
    @Guide(description: "Inclusive amount or minutes. For sleepAfterBottle use bottle size.")
    var minimum: Double?
    @Guide(description: "Inclusive. For exact amounts set both minimum and maximum.")
    var maximum: Double?
}

@Generable
struct PeriodComparisonArguments {
    @Guide(.anyOf(AskAnalyticsQuery.Metric.allCases.map(\.rawValue)))
    var metric: String
    var earlierStartDate: String
    var earlierEndDate: String
    var laterStartDate: String
    var laterEndDate: String
    @Guide(.anyOf(["total", "perDay", "average", "median", "minimum", "maximum", "count"]))
    var statistic: String
}

struct PeriodComparisonTool: Tool {
    let session: AskAnalyticsSession
    let name = AskPrompt.Tool.periods.rawValue
    let description = AskPrompt.Tool.periods.description

    func call(arguments: PeriodComparisonArguments) async throws -> String {
        try await session.periods(arguments)
    }
}

@Generable
struct MilkArguments {
    @Guide(description: "First historical day YYYY-MM-DD")
    var startDate: String
    @Guide(description: "Last historical day YYYY-MM-DD, not the end of a projection")
    var endDate: String
    @Guide(description: "Future days at the same pace. Omit unless requested.", .range(1...365))
    var projectingDays: Int?
}

struct MilkTool: Tool {
    let session: AskAnalyticsSession
    let name = AskPrompt.Tool.milk.rawValue
    let description = AskPrompt.Tool.milk.description

    func call(arguments: MilkArguments) async throws -> String {
        try await session.milk(arguments)
    }
}

@Generable
struct ComparisonArguments {
    @Guide(description: "Result number of the numerator or new period")
    var value: Int
    @Guide(description: "Result number of the denominator or original period")
    var baseline: Int
    @Guide(.anyOf(["total", "perDay", "average", "median", "minimum", "maximum", "count"]))
    var statistic: String
    @Guide(description: "Only to project a daily difference at unchanged rates")
    var projectingDays: Int?
}

struct StatisticsTool: Tool {
    let session: AskAnalyticsSession
    let name = AskPrompt.Tool.statistics.rawValue
    let description = AskPrompt.Tool.statistics.description

    func call(arguments: StatisticsArguments) async throws -> String {
        try await session.statistics(arguments)
    }
}

struct ComparisonTool: Tool {
    let session: AskAnalyticsSession
    let name = AskPrompt.Tool.comparison.rawValue
    let description = AskPrompt.Tool.comparison.description

    func call(arguments: ComparisonArguments) async throws -> String {
        await session.compare(arguments)
    }
}

@MainActor
final class AskAnalyticsSession {
    private let context: AskSessionContext
    private var results: [Int: AskAnalyticsResult] = [:]
    private var nextID = 1
    var question = ""

    init(context: AskSessionContext) {
        self.context = context
    }

    private struct NamedRange {
        let start: CalendarDay
        let end: CalendarDay

        static func iso(_ day: CalendarDay) -> String {
            String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
        }
    }

    private var namedRanges: [NamedRange] {
        guard !question.contains(/\b(?:(?:19|20)[0-9]{2}|years?)\b/) else { return [] }
        let ranges = question.matches(of: /\b([a-z]+) ([0-9]{1,2})\s*(?:through|to|[-–])\s*(?:([a-z]+) )?([0-9]{1,2})\b/)
        guard !ranges.isEmpty else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = context.calendar.timeZone
        let today = CalendarDay(context.store.now, in: calendar)
        let months = calendar.monthSymbols.map { $0.lowercased() }
        func monthDay(_ month: Substring, _ number: Substring) -> (month: Int, day: Int)? {
            guard let index = months.firstIndex(where: { $0 == month || $0.prefix(3) == month }), let day = Int(number) else { return nil }
            return (index + 1, day)
        }
        return ranges.compactMap { range in
            guard let start = monthDay(range.1, range.2), let end = monthDay(range.3 ?? range.1, range.4) else { return nil }
            let startYear = (start.month, start.day) <= (today.month, today.day) ? today.year : today.year - 1
            let endYear = end.month < start.month ? startYear + 1 : startYear
            return NamedRange(
                start: CalendarDay(year: startYear, month: start.month, day: start.day),
                end: CalendarDay(year: endYear, month: end.month, day: end.day)
            )
        }
    }

    private var singleRange: NamedRange? {
        let ranges = namedRanges
        return ranges.count == 1 ? ranges.first : nil
    }

    private func period(_ first: String, _ last: String, range: NamedRange?) throws(AskDateRangeError) -> AskSummaryPeriod {
        if let range {
            return try AskSummaryPeriod(startDate: NamedRange.iso(range.start), endDate: NamedRange.iso(range.end), now: context.store.now, calendar: context.calendar)
        }
        return try AskSummaryPeriod(startDate: first, endDate: last, now: context.store.now, calendar: context.calendar)
    }

    private func run(_ query: AskAnalyticsQuery) throws -> AskAnalyticsResult {
        try context.store.askAnalytics(for: context.babyID, query: query, unitSystem: context.unitSystem, calendar: context.calendar)
    }

    func periods(_ args: PeriodComparisonArguments) throws -> String {
        guard let metric = AskAnalyticsQuery.Metric(rawValue: args.metric), var statistic = AskAnalyticsResult.Statistic(rawValue: args.statistic) else {
            return "Unsupported metric or statistic."
        }
        do {
            if question.contains("per day") { statistic = .perDay }
            let ranges = namedRanges.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
            let earlier = try period(args.earlierStartDate, args.earlierEndDate, range: ranges.count == 2 ? ranges.first : nil)
            let later = try period(args.laterStartDate, args.laterEndDate, range: ranges.count == 2 ? ranges.last : nil)
            guard earlier != later else { return "Both periods are the same. Retry with the two different date ranges requested." }
            let baseline = try run(AskAnalyticsQuery(metric: metric, period: earlier))
            let value = try run(AskAnalyticsQuery(metric: metric, period: later))
            return value.comparison(to: baseline, statistic: statistic)
        } catch let error as AskDateRangeError {
            return error.description
        }
    }

    func milk(_ args: MilkArguments) throws -> String {
        let dates: AskSummaryPeriod
        do {
            dates = try period(args.startDate, args.endDate, range: singleRange)
        } catch {
            return error.description
        }
        let pumped = try run(AskAnalyticsQuery(metric: .pumpingVolume, period: dates))
        var bottles = AskAnalyticsQuery(metric: .bottleVolume, period: dates)
        bottles.contents = .breastMilk
        let fed = try run(bottles)
        if let days = args.projectingDays {
            return pumped.comparison(to: fed, statistic: .perDay, projectingDays: days)
        }
        return "Breast milk bottles only. The log cannot trace the source of the milk.\n" + fed.comparison(to: pumped, statistic: .total)
    }

    func statistics(_ args: StatisticsArguments) throws -> String {
        let period: AskSummaryPeriod
        do {
            period = try self.period(args.startDate, args.endDate, range: singleRange)
        } catch {
            return error.description
        }
        guard let metric = AskAnalyticsQuery.Metric(rawValue: args.metric), let group = AskAnalyticsQuery.Group(rawValue: args.groupBy ?? "none") else {
            return "Unsupported metric or grouping."
        }
        var query = AskAnalyticsQuery(metric: metric, period: period)
        query.group = group
        query.contents = args.bottleContents.flatMap(BottleContents.init(rawValue:))
        query.side = args.limits?.side.flatMap(PumpingBreast.init(rawValue:))
        query.startHour = args.limits?.startHour
        query.endHour = args.limits?.endHour
        query.minimum = args.limits?.minimum
        query.maximum = args.limits?.maximum
        query.minimumSessionsPerDay = args.minimumSessionsPerDay
        query.applyFilters(from: question, units: context.unitSystem)
        let result = try run(query)
        results[nextID] = result
        results.removeValue(forKey: nextID - 8)
        defer { nextID += 1 }
        if query.minimum != nil || query.maximum != nil, question.contains("how many"), [.bottleVolume, .pumpingVolume].contains(query.metric) {
            return "Result \(nextID): \(result.matchingCountForTool)"
        }
        return "Result \(nextID): \(result.formattedForTool)"
    }

    func compare(_ args: ComparisonArguments) -> String {
        guard let value = results[args.value], let baseline = results[args.baseline], let statistic = AskAnalyticsResult.Statistic(rawValue: args.statistic) else {
            return "Call get_statistics for each quantity first, then use their result numbers."
        }
        return value.comparison(to: baseline, statistic: statistic, projectingDays: args.projectingDays)
    }
}

private extension AskAnalyticsQuery {
    mutating func applyFilters(from text: String, units: UnitSystem) {
        guard !text.contains(/\b(percent(?:age)?|ratio|share|versus|vs|compare|compared)\b|%/) else { return }
        if text.contains("day of the week") || text.contains("weekday") { group = .weekday }
        let breast = text.firstMatch(of: /\b(left|right) (?:side|breast)\b/)
        if [.bottleVolume, .pumpingVolume, .sleepAfterBottle].contains(metric), text.contains("how much"),
            text.contains("did i pump") || (breast != nil && text.contains("milk")),
            !text.contains("bottle"), !text.contains("sleep"), !text.contains("time") {
            metric = .pumpingVolume
            contents = nil
        }
        if let breast, [.pumpingVolume, .pumpingCount, .pumpingMinutes].contains(metric),
            !(text.contains("left") && text.contains("right")) {
            side = PumpingBreast(rawValue: String(breast.1))
            if metric == .pumpingVolume && !text.contains("ml") && !text.contains("oz") {
                minimum = nil
                maximum = nil
            }
        }
        if metric == .sleepAfterBottle, text.contains("after formula"), !text.contains("breast milk") { contents = .formula }

        func hour(_ number: Substring, _ suffix: Substring) -> Int {
            Int(number)! % 12 + (suffix == "pm" ? 12 : 0)
        }
        if let range = text.firstMatch(of: /\b(1[0-2]|[1-9])\s*(am|pm)\s*(?:and|to|through|[-–])\s*(1[0-2]|[1-9])\s*(am|pm)\b/) {
            startHour = hour(range.1, range.2)
            endHour = hour(range.3, range.4)
        } else if let bound = text.firstMatch(of: /\b(before|after) (1[0-2]|[1-9])\s*(am|pm)\b/) {
            let value = hour(bound.2, bound.3)
            startHour = bound.1 == "after" ? value : nil
            endHour = bound.1 == "before" ? (value == 0 ? 24 : value) : nil
        } else if text.contains("before noon") {
            startHour = nil
            endHour = 12
        }

        guard [.bottleCount, .bottleVolume, .pumpingCount, .pumpingVolume, .sleepAfterBottle].contains(metric) else { return }
        let bounds = text.matches(of: /\b(at least |at most |over |under |more than |less than )?([0-9]+(?:\.[0-9]+)?)\s*(ml|oz)\b( or more| or less)?/)
        guard bounds.count == 1, let bound = bounds.first, bound.1 != nil || bound.4 != nil, let amount = Double(bound.2) else { return }
        let source: DisplayUnit = bound.3 == "ml" ? .milliliters : .fluidOunces
        let threshold = source == units.volume ? amount : source.metric(from: amount) / units.volume.metric(from: 1)
        strictLimits = ["over ", "under ", "more than ", "less than "].contains(bound.1)
        let lower = ["at least ", "over ", "more than "].contains(bound.1) || bound.4 == " or more"
        minimum = lower ? threshold : nil
        maximum = lower ? nil : threshold
        if metric == .bottleCount { metric = .bottleVolume }
        if metric == .pumpingCount { metric = .pumpingVolume }
    }
}
