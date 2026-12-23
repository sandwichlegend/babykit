import Foundation

extension SideTiming {
    /// The same Sides as a Moment at the first Side's start, without their times.
    /// Back-to-back Sides on the same breast, which a pause leaves behind, become one.
    public var asMoment: SideTiming {
        guard case .timed(let timer) = self else { return self }
        var sides: [Choice] = []
        for side in timer.sides where side.breast != sides.last {
            sides.append(side.breast)
        }
        return .moment(at: timer.sides.first?.start ?? timer.endedAt ?? .distantPast, sides: sides)
    }

    /// A Moment's Sides timed one after another from its time, `sideLength` each,
    /// moved earlier when they would end after `now`.
    public func timed(sideLength: TimeInterval, now: Date) -> SideTiming {
        guard case .moment(let at, let breasts) = self else { return self }
        let start = min(at, now - sideLength * Double(breasts.count))
        let sides = breasts.enumerated().map { index, breast in
            Side(breast: breast, start: start + sideLength * Double(index), end: start + sideLength * Double(index + 1))
        }
        return .timed(SideTimer(sides: sides, endedAt: sides.last?.end ?? start))
    }
}

extension CustomTiming {
    public var isMoment: Bool {
        if case .moment = self { true } else { false }
    }

    /// A Moment at the start.
    public var asMoment: CustomTiming { .moment(at: start) }

    /// A Moment timed from its time for `length`, moved earlier when it would end after `now`.
    public func timed(length: TimeInterval, now: Date) -> CustomTiming {
        guard case .moment(let at) = self else { return self }
        let start = min(at, now - length)
        return .timed(start: start, end: start + length)
    }
}
