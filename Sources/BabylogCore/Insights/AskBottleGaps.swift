import Foundation

public struct AskBottleGapComparison: Hashable, Sendable {
    public struct Period: Hashable, Sendable {
        public let days: [Date]
        public let loggedDays: [Date]
        public let bottleSpacing: TimeInterval?
        public let feedsPerDay: Double?
        public let bottleGaps: Int
        public let gapsWithBreastfeed: Int
        public let medianDistanceToNearestBottle: TimeInterval?
    }

    public let recent: Period
    public let baseline: Period
    let calendar: Calendar

    public var isComparable: Bool {
        baseline.loggedDays.count >= InsightTimeline.loggedBaseline && recent.loggedDays.count >= InsightTimeline.recurrence
    }

    public var formattedForTool: String {
        let dates = InsightFormat.dayRange(recent.days, calendar)
        let priorDates = InsightFormat.dayRange(baseline.days, calendar)
        guard isComparable, let before = baseline.bottleSpacing, let after = recent.bottleSpacing,
              let oldCount = baseline.feedsPerDay, let newCount = recent.feedsPerDay else {
            return "Insufficient feeding history for comparison (\(dates) vs. \(priorDates))."
        }
        func change(_ old: Double, _ new: Double, format: (Double) -> String) -> String {
            let from = format(old)
            let to = format(new)
            if from == to { return "unchanged at " + to }
            let direction = new > old ? "increased" : "decreased"
            return "\(direction) from \(from) to \(to)"
        }
        let oldShare = Double(baseline.gapsWithBreastfeed) / Double(baseline.bottleGaps)
        let newShare = Double(recent.gapsWithBreastfeed) / Double(recent.bottleGaps)
        var facts = [
            "Median time between bottles: \(change(before, after, format: InsightFormat.duration))",
            "Median total feeds per day: \(change(oldCount, newCount, format: InsightFormat.decimal))",
            "Intervals between bottles with a logged breastfeed:",
            "\(priorDates): \(baseline.gapsWithBreastfeed) of \(baseline.bottleGaps) intervals (\(InsightFormat.percent(oldShare)))",
            "\(dates): \(recent.gapsWithBreastfeed) of \(recent.bottleGaps) intervals (\(InsightFormat.percent(newShare)))",
        ]
        if let distance = recent.medianDistanceToNearestBottle {
            facts.append("Time to nearest bottle for recent breastfeeds between bottles: \(InsightFormat.duration(distance)) (median)")
        }
        facts.append("Not recorded: which feeds went together, whether bottles were replaced, or why timing changed.")
        return facts.joined(separator: "\n")
    }
}

extension BabyLog {
    public func askBottleGapComparison(for babyID: BabyID, endingOn: Date? = nil, calendar: Calendar = .current) throws -> AskBottleGapComparison {
        let timeline = try insightTimeline(for: babyID, unitSystem: .metric, calendar: calendar)
        let days = timeline.periods(.day, endingOn: endingOn)
        let spacing = timeline.values(of: .bottleInterval, at: days)
        let breastfeeds = timeline.feeds.filter { !$0.isBottle }.map(\.at)
        func period(_ indices: Range<Int>) -> AskBottleGapComparison.Period {
            var logged: [Date] = []
            var dailyMedians: [Double] = []
            var counts: [Double] = []
            var gaps: [DateInterval] = []
            for index in indices {
                let day = days[index]
                guard let median = spacing[index], let feeds = timeline.feedsCovered(on: day) else { continue }
                logged.append(day)
                dailyMedians.append(median)
                counts.append(Double(feeds.count))
                gaps += timeline.feedGaps(bottles: true, on: timeline.dayInterval(day))
            }
            let distances = gaps.map { gap in
                breastfeeds.filter { gap.start < $0 && $0 < gap.end }
                    .map { min($0.timeIntervalSince(gap.start), gap.end.timeIntervalSince($0)) }
            }
            return AskBottleGapComparison.Period(
                days: indices.map { days[$0] }, loggedDays: logged, bottleSpacing: dailyMedians.median, feedsPerDay: counts.median,
                bottleGaps: gaps.count, gapsWithBreastfeed: distances.count { !$0.isEmpty },
                medianDistanceToNearestBottle: distances.flatMap { $0 }.median
            )
        }
        let indices = days.indices
        return AskBottleGapComparison(
            recent: period(indices.suffix(InsightTimeline.recentPeriods)),
            baseline: period(indices.prefix(InsightTimeline.baselinePeriods)),
            calendar: calendar
        )
    }
}
