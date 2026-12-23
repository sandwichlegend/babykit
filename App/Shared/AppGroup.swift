import BabylogCore
import CryptoKit
import Foundation
import SwiftData

enum AppGroup {
    static let identifier = AppConfig.appGroup
    static let selectedBabyKey = "selectedBabyID"
    static let iconStyleKey = "iconStyle"
    /// The Entry a widget button logged last. A widget showing it flashes a checkmark once, so only a real log shows one.
    static let widgetLoggedEntryKey = "widgetLoggedEntryID"

    static var defaults: UserDefaults {
        guard let defaults = UserDefaults(suiteName: identifier) else {
            fatalError("The App Group \(identifier) has no defaults suite")
        }
        return defaults
    }

    static var storeURL: URL {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) else {
            fatalError("This build lacks the App Group entitlement for \(identifier)")
        }
        return container.appending(path: "babylog.store")
    }
}

extension MemberID {
    private static let localKey = "localMemberID"

    static func stored(in defaults: UserDefaults = AppGroup.defaults) -> String? {
        defaults.string(forKey: localKey)
    }

    static func local(in defaults: UserDefaults = AppGroup.defaults) -> MemberID {
        if let stored = stored(in: defaults) { return MemberID(rawValue: stored) }
        let id = MemberID()
        defaults.set(id.rawValue, forKey: localKey)
        return id
    }

    static func remember(_ id: MemberID, in defaults: UserDefaults = AppGroup.defaults) {
        defaults.set(id.rawValue, forKey: localKey)
    }
}

enum AccountStoreError: Error, Equatable {
    case unavailable
}

@MainActor
struct AccountStores {
    private static let originalAccountKey = "syncAccount"
    private static let activeAccountKey = "activeLogAccount"
    private static let unavailableKey = "logStoreUnavailable"
    private let defaults: UserDefaults
    private let baseURL: URL

    init(defaults: UserDefaults = AppGroup.defaults, baseURL: URL = AppGroup.storeURL) {
        self.defaults = defaults
        self.baseURL = baseURL
    }

    var isUnavailable: Bool {
        get { defaults.bool(forKey: Self.unavailableKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.unavailableKey) }
    }

    private var activeAccount: String? { defaults.string(forKey: Self.activeAccountKey) }

    // Older builds wrote syncAccount before transferring ownership. The saved Member still
    // identifies the original owner, or has a local UUID if first sign-in was interrupted.
    private var originalAccount: String? {
        guard let synced = defaults.string(forKey: Self.originalAccountKey) else { return nil }
        if activeAccount == nil, let local = MemberID.stored(in: defaults), UUID(uuidString: local) == nil {
            return local
        }
        return synced
    }

    var account: String? { activeAccount ?? originalAccount }

    func open(allowUnavailable: Bool = false) throws -> BabyLog {
        if !allowUnavailable, isUnavailable { throw AccountStoreError.unavailable }
        let user = account
        let member = activeAccount ?? MemberID.stored(in: defaults) ?? user
        return BabyLog(
            container: try container(for: user),
            currentMemberID: member.map(MemberID.init(rawValue:)) ?? .local(in: defaults),
            stoppedTimersDefaults: defaults
        )
    }

    @discardableResult
    func activate(_ user: String, in store: BabyLog) throws -> Bool {
        let previous = account
        let original = originalAccount ?? user
        let switched = previous != nil && previous != user
        if activeAccount == nil {
            try store.adoptMemberID(MemberID(rawValue: original))
            defaults.set(original, forKey: Self.originalAccountKey)
            MemberID.remember(store.currentMemberID, in: defaults)
        }
        if switched {
            isUnavailable = true
            store.rebind(to: try container(for: user), currentMemberID: MemberID(rawValue: user))
        }
        defaults.set(user, forKey: Self.activeAccountKey)
        MemberID.remember(store.currentMemberID, in: defaults)
        isUnavailable = false
        return switched
    }

    func syncDirectory(for user: String, legacyRoot: URL) -> URL {
        guard user != originalAccount else { return legacyRoot.appending(path: user) }
        return accountFolder(for: user).appending(path: "sync")
    }

    private func accountFolder(for user: String) -> URL {
        let name = SHA256.hash(data: Data(user.utf8)).map { String(format: "%02x", $0) }.joined()
        return baseURL.deletingLastPathComponent().appending(path: "accounts").appending(path: name)
    }

    private func container(for user: String?) throws -> ModelContainer {
        guard let user, user != originalAccount else { return try BabyLog.container(at: baseURL) }
        let folder = accountFolder(for: user)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try BabyLog.container(at: folder.appending(path: baseURL.lastPathComponent))
    }
}

extension BabyLog {
    private static var usesInMemoryStore: Bool {
        #if targetEnvironment(simulator)
        AppConfig.isDevChannel && UserDefaults.standard.bool(forKey: "BabylogInMemory")
        #else
        false
        #endif
    }

    @MainActor
    static func appGroup() throws -> BabyLog {
        try AccountStores().open()
    }

    @MainActor
    static let shared: BabyLog = {
        do {
            if usesInMemoryStore {
                return BabyLog(container: try inMemoryContainer(), currentMemberID: .local())
            }
            return try AccountStores().open(allowUnavailable: true)
        } catch {
            fatalError("babylog could not open its store: \(error)")
        }
    }()
}

struct WidgetLogReceipt: Codable {
    let entry: EntryID
    let command: String
    let expires: Date

    // A timeline can arrive seconds after a tap when other widgets also reload.
    func hideCheckmark(after display: Date) -> Date {
        min(expires, display.addingTimeInterval(2))
    }

    func save(in defaults: UserDefaults = AppGroup.defaults) {
        defaults.set(try? PropertyListEncoder().encode(self), forKey: AppGroup.widgetLoggedEntryKey)
    }

    static func current(at date: Date, in defaults: UserDefaults = AppGroup.defaults) -> WidgetLogReceipt? {
        guard let data = defaults.data(forKey: AppGroup.widgetLoggedEntryKey),
              let receipt = try? PropertyListDecoder().decode(Self.self, from: data), receipt.expires > date else { return nil }
        return receipt
    }
}
