import BabylogCore
import Foundation
import Observation

struct AskMessage: Identifiable, Hashable, Sendable {
    enum Role: Hashable, Sendable {
        case member
        case answer
    }

    let id: Int
    let role: Role
    let text: String
}

/// One temporary Ask session about one Baby. Nothing here is saved or synced, and closing it forgets everything.
@MainActor
@Observable
final class AskSessionController {
    let babyID: BabyID
    let babyName: String
    let seedHighlight: Highlight?
    private(set) var starterQuestions: [String] = []
    private(set) var messages: [AskMessage] = []
    private(set) var isResponding = false
    private(set) var activeRoute: IntelligenceRoute?
    private(set) var approachingContextLimit = false
    private(set) var needsResetForContextLimit = false
    private(set) var quotaNotice: QuotaNotice?
    private(set) var errorMessage: String?

    @ObservationIgnored private let store: BabyLog
    @ObservationIgnored private let backend: any IntelligenceBackend
    @ObservationIgnored private let preferences: IntelligencePreferences
    @ObservationIgnored private let unitSystem: UnitSystem
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var handle: (any AskSessionHandle)?
    @ObservationIgnored private var nextMessageID = 0

    init(
        store: BabyLog,
        backend: any IntelligenceBackend,
        preferences: IntelligencePreferences,
        baby: Baby,
        unitSystem: UnitSystem,
        calendar: Calendar = .current,
        seedHighlight: Highlight? = nil
    ) {
        self.store = store
        self.backend = backend
        self.preferences = preferences
        self.unitSystem = unitSystem
        self.calendar = calendar
        self.seedHighlight = seedHighlight
        babyID = baby.id
        babyName = baby.name
        loadStarters()
    }

    func send(_ question: String) async {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isResponding, !needsResetForContextLimit, preferences.hasAcknowledgedAI else { return }
        errorMessage = nil
        guard let session = handle ?? openSession() else {
            errorMessage = "Apple Intelligence isn't available on this iPhone right now."
            return
        }
        append(.member, question)
        isResponding = true
        defer { isResponding = false }
        do {
            let outcome = try await session.respond(to: question)
            guard handle === session else { return }
            activeRoute = outcome.route
            if let notice = outcome.quotaNotice { quotaNotice = notice }
            if outcome.hitContextLimit {
                needsResetForContextLimit = true
                return
            }
            approachingContextLimit = outcome.approachingContextLimit
            append(.answer, outcome.reply)
        } catch {
            guard handle === session else { return }
            errorMessage = "Ask couldn't answer that. Try asking again."
        }
    }

    /// "New question": starts a fresh conversation with an empty context window.
    func resetConversation() {
        handle = nil
        messages = []
        approachingContextLimit = false
        needsResetForContextLimit = false
        errorMessage = nil
        loadStarters()
    }

    func close() {
        handle = nil
        messages = []
        starterQuestions = []
        activeRoute = nil
        approachingContextLimit = false
        needsResetForContextLimit = false
        quotaNotice = nil
        errorMessage = nil
    }

    func requestMoreQuota() {
        quotaNotice?.requestMore?()
    }

    private func openSession() -> (any AskSessionHandle)? {
        guard let route = IntelligenceRouter.resolve(backend.routingSnapshot(onDeviceOnly: preferences.onDeviceOnly)).route else { return nil }
        let context = AskSessionContext(
            store: store,
            babyID: babyID,
            babyName: babyName,
            unitSystem: unitSystem,
            calendar: calendar,
            seedHighlight: seedHighlight
        )
        let session = backend.makeAskSession(context, route: route)
        handle = session
        activeRoute = route
        return session
    }

    private func loadStarters() {
        starterQuestions = (try? store.askStarterQuestions(for: babyID, unitSystem: unitSystem, calendar: calendar)) ?? []
    }

    private func append(_ role: AskMessage.Role, _ text: String) {
        messages.append(AskMessage(id: nextMessageID, role: role, text: text))
        nextMessageID += 1
    }
}
