import Foundation

extension BabyLog {
    /// Changes whenever the Baby's structured Entries over the lookback, the Family's Overnight, or the last complete period change.
    public func insightFingerprint(for babyID: BabyID, calendar: Calendar = .current) throws -> String {
        try insightTimeline(for: babyID, unitSystem: .metric, calendar: calendar).fingerprint
    }

    /// The one Highlight for this Baby, or none. Only structured Entries count: Notes and an Entry's notes never do.
    /// A shift in `dismissals` stays hidden, and the next qualifying change takes its place.
    public func insights(
        for babyID: BabyID,
        unitSystem: UnitSystem = .metric,
        calendar: Calendar = .current,
        dismissals: [HighlightDismissal] = []
    ) throws -> InsightReport {
        let timeline = try insightTimeline(for: babyID, unitSystem: unitSystem, calendar: calendar)
        return InsightReport(babyID: babyID, generatedAt: now, fingerprint: timeline.fingerprint, highlight: timeline.highlight(dismissals: dismissals))
    }
}

extension InsightTimeline {
    static let baselinePeriods = 7
    static let recentPeriods = 4
    static let recurrence = 3
    static let loggedBaseline = 5

    func highlight(dismissals: [HighlightDismissal]) -> Highlight? {
        let found = HighlightMeasure.allCases.compactMap(observe)
        let shown = found.filter { candidate in !dismissals.contains { $0.hides(candidate.observation) } }
        let ranked = shown.sorted { lhs, rhs in
            let (left, right) = (lhs.observation.measure, rhs.observation.measure)
            if left.routine != right.routine { return left.routine < right.routine }
            if lhs.strength != rhs.strength { return lhs.strength > rhs.strength }
            return left.order < right.order
        }
        guard let lead = ranked.first else { return nil }
        let others = ranked.dropFirst().map(\.observation)
        return makeHighlight(lead.observation, candidates: others)
    }

    private func makeHighlight(_ primary: HighlightObservation, candidates: [HighlightObservation]) -> Highlight {
        var common = primary.changedDates
        var observations = [primary]
        var implied: [HighlightObservation] = []
        func include(_ observation: HighlightObservation) {
            let overlap = common.intersection(observation.changedDates)
            guard overlap.count >= Self.recurrence else { return }
            common = overlap
            observations.append(observation)
        }
        for candidate in candidates where candidate.measure.routine == primary.measure.routine {
            include(candidate)
        }
        let kinds: [HighlightMeasure] = [.breastfeeds, .bottleFeeds]
        if primary.measure.routine == .diapers, let total = candidates.first(where: { $0.measure == .totalFeeds }) {
            common.formIntersection(total.changedDates)
            for kind in candidates where kinds.contains(kind.measure) { include(kind) }
            if observations.contains(where: { kinds.contains($0.measure) }) { implied.append(total) }
        }
        if observations.contains(where: { kinds.contains($0.measure) }) {
            implied += observations.filter { $0.measure == .totalFeeds }
            observations.removeAll { $0.measure == .totalFeeds }
        }
        let specificDiapers = primary.measure == .wetDiapers || primary.measure == .dirtyDiapers
        let named = observations.filter { !specificDiapers || $0.measure != .totalDiapers }
        let titles = named.enumerated().map { index, observation in
            index == 0 ? observation.title : observation.title.prefix(1).lowercased() + observation.title.dropFirst()
        }
        let headline = switch titles.count {
        case 1: titles[0]
        case 2: "\(titles[0]) and \(titles[1])"
        default: titles.dropLast().joined(separator: ", ") + ", and \(titles.last!)"
        }
        let sentences = named.map { "\($0.title): \($0.detail)." }
        let days = observations[0].samples.map(\.day)
        let recent = InsightFormat.dayRange(days.suffix(Self.recentPeriods), calendar)
        let baseline = InsightFormat.dayRange(days.prefix(Self.baselinePeriods), calendar)
        return Highlight(
            lead: observations[0],
            related: Array(observations.dropFirst()),
            implied: implied,
            headline: headline,
            summary: sentences.joined(separator: " "),
            windowLabel: "\(recent) vs. \(baseline)"
        )
    }

    private struct Ranked {
        var observation: HighlightObservation
        var strength: Double
    }

    func values(of measure: HighlightMeasure, at anchors: [Date]) -> [Double?] {
        var values = anchors.map { value(of: measure, at: $0) }
        if measure == .bottleTime || measure == .breastfeedTime,
           let reference = values.prefix(Self.baselinePeriods).compactMap({ $0 }).first {
            values = values.map { value in
                value.map { reference + measure.change(from: reference, to: $0) }
            }
        }
        if let counts = coverageCounts(for: measure, anchors: anchors),
           let typical = counts.prefix(Self.baselinePeriods).map(Double.init).median {
            let sleepDurations = measure == .firstOvernightSleep ? anchors.map { sleepTime(in: routineCycle(on: $0)) } : []
            let usualSleep = Array(sleepDurations.prefix(Self.baselinePeriods)).median
            for index in counts.indices where Double(counts[index]) < typical / 2 {
                if let usualSleep, sleepDurations[index] >= usualSleep / 2 { continue }
                values[index] = nil
            }
        }
        return values
    }

    private func observe(_ measure: HighlightMeasure) -> Ranked? {
        let anchors = periods(measure.period)
        let values = values(of: measure, at: anchors)
        let baseline = values.prefix(Self.baselinePeriods).compactMap { $0 }
        let recent = values.suffix(Self.recentPeriods)
        guard baseline.count >= Self.loggedBaseline, let low = baseline.min(), let high = baseline.max(), let median = baseline.median else { return nil }
        let margin = measure.margin(median: median)
        let below = recent.map { $0.map { $0 <= low - margin } ?? false }
        let above = recent.map { $0.map { $0 >= high + margin } ?? false }
        let direction: HighlightDirection
        let standsOut: [Bool]
        if below.filter({ $0 }).count >= Self.recurrence {
            (direction, standsOut) = (.down, below)
        } else if above.filter({ $0 }).count >= Self.recurrence {
            (direction, standsOut) = (.up, above)
        } else {
            return nil
        }
        guard let level = recent.compactMap({ $0 }).median else { return nil }
        let marked = Array(repeating: false, count: Self.baselinePeriods) + standsOut
        let samples = zip(anchors, values).enumerated().map { index, pair in
            HighlightSample(day: pair.0, value: pair.1, isRecent: index >= Self.baselinePeriods, standsOut: marked[index],
                            label: pair.1.map { format(measure, $0, rate: false) })
        }
        let excess = zip(recent, standsOut).compactMap { value, out -> Double? in
            guard out, let value else { return nil }
            return (direction == .down ? low - value : value - high) / margin
        }
        let (count, word) = (standsOut.filter { $0 }.count, measure.period == .night ? "nights" : "days")
        let observation = HighlightObservation(
            measure: measure,
            direction: direction,
            samples: samples,
            usualLow: low,
            usualHigh: high,
            recentLevel: level,
            margin: margin,
            title: measure.title(direction),
            detail: "\(format(measure, level, rate: true)) (median) vs. \(usualLabel(measure, low, high)). \(count) of \(Self.recentPeriods) \(word) outside the usual range",
            usualLabel: usualLabel(measure, low, high)
        )
        return Ranked(observation: observation, strength: excess.mean ?? 0)
    }

    private var lastCompleteNight: Date {
        let current = overnight.currentOvernightInterval(at: now, in: calendar)
        return current.interval.end <= now ? current.anchorDay : calendar.date(byAdding: .day, value: -1, to: current.anchorDay)!
    }

    func periods(_ period: HighlightPeriod, endingOn: Date? = nil) -> [Date] {
        let count = Self.baselinePeriods + Self.recentPeriods
        let last: Date
        switch period {
        case .day:
            let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
            last = min(endingOn.map(calendar.startOfDay(for:)) ?? yesterday, yesterday)
        case .night:
            last = lastCompleteNight
        }
        return (0..<count).reversed().map { calendar.date(byAdding: .day, value: -$0, to: last)! }
    }

    private func routineCycle(on anchor: Date) -> DateInterval {
        let previous = calendar.date(byAdding: .day, value: -1, to: anchor)!
        let start = overnight.interval(anchoredToEveningOf: previous, in: calendar).end
        let end = overnight.interval(anchoredToEveningOf: anchor, in: calendar).end
        return DateInterval(start: start, end: end)
    }

    private func coverageCounts(for measure: HighlightMeasure, anchors: [Date]) -> [Int]? {
        switch measure {
        case .firstOvernightSleep:
            return anchors.map { anchor in
                let cycle = routineCycle(on: anchor)
                return sleeps.count { cycle.containsDayMoment($0.start) }
            }
        case .overnightBottles, .overnightBreastfeeds, .breastfeedInterval, .bottleInterval, .bottleAmount:
            let bottles = measure != .overnightBreastfeeds && measure != .breastfeedInterval
            return anchors.map { anchor in
                let period = measure.period == .night ? routineCycle(on: anchor) : dayInterval(anchor)
                return feeds.count { $0.isBottle == bottles && period.containsDayMoment($0.at) }
            }
        case .pumpedVolume:
            return anchors.map { anchor in
                let day = dayInterval(anchor)
                return pumps.count { day.containsDayMoment($0.at) }
            }
        default: return nil
        }
    }

    private func value(of measure: HighlightMeasure, at anchor: Date) -> Double? {
        let day = dayInterval(anchor)
        switch measure {
        case .wetDiapers, .dirtyDiapers, .totalDiapers:
            let changes = diapers.filter { day.containsDayMoment($0.at) }
            guard covers(changes.map(\.at)) else { return nil }
            let counted = switch measure {
            case .wetDiapers: changes.filter(\.isWet)
            case .dirtyDiapers: changes.filter(\.isDirty)
            default: changes
            }
            return Double(counted.count)
        case .totalFeeds: return feedsCovered(on: anchor).map { Double($0.count) }
        case .breastfeeds: return feedsCovered(on: anchor).map { Double($0.filter { !$0.isBottle }.count) }
        case .bottleFeeds: return feedsCovered(on: anchor).map { Double($0.filter(\.isBottle).count) }
        case .overnightBreastfeeds, .overnightBottles:
            let night = overnight.interval(anchoredToEveningOf: anchor, in: calendar)
            let window = routineCycle(on: anchor)
            let cycle = feeds.filter { window.containsDayMoment($0.at) && $0.isBottle == (measure == .overnightBottles) }
            guard cycle.count >= 2 else { return nil }
            return Double(cycle.filter { $0.at >= night.start }.count) / Double(cycle.count)
        case .breastfeedInterval, .bottleInterval:
            return feedGaps(bottles: measure == .bottleInterval, on: day).map(\.duration).median
        case .bottleAmount:
            let logged = bottles.filter { day.containsDayMoment($0.at) }
            let amounts = logged.compactMap(\.milliliters)
            return amounts.count == logged.count ? amounts.mean : nil
        case .breastfeedTime, .bottleTime:
            let starts = feeds.filter { $0.isBottle == (measure == .bottleTime) && day.containsDayMoment($0.at) }
            guard starts.count == 1, let start = starts.first else { return nil }
            return Double(ClockTime(from: start.at, in: calendar).minutesFromMidnight) * InsightTime.minute
        case .pumpedVolume:
            let logged = pumps.filter { day.containsDayMoment($0.at) }
            let amounts = logged.compactMap(\.milliliters)
            guard !amounts.isEmpty, amounts.count == logged.count else { return nil }
            return amounts.reduce(0, +)
        case .firstOvernightSleep:
            let night = overnight.interval(anchoredToEveningOf: anchor, in: calendar)
            return sleeps.first { night.containsDayMoment($0.start) }?.duration
        case .dailySleep:
            let touching = sleeps.filter { day.overlapTime(from: $0.start, to: $0.end ?? now) > 0 }
            guard touching.count >= 2, touching.allSatisfy({ $0.end != nil }),
                  let first = touching.map({ max($0.start, day.start) }).min(),
                  let last = touching.map({ min($0.end ?? now, day.end) }).max(),
                  last.timeIntervalSince(first) >= 12 * InsightTime.hour
            else { return nil }
            return sleepTime(in: day)
        }
    }

    func feedsCovered(on anchor: Date) -> [Feed]? {
        let day = dayInterval(anchor)
        let logged = feeds.filter { day.containsDayMoment($0.at) }
        return covers(logged.map(\.at)) ? logged : nil
    }

    private func covers(_ moments: [Date]) -> Bool {
        guard moments.count >= 3, let first = moments.min(), let last = moments.max() else { return false }
        return last.timeIntervalSince(first) >= 10 * InsightTime.hour
    }

    private func format(_ measure: HighlightMeasure, _ value: Double, rate: Bool) -> String {
        switch measure {
        case .wetDiapers, .dirtyDiapers, .totalDiapers, .totalFeeds, .breastfeeds, .bottleFeeds:
            let count = InsightFormat.decimal(value)
            return rate ? "\(count) a day" : count
        case .breastfeedInterval, .bottleInterval, .firstOvernightSleep, .dailySleep:
            return InsightFormat.duration(value)
        case .bottleAmount, .pumpedVolume:
            return InsightFormat.volume(value, units)
        case .breastfeedTime, .bottleTime:
            return InsightFormat.clock(value, calendar)
        case .overnightBreastfeeds, .overnightBottles:
            return InsightFormat.percent(value) + " Overnight"
        }
    }

    private func usualLabel(_ measure: HighlightMeasure, _ low: Double, _ high: Double) -> String {
        let (from, to) = (format(measure, low, rate: false), format(measure, high, rate: false))
        let range = from == to ? from : "\(from)–\(to)"
        return switch measure {
        case .wetDiapers, .dirtyDiapers, .totalDiapers, .totalFeeds, .breastfeeds, .bottleFeeds: "\(range) a day"
        default: range
        }
    }

    /// FNV-1a over a canonical description of every structured Entry in the lookback, so it is the same on every launch and device.
    var fingerprint: String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix(_ text: String) {
            for byte in text.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01b3
            }
            hash ^= 0x1f
            hash = hash &* 0x0000_0100_0000_01b3
        }
        mix(baby.id.rawValue)
        mix(String(Int(today.timeIntervalSince1970)))
        mix(calendar.timeZone.identifier)
        mix(String(Int(lastCompleteNight.timeIntervalSince1970)))
        mix("\(overnight.start.minutesFromMidnight)-\(overnight.end.minutesFromMidnight)")
        for entry in entries where [.breastfeed, .bottle, .pumping, .diaper, .sleep].contains(entry.kind) {
            mix(entry.id.rawValue)
            mix(entry.payload.canonicalDescription)
        }
        return String(hash, radix: 16)
    }
}

extension HighlightObservation {
    var changedDates: Set<Date> { Set(samples.filter(\.standsOut).map(\.day)) }
}

extension HighlightMeasure {
    var order: Int { Self.allCases.firstIndex(of: self)! }

    func margin(median: Double) -> Double {
        let (absolute, relative): (Double, Double) = switch self {
        case .wetDiapers, .dirtyDiapers, .totalDiapers, .totalFeeds, .breastfeeds, .bottleFeeds: (1, 0.1)
        case .overnightBreastfeeds, .overnightBottles: (0.15, 0)
        case .breastfeedInterval, .bottleInterval: (20 * InsightTime.minute, 0.12)
        case .bottleAmount: (15, 0.12)
        case .breastfeedTime, .bottleTime: (45 * InsightTime.minute, 0)
        case .pumpedVolume: (30, 0.15)
        case .firstOvernightSleep: (30 * InsightTime.minute, 0.12)
        case .dailySleep: (45 * InsightTime.minute, 0.08)
        }
        return max(absolute, relative * median)
    }

    func title(_ direction: HighlightDirection) -> String {
        let up = direction == .up
        return switch self {
        case .wetDiapers: up ? "More wet diapers" : "Fewer wet diapers"
        case .dirtyDiapers: up ? "More dirty diapers" : "Fewer dirty diapers"
        case .totalDiapers: up ? "More Diaper changes" : "Fewer Diaper changes"
        case .totalFeeds: up ? "More Feeds" : "Fewer Feeds"
        case .breastfeeds: up ? "More Breastfeeds" : "Fewer Breastfeeds"
        case .bottleFeeds: up ? "More Bottle feeds" : "Fewer Bottle feeds"
        case .overnightBreastfeeds: up ? "A larger share of Breastfeeds Overnight" : "A larger share of Breastfeeds in Daytime"
        case .overnightBottles: up ? "A larger share of Bottle feeds Overnight" : "A larger share of Bottle feeds in Daytime"
        case .breastfeedTime: up ? "Later daily Breastfeed" : "Earlier daily Breastfeed"
        case .breastfeedInterval: up ? "Breastfeeds further apart" : "Breastfeeds closer together"
        case .bottleInterval: up ? "Bottle feeds further apart" : "Bottle feeds closer together"
        case .bottleAmount: up ? "Larger Bottle feeds" : "Smaller Bottle feeds"
        case .bottleTime: up ? "Later daily Bottle feed" : "Earlier daily Bottle feed"
        case .pumpedVolume: up ? "More pumped per day" : "Less pumped per day"
        case .firstOvernightSleep: up ? "Longer first Overnight Sleep" : "Shorter first Overnight Sleep"
        case .dailySleep: up ? "More Sleep per day" : "Less Sleep per day"
        }
    }

    var destination: InsightDestination {
        switch self {
        case .wetDiapers, .dirtyDiapers, .totalDiapers: .chart(.diaper)
        case .totalFeeds: .chart(.breastfeed)
        case .breastfeeds, .breastfeedInterval, .breastfeedTime, .overnightBreastfeeds: .feedingDetail(.breastfeed)
        case .bottleFeeds, .bottleInterval, .bottleAmount, .bottleTime, .overnightBottles: .feedingDetail(.bottle)
        case .pumpedVolume: .feedingDetail(.pumping)
        case .firstOvernightSleep, .dailySleep: .chart(.sleep)
        }
    }
}

extension EntryPayload {
    /// `String(describing:)` everywhere but a Pumping session's amounts, a dictionary whose order changes between launches.
    fileprivate var canonicalDescription: String {
        guard case .pumping(let session) = self else { return String(describing: self) }
        let amounts = session.amounts.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.key.rawValue)=\($0.value.milliliters)" }
        return "pumping(\(session.timing)|\(amounts.joined(separator: ",")))"
    }
}
