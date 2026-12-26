import Foundation

/// Totals for one Baby. Volumes are milliliters and times are seconds; `formattedForTool` reads them in the Member's units.
public struct AskSummary: Hashable, Sendable {
    public let period: AskSummaryPeriod
    public var days: Int { period.days }
    public var window: DateInterval { period.window }
    public var unitSystem: UnitSystem
    public var breastfeeds: Int
    public var bottleFeeds: Int
    public var measuredBottles: Int
    public var bottleMilliliters: Double
    public var sleep: TimeInterval
    public var longestSleep: TimeInterval?
    /// Wet and mixed.
    public var wetDiapers: Int
    /// Dirty and mixed.
    public var dirtyDiapers: Int
    public var diaperChanges: Int
    public var pumpingSessions: Int
    public var measuredPumpingSessions: Int
    public var pumpedMilliliters: Double
    public var doses: Int
    public var customEntries: Int
    public var notes: Int

    public var feeds: Int { breastfeeds + bottleFeeds }

    public var formattedForTool: String {
        let perDay = { (value: Double) in InsightFormat.rate(value / Double(days)) }
        var lines = ["\(period.label):"]
        var feedLine = "Feeds \(feeds) (\(perDay(Double(feeds)))/day; \(breastfeeds) Breastfeeds, \(bottleFeeds) Bottle feeds"
        if measuredBottles > 0 {
            feedLine += ", avg \(InsightFormat.volume(bottleMilliliters / Double(measuredBottles), unitSystem)) per measured bottle"
        }
        lines.append(feedLine + ")")
        let longest = longestSleep.map { ", longest \(InsightFormat.duration($0))" } ?? ""
        lines.append("Sleep \(InsightFormat.duration(sleep / Double(days)))/day\(longest)")
        lines.append("Diapers \(diaperChanges) (\(perDay(Double(diaperChanges)))/day; \(wetDiapers) wet, \(dirtyDiapers) dirty)")
        lines.append(pumpingLine)
        lines.append("Doses \(doses), Custom \(customEntries), Notes \(notes)")
        return lines.joined(separator: "\n")
    }

    private var pumpingLine: String {
        guard pumpingSessions > 0 else { return "Pumping: no sessions logged" }
        let sessions = "Pumping \(pumpingSessions) \(pumpingSessions == 1 ? "session" : "sessions")"
        guard measuredPumpingSessions > 0 else { return "\(sessions), no amounts recorded" }
        let volume = { InsightFormat.volume($0, unitSystem) }
        var line = "\(sessions) total, \(measuredPumpingSessions) measured. Pumped \(volume(pumpedMilliliters)) total, "
            + "avg \(volume(pumpedMilliliters / Double(days))) per day, "
            + "avg \(volume(pumpedMilliliters / Double(measuredPumpingSessions))) per measured session"
        let missing = pumpingSessions - measuredPumpingSessions
        if missing > 0 { line += " (\(missing) without an amount, excluded from the session average)" }
        return line
    }
}

/// Rolling summaries cover (start, now]. Calendar dates include the first midnight and exclude the next day's midnight.
public struct AskSummaryPeriod: Hashable, Sendable {
    private enum Bounds: Hashable, Sendable { case rolling, wholeDays, throughNow }

    public let window: DateInterval
    public let days: Int
    let label: String
    private let bounds: Bounds
    var usesCalendarDays: Bool { bounds != .rolling }

    init(lastDays days: Int, now: Date, calendar: Calendar) {
        self.days = days
        window = DateInterval(start: now - Double(days) * InsightTime.day, end: now)
        bounds = .rolling
        label = "Last \(days) \(days == 1 ? "day" : "days") (\(InsightFormat.rangeWithYear(window.start, now, calendar)))"
    }

    /// Both YYYY-MM-DD dates are inclusive, in the member's time zone. Today includes entries through now.
    public init(startDate: String, endDate: String, now: Date, calendar: Calendar) throws(AskDateRangeError) {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = calendar.timeZone
        let (first, last) = (try Self.day(startDate, local), try Self.day(endDate, local))
        let today = CalendarDay(now, in: local)
        guard first <= last else { throw .reversed(start: Self.text(first), end: Self.text(last)) }
        guard last <= today else { throw .future(Self.text(last), today: Self.text(today)) }

        let start = first.startOfDay(in: local)
        let end = last.startOfDay(in: local)
        let throughNow = last == today
        bounds = throughNow ? .throughNow : .wholeDays
        window = DateInterval(start: start, end: throughNow ? now : last.adding(days: 1, in: local).startOfDay(in: local))
        days = local.ordinality(of: .day, in: .era, for: end)! - local.ordinality(of: .day, in: .era, for: start)! + 1
        let dates = InsightFormat.rangeWithYear(start, end, local)
        label = "\(dates) (\(days) \(days == 1 ? "day" : "days")\(throughNow ? ", today up to now" : ""))"
    }

    func includes(_ moment: Date) -> Bool {
        switch bounds {
        case .rolling: window.covers(moment)
        case .wholeDays: window.containsDayMoment(moment)
        case .throughNow: window.start <= moment && moment <= window.end
        }
    }

    private static func day(_ text: String, _ calendar: Calendar) throws(AskDateRangeError) -> CalendarDay {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let match = trimmed.wholeMatch(of: /([0-9]{4})-([0-9]{2})-([0-9]{2})/),
            let year = Int(match.1), let month = Int(match.2), let day = Int(match.3)
        else { throw .malformed(text) }
        guard
            let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)),
            CalendarDay(noon, in: calendar) == CalendarDay(year: year, month: month, day: day)
        else { throw .impossible(trimmed) }
        return CalendarDay(year: year, month: month, day: day)
    }

    private static func text(_ day: CalendarDay) -> String {
        String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
    }
}

/// Why get_date_summary can't answer; the description goes back to the model so it can ask again.
public enum AskDateRangeError: Error, Hashable, Sendable, CustomStringConvertible {
    case malformed(String)
    case impossible(String)
    case reversed(start: String, end: String)
    case future(String, today: String)

    public var description: String {
        switch self {
        case .malformed: "Use YYYY-MM-DD for each date."
        case .impossible(let text): "\(text) is not a real calendar date. Check the month and day."
        case .reversed(let start, let end): "startDate \(start) is after endDate \(end). Put the earlier date first."
        case .future(let text, let today): "\(text) is after today (\(today)), so nothing is logged then. Use dates up to \(today)."
        }
    }
}

/// How far apart Feeds, wake windows, and Sleep stretches were. Times are seconds; `nil` with too little to say.
public struct AskIntervals: Hashable, Sendable {
    public var days: Int
    public var feedIntervalAverage: TimeInterval?
    public var feedIntervalMedian: TimeInterval?
    public var feedIntervalShortest: TimeInterval?
    public var feedIntervalLongest: TimeInterval?
    /// From one Breastfeed's start to the next, ignoring Bottle feeds between them.
    public var breastfeedIntervalAverage: TimeInterval?
    public var breastfeedIntervalMedian: TimeInterval?
    /// From one Bottle feed's start to the next, ignoring Breastfeeds between them.
    public var bottleIntervalAverage: TimeInterval?
    public var bottleIntervalMedian: TimeInterval?
    public var lastFeedAt: Date?
    public var sinceLastFeed: TimeInterval?
    public var wakeWindowAverage: TimeInterval?
    public var sleepStretchAverage: TimeInterval?
    public var longestNightSleep: TimeInterval?
    var calendar: Calendar

    public var formattedForTool: String {
        func text(_ value: TimeInterval?) -> String { value.map(InsightFormat.duration) ?? "n/a" }
        var lines = [
            "Last \(days) days:",
            "Bottle feeds only: avg \(text(bottleIntervalAverage)), median \(text(bottleIntervalMedian))",
            "Breastfeeds only: avg \(text(breastfeedIntervalAverage)), median \(text(breastfeedIntervalMedian))",
            "All Feeds combined: avg \(text(feedIntervalAverage)), median \(text(feedIntervalMedian)), "
                + "shortest \(text(feedIntervalShortest)), longest \(text(feedIntervalLongest))",
        ]
        if let lastFeedAt, let sinceLastFeed {
            lines.append("Last Feed \(InsightFormat.moment(lastFeedAt, calendar)) (\(InsightFormat.duration(sinceLastFeed)) ago)")
        }
        lines.append("Daytime wake window avg \(text(wakeWindowAverage))")
        lines.append("Sleep stretch avg \(text(sleepStretchAverage)), longest night \(text(longestNightSleep))")
        return lines.joined(separator: "\n")
    }
}

public struct AskTrendRow: Hashable, Sendable {
    public var name: String
    public var recent: String
    public var prior: String
    /// Such as "+12%", or "+8 pts" for a share.
    public var change: String
    /// Whether the change is big enough to be an Insight.
    public var isNotable: Bool
}

/// The last 7 days against the 7 before, for every metric with enough logged in both weeks.
public struct AskTrends: Hashable, Sendable {
    public var rows: [AskTrendRow]
    public var windowLabel: String

    public var formattedForTool: String {
        guard !rows.isEmpty else { return "Not enough logged in the last 14 days to compare weeks." }
        let lines = rows.map { "\($0.name): \($0.recent) vs. \($0.prior) (\($0.change)\($0.isNotable ? ", notable" : ""))" }
        return (["Last 7 days vs. prior 7 days (\(windowLabel)):"] + lines).joined(separator: "\n")
    }
}

public struct AskEntryItem: Hashable, Sendable, Identifiable {
    public var id: EntryID
    public var kind: EntryKind
    public var at: Date
    /// Such as "Bottle feed, 85 mL formula", in the Member's units.
    public var details: String
    public var notes: String
    var calendar: Calendar

    public var formattedForTool: String {
        let note = notes.isEmpty ? "" : " | note: \(notes)"
        return "\(InsightFormat.moment(at, calendar)) \(details)\(note)"
    }
}

public struct AskNoteItem: Hashable, Sendable, Identifiable {
    public var id: EntryID
    public var kind: EntryKind
    public var at: Date
    public var text: String
    var calendar: Calendar

    public var formattedForTool: String {
        "\(InsightFormat.moment(at, calendar)) (\(kind == .note ? "Note" : "on a \(kind.askName)")): \(text)"
    }
}

public struct AskMeasurementItem: Hashable, Sendable, Identifiable {
    public var id: EntryID
    public var kind: MeasurementKind
    public var at: Date
    /// Kilograms or centimeters.
    public var value: Double
    public var formattedValue: String
    /// Between 0 and 100. `nil` outside the reference tables.
    public var percentile: Double?
    public var standard: GrowthStandard?
    var calendar: Calendar

    public var formattedForTool: String {
        var text = "\(kind.askName) \(formattedValue) on \(InsightFormat.day(at, calendar))"
        if let percentile, let standard {
            text += " (\(standard.rawValue.uppercased()) \(Int(percentile.rounded()))th percentile)"
        }
        return text
    }
}

public struct AskGrowthSummary: Hashable, Sendable {
    /// Such as "3 months, 2 days". `nil` on the day of birth.
    public var age: String?
    /// Whether ages and percentiles count from the due date.
    public var usesCorrectedAge: Bool
    /// The newest Measurement of each kind.
    public var latest: [AskMeasurementItem]
    /// Newest first, up to 9.
    public var recent: [AskMeasurementItem]

    public var formattedForTool: String {
        guard !recent.isEmpty else { return "No Measurements logged." }
        var lines = ["Age: \(age ?? "newborn")\(usesCorrectedAge ? " (Corrected age)" : "")", "Latest:"]
        lines += latest.map { "- \($0.formattedForTool)" }
        let earlier = recent.filter { !latest.contains($0) }
        if !earlier.isEmpty {
            lines.append("Earlier:")
            lines += earlier.map { "- \($0.formattedForTool)" }
        }
        return lines.joined(separator: "\n")
    }
}

public struct AskMedicationSummary: Hashable, Sendable, Identifiable {
    public var id: MedicationID
    public var name: String
    public var unit: MedicationUnit
    public var isArchived: Bool
    public var doses: Int
    public var daysWithDose: Int
    public var days: Int
    /// `nil` when no Dose recorded an amount.
    public var totalAmount: Double?
    public var lastDoseAt: Date?
    var calendar: Calendar

    public var formattedForTool: String {
        var text = "\(name)\(isArchived ? " (archived)" : ""): \(doses) Doses on \(daysWithDose) of \(days) days"
        if let totalAmount { text += ", \(InsightFormat.amount(totalAmount, maxFractionDigits: 2)) \(unit.askSymbol) total" }
        if let lastDoseAt { text += ", last \(InsightFormat.moment(lastDoseAt, calendar))" }
        return text
    }
}

public struct AskCustomCategorySummary: Hashable, Sendable, Identifiable {
    public var id: CustomCategoryID
    public var name: String
    public var entries: Int
    public var daysLogged: Int
    public var days: Int
    public var totalDuration: TimeInterval
    /// `nil` when the category tracks no number, or none was recorded.
    public var totalValue: Double?
    public var unit: String?

    public var formattedForTool: String {
        var text = "\(name): \(entries) on \(daysLogged) of \(days) days"
        if totalDuration > 0 { text += ", \(InsightFormat.duration(totalDuration)) total" }
        if let totalValue { text += ", \(InsightFormat.amount(totalValue, maxFractionDigits: 6))\(unit.map { " \($0)" } ?? "") total" }
        return text
    }
}

extension BabyLog {
    private func askTimeline(_ babyID: BabyID, _ unitSystem: UnitSystem, _ calendar: Calendar) throws -> InsightTimeline {
        try insightTimeline(for: babyID, unitSystem: unitSystem, calendar: calendar)
    }

    private func askDays(_ days: Int) -> Int {
        min(max(days, 1), InsightTimeline.lookbackDays)
    }

    private static func windowDayBucket(_ moment: Date, in window: DateInterval, days: Int) -> Int {
        let elapsed = max(0, moment.timeIntervalSince(window.start))
        return min(Int(floor(elapsed / InsightTime.day)), max(0, days - 1))
    }

    public func askSummary(for babyID: BabyID, days: Int = 7, unitSystem: UnitSystem = .metric, calendar: Calendar = .current) throws -> AskSummary {
        let period = AskSummaryPeriod(lastDays: askDays(days), now: now, calendar: calendar)
        return try askSummary(for: babyID, period: period, unitSystem: unitSystem, calendar: calendar)
    }

    public func askSummary(for babyID: BabyID, period: AskSummaryPeriod, unitSystem: UnitSystem = .metric, calendar: Calendar = .current) throws -> AskSummary {
        let window = period.window
        let timeline = try insightTimeline(for: babyID, unitSystem: unitSystem, calendar: calendar, reading: window)
        let bottles = timeline.bottles.filter { period.includes($0.at) }
        let measured = bottles.compactMap(\.milliliters)
        let diapers = timeline.diapers.filter { period.includes($0.at) }
        let pumps = timeline.pumps.filter { period.includes($0.at) }
        let pumped = pumps.compactMap(\.milliliters)
        let inWindow = timeline.entries.filter { period.includes($0.startedAt) }
        return AskSummary(
            period: period,
            unitSystem: unitSystem,
            breastfeeds: timeline.feeds.filter { !$0.isBottle && period.includes($0.at) }.count,
            bottleFeeds: bottles.count,
            measuredBottles: measured.count,
            bottleMilliliters: measured.reduce(0, +),
            sleep: timeline.sleepTime(in: window),
            longestSleep: timeline.sleeps.filter { period.includes($0.start) }.compactMap(\.duration).max(),
            wetDiapers: diapers.filter(\.isWet).count,
            dirtyDiapers: diapers.filter(\.isDirty).count,
            diaperChanges: diapers.count,
            pumpingSessions: pumps.count,
            measuredPumpingSessions: pumped.count,
            pumpedMilliliters: pumped.reduce(0, +),
            doses: inWindow.filter { $0.kind == .dose }.count,
            customEntries: inWindow.filter { $0.kind == .custom }.count,
            notes: inWindow.filter { !$0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        )
    }

    public func askIntervals(for babyID: BabyID, days: Int = 14, calendar: Calendar = .current) throws -> AskIntervals {
        let timeline = try askTimeline(babyID, .metric, calendar)
        let days = askDays(days)
        let window = timeline.trailing(days: days, endingAt: now)
        let intervals = timeline.feedIntervals(endingIn: window)
        let breastfeeds = timeline.feedIntervals(endingIn: window, bottles: false)
        let bottles = timeline.feedIntervals(endingIn: window, bottles: true)
        let lastFeed = timeline.feeds.last?.at
        let stretches = timeline.sleeps.filter { window.covers($0.start) }
        return AskIntervals(
            days: days,
            feedIntervalAverage: intervals.mean,
            feedIntervalMedian: intervals.median,
            feedIntervalShortest: intervals.min(),
            feedIntervalLongest: intervals.max(),
            breastfeedIntervalAverage: breastfeeds.mean,
            breastfeedIntervalMedian: breastfeeds.median,
            bottleIntervalAverage: bottles.mean,
            bottleIntervalMedian: bottles.median,
            lastFeedAt: lastFeed,
            sinceLastFeed: lastFeed.map { now.timeIntervalSince($0) },
            wakeWindowAverage: timeline.wakeWindows(endingIn: window).mean,
            sleepStretchAverage: stretches.compactMap(\.duration).mean,
            longestNightSleep: stretches.filter { timeline.isNight($0.start) }.compactMap(\.duration).max(),
            calendar: calendar
        )
    }

    public func askTrends(for babyID: BabyID, unitSystem: UnitSystem = .metric, calendar: Calendar = .current) throws -> AskTrends {
        let timeline = try askTimeline(babyID, unitSystem, calendar)
        let rows = timeline.trendComparisons().map { comparison in
            let metric = comparison.metric
            let change =
                if metric == .breastfeedSide {
                    "\(comparison.change >= 0 ? "+" : "")\(Int((comparison.change * 100).rounded())) pts"
                } else if comparison.relativeChange.isFinite {
                    "\(comparison.change >= 0 ? "+" : "")\(Int((comparison.relativeChange * 100).rounded()))%"
                } else {
                    "new"
                }
            return AskTrendRow(
                name: metric.name,
                recent: metric.format(comparison.recent.value, unitSystem),
                prior: metric.format(comparison.prior.value, unitSystem),
                change: change,
                isNotable: comparison.isMaterial
            )
        }
        let window = DateInterval(start: timeline.priorWeek.start, end: timeline.recentWeek.end)
        return AskTrends(rows: rows, windowLabel: InsightFormat.range(window, calendar))
    }

    public func askRecentEntries(
        for babyID: BabyID,
        kind: EntryKind? = nil,
        days: Int = 7,
        limit: Int = 20,
        unitSystem: UnitSystem = .metric,
        calendar: Calendar = .current
    ) throws -> [AskEntryItem] {
        guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        let from = now - Double(askDays(days)) * InsightTime.day
        let medications = Dictionary(try medications(in: baby.familyID, includeArchived: true).map { ($0.id, $0) }) { first, _ in first }
        let categories = Dictionary(try values(of: CustomCategory.self, in: baby.familyID).map { ($0.id, $0) }) { first, _ in first }
        return try entries(for: babyID, kind: kind, from: from).prefix(min(max(limit, 1), 50)).map { entry in
            AskEntryItem(
                id: entry.id,
                kind: entry.kind,
                at: entry.startedAt,
                details: entry.payload.askDetails(unitSystem, medications: medications, categories: categories),
                notes: entry.notes.trimmingCharacters(in: .whitespacesAndNewlines),
                calendar: calendar
            )
        }
    }

    /// Notes, and Entries' notes, newest first. A `query` matches ignoring case and accents; `nil` or blank matches every Note.
    func recentNotes(for babyID: BabyID, days: Int, maxCount: Int) throws -> [AskNoteItem] {
        let from = now - Double(max(0, days)) * InsightTime.day
        let noted = try entries(for: babyID, from: from).compactMap { entry -> AskNoteItem? in
            let text = entry.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return AskNoteItem(id: entry.id, kind: entry.kind, at: entry.startedAt, text: text, calendar: .current)
        }
        return Array(noted.prefix(max(0, maxCount)))
    }

    public func askSearchNotes(
        for babyID: BabyID,
        query: String? = nil,
        days: Int = 30,
        limit: Int = 15,
        calendar: Calendar = .current
    ) throws -> [AskNoteItem] {
        let query = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let notes = try recentNotes(for: babyID, days: askDays(days), maxCount: .max)
        let matches = notes.filter { query.isEmpty || $0.text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        return matches.prefix(min(max(limit, 1), 50)).map {
            AskNoteItem(id: $0.id, kind: $0.kind, at: $0.at, text: $0.text, calendar: calendar)
        }
    }

    public func askGrowth(for babyID: BabyID, unitSystem: UnitSystem = .metric, calendar: Calendar = .current) throws -> AskGrowthSummary {
        guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        let items = try entries(for: babyID, kind: .measurement).compactMap { entry -> AskMeasurementItem? in
            guard case .measurement(let measurement) = entry.payload else { return nil }
            let age = Double(baby.growthAge(at: measurement.at, calendar: calendar).chartedDays)
            return AskMeasurementItem(
                id: entry.id,
                kind: measurement.kind,
                at: measurement.at,
                value: measurement.value,
                formattedValue: measurement.askValue(unitSystem),
                percentile: baby.percentile(of: measurement, calendar: calendar)?.value,
                standard: GrowthReferences.bundled.standard(atAgeInDays: age),
                calendar: calendar
            )
        }
        let latest = MeasurementKind.allCases.compactMap { kind in items.first { $0.kind == kind } }
        let corrected = baby.correctedAge(at: now, calendar: calendar)
        return AskGrowthSummary(
            age: (corrected ?? baby.age(at: now, calendar: calendar)).formattedComponents(calendar: calendar),
            usesCorrectedAge: corrected != nil,
            latest: latest,
            recent: Array(items.prefix(9))
        )
    }

    /// Every Medication with a Dose for this Baby in the window, and every one still offered, by name.
    public func askMedications(for babyID: BabyID, days: Int = 14, calendar: Calendar = .current) throws -> [AskMedicationSummary] {
        let timeline = try askTimeline(babyID, .metric, calendar)
        let days = askDays(days)
        let window = timeline.trailing(days: days, endingAt: now)
        let doses = timeline.entries.compactMap { entry -> Dose? in
            guard case .dose(let dose) = entry.payload, window.covers(dose.at) else { return nil }
            return dose
        }
        return timeline.medications.values
            .filter { medication in !medication.isArchived || doses.contains { $0.medicationID == medication.id } }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { medication in
                let given = doses.filter { $0.medicationID == medication.id }
                let amounts = given.compactMap(\.amount)
                return AskMedicationSummary(
                    id: medication.id,
                    name: medication.name,
                    unit: medication.unit,
                    isArchived: medication.isArchived,
                    doses: given.count,
                    daysWithDose: Set(given.map { Self.windowDayBucket($0.at, in: window, days: days) }).count,
                    days: days,
                    totalAmount: amounts.isEmpty ? nil : amounts.reduce(0, +),
                    lastDoseAt: given.map(\.at).max(),
                    calendar: calendar
                )
            }
    }

    /// Every active Custom category, and any deleted one logged in the window, by name.
    public func askCustomCategories(for babyID: BabyID, days: Int = 14, calendar: Calendar = .current) throws -> [AskCustomCategorySummary] {
        let timeline = try askTimeline(babyID, .metric, calendar)
        let days = askDays(days)
        let window = timeline.trailing(days: days, endingAt: now)
        let logged = timeline.entries.compactMap { entry -> CustomEntry? in
            guard case .custom(let custom) = entry.payload, window.covers(custom.timing.start) else { return nil }
            return custom
        }
        return timeline.categories.values
            .filter { category in category.deletedAt == nil || logged.contains { $0.categoryID == category.id } }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { category in
                let mine = logged.filter { $0.categoryID == category.id }
                let values = mine.compactMap(\.value)
                let duration = mine.reduce(0.0) { total, entry in
                    guard case .timed(let start, let end?) = entry.timing else { return total }
                    return total + end.timeIntervalSince(start)
                }
                return AskCustomCategorySummary(
                    id: category.id,
                    name: category.name,
                    entries: mine.count,
                    daysLogged: Set(mine.map { Self.windowDayBucket($0.timing.start, in: window, days: days) }).count,
                    days: days,
                    totalDuration: duration,
                    totalValue: category.tracksNumber && !values.isEmpty ? values.reduce(0, +) : nil,
                    unit: category.unit
                )
            }
    }

    /// Three or four questions about what this Baby's log actually holds, led by the Highlight's routine.
    public func askStarterQuestions(for babyID: BabyID, unitSystem: UnitSystem = .metric, calendar: Calendar = .current) throws -> [String] {
        let timeline = try askTimeline(babyID, unitSystem, calendar)
        let name = timeline.baby.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "the baby" : timeline.baby.name
        let week = timeline.recentWeek
        var questions: [String] = []

        switch timeline.highlight(dismissals: []).map(\.routine) {
        case .sleep?: questions.append("How has \(name)'s Sleep changed over the last two weeks?")
        case .feeding?: questions.append("How has \(name)'s feeding changed over the last two weeks?")
        case .diapers?: questions.append("How many wet diapers has \(name) had each day this week?")
        case .pumping?, nil: break
        }
        if timeline.feedIntervals(endingIn: week).count >= 6 {
            questions.append("How far apart have \(name)'s Feeds been this week?")
        }
        if timeline.sleeps.filter({ $0.end != nil && timeline.isNight($0.start) && week.covers($0.start) }).count >= 3 {
            questions.append("What was \(name)'s longest night Sleep stretch this week?")
        }
        if timeline.bottles.filter({ week.covers($0.at) && $0.milliliters != nil }).count >= 4 {
            questions.append("How much has \(name) been taking per Bottle feed lately?")
        }
        if timeline.pumps.contains(where: { week.covers($0.at) && $0.milliliters != nil }) {
            questions.append("How much did I pump for \(name) in the last 7 days?")
        }
        if !(try recentNotes(for: babyID, days: 14, maxCount: 1)).isEmpty {
            questions.append("What have we noted about \(name) in the last two weeks?")
        }
        if !(try entries(for: babyID, kind: .measurement)).isEmpty {
            questions.append("Where is \(name)'s weight on the growth chart?")
        }
        questions += [
            "What did we log for \(name) today?",
            "How many Feeds has \(name) had in the last 24 hours?",
            "When was \(name)'s last Diaper change?",
        ]
        var seen = Set<String>()
        return Array(questions.filter { seen.insert($0).inserted }.prefix(4))
    }
}

extension EntryKind {
    var askName: String {
        switch self {
        case .diaper: "Diaper change"
        case .breastfeed: "Breastfeed"
        case .bottle: "Bottle feed"
        case .pumping: "Pumping session"
        case .sleep: "Sleep"
        case .measurement: "Measurement"
        case .custom: "Custom category"
        case .dose: "Dose"
        case .note: "Note"
        }
    }
}

extension MeasurementKind {
    var askName: String {
        switch self {
        case .weight: "Weight"
        case .height: "Height"
        case .headCircumference: "Head circumference"
        }
    }
}

extension MedicationUnit {
    var askSymbol: String {
        switch self {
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
}

extension BabyMeasurement {
    func askValue(_ units: UnitSystem) -> String {
        switch units.entryFormat(for: kind) {
        case .poundsOunces:
            let weight = PoundsOunces(kilograms: value)
            return "\(weight.pounds) lb \(InsightFormat.decimal(weight.ounces)) oz"
        case .single(let unit):
            let symbol =
                switch unit {
                case .kilograms: "kg"
                case .pounds: "lb"
                case .centimeters: "cm"
                case .inches: "in"
                case .milliliters: "mL"
                case .fluidOunces: "oz"
                }
            let shown = unit.value(fromMetric: value)
            return "\(unit == .kilograms ? String(format: "%.2f", shown) : InsightFormat.decimal(shown)) \(symbol)"
        }
    }
}

extension EntryPayload {
    func askDetails(_ units: UnitSystem, medications: [MedicationID: Medication], categories: [CustomCategoryID: CustomCategory]) -> String {
        let running = isRunning ? ", running" : ""
        switch self {
        case .diaper(let change):
            return "Diaper change, \(change.contents == .both ? "mixed" : change.contents.rawValue)"
        case .breastfeed(let feed):
            guard let timer = feed.timing.timer, let end = timer.endedAt else {
                return "Breastfeed, \(feed.timing.breasts.map(\.rawValue).joined(separator: " then "))\(running)"
            }
            let (left, right) = (timer.elapsed(on: .left, at: end), timer.elapsed(on: .right, at: end))
            return "Breastfeed \(InsightFormat.duration(left + right)) (left \(InsightFormat.duration(left)), right \(InsightFormat.duration(right)))"
        case .bottle(let bottle):
            let amount = bottle.amount.map { " \(InsightFormat.volume($0.milliliters, units))" } ?? ""
            return "Bottle feed\(amount)\(bottle.contents.map { " \($0.phrase)" } ?? "")"
        case .pumping(let session):
            let total = session.amounts.values.reduce(0) { $0 + $1.milliliters }
            return "Pumping session\(total > 0 ? " \(InsightFormat.volume(total, units))" : "")\(running)"
        case .sleep(let sleep):
            let length = sleep.end.map { " \(InsightFormat.duration($0.timeIntervalSince(sleep.start)))" } ?? ""
            return "Sleep\(length)\(sleep.location.map { ", \($0.rawValue)" } ?? "")\(running)"
        case .measurement(let measurement):
            return "\(measurement.kind.askName) \(measurement.askValue(units))"
        case .custom(let custom):
            let category = categories[custom.categoryID]
            var text = category?.name ?? "Custom category"
            if case .timed(let start, let end?) = custom.timing { text += " \(InsightFormat.duration(end.timeIntervalSince(start)))" }
            if let value = custom.value { text += " \(InsightFormat.amount(value, maxFractionDigits: 6))\(category?.unit.map { " \($0)" } ?? "")" }
            return text + running
        case .dose(let dose):
            let medication = medications[dose.medicationID]
            let amount = dose.amount.map { " \(InsightFormat.amount($0, maxFractionDigits: 2)) \(medication?.unit.askSymbol ?? "")" } ?? ""
            return "Dose of \(medication?.name ?? "a Medication")\(amount)"
        case .note:
            return "Note"
        }
    }
}

extension BottleContents {
    var phrase: String {
        switch self {
        case .breastMilk: "breast milk"
        case .formula: "formula"
        case .mixed: "mixed"
        }
    }
}
