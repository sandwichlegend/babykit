import BabylogCore
import Foundation

public enum WatchEngineError: Error, Equatable {
    /// No Family with a Baby from the iPhone yet.
    case notSetUp
    case noBabySelected
    case babyUnavailable
    case invalid(String)
    /// The Medication is Archived or no longer in the Family.
    case medicationUnavailable
    case categoryUnavailable
    case timerNotFound
    case notContinuable
    case nothingToUndo
    case undoExpired
    case permissionDenied
}

public enum WatchStartResult: Equatable, Sendable {
    case started(WatchPendingAction)
    /// A timer of this kind already runs for the Baby, so nothing new started.
    case alreadyRunning(WatchTimerSummary)
}

public enum WatchUndoResult: Equatable, Sendable {
    /// The save never left the Watch, so it is gone without a trace.
    case cancelledLocally
    /// The save may have reached the iPhone, so a delete of the same Entry follows it there.
    case deletionQueued(WatchPendingAction)
}

/// What tapping a favorite or an All actions item does.
public indirect enum WatchTapOutcome: Equatable, Sendable {
    case needsBaby
    /// A timer of this kind runs or is paused for the Baby. Its controls open, and nothing is saved.
    case openTimerControls(WatchTimerSummary)
    /// Several match, newest first.
    case chooseActiveTimer([WatchTimerSummary])
    /// A session ended in the last 30 minutes: Continue it, or do `startNew`.
    case offerContinue(WatchContinuableSummary, startNew: WatchTapOutcome)
    case openEditor(QuickAction)
    /// An Archived Medication or a deleted Custom category.
    case unavailable
}

/// The Watch's side of logging: its saved state, its pending saves, and what each tap does. Every change is saved
/// to the store before the method returns, so a save the Member saw confirmed survives a restart.
public final class WatchLocalEngine {
    public static let undoWindow: TimeInterval = BabyLog.undoWindow.timeInterval

    private let store: any WatchStateStore
    public private(set) var state: WatchPersistedState

    public init(store: any WatchStateStore) throws {
        self.store = store
        state = try store.load() ?? WatchPersistedState()
    }

    public init(inMemory initialState: WatchPersistedState = WatchPersistedState()) {
        self.store = InMemoryWatchStateStore(initialState)
        self.state = initialState
    }

    public func resolvedState(now: Date) -> WatchResolvedState {
        state.resolved(now: now)
    }

    private func commit(_ change: (inout WatchPersistedState) throws -> Void) throws {
        var updated = state
        try change(&updated)
        try store.save(updated)
        state = updated
    }

    /// Takes a snapshot from the iPhone. Returns `false` and keeps the current one when it is older.
    /// Unconfirmed Watch saves stay on top of any snapshot, so an older view of the Family can't hide them.
    @discardableResult
    public func applySnapshot(_ snapshot: WatchSnapshot) throws -> Bool {
        if let last = state.lastSnapshot, snapshot.generatedAt < last.generatedAt { return false }
        try commit { $0.take(snapshot) }
        return true
    }

    /// The Watch's own choice, kept per scope and never changed by the iPhone.
    public func selectBaby(_ babyID: BabyID) throws {
        guard case .ready(let family) = state.lastSnapshot?.state else { throw WatchEngineError.notSetUp }
        guard family.baby(babyID) != nil else { throw WatchEngineError.babyUnavailable }
        try commit { state in
            state.selectedBabyByScope[family.scope.scopeKey] = babyID
            state.babyChoiceRequired.remove(family.scope.scopeKey)
        }
    }

    /// The saves to send the iPhone, oldest first. Each goes again until its receipt comes back.
    public func actionsToSend() -> [WatchPendingAction] {
        state.pendingActions.filter(\.isAwaitingPhone).sorted { $0.sequence < $1.sequence }
    }

    /// Notes that these may have reached the iPhone, so Undo has to delete rather than cancel them.
    public func markActionsAttempted(_ ids: [UUID]) throws {
        let ids = Set(ids)
        try commit { state in
            for index in state.pendingActions.indices where ids.contains(state.pendingActions[index].actionID) {
                if case .savedOnWatch = state.pendingActions[index].deliveryState {
                    state.pendingActions[index].deliveryState = .savedOnWatch(hasAttemptedSend: true)
                }
            }
        }
    }

    public func applyReceipts(_ receipts: [WatchActionReceipt], latestSnapshot: WatchSnapshot?) throws {
        try commit { state in
            for receipt in receipts {
                guard let index = state.pendingActions.firstIndex(where: { $0.actionID == receipt.actionID }) else { continue }
                switch receipt.outcome {
                case .saved:
                    state.pendingActions[index].deliveryState = .savedOnPhone(processedAt: receipt.processedAt)
                case .rejected(let reason):
                    var rejected = state.pendingActions.remove(at: index)
                    rejected.deliveryState = .rejected(reason)
                    state.rejectedActions.append(rejected)
                    if state.activeUndo?.actionID == rejected.actionID { state.activeUndo = nil }
                }
            }
            for (requestID, saved) in state.requests {
                if let receipt = receipts.first(where: { $0.actionID == saved.actionID }) {
                    state.requests[requestID]?.deliveryState =
                        switch receipt.outcome {
                        case .saved: .savedOnPhone(processedAt: receipt.processedAt)
                        case .rejected(let reason): .rejected(reason)
                        }
                }
            }
            if let latestSnapshot, latestSnapshot.generatedAt >= state.lastSnapshot?.generatedAt ?? .distantPast {
                state.take(latestSnapshot)
            }
        }
    }

    public func dismissRejected(_ actionID: UUID) throws {
        try commit { $0.rejectedActions.removeAll { $0.actionID == actionID } }
    }

    /// What tapping `action` does for the selected Baby. It never saves: a running timer of the same kind opens its
    /// controls, and anything else opens its editor.
    public func resolveTap(on action: QuickAction, now: Date) -> WatchTapOutcome {
        let resolved = resolvedState(now: now)
        guard let family = resolved.family, let baby = resolved.selectedBaby else { return .needsBaby }
        if let timerKind = action.timerKind {
            let matching = resolved.activeTimers(for: baby.id).filter { $0.timerKind == timerKind }
            if matching.count == 1 { return .openTimerControls(matching[0]) }
            if matching.count > 1 { return .chooseActiveTimer(matching.sorted { $0.startedAt > $1.startedAt }) }
        }
        switch action {
        case .dose(let id) where family.medication(id) == nil: return .unavailable
        case .custom(let id) where family.category(id) == nil: return .unavailable
        default: break
        }
        let styleKind: LoggingStyle.Kind? =
            switch action {
            case .breastfeed: .breastfeed
            case .pumping: .pumping
            default: nil
            }
        guard let styleKind, family.loggingStyle[styleKind] == .timer,
            let ended = resolved.continuable(action.kind, for: baby.id, at: now)
        else { return .openEditor(action) }
        return .offerContinue(ended, startNew: .openEditor(action))
    }

    /// Saves a new Entry for `babyID`, or the selected Baby. Offers Undo for 15 seconds. A `requestID` seen before,
    /// such as a Siri request asked again, returns its first save instead of saving another.
    @discardableResult
    public func log(_ payload: EntryPayload, notes: String = "", for babyID: BabyID? = nil, requestID: UUID? = nil, now: Date) throws
        -> WatchPendingAction
    {
        if let earlier = requestID.flatMap(action(forRequest:)) { return earlier }
        let (family, baby) = try target(babyID)
        if let problem = WatchEntryRules.problem(with: payload, notes: notes, now: now) { throw WatchEngineError.invalid(problem) }
        if let id = payload.medicationID, family.medication(id) == nil { throw WatchEngineError.medicationUnavailable }
        if case .custom(let custom) = payload, family.category(custom.categoryID) == nil { throw WatchEngineError.categoryUnavailable }
        let entryID = EntryID()
        return try enqueue(
            .createEntry(entryID: entryID, payload: payload, notes: notes),
            family: family,
            babyID: baby.id,
            title: family.summary(of: payload, notes: notes),
            offersUndoFor: payload.isRunning ? nil : entryID,
            requestID: requestID,
            now: now
        )
    }

    /// Starts a timer unless one of its kind already runs for the Baby.
    public func start(_ payload: EntryPayload, notes: String = "", for babyID: BabyID? = nil, requestID: UUID? = nil, now: Date) throws
        -> WatchStartResult
    {
        guard let timerKind = payload.timerKind, payload.isRunning else { throw WatchEngineError.invalid("That isn't a timer.") }
        if let earlier = requestID.flatMap(action(forRequest:)) { return .started(earlier) }
        let (_, baby) = try target(babyID)
        if let running = resolvedState(now: now).activeTimers(for: baby.id).first(where: { $0.timerKind == timerKind }) {
            return .alreadyRunning(running)
        }
        return .started(try log(payload, notes: notes, for: baby.id, requestID: requestID, now: now))
    }

    @discardableResult
    public func logDiaper(_ contents: DiaperContents? = nil, at time: Date? = nil, for babyID: BabyID? = nil, now: Date) throws -> WatchPendingAction {
        let (_, baby) = try target(babyID)
        return try log(.diaper(DiaperChange(at: time ?? now, contents: contents ?? baby.suggestedDiaperContents)), for: baby.id, now: now)
    }

    /// `amount` is what the Member saw or entered. `nil` saves a Bottle feed with no amount.
    @discardableResult
    public func logBottle(amount: Volume?, contents: BottleContents?, at time: Date? = nil, for babyID: BabyID? = nil, now: Date) throws
        -> WatchPendingAction
    {
        try log(.bottle(BottleFeed(at: time ?? now, amount: amount, contents: contents)), for: babyID, now: now)
    }

    public func startBreastfeed(on breast: Breast? = nil, at time: Date? = nil, for babyID: BabyID? = nil, now: Date) throws -> WatchStartResult {
        let (_, baby) = try target(babyID)
        let side = breast ?? resolvedState(now: now).family?.baby(baby.id)?.suggestedBreastSide ?? baby.suggestedBreastSide
        return try start(.breastfeed(Breastfeed(sides: [Side(breast: side, start: time ?? now)])), for: baby.id, now: now)
    }

    @discardableResult
    public func logBreastfeedMoment(sides: [Breast], at time: Date? = nil, for babyID: BabyID? = nil, now: Date) throws -> WatchPendingAction {
        try log(.breastfeed(Breastfeed(.moment(at: time ?? now, sides: sides))), for: babyID, now: now)
    }

    public func startPumping(on breast: PumpingBreast = .start, at time: Date? = nil, for babyID: BabyID? = nil, now: Date) throws -> WatchStartResult {
        try start(.pumping(PumpingSession(sides: [Side(breast: breast, start: time ?? now)])), for: babyID, now: now)
    }

    @discardableResult
    public func logPumpingMoment(
        sides: [PumpingBreast],
        amounts: [PumpingBreast: Volume] = [:],
        at time: Date? = nil,
        for babyID: BabyID? = nil,
        now: Date
    ) throws -> WatchPendingAction {
        try log(.pumping(PumpingSession(.moment(at: time ?? now, sides: sides), amounts: amounts)), for: babyID, now: now)
    }

    public func startSleep(at time: Date? = nil, location: SleepLocation? = nil, for babyID: BabyID? = nil, now: Date) throws -> WatchStartResult {
        try start(.sleep(Sleep(start: time ?? now, location: location)), for: babyID, now: now)
    }

    /// `value` is in `unit`, which must measure `kind`: kilograms or pounds for weight, centimeters or inches for lengths.
    @discardableResult
    public func logMeasurement(_ kind: MeasurementKind, value: Double, unit: DisplayUnit, at time: Date? = nil, for babyID: BabyID? = nil, now: Date)
        throws -> WatchPendingAction
    {
        let fits: Bool =
            switch kind {
            case .weight: unit == .kilograms || unit == .pounds
            case .height, .headCircumference: unit == .centimeters || unit == .inches
            }
        guard fits else { throw WatchEngineError.invalid("That unit doesn't measure this.") }
        return try log(.measurement(BabyMeasurement(at: time ?? now, kind: kind, value: unit.metric(from: value))), for: babyID, now: now)
    }

    @discardableResult
    public func logNote(_ text: String, at time: Date? = nil, for babyID: BabyID? = nil, now: Date) throws -> WatchPendingAction {
        try log(.note(Note(at: time ?? now)), notes: text, for: babyID, now: now)
    }

    /// `amount` is exactly what the Member saw, never a Default dose read later.
    @discardableResult
    public func logDose(_ medicationID: MedicationID, amount: Double?, at time: Date? = nil, for babyID: BabyID? = nil, now: Date) throws
        -> WatchPendingAction
    {
        try log(.dose(Dose(medicationID: medicationID, at: time ?? now, amount: amount)), for: babyID, now: now)
    }

    public func startCustomTimer(_ categoryID: CustomCategoryID, value: Double? = nil, at time: Date? = nil, for babyID: BabyID? = nil, now: Date)
        throws -> WatchStartResult
    {
        let category = try liveCategory(categoryID, babyID: babyID)
        guard category.mode == .timed else { throw WatchEngineError.invalid("This category has no timer.") }
        return try start(.custom(category.customCategory.newEntry(at: time ?? now, value: value)), for: babyID, now: now)
    }

    @discardableResult
    public func logCustomMoment(_ categoryID: CustomCategoryID, value: Double? = nil, at time: Date? = nil, for babyID: BabyID? = nil, now: Date)
        throws -> WatchPendingAction
    {
        let category = try liveCategory(categoryID, babyID: babyID)
        let entry = CustomEntry(categoryID: categoryID, timing: .moment(at: time ?? now), value: category.tracksNumber ? value : nil)
        return try log(.custom(entry), for: babyID, now: now)
    }

    private func liveCategory(_ id: CustomCategoryID, babyID: BabyID?) throws -> WatchCustomCategory {
        let (family, _) = try target(babyID)
        guard let category = family.category(id) else { throw WatchEngineError.categoryUnavailable }
        return category
    }

    @discardableResult
    public func endTimer(_ entryID: EntryID, requestID: UUID? = nil, now: Date) throws -> WatchPendingAction {
        if let earlier = requestID.flatMap(action(forRequest:)) { return earlier }
        return try command(.end, on: try activeTimer(entryID, now: now), requestID: requestID, now: now)
    }

    /// Puts a Breastfeed on `breast`, or on the other Side when `nil`.
    @discardableResult
    public func switchBreastfeedSide(_ entryID: EntryID, to breast: Breast? = nil, requestID: UUID? = nil, now: Date) throws -> WatchPendingAction {
        if let earlier = requestID.flatMap(action(forRequest:)) { return earlier }
        let timer = try activeTimer(entryID, now: now)
        guard timer.kind == .breastfeed else { throw WatchEngineError.invalid("Only a Breastfeed has these Sides.") }
        let side = breast ?? (timer.activeBreast ?? .start).other
        return try command(.switchBreastfeedSide(side, sideCommandID: UUID()), on: timer, requestID: requestID, now: now)
    }

    @discardableResult
    public func switchPumpingSide(_ entryID: EntryID, to breast: PumpingBreast, requestID: UUID? = nil, now: Date) throws -> WatchPendingAction {
        if let earlier = requestID.flatMap(action(forRequest:)) { return earlier }
        let timer = try activeTimer(entryID, now: now)
        guard timer.kind == .pumping else { throw WatchEngineError.invalid("Only Pumping has these Sides.") }
        return try command(.switchPumpingSide(breast, sideCommandID: UUID()), on: timer, requestID: requestID, now: now)
    }

    /// Continues the ended Breastfeed on `breast` from now, inside its 30 minutes. The break never counts.
    @discardableResult
    public func continueBreastfeed(_ entryID: EntryID, on breast: Breast, now: Date) throws -> WatchPendingAction {
        let ended = try continuable(entryID, kind: .breastfeed, now: now)
        return try enqueueTimerCommand(.continueBreastfeed(breast, sideCommandID: UUID()), entryID: ended.entryID, babyID: ended.babyID, now: now)
    }

    @discardableResult
    public func continuePumping(_ entryID: EntryID, on breast: PumpingBreast, now: Date) throws -> WatchPendingAction {
        let ended = try continuable(entryID, kind: .pumping, now: now)
        return try enqueueTimerCommand(.continuePumping(breast, sideCommandID: UUID()), entryID: ended.entryID, babyID: ended.babyID, now: now)
    }

    private func activeTimer(_ entryID: EntryID, now: Date) throws -> WatchTimerSummary {
        guard let timer = resolvedState(now: now).activeTimers(for: nil).first(where: { $0.entryID == entryID }) else {
            throw WatchEngineError.timerNotFound
        }
        return timer
    }

    private func continuable(_ entryID: EntryID, kind: EntryKind, now: Date) throws -> WatchContinuableSummary {
        guard let ended = resolvedState(now: now).family?.continuable.first(where: { $0.entryID == entryID && $0.kind == kind }),
            ended.isContinuable(at: now)
        else { throw WatchEngineError.notContinuable }
        return ended
    }

    private func command(_ command: WatchTargetedTimerCommand, on timer: WatchTimerSummary, requestID: UUID? = nil, now: Date) throws
        -> WatchPendingAction
    {
        try enqueueTimerCommand(command, entryID: timer.entryID, babyID: timer.babyID, requestID: requestID, now: now)
    }

    private func enqueueTimerCommand(_ command: WatchTargetedTimerCommand, entryID: EntryID, babyID: BabyID, requestID: UUID? = nil, now: Date)
        throws -> WatchPendingAction
    {
        guard case .ready(let family) = state.lastSnapshot?.state else { throw WatchEngineError.notSetUp }
        let title = family.recentEntries.first { $0.entryID == entryID }?.summary ?? "Timer"
        return try enqueue(
            .timerCommand(entryID: entryID, command: command, at: now),
            family: family,
            babyID: babyID,
            title: title,
            offersUndoFor: nil,
            requestID: requestID,
            now: now
        )
    }

    /// Takes back the Entry the Watch just created, within 15 seconds. Undo is never offered for a timer change
    /// or a Continue, so it can't remove an Entry that existed before.
    @discardableResult
    public func undoLastNewEntry(now: Date) throws -> WatchUndoResult {
        guard let offer = state.activeUndo else { throw WatchEngineError.nothingToUndo }
        guard now <= offer.expiresAt else {
            try commit { $0.activeUndo = nil }
            throw WatchEngineError.undoExpired
        }
        let forEntry = state.pendingActions.filter { $0.command.entryID == offer.entryID }
        if !forEntry.isEmpty, forEntry.allSatisfy({ $0.deliveryState == .savedOnWatch(hasAttemptedSend: false) }) {
            try commit { state in
                state.pendingActions.removeAll { $0.command.entryID == offer.entryID }
                state.activeUndo = nil
            }
            return .cancelledLocally
        }
        guard case .ready(let family) = state.lastSnapshot?.state else { throw WatchEngineError.notSetUp }
        let title =
            family.recentEntries.first { $0.entryID == offer.entryID }?.summary
            ?? forEntry.first?.displayTitle ?? "Entry"
        return .deletionQueued(
            try enqueue(.deleteEntry(entryID: offer.entryID), family: family, babyID: offer.babyID, title: title, offersUndoFor: nil, now: now)
        )
    }

    /// Discards a running timer the Member may delete. Cancels locally only when the timer was created
    /// on this Watch and none of its actions have been sent yet; otherwise queues a delete for the iPhone.
    @discardableResult
    public func deleteTimer(_ entryID: EntryID, now: Date) throws -> WatchUndoResult {
        guard case .ready(let family) = state.lastSnapshot?.state else { throw WatchEngineError.notSetUp }
        let timer = try activeTimer(entryID, now: now)
        guard family.canDelete(timer) else { throw WatchEngineError.permissionDenied }
        let forEntry = state.pendingActions.filter { $0.scope == family.scope && $0.command.entryID == entryID }
        let hasLocalCreate = forEntry.contains {
            if case .createEntry = $0.command { true } else { false }
        }
        if hasLocalCreate, forEntry.allSatisfy({ $0.deliveryState == .savedOnWatch(hasAttemptedSend: false) }) {
            try commit { state in
                state.pendingActions.removeAll { $0.scope == family.scope && $0.command.entryID == entryID }
                if state.activeUndo?.entryID == entryID { state.activeUndo = nil }
            }
            return .cancelledLocally
        }
        let title =
            family.recentEntries.first { $0.entryID == entryID }?.summary
            ?? forEntry.first?.displayTitle ?? "Timer"
        return .deletionQueued(
            try enqueue(.deleteEntry(entryID: entryID), family: family, babyID: timer.babyID, title: title, offersUndoFor: nil, now: now)
        )
    }

    func target(_ babyID: BabyID?) throws -> (WatchFamilyState, WatchBaby) {
        guard case .ready(let family) = state.lastSnapshot?.state else { throw WatchEngineError.notSetUp }
        guard let id = babyID ?? state.selectedBabyByScope[family.scope.scopeKey] else { throw WatchEngineError.noBabySelected }
        guard let baby = family.baby(id) else { throw WatchEngineError.babyUnavailable }
        return (family, baby)
    }

    func enqueue(
        _ command: WatchActionCommand,
        family: WatchFamilyState,
        babyID: BabyID,
        title: String,
        offersUndoFor entryID: EntryID?,
        requestID: UUID? = nil,
        now: Date
    ) throws -> WatchPendingAction {
        let action = WatchPendingAction(
            sequence: state.nextSequence,
            scope: family.scope,
            babyID: babyID,
            createdAt: now,
            command: command,
            displayTitle: title,
            canUndo: entryID != nil
        )
        try commit { state in
            state.pendingActions.append(action)
            state.nextSequence += 1
            state.activeUndo = entryID.map {
                WatchUndoOffer(actionID: action.actionID, entryID: $0, babyID: babyID, expiresAt: now + Self.undoWindow)
            }
            if let requestID { state.requests[requestID] = action }
        }
        return action
    }

    /// The action an earlier request saved, with its current delivery state. Once a later snapshot has taken the
    /// save in, the action is gone and the request reads as confirmed by the iPhone.
    public func action(forRequest requestID: UUID) -> WatchPendingAction? {
        guard let saved = state.requests[requestID] else { return nil }
        return (state.pendingActions + state.rejectedActions).first { $0.actionID == saved.actionID } ?? saved
    }
}

extension WatchPersistedState {
    /// Takes `snapshot` as the newest. Saves it already shows are dropped, and a selected Baby who left the Family
    /// is unselected until the Member picks again, so the next Entry can't go to the wrong Baby. A Family that has
    /// only ever shown one Baby gets that Baby selected.
    fileprivate mutating func take(_ snapshot: WatchSnapshot) {
        lastSnapshot = snapshot
        requests = requests.filter { $0.value.createdAt > snapshot.generatedAt - 24 * 60 * 60 }
        pendingActions.removeAll { action in
            if case .savedOnPhone(let processedAt) = action.deliveryState, action.scope == snapshot.scope {
                processedAt <= snapshot.generatedAt
            } else {
                false
            }
        }
        guard case .ready(let family) = snapshot.state else { return }
        let key = family.scope.scopeKey
        if let selected = selectedBabyByScope[key], family.baby(selected) == nil {
            selectedBabyByScope[key] = nil
            babyChoiceRequired.insert(key)
        }
        if selectedBabyByScope[key] == nil, !babyChoiceRequired.contains(key), family.babies.count == 1 {
            selectedBabyByScope[key] = family.babies[0].id
        }
    }
}
