import Foundation

/// A custom schedule while a Member edits it. Its end and its number of days are two ways to set the same length.
///
/// Days cut from the end keep their targets until the edit is saved, so adding them back brings back what was entered.
public struct CustomScheduleDraft<Target: Equatable & Sendable>: Sendable {
    private static var standardLimit: Int { 365 }
    public var maximumDayCount: Int { max(Self.standardLimit, entered.count) }

    /// Moving it moves every day's target with it.
    public var start: CalendarDay
    private var length: Int
    private var entered: [Target]
    private var initialTarget: Target

    public init(start: CalendarDay, dayCount: Int, target: Target) {
        self.start = start
        length = min(max(dayCount, 1), Self.standardLimit)
        entered = Array(repeating: target, count: length)
        initialTarget = target
    }

    /// `targets` can't be empty.
    public init(start: CalendarDay, targets: [Target]) {
        self.start = start
        length = targets.count
        entered = targets
        initialTarget = targets[0]
    }

    public var targets: [Target] { Array(entered.prefix(length)) }

    /// Extending the schedule restores hidden days, then repeats the last target.
    public var dayCount: Int {
        get { length }
        set {
            let count = min(max(newValue, 1), maximumDayCount)
            if count > entered.count {
                entered += Array(repeating: entered[entered.count - 1], count: count - entered.count)
            }
            length = count
        }
    }

    /// The target of the day `index` days after the start.
    public subscript(index: Int) -> Target {
        get { entered[index] }
        set { entered[index] = newValue }
    }

    public func day(at index: Int, in calendar: Calendar) -> CalendarDay {
        start.adding(days: index, in: calendar)
    }

    /// The last day, inclusive.
    public func end(in calendar: Calendar) -> CalendarDay {
        day(at: length - 1, in: calendar)
    }

    public mutating func setEnd(_ day: CalendarDay, in calendar: Calendar) {
        dayCount = day.days(since: start, in: calendar) + 1
    }

    /// Puts `target` on every day, as long as no day has been changed from what they all started as.
    public mutating func reseed(_ target: Target) {
        guard entered.allSatisfy({ $0 == initialTarget }) else { return }
        mapTargets { _ in target }
    }

    public mutating func mapTargets(_ transform: (Target) -> Target) {
        entered = entered.map(transform)
        initialTarget = transform(initialTarget)
    }
}
