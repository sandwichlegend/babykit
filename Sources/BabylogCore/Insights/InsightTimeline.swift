import Foundation

enum InsightTime {
    static let minute: TimeInterval = 60
    static let hour: TimeInterval = 3600
    static let day: TimeInterval = 86_400
}

/// One Baby's active Entries over the Insight lookback, split by kind, with the windows and formatting every analyzer shares.
struct InsightTimeline {
    struct Feed {
        var at: Date
        var isBottle: Bool
    }

    struct Bottle {
        var at: Date
        var end: Date
        var milliliters: Double?
        var contents: BottleContents?
    }

    struct TimedBreastfeed {
        var start: Date
        var end: Date
        var left: TimeInterval
        var right: TimeInterval

        var total: TimeInterval { left + right }
    }

    struct SleepStretch {
        var start: Date
        /// `nil` while it runs.
        var end: Date?
        var location: SleepLocation?

        var duration: TimeInterval? { end.map { $0.timeIntervalSince(start) } }
    }

    struct Diaper {
        var at: Date
        var contents: DiaperContents

        var isWet: Bool { contents != .dirty }
        var isDirty: Bool { contents != .wet }
    }

    struct Pump {
        var at: Date
        var milliliters: Double?
    }

    static let lookbackDays = 30

    let baby: Baby
    let now: Date
    let calendar: Calendar
    let overnight: OvernightWindow
    let units: UnitSystem
    /// Oldest first.
    let entries: [Entry]
    let medications: [MedicationID: Medication]
    let categories: [CustomCategoryID: CustomCategory]

    private(set) var feeds: [Feed] = []
    private(set) var bottles: [Bottle] = []
    private(set) var breastfeeds: [TimedBreastfeed] = []
    private(set) var sleeps: [SleepStretch] = []
    private(set) var diapers: [Diaper] = []
    private(set) var pumps: [Pump] = []

    init(
        baby: Baby,
        now: Date,
        calendar: Calendar,
        overnight: OvernightWindow,
        units: UnitSystem,
        entries: [Entry],
        medications: [Medication],
        categories: [CustomCategory]
    ) {
        self.baby = baby
        self.now = now
        self.calendar = calendar
        self.overnight = overnight
        self.units = units
        self.entries = entries.sorted { ($0.startedAt, $0.id.rawValue) < ($1.startedAt, $1.id.rawValue) }
        self.medications = Dictionary(medications.map { ($0.id, $0) }) { first, _ in first }
        self.categories = Dictionary(categories.map { ($0.id, $0) }) { first, _ in first }
        for entry in self.entries { add(entry) }
    }

    private mutating func add(_ entry: Entry) {
        let start = entry.startedAt
        switch entry.payload {
        case .breastfeed(let feed):
            feeds.append(Feed(at: start, isBottle: false))
            if let timer = feed.timing.timer, let end = timer.endedAt {
                breastfeeds.append(TimedBreastfeed(start: start, end: end, left: timer.elapsed(on: .left, at: end), right: timer.elapsed(on: .right, at: end)))
            }
        case .bottle(let bottle):
            feeds.append(Feed(at: start, isBottle: true))
            let milliliters = bottle.amount.map(\.milliliters).flatMap { $0 > 0 ? $0 : nil }
            bottles.append(Bottle(at: start, end: max(start, bottle.end ?? bottle.at), milliliters: milliliters, contents: bottle.contents))
        case .sleep(let sleep):
            sleeps.append(SleepStretch(start: sleep.start, end: sleep.end, location: sleep.location))
        case .diaper(let change):
            diapers.append(Diaper(at: change.at, contents: change.contents))
        case .pumping(let session):
            let total = session.amounts.values.reduce(0) { $0 + $1.milliliters }
            pumps.append(Pump(at: start, milliliters: total > 0 ? total : nil))
        case .dose, .custom, .measurement, .note:
            break
        }
    }
}

extension InsightTimeline {
    var recentWeek: DateInterval { trailing(days: 7, endingAt: now) }
    var priorWeek: DateInterval { trailing(days: 7, endingAt: now - 7 * InsightTime.day) }
    var today: Date { calendar.startOfDay(for: now) }

    func trailing(days: Int, endingAt end: Date) -> DateInterval {
        DateInterval(start: end - Double(days) * InsightTime.day, end: end)
    }

    /// The window cut into 24-hour slices, newest first.
    func slices(of window: DateInterval) -> [DateInterval] {
        let count = Int((window.duration / InsightTime.day).rounded())
        return (0..<count).map { index in
            DateInterval(start: window.end - Double(index + 1) * InsightTime.day, end: window.end - Double(index) * InsightTime.day)
        }
    }

    func sleepTime(in window: DateInterval) -> TimeInterval {
        sleeps.reduce(0) { $0 + window.overlapTime(from: $1.start, to: $1.end ?? now) }
    }

    func feedIntervals(endingIn window: DateInterval, bottles: Bool? = nil) -> [TimeInterval] {
        feedGaps(bottles: bottles, endingWhen: window.covers).map(\.duration)
    }

    func feedGaps(bottles: Bool, on day: DateInterval) -> [DateInterval] {
        guard feeds.count(where: { $0.isBottle == bottles && day.containsDayMoment($0.at) }) >= 2 else { return [] }
        return feedGaps(bottles: bottles, endingWhen: day.containsDayMoment)
    }

    private func feedGaps(bottles: Bool?, endingWhen includes: (Date) -> Bool) -> [DateInterval] {
        let feeds = bottles.map { kind in self.feeds.filter { $0.isBottle == kind } } ?? self.feeds
        return zip(feeds, feeds.dropFirst()).compactMap { previous, next in
            guard includes(next.at) else { return nil }
            let gap = next.at.timeIntervalSince(previous.at)
            return gap > 0 && gap <= 12 * InsightTime.hour ? DateInterval(start: previous.at, end: next.at) : nil
        }
    }

    func isNight(_ date: Date) -> Bool {
        overnight.contains(date, in: calendar)
    }

    /// Gaps between consecutive ended daytime Sleeps, by when the gap ended, leaving out ones too short or long to be a wake window.
    func wakeWindows(endingIn window: DateInterval) -> [TimeInterval] {
        let naps = sleeps.filter { $0.end != nil && !isNight($0.start) }
        return zip(naps, naps.dropFirst()).compactMap { previous, next in
            guard window.covers(next.start), let end = previous.end else { return nil }
            let gap = next.start.timeIntervalSince(end)
            return gap >= 20 * InsightTime.minute && gap <= 8 * InsightTime.hour ? gap : nil
        }
    }

    func dayInterval(_ day: Date) -> DateInterval {
        calendar.dateInterval(of: .day, for: day)!
    }
}

extension DateInterval {
    /// After the start, up to and including the end, like the last 24 hours.
    func covers(_ moment: Date) -> Bool {
        start < moment && moment <= end
    }

    /// From midnight up to the next midnight, so 00:00:00 belongs to the day it starts.
    func containsDayMoment(_ moment: Date) -> Bool {
        start <= moment && moment < end
    }

    func overlapTime(from start: Date, to end: Date) -> TimeInterval {
        max(0, min(end, self.end).timeIntervalSince(max(start, self.start)))
    }
}

extension Array where Element == Double {
    var mean: Double? { isEmpty ? nil : reduce(0, +) / Double(count) }

    var median: Double? {
        guard !isEmpty else { return nil }
        let sorted = sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}

/// Formats Insight and Ask numbers the same way everywhere, in English to match the copy around them.
enum InsightFormat {
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        let (hours, rest) = (minutes / 60, minutes % 60)
        if hours == 0 { return "\(rest)m" }
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
    }

    static func volume(_ milliliters: Double, _ units: UnitSystem) -> String {
        switch units {
        case .metric: "\(Int(milliliters.rounded())) mL"
        case .imperial: "\(decimal(milliliters / DisplayUnit.fluidOunces.metric(from: 1))) oz"
        }
    }

    /// One decimal, dropping a trailing `.0`.
    static func decimal(_ value: Double) -> String {
        let text = String(format: "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    static func amount(_ value: Double, maxFractionDigits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0...maxFractionDigits)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    static func rate(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    static func day(_ date: Date, _ calendar: Calendar) -> String {
        formatter("MMM d", calendar).string(from: date)
    }

    static func moment(_ date: Date, _ calendar: Calendar) -> String {
        formatter("MMM d, h:mm a", calendar).string(from: date)
    }

    static func range(_ window: DateInterval, _ calendar: Calendar) -> String {
        let last = max(window.start, window.end - 1)
        let (from, to) = (day(window.start, calendar), day(last, calendar))
        return from == to ? from : "\(from) – \(to)"
    }

    static func rangeWithYear(_ first: Date, _ last: Date, _ calendar: Calendar) -> String {
        let year = formatter("yyyy", calendar)
        let (firstYear, lastYear) = (year.string(from: first), year.string(from: last))
        let (from, to) = (day(first, calendar), day(last, calendar))
        if from == to && firstYear == lastYear { return "\(from), \(lastYear)" }
        return firstYear == lastYear ? "\(from) – \(to), \(lastYear)" : "\(from), \(firstYear) – \(to), \(lastYear)"
    }

    static func dayRange(_ days: some Collection<Date>, _ calendar: Calendar) -> String {
        guard let first = days.first, let last = days.max() else { return "" }
        let (from, to) = (day(first, calendar), day(last, calendar))
        return from == to ? from : "\(from) – \(to)"
    }

    static func clock(_ seconds: TimeInterval, _ calendar: Calendar) -> String {
        let minutes = Int((seconds / 60).rounded())
        let time = ClockTime(minutesFromMidnight: minutes)
        let date = time.date(on: Date(timeIntervalSinceReferenceDate: 0), in: calendar)
        return formatter("h:mm a", calendar).string(from: date)
    }

    private static func formatter(_ format: String, _ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter
    }
}

extension BabyLog {
    func insightTimeline(for babyID: BabyID, unitSystem: UnitSystem, calendar: Calendar, reading: DateInterval? = nil) throws -> InsightTimeline {
        guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        let lookback = calendar.date(byAdding: .day, value: -InsightTimeline.lookbackDays, to: calendar.startOfDay(for: now))!
        let (id, start, end, running) = (babyID.rawValue, reading?.start ?? lookback, reading?.end ?? .distantFuture, Date.distantFuture)
        let entries = try entries(matching: #Predicate {
            $0.babyID == id && $0.deletedAt == nil && ($0.endedAt ?? running) >= start && $0.startedAt <= end
        })
        let overnight = try family(baby.familyID)?.settings.overnight ?? .default
        return InsightTimeline(
            baby: baby,
            now: now,
            calendar: calendar,
            overnight: overnight,
            units: unitSystem,
            entries: entries,
            medications: try medications(in: baby.familyID, includeArchived: true),
            categories: try values(of: CustomCategory.self, in: baby.familyID)
        )
    }
}
