import Foundation

/// A running Timed entry's elapsed time in a form that keeps ticking on its own, for Live Activities, widgets,
/// and the Timer bar.
public struct TimerReading: Codable, Hashable, Sendable {
    /// One Side's time, or a whole timer's.
    public struct SideTime: Codable, Hashable, Sendable {
        /// Time from stretches that already ended.
        public var finished: TimeInterval
        /// When the running stretch started. `nil` unless it runs now.
        public var runningStart: Date?

        public init(finished: TimeInterval, runningStart: Date?) {
            self.finished = finished
            self.runningStart = runningStart
        }

        public var isRunning: Bool { runningStart != nil }

        /// The start a ticking clock counts from so it shows `finished` plus the running stretch.
        public var totalStart: Date? { runningStart?.addingTimeInterval(-finished) }
    }

    /// One line of a running timer: a Side with its own time, or the whole timer for Both and kinds without Sides.
    public struct Row: Hashable, Sendable {
        /// `nil` for kinds without Sides.
        public var side: PumpingBreast?
        public var time: SideTime
    }

    /// The running Side, or the last one once stopped. `nil` for kinds without Sides.
    public var breast: PumpingBreast?
    /// When the running stretch started: the running Side, or the whole timer for kinds without Sides. `nil` once stopped.
    public var stretchStart: Date?
    /// Time spent in Sides that already ended, or the whole timer once stopped.
    public var finished: TimeInterval
    public var left: SideTime
    public var right: SideTime
    public var both: SideTime
    /// Whether the underlying Timed entry has stopped, so its controls show frozen elapsed time until dismissed.
    public var isEnded: Bool

    public struct CategoryAppearance: Codable, Hashable, Sendable {
        public let iconSymbol: String?
        public let colorName: String?

        public init(_ category: CustomCategory) {
            iconSymbol = category.iconSymbol
            colorName = category.colorName
        }
    }

    public var categoryAppearance: CategoryAppearance?

    public init?(_ payload: EntryPayload) {
        switch payload {
        case .breastfeed(let breastfeed):
            guard let timer = breastfeed.timing.timer else { return nil }
            self.init(timer, as: PumpingBreast.init, ended: false)
        case .pumping(let pumping):
            guard let timer = pumping.timing.timer else { return nil }
            self.init(timer, as: { $0 }, ended: false)
        case .sleep, .custom:
            guard let start = payload.runningSince else { return nil }
            let none = SideTime(finished: 0, runningStart: nil)
            self.init(breast: nil, stretchStart: start, finished: 0, left: none, right: none, both: none, isEnded: false)
        case .diaper, .bottle, .measurement, .dose, .note:
            return nil
        }
    }

    /// The frozen reading for an ended Timed entry, shown on its ended Live Activity until iOS dismisses it.
    public static func ended(_ payload: EntryPayload) -> TimerReading? {
        switch payload {
        case .breastfeed(let breastfeed):
            guard let timer = breastfeed.timing.timer else { return nil }
            return TimerReading(timer, as: PumpingBreast.init, ended: true)
        case .pumping(let pumping):
            guard let timer = pumping.timing.timer else { return nil }
            return TimerReading(timer, as: { $0 }, ended: true)
        case .sleep(let sleep):
            guard let end = sleep.end else { return nil }
            let none = SideTime(finished: 0, runningStart: nil)
            return TimerReading(
                breast: nil,
                stretchStart: nil,
                finished: max(0, end.timeIntervalSince(sleep.start)),
                left: none,
                right: none,
                both: none,
                isEnded: true
            )
        case .custom(let custom):
            guard case .timed(let start, let end?) = custom.timing else { return nil }
            let none = SideTime(finished: 0, runningStart: nil)
            return TimerReading(
                breast: nil,
                stretchStart: nil,
                finished: max(0, end.timeIntervalSince(start)),
                left: none,
                right: none,
                both: none,
                isEnded: true
            )
        case .diaper, .bottle, .measurement, .dose, .note:
            return nil
        }
    }

    private init?<Choice>(_ timer: SideTimer<Choice>, as breast: (Choice) -> PumpingBreast, ended: Bool) {
        let timerEnded: Bool
        if case .running = timer.state { timerEnded = false } else { timerEnded = true }
        guard let last = timer.sides.last, timerEnded == ended else { return nil }
        let running = !ended && last.end == nil ? last : nil
        func time(_ side: PumpingBreast) -> SideTime {
            let finished = timer.sides.reduce(0) { total, each in
                guard breast(each.breast) == side, let end = each.end else { return total }
                return total + end.timeIntervalSince(each.start)
            }
            let start = running.flatMap { breast($0.breast) == side ? $0.start : nil }
            return SideTime(finished: finished, runningStart: start)
        }
        let finished = timer.sides.reduce(0) { total, side in
            guard let end = side.end else { return total }
            return total + end.timeIntervalSince(side.start)
        }
        self.init(
            breast: breast(last.breast),
            stretchStart: running?.start,
            finished: finished,
            left: time(.left),
            right: time(.right),
            both: time(.both),
            isEnded: ended
        )
    }

    private init(
        breast: PumpingBreast?,
        stretchStart: Date?,
        finished: TimeInterval,
        left: SideTime,
        right: SideTime,
        both: SideTime,
        isEnded: Bool
    ) {
        self.breast = breast
        self.stretchStart = stretchStart
        self.finished = finished
        self.left = left
        self.right = right
        self.both = both
        self.isEnded = isEnded
    }

    private enum CodingKeys: String, CodingKey {
        case breast, stretchStart, finished, left, right, both, isEnded, categoryAppearance
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        breast = try container.decodeIfPresent(PumpingBreast.self, forKey: .breast)
        stretchStart = try container.decodeIfPresent(Date.self, forKey: .stretchStart)
        finished = try container.decode(TimeInterval.self, forKey: .finished)
        left = try container.decode(SideTime.self, forKey: .left)
        right = try container.decode(SideTime.self, forKey: .right)
        both = try container.decode(SideTime.self, forKey: .both)
        let decodedEnded = try container.decodeIfPresent(Bool.self, forKey: .isEnded) ?? false
        categoryAppearance = try container.decodeIfPresent(CategoryAppearance.self, forKey: .categoryAppearance)
        isEnded = decodedEnded || stretchStart == nil
    }

    public func elapsed(at now: Date) -> TimeInterval {
        finished + (stretchStart.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    public var totalStart: Date? { stretchStart?.addingTimeInterval(-finished) }

    /// The whole timer's time.
    public var total: SideTime { SideTime(finished: finished, runningStart: stretchStart) }

    /// A Pumping session whose running or last Side is Both.
    public var isBothPumping: Bool { breast == .both }

    public func sideTime(for side: PumpingBreast) -> SideTime {
        switch side {
        case .left: left
        case .right: right
        case .both: both
        }
    }

    /// Left and Right, each with its own time, for a Breastfeed or a Pumping session on one breast.
    /// One row with the whole timer for Both and for kinds without Sides.
    public var rows: [Row] {
        switch breast {
        case .left, .right: [Row(side: .left, time: left), Row(side: .right, time: right)]
        case .both, nil: [Row(side: breast, time: total)]
        }
    }

    /// The running row's time, or the whole timer's while paused.
    public var current: SideTime {
        rows.first { $0.time.isRunning }?.time ?? total
    }
}
