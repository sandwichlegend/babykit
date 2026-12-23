import BabylogWatchCore
import Foundation
import WatchConnectivity

/// The Watch's end of Watch Connectivity. Every payload is a ``WatchWireEnvelope`` under ``envelopeKey``.
/// Pending saves go by message when the iPhone is in reach and by a queued user info transfer every time, so they
/// still arrive after the Watch or iPhone restarts. The iPhone answers each action with the same receipt however
/// often it arrives.
@MainActor
final class WatchSessionBridge: NSObject {
    nonisolated static let envelopeKey = WatchWireEnvelope.payloadKey

    private unowned let model: WatchAppModel
    private let session: WCSession? = WCSession.isSupported() ? .default : nil

    init(model: WatchAppModel) {
        self.model = model
    }

    func activate() {
        guard let session, session.delegate == nil else { return }
        session.delegate = self
        session.activate()
    }

    /// Sends every save the iPhone hasn't confirmed, oldest first.
    func flush() {
        guard let session, session.activationState == .activated else { return }
        guard let payload = markAndEncodePendingActions() else { return }
        replaceQueuedTransfer(with: payload, on: session)
        if session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: { @Sendable reply in self.deliver(reply) },
                errorHandler: nil
            )
        }
    }

    private func markAndEncodePendingActions() -> [String: Any]? {
        let actions = model.engine.actionsToSend()
        guard !actions.isEmpty, let data = try? WatchWireEnvelope.actions(actions).encoded() else { return nil }
        do {
            try model.engine.markActionsAttempted(actions.map(\.actionID))
        } catch {
            return nil
        }
        return [Self.envelopeKey: data]
    }

    private func replaceQueuedTransfer(with payload: [String: Any], on session: WCSession) {
        for transfer in session.outstandingUserInfoTransfers { transfer.cancel() }
        session.transferUserInfo(payload)
    }

    private func didActivate() {
        if let envelope = session.flatMap({ Self.envelope(in: $0.receivedApplicationContext) }) {
            model.receive(envelope)
        }
        flush()
    }

    nonisolated private static func envelope(in payload: [String: Any]) -> WatchWireEnvelope? {
        guard let data = payload[envelopeKey] as? Data else { return nil }
        return try? WatchWireEnvelope.decode(data)
    }

    nonisolated private func deliver(_ payload: [String: Any]) {
        guard let envelope = Self.envelope(in: payload) else { return }
        Task { @MainActor in model.receive(envelope) }
    }
}

extension WatchSessionBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        guard activationState == .activated else { return }
        Task { @MainActor in didActivate() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in flush() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        deliver(applicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        deliver(message)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        deliver(message)
        replyHandler([:])
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        deliver(userInfo)
    }
}
