import Foundation
import Synchronization

/// The injected clock. Named `WallClock` because `Swift.Clock` already exists.
public protocol WallClock: Sendable {
    var now: Date { get }
}

public struct SystemClock: WallClock {
    public init() {}

    public var now: Date { Date() }
}

public final class FakeClock: WallClock {
    private let current: Mutex<Date>

    public init(now: Date) {
        current = Mutex(now)
    }

    public var now: Date {
        current.withLock { $0 }
    }

    public func set(_ date: Date) {
        current.withLock { $0 = date }
    }

    public func advance(by duration: Duration) {
        current.withLock { $0 += duration.timeInterval }
    }
}
