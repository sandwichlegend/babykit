import BabylogCore
import Foundation

/// The Undo the Watch offers for an Entry it just created.
public struct WatchUndoOffer: Codable, Equatable, Sendable {
    public var actionID: UUID
    public var entryID: EntryID
    public var babyID: BabyID
    public var expiresAt: Date

    public init(actionID: UUID, entryID: EntryID, babyID: BabyID, expiresAt: Date) {
        self.actionID = actionID
        self.entryID = entryID
        self.babyID = babyID
        self.expiresAt = expiresAt
    }
}

/// Everything the Watch keeps across restarts. Saved whole, before any change is reported as done.
public struct WatchPersistedState: Codable, Equatable, Sendable {
    public var lastSnapshot: WatchSnapshot?
    /// The Watch's own Baby choice per ``WatchScope/scopeKey``, apart from whichever Baby the iPhone shows.
    public var selectedBabyByScope: [String: BabyID]
    /// Scopes whose chosen Baby left the Family. The Member picks again, even when one Baby is left.
    public var babyChoiceRequired: Set<String>
    /// Saves the iPhone hasn't confirmed, or confirmed after the last snapshot was made. Oldest first.
    public var pendingActions: [WatchPendingAction]
    public var rejectedActions: [WatchPendingAction]
    public var activeUndo: WatchUndoOffer?
    public var nextSequence: UInt64
    /// The save each request made, such as a Siri request, so asking again saves nothing new. Kept for a day.
    public var requests: [UUID: WatchPendingAction]

    public init(
        lastSnapshot: WatchSnapshot? = nil,
        selectedBabyByScope: [String: BabyID] = [:],
        babyChoiceRequired: Set<String> = [],
        pendingActions: [WatchPendingAction] = [],
        rejectedActions: [WatchPendingAction] = [],
        activeUndo: WatchUndoOffer? = nil,
        nextSequence: UInt64 = 1,
        requests: [UUID: WatchPendingAction] = [:]
    ) {
        self.lastSnapshot = lastSnapshot
        self.selectedBabyByScope = selectedBabyByScope
        self.babyChoiceRequired = babyChoiceRequired
        self.pendingActions = pendingActions
        self.rejectedActions = rejectedActions
        self.activeUndo = activeUndo
        self.nextSequence = nextSequence
        self.requests = requests
    }
}

public protocol WatchStateStore: AnyObject {
    func load() throws -> WatchPersistedState?
    func save(_ state: WatchPersistedState) throws
}

public final class InMemoryWatchStateStore: WatchStateStore {
    public private(set) var state: WatchPersistedState?

    public init(_ state: WatchPersistedState? = nil) {
        self.state = state
    }

    public func load() throws -> WatchPersistedState? { state }

    public func save(_ state: WatchPersistedState) throws {
        self.state = state
    }
}

public final class FileWatchStateStore: WatchStateStore {
    private let file: AtomicFile<WatchPersistedState>

    public init(url: URL) {
        file = AtomicFile(url: url)
    }

    public func load() throws -> WatchPersistedState? {
        try file.read()
    }

    public func save(_ state: WatchPersistedState) throws {
        try file.write(state)
    }
}

/// What the Watch shows: the last snapshot with the Watch's own saves laid over it in order.
public struct WatchResolvedState: Equatable, Sendable {
    public enum Setup: Equatable, Sendable {
        case needsPhoneSetup
        case noBabies(familyName: String)
        case ready
    }

    public var setup: Setup
    /// `nil` until set up with a Baby.
    public var family: WatchFamilyState?
    /// `nil` until the Member picks a Baby that is still in the Family.
    public var selectedBabyID: BabyID?
    /// When the iPhone made the snapshot this is built on.
    public var lastUpdated: Date?
    public var isStale: Bool
    /// This scope's saves the iPhone hasn't confirmed yet, oldest first.
    public var awaitingPhone: [WatchPendingAction]
    /// Every scope's, so a save rejected because the iPhone moved to another Family or account is still explained.
    public var rejectedActions: [WatchPendingAction]
    /// `nil` once the 15 seconds are up.
    public var undo: WatchUndoOffer?

    public var selectedBaby: WatchBaby? {
        selectedBabyID.flatMap { family?.baby($0) }
    }

    /// Running timers for `babyID`, or every Baby's when `nil`, newest first.
    public func activeTimers(for babyID: BabyID?) -> [WatchTimerSummary] {
        (family?.activeTimers ?? []).filter { $0.currentRunStartedAt != nil && (babyID == nil || $0.babyID == babyID) }.sorted { $0.stacksAbove($1) }
    }

    public func recentEntries(for babyID: BabyID) -> [WatchRecentEntry] {
        (family?.recentEntries ?? []).filter { $0.babyID == babyID }
    }

    /// The ended session a Breastfeed or Pumping tap offers to Continue at `now`.
    public func continuable(_ kind: EntryKind, for babyID: BabyID, at now: Date) -> WatchContinuableSummary? {
        family?.continuable.first { $0.babyID == babyID && $0.kind == kind && $0.isContinuable(at: now) }
    }

    /// Whether the Entry still waits on the iPhone.
    public func isAwaitingPhone(_ entryID: EntryID) -> Bool {
        awaitingPhone.contains { $0.command.entryID == entryID }
    }
}

extension WatchPersistedState {
    public func resolved(now: Date) -> WatchResolvedState {
        let undo = activeUndo.flatMap { now <= $0.expiresAt ? $0 : nil }
        guard let snapshot = lastSnapshot else {
            return WatchResolvedState(
                setup: .needsPhoneSetup, family: nil, selectedBabyID: nil, lastUpdated: nil, isStale: false,
                awaitingPhone: [], rejectedActions: rejectedActions, undo: undo
            )
        }
        let scope = snapshot.scope
        let mine = pendingActions.filter { $0.scope == scope }.sorted { $0.sequence < $1.sequence }
        var resolved = WatchResolvedState(
            setup: .needsPhoneSetup, family: nil, selectedBabyID: nil, lastUpdated: snapshot.generatedAt,
            isStale: snapshot.isStale(at: now), awaitingPhone: mine.filter(\.isAwaitingPhone), rejectedActions: rejectedActions, undo: undo
        )
        switch snapshot.state {
        case .needsPhoneSetup:
            break
        case .noBabies(_, let familyName, _, _):
            resolved.setup = .noBabies(familyName: familyName)
        case .ready(let family):
            resolved.setup = .ready
            resolved.family = family.overlaying(mine)
            resolved.selectedBabyID = selectedBabyByScope[family.scope.scopeKey].flatMap { family.baby($0)?.id }
        }
        return resolved
    }
}

extension WatchFamilyState {
    /// This state with the Watch's saves applied in order. A save the snapshot already shows changes nothing.
    func overlaying(_ actions: [WatchPendingAction]) -> WatchFamilyState {
        var state = self
        var overlaidBreastfeeds: [EntryID: (babyID: BabyID, timing: SideTiming<Breast>)] = [:]
        var deletedIDs: Set<EntryID> = []
        for var timer in activeTimers where timer.currentRunStartedAt == nil {
            if let pausedAt = timer.pausedAt {
                if var timing = timer.breastfeedTiming {
                    try? timing.updateTimer { timer throws(TimerError) in try timer.end(at: pausedAt) }
                    overlaidBreastfeeds[timer.entryID] = (timer.babyID, timing)
                    timer.breastfeedSides = timing.timer?.sides
                }
                state.end(timer, at: pausedAt)
            }
        }
        state.activeTimers.removeAll { $0.currentRunStartedAt == nil }
        for action in actions {
            let pending = action.isAwaitingPhone
            switch action.command {
            case .createEntry(let entryID, let payload, let notes):
                if state.addCreated(entryID, payload: payload, notes: notes, babyID: action.babyID, pending: pending),
                   case .breastfeed(let breastfeed) = payload {
                    overlaidBreastfeeds[entryID] = (action.babyID, breastfeed.timing)
                }
            case .deleteEntry(let entryID):
                deletedIDs.insert(entryID)
                overlaidBreastfeeds.removeValue(forKey: entryID)
                state.recentEntries.removeAll { $0.entryID == entryID }
                state.history?.removeAll { $0.entryID == entryID }
                state.activeTimers.removeAll { $0.entryID == entryID }
                state.continuable.removeAll { $0.entryID == entryID }
            case .timerCommand(let entryID, let command, let at):
                state.apply(command, to: entryID, at: at, pending: pending, breastfeeds: &overlaidBreastfeeds)
            }
        }
        for index in state.babies.indices {
            let babyID = state.babies[index].id
            guard let newest = overlaidBreastfeeds
                .compactMap({ id, item -> (id: EntryID, start: Date, timing: SideTiming<Breast>)? in
                    guard item.babyID == babyID, !item.timing.isRunning, let start = item.timing.startedAt else { return nil }
                    return (id, start, item.timing)
                })
                .max(by: { ($0.start, $0.id.rawValue) < ($1.start, $1.id.rawValue) })
            else { continue }
            let baselineStart = (
                recentEntries
                    .filter { $0.babyID == babyID && $0.kind == .breastfeed && !$0.isRunning && !deletedIDs.contains($0.entryID) && overlaidBreastfeeds[$0.entryID] == nil }
                    .map(\.startedAt)
                + continuable
                    .filter { $0.babyID == babyID && $0.kind == .breastfeed && !deletedIDs.contains($0.entryID) && overlaidBreastfeeds[$0.entryID] == nil }
                    .map(\.startedAt)
            ).max()
            if let baselineStart, newest.start < baselineStart { continue }
            if let side = newest.timing.nextSide(at: newest.timing.endedAt ?? newest.start) {
                state.babies[index].suggestedBreastSide = side
            }
        }
        state.recentEntries.sort { ($0.startedAt, $0.entryID.rawValue) > ($1.startedAt, $1.entryID.rawValue) }
        return state
    }

    func summary(of payload: EntryPayload, notes: String) -> String {
        let (categoryName, medication) = names(for: payload)
        return WatchText.summary(of: payload, notes: notes, categoryName: categoryName, medication: medication, units: unitSystem)
    }

    func historyEntry(_ entryID: EntryID, payload: EntryPayload, notes: String, babyID: BabyID) -> WatchHistoryEntry {
        let (categoryName, medication) = names(for: payload)
        return WatchHistoryEntry(
            entryID: entryID, babyID: babyID, payload: payload, notes: notes, categoryName: categoryName, medication: medication, units: unitSystem
        )
    }

    private func names(for payload: EntryPayload) -> (category: String?, medication: (name: String, unit: MedicationUnit)?) {
        let categoryName: String? = if case .custom(let custom) = payload { category(custom.categoryID)?.name } else { nil }
        return (categoryName, payload.medicationID.flatMap(medication).map { ($0.name, $0.unit) })
    }

    @discardableResult
    private mutating func addCreated(_ entryID: EntryID, payload: EntryPayload, notes: String, babyID: BabyID, pending: Bool) -> Bool {
        guard !recentEntries.contains(where: { $0.entryID == entryID }) else { return false }
        recentEntries.append(
            WatchRecentEntry(
                entryID: entryID, babyID: babyID, payload: payload, summary: summary(of: payload, notes: notes),
                loggedBy: scope.memberID, isPendingOnWatch: pending
            )
        )
        let logged = historyEntry(entryID, payload: payload, notes: notes, babyID: babyID)
        // The iPhone can send the week with this Entry in it before it answers for the save.
        if let sent = history, !sent.contains(where: { $0.entryID == entryID }) { history = sent + [logged] }
        let entry = Entry(
            id: entryID, babyID: babyID, payload: payload, notes: notes, loggedBy: scope.memberID,
            lastEditedBy: scope.memberID, createdAt: payload.startedAt ?? .distantPast
        )
        let categoryName: String? = if case .custom(let custom) = payload { category(custom.categoryID)?.name } else { nil }
        if let timer = WatchTimerSummary(entry, categoryName: categoryName, loggedByName: memberName, isPendingOnWatch: pending),
           !activeTimers.contains(where: { $0.entryID == entryID }) {
            activeTimers.append(timer)
        }
        guard payload.kind == .breastfeed || payload.kind == .pumping, !payload.isRunning else { return true }
        let start = entry.startedAt
        let newer = continuable.first { $0.babyID == babyID && $0.kind == payload.kind }.map { start >= $0.startedAt } ?? true
        guard newer else { return true }
        continuable.removeAll { $0.babyID == babyID && $0.kind == payload.kind }
        if let summary = WatchContinuableSummary(entry, loggedByName: memberName) { continuable.append(summary) }
        return true
    }

    private mutating func apply(
        _ command: WatchTargetedTimerCommand,
        to entryID: EntryID,
        at: Date,
        pending: Bool,
        breastfeeds: inout [EntryID: (babyID: BabyID, timing: SideTiming<Breast>)]
    ) {
        if let index = activeTimers.firstIndex(where: { $0.entryID == entryID }) {
            var timer = activeTimers[index]
            timer.isPendingOnWatch = timer.isPendingOnWatch || pending
            switch command {
            case .end, .legacyPause:
                if var timing = breastfeeds[entryID]?.timing ?? timer.breastfeedTiming {
                    try? timing.updateTimer { timer throws(TimerError) in try timer.end(at: at) }
                    breastfeeds[entryID] = (timer.babyID, timing)
                    timer.breastfeedSides = timing.timer?.sides
                }
                activeTimers.remove(at: index)
                end(timer, at: at)
                return
            case .switchBreastfeedSide(let breast, _):
                if var timing = breastfeeds[entryID]?.timing ?? timer.breastfeedTiming {
                    try? timing.updateTimer { timer throws(TimerError) in try timer.put(on: breast, at: at) }
                    breastfeeds[entryID] = (timer.babyID, timing)
                    timer.breastfeedSides = timing.timer?.sides
                }
                timer.run(from: at)
                if timer.activeBreast != breast { markBothSides(of: entryID) }
                timer.activeBreast = breast
                if let row = recentEntries.firstIndex(where: { $0.entryID == entryID }) {
                    recentEntries[row].summary = "Breastfeed · \(WatchText.side(breast))"
                }
            case .switchPumpingSide(let breast, _):
                timer.run(from: at)
                if timer.activePumpingBreast != breast { markBothSides(of: entryID) }
                timer.activePumpingBreast = breast
                if let row = recentEntries.firstIndex(where: { $0.entryID == entryID }) {
                    recentEntries[row].summary = "Pumping · \(WatchText.side(breast))"
                }
            case .continueBreastfeed, .continuePumping, .legacyResume:
                break
            }
            activeTimers[index] = timer
        } else if let index = continuable.firstIndex(where: { $0.entryID == entryID }) {
            let ended = continuable[index]
            var breast: Breast?
            var pumpingBreast: PumpingBreast?
            switch command {
            case .continueBreastfeed(let side, _): breast = side
            case .continuePumping(let side, _): pumpingBreast = side
            case .legacyResume:
                switch ended.kind {
                case .breastfeed: breast = ended.lastBreast ?? .left
                case .pumping: pumpingBreast = ended.lastPumpingBreast ?? .both
                default: return
                }
            case .end, .legacyPause, .switchBreastfeedSide, .switchPumpingSide: return
            }
            continuable.remove(at: index)
            if let breast, ended.lastBreast != breast { markBothSides(of: entryID) }
            var resumed = WatchTimerSummary(
                entryID: ended.entryID, babyID: ended.babyID, kind: ended.kind, timerKind: ended.kind == .breastfeed ? .side : .pumping,
                startedAt: ended.startedAt, elapsedBeforeCurrentRun: ended.elapsed, currentRunStartedAt: at,
                activeBreast: breast, activePumpingBreast: pumpingBreast,
                loggedBy: ended.loggedBy ?? scope.memberID,
                loggedByName: ended.loggedByName ?? memberName,
                isPendingOnWatch: pending
            )
            if let breast, var timing = breastfeeds[entryID]?.timing ?? ended.breastfeedTiming {
                try? timing.updateTimer { timer throws(TimerError) in try timer.continue(on: breast, at: at) }
                breastfeeds[entryID] = (ended.babyID, timing)
                resumed.breastfeedSides = timing.timer?.sides
            }
            activeTimers.append(resumed)
            if let row = recentEntries.firstIndex(where: { $0.entryID == entryID }) {
                recentEntries[row].isRunning = true
                recentEntries[row].endedAt = nil
                if let breast {
                    recentEntries[row].summary = "Breastfeed · \(WatchText.side(breast))"
                } else if let pumpingBreast {
                    recentEntries[row].summary = "Pumping · \(WatchText.side(pumpingBreast))"
                }
            }
        }
    }

    private mutating func markBothSides(of entryID: EntryID) {
        guard let row = history?.firstIndex(where: { $0.entryID == entryID }) else { return }
        history?[row].detail = WatchText.side(PumpingBreast.both)
    }

    private mutating func end(_ timer: WatchTimerSummary, at end: Date) {
        if let row = recentEntries.firstIndex(where: { $0.entryID == timer.entryID }) {
            recentEntries[row].isRunning = false
            recentEntries[row].endedAt = end
        }
        if let row = history?.firstIndex(where: { $0.entryID == timer.entryID }) {
            history?[row].endedAt = end
            history?[row].elapsed = timer.elapsed(at: end)
        }
        guard timer.kind == .breastfeed || timer.kind == .pumping else { return }
        continuable.removeAll { $0.babyID == timer.babyID && $0.kind == timer.kind }
        var summary = WatchContinuableSummary(
            entryID: timer.entryID, babyID: timer.babyID, kind: timer.kind, startedAt: timer.startedAt, endedAt: end,
            elapsed: timer.elapsed(at: end), lastBreast: timer.activeBreast, lastPumpingBreast: timer.activePumpingBreast,
            loggedBy: timer.loggedBy, loggedByName: timer.loggedByName
        )
        summary.breastfeedSides = timer.breastfeedSides
        continuable.append(summary)
    }
}

extension WatchTimerSummary {
    fileprivate mutating func run(from time: Date) {
        elapsedBeforeCurrentRun = elapsed(at: time)
        currentRunStartedAt = time
    }

    fileprivate var breastfeedTiming: SideTiming<Breast>? {
        if let sides = breastfeedSides { return .timed(SideTimer(sides: sides)) }
        guard kind == .breastfeed, let breast = activeBreast else { return nil }
        return .timed(SideTimer(sides: [Side(breast: breast, start: startedAt)]))
    }
}

extension WatchContinuableSummary {
    fileprivate var breastfeedTiming: SideTiming<Breast>? {
        if let sides = breastfeedSides { return .timed(SideTimer(sides: sides, endedAt: endedAt)) }
        guard kind == .breastfeed, let breast = lastBreast else { return nil }
        return .timed(SideTimer(sides: [Side(breast: breast, start: startedAt, end: endedAt)], endedAt: endedAt))
    }
}
