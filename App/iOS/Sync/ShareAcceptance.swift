import CloudKit
import UIKit

/// iOS hands an accepted share link to the scene delegate, which SwiftUI only lets an app supply through an app delegate.
/// iCloud pushes also land here, often with the app in the background or not yet running.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    /// Another Member's change reached iCloud. Fetch it, then bring Live Activities and check-ins up to date
    /// before iOS suspends the app again.
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        guard let notification = CKNotification(fromRemoteNotificationDictionary: userInfo) else { return .noData }
        let scope: CKDatabase.Scope? = switch notification {
        case let database as CKDatabaseNotification: database.databaseScope
        case let zone as CKRecordZoneNotification: zone.databaseScope
        default: nil
        }

        let task = BackgroundTask(named: "cloud-sync-push", in: application)
        defer { task.end() }
        let result: UIBackgroundFetchResult
        do {
            result = try await RemotePushInbox.shared.fetch(scope) ? .newData : .noData
        } catch {
            result = .failed
        }
        await TimerCoordinator.shared.refresh()
        return result
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            ShareInbox.shared.receive(metadata)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        ShareInbox.shared.receive(cloudKitShareMetadata)
    }
}

@MainActor
final class ShareInbox {
    static let shared = ShareInbox()

    var handler: ((CKShare.Metadata) -> Void)?
    private var waiting: [CKShare.Metadata] = []

    func receive(_ metadata: CKShare.Metadata) {
        if let handler {
            handler(metadata)
        } else {
            waiting.append(metadata)
        }
    }

    func keep(_ metadata: CKShare.Metadata) {
        waiting.append(metadata)
    }

    func deliver() {
        guard let handler else { return }
        let ready = waiting
        waiting = []
        ready.forEach(handler)
    }
}

/// Hands iCloud pushes to the app's `CloudSync`, which `BabylogApp` connects as it launches.
/// A push that comes in first waits for it.
@MainActor
final class RemotePushInbox {
    static let shared = RemotePushInbox()

    typealias Fetch = @MainActor (CKDatabase.Scope?) async throws -> Bool

    var handler: Fetch? {
        didSet {
            guard let handler else { return }
            let ready = waiting
            waiting = []
            for continuation in ready { continuation.resume(returning: handler) }
        }
    }

    private var waiting: [CheckedContinuation<Fetch, Never>] = []

    /// Fetches what a push announced. Returns whether anything arrived.
    func fetch(_ scope: CKDatabase.Scope?) async throws -> Bool {
        let handler = if let handler { handler } else { await withCheckedContinuation { waiting.append($0) } }
        return try await handler(scope)
    }
}

/// Asks iOS for time to finish, ended once whether the work finishes or the time runs out.
@MainActor
private final class BackgroundTask {
    private let application: UIApplication
    private var id = UIBackgroundTaskIdentifier.invalid

    init(named name: String, in application: UIApplication) {
        self.application = application
        id = application.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    }

    func end() {
        guard id != .invalid else { return }
        application.endBackgroundTask(id)
        id = .invalid
    }
}
