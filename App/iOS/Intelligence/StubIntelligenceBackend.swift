import BabylogCore
import Foundation

/// The device states E2E tests drive with `-BabylogIntelligenceStub <mode>`.
enum StubIntelligenceMode: String, CaseIterable, Sendable {
    case available
    case pccQuota
    case notEnabled
    case downloading
    case ineligible
    case contextLimit
}

@MainActor
final class StubIntelligenceBackend: IntelligenceBackend {
    let mode: StubIntelligenceMode
    private(set) var limitIncreaseRequests = 0
    fileprivate(set) var isQuotaReached = false

    init(mode: StubIntelligenceMode) {
        self.mode = mode
    }

    /// Only Dev simulator builds honor the launch flag, so a shipped app always talks to Apple Intelligence.
    static func fromLaunchArguments() -> StubIntelligenceBackend? {
        #if targetEnvironment(simulator)
        guard AppConfig.isDevChannel, let name = UserDefaults.standard.string(forKey: "BabylogIntelligenceStub") else { return nil }
        return StubIntelligenceMode(rawValue: name).map(StubIntelligenceBackend.init(mode:))
        #else
        nil
        #endif
    }

    func routingSnapshot(onDeviceOnly: Bool) -> PCCRoutingSnapshot {
        let onDevice: OnDeviceModelAvailability =
            switch mode {
            case .available, .pccQuota, .contextLimit: .available
            case .notEnabled: .unavailable(.appleIntelligenceNotEnabled)
            case .downloading: .unavailable(.modelNotReady)
            case .ineligible: .unavailable(.deviceNotEligible)
            }
        let hasPCC = mode == .available || mode == .pccQuota
        return PCCRoutingSnapshot(
            onDevice: onDevice,
            supportsPCC: hasPCC,
            isEntitled: hasPCC,
            isOnline: true,
            isQuotaReached: isQuotaReached,
            isPCCAvailable: hasPCC,
            onDeviceOnly: onDeviceOnly
        )
    }

    func makeAskSession(_ context: AskSessionContext, route: IntelligenceRoute) -> any AskSessionHandle {
        StubAskSession(backend: self, context: context, route: route)
    }

    fileprivate func requestMoreQuota() {
        limitIncreaseRequests += 1
    }
}

@MainActor
private final class StubAskSession: AskSessionHandle {
    private let backend: StubIntelligenceBackend
    private let context: AskSessionContext
    private var route: IntelligenceRoute
    private var turns = 0

    init(backend: StubIntelligenceBackend, context: AskSessionContext, route: IntelligenceRoute) {
        self.backend = backend
        self.context = context
        self.route = route
    }

    func respond(to question: String) async throws -> AskTurnOutcome {
        turns += 1
        if backend.mode == .contextLimit, turns >= 3 {
            return AskTurnOutcome(reply: "", route: route, approachingContextLimit: true, hitContextLimit: true)
        }
        var notice: QuotaNotice?
        if backend.mode == .pccQuota, route == .privateCloudCompute {
            backend.isQuotaReached = true
            route = .onDevice
            notice = QuotaNotice(resetDate: nil) { [weak backend] in backend?.requestMoreQuota() }
        }
        return AskTurnOutcome(
            reply: try answer(question),
            route: route,
            quotaNotice: notice,
            approachingContextLimit: backend.mode == .contextLimit && turns == 2
        )
    }

    private func answer(_ question: String) throws -> String {
        let (store, id, units, calendar) = (context.store, context.babyID, context.unitSystem, context.calendar)
        let asked = question.lowercased()
        func mentions(_ words: [String]) -> Bool { words.contains { asked.contains($0) } }

        if mentions(["normal", "sick", "fever", "worried", "healthy", "rash", "should i", "too little", "too much"]) {
            let summary = try store.askSummary(for: id, days: 7, unitSystem: units, calendar: calendar).formattedForTool
            return "Here's what's logged: \(summary)\nBabyKit can't judge \(context.babyName)'s health. "
                + "\(context.babyName)'s pediatrician can, or call emergency services if it feels urgent."
        }
        var lead = ""
        if let seed = context.seedHighlight, mentions(["this", "why"]) {
            lead = "About “\(seed.headline)”: \(seed.lead.detail). "
        }
        let reply: String
        if mentions(["growth", "weight", "height", "percentile"]) {
            reply = try store.askGrowth(for: id, unitSystem: units, calendar: calendar).formattedForTool
        } else if mentions(["note", "wrote"]) {
            reply = try store.askSearchNotes(for: id, calendar: calendar).map(\.formattedForTool).joined(separator: "\n")
        } else if mentions(["medication", "dose", "vitamin"]) {
            reply = try store.askMedications(for: id, calendar: calendar).map(\.formattedForTool).joined(separator: "\n")
        } else if mentions(["far apart", "interval", "since", "wake", "longest", "stretch"]) {
            reply = try store.askIntervals(for: id, calendar: calendar).formattedForTool
        } else if mentions(["changed", "trend", "compare", "lately"]) {
            reply = try store.askTrends(for: id, unitSystem: units, calendar: calendar).formattedForTool
        } else {
            let days = mentions(["today", "24 hours"]) ? 1 : 7
            reply = try store.askSummary(for: id, days: days, unitSystem: units, calendar: calendar).formattedForTool
        }
        return lead + reply
    }
}
