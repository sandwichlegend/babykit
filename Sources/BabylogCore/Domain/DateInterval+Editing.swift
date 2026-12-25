import Foundation

extension DateInterval {
    /// These times from a start the Member picked, keeping the length. When that would end after `latest`, it ends at
    /// `latest` instead, and a start after `latest` stops there.
    public func starting(at start: Date, endingBy latest: Date?) -> DateInterval {
        let start = latest.map { min(start, $0) } ?? start
        let end = latest.map { min(start + duration, $0) } ?? start + duration
        return DateInterval(start: start, end: end)
    }

    /// These times with a length the Member picked, starting earlier when they would end after `latest`.
    public func lasting(_ length: TimeInterval, endingBy latest: Date?) -> DateInterval {
        DateInterval(start: latest.map { min(start, $0 - length) } ?? start, duration: length)
    }

    /// These times with an end the Member picked, stopping at `latest`. A later end keeps the start; an end before the
    /// start keeps the length, so the start moves earlier with it.
    public func ending(at end: Date, endingBy latest: Date?) -> DateInterval {
        let end = latest.map { Swift.min(end, $0) } ?? end
        return end < start ? DateInterval(start: end - duration, end: end) : DateInterval(start: start, end: end)
    }
}

public struct BottleTimingEditor: Hashable, Sendable {
    public enum PickedBound: Hashable, Sendable {
        case start
        case end
    }

    public init() {}

    public mutating func setTimed(
        _ timed: Bool,
        on bottle: inout BottleFeed,
        isNew: Bool,
        unpickedStart: inout Date?
    ) {
        if timed {
            let start = bottle.at.addingTimeInterval(-15 * 60)
            bottle.end = bottle.at
            bottle.start = start
            bottle.at = start
            if isNew { unpickedStart = start }
        } else {
            bottle.start = nil
            bottle.end = nil
        }
    }

    public mutating func apply(_ times: DateInterval, picked: PickedBound?, to bottle: inout BottleFeed) {
        bottle.start = times.start
        bottle.at = times.start
        bottle.end = times.end
    }
}
