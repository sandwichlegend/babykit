import BabylogCore
import Foundation

/// A change to one existing timer, aimed at that Entry only, so a late delivery can't reach a newer timer.
public enum WatchTargetedTimerCommand: Codable, Equatable, Sendable {
    case end
    /// Wire-only compatibility for pre-upgrade Watch queues and envelopes; never created by current UI.
    case legacyPause
    /// Wire-only compatibility for pre-upgrade Watch queues and envelopes; never created by current UI.
    case legacyResume
    /// `sideCommandID` lets the iPhone apply a Side once however many times it arrives.
    case switchBreastfeedSide(Breast, sideCommandID: UUID)
    case switchPumpingSide(PumpingBreast, sideCommandID: UUID)
    case continueBreastfeed(Breast, sideCommandID: UUID)
    case continuePumping(PumpingBreast, sideCommandID: UUID)

    private enum CodingKeys: String, CodingKey {
        case end
        case legacyPause = "pause"
        case legacyResume = "resume"
        case switchBreastfeedSide
        case switchPumpingSide
        case continueBreastfeed
        case continuePumping
    }

    public var sideCommandID: UUID? {
        switch self {
        case .end, .legacyPause, .legacyResume: nil
        case .switchBreastfeedSide(_, let id), .switchPumpingSide(_, let id), .continueBreastfeed(_, let id), .continuePumping(_, let id): id
        }
    }
}

public enum WatchActionCommand: Codable, Equatable, Sendable {
    case createEntry(entryID: EntryID, payload: EntryPayload, notes: String)
    case deleteEntry(entryID: EntryID)
    case timerCommand(entryID: EntryID, command: WatchTargetedTimerCommand, at: Date)

    public var entryID: EntryID {
        switch self {
        case .createEntry(let id, _, _), .deleteEntry(let id), .timerCommand(let id, _, _): id
        }
    }
}

/// Why the iPhone didn't save a Watch action. The Watch says so and never sends it somewhere else instead.
public enum WatchRejectionReason: Codable, Equatable, Sendable {
    /// The iPhone is now on another channel, iCloud account, Family, or Member.
    case scopeChanged
    case babyUnavailable
    case accessRevoked
    case medicationArchived
    case categoryUnavailable
    case entryNotFound
    case invalidData(String)
    case timerAlreadyEnded
    /// The timer changed on another device after this tap, so the change no longer fits it.
    case timerChangedElsewhere
    case permissionDenied

    public var explanation: String {
        switch self {
        case .scopeChanged: "Your iPhone is now signed in to a different Family or account, so this wasn't saved."
        case .babyUnavailable: "This Baby is no longer in the Family, so this wasn't saved."
        case .accessRevoked: "You no longer have access to this Family, so this wasn't saved."
        case .medicationArchived: "This Medication was Archived, so the Dose wasn't saved."
        case .categoryUnavailable: "This Custom category was deleted, so this wasn't saved."
        case .entryNotFound: "This Entry is no longer there, so nothing changed."
        case .invalidData(let detail): "This couldn't be saved: \(detail)"
        case .timerAlreadyEnded: "This timer had already ended, so nothing changed."
        case .timerChangedElsewhere: "This timer changed on another device first, so it was left as it is."
        case .permissionDenied: "Only a Parent or whoever logged this Entry can delete it."
        }
    }
}

public enum WatchDeliveryState: Codable, Equatable, Sendable {
    /// Kept on the Watch. `hasAttemptedSend` turns true once it may have reached the iPhone.
    case savedOnWatch(hasAttemptedSend: Bool)
    /// The iPhone saved it. Kept until a snapshot from after `processedAt` includes it.
    case savedOnPhone(processedAt: Date)
    case rejected(WatchRejectionReason)
}

/// One Watch save, kept until the iPhone answers and a later snapshot shows it.
public struct WatchPendingAction: Codable, Equatable, Sendable, Identifiable {
    public var actionID: UUID
    /// Order of the Watch's saves, applied in this order on the Watch and sent in it.
    public var sequence: UInt64
    public var scope: WatchScope
    public var babyID: BabyID
    public var createdAt: Date
    public var command: WatchActionCommand
    public var deliveryState: WatchDeliveryState
    public var displayTitle: String
    /// Only an Entry the Watch created can be undone from the Watch.
    public var canUndo: Bool

    public init(
        actionID: UUID = UUID(),
        sequence: UInt64,
        scope: WatchScope,
        babyID: BabyID,
        createdAt: Date,
        command: WatchActionCommand,
        deliveryState: WatchDeliveryState = .savedOnWatch(hasAttemptedSend: false),
        displayTitle: String,
        canUndo: Bool
    ) {
        self.actionID = actionID
        self.sequence = sequence
        self.scope = scope
        self.babyID = babyID
        self.createdAt = createdAt
        self.command = command
        self.deliveryState = deliveryState
        self.displayTitle = displayTitle
        self.canUndo = canUndo
    }

    public var id: UUID { actionID }

    public var isAwaitingPhone: Bool {
        if case .savedOnWatch = deliveryState { true } else { false }
    }
}

public enum WatchReceiptOutcome: Codable, Equatable, Sendable {
    case saved
    case rejected(WatchRejectionReason)
}

/// The iPhone's answer to one action. The same action always gets the same receipt.
public struct WatchActionReceipt: Codable, Equatable, Sendable {
    public var actionID: UUID
    public var entryID: EntryID
    public var outcome: WatchReceiptOutcome
    /// On the iPhone's clock.
    public var processedAt: Date

    public init(actionID: UUID, entryID: EntryID, outcome: WatchReceiptOutcome, processedAt: Date) {
        self.actionID = actionID
        self.entryID = entryID
        self.outcome = outcome
        self.processedAt = processedAt
    }
}

/// Everything the Watch and iPhone send each other.
public enum WatchWireEnvelope: Codable, Equatable, Sendable {
    public static let payloadKey = "envelope"

    case snapshot(WatchSnapshot)
    case actions([WatchPendingAction])
    case receipts([WatchActionReceipt], latestSnapshot: WatchSnapshot?)

    public func encoded() throws -> Data {
        try PropertyListEncoder().encode(self)
    }

    public static func decode(_ data: Data) throws -> WatchWireEnvelope {
        try PropertyListDecoder().decode(WatchWireEnvelope.self, from: data)
    }
}
