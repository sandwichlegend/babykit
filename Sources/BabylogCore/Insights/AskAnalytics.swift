import Foundation

/// One read-only question about a Baby's log: a metric over a period, narrowed by filters and optionally grouped.
public struct AskAnalyticsQuery: Sendable {
    public enum Metric: String, CaseIterable, Sendable {
        case pumpingVolume, bottleVolume, sleepMinutes, breastfeedMinutes, pumpingMinutes, wetDiapers, dirtyDiapers, sleepAfterBottle
        case pumpingCount, bottleCount, breastfeedCount, sleepCount, diaperCount, measurementCount, customCount, doseCount, noteCount
    }

    public enum Group: String, Sendable {
        case none, day, weekday, hour, daypart, session
    }

    public var metric: Metric
    public var period: AskSummaryPeriod
    public var group: Group = .none
    /// Bottle feeds only; one with no contents recorded never matches.
    public var contents: BottleContents?
    /// Pumping only: sessions that used this Side, measured by that Side's own amount or time.
    public var side: PumpingBreast?
    /// Clock hours in the Member's time zone: from `startHour` up to, not including, `endHour`, wrapping past midnight.
    public var startHour: Int?
    public var endHour: Int?
    /// Per-session limits (inclusive by default) in the Member's units (mL or oz), or minutes. `sleepAfterBottle` limits the Bottle feed's amount.
    public var minimum: Double?
    public var maximum: Double?
    public var strictLimits = false
    /// Leaves out days with fewer matching sessions, from the samples and from the per-day divisor.
    public var minimumSessionsPerDay: Int?

    public init(metric: Metric, period: AskSummaryPeriod) {
        self.metric = metric
        self.period = period
    }
}

/// Unrounded figures for one query. Volumes are milliliters, times seconds; `formattedForTool` shows the Member's units.
public struct AskAnalyticsResult: Sendable {
    public enum Statistic: String, Sendable {
        case total, perDay, average, median, minimum, maximum, count
    }

    struct Sample: Sendable {
        var at: Date
        var value: Double?
        var filterValue: Double?
        var contents: BottleContents?
        var sleepSegments: [DateInterval] = []

        func days(in calendar: Calendar) -> Set<CalendarDay> {
            if sleepSegments.isEmpty { return [CalendarDay(at, in: calendar)] }
            return Set(sleepSegments.map { CalendarDay($0.start, in: calendar) })
        }

        func keeping(_ days: Set<CalendarDay>, in calendar: Calendar) -> Sample? {
            guard !sleepSegments.isEmpty else { return days.contains(CalendarDay(at, in: calendar)) ? self : nil }
            let kept = sleepSegments.filter { days.contains(CalendarDay($0.start, in: calendar)) }
            return Self.sleep(kept, duration: filterValue)
        }

        static func sleep(_ segments: [DateInterval], duration: TimeInterval?) -> Sample? {
            guard let first = segments.first else { return nil }
            return Sample(at: first.start, value: segments.reduce(0) { $0 + $1.duration }, filterValue: duration, sleepSegments: segments)
        }
    }

    let query: AskAnalyticsQuery
    let unitSystem: UnitSystem
    let calendar: Calendar
    let problems: [String]
    let samples: [Sample]
    let days: [CalendarDay]
    let dayDivisor: Int
    let notes: [String]

    private var metric: AskAnalyticsQuery.Metric { query.metric }
    private var isCount: Bool { metric.dimension == .count }

    /// `nil` when the query was invalid or nothing measured stands behind the figure.
    public func value(_ statistic: Statistic) -> Double? {
        guard problems.isEmpty else { return nil }
        let measured = samples.compactMap(\.value)
        var distribution: [Double] { isCount ? dailyCounts : measured }
        switch statistic {
        case .count: return Double(samples.count)
        case .total: return !isCount && measured.isEmpty ? nil : measured.reduce(0, +)
        case .perDay: return dayDivisor > 0 ? value(.total).map { $0 / Double(dayDivisor) } : nil
        case .average: return isCount ? value(.perDay) : measured.mean
        case .median: return distribution.median
        case .minimum: return distribution.min()
        case .maximum: return distribution.max()
        }
    }

    private var dailyCounts: [Double] {
        let counts = Dictionary(grouping: samples) { CalendarDay($0.at, in: calendar) }
        return days.map { Double(counts[$0]?.count ?? 0) }
    }

    public var formattedForTool: String {
        guard problems.isEmpty else { return (["Can't answer this query as asked:"] + problems.map { "- \($0)" }).joined(separator: "\n") }
        var lines = ["\(metric.title), \(query.period.label):"] + filterLines + notes
        let active = Set(samples.flatMap { $0.days(in: calendar) }).count
        guard !samples.isEmpty else { return (lines + ["No matching \(metric.noun) logged."]).joined(separator: "\n") }
        let measured = samples.count { $0.value != nil }
        if measured == 0 && metric.dimension == .volume {
            let session = metric == .pumpingVolume ? "pumping session" : "bottle feed"
            lines.append("The log shows \(samples.count) \(session)\(samples.count == 1 ? "" : "s"). The volume was not recorded, so the total and averages are unknown.")
            return lines.joined(separator: "\n")
        }
        var selected = "\(samples.count) \(metric.noun) on \(active) of \(days.count) days"
        if !isCount {
            selected += "; \(measured) with a value (\(InsightFormat.percent(Double(measured) / Double(samples.count))))"
            if measured < samples.count { selected += ", \(samples.count - measured) \(metric.missing) left out of the figures below" }
        }
        lines.append(selected + ".")
        lines.append(statisticsLine)
        lines += breakdown
        lines += groupLines
        return lines.joined(separator: "\n")
    }

    private var breakdown: [String] {
        switch metric {
        case .bottleVolume where query.contents == nil:
            let byContents = Dictionary(grouping: samples, by: \.contents)
            let types = BottleContents.allCases.map(Optional.some) + [nil]
            return types.compactMap { contents in
                guard let group = byContents[contents] else { return nil }
                return row(contents?.phrase ?? "contents unknown", group, days: dayDivisor)
            }
        case .sleepAfterBottle:
            let bySize = Dictionary(grouping: samples, by: \.filterValue)
            let sizes = bySize.keys.compactMap { $0 }.sorted()
            var lines = ["Average sleep by bottle size:"]
            for size in sizes.prefix(Self.rowLimit) {
                let group = bySize[size] ?? []
                guard let mean = group.compactMap(\.value).mean else { continue }
                let amount = AskAnalyticsQuery.Metric.Dimension.volume.format(size, unitSystem)
                lines.append("- After a \(amount) bottle, average sleep was \(InsightFormat.decimal(mean / InsightTime.minute)) minutes (\(group.count) sleeps).")
            }
            if sizes.count > Self.rowLimit { lines.append("Only the smallest \(Self.rowLimit) sizes shown.") }
            return sizes.isEmpty ? [] : lines
        case .pumpingVolume where query.minimumSessionsPerDay == nil:
            let loggedDays = Dictionary(grouping: samples) { CalendarDay($0.at, in: calendar) }.values
            let multiple = loggedDays.filter { $0.count > 1 }
            guard !multiple.isEmpty, multiple.count < dayDivisor else { return [] }
            let amounts = multiple.flatMap { $0.compactMap(\.value) }
            guard !amounts.isEmpty else { return [] }
            let mean = amounts.reduce(0, +) / Double(multiple.count)
            return ["Only if asked to exclude single-session days: \(format(mean)) per day across \(multiple.count) \(multiple.count == 1 ? "day" : "days") with multiple sessions."]
        default:
            return []
        }
    }

    public var matchingCountForTool: String {
        guard problems.isEmpty, query.group == .none else { return formattedForTool }
        return (["\(samples.count) matching sessions."] + notes).joined(separator: "\n")
    }

    private var statisticsLine: String {
        let text = { (statistic: Statistic) in value(statistic).map(format) ?? "n/a" }
        if isCount {
            return "Total \(text(.total)); \(text(.perDay)) per day; per day median \(text(.median)), lowest \(text(.minimum)), highest \(text(.maximum))."
        }
        guard value(.total) != nil else { return "No measured values, so no totals or averages." }
        return "Total \(text(.total)) (measured only); \(text(.perDay)) per day; per measured session average \(text(.average)), "
            + "median \(text(.median)), smallest \(text(.minimum)), largest \(text(.maximum))."
    }

    private var filterLines: [String] {
        var filters: [String] = []
        if let contents = query.contents { filters.append("\(contents.phrase) Bottle feeds only; ones with no contents recorded are left out") }
        if let side = query.side {
            filters.append(metric == .pumpingCount ? "sessions that used the \(side.rawValue) Side" : "the \(side.rawValue) Side's own \(metric.dimension == .volume ? "amount" : "time") only")
        }
        if let hours = query.hours {
            filters.append("from \(Self.hour(hours.start)) up to \(Self.hour(hours.end)) (start hour included, end hour not)")
        }
        if query.minimum != nil || query.maximum != nil, let dimension = metric.limitDimension {
            let bound = { (limit: Double) in
                dimension == .volume ? "\(InsightFormat.decimal(limit)) \(unitSystem == .metric ? "mL" : "oz")" : "\(InsightFormat.decimal(limit)) min"
            }
            let low = query.strictLimits ? "over" : "at least"
            let high = query.strictLimits ? "under" : "at most"
            let range = [query.minimum.map { "\(low) \(bound($0))" }, query.maximum.map { "\(high) \(bound($0))" }].compactMap(\.self)
            let subject = metric == .sleepAfterBottle ? "Bottle feed amount" : dimension == .volume ? "amount per session" : "time per session"
            filters.append("\(subject) \(range.joined(separator: " and "))" + (query.strictLimits ? "" : ", inclusive"))
        }
        if let least = query.minimumSessionsPerDay { filters.append("days with at least \(least) matching \(metric.noun)") }
        return filters.isEmpty ? [] : ["Filters: " + filters.joined(separator: "; ") + "."]
    }

    private static let rowLimit = 31

    private var groupLines: [String] {
        let rows = metric == .sleepMinutes ? samples.flatMap(sleepRows) : samples
        func groupedByDay() -> [CalendarDay: [Sample]] {
            Dictionary(grouping: rows) { CalendarDay($0.at, in: calendar) }
        }
        func label(_ day: CalendarDay) -> String { InsightFormat.day(day.startOfDay(in: calendar), calendar) }
        switch query.group {
        case .none:
            return []
        case .day:
            let byDay = groupedByDay()
            return Self.bounded("By day", days, unit: "days") { row(label($0), byDay[$0] ?? [], days: nil) }
        case .weekday:
            let weekday = { (day: CalendarDay) in calendar.component(.weekday, from: day.startOfDay(in: calendar)) }
            let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
            let groups = Dictionary(grouping: rows) { weekday(CalendarDay($0.at, in: calendar)) }
            let totals = groups.compactMapValues { group -> Double? in
                let measured = group.compactMap(\.value)
                return measured.isEmpty ? nil : measured.reduce(0, +)
            }
            let highest = totals.values.max()
            return ["By weekday:"] + order.map { number in
                let count = days.count { weekday($0) == number }
                let peak = totals[number] == highest && highest != nil ? ", highest total" : ""
                let name = "\(Self.weekdays[number - 1]) (\(count) \(count == 1 ? "day" : "days"))"
                return row(name, groups[number] ?? [], days: count) + peak
            }
        case .hour:
            let byHour = Dictionary(grouping: rows) { calendar.component(.hour, from: $0.at) }
            return [metric == .sleepMinutes ? "Time asleep by hour:" : "By starting hour (hours with nothing are left out):"] + byHour.keys.sorted().map { hour in
                row("\(Self.hour(hour))–\(Self.hour(hour + 1))", byHour[hour]!, days: dayDivisor)
            }
        case .daypart:
            let parts = [("Night 12–6 AM", 0..<6), ("Morning 6 AM–12 PM", 6..<12), ("Afternoon 12–6 PM", 12..<18), ("Evening 6 PM–12 AM", 18..<24)]
            return ["By time of day:"] + parts.map { name, hours in
                row(name, rows.filter { hours.contains(calendar.component(.hour, from: $0.at)) }, days: dayDivisor)
            }
        case .session:
            return Self.bounded("Each of the \(metric.noun)", samples, unit: metric.noun, render: sessionRow)
        }
    }

    private func sleepRows(_ sample: Sample) -> [Sample] {
        guard query.group != .none, query.group != .session else { return [sample] }
        let groups = Dictionary(grouping: sample.sleepSegments) { hour in
            switch query.group {
            case .hour: return calendar.component(.hour, from: hour.start)
            case .daypart: return calendar.component(.hour, from: hour.start) / 6
            default: return calendar.ordinality(of: .day, in: .era, for: hour.start)!
            }
        }
        return groups.values.map { hours in
            Sample(at: hours[0].start, value: hours.reduce(0) { $0 + $1.duration }, filterValue: sample.filterValue)
        }
    }

    private func row(_ label: String, _ group: [Sample], days: Int?) -> String {
        let perDay = { (total: Double) in days.flatMap { $0 > 0 ? ", \(format(total / Double($0))) per day" : nil } ?? "" }
        if isCount { return "- \(label): \(group.count)\(perDay(Double(group.count)))" }
        let measured = group.compactMap(\.value)
        guard let average = measured.mean else { return "- \(label): \(group.count) logged, none measured" }
        let total = measured.reduce(0, +)
        return "- \(label): \(group.count) logged, \(measured.count) measured, \(format(total)) total\(perDay(total)), \(format(average)) avg per measured"
    }

    private func sessionRow(_ sample: Sample) -> String {
        let when = InsightFormat.moment(sample.at, calendar)
        if isCount { return "- \(when)" }
        let value = sample.value.map(format) ?? metric.missing
        guard metric == .sleepAfterBottle else { return "- \(when): \(value)" }
        let amount = sample.filterValue.map { " (\(AskAnalyticsQuery.Metric.Dimension.volume.format($0, unitSystem)))" } ?? " (no amount)"
        return "- Bottle feed \(when)\(amount), then Sleep \(value)"
    }

    private static func bounded<Element>(_ title: String, _ rows: [Element], unit: String, render: (Element) -> String) -> [String] {
        let detail = rows.count > rowLimit ? " (latest \(rowLimit) of \(rows.count) shown; totals above include all \(unit))" : ""
        return ["\(title)\(detail):"] + rows.suffix(rowLimit).map(render)
    }

    private static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    static func hour(_ hour: Int) -> String {
        let clock = hour % 12 == 0 ? 12 : hour % 12
        return "\(clock) \(hour % 24 < 12 ? "AM" : "PM")"
    }

    private func format(_ value: Double) -> String { metric.dimension.format(value, unitSystem) }
}

extension AskAnalyticsResult {
    /// Compares one statistic with a baseline, from unrounded figures in this result's units.
    public func comparison(to baseline: AskAnalyticsResult, statistic: Statistic, projectingDays: Int? = nil) -> String {
        let phrase = { (result: AskAnalyticsResult) in
            statistic == .count ? "Number of \(result.metric.noun)" : "\(result.metric.title) \(statistic.phrase(count: result.isCount))"
        }
        guard problems.isEmpty else { return "Can't compare: this query is invalid. " + problems.joined(separator: " ") }
        guard baseline.problems.isEmpty else { return "Can't compare: the baseline query is invalid. " + baseline.problems.joined(separator: " ") }
        let dimension = statistic == .count ? .count : metric.dimension
        guard statistic == .count || dimension == baseline.metric.dimension else {
            return "Can't compare \(phrase(self)) with \(phrase(baseline)): one is \(dimension.name) and the other is \(baseline.metric.dimension.name)."
        }
        if let projectingDays {
            guard statistic == .perDay else { return "projectingDays works only with the perDay statistic." }
            guard (1...AskAnalyticsQuery.maximumDays).contains(projectingDays) else {
                return "projectingDays must be between 1 and \(AskAnalyticsQuery.maximumDays)."
            }
        }
        guard let current = value(statistic) else { return "No \(phrase(self)) for \(query.period.label): \(missingReason)." }
        guard let base = baseline.value(statistic) else {
            return "No \(phrase(baseline)) for the baseline \(baseline.query.period.label): \(baseline.missingReason)."
        }
        let format = { (value: Double) in dimension.format(value, unitSystem) }
        let difference = current - base
        let signed = { (value: Double) in (value > 0 ? "+" : value < 0 ? "-" : "") + format(abs(value)) }
        var lines = [
            "\(phrase(self)): \(format(current)) for \(query.period.label) vs. baseline \(format(base)) for \(baseline.query.period.label)"
                + (baseline.metric == metric ? "" : " (\(phrase(baseline)))") + ".",
            difference == 0 ? "Same as the baseline." : "\(difference > 0 ? "Higher" : "Lower") than the baseline by \(format(abs(difference))) (\(signed(difference))).",
        ]
        if base == 0 {
            lines.append("The baseline is zero, so the ratio and percent change are undefined.")
        } else {
            let ratio = current / base
            let change = (ratio - 1) * 100
            lines.append("Ratio \(String(format: "%.2f", ratio))× the baseline (\(InsightFormat.decimal(ratio * 100))% of it); change \(change > 0 ? "+" : "")\(InsightFormat.decimal(change))%.")
        }
        if let projectingDays {
            lines.append("Over \(projectingDays) \(projectingDays == 1 ? "day" : "days") that difference comes to \(signed(difference * Double(projectingDays))), "
                + "assuming every day matches each period's per-day figure.")
        }
        for (name, result) in [("This period", self), ("The baseline", baseline)] where statistic != .count && !result.isCount {
            let missing = result.samples.count { $0.value == nil }
            if missing > 0 { lines.append("\(name) has \(missing) of \(result.samples.count) \(result.metric.noun) \(result.metric.missing), not counted.") }
        }
        return lines.joined(separator: "\n")
    }

    private var missingReason: String {
        samples.isEmpty ? "no matching \(metric.noun) logged" : "none of the \(samples.count) \(metric.noun) has a value"
    }
}

extension AskAnalyticsResult.Statistic {
    func phrase(count: Bool) -> String {
        switch self {
        case .total: "total"
        case .perDay: "per day"
        case .average: count ? "average per day" : "average per measured session"
        case .median: count ? "median per day" : "median per measured session"
        case .minimum: count ? "lowest day" : "smallest measured session"
        case .maximum: count ? "highest day" : "largest measured session"
        case .count: "count"
        }
    }
}

extension AskAnalyticsQuery {
    static let maximumDays = 3660
    static let maxBottleToSleepGap = 2 * InsightTime.hour

    var hours: (start: Int, end: Int)? {
        guard startHour != nil || endHour != nil else { return nil }
        return (startHour ?? 0, endHour ?? 24)
    }

    func includesHour(_ hour: Int) -> Bool {
        guard let hours else { return true }
        return hours.start < hours.end ? (hours.start..<hours.end).contains(hour) : hour >= hours.start || hour < hours.end
    }

    var problems: [String] {
        var problems: [String] = []
        if !period.usesCalendarDays { problems.append("Use inclusive calendar dates for statistics. For rolling totals use get_recent_summary.") }
        if period.days > Self.maximumDays { problems.append("The period covers \(period.days) days; pick at most \(Self.maximumDays).") }
        if contents != nil, !metric.usesContents { problems.append("contents applies only to bottleVolume, bottleCount, and sleepAfterBottle, not \(metric.rawValue).") }
        if side != nil, !metric.usesSide { problems.append("side applies only to pumpingVolume, pumpingMinutes, and pumpingCount, not \(metric.rawValue).") }
        if let startHour, !(0...23).contains(startHour) { problems.append("startHour must be 0 to 23.") }
        if let endHour, !(0...24).contains(endHour) { problems.append("endHour must be 0 to 24.") }
        if let hours, hours.start == hours.end {
            problems.append("startHour and endHour name the same clock hour; leave both out for the whole day.")
        }
        if minimum != nil || maximum != nil {
            if metric.limitDimension == nil {
                problems.append("minimum and maximum apply to amounts or times, but \(metric.rawValue) is a count.")
            } else {
                for (name, limit) in [("minimum", minimum), ("maximum", maximum)] {
                    if let limit, !(limit.isFinite && (0...100_000).contains(limit)) { problems.append("\(name) must be a number from 0 to 100000.") }
                }
                if let minimum, let maximum, minimum > maximum { problems.append("minimum is above maximum.") }
            }
        }
        if let least = minimumSessionsPerDay, !(1...1000).contains(least) { problems.append("minimumSessionsPerDay must be 1 to 1000.") }
        return problems
    }

    func matchesLimits(_ units: UnitSystem) -> ((Double) -> Bool)? {
        guard let dimension = metric.limitDimension, minimum != nil || maximum != nil else { return nil }
        let stored = { (limit: Double) in
            dimension == .volume ? (units == .metric ? limit : DisplayUnit.fluidOunces.metric(from: limit)) : limit * InsightTime.minute
        }
        let low = minimum.map(stored) ?? -.infinity
        let high = maximum.map(stored) ?? .infinity
        let tolerance = 1e-6
        if strictLimits { return { $0 > low + tolerance && $0 < high - tolerance } }
        return { $0 >= low - tolerance && $0 <= high + tolerance }
    }
}

extension AskAnalyticsQuery.Metric {
    enum Dimension {
        case volume, duration, count

        var name: String {
            switch self {
            case .volume: "a volume"
            case .duration: "a time"
            case .count: "a count"
            }
        }

        func format(_ value: Double, _ units: UnitSystem) -> String {
            guard value.isFinite, abs(value) < 1e12 else { return "out of range" }
            return switch self {
            case .volume: InsightFormat.volume(value, units)
            case .duration: InsightFormat.duration(value)
            case .count: InsightFormat.decimal(value)
            }
        }
    }

    var dimension: Dimension {
        switch self {
        case .pumpingVolume, .bottleVolume: .volume
        case .sleepMinutes, .breastfeedMinutes, .pumpingMinutes, .sleepAfterBottle: .duration
        default: .count
        }
    }

    var limitDimension: Dimension? {
        self == .sleepAfterBottle ? .volume : dimension == .count ? nil : dimension
    }

    var usesContents: Bool { [.bottleVolume, .bottleCount, .sleepAfterBottle].contains(self) }
    var usesSide: Bool { [.pumpingVolume, .pumpingMinutes, .pumpingCount].contains(self) }

    var title: String {
        switch self {
        case .pumpingVolume: "Pumping volume"
        case .bottleVolume: "Bottle volume"
        case .sleepMinutes: "Sleep time"
        case .breastfeedMinutes: "Breastfeed time"
        case .pumpingMinutes: "Pumping time"
        case .sleepAfterBottle: "Sleep after a Bottle feed"
        default: noun.prefix(1).uppercased() + noun.dropFirst()
        }
    }

    var noun: String {
        switch self {
        case .pumpingVolume, .pumpingMinutes, .pumpingCount: "Pumping sessions"
        case .bottleVolume, .bottleCount: "Bottle feeds"
        case .sleepMinutes, .sleepCount: "Sleeps"
        case .breastfeedMinutes, .breastfeedCount: "Breastfeeds"
        case .wetDiapers: "wet diapers (wet or mixed)"
        case .dirtyDiapers: "dirty diapers (dirty or mixed)"
        case .sleepAfterBottle: "Bottle feeds followed by Sleep"
        case .diaperCount: "Diaper changes"
        case .measurementCount: "Measurements"
        case .customCount: "Custom entries"
        case .doseCount: "Doses"
        case .noteCount: "entries with a note"
        }
    }

    var missing: String {
        switch self {
        case .pumpingVolume, .bottleVolume: "without an amount"
        case .sleepMinutes: "still running"
        case .breastfeedMinutes, .pumpingMinutes: "without a finished timer"
        default: "without a value"
        }
    }
}

extension AskAnalyticsResult {
    init(problems: [String], query: AskAnalyticsQuery, unitSystem: UnitSystem, calendar: Calendar) {
        self.init(query: query, unitSystem: unitSystem, calendar: calendar, problems: problems, samples: [], days: [], dayDivisor: 0, notes: [])
    }

    init(query: AskAnalyticsQuery, entries: [Entry], unitSystem: UnitSystem, calendar: Calendar) {
        let period = query.period
        var notes: [String] = []
        var samples =
            if query.metric == .sleepAfterBottle {
                Self.bottleSleeps(entries, query, notes: &notes)
            } else if query.metric == .sleepMinutes {
                entries.compactMap { Self.sleepSample($0, query, calendar) }
            } else {
                entries.compactMap { Self.sample($0, query) }.filter { period.includes($0.at) }
            }
        if query.metric != .sleepMinutes {
            samples = samples.filter { query.includesHour(calendar.component(.hour, from: $0.at)) }
        }
        if let matches = query.matchesLimits(unitSystem) {
            let unchecked = samples.count { $0.filterValue == nil }
            if unchecked > 0 {
                notes.append("\(unchecked) \(query.metric == .sleepAfterBottle ? "Bottle feeds without an amount" : "\(query.metric.noun) \(query.metric.missing)") couldn't be checked against the limits and are left out.")
            }
            samples = samples.filter { $0.filterValue.map(matches) ?? false }
        }

        let first = CalendarDay(period.window.start, in: calendar)
        var days = (0..<period.days).map { first.adding(days: $0, in: calendar) }
        var divisor = period.days
        if let least = query.minimumSessionsPerDay {
            let counts = Dictionary(grouping: samples.flatMap { $0.days(in: calendar) }, by: { $0 }).mapValues(\.count)
            let kept = days.filter { counts[$0, default: 0] >= least }
            if kept.count < days.count {
                notes.append("\(days.count - kept.count) of \(days.count) days had fewer than \(least) matching \(query.metric.noun) and are left out; per-day figures divide by the \(kept.count) remaining.")
            }
            let keep = Set(kept)
            samples = samples.compactMap { $0.keeping(keep, in: calendar) }
            days = kept
            divisor = kept.count
        }
        if query.metric == .sleepCount { notes.append("Each Sleep counts on the day and hour it started.") }
        if query.metric == .sleepMinutes { notes.append("Sleep time includes only the portion asleep within the requested dates.") }
        self.init(query: query, unitSystem: unitSystem, calendar: calendar, problems: [], samples: samples, days: days, dayDivisor: divisor, notes: notes)
    }

    private static func sample(_ entry: Entry, _ query: AskAnalyticsQuery) -> Sample? {
        let counted = Sample(at: entry.startedAt, value: 1, filterValue: nil)
        let measured = { (value: Double?) in Sample(at: entry.startedAt, value: value, filterValue: value) }
        switch (query.metric, entry.payload) {
        case (.noteCount, _):
            return entry.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : counted
        case (.pumpingVolume, .pumping(let session)), (.pumpingMinutes, .pumping(let session)), (.pumpingCount, .pumping(let session)):
            if let side = query.side, !session.timing.breasts.contains(side), session.amounts[side] == nil { return nil }
            if query.metric == .pumpingCount { return counted }
            if query.metric == .pumpingVolume {
                let amounts = query.side.map { session.amounts[$0].map { [$0] } ?? [] } ?? Array(session.amounts.values)
                let total = amounts.reduce(0) { $0 + $1.milliliters }
                return measured(total > 0 ? total : nil)
            }
            guard let timer = session.timing.timer, let end = timer.endedAt else { return measured(nil) }
            let elapsed = query.side.map { timer.elapsed(on: $0, at: end) } ?? timer.elapsed(at: end)
            return measured(elapsed > 0 ? elapsed : nil)
        case (.bottleVolume, .bottle(let bottle)), (.bottleCount, .bottle(let bottle)):
            if let contents = query.contents, bottle.contents != contents { return nil }
            if query.metric == .bottleCount { return counted }
            var sample = measured(bottle.recordedMilliliters)
            sample.contents = bottle.contents
            return sample
        case (.breastfeedCount, .breastfeed): return counted
        case (.breastfeedMinutes, .breastfeed(let feed)):
            guard let timer = feed.timing.timer, let end = timer.endedAt else { return measured(nil) }
            return measured(timer.elapsed(at: end))
        case (.sleepCount, .sleep): return counted
        case (.wetDiapers, .diaper(let change)): return change.contents == .dirty ? nil : counted
        case (.dirtyDiapers, .diaper(let change)): return change.contents == .wet ? nil : counted
        case (.diaperCount, .diaper), (.measurementCount, .measurement), (.customCount, .custom), (.doseCount, .dose): return counted
        default: return nil
        }
    }

    private static func sleepSample(_ entry: Entry, _ query: AskAnalyticsQuery, _ calendar: Calendar) -> Sample? {
        guard case .sleep(let sleep) = entry.payload else { return nil }
        let window = query.period.window
        var start = max(window.start, sleep.start)
        let end = min(window.end, sleep.end ?? window.end)
        let resolution: Calendar.Component = query.hours != nil || query.group == .hour || query.group == .daypart ? .hour : .day
        var segments: [DateInterval] = []
        while start < end {
            let next = min(end, calendar.dateInterval(of: resolution, for: start)!.end)
            if query.includesHour(calendar.component(.hour, from: start)) {
                segments.append(DateInterval(start: start, end: next))
            }
            start = next
        }
        return Sample.sleep(segments, duration: sleep.end.map { $0.timeIntervalSince(sleep.start) })
    }

    private static func bottleSleeps(_ entries: [Entry], _ query: AskAnalyticsQuery, notes: inout [String]) -> [Sample] {
        let period = query.period
        let feeds = entries.filter { $0.kind == .bottle || $0.kind == .breastfeed }
        let sleeps = entries.compactMap { entry -> Sleep? in
            guard case .sleep(let sleep) = entry.payload, sleep.end != nil, period.includes(sleep.start) else { return nil }
            return sleep
        }
        var paired = Set<EntryID>()
        var samples: [Sample] = []
        var next = 0
        for sleep in sleeps {
            while next < feeds.count, feeds[next].startedAt <= sleep.start { next += 1 }
            guard next > 0 else { continue }
            let feed = feeds[next - 1]
            guard case .bottle(let bottle) = feed.payload,
                period.includes(feed.startedAt), !paired.contains(feed.id),
                (0...AskAnalyticsQuery.maxBottleToSleepGap).contains(sleep.start.timeIntervalSince(bottle.end ?? bottle.at))
            else { continue }
            paired.insert(feed.id)
            if let contents = query.contents, bottle.contents != contents { continue }
            samples.append(Sample(at: feed.startedAt, value: sleep.end!.timeIntervalSince(sleep.start), filterValue: bottle.recordedMilliliters))
        }
        let bottles = feeds.count { $0.kind == .bottle && period.includes($0.startedAt) }
        notes.append(
            "Pairing: each completed Sleep that started in the period is matched to the Feed right before it, when that Feed is a Bottle feed "
                + "in the period that ended at most 2h before the Sleep began; each Bottle feed pairs once. Before filtering, "
                + "\(paired.count) of \(bottles) Bottle feeds and \(paired.count) of \(sleeps.count) completed Sleeps paired. Values are the Sleep's length."
        )
        return samples
    }
}

extension BottleFeed {
    fileprivate var recordedMilliliters: Double? { amount.map(\.milliliters).flatMap { $0 > 0 ? $0 : nil } }
}

extension BabyLog {
    public func askAnalytics(for babyID: BabyID, query: AskAnalyticsQuery, unitSystem: UnitSystem, calendar: Calendar) throws -> AskAnalyticsResult {
        let problems = query.problems
        guard problems.isEmpty else { return AskAnalyticsResult(problems: problems, query: query, unitSystem: unitSystem, calendar: calendar) }
        let timeline = try insightTimeline(for: babyID, unitSystem: unitSystem, calendar: calendar, reading: query.period.window)
        return AskAnalyticsResult(query: query, entries: timeline.entries, unitSystem: unitSystem, calendar: calendar)
    }
}
