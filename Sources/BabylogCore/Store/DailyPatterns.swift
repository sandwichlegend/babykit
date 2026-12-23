import Foundation

/// The kinds a daily patterns chart draws. Measurements stay off it.
public enum PatternKind: String, Hashable, Sendable, CaseIterable {
    case sleep
    case breastfeed
    case bottle
    case diaper
    case pumping
    case custom
}

/// Where an Entry sits on one day, in minutes of the day's wall-clock time from `0` to `1440`.
public enum PatternMark: Hashable, Sendable {
    /// A Timed entry's stretch on this day. A stretch that crosses midnight starts at `0` on the next day and ends at `1440` on the first.
    case timed(startMinute: Double, endMinute: Double, continuedFromPreviousDay: Bool, isRunning: Bool)
    case moment(minute: Double)
}

/// What a patterns chart says about an Entry when its day is expanded.
public enum PatternDetail: Hashable, Sendable {
    case sleep(duration: TimeInterval, location: SleepLocation?)
    /// `duration` is `nil` for a Moment. `left` and `right` are each breast's time, `sides` the breasts in the order fed.
    case breastfeed(duration: TimeInterval?, left: TimeInterval, right: TimeInterval, sides: [Breast])
    /// `duration` is `nil` for a Moment.
    case bottle(duration: TimeInterval?, amount: Volume?, contents: BottleContents?)
    case diaper(DiaperContents)
    /// `duration` is `nil` for a Moment. `amount` adds up both breasts.
    case pumping(duration: TimeInterval?, amount: Volume?, sides: [PumpingBreast])
    /// `duration` is `nil` for a Moment.
    case custom(category: CustomCategory, duration: TimeInterval?, value: Double?)
}

/// One Entry's mark on one day.
public struct PatternEvent: Hashable, Sendable, Identifiable {
    public var id: String
    public var entryID: EntryID
    public var kind: PatternKind
    public var mark: PatternMark
    /// When the whole Entry started, which may be an earlier day.
    public var startedAt: Date
    public var detail: PatternDetail

    public init(id: String, entryID: EntryID, kind: PatternKind, mark: PatternMark, startedAt: Date, detail: PatternDetail) {
        self.id = id
        self.entryID = entryID
        self.kind = kind
        self.mark = mark
        self.startedAt = startedAt
        self.detail = detail
    }
}

public struct PatternDay: Hashable, Sendable, Identifiable {
    /// The start of the day.
    public var day: Date
    /// In the order they start on this day.
    public var events: [PatternEvent]

    public var id: Date { day }
}

/// When each kind of Entry happened over the last days, one column per day, ending today.
public struct DailyPatterns: Hashable, Sendable {
    /// Oldest first, ending today.
    public var days: [PatternDay]
    /// Now, in minutes of today's wall-clock time.
    public var nowMinute: Double

    public var isEmpty: Bool {
        days.allSatisfy(\.events.isEmpty)
    }

    /// A Timed entry is split at each midnight it runs through, a running one up to `now`.
    /// A Breastfeed or Pumping session draws as one stretch from its first Side's start to its end,
    /// or its last Side's end while paused. A Bottle feed is timed only when its end comes after its start.
    init(days: [Date], now: Date, calendar: Calendar, entries: some Sequence<Entry>, categories: some Sequence<CustomCategory>) {
        let clock = WallClockDays(days: days, calendar: calendar)
        let categories = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        var events = Array(repeating: [PatternEvent](), count: days.count)

        for entry in entries where entry.deletedAt == nil {
            guard let (kind, span, detail) = Self.shape(entry.payload, now: now, categories: categories) else { continue }
            for (day, mark) in clock.marks(for: span, now: now) {
                events[day].append(PatternEvent(
                    id: "\(entry.id.rawValue)@\(day)",
                    entryID: entry.id,
                    kind: kind,
                    mark: mark,
                    startedAt: span.start,
                    detail: detail
                ))
            }
        }

        self.days = zip(days, events).map { day, events in
            PatternDay(day: day, events: events.sorted { ($0.mark.startMinute, $0.startedAt, $0.id) < ($1.mark.startMinute, $1.startedAt, $1.id) })
        }
        nowMinute = clock.minute(of: now, on: days.count - 1)
    }

    private static func shape(
        _ payload: EntryPayload,
        now: Date,
        categories: [CustomCategoryID: CustomCategory]
    ) -> (PatternKind, PatternSpan, PatternDetail)? {
        switch payload {
        case .sleep(let sleep):
            let span = PatternSpan(start: sleep.start, end: sleep.end)
            return (.sleep, span, .sleep(duration: span.duration(now: now), location: sleep.location))
        case .breastfeed(let feed):
            guard let span = PatternSpan(feed.timing) else { return nil }
            let timer = feed.timing.timer
            let detail = PatternDetail.breastfeed(
                duration: timer?.elapsed(at: now),
                left: timer?.elapsed(on: .left, at: now) ?? 0,
                right: timer?.elapsed(on: .right, at: now) ?? 0,
                sides: feed.timing.breasts.uniqued()
            )
            return (.breastfeed, span, detail)
        case .bottle(let feed):
            let span = if let start = feed.start, let end = feed.end, start < end {
                PatternSpan(start: start, end: end)
            } else {
                PatternSpan(moment: feed.at)
            }
            return (.bottle, span, .bottle(duration: span.moment ? nil : span.duration(now: now), amount: feed.amount, contents: feed.contents))
        case .diaper(let change):
            return (.diaper, PatternSpan(moment: change.at), .diaper(change.contents))
        case .pumping(let session):
            guard let span = PatternSpan(session.timing) else { return nil }
            let total = session.amounts.values.reduce(0) { $0 + $1.milliliters }
            let detail = PatternDetail.pumping(
                duration: session.timing.timer?.elapsed(at: now),
                amount: total > 0 ? Volume(milliliters: total) : nil,
                sides: session.timing.breasts.uniqued()
            )
            return (.pumping, span, detail)
        case .custom(let logged):
            guard let category = categories[logged.categoryID] else { return nil }
            let span = switch logged.timing {
            case .moment(let at): PatternSpan(moment: at)
            case .timed(let start, let end): PatternSpan(start: start, end: end)
            }
            return (.custom, span, .custom(category: category, duration: span.moment ? nil : span.duration(now: now), value: logged.value))
        case .measurement, .dose, .note:
            return nil
        }
    }
}

extension PatternMark {
    public var startMinute: Double {
        switch self {
        case .timed(let start, _, _, _): start
        case .moment(let minute): minute
        }
    }
}

/// An Entry's place in time: a Moment, or a stretch whose `end` is `nil` while it runs.
private struct PatternSpan {
    var start: Date
    var end: Date?
    var moment = false

    init(start: Date, end: Date?) {
        self.start = start
        self.end = end
    }

    init(moment at: Date) {
        start = at
        end = at
        moment = true
    }

    /// `nil` for a timed one with no Side yet.
    init?<Choice>(_ timing: SideTiming<Choice>) {
        switch timing {
        case .moment(let at, _):
            self.init(moment: at)
        case .timed(let timer):
            guard let first = timer.sides.first else { return nil }
            self.init(start: first.start, end: timer.endedAt ?? timer.sides.last?.end)
        }
    }

    func duration(now: Date) -> TimeInterval {
        max(0, (end ?? now).timeIntervalSince(start))
    }
}

/// Places Entries on each day's wall clock.
private struct WallClockDays {
    let intervals: [DateInterval]
    let calendar: Calendar

    init(days: [Date], calendar: Calendar) {
        intervals = days.map { calendar.dateInterval(of: .day, for: $0)! }
        self.calendar = calendar
    }

    /// The wall-clock time of `date` on `day`, so 09:00 sits at 540 even on a daylight saving day.
    /// Before the day is `0` and after it is `1440`.
    func minute(of date: Date, on day: Int) -> Double {
        let interval = intervals[day]
        if date <= interval.start { return 0 }
        if date >= interval.end { return 1440 }
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        return min(1440, Double(time.hour! * 60 + time.minute!) + Double(time.second!) / 60)
    }

    func marks(for span: PatternSpan, now: Date) -> [(day: Int, mark: PatternMark)] {
        if span.moment {
            guard let day = intervals.firstIndex(where: { $0.start <= span.start && span.start < $0.end }) else { return [] }
            return [(day, .moment(minute: minute(of: span.start, on: day)))]
        }
        let end = max(span.start, span.end ?? now)
        return intervals.indices.compactMap { day in
            let interval = intervals[day]
            let touches = span.start < interval.end && (end > interval.start || (end == span.start && span.start >= interval.start))
            guard touches else { return nil }
            let startMinute = minute(of: span.start, on: day)
            let endMinute = max(startMinute, minute(of: end, on: day))
            return (day, .timed(
                startMinute: startMinute,
                endMinute: endMinute,
                continuedFromPreviousDay: span.start < interval.start,
                isRunning: span.end == nil && end <= interval.end
            ))
        }
    }
}

extension Array where Element: Hashable {
    fileprivate func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

extension BabyLog {
    /// When each kind of Entry happened on each of the last `days` days, ending today.
    public func dailyPatterns(for babyID: BabyID, days count: Int = 7, calendar: Calendar = .current) throws -> DailyPatterns {
        guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        let today = calendar.startOfDay(for: now)
        let days = (0..<count).reversed().map { calendar.date(byAdding: .day, value: -$0, to: today)! }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let (id, from, running) = (babyID.rawValue, days[0], Date.distantFuture)
        let entries = try entries(matching: #Predicate {
            $0.babyID == id && $0.deletedAt == nil && $0.startedAt < tomorrow && ($0.endedAt ?? running) >= from
        })
        let categories = try values(of: CustomCategory.self, in: baby.familyID)
        return DailyPatterns(days: days, now: now, calendar: calendar, entries: entries, categories: categories)
    }
}
