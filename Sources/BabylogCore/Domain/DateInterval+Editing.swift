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

    private struct UntimedState: Hashable, Sendable {
        var at: Date
        var wasUnpicked: Bool
        var picked: PickedBound?
    }

    private var untimed: UntimedState?

    public init() {}

    public mutating func setTimed(
        _ timed: Bool,
        on bottle: inout BottleFeed,
        isNew: Bool,
        unpickedStart: inout Date?
    ) {
        if timed {
            guard bottle.start == nil else { return }
            untimed = UntimedState(at: bottle.at, wasUnpicked: unpickedStart == bottle.at, picked: nil)
            let start = bottle.at.addingTimeInterval(-15 * 60)
            bottle.end = bottle.at
            bottle.start = start
            bottle.at = start
            if isNew { unpickedStart = start }
        } else {
            guard bottle.start != nil else { return }
            if let untimed {
                switch untimed.picked {
                case nil:
                    bottle.at = untimed.at
                    unpickedStart = untimed.wasUnpicked ? untimed.at : nil
                case .start:
                    bottle.at = bottle.start ?? bottle.at
                    unpickedStart = nil
                case .end:
                    bottle.at = bottle.end ?? bottle.at
                    unpickedStart = nil
                }
            } else {
                bottle.at = bottle.start ?? bottle.at
            }
            bottle.start = nil
            bottle.end = nil
            untimed = nil
        }
    }

    public mutating func apply(_ times: DateInterval, picked: PickedBound?, to bottle: inout BottleFeed) {
        bottle.start = times.start
        bottle.at = times.start
        bottle.end = times.end
        guard let picked, var current = untimed else { return }
        if picked == .start || current.picked == nil {
            current.picked = picked
            untimed = current
        }
    }
}
