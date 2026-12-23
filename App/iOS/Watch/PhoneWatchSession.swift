#if canImport(WatchConnectivity) && os(iOS)
    import BabylogCore
    import BabylogWatchCore
    import Foundation
    import Observation
    import OSLog
    import WatchConnectivity

    /// The iPhone's half of the Watch link. Sends the paired Watch a fresh snapshot whenever something it shows changes,
    /// and saves what the Watch logged, answering each action once. Does nothing where no Watch can pair.
    @MainActor
    @Observable
    final class PhoneWatchSession: NSObject {
        /// Which iCloud account the iPhone is on, as far as it knows yet.
        enum Account: Equatable {
            /// Still checking, or iCloud couldn't say. Watch saves wait rather than be judged against the wrong account.
            case unknown
            case known(String?)
        }

        /// Every message, user info, and application context carries one encoded ``WatchWireEnvelope`` under this key.
        nonisolated static let envelopeKey = WatchWireEnvelope.payloadKey

        static var receiptsURL: URL {
            AppGroup.storeURL.deletingLastPathComponent().appending(path: "watch-receipts.plist")
        }

        let isSupported: Bool
        private(set) var isPaired = false
        private(set) var isWatchAppInstalled = false
        private(set) var isReachable = false
        private(set) var lastSyncedAt: Date?

        @ObservationIgnored private let model: AppModel
        @ObservationIgnored private let session: WCSession?
        @ObservationIgnored private let account: @MainActor () -> Account
        @ObservationIgnored private let ensureAccount: @MainActor () async -> Void
        @ObservationIgnored private let receiptStore: any WatchReceiptStore
        @ObservationIgnored private let afterSave: @MainActor () async -> Void
        @ObservationIgnored private var receiver: WatchPhoneReceiver?
        @ObservationIgnored private var started = false
        @ObservationIgnored private var pendingPublish: Task<Void, Never>?
        @ObservationIgnored private let logger = Logger(subsystem: AppConfig.logSubsystem, category: "watch")

        /// `session` is `nil` where Watch Connectivity isn't supported, which leaves every method a no-op but ``receive(_:)``.
        init(
            model: AppModel,
            session: WCSession? = WCSession.isSupported() ? .default : nil,
            account: @escaping @MainActor () -> Account,
            ensureAccount: @escaping @MainActor () async -> Void = {},
            receiptStore: (any WatchReceiptStore)? = nil,
            afterSave: @escaping @MainActor () async -> Void = {
                await TimerCoordinator.shared.refresh()
                await BackgroundSync.flush()
            }
        ) {
            self.model = model
            self.session = session
            self.account = account
            self.ensureAccount = ensureAccount
            self.receiptStore = receiptStore ?? FileWatchReceiptStore(url: Self.receiptsURL)
            self.afterSave = afterSave
            isSupported = session != nil
            super.init()
        }

        /// Activates the session and starts following the store and the Member's preferences. Returns at once.
        func start() {
            guard let session, !started else { return }
            started = true
            session.delegate = self
            session.activate()
            let changes = model.store.changes()
            Task {
                for await _ in changes { schedulePublish() }
            }
            followInputs()
        }

        /// Applies the Watch's actions in order and answers with their receipts and a fresh snapshot.
        /// Returns `nil` when there is nothing to answer yet, so the Watch keeps its actions and sends them again.
        func receive(_ envelope: WatchWireEnvelope) async -> WatchWireEnvelope? {
            guard case .actions(let actions) = envelope else { return nil }
            var resolvedAccount = account()
            if case .unknown = resolvedAccount {
                await ensureAccount()
                resolvedAccount = account()
            }
            guard case .known(let accountID) = resolvedAccount else { return nil }
            let receiver: WatchPhoneReceiver
            do {
                receiver = try loadReceiver()
            } catch {
                logger.error("Could not read the Watch receipts: \(error)")
                return nil
            }
            let scope = WatchScope(
                channel: AppModel.watchChannel,
                accountID: accountID,
                familyID: model.familyID,
                memberID: model.store.currentMemberID
            )
            var receipts: [WatchActionReceipt] = []
            for action in actions.sorted(by: { $0.sequence < $1.sequence }) {
                do {
                    receipts.append(try receiver.receive(action, currentScope: scope, on: model.store))
                } catch WatchReceiverError.aheadOfPhoneClock {
                    break
                } catch {
                    logger.error("Could not save a Watch action: \(error)")
                    break
                }
            }
            if receipts.contains(where: { $0.outcome == .saved }) {
                await afterSave()
                guard account() == resolvedAccount else { return .receipts(receipts, latestSnapshot: nil) }
            }
            return .receipts(receipts, latestSnapshot: try? model.watchSnapshot(accountID: accountID))
        }

        private func loadReceiver() throws -> WatchPhoneReceiver {
            if let receiver { return receiver }
            let loaded = try WatchPhoneReceiver(receiptStore: receiptStore)
            receiver = loaded
            return loaded
        }

        private func followInputs() {
            withObservationTracking {
                _ = model.watchSnapshotInputs
                _ = account()
            } onChange: { [weak self] in
                Task { @MainActor in
                    self?.schedulePublish()
                    self?.followInputs()
                }
            }
        }

        /// A burst of changes sends one snapshot.
        private func schedulePublish() {
            guard pendingPublish == nil else { return }
            pendingPublish = Task {
                await Task.yield()
                pendingPublish = nil
                publish()
            }
        }

        private func publish() {
            guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
                case .known(let accountID) = account()
            else { return }
            do {
                let snapshot = try model.watchSnapshot(accountID: accountID)
                try session.updateApplicationContext([Self.envelopeKey: try WatchWireEnvelope.snapshot(snapshot).encoded()])
                lastSyncedAt = snapshot.generatedAt
            } catch {
                logger.error("Could not send the Watch a snapshot: \(error)")
            }
        }

        private func sessionChanged() {
            guard let session else { return }
            isPaired = session.isPaired
            isWatchAppInstalled = session.isWatchAppInstalled
            isReachable = session.isReachable
            schedulePublish()
        }

        /// Answers a payload that came without a reply handler through the queue the Watch reads even when asleep.
        private func receiveQueued(_ data: Data?) async {
            guard let response = await response(to: data) else { return }
            session?.transferUserInfo([Self.envelopeKey: response])
            publish()
        }

        private func response(to data: Data?) async -> Data? {
            guard let data else { return nil }
            do {
                guard let response = await receive(try WatchWireEnvelope.decode(data)) else { return nil }
                return try response.encoded()
            } catch {
                logger.error("Could not read a Watch payload: \(error)")
                return nil
            }
        }
    }

    extension PhoneWatchSession: WCSessionDelegate {
        /// Watch Connectivity hands over its reply handler off the main actor and calls it once.
        private struct Reply: @unchecked Sendable {
            let send: ([String: Any]) -> Void
        }

        nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
            Task { @MainActor in sessionChanged() }
        }

        nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

        /// The Member switched to another Watch. Activating again lets the session reach the new one.
        nonisolated func sessionDidDeactivate(_ session: WCSession) {
            session.activate()
        }

        nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
            Task { @MainActor in sessionChanged() }
        }

        nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
            Task { @MainActor in sessionChanged() }
        }

        nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
            let data = message[Self.envelopeKey] as? Data
            let reply = Reply(send: replyHandler)
            Task { @MainActor in
                let response = await response(to: data)
                reply.send(response.map { [Self.envelopeKey: $0] } ?? [:])
                publish()
            }
        }

        nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
            let data = message[Self.envelopeKey] as? Data
            Task { @MainActor in await receiveQueued(data) }
        }

        nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
            let data = userInfo[Self.envelopeKey] as? Data
            Task { @MainActor in await receiveQueued(data) }
        }

        nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
            let data = applicationContext[Self.envelopeKey] as? Data
            Task { @MainActor in await receiveQueued(data) }
        }
    }
#endif
