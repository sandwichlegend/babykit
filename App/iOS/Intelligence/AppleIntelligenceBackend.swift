import BabylogCore
import Foundation
import FoundationModels
import Network

/// The stub on a Dev simulator launched with `-BabylogIntelligenceStub`, otherwise Apple Intelligence.
@MainActor
func makeIntelligenceBackend() -> any IntelligenceBackend {
    StubIntelligenceBackend.fromLaunchArguments() ?? AppleIntelligenceBackend()
}

/// Apple Intelligence behind the seam: Private Cloud Compute on iOS 27 when this build is entitled and the Member allows it,
/// the on-device model otherwise.
@MainActor
final class AppleIntelligenceBackend: IntelligenceBackend {
    private let pathMonitor = NWPathMonitor()
    private var isOnline = true

    init() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        pathMonitor.start(queue: .global(qos: .utility))
    }

    func routingSnapshot(onDeviceOnly: Bool) -> PCCRoutingSnapshot {
        var snapshot = PCCRoutingSnapshot(
            onDevice: Self.onDeviceAvailability(SystemLanguageModel.default.availability),
            supportsPCC: false,
            isEntitled: AppConfig.isPCCEntitlementEnabled,
            isOnline: isOnline,
            isQuotaReached: false,
            isPCCAvailable: false,
            onDeviceOnly: onDeviceOnly
        )
        if #available(iOS 27.0, *) {
            snapshot.supportsPCC = true
            // Only an entitled build may ask Private Cloud Compute anything, even its availability.
            if snapshot.isEntitled {
                let model = PrivateCloudComputeLanguageModel()
                snapshot.isPCCAvailable = model.availability == .available
                snapshot.isQuotaReached = model.quotaUsage.isLimitReached
            }
        }
        return snapshot
    }

    func makeAskSession(_ context: AskSessionContext, route: IntelligenceRoute) -> any AskSessionHandle {
        AppleAskSession(context: context, route: route)
    }

    fileprivate static func session(_ route: IntelligenceRoute, tools: [any Tool] = [], instructions: String) -> LanguageModelSession {
        if route == .privateCloudCompute, #available(iOS 27.0, *) {
            return LanguageModelSession(model: PrivateCloudComputeLanguageModel(), tools: tools, instructions: instructions)
        }
        return LanguageModelSession(model: SystemLanguageModel.default, tools: tools, instructions: instructions)
    }

    fileprivate enum PCCFailure {
        case quota(QuotaNotice)
        case unreachable
    }

    fileprivate static func pccFailure(_ error: any Error) -> PCCFailure? {
        guard #available(iOS 27.0, *), let error = error as? PrivateCloudComputeLanguageModel.Error else { return nil }
        switch error {
        case .quotaLimitReached(let reached):
            var requestMore: (@MainActor @Sendable () -> Void)?
            if let suggestion = reached.limitIncreaseSuggestion { requestMore = { suggestion.show() } }
            return .quota(QuotaNotice(resetDate: reached.resetDate, requestMore: requestMore))
        case .networkFailure, .serviceUnavailable:
            return .unreachable
        @unknown default:
            return .unreachable
        }
    }

    fileprivate static func isContextExceeded(_ error: any Error) -> Bool {
        if #available(iOS 27.0, *), let error = error as? LanguageModelError, case .contextSizeExceeded = error { return true }
        if let error = error as? LanguageModelSession.GenerationError, case .exceededContextWindowSize = error { return true }
        return false
    }

    private static func onDeviceAvailability(_ availability: SystemLanguageModel.Availability) -> OnDeviceModelAvailability {
        switch availability {
        case .available: .available
        case .unavailable(.deviceNotEligible): .unavailable(.deviceNotEligible)
        case .unavailable(.appleIntelligenceNotEnabled): .unavailable(.appleIntelligenceNotEnabled)
        case .unavailable(.modelNotReady): .unavailable(.modelNotReady)
        case .unavailable: .unavailable(.modelNotReady)
        }
    }
}

/// One Ask conversation. Quota or network trouble on Private Cloud Compute moves it on-device for the rest of the session.
@MainActor
private final class AppleAskSession: AskSessionHandle {
    private let context: AskSessionContext
    private var route: IntelligenceRoute
    private var analytics: AskAnalyticsSession
    private var session: LanguageModelSession

    init(context: AskSessionContext, route: IntelligenceRoute) {
        self.context = context
        self.route = route
        analytics = AskAnalyticsSession(context: context)
        session = Self.makeSession(context, route, analytics)
    }

    func respond(to question: String) async throws -> AskTurnOutcome {
        do {
            return try await turn(question, notice: nil)
        } catch {
            if AppleIntelligenceBackend.isContextExceeded(error) {
                return AskTurnOutcome(reply: "", route: route, approachingContextLimit: true, hitContextLimit: true)
            }
            guard route == .privateCloudCompute, let failure = AppleIntelligenceBackend.pccFailure(error) else { throw error }
            // The cloud transcript can't move on-device, so the turn starts a fresh on-device session.
            route = .onDevice
            analytics = AskAnalyticsSession(context: context)
            session = Self.makeSession(context, .onDevice, analytics)
            if case .quota(let notice) = failure { return try await turn(question, notice: notice) }
            return try await turn(question, notice: nil)
        }
    }

    private func turn(_ question: String, notice: QuotaNotice?) async throws -> AskTurnOutcome {
        let options = GenerationOptions(samplingMode: route == .onDevice ? .greedy : nil)
        analytics.question = question.lowercased()
        let response = try await session.respond(to: question, options: options)
        var approaching = false
        if route == .onDevice {
            approaching = AskContextBudget.isApproaching(tokenCount: await tokenCount(response), contextSize: SystemLanguageModel.default.contextSize)
        }
        return AskTurnOutcome(reply: response.content, route: route, quotaNotice: notice, approachingContextLimit: approaching)
    }

    private func tokenCount(_ response: LanguageModelSession.Response<String>) async -> Int {
        if #available(iOS 27.0, *) { return response.usage.totalTokenCount }
        if #available(iOS 26.4, *), let count = try? await SystemLanguageModel.default.tokenCount(for: session.transcript) { return count }
        // iOS 26.0–26.3 can't count tokens; about four characters make a token in English.
        return String(describing: session.transcript).count / 4
    }

    private static func makeSession(_ context: AskSessionContext, _ route: IntelligenceRoute, _ analytics: AskAnalyticsSession) -> LanguageModelSession {
        let tools = AskTool.all(context, analytics)
        let instructions = AskPrompt.instructions(
            babyName: context.babyName,
            unitSystem: context.unitSystem,
            today: context.store.now,
            calendar: context.calendar,
            seedHighlight: context.seedHighlight
        )
        return AppleIntelligenceBackend.session(route, tools: tools, instructions: instructions)
    }
}


/// Read-only views of the log. Ask has no tool that writes, edits, or deletes.
private enum AskTool {
    @MainActor
    static func all(_ context: AskSessionContext, _ analytics: AskAnalyticsSession) -> [any Tool] {
        return [
            StatisticsTool(session: analytics), MilkTool(session: analytics), PeriodComparisonTool(session: analytics), ComparisonTool(session: analytics),
            DateSummaryTool(context: context), SummaryTool(context: context), IntervalsTool(context: context),
            BottleGapsTool(context: context), TrendsTool(context: context),
            RecentEntriesTool(context: context), SearchNotesTool(context: context), GrowthTool(context: context),
            MedicationsTool(context: context), CustomCategoriesTool(context: context),
        ]
    }
}

@Generable
private struct DaysArguments {
    @Guide(description: "How many days back to cover", .range(1...30))
    var days: Int
}

@Generable
private struct NoArguments {}

private struct SummaryTool: Tool {
    let context: AskSessionContext
    let name = AskPrompt.Tool.summary.rawValue
    let description = AskPrompt.Tool.summary.description

    func call(arguments: DaysArguments) async throws -> String {
        let context = context
        return try await MainActor.run {
            try context.store.askSummary(for: context.babyID, days: arguments.days, unitSystem: context.unitSystem, calendar: context.calendar)
                .formattedForTool
        }
    }
}

@Generable
private struct DateRangeArguments {
    @Guide(description: "Requested date or first date of range, YYYY-MM-DD")
    var startDate: String
    @Guide(description: "Only for a range. Last date inclusive, YYYY-MM-DD. Omit for one date.")
    var endDate: String?
}

private struct DateSummaryTool: Tool {
    let context: AskSessionContext
    let name = AskPrompt.Tool.dateSummary.rawValue
    let description = AskPrompt.Tool.dateSummary.description

    func call(arguments: DateRangeArguments) async throws -> String {
        try await context.dateSummary(startDate: arguments.startDate, endDate: arguments.endDate)
    }
}

private struct IntervalsTool: Tool {
    let context: AskSessionContext
    let name = AskPrompt.Tool.intervals.rawValue
    let description = AskPrompt.Tool.intervals.description

    func call(arguments: DaysArguments) async throws -> String {
        let context = context
        return try await MainActor.run {
            try context.store.askIntervals(for: context.babyID, days: arguments.days, calendar: context.calendar).formattedForTool
        }
    }
}

private struct BottleGapsTool: Tool {
    let context: AskSessionContext
    let name = AskPrompt.Tool.bottleGaps.rawValue
    let description = AskPrompt.Tool.bottleGaps.description

    func call(arguments: NoArguments) async throws -> String {
        try await context.bottleGapEvidence()
    }
}

private struct TrendsTool: Tool {
    let context: AskSessionContext
    let name = AskPrompt.Tool.trends.rawValue
    let description = AskPrompt.Tool.trends.description

    func call(arguments: NoArguments) async throws -> String {
        let context = context
        return try await MainActor.run {
            try context.store.askTrends(for: context.babyID, unitSystem: context.unitSystem, calendar: context.calendar).formattedForTool
        }
    }
}

@Generable
private enum EntryKindReading {
    case any
    case diaper
    case breastfeed
    case bottle
    case pumping
    case sleep
    case measurement
    case custom
    case dose
    case note

    var kind: EntryKind? {
        switch self {
        case .any: nil
        case .diaper: .diaper
        case .breastfeed: .breastfeed
        case .bottle: .bottle
        case .pumping: .pumping
        case .sleep: .sleep
        case .measurement: .measurement
        case .custom: .custom
        case .dose: .dose
        case .note: .note
        }
    }
}

@Generable
private struct RecentEntriesArguments {
    @Guide(description: "Which kind of Entry, or any")
    var kind: EntryKindReading
    @Guide(description: "How many days back to cover", .range(1...30))
    var days: Int
    @Guide(description: "Most Entries to return", .range(1...30))
    var limit: Int
}

private struct RecentEntriesTool: Tool {
    let context: AskSessionContext
    let name = AskPrompt.Tool.recentEntries.rawValue
    let description = AskPrompt.Tool.recentEntries.description

    func call(arguments: RecentEntriesArguments) async throws -> String {
        let context = context
        return try await MainActor.run {
            let items = try context.store.askRecentEntries(
                for: context.babyID,
                kind: arguments.kind.kind,
                days: arguments.days,
                limit: arguments.limit,
                unitSystem: context.unitSystem,
                calendar: context.calendar
            )
            return items.isEmpty ? "No Entries in that range." : items.map(\.formattedForTool).joined(separator: "\n")
        }
    }
}

@Generable
private struct SearchNotesArguments {
    @Guide(description: "Words to look for; empty for every Note")
    var query: String
    @Guide(description: "How many days back to cover", .range(1...30))
    var days: Int
}

private struct SearchNotesTool: Tool {
    let context: AskSessionContext
    let name = AskPrompt.Tool.searchNotes.rawValue
    let description = AskPrompt.Tool.searchNotes.description

    func call(arguments: SearchNotesArguments) async throws -> String {
        let context = context
        return try await MainActor.run {
            let notes = try context.store.askSearchNotes(for: context.babyID, query: arguments.query, days: arguments.days, calendar: context.calendar)
            return notes.isEmpty ? "No matching Notes." : notes.map(\.formattedForTool).joined(separator: "\n")
        }
    }
}

private struct GrowthTool: Tool {
    let context: AskSessionContext
    let name = AskPrompt.Tool.growth.rawValue
    let description = AskPrompt.Tool.growth.description

    func call(arguments: NoArguments) async throws -> String {
        let context = context
        return try await MainActor.run {
            try context.store.askGrowth(for: context.babyID, unitSystem: context.unitSystem, calendar: context.calendar).formattedForTool
        }
    }
}

private struct MedicationsTool: Tool {
    let context: AskSessionContext
    let name = AskPrompt.Tool.medications.rawValue
    let description = AskPrompt.Tool.medications.description

    func call(arguments: DaysArguments) async throws -> String {
        let context = context
        return try await MainActor.run {
            let medications = try context.store.askMedications(for: context.babyID, days: arguments.days, calendar: context.calendar)
            return medications.isEmpty ? "No Medications set up." : medications.map(\.formattedForTool).joined(separator: "\n")
        }
    }
}

private struct CustomCategoriesTool: Tool {
    let context: AskSessionContext
    let name = AskPrompt.Tool.customCategories.rawValue
    let description = AskPrompt.Tool.customCategories.description

    func call(arguments: DaysArguments) async throws -> String {
        let context = context
        return try await MainActor.run {
            let categories = try context.store.askCustomCategories(for: context.babyID, days: arguments.days, calendar: context.calendar)
            return categories.isEmpty ? "No Custom categories set up." : categories.map(\.formattedForTool).joined(separator: "\n")
        }
    }
}
