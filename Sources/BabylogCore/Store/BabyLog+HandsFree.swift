import Foundation

extension BabyLog {
    /// Puts the Breastfeed on `breast`: starts one when none runs, switches to `breast` or resumes on it when one does.
    /// With no breast given, a running Breastfeed keeps its Side and a new one starts on the suggested next Side.
    @discardableResult
    public func startSide(_ breast: Breast?, for babyID: BabyID) throws -> Entry {
        try transaction {
            guard let running = try runningTimer(.side, for: babyID),
                  case .breastfeed(let breastfeed) = running.payload,
                  let last = breastfeed.timing.timer?.sides.last
            else {
                let breast = try breast ?? nextSide(for: babyID) ?? .left
                guard case .started(let entry) = try startBreastfeed(for: babyID, on: breast) else { throw TimerError.notATimer }
                return entry
            }
            return try switchSide(running.id, to: .breastfeed(breast ?? last.breast))
        }
    }

    /// Ends the Baby's running timer of `kind`. `nil` when none runs.
    @discardableResult
    public func endTimer(_ kind: TimerKind, for babyID: BabyID) throws -> Entry? {
        try transaction {
            guard let running = try runningTimer(kind, for: babyID) else { return nil }
            return try perform(.end, on: running.id)
        }
    }

    /// Ends the Baby's running timer of `kind`, or starts one now when none runs. A new Breastfeed starts on `breast`,
    /// or on the suggested next Side; a new Pumping session starts on `breast`, or on Both.
    @discardableResult
    public func toggleTimer(_ kind: TimerKind, for babyID: BabyID, on breast: Breast? = nil) throws -> TimerToggle {
        try transaction {
            if let ended = try endTimer(kind, for: babyID) { return .ended(ended) }
            let payload: EntryPayload = switch kind {
            case .side: .breastfeed(Breastfeed(sides: [Side(breast: try breast ?? nextSide(for: babyID) ?? .left, start: now)]))
            case .pumping: .pumping(PumpingSession(sides: [Side(breast: breast.map(PumpingBreast.init) ?? .both, start: now)]))
            case .sleep: .sleep(Sleep(start: now))
            case .custom(let id):
                if let category = try customCategory(id) {
                    .custom(category.newEntry(at: now))
                } else {
                    throw StoreError.notFound(.customCategory, id: id.rawValue)
                }
            }
            guard case .started(let entry) = try startTimer(payload, for: babyID) else { throw TimerError.notATimer }
            return .started(entry)
        }
    }

    /// Ends the Baby's running Pumping session, or starts one now on `breast` when none runs.
    @discardableResult
    public func togglePumping(for babyID: BabyID, on breast: PumpingBreast) throws -> TimerToggle {
        try transaction {
            if let ended = try endTimer(.pumping, for: babyID) { return .ended(ended) }
            guard case .started(let entry) = try startPumping(for: babyID, on: breast) else { throw TimerError.notATimer }
            return .started(entry)
        }
    }

    /// Logs a Bottle feed now, from the Family default contents and the last amount unless `amount` is given.
    @discardableResult
    public func logBottleFeed(for babyID: BabyID, amount: Volume? = nil) throws -> Entry {
        var bottle = try newBottleFeed(for: babyID)
        if let amount { bottle.amount = amount }
        return try log(.bottle(bottle), for: babyID)
    }
}

/// What a widget shows about a Baby at a glance. Each Entry is the newest of its kind, running or not.
public struct Glance: Hashable, Sendable {
    /// The newest Breastfeed or Bottle feed.
    public var lastFeed: Entry?
    public var lastBreastfeed: Entry?
    public var nextSide: Breast?
    public var lastDiaperChange: Entry?
    public var lastSleep: Entry?
    public var lastBottle: Entry?
    public var lastPumping: Entry?

    public init(
        lastFeed: Entry? = nil,
        lastBreastfeed: Entry? = nil,
        nextSide: Breast? = nil,
        lastDiaperChange: Entry? = nil,
        lastSleep: Entry? = nil,
        lastBottle: Entry? = nil,
        lastPumping: Entry? = nil
    ) {
        self.lastFeed = lastFeed
        self.lastBreastfeed = lastBreastfeed
        self.nextSide = nextSide
        self.lastDiaperChange = lastDiaperChange
        self.lastSleep = lastSleep
        self.lastBottle = lastBottle
        self.lastPumping = lastPumping
    }
}

extension BabyLog {
    public func glance(for babyID: BabyID) throws -> Glance {
        let breastfeed = try latestEntry(for: babyID, kind: .breastfeed)
        let bottle = try latestEntry(for: babyID, kind: .bottle)
        return Glance(
            lastFeed: [breastfeed, bottle].compactMap(\.self).max { $0.startedAt < $1.startedAt },
            lastBreastfeed: breastfeed,
            nextSide: try nextSide(for: babyID),
            lastDiaperChange: try latestEntry(for: babyID, kind: .diaper),
            lastSleep: try runningTimer(.sleep, for: babyID) ?? latestEntry(for: babyID, kind: .sleep),
            lastBottle: bottle,
            lastPumping: try runningTimer(.pumping, for: babyID) ?? latestEntry(for: babyID, kind: .pumping)
        )
    }

    /// The Baby's newest Entry of `kind` outside the Trash, running or not.
    public func latestEntry(for babyID: BabyID, kind: EntryKind) throws -> Entry? {
        let babyRaw = babyID.rawValue
        let kindRaw = kind.rawValue
        let matching = #Predicate<EntryRow> { $0.babyID == babyRaw && $0.deletedAt == nil && $0.kind == kindRaw }
        // Overlapping Sleeps can end in a different order than they started.
        if kind == .sleep {
            return try entries(matching: matching, fetchLimit: 1, order: SortDescriptor(\.endedAt, order: .reverse)).first
        }
        return try entries(matching: matching, fetchLimit: 1).first
    }
}
