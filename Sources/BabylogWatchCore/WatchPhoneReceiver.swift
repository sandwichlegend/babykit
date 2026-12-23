import BabylogCore
import Foundation

public enum WatchReceiverError: Error, Equatable {
    /// The action is timed a little ahead of the iPhone's clock. It stays pending on the Watch and is resent later.
    case aheadOfPhoneClock
}

/// Applies Watch actions to the paired iPhone's store. An action is answered once: a resent one gets its first
/// receipt back, and an Entry or Side it already made is never made twice or brought back from a delete.
@MainActor
public final class WatchPhoneReceiver {
    /// How far ahead of the iPhone's clock a Watch time may be and still count as a clock difference, not a mistake.
    public static let clockTolerance: TimeInterval = 120
    static let ledgerRetention: TimeInterval = 30 * 24 * 60 * 60

    private let receiptStore: any WatchReceiptStore
    private var ledger: WatchReceiptLedger

    public init(receiptStore: any WatchReceiptStore) throws {
        self.receiptStore = receiptStore
        ledger = try receiptStore.load()
    }

    /// Handles `actions` in the Watch's order. Throws without answering when saving fails for a reason a retry may fix.
    public func receive(_ actions: [WatchPendingAction], currentScope: WatchScope?, on store: BabyLog) throws -> [WatchActionReceipt] {
        try actions.sorted { $0.sequence < $1.sequence }.map { try receive($0, currentScope: currentScope, on: store) }
    }

    public func receive(_ action: WatchPendingAction, currentScope: WatchScope?, on store: BabyLog) throws -> WatchActionReceipt {
        if let receipt = ledger.receipts[action.actionID] { return receipt }
        let outcome: WatchReceiptOutcome
        do {
            try check(action, currentScope: currentScope, on: store)
            try apply(action, on: store)
            outcome = .saved
        } catch let rejection as Rejection {
            outcome = .rejected(rejection.reason)
        }
        let receipt = WatchActionReceipt(actionID: action.actionID, entryID: action.command.entryID, outcome: outcome, processedAt: store.now)
        var updated = ledger
        updated.receipts[action.actionID] = receipt
        if outcome == .saved, case .timerCommand(_, let command, _) = action.command, let sideID = command.sideCommandID {
            updated.appliedSideCommands[sideID] = store.now
        }
        updated.prune(before: store.now - Self.ledgerRetention)
        try receiptStore.save(updated)
        ledger = updated
        return receipt
    }

    private struct Rejection: Error {
        var reason: WatchRejectionReason
    }

    private func check(_ action: WatchPendingAction, currentScope: WatchScope?, on store: BabyLog) throws {
        guard let currentScope, action.scope == currentScope, store.currentMemberID == action.scope.memberID else {
            throw Rejection(reason: .scopeChanged)
        }
        guard let family = try store.family(action.scope.familyID), try store.hasAccess(action.scope.memberID, to: family) else {
            throw Rejection(reason: .accessRevoked)
        }
        guard let baby = try store.baby(action.babyID), baby.familyID == family.id else { throw Rejection(reason: .babyUnavailable) }
    }

    private func apply(_ action: WatchPendingAction, on store: BabyLog) throws {
        switch action.command {
        case .createEntry(let entryID, let payload, let notes):
            try create(entryID, payload: payload, notes: notes, action: action, on: store)
        case .deleteEntry(let entryID):
            try delete(entryID, action: action, on: store)
        case .timerCommand(let entryID, let command, let at):
            try perform(command, on: entryID, at: at, action: action, on: store)
        }
    }

    private func create(_ entryID: EntryID, payload: EntryPayload, notes: String, action: WatchPendingAction, on store: BabyLog) throws {
        if try store.entry(entryID) != nil || ledger.deletedBeforeArrival[entryID] != nil { return }
        if let problem = WatchEntryRules.problem(with: payload, notes: notes, now: store.now + Self.clockTolerance) {
            throw Rejection(reason: .invalidData(problem))
        }
        if WatchEntryRules.problem(with: payload, notes: notes, now: store.now) != nil { throw WatchReceiverError.aheadOfPhoneClock }
        if let medicationID = payload.medicationID {
            guard let medication = try store.medication(medicationID), medication.familyID == action.scope.familyID else {
                throw Rejection(reason: .invalidData("That Medication isn't in this Family."))
            }
            if medication.isArchived { throw Rejection(reason: .medicationArchived) }
        }
        if case .custom(let custom) = payload {
            guard let category = try store.customCategory(custom.categoryID), category.familyID == action.scope.familyID,
                category.deletedAt == nil
            else { throw Rejection(reason: .categoryUnavailable) }
        }
        try logAllowingOverlap(payload, for: action.babyID, id: entryID, notes: notes, createdAt: action.createdAt, on: store)
    }

    /// Saves the Entry directly instead of routing through `startTimer`, so independently started overlapping Sleeps are both preserved for review.
    private func logAllowingOverlap(_ payload: EntryPayload, for babyID: BabyID, id: EntryID, notes: String, createdAt: Date, on store: BabyLog) throws {
        try store.log(payload, for: babyID, id: id, notes: notes, createdAt: createdAt)
    }

    private func delete(_ entryID: EntryID, action: WatchPendingAction, on store: BabyLog) throws {
        guard let entry = try store.entry(entryID) else {
            ledger.deletedBeforeArrival[entryID] = store.now
            return
        }
        guard try store.baby(entry.babyID)?.familyID == action.scope.familyID else { throw Rejection(reason: .entryNotFound) }
        guard entry.deletedAt == nil else { return }
        do {
            try store.deleteEntry(entryID)
        } catch PermissionError.notYoursToDelete {
            throw Rejection(reason: .permissionDenied)
        }
    }

    private func perform(_ command: WatchTargetedTimerCommand, on entryID: EntryID, at: Date, action: WatchPendingAction, on store: BabyLog) throws {
        guard let entry = try store.entry(entryID), entry.deletedAt == nil, entry.babyID == action.babyID else {
            throw Rejection(reason: .entryNotFound)
        }
        if at > store.now + Self.clockTolerance { throw Rejection(reason: .invalidData("It can't be in the future.")) }
        if at > store.now { throw WatchReceiverError.aheadOfPhoneClock }
        if let sideID = command.sideCommandID, ledger.appliedSideCommands[sideID] != nil { return }
        let isRunning = entry.payload.isRunning
        do {
            switch command {
            case .end, .legacyPause:
                guard isRunning else {
                    if entry.payload.endedAt == at { return }
                    throw Rejection(reason: .timerAlreadyEnded)
                }
                if let latestChange = latestActivityTime(of: entry.payload), at < latestChange {
                    throw Rejection(reason: .timerChangedElsewhere)
                }
                try store.perform(.end, on: entryID, at: at)
            case .switchBreastfeedSide(let breast, _):
                guard isRunning else { throw Rejection(reason: .timerAlreadyEnded) }
                try store.switchSide(entryID, to: .breastfeed(breast), at: at)
            case .switchPumpingSide(let breast, _):
                guard isRunning else { throw Rejection(reason: .timerAlreadyEnded) }
                try store.switchSide(entryID, to: .pumping(breast), at: at)
            case .continueBreastfeed(let breast, _):
                try continueTimer(entry, on: .breastfeed(breast), at: at, store: store)
            case .continuePumping(let breast, _):
                try continueTimer(entry, on: .pumping(breast), at: at, store: store)
            case .legacyResume:
                guard !isRunning else { return }
                switch entry.payload {
                case .breastfeed(let feed):
                    guard let last = feed.timing.breasts.last else { throw Rejection(reason: .invalidData("That timer can't do this.")) }
                    try continueTimer(entry, on: .breastfeed(last), at: at, store: store)
                case .pumping(let pumping):
                    guard let last = pumping.timing.breasts.last else { throw Rejection(reason: .invalidData("That timer can't do this.")) }
                    try continueTimer(entry, on: .pumping(last), at: at, store: store)
                default:
                    throw Rejection(reason: .timerAlreadyEnded)
                }
            }
        } catch let error as TimerError {
            switch error {
            case .endsBeforeStart, .sidesOverlap: throw Rejection(reason: .timerChangedElsewhere)
            case .alreadyEnded: throw Rejection(reason: .timerAlreadyEnded)
            default: throw Rejection(reason: .invalidData("That timer can't do this."))
            }
        }
    }

    private func latestActivityTime(of payload: EntryPayload) -> Date? {
        switch payload {
        case .breastfeed(let feed):
            guard case .timed(let timer) = feed.timing else { return feed.timing.startedAt }
            return timer.sides.map { max($0.start, $0.end ?? $0.start) }.max() ?? feed.timing.startedAt
        case .pumping(let pumping):
            guard case .timed(let timer) = pumping.timing else { return pumping.timing.startedAt }
            return timer.sides.map { max($0.start, $0.end ?? $0.start) }.max() ?? pumping.timing.startedAt
        default:
            return payload.endedAt ?? payload.startedAt
        }
    }

    /// Continuing a session that runs again already, from this command or another device, leaves it running.
    private func continueTimer(_ entry: Entry, on side: QuickSide, at: Date, store: BabyLog) throws {
        guard !entry.payload.isRunning else { return }
        if case .alreadyRunning = try store.continueTimer(entry.id, on: side, at: at) {
            throw Rejection(reason: .timerChangedElsewhere)
        }
    }
}
