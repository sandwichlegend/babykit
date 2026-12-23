import Foundation

/// What happened in a stretch of time that ends now, such as the last 24 hours.
/// A Moment counts when it falls after the window's start, up to and including its end.
/// A Timed entry, running or not, counts only its time inside the window.
public struct RollingSummary: Hashable, Sendable {
    public var window: DateInterval
    public var breastfeeds: Int = 0
    /// Each Side's time inside the window. A Side with none is left out.
    public var breastfeedTime: [Breast: TimeInterval] = [:]
    public var bottleFeeds: Int = 0
    /// `nil` when no Bottle feed recorded an amount.
    public var bottleVolume: Volume?
    public var wetDiapers: Int = 0
    public var dirtyDiapers: Int = 0
    public var bothDiapers: Int = 0
    public var sleeps: Int = 0
    public var sleep: TimeInterval = 0
    public var pumpingSessions: Int = 0
    /// `nil` when no Pumping session recorded an amount.
    public var pumpedVolume: Volume?
    /// Each Custom category logged in the window, by name.
    public var custom: [CustomCategorySummary] = []

    public init(window: DateInterval) {
        self.window = window
    }

    public init(of window: DateInterval, entries: some Sequence<Entry>, categories: some Sequence<CustomCategory>) {
        self.init(window: window)
        var tallies = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, CustomCategorySummary(category: $0)) })
        for entry in entries where entry.deletedAt == nil {
            switch entry.payload {
            case .breastfeed(let breastfeed):
                guard breastfeed.timing.touches(window) else { continue }
                breastfeeds += 1
                for breast in Breast.allCases {
                    let time = breastfeed.timing.time(on: breast, in: window)
                    if time > 0 { breastfeedTime[breast, default: 0] += time }
                }
            case .bottle(let bottle):
                guard bottle.falls(in: window) else { continue }
                bottleFeeds += 1
                bottleVolume.add(bottle.amount)
            case .diaper(let diaper):
                guard window.holds(diaper.at) else { continue }
                switch diaper.contents {
                case .wet: wetDiapers += 1
                case .dirty: dirtyDiapers += 1
                case .both: bothDiapers += 1
                }
            case .pumping(let pumping):
                guard pumping.timing.touches(window) else { continue }
                pumpingSessions += 1
                for amount in pumping.amounts.values { pumpedVolume.add(amount) }
            case .sleep(let stretch):
                let time = window.overlap(from: stretch.start, to: stretch.end)
                guard time > 0 || window.holds(stretch.start) else { continue }
                sleeps += 1
                sleep += time
            case .custom(let custom):
                tallies[custom.categoryID]?.add(custom, in: window)
            case .measurement, .dose, .note:
                continue
            }
        }
        custom = tallies.values
            .filter { $0.count > 0 }
            .sorted { $0.category.name.localizedStandardCompare($1.category.name) == .orderedAscending }
    }

    public var feeds: Int { breastfeeds + bottleFeeds }
    public var breastfeedTotal: TimeInterval { breastfeedTime.values.reduce(0, +) }
    public var diaperChanges: Int { wetDiapers + dirtyDiapers + bothDiapers }
    public var isEmpty: Bool { feeds == 0 && diaperChanges == 0 && sleeps == 0 && pumpingSessions == 0 && custom.isEmpty }
}

public struct CustomCategorySummary: Hashable, Sendable, Identifiable {
    public var category: CustomCategory
    public var count: Int = 0
    /// Only the time inside the window, for a timed category.
    public var duration: TimeInterval = 0
    /// The recorded numbers added up, when the category tracks one. `nil` when none was recorded.
    public var totalValue: Double?

    public init(category: CustomCategory) {
        self.category = category
    }

    public var id: CustomCategoryID { category.id }

    mutating func add(_ entry: CustomEntry, in window: DateInterval) {
        switch entry.timing {
        case .moment(let at):
            guard window.holds(at) else { return }
        case .timed(let start, let end):
            let time = window.overlap(from: start, to: end)
            guard time > 0 || window.holds(start) else { return }
            duration += time
        }
        count += 1
        if category.tracksNumber, let value = entry.value {
            totalValue = (totalValue ?? 0) + value
        }
    }
}

extension BabyLog {
    /// The last 24 hours up to now for a Baby.
    public func last24Hours(for babyID: BabyID) throws -> RollingSummary {
        guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        let window = DateInterval(start: now - 24 * 3600, end: now)
        let (id, from, to, running) = (babyID.rawValue, window.start, window.end, Date.distantFuture)
        let entries = try entries(matching: #Predicate {
            $0.babyID == id && $0.deletedAt == nil && $0.startedAt <= to && ($0.endedAt ?? running) >= from
        })
        let categories = try values(of: CustomCategory.self, in: baby.familyID)
        return RollingSummary(of: window, entries: entries, categories: categories)
    }
}

extension DateInterval {
    fileprivate func holds(_ moment: Date) -> Bool {
        start < moment && moment <= end
    }

    /// An open `end` runs to the end of the window.
    fileprivate func overlap(from start: Date, to end: Date?) -> TimeInterval {
        max(0, min(end ?? self.end, self.end).timeIntervalSince(max(start, self.start)))
    }
}

extension SideTiming {
    /// Whether the Entry belongs in the window: a Moment in it, or a Side that starts in it or runs during it.
    fileprivate func touches(_ window: DateInterval) -> Bool {
        switch self {
        case .moment(let at, _):
            window.holds(at)
        case .timed(let timer):
            timer.sides.contains { window.holds($0.start) || window.overlap(from: $0.start, to: $0.end ?? timer.endedAt) > 0 }
        }
    }

    fileprivate func time(on choice: Choice, in window: DateInterval) -> TimeInterval {
        guard let timer else { return 0 }
        return timer.sides
            .filter { $0.breast == choice }
            .reduce(0) { $0 + window.overlap(from: $1.start, to: $1.end ?? timer.endedAt) }
    }
}

extension BottleFeed {
    fileprivate func falls(in window: DateInterval) -> Bool {
        if let start, let end, start < end { window.overlap(from: start, to: end) > 0 } else { window.holds(at) }
    }
}

extension Optional<Volume> {
    fileprivate mutating func add(_ amount: Volume?) {
        guard let amount, amount.milliliters > 0 else { return }
        self = Volume(milliliters: (self?.milliliters ?? 0) + amount.milliliters)
    }
}
