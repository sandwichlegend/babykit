import Foundation

/// What happened in one day: per-kind counts, Bottle & Pumping volumes, Breastfeed & Sleep totals,
/// 3-way Diaper breakdown, and per-category Custom totals.
public struct DaySummary: Hashable, Sendable {
    public var breastfeeds: Int
    public var breastfeedDuration: TimeInterval
    public var bottleFeeds: Int
    /// The amounts the day's Bottle feeds recorded, added up. `nil` when none recorded one.
    public var bottleVolume: Volume?
    public var wetDiapers: Int
    public var dirtyDiapers: Int
    public var bothDiapers: Int
    public var pumpingSessions: Int
    /// The amounts the day's Pumping sessions recorded, added up. `nil` when none recorded one.
    public var pumpedVolume: Volume?
    public var measurements: Int
    public var customEntries: Int
    /// Logged custom categories for the day, sorted by name.
    public var custom: [CustomCategorySummary]
    public var sleepCount: Int
    /// Only the part of each Sleep that falls inside the day.
    public var sleep: TimeInterval

    public var diaperChanges: Int {
        wetDiapers + dirtyDiapers + bothDiapers
    }

    public init(
        breastfeeds: Int = 0,
        breastfeedDuration: TimeInterval = 0,
        bottleFeeds: Int = 0,
        bottleVolume: Volume? = nil,
        wetDiapers: Int = 0,
        dirtyDiapers: Int = 0,
        bothDiapers: Int = 0,
        pumpingSessions: Int = 0,
        pumpedVolume: Volume? = nil,
        measurements: Int = 0,
        customEntries: Int = 0,
        custom: [CustomCategorySummary] = [],
        sleepCount: Int = 0,
        sleep: TimeInterval = 0
    ) {
        self.breastfeeds = breastfeeds
        self.breastfeedDuration = breastfeedDuration
        self.bottleFeeds = bottleFeeds
        self.bottleVolume = bottleVolume
        self.wetDiapers = wetDiapers
        self.dirtyDiapers = dirtyDiapers
        self.bothDiapers = bothDiapers
        self.pumpingSessions = pumpingSessions
        self.pumpedVolume = pumpedVolume
        self.measurements = measurements
        self.customEntries = customEntries
        self.custom = custom
        self.sleepCount = sleepCount
        self.sleep = sleep
    }

    /// Counts the finished Entries (and continued Breastfeeds or Pumping sessions) that start in `day`,
    /// adds up volumes and durations excluding breaks, and breaks down diapers and custom categories.
    public init(of day: DateInterval, entries: some Sequence<Entry>, categories: some Sequence<CustomCategory> = [], now: Date? = nil) {
        self.init()
        var customTallies = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, CustomCategorySummary(category: $0)) })
        for entry in entries where !entry.payload.isRunning || entry.payload.isContinuedSideTimer {
            if case .sleep(let stretch) = entry.payload, let end = stretch.end {
                let overlap = max(0, min(end, day.end).timeIntervalSince(max(stretch.start, day.start)))
                if overlap > 0 {
                    sleep += overlap
                    sleepCount += 1
                }
                continue
            }
            guard day.start <= entry.startedAt, entry.startedAt < day.end else { continue }
            switch entry.payload {
            case .breastfeed(let breastfeed):
                breastfeeds += 1
                if let timer = breastfeed.timing.timer {
                    breastfeedDuration += timer.elapsed(at: timer.endedAt ?? now ?? entry.startedAt)
                }
            case .bottle(let bottle):
                bottleFeeds += 1
                if let amount = bottle.amount, amount.milliliters > 0 {
                    bottleVolume = Volume(milliliters: (bottleVolume?.milliliters ?? 0) + amount.milliliters)
                }
            case .diaper(let diaper):
                switch diaper.contents {
                case .wet: wetDiapers += 1
                case .dirty: dirtyDiapers += 1
                case .both: bothDiapers += 1
                }
            case .pumping(let pumping):
                pumpingSessions += 1
                for amount in pumping.amounts.values where amount.milliliters > 0 {
                    pumpedVolume = Volume(milliliters: (pumpedVolume?.milliliters ?? 0) + amount.milliliters)
                }
            case .measurement:
                measurements += 1
            case .custom(let entry):
                customEntries += 1
                if var summary = customTallies[entry.categoryID] {
                    summary.count += 1
                    if case .timed(let start, let end?) = entry.timing {
                        summary.duration += max(0, end.timeIntervalSince(start))
                    }
                    if summary.category.tracksNumber, let value = entry.value {
                        summary.totalValue = (summary.totalValue ?? 0) + value
                    }
                    customTallies[entry.categoryID] = summary
                }
            case .sleep, .dose, .note:
                break
            }
        }
        custom = customTallies.values
            .filter { $0.count > 0 }
            .sorted { $0.category.name.localizedStandardCompare($1.category.name) == .orderedAscending }
    }
}

public struct HomeLogSnapshot: Sendable {
    public let days: [DayEntries]
    public let summaries: [Date: DaySummary]
    public let categories: [CustomCategory]

    public static let empty = HomeLogSnapshot(days: [], summaries: [:], categories: [])
}

extension BabyLog {
    /// A summary for each of the last `days` days, keyed by the start of the day.
    public func daySummaries(for babyID: BabyID, days: Int = 7, calendar: Calendar = .current) throws -> [Date: DaySummary] {
        try homeLog(for: babyID, days: days, calendar: calendar).summaries
    }

    /// Fetches the last `days` of finished entries and their daily summaries in one store pass.
    public func homeLog(for babyID: BabyID, days: Int = 7, calendar: Calendar = .current) throws -> HomeLogSnapshot {
        let today = calendar.startOfDay(for: now)
        let starts = (0..<days).map { calendar.date(byAdding: .day, value: -$0, to: today)! }
        let (from, to) = (starts.last!, calendar.date(byAdding: .day, value: 1, to: today)!)
        let (baby, unfinished) = (babyID.rawValue, Date.distantPast)
        let fetched = try entries(matching: #Predicate {
            $0.babyID == baby && $0.deletedAt == nil && !$0.isRunning
                && (($0.endedAt ?? unfinished) >= from || $0.startedAt >= from)
        })
        let categories: [CustomCategory] = if let owner = try self.baby(babyID) {
            try values(of: CustomCategory.self, in: owner.familyID)
        } else {
            []
        }

        let finishedInWindow = fetched.filter { $0.startedAt >= from && !$0.payload.isRunning }
        let continuedRunning = try runningEntries(for: babyID).filter {
            $0.payload.isContinuedSideTimer && $0.startedAt >= from && $0.startedAt < to
        }
        var grouped = Dictionary(grouping: finishedInWindow) { calendar.startOfDay(for: $0.startedAt) }
        for entry in continuedRunning {
            let dayStart = calendar.startOfDay(for: entry.startedAt)
            if grouped[dayStart] == nil { grouped[dayStart] = [] }
        }
        let dayEntries = grouped.keys.sorted(by: >).map { DayEntries(day: $0, entries: grouped[$0]!) }

        let summaryEntries = fetched.filter { $0.startedAt < to } + continuedRunning
        let summaries = Dictionary(uniqueKeysWithValues: starts.map { start in
            (start, DaySummary(of: calendar.dateInterval(of: .day, for: start)!, entries: summaryEntries, categories: categories, now: now))
        })

        return HomeLogSnapshot(days: dayEntries, summaries: summaries, categories: categories)
    }
}
