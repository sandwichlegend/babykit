import Foundation

/// A feeding kind with a detail page of its own.
public enum FeedingDetailKind: String, Hashable, Sendable, CaseIterable, Identifiable {
    case breastfeed
    case bottle
    case pumping

    public var id: Self { self }

    public var entryKind: EntryKind {
        switch self {
        case .breastfeed: .breastfeed
        case .bottle: .bottle
        case .pumping: .pumping
        }
    }
}

public struct FeedLogDay<Row: Hashable & Sendable>: Hashable, Sendable, Identifiable {
    /// The start of the day.
    public let day: Date
    /// Newest first.
    public let rows: [Row]

    public var id: Date { day }
}

/// The time spent on one Side, in the order fed.
public struct SideSegment<Choice: SideChoice>: Hashable, Sendable {
    public let breast: Choice
    public let duration: TimeInterval

    public init(breast: Choice, duration: TimeInterval) {
        self.breast = breast
        self.duration = duration
    }
}

/// A Breastfeed detail page: stats over a range, and every Breastfeed ever logged.
public struct BreastfeedLog: Hashable, Sendable {
    public struct Stats: Hashable, Sendable {
        /// Every Breastfeed that started in the range, Moments and a running one included.
        public let feeds: Int
        /// Over ended, timed Breastfeeds, leaving out a Continue's break. `nil` with none.
        public let averageDuration: TimeInterval?
        public let longestDuration: TimeInterval?
        public let leftTotal: TimeInterval
        public let rightTotal: TimeInterval
    }

    public enum Content: Hashable, Sendable {
        /// Each Side's time in the order fed, a running Side's up to now.
        case timed(segments: [SideSegment<Breast>], total: TimeInterval, isRunning: Bool)
        case moment(sides: [Breast])
    }

    public struct Row: Hashable, Sendable, Identifiable {
        public let id: EntryID
        public let startedAt: Date
        public let content: Content
        public let notes: String
    }

    public let stats: Stats
    /// The full width of every row's bar: the longest ended Breastfeed of the last 30 days, else of all time. 0 with none.
    public let scaleMax: TimeInterval
    /// Newest day first.
    public let days: [FeedLogDay<Row>]
}

/// A Bottle feed detail page: stats over a range, and every Bottle feed ever logged.
public struct BottleLog: Hashable, Sendable {
    public struct Stats: Hashable, Sendable {
        /// Every Bottle feed that started in the range, with an amount or not.
        public let feeds: Int
        /// Over Bottle feeds with an amount. `nil` with none.
        public let averageVolume: Volume?
        public let largestVolume: Volume?
    }

    public struct Row: Hashable, Sendable, Identifiable {
        public let id: EntryID
        public let startedAt: Date
        /// `nil` with no amount, or an amount of zero.
        public let amount: Volume?
        public let contents: BottleContents?
        public let notes: String
    }

    public let stats: Stats
    /// The full width of every row's bar: the largest Bottle feed of the last 30 days, else of all time. 0 with none.
    public let scaleMaxMilliliters: Double
    /// Newest day first.
    public let days: [FeedLogDay<Row>]
}

/// A Pumping detail page: stats over a range, and every Pumping session ever logged.
public struct PumpingLog: Hashable, Sendable {
    public struct Stats: Hashable, Sendable {
        /// Every Pumping session that started in the range, Moments and a running one included.
        public let sessions: Int
        /// Over sessions with an amount, Moments included. `nil` with none.
        public let averageVolume: Volume?
        /// Over ended, timed sessions, leaving out a Continue's break. `nil` with none.
        public let averageDuration: TimeInterval?
        public let largestVolume: Volume?
        public let longestDuration: TimeInterval?
    }

    public struct AmountSegment: Hashable, Sendable {
        public let breast: PumpingBreast
        public let volume: Volume

        public init(breast: PumpingBreast, volume: Volume) {
            self.breast = breast
            self.volume = volume
        }
    }

    public enum Timing: Hashable, Sendable {
        /// Each Side's time in the order pumped, a running Side's up to now.
        case timed(segments: [SideSegment<PumpingBreast>], total: TimeInterval, isRunning: Bool)
        case moment(sides: [PumpingBreast])
    }

    public struct Row: Hashable, Sendable, Identifiable {
        public let id: EntryID
        public let startedAt: Date
        /// Left, Right, then Both, leaving out any with no amount.
        public let amounts: [AmountSegment]
        /// `nil` with no amount.
        public let totalAmount: Volume?
        public let timing: Timing
        public let notes: String
    }

    public let stats: Stats
    /// The full width of every row's amount bar: the largest session of the last 30 days, else of all time. 0 with none.
    public let volumeScaleMaxMilliliters: Double
    /// The full width of every row's time bar: the longest ended session of the last 30 days, else of all time. 0 with none.
    public let durationScaleMax: TimeInterval
    /// Newest day first.
    public let days: [FeedLogDay<Row>]
}

extension BabyLog {
    public func breastfeedLog(for babyID: BabyID, range: ChartRange, calendar: Calendar = .current) throws -> BreastfeedLog {
        let history = try feedHistory(for: babyID, kind: .breastfeed, range: range, calendar: calendar)
        let rows = history.entries.compactMap { entry -> BreastfeedLog.Row? in
            guard case .breastfeed(let feed) = entry.payload else { return nil }
            let content: BreastfeedLog.Content
            switch feed.timing {
            case .moment(_, let sides):
                content = .moment(sides: sides)
            case .timed(let timer):
                let segments = timer.segments(now: now)
                content = .timed(segments: segments, total: segments.reduce(0) { $0 + $1.duration }, isRunning: entry.payload.isRunning)
            }
            return BreastfeedLog.Row(id: entry.id, startedAt: entry.startedAt, content: content, notes: entry.notes)
        }
        let timers = history.inRange.compactMap { $0.breastfeed?.timing.timer }.filter { $0.feedTime != nil }
        let times = timers.compactMap(\.feedTime)
        return BreastfeedLog(
            stats: BreastfeedLog.Stats(
                feeds: history.inRange.count,
                averageDuration: times.average,
                longestDuration: times.max(),
                leftTotal: timers.reduce(0) { $0 + $1.elapsed(on: .left, at: $1.endedAt!) },
                rightTotal: timers.reduce(0) { $0 + $1.elapsed(on: .right, at: $1.endedAt!) }
            ),
            scaleMax: history.scaleMax { $0.breastfeed?.timing.timer?.feedTime },
            days: history.days(rows, startedAt: \.startedAt)
        )
    }

    public func bottleLog(for babyID: BabyID, range: ChartRange, calendar: Calendar = .current) throws -> BottleLog {
        let history = try feedHistory(for: babyID, kind: .bottle, range: range, calendar: calendar)
        let rows = history.entries.compactMap { entry -> BottleLog.Row? in
            guard case .bottle(let feed) = entry.payload else { return nil }
            return BottleLog.Row(id: entry.id, startedAt: entry.startedAt, amount: feed.measuredAmount, contents: feed.contents, notes: entry.notes)
        }
        let amounts = history.inRange.compactMap { $0.bottle?.measuredAmount?.milliliters }
        return BottleLog(
            stats: BottleLog.Stats(
                feeds: history.inRange.count,
                averageVolume: amounts.average.map(Volume.init(milliliters:)),
                largestVolume: amounts.max().map(Volume.init(milliliters:))
            ),
            scaleMaxMilliliters: history.scaleMax { $0.bottle?.measuredAmount?.milliliters },
            days: history.days(rows, startedAt: \.startedAt)
        )
    }

    public func pumpingLog(for babyID: BabyID, range: ChartRange, calendar: Calendar = .current) throws -> PumpingLog {
        let history = try feedHistory(for: babyID, kind: .pumping, range: range, calendar: calendar)
        let rows = history.entries.compactMap { entry -> PumpingLog.Row? in
            guard case .pumping(let session) = entry.payload else { return nil }
            let amounts = PumpingBreast.allCases.compactMap { breast in
                session.amounts[breast].flatMap { $0.milliliters > 0 ? PumpingLog.AmountSegment(breast: breast, volume: $0) : nil }
            }
            let timing: PumpingLog.Timing
            switch session.timing {
            case .moment(_, let sides):
                timing = .moment(sides: sides)
            case .timed(let timer):
                let segments = timer.segments(now: now)
                timing = .timed(segments: segments, total: segments.reduce(0) { $0 + $1.duration }, isRunning: entry.payload.isRunning)
            }
            return PumpingLog.Row(
                id: entry.id, startedAt: entry.startedAt, amounts: amounts, totalAmount: session.measuredAmount, timing: timing, notes: entry.notes
            )
        }
        let sessions = history.inRange.compactMap(\.pumping)
        let volumes = sessions.compactMap(\.measuredAmount?.milliliters)
        let times = sessions.compactMap(\.timing.timer?.feedTime)
        return PumpingLog(
            stats: PumpingLog.Stats(
                sessions: sessions.count,
                averageVolume: volumes.average.map(Volume.init(milliliters:)),
                averageDuration: times.average,
                largestVolume: volumes.max().map(Volume.init(milliliters:)),
                longestDuration: times.max()
            ),
            volumeScaleMaxMilliliters: history.scaleMax { $0.pumping?.measuredAmount?.milliliters },
            durationScaleMax: history.scaleMax { $0.pumping?.timing.timer?.feedTime },
            days: history.days(rows, startedAt: \.startedAt)
        )
    }

    /// Every Entry of `kind` the Baby has, and the windows a detail page reads them in.
    func feedHistory(for babyID: BabyID, kind: EntryKind, range: ChartRange, calendar: Calendar) throws -> FeedHistory {
        guard try baby(babyID) != nil else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        let (id, kind) = (babyID.rawValue, kind.rawValue)
        let entries = try entries(matching: #Predicate { $0.babyID == id && $0.kind == kind && $0.deletedAt == nil })
        return FeedHistory(
            entries: entries.sorted { $0.startedAt < $1.startedAt },
            range: chartWindow(range, calendar: calendar),
            lastThirtyDays: chartWindow(.thirtyDays, calendar: calendar),
            now: now,
            calendar: calendar
        )
    }
}

/// Every Entry of one kind, oldest first.
struct FeedHistory {
    let entries: [Entry]
    /// The days the page's stats cover.
    let range: Range<Date>
    /// The days that set the scale of every row's bar, so one long feed years ago can't shrink them all.
    let lastThirtyDays: Range<Date>
    let now: Date
    let calendar: Calendar

    var inRange: [Entry] {
        entries.filter { range.contains($0.startedAt) }
    }

    /// `rows`, oldest first, grouped by day: newest day first, newest row first.
    func days<Row>(_ rows: [Row], startedAt: KeyPath<Row, Date>) -> [FeedLogDay<Row>] {
        Dictionary(grouping: rows) { calendar.startOfDay(for: $0[keyPath: startedAt]) }
            .map { FeedLogDay(day: $0.key, rows: $0.value.reversed()) }
            .sorted { $0.day > $1.day }
    }

    /// The largest value of the last 30 days, else of all time. 0 with none.
    func scaleMax(_ value: (Entry) -> Double?) -> Double {
        entries.filter { lastThirtyDays.contains($0.startedAt) }.compactMap(value).max() ?? entries.compactMap(value).max() ?? 0
    }
}

extension SideTimer {
    /// Each Side's time in order, a running Side's up to `now`.
    func segments(now: Date) -> [SideSegment<Choice>] {
        let end = endedAt ?? now
        return sides.map { SideSegment(breast: $0.breast, duration: ($0.end ?? end).timeIntervalSince($0.start)) }
    }
}

extension BottleFeed {
    /// `nil` with no amount, or an amount of zero.
    var measuredAmount: Volume? {
        amount.flatMap { $0.milliliters > 0 ? $0 : nil }
    }
}

extension PumpingSession {
    /// The total of every amount. `nil` with none, or a total of zero.
    var measuredAmount: Volume? {
        let milliliters = amounts.values.reduce(0) { $0 + $1.milliliters }
        return milliliters > 0 ? Volume(milliliters: milliliters) : nil
    }
}

extension Entry {
    var breastfeed: Breastfeed? {
        if case .breastfeed(let feed) = payload { feed } else { nil }
    }

    var bottle: BottleFeed? {
        if case .bottle(let feed) = payload { feed } else { nil }
    }

    var pumping: PumpingSession? {
        if case .pumping(let session) = payload { session } else { nil }
    }
}

extension [Double] {
    var average: Double? {
        isEmpty ? nil : reduce(0, +) / Double(count)
    }
}
