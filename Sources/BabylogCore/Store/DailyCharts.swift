import Foundation

/// How many days the daily charts cover, ending today.
public enum ChartRange: Int, Hashable, Sendable, CaseIterable {
    case sevenDays = 7
    case fourteenDays = 14
    case thirtyDays = 30
}

/// What a daily chart's bars measure.
public enum DailyMeasure: Hashable, Sendable, CaseIterable {
    case count
    /// Seconds.
    case time
    /// Milliliters.
    case volume
    /// A Custom category's own number, in its unit.
    case number
}

public struct DailyPoint<Part: Hashable & Sendable>: Hashable, Sendable {
    /// The start of the day.
    public let day: Date
    public fileprivate(set) var total: Double = 0
    /// The total split into parts, for a series stacked that way. Empty otherwise.
    public fileprivate(set) var parts: [Part: Double] = [:]
    /// How many Moments were logged this day, whatever the series measures.
    public fileprivate(set) var moments: Int = 0
    /// Entries this day the bar can't show: Moments on a time chart, or ones with no amount on a volume chart.
    public fileprivate(set) var unmeasured: Int = 0
    fileprivate var entryValueTotal: Double = 0
    /// The Entries that started this day and count toward the per-Entry average.
    public fileprivate(set) var entryCount: Int = 0
    /// All Entries that started this day, unmeasured and running ones included.
    public fileprivate(set) var sessionCount: Int = 0

    /// The average of each Entry that started this day, such as the time per Breastfeed. `nil` with none to average.
    public var perEntryAverage: Double? {
        entryCount > 0 ? entryValueTotal / Double(entryCount) : nil
    }
}

/// One point for each day in the range, oldest first. A day with nothing logged is a point of zero.
/// `Part` is what each day's total is stacked by, or `Never` for a series that isn't stacked.
public struct DailySeries<Part: Hashable & Sendable>: Hashable, Sendable {
    public let measure: DailyMeasure
    public fileprivate(set) var points: [DailyPoint<Part>]

    fileprivate init(_ measure: DailyMeasure, days: [Date]) {
        self.measure = measure
        points = days.map { DailyPoint(day: $0) }
    }

    public var total: Double {
        points.reduce(0) { $0 + $1.total }
    }

    public var hasMoments: Bool {
        points.contains { $0.moments > 0 }
    }

    public var hasUnmeasured: Bool {
        points.contains { $0.unmeasured > 0 }
    }

    /// The average of every Entry in the range that counts toward one, such as the amount per Bottle feed.
    /// `nil` for a count, and for a kind that isn't averaged per Entry.
    public var perEntryAverage: Double? {
        let count = points.reduce(0) { $0 + $1.entryCount }
        guard measure != .count, count > 0 else { return nil }
        return points.reduce(0) { $0 + $1.entryValueTotal } / Double(count)
    }

    /// The total spread over every day in the range, including days with nothing logged. `nil` for a count.
    public var dailyAverage: Double? {
        measure == .count ? nil : total / Double(points.count)
    }

    fileprivate mutating func add(_ value: Double, at day: Int, to part: Part?) {
        points[day].total += value
        if let part { points[day].parts[part, default: 0] += value }
    }

    fileprivate mutating func addEntry(_ value: Double, at day: Int) {
        points[day].entryValueTotal += value
        points[day].entryCount += 1
    }
}

public struct CustomCategorySeries: Hashable, Sendable, Identifiable {
    public var category: CustomCategory
    public var series: DailySeries<Never>

    public var id: CustomCategoryID { category.id }
}

/// A daily bar chart for each kind a Baby logged in the last 7, 14, or 30 days.
/// A kind with no Entries in the range has no series. Measurements are charted on their own.
public struct DailyCharts: Hashable, Sendable {
    public var range: ChartRange
    /// The start of each day, oldest first, ending today.
    public var days: [Date]
    /// Time per Side, or a count when only Moments were logged.
    public var breastfeed: DailySeries<Breast>?
    /// Amount, or a count when no Bottle feed recorded one.
    public var bottle: DailySeries<Never>?
    public var diaper: DailySeries<DiaperContents>?
    public var sleep: DailySeries<Never>?
    /// Amount, else time, else a count.
    public var pumping: DailySeries<Never>?
    /// The average time an ended, timed Breastfeed spent on each breast, over the Breastfeeds that used it.
    public var breastfeedSides: [Breast: TimeInterval]
    /// The same for Pumping sessions, where Both is a Side of its own.
    public var pumpingSides: [PumpingBreast: TimeInterval]
    /// Number, else time, else a count. Ordered by name, deleted categories included.
    public var custom: [CustomCategorySeries]

    public var isEmpty: Bool {
        breastfeed == nil && bottle == nil && diaper == nil && sleep == nil && pumping == nil && custom.isEmpty
    }

    /// A Moment counts on the day it falls in. A Timed entry counts once on the day it starts,
    /// and its time is split across the days it runs through, a running one up to `now`.
    /// A feed's per-Entry average counts it whole on the day it starts, and leaves out a running one, whose time isn't known yet.
    init(range: ChartRange, days: [Date], now: Date, calendar: Calendar, entries: some Sequence<Entry>, categories: some Sequence<CustomCategory>) {
        let clock = DayClock(days: days, now: now, calendar: calendar)
        var breastfeed = Tally<Breast>(days: days)
        var bottle = Tally<Never>(days: days)
        var diaper = Tally<DiaperContents>(days: days)
        var sleep = Tally<Never>(days: days)
        var pumping = Tally<Never>(days: days)
        var breastfeedSides = SideAverages<Breast>()
        var pumpingSides = SideAverages<PumpingBreast>()
        let categories = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        var custom: [CustomCategoryID: Tally<Never>] = [:]

        for entry in entries where entry.deletedAt == nil {
            let day = clock.day(of: entry.startedAt)
            switch entry.payload {
            case .breastfeed(let feed):
                if let day {
                    breastfeed.add(1, .count, at: day)
                    switch feed.timing {
                    case .moment: breastfeed.addMoment(at: day)
                    case .timed(let timer):
                        breastfeedSides.add(timer)
                        breastfeed.addEntry(timer.feedTime, .time, at: day)
                    }
                }
                for side in feed.timing.timer?.sides ?? [] {
                    for (day, time) in clock.split(from: side.start, to: side.end ?? feed.timing.endedAt) {
                        breastfeed.add(time, .time, at: day, to: side.breast)
                    }
                }
            case .bottle(let feed):
                guard let day else { continue }
                bottle.add(1, .count, at: day)
                let milliliters = feed.amount?.milliliters ?? 0
                bottle.add(milliliters, .volume, at: day)
                bottle.addEntry(milliliters, .volume, at: day)
            case .diaper(let change):
                guard let day else { continue }
                diaper.add(1, .count, at: day, to: change.contents)
            case .sleep(let stretch):
                if let day { sleep.add(1, .count, at: day) }
                for (day, time) in clock.split(from: stretch.start, to: stretch.end) {
                    sleep.add(time, .time, at: day)
                }
            case .pumping(let session):
                if let day {
                    pumping.add(1, .count, at: day)
                    let milliliters = session.amounts.values.reduce(0) { $0 + $1.milliliters }
                    pumping.add(milliliters, .volume, at: day)
                    pumping.addEntry(milliliters, .volume, at: day)
                    switch session.timing {
                    case .moment: pumping.addMoment(at: day)
                    case .timed(let timer):
                        pumpingSides.add(timer)
                        pumping.addEntry(timer.feedTime, .time, at: day)
                    }
                }
                for side in session.timing.timer?.sides ?? [] {
                    for (day, time) in clock.split(from: side.start, to: side.end ?? session.timing.endedAt) {
                        pumping.add(time, .time, at: day)
                    }
                }
            case .custom(let logged):
                guard let category = categories[logged.categoryID] else { continue }
                var tally = custom[category.id] ?? Tally(days: days)
                if let day {
                    tally.add(1, .count, at: day)
                    if category.tracksNumber, let value = logged.value { tally.add(value, .number, at: day) }
                    if case .moment = logged.timing { tally.addMoment(at: day) }
                }
                if case .timed(let start, let end) = logged.timing {
                    for (day, time) in clock.split(from: start, to: end) { tally.add(time, .time, at: day) }
                }
                custom[category.id] = tally
            case .measurement, .dose, .note:
                continue
            }
        }

        self.range = range
        self.days = days
        self.breastfeed = breastfeed.series(.time, .count)
        self.bottle = bottle.series(.volume, .count)
        self.diaper = diaper.series(.count)
        self.sleep = sleep.series(.time)
        self.pumping = pumping.series(.volume, .time, .count)
        self.breastfeedSides = breastfeedSides.averages
        self.pumpingSides = pumpingSides.averages
        self.custom = custom
            .compactMap { id, tally in
                tally.series(.number, .time, .count).map { CustomCategorySeries(category: categories[id]!, series: $0) }
            }
            .sorted { $0.category.name.localizedStandardCompare($1.category.name) == .orderedAscending }
    }
}

/// Places moments and stretches of time on the days of a range.
private struct DayClock {
    let intervals: [DateInterval]
    let indices: [Date: Int]
    let now: Date
    let calendar: Calendar

    init(days: [Date], now: Date, calendar: Calendar) {
        intervals = days.map { calendar.dateInterval(of: .day, for: $0)! }
        indices = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($1, $0) })
        self.now = now
        self.calendar = calendar
    }

    /// The day `moment` falls on, or `nil` outside the range.
    func day(of moment: Date) -> Int? {
        indices[calendar.startOfDay(for: moment)]
    }

    /// The time from `start` to `end` on each day it touches. An open `end` runs to now.
    func split(from start: Date, to end: Date?) -> [(day: Int, time: TimeInterval)] {
        let end = min(end ?? now, now)
        return intervals.indices.compactMap { day in
            let time = min(end, intervals[day].end).timeIntervalSince(max(start, intervals[day].start))
            return time > 0 ? (day, time) : nil
        }
    }
}

extension SideTimer {
    /// The time on its Sides once ended, leaving out a Continue's break. `nil` while it runs or with no time at all.
    var feedTime: TimeInterval? {
        guard let endedAt else { return nil }
        let time = elapsed(at: endedAt)
        return time > 0 ? time : nil
    }
}

private struct SideAverages<Choice: SideChoice> {
    private var totals: [Choice: (time: TimeInterval, sessions: Double)] = [:]

    mutating func add(_ timer: SideTimer<Choice>) {
        guard let end = timer.endedAt else { return }
        for breast in Set(timer.sides.map(\.breast)) {
            totals[breast, default: (0, 0)].time += timer.elapsed(on: breast, at: end)
            totals[breast, default: (0, 0)].sessions += 1
        }
    }

    var averages: [Choice: TimeInterval] {
        totals.mapValues { $0.time / $0.sessions }
    }
}

/// Every measure a kind could be charted by, added up as Entries come in.
private struct Tally<Part: Hashable & Sendable> {
    var candidates: [DailyMeasure: DailySeries<Part>]
    var hasEntries = false

    init(days: [Date]) {
        candidates = Dictionary(uniqueKeysWithValues: DailyMeasure.allCases.map { ($0, DailySeries($0, days: days)) })
    }

    mutating func add(_ value: Double, _ measure: DailyMeasure, at day: Int, to part: Part? = nil) {
        hasEntries = true
        candidates[measure]!.add(value, at: day, to: part)
    }

    /// A Moment has no time, so a time chart can't show it as a bar.
    mutating func addMoment(at day: Int) {
        for measure in DailyMeasure.allCases { candidates[measure]!.points[day].moments += 1 }
        candidates[.time]!.points[day].unmeasured += 1
    }

    /// Counts an Entry toward `measure`'s per-Entry average, or as unmeasured when it has no value. `nil` leaves it out of both.
    mutating func addEntry(_ value: Double?, _ measure: DailyMeasure, at day: Int) {
        guard let value else { return }
        if value > 0 {
            candidates[measure]!.addEntry(value, at: day)
        } else {
            candidates[measure]!.points[day].unmeasured += 1
        }
    }

    /// The first of `preferred` with anything recorded, else the last. `nil` when no Entry fell in the range.
    func series(_ preferred: DailyMeasure...) -> DailySeries<Part>? {
        guard hasEntries else { return nil }
        let measure = preferred.first { candidates[$0]!.total > 0 } ?? preferred.last!
        var selected = candidates[measure]!
        let counts = candidates[.count]!.points
        for day in selected.points.indices {
            selected.points[day].sessionCount = Int(counts[day].total)
        }
        return selected
    }
}

extension BabyLog {
    /// A daily chart for each kind a Baby logged over `range`, ending today.
    public func dailyCharts(for babyID: BabyID, range: ChartRange, calendar: Calendar = .current) throws -> DailyCharts {
        guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        let window = chartWindow(range, calendar: calendar)
        let days = chartDays(window, range, calendar: calendar)
        let (id, from, tomorrow, running) = (babyID.rawValue, window.lowerBound, window.upperBound, Date.distantFuture)
        let entries = try entries(matching: #Predicate {
            $0.babyID == id && $0.deletedAt == nil && $0.startedAt < tomorrow && ($0.endedAt ?? running) >= from
        })
        let categories = try values(of: CustomCategory.self, in: baby.familyID)
        return DailyCharts(range: range, days: days, now: now, calendar: calendar, entries: entries, categories: categories)
    }

    /// From the start of the range's first day to the end of today.
    func chartWindow(_ range: ChartRange, calendar: Calendar) -> Range<Date> {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: 1 - range.rawValue, to: today)!..<calendar.date(byAdding: .day, value: 1, to: today)!
    }

    /// The start of each day in `window`, oldest first.
    func chartDays(_ window: Range<Date>, _ range: ChartRange, calendar: Calendar) -> [Date] {
        (0..<range.rawValue).map { calendar.date(byAdding: .day, value: $0, to: window.lowerBound)! }
    }
}
