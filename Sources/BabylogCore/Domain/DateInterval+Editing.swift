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
