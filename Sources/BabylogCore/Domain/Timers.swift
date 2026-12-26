import Foundation

public enum TimerError: Error, Hashable, Sendable {
    /// The Entry is not a Timed entry, or the payload is not a running one.
    case notATimer
    /// Only a Breastfeed or a Pumping session has Sides to switch.
    case hasNoSides
    case alreadyEnded
    /// Only an ended Breastfeed or Pumping session can be continued.
    case notEnded
    case noSides
    case endsBeforeStart
    case sidesOverlap
    case inFuture
    /// Switching from a Both Side needs the Side to switch to.
    case noOtherSide
}

public enum TimerToggle: Hashable, Sendable {
    case started(Entry)
    case ended(Entry)
}

public enum TimerStart: Hashable, Sendable {
    case started(Entry)
    /// A Timed entry of the same kind already runs for this Baby. Nothing was started.
    case alreadyRunning(Entry)
}

extension EntryPayload {
    /// The key for both the Timer limit and the one-running-per-Baby rule. `nil` for kinds without a timer.
    public var timerKind: TimerKind? {
        switch self {
        case .diaper, .bottle, .measurement, .dose, .note: nil
        case .breastfeed(let breastfeed): breastfeed.timing.timer == nil ? nil : .side
        case .pumping(let pumping): pumping.timing.timer == nil ? nil : .pumping
        case .sleep: .sleep
        case .custom(let custom):
            if case .timed = custom.timing { .custom(custom.categoryID) } else { nil }
        }
    }

    public func validateTimes(now: Date) throws(TimerError) {
        switch self {
        case .diaper, .bottle, .measurement:
            return
        case .dose(let dose):
            if dose.at > now { throw .inFuture }
        case .note(let note):
            if note.at > now { throw .inFuture }
        case .breastfeed(let breastfeed):
            try validate(breastfeed.timing, now: now)
        case .pumping(let pumping):
            try validate(pumping.timing, now: now)
        case .sleep(let sleep):
            try validate(start: sleep.start, end: sleep.end, now: now)
        case .custom(let custom):
            switch custom.timing {
            case .moment: return
            case .timed(let start, let end): try validate(start: start, end: end, now: now)
            }
        }
    }

    private func validate(start: Date, end: Date?, now: Date) throws(TimerError) {
        if let end, end < start { throw .endsBeforeStart }
        if max(start, end ?? start) > now { throw .inFuture }
    }

    private func validate<Choice>(_ timing: SideTiming<Choice>, now: Date) throws(TimerError) {
        switch timing {
        case .timed(let timer):
            try validate(sides: timer.sides, endedAt: timer.endedAt, now: now)
        case .moment(let at, let sides):
            if sides.isEmpty { throw .noSides }
            if at > now { throw .inFuture }
        }
    }

    private func validate<Choice>(sides: [Side<Choice>], endedAt: Date?, now: Date) throws(TimerError) {
        guard let last = sides.last else { throw .noSides }
        for side in sides {
            try validate(start: side.start, end: side.end, now: now)
        }
        for (side, next) in zip(sides, sides.dropFirst()) {
            guard let end = side.end, end <= next.start else { throw .sidesOverlap }
        }
        if let endedAt {
            guard let lastEnd = last.end, lastEnd <= endedAt else { throw .endsBeforeStart }
            if endedAt > now { throw .inFuture }
        }
    }
}

extension Breast {
    public var other: Breast {
        switch self {
        case .left: .right
        case .right: .left
        }
    }
}

extension SideTimer {
    public func elapsed(at now: Date) -> TimeInterval {
        sides.reduce(0) { $0 + (($1.end ?? now).timeIntervalSince($1.start)) }
    }

    public func elapsed(on breast: Choice, at now: Date) -> TimeInterval {
        sides.filter { $0.breast == breast }.reduce(0) { $0 + (($1.end ?? now).timeIntervalSince($1.start)) }
    }
}

extension SideTimer {
    mutating func switchSide(to target: Choice? = nil, at time: Date) throws(TimerError) {
        switch state {
        case .ended: throw .alreadyEnded
        case .running:
            guard let last = sides.last else { throw .noSides }
            guard let breast = target ?? last.breast.opposite else { throw .noOtherSide }
            sides[sides.count - 1].end = time
            sides.append(Side(breast: breast, start: time))
        }
    }

    public mutating func put(on target: Choice, at time: Date) throws(TimerError) {
        switch state {
        case .running(let side) where side.breast == target: return
        case .running, .ended: try switchSide(to: target, at: time)
        }
    }

    /// Continues an ended timer after a break: reopens it with a new Side on `target` from `time`.
    /// The break stays a gap between Sides, so it never counts toward the timer's time.
    public mutating func `continue`(on target: Choice, at time: Date) throws(TimerError) {
        guard case .ended = state else { throw .notEnded }
        guard let lastEnd = sides.last?.end else { throw .noSides }
        guard time >= lastEnd else { throw .sidesOverlap }
        endedAt = nil
        sides.append(Side(breast: target, start: time, continued: true))
    }

    public mutating func end(at time: Date) throws(TimerError) {
        switch state {
        case .ended: throw .alreadyEnded
        case .running:
            sides[sides.count - 1].end = time
            endedAt = time
        }
    }
}

extension SideTimer where Choice == Breast {
    /// The breast to start the next Breastfeed on after this timed one: the one it spent less time on,
    /// or the one it ended on when both got the same time.
    public func nextSide(at now: Date) -> Breast? {
        guard let endedOn = sides.last?.breast else { return nil }
        let end = endedAt ?? now
        let other = endedOn.other
        return elapsed(on: other, at: end) < elapsed(on: endedOn, at: end) ? other : endedOn
    }
}

extension SideTiming where Choice == Breast {
    /// The breast to start the next Breastfeed on after this one: the one a timed Breastfeed spent
    /// less time on, or the one it ended on when both got the same time, or a Moment's last Side.
    public func nextSide(at now: Date) -> Breast? {
        switch self {
        case .moment(_, let sides): sides.last
        case .timed(let timer): timer.nextSide(at: now)
        }
    }
}

extension SideTimer {
    var unbrokenSince: Date? {
        var since = sides.last?.start
        for (side, next) in zip(sides, sides.dropFirst()).reversed() {
            guard !next.continued, side.end == next.start, next.start == since else { break }
            since = side.start
        }
        return since
    }
}

extension SideTimer {
    /// Two phones can merge an end from one with a Side switch from the other, or read a legacy paused session.
    /// Every device reads such a session the same valid way: a closed last Side with no end sets its end to that Side,
    /// an open Side closes at the end or at its own start when it began after the end, Sides of no length go,
    /// and the end moves to the last Side's end when that is later.
    func reconciled() -> Self {
        var result = self
        if result.endedAt == nil, let lastEnd = result.sides.last?.end {
            result.endedAt = lastEnd
        }
        guard let endedAt = result.endedAt else { return result }
        let closed = result.sides.map { side in
            Side(breast: side.breast, start: side.start, end: side.end ?? max(endedAt, side.start), continued: side.continued)
        }
        let lasting = closed.filter { $0.end != $0.start }
        result.sides = lasting.isEmpty ? Array(closed.suffix(1)) : lasting
        if let lastEnd = result.sides.last?.end, lastEnd > endedAt { result.endedAt = lastEnd }
        return result
    }
}

public enum SleepPeriod: String, Hashable, Sendable, CaseIterable {
    case nap
    case night
}

extension Sleep {
    /// A Sleep that starts in the Family's Overnight is night sleep. Any other Sleep is a nap.
    public func period(overnight: OvernightWindow, in calendar: Calendar = .current) -> SleepPeriod {
        overnight.contains(start, in: calendar) ? .night : .nap
    }
}

public enum TimerCommand: String, Hashable, Sendable, CaseIterable {
    case switchSide
    case end
}

extension SideTimer {
    mutating func perform(_ command: TimerCommand, at time: Date) throws(TimerError) {
        switch command {
        case .switchSide: try switchSide(at: time)
        case .end: try end(at: time)
        }
    }
}

extension SideTiming {
    /// Changes the timer. A Moment has none to change.
    public mutating func updateTimer(_ change: (inout SideTimer<Choice>) throws(TimerError) -> Void) throws(TimerError) {
        guard case .timed(var timer) = self else { throw .notATimer }
        try change(&timer)
        self = .timed(timer)
    }
}

extension EntryPayload {
    mutating func perform(_ command: TimerCommand, at time: Date) throws(TimerError) {
        switch self {
        case .diaper, .bottle, .measurement, .dose, .note:
            throw .notATimer
        case .breastfeed(var breastfeed):
            try breastfeed.timing.updateTimer { timer throws(TimerError) in try timer.perform(command, at: time) }
            self = .breastfeed(breastfeed)
        case .pumping(var pumping):
            try pumping.timing.updateTimer { timer throws(TimerError) in try timer.perform(command, at: time) }
            self = .pumping(pumping)
        case .sleep(var sleep):
            guard command == .end else { throw .hasNoSides }
            guard sleep.end == nil else { throw .alreadyEnded }
            sleep.end = time
            self = .sleep(sleep)
        case .custom(var custom):
            guard case .timed(let start, let end) = custom.timing else { throw .notATimer }
            guard command == .end else { throw .hasNoSides }
            guard end == nil else { throw .alreadyEnded }
            custom.timing = .timed(start: start, end: time)
            self = .custom(custom)
        }
    }

    /// Continues an ended Breastfeed or Pumping session on `side` from `time`. A Moment has no timer to continue.
    mutating func `continue`(on side: QuickSide, at time: Date) throws(TimerError) {
        switch (self, side) {
        case (.breastfeed(var breastfeed), .breastfeed(let breast)):
            try breastfeed.timing.updateTimer { timer throws(TimerError) in try timer.continue(on: breast, at: time) }
            self = .breastfeed(breastfeed)
        case (.pumping(var pumping), .pumping(let breast)):
            try pumping.timing.updateTimer { timer throws(TimerError) in try timer.continue(on: breast, at: time) }
            self = .pumping(pumping)
        case (.breastfeed, _), (.pumping, _):
            throw .hasNoSides
        case (.diaper, _), (.bottle, _), (.sleep, _), (.measurement, _), (.custom, _), (.dose, _), (.note, _):
            throw .notATimer
        }
    }

    /// Reopens an ended Sleep or timed Custom entry so it keeps running from its original start.
    mutating func reopen() throws(TimerError) {
        switch self {
        case .sleep(var sleep):
            guard sleep.end != nil else { throw .notEnded }
            sleep.end = nil
            self = .sleep(sleep)
        case .custom(var custom):
            guard case .timed(let start, let end) = custom.timing else { throw .notATimer }
            guard end != nil else { throw .notEnded }
            custom.timing = .timed(start: start, end: nil)
            self = .custom(custom)
        case .diaper, .breastfeed, .bottle, .pumping, .measurement, .dose, .note:
            throw .notATimer
        }
    }

    /// When the stretch a Timer limit measures started, while it runs: the running Side of a Breastfeed,
    /// the Sides of a Pumping session since its last break, the whole of any other Timed entry.
    /// A paused Breastfeed or Pumping session has no running stretch.
    public var runningSince: Date? {
        switch self {
        case .diaper, .bottle, .measurement, .dose, .note:
            nil
        case .breastfeed(let breastfeed):
            if case .running(let side) = breastfeed.timing.timer?.state { side.start } else { nil }
        case .pumping(let pumping):
            if case .running = pumping.timing.timer?.state { pumping.timing.timer?.unbrokenSince } else { nil }
        case .sleep(let sleep):
            sleep.end == nil ? sleep.start : nil
        case .custom(let custom):
            if case .timed(let start, nil) = custom.timing { start } else { nil }
        }
    }
}

/// The question the app asks when a Side or Timed entry runs past its Timer limit.
public struct CheckIn: Hashable, Sendable, Identifiable {
    public var entryID: EntryID
    public var babyID: BabyID
    public var timerKind: TimerKind
    /// The running Side's breast, for a Breastfeed.
    public var breast: Breast?
    public var since: Date
    public var limit: Duration

    public init(entryID: EntryID, babyID: BabyID, timerKind: TimerKind, breast: Breast?, since: Date, limit: Duration) {
        self.entryID = entryID
        self.babyID = babyID
        self.timerKind = timerKind
        self.breast = breast
        self.since = since
        self.limit = limit
    }

    public var id: String { "\(entryID.rawValue)@\(Int(since.timeIntervalSinceReferenceDate))" }

    public var due: Date { since + limit.timeInterval }

    /// The X in "ended X ago": half the limit, in whole minutes.
    public var endedAgo: Duration {
        .seconds(max(1, Int(limit.timeInterval / 120)) * 60)
    }

    /// The check-ins for `entries` that have a limit and are not dismissed, soonest first.
    public static func pending(for entries: [Entry], limit: (TimerKind) -> Duration?) -> [CheckIn] {
        entries.compactMap { entry in
            guard entry.deletedAt == nil,
                  let kind = entry.payload.timerKind,
                  let since = entry.payload.runningSince,
                  entry.checkInDismissedFor != since,
                  let limit = limit(kind)
            else { return nil }
            return CheckIn(
                entryID: entry.id,
                babyID: entry.babyID,
                timerKind: kind,
                breast: entry.payload.runningBreast,
                since: since,
                limit: limit
            )
        }
        .sorted { ($0.due, $0.id) < ($1.due, $1.id) }
    }
}

public enum CheckInAnswer: Hashable, Sendable {
    /// Ends the running Side or Timed entry this long before the parent answered,
    /// but never before that Side or entry started.
    case endedAgo(Duration)
    /// Keeps the timer running and keeps this check-in from coming back.
    case stillGoing
}

/// What `TimerCoordinator` should change in `UNUserNotificationCenter` to match the active check-ins.
public struct CheckInPlan: Equatable, Sendable {
    public var removePending: [String]
    public var removeDelivered: [String]
    public var schedule: [CheckIn]

    public init(removePending: [String] = [], removeDelivered: [String] = [], schedule: [CheckIn] = []) {
        self.removePending = removePending
        self.removeDelivered = removeDelivered
        self.schedule = schedule
    }
}

/// Per-device record of check-ins already scheduled or delivered on this device, keyed by `CheckIn.id`
/// to its due timestamp in whole seconds. Kept out of iCloud so clearing a notification only quiets this device.
public struct CheckInSchedule: Equatable, Sendable {
    public static let storageKey = "checkInSchedule"

    public var recorded: [String: Int]

    public init(recorded: [String: Int] = [:]) {
        self.recorded = recorded
    }

    public mutating func reconcile(
        checkIns: [CheckIn],
        pendingIDs: [String],
        deliveredIDs: [String],
        authorized: Bool
    ) -> CheckInPlan {
        let wanted = Set(checkIns.map(\.id))
        let removePending = pendingIDs.filter { !wanted.contains($0) }
        let removeDelivered = deliveredIDs.filter { !wanted.contains($0) }
        recorded = recorded.filter { wanted.contains($0.key) }

        let delivered = Set(deliveredIDs)
        var schedule: [CheckIn] = []
        for checkIn in checkIns {
            let due = Self.dueStamp(for: checkIn)
            if recorded[checkIn.id] == due { continue }
            if recorded[checkIn.id] == nil && delivered.contains(checkIn.id) {
                recorded[checkIn.id] = due
                continue
            }
            if authorized {
                schedule.append(checkIn)
            }
        }
        return CheckInPlan(removePending: removePending, removeDelivered: removeDelivered, schedule: schedule)
    }

    public mutating func markScheduled(_ checkIn: CheckIn) {
        recorded[checkIn.id] = Self.dueStamp(for: checkIn)
    }

    public mutating func clearPending(_ pendingIDs: [String]) {
        for id in pendingIDs {
            recorded.removeValue(forKey: id)
        }
    }

    public static func load(from defaults: UserDefaults) -> CheckInSchedule {
        CheckInSchedule(recorded: defaults.dictionary(forKey: storageKey) as? [String: Int] ?? [:])
    }

    public func save(to defaults: UserDefaults) {
        if recorded.isEmpty {
            defaults.removeObject(forKey: Self.storageKey)
        } else {
            defaults.set(recorded, forKey: Self.storageKey)
        }
    }

    private static func dueStamp(for checkIn: CheckIn) -> Int {
        Int(checkIn.due.timeIntervalSinceReferenceDate)
    }
}

extension EntryPayload {
    public var runningBreast: Breast? {
        if case .breastfeed(let breastfeed) = self, case .running(let side) = breastfeed.timing.timer?.state { side.breast } else { nil }
    }
}
