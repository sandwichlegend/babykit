import Foundation

extension BabyLog {
    /// Starts a Timed entry unless one of the same kind already runs for the Baby.
    /// Timers never stop on their own: only a command or a check-in answer ends one.
    public func startTimer(_ payload: EntryPayload, for babyID: BabyID, notes: String = "") throws -> TimerStart {
        guard let kind = payload.timerKind, payload.isRunning else { throw TimerError.notATimer }
        return try transaction {
            if let running = try runningTimer(kind, for: babyID) { return .alreadyRunning(running) }
            return .started(try log(payload, for: babyID, notes: notes))
        }
    }

    public func startBreastfeed(for babyID: BabyID, on breast: Breast, at start: Date? = nil) throws -> TimerStart {
        try startTimer(.breastfeed(Breastfeed(sides: [Side(breast: breast, start: start ?? now)])), for: babyID)
    }

    public func startPumping(for babyID: BabyID, on breast: PumpingBreast, at start: Date? = nil) throws -> TimerStart {
        try startTimer(.pumping(PumpingSession(sides: [Side(breast: breast, start: start ?? now)])), for: babyID)
    }

    public func startSleep(for babyID: BabyID, at start: Date? = nil, location: SleepLocation? = nil) throws -> TimerStart {
        try startTimer(.sleep(Sleep(start: start ?? now, location: location)), for: babyID)
    }

    public func runningTimer(_ kind: TimerKind, for babyID: BabyID) throws -> Entry? {
        try runningEntries(for: babyID).first { $0.payload.timerKind == kind }
    }

    @discardableResult
    public func perform(_ command: TimerCommand, on id: EntryID, at time: Date? = nil) throws -> Entry {
        let time = time ?? now
        return try updateEntry(id) { try $0.payload.perform(command, at: time) }
    }

    /// Switches a Pumping session to `breast`: ends its running Side and starts one on `breast`.
    @discardableResult
    public func switchPumping(_ id: EntryID, to breast: PumpingBreast, at time: Date? = nil) throws -> Entry {
        let time = time ?? now
        return try updateEntry(id) { entry in
            guard case .pumping(var pumping) = entry.payload else { throw TimerError.notATimer }
            try pumping.timing.updateTimer { timer throws(TimerError) in try timer.switchSide(to: breast, at: time) }
            entry.payload = .pumping(pumping)
        }
    }

    /// Puts a running Breastfeed or Pumping session on `side`: switches to it, and changes nothing while it already runs there.
    @discardableResult
    public func switchSide(_ id: EntryID, to side: QuickSide, at time: Date? = nil) throws -> Entry {
        let time = time ?? now
        return try updateEntry(id) { entry in
            switch (entry.payload, side) {
            case (.breastfeed(var breastfeed), .breastfeed(let breast)):
                try breastfeed.timing.updateTimer { timer throws(TimerError) in try timer.put(on: breast, at: time) }
                entry.payload = .breastfeed(breastfeed)
            case (.pumping(var pumping), .pumping(let breast)):
                try pumping.timing.updateTimer { timer throws(TimerError) in try timer.put(on: breast, at: time) }
                entry.payload = .pumping(pumping)
            default:
                throw TimerError.hasNoSides
            }
        }
    }

    /// How long after a Breastfeed or Pumping session ends a Quick action still offers to continue it.
    nonisolated public static let continueWindow: Duration = .seconds(30 * 60)

    /// The ended session a Breastfeed or Pumping Quick action offers to continue: the Baby's newest Entry of its kind
    /// that isn't running, when it is timed and ended at most `continueWindow` ago, whichever Member logged it.
    /// `nil` for any other Quick action, while a timer of its kind runs, or when the newest one is a Moment.
    public func continuableEntry(_ action: QuickAction, for babyID: BabyID) throws -> Entry? {
        guard action == .breastfeed || action == .pumping, let kind = action.timerKind,
              try runningTimer(kind, for: babyID) == nil,
              let newest = try entries(for: babyID, kind: action.kind).first(where: { !$0.payload.isRunning }),
              newest.payload.timerKind == kind, let end = newest.payload.endedAt,
              now.timeIntervalSince(end) <= Self.continueWindow.timeInterval
        else { return nil }
        return newest
    }

    /// Continues an ended Breastfeed or Pumping session after a break, on `side` from `time`: reopens the Entry
    /// with a new running Side, so its check-ins, Live Activity, and Home card come back.
    /// Leaves it ended when a timer of its kind already runs for the Baby.
    public func continueTimer(_ id: EntryID, on side: QuickSide, at time: Date? = nil) throws -> TimerStart {
        let time = time ?? now
        return try transaction {
            guard let entry = try entry(id), entry.deletedAt == nil else { throw StoreError.notFound(.entry, id: id.rawValue) }
            var payload = entry.payload
            try payload.continue(on: side, at: time)
            if let running = try runningTimer(side.timerKind, for: entry.babyID) { return .alreadyRunning(running) }
            return .started(try updateEntry(id) {
                $0.payload = payload
                $0.checkInDismissedFor = nil
            })
        }
    }

    /// Reopens an ended Sleep or timed Custom entry so it continues running from its original start.
    /// Leaves it ended when a timer of its kind already runs for the Baby.
    public func continueTimer(_ id: EntryID) throws -> TimerStart {
        return try transaction {
            guard let entry = try entry(id), entry.deletedAt == nil else { throw StoreError.notFound(.entry, id: id.rawValue) }
            guard let kind = entry.payload.timerKind else { throw TimerError.notATimer }
            var payload = entry.payload
            try payload.reopen()
            if let running = try runningTimer(kind, for: entry.babyID) { return .alreadyRunning(running) }
            return .started(try updateEntry(id) {
                $0.payload = payload
                $0.checkInDismissedFor = nil
            })
        }
    }

    /// The breast to start the next Breastfeed on, from the newest one not running: the one a timed Breastfeed spent
    /// less time on, or the one it ended on when both got the same time, or a Moment's last Side. `nil` before the first Breastfeed.
    public func nextSide(for babyID: BabyID) throws -> Breast? {
        let babyRaw = babyID.rawValue
        let kindRaw = EntryKind.breastfeed.rawValue
        let last = try entries(
            matching: #Predicate { $0.babyID == babyRaw && $0.deletedAt == nil && $0.kind == kindRaw && !$0.isRunning },
            fetchLimit: 1
        ).compactMap { entry -> SideTiming<Breast>? in
            guard case .breastfeed(let breastfeed) = entry.payload, !breastfeed.timing.isRunning else { return nil }
            return breastfeed.timing
        }.first
        switch last {
        case nil:
            return nil
        case .moment(_, let sides):
            return sides.last
        case .timed(let timer):
            guard let endedOn = timer.sides.last?.breast else { return nil }
            let end = timer.endedAt ?? now
            let other = endedOn.other
            return timer.elapsed(on: other, at: end) < timer.elapsed(on: endedOn, at: end) ? other : endedOn
        }
    }

    /// The breast the newest Breastfeed not running started on, timed or a Moment. `nil` before the first Breastfeed.
    public func lastStartedSide(for babyID: BabyID, excluding excludedID: EntryID? = nil) throws -> Breast? {
        let babyRaw = babyID.rawValue
        let kindRaw = EntryKind.breastfeed.rawValue
        let excludedRaw = excludedID?.rawValue
        let limit = excludedRaw == nil ? 1 : 2
        return try entries(
            matching: #Predicate { $0.babyID == babyRaw && $0.deletedAt == nil && $0.kind == kindRaw && !$0.isRunning },
            fetchLimit: limit
        ).compactMap { entry -> Breast? in
            guard entry.id != excludedID,
                  case .breastfeed(let breastfeed) = entry.payload,
                  !breastfeed.timing.isRunning
            else { return nil }
            return breastfeed.timing.breasts.first
        }.first
    }

    public func timerLimit(_ kind: TimerKind, in familyID: FamilyID) throws -> Duration? {
        try timerLimits(in: familyID)(kind)
    }

    /// The check-ins for the Timed entries the current Member started, soonest first.
    public func checkIns(in familyID: FamilyID) throws -> [CheckIn] {
        let running = try runningEntries(in: familyID)
        return CheckIn.pending(for: running.filter { $0.loggedBy == currentMemberID }, limit: try timerLimits(in: familyID))
    }

    /// Answers a check-in. An answer for a stretch that already ended or moved on changes nothing.
    public func answer(_ answer: CheckInAnswer, toCheckInFor id: EntryID, since: Date) throws {
        guard let entry = try entry(id), entry.payload.runningSince == since else { return }
        switch answer {
        case .endedAgo(let ago):
            let runningSideStart = switch entry.payload {
            case .breastfeed(let breastfeed): breastfeed.timing.timer?.sides.last?.start
            case .pumping(let pumping): pumping.timing.timer?.sides.last?.start
            default: nil as Date?
            }
            try perform(.end, on: id, at: max(now - ago.timeInterval, runningSideStart ?? since))
        case .stillGoing: try updateEntry(id) { $0.checkInDismissedFor = since }
        }
    }

    private func timerLimits(in familyID: FamilyID) throws -> (TimerKind) -> Duration? {
        guard let family = try family(familyID) else { throw StoreError.notFound(.family, id: familyID.rawValue) }
        let limits = family.settings.timerLimits
        let categories = Dictionary(try values(of: CustomCategory.self, in: familyID).map { ($0.id, $0.timerLimit) }) { $1 }
        return { kind in
            switch kind {
            case .side: limits.side
            case .pumping: limits.pumping
            case .sleep: limits.sleep
            case .custom(let id): categories[id] ?? nil
            }
        }
    }
}
