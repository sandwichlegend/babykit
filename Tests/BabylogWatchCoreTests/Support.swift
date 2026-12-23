import BabylogCore
import BabylogSync
import BabylogTestSupport
import BabylogWatchCore
import Foundation

let gran = MemberID(rawValue: "_gran")

func freshDefaults() -> UserDefaults {
    UserDefaults(suiteName: "watch-tests-\(UUID().uuidString)")!
}

/// The handoff between a Watch and its paired iPhone, with delivery the test controls: it can go offline,
/// lose the iPhone's reply, deliver twice, deliver out of order, and restart the Watch from its saved state.
@MainActor
final class WatchLink {
    let phone: Device
    let channel: String
    let accountID: String?
    let defaults = freshDefaults()
    let receiptStore = InMemoryWatchReceiptStore()
    let stateURL: URL
    private(set) var receiver: WatchPhoneReceiver
    private(set) var watch: WatchLocalEngine
    var isOnline = true

    init(phone: Device, channel: String = "dev", accountID: String? = "account") throws {
        self.phone = phone
        self.channel = channel
        self.accountID = accountID
        stateURL = FileManager.default.temporaryDirectory.appending(path: "watch-\(UUID().uuidString)/state.plist")
        receiver = try WatchPhoneReceiver(receiptStore: receiptStore)
        watch = try WatchLocalEngine(store: FileWatchStateStore(url: stateURL))
    }

    var builder: WatchSnapshotBuilder {
        WatchSnapshotBuilder(
            channel: channel,
            accountID: accountID,
            quickActions: QuickActionPreferences(defaults: defaults),
            favorites: WatchFavoritesPreferences(defaults: defaults),
            units: UnitPreferences(defaults: defaults, locale: Locale(identifier: "en_GB"))
        )
    }

    /// The scope the iPhone is signed in to now, whether or not its Member still has access.
    var phoneScope: WatchScope? {
        get throws {
            try phone.log.families().first.map {
                WatchScope(channel: channel, accountID: accountID, familyID: $0.id, memberID: phone.log.currentMemberID)
            }
        }
    }

    var now: Date { phone.clock.now }

    /// Sends the iPhone's current snapshot to the Watch, when in reach.
    func refresh() throws {
        guard isOnline else { return }
        try watch.applySnapshot(try builder.build(from: phone.log))
    }

    /// Relaunches the Watch app from what it saved.
    func restartWatch() throws {
        watch = try WatchLocalEngine(store: FileWatchStateStore(url: stateURL))
    }

    /// Relaunches the iPhone app's receiver from its saved ledger.
    func restartReceiver() throws {
        receiver = try WatchPhoneReceiver(receiptStore: receiptStore)
    }

    enum Delivery {
        case normal
        case dropReplies
        case twice
        case reversed
    }

    /// Sends every pending Watch save. Returns the iPhone's receipts, delivered or not.
    @discardableResult
    func deliver(_ delivery: Delivery = .normal) throws -> [WatchActionReceipt] {
        let actions = watch.actionsToSend()
        try watch.markActionsAttempted(actions.map(\.actionID))
        guard isOnline, !actions.isEmpty else { return [] }
        let scope = try phoneScope
        var receipts: [WatchActionReceipt] = []
        switch delivery {
        case .normal, .dropReplies:
            receipts = try receiver.receive(actions, currentScope: scope, on: phone.log)
        case .twice:
            receipts = try receiver.receive(actions, currentScope: scope, on: phone.log)
            let again = try receiver.receive(actions, currentScope: scope, on: phone.log)
            precondition(again == receipts, "A resent action must get its first receipt")
        case .reversed:
            receipts = try actions.reversed().map { try receiver.receive($0, currentScope: scope, on: phone.log) }
        }
        if delivery != .dropReplies {
            try watch.applyReceipts(receipts, latestSnapshot: try builder.build(from: phone.log))
        }
        return receipts
    }

    var resolved: WatchResolvedState { watch.resolvedState(now: now) }
}

extension Household {
    /// Dad joins Mum's Family as a Caregiver.
    @MainActor
    func dadJoinsAsCaregiver() throws {
        try dads.log.joinFamily(try mums.family.id, displayName: "Dad")
        try settle()
    }
}
