import BabylogCore
import Foundation

enum IntelligenceRoute: String, Hashable, Sendable {
    case privateCloudCompute
    case onDevice
}

enum IntelligenceUnavailableReason: String, Hashable, Sendable {
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady
}

enum IntelligenceAvailability: Hashable, Sendable {
    case available(IntelligenceRoute)
    case unavailable(IntelligenceUnavailableReason)

    var route: IntelligenceRoute? {
        if case .available(let route) = self { route } else { nil }
    }
}

enum OnDeviceModelAvailability: Hashable, Sendable {
    case available
    case unavailable(IntelligenceUnavailableReason)
}

/// Everything the router weighs, read from the system at one moment.
struct PCCRoutingSnapshot: Hashable, Sendable {
    var onDevice: OnDeviceModelAvailability
    /// iOS 27 or later.
    var supportsPCC: Bool
    /// Whether this build carries the Private Cloud Compute entitlement.
    var isEntitled: Bool
    var isOnline: Bool
    var isQuotaReached: Bool
    var isPCCAvailable: Bool
    var onDeviceOnly: Bool
}

enum IntelligenceRouter {
    /// Private Cloud Compute first whenever it can serve, otherwise the on-device model.
    static func resolve(_ snapshot: PCCRoutingSnapshot) -> IntelligenceAvailability {
        switch snapshot.onDevice {
        case .unavailable(.deviceNotEligible): .unavailable(.deviceNotEligible)
        case .unavailable(.appleIntelligenceNotEnabled): .unavailable(.appleIntelligenceNotEnabled)
        case .unavailable(.modelNotReady): canUsePCC(snapshot) ? .available(.privateCloudCompute) : .unavailable(.modelNotReady)
        case .available: .available(canUsePCC(snapshot) ? .privateCloudCompute : .onDevice)
        }
    }

    /// The On-Device Only toggle only means something on a build and OS that could send prompts off the device.
    static func isOnDeviceOnlySettingVisible(_ snapshot: PCCRoutingSnapshot) -> Bool {
        guard snapshot.supportsPCC, snapshot.isEntitled else { return false }
        if case .unavailable(let reason) = snapshot.onDevice, reason != .modelNotReady { return false }
        return true
    }

    private static func canUsePCC(_ snapshot: PCCRoutingSnapshot) -> Bool {
        snapshot.supportsPCC && snapshot.isEntitled && snapshot.isOnline && !snapshot.isQuotaReached && snapshot.isPCCAvailable
            && !snapshot.onDeviceOnly
    }
}

enum AskContextBudget {
    /// Room for one more question, its tool results, and an answer before the on-device window fills.
    static let headroom = 896

    static func isApproaching(tokenCount: Int, contextSize: Int) -> Bool {
        tokenCount >= contextSize - headroom
    }
}

/// Shown once Private Cloud Compute's daily quota runs out and Ask carries on with the on-device model.
struct QuotaNotice: Sendable {
    var resetDate: Date?
    /// Opens Apple's sheet for more Private Cloud Compute quota. `nil` when Apple offers none.
    var requestMore: (@MainActor @Sendable () -> Void)?
}

struct AskTurnOutcome: Sendable {
    var reply: String
    var route: IntelligenceRoute
    var quotaNotice: QuotaNotice?
    var approachingContextLimit = false
    /// The question didn't fit, so `reply` is empty and the conversation needs a fresh start.
    var hitContextLimit = false
}

/// What an Ask session reads from: one Baby, in the Member's units.
struct AskSessionContext: Sendable {
    var store: BabyLog
    var babyID: BabyID
    var babyName: String
    var unitSystem: UnitSystem
    var calendar: Calendar
    var seedHighlight: Highlight?
}

@MainActor
protocol AskSessionHandle: AnyObject, Sendable {
    func respond(to question: String) async throws -> AskTurnOutcome
}

@MainActor
protocol IntelligenceBackend: AnyObject, Sendable {
    func routingSnapshot(onDeviceOnly: Bool) -> PCCRoutingSnapshot
    func makeAskSession(_ context: AskSessionContext, route: IntelligenceRoute) -> any AskSessionHandle
}
