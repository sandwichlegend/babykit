import Foundation

enum TrendMetric: String, CaseIterable {
    case feedsPerDay
    case feedInterval
    case bottleAmount
    case sleepTotal
    case longestSleep
    case breastfeedSide
    case pumpingOutput
    case diaperChanges

    var name: String {
        switch self {
        case .feedsPerDay: "Feeds per day"
        case .feedInterval: "Time between Feeds"
        case .bottleAmount: "Bottle feed amount"
        case .sleepTotal: "Sleep per day"
        case .longestSleep: "Longest Sleep stretch"
        case .breastfeedSide: "Left-side share of Breastfeed time"
        case .pumpingOutput: "Pumped per day"
        case .diaperChanges: "Diaper changes per day"
        }
    }

    var materiality: (relative: Double, absolute: Double) {
        switch self {
        case .feedsPerDay: (0.10, 0.8)
        case .feedInterval: (0.10, 15 * InsightTime.minute)
        case .bottleAmount: (0.10, 10)
        case .sleepTotal: (0.08, 35 * InsightTime.minute)
        case .longestSleep: (0.12, 30 * InsightTime.minute)
        case .breastfeedSide: (0, 0.10)
        case .pumpingOutput: (0.12, 15)
        case .diaperChanges: (0.12, 1.0)
        }
    }

    func format(_ value: Double, _ units: UnitSystem) -> String {
        switch self {
        case .feedsPerDay, .diaperChanges: "\(InsightFormat.rate(value)) a day"
        case .feedInterval, .longestSleep: InsightFormat.duration(value)
        case .bottleAmount: InsightFormat.volume(value, units)
        case .sleepTotal: "\(InsightFormat.duration(value)) a day"
        case .breastfeedSide: InsightFormat.percent(value)
        case .pumpingOutput: "\(InsightFormat.volume(value, units)) a day"
        }
    }
}

struct TrendValue {
    var value: Double
    var samples: Int
}

struct TrendComparison {
    var metric: TrendMetric
    var recent: TrendValue
    var prior: TrendValue

    var change: Double { recent.value - prior.value }
    var relativeChange: Double { prior.value > 0 ? change / prior.value : .infinity }

    var isMaterial: Bool {
        let (relative, absolute) = metric.materiality
        return abs(change) >= absolute && abs(relativeChange) >= relative
    }
}

extension InsightTimeline {
    func trendValue(_ metric: TrendMetric, in window: DateInterval) -> TrendValue? {
        let days = window.duration / InsightTime.day
        let slices = slices(of: window)
        switch metric {
        case .feedsPerDay:
            let starts = feeds.map(\.at).filter(window.covers)
            guard slices.filter({ slice in starts.contains(where: slice.covers) }).count >= 5 else { return nil }
            return TrendValue(value: Double(starts.count) / days, samples: starts.count)
        case .feedInterval:
            let intervals = feedIntervals(endingIn: window)
            guard intervals.count >= 6, let mean = intervals.mean else { return nil }
            return TrendValue(value: mean, samples: intervals.count)
        case .bottleAmount:
            let amounts = bottles.filter { window.covers($0.at) }.compactMap(\.milliliters)
            guard amounts.count >= 4, let mean = amounts.mean else { return nil }
            return TrendValue(value: mean, samples: amounts.count)
        case .sleepTotal:
            let touched = sleeps.filter { stretch in window.overlapTime(from: stretch.start, to: stretch.end ?? now) > 0 }
            let covered = slices.filter { slice in touched.contains { slice.overlapTime(from: $0.start, to: $0.end ?? now) > 0 } }.count
            guard covered >= 5 else { return nil }
            return TrendValue(value: sleepTime(in: window) / days, samples: touched.count)
        case .longestSleep:
            let lengths = sleeps.filter { window.covers($0.start) }.compactMap(\.duration)
            guard lengths.count >= 3, let longest = lengths.max() else { return nil }
            return TrendValue(value: longest, samples: lengths.count)
        case .breastfeedSide:
            let timed = breastfeeds.filter { window.covers($0.start) && $0.total > 0 }
            let (left, total) = timed.reduce((0.0, 0.0)) { ($0.0 + $1.left, $0.1 + $1.total) }
            guard timed.count >= 5, total >= 20 * InsightTime.minute else { return nil }
            return TrendValue(value: left / total, samples: timed.count)
        case .pumpingOutput:
            let amounts = pumps.filter { window.covers($0.at) }.compactMap(\.milliliters)
            guard amounts.count >= 3 else { return nil }
            return TrendValue(value: amounts.reduce(0, +) / days, samples: amounts.count)
        case .diaperChanges:
            let changes = diapers.map(\.at).filter(window.covers)
            guard slices.filter({ slice in changes.contains(where: slice.covers) }).count >= 5 else { return nil }
            return TrendValue(value: Double(changes.count) / days, samples: changes.count)
        }
    }

    func trendComparisons() -> [TrendComparison] {
        TrendMetric.allCases.compactMap { metric in
            guard let recent = trendValue(metric, in: recentWeek), let prior = trendValue(metric, in: priorWeek) else { return nil }
            return TrendComparison(metric: metric, recent: recent, prior: prior)
        }
    }
}
