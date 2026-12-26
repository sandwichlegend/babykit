import BabylogCore
import BabylogSync
import BabylogWatchCore
import CloudKit
import Foundation
import Testing
@testable import babylog

@MainActor
@Suite("Switching Apple Accounts")
final class AccountSwitchTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let suite = "account-tests.\(UUID())"
    private let defaults: UserDefaults
    private var url: URL { directory.appending(path: "babylog.store") }
    private var stores: AccountStores { AccountStores(defaults: defaults, baseURL: url) }
    private var status: CKAccountStatus = .available
    private var user: String? = "_A"

    init() throws {
        defaults = UserDefaults(suiteName: suite)!
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    private func makeSync() throws -> CloudSync {
        let model = try AppModel(store: stores.open(allowUnavailable: true), defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        let lookup = CloudSync.AccountLookup(
            status: { self.status },
            userRecordID: {
                guard let user = self.user else { throw CKError(.networkUnavailable) }
                return user
            }
        )
        return CloudSync(
            model: model, defaults: defaults, storeURL: url, syncRoot: directory.appending(path: "Sync"),
            simulatedAccount: lookup
        )
    }

    @Test("The first Apple Account adopts offline Entries, and another account opens its own log", arguments: [false, true])
    func accountSwitch(upgrading: Bool) throws {
        let accountA = MemberID(rawValue: "_accountA")
        let accountB = MemberID(rawValue: "_accountB")
        if upgrading {
            defaults.set(accountA.rawValue, forKey: "syncAccount")
            MemberID.remember(accountA, in: defaults)
        }
        let store = try stores.open()
        let model = try AppModel(store: store, defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        let sync = CloudSync(model: model, defaults: defaults, storeURL: url)
        let family = model.familyID
        let baby = try store.addBaby(to: family, name: "Robin", birthDate: store.now, sex: .female)
        let entry = try store.logDiaperChange(for: baby.id, contents: .wet)
        if !upgrading {
            try sync.activateStore(for: accountA.rawValue)
            #expect(try store.entry(entry.id)?.loggedBy == accountA)
        }
        var ledger = SyncLedger()
        ledger.setHome(.owned, for: family)
        for record in try store.records(in: family) { ledger.markSynced(record, systemFields: Data()) }
        let pending = try store.logDiaperChange(for: baby.id, contents: .dirty)
        model.select(baby.id)

        try sync.activateStore(for: accountB.rawValue)

        #expect(model.currentBaby == nil)
        #expect(model.familyID != family)
        #expect(try store.entry(entry.id) == nil)
        let plan = try StoreSync(store: store).reconcile()
        #expect(plan.newFamilies.isEmpty)
        #expect(plan.saves.isEmpty)
        let second = try store.addBaby(to: model.familyID, name: "Wren", birthDate: store.now, sex: .female)
        let reopened = try stores.open()
        #expect(reopened.currentMemberID == accountB)
        #expect(try reopened.allBabies().map(\.id) == [second.id])

        try sync.activateStore(for: accountA.rawValue)

        #expect(model.currentBaby?.id == baby.id)
        #expect(try store.family(family)?.ownerID == accountA)
        #expect(try store.entry(entry.id)?.loggedBy == accountA)
        #expect(try store.entry(pending.id)?.loggedBy == accountA)
        #expect(try store.baby(second.id) == nil)
        let resumed = try StoreSync(store: store, ledger: ledger).reconcile()
        #expect(resumed.saves.map(\.id) == [pending.id.rawValue])
        #expect(resumed.deletes.isEmpty)
    }

    @Test("First sign-in keeps a Member's settings, and switching Apple Accounts does not copy them")
    func firstSignInPreservesPreferences() throws {
        let accountA = MemberID(rawValue: "_accountA")
        let accountB = MemberID(rawValue: "_accountB")
        let store = try stores.open()
        let model = try AppModel(store: store, defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        let sync = CloudSync(model: model, defaults: defaults, storeURL: url)

        let chosenUnits: UnitSystem = model.unitSystem == .metric ? .imperial : .metric
        model.unitSystem = chosenUnits
        model.quickActions = QuickActionArrangement([.sleep, .diaper])
        model.loggingStyle = LoggingStyle(moments: [.breastfeed])
        model.haptics = false
        model.opensEditorOnTimerStart = false
        model.moveWatchFavorite(.diaper, before: .sleep)
        model.removeWatchHomeChoice(.action(.diaper))
        let savedWatchOrder = model.watchFavoritesOrderMode
        let savedWatchHome = model.watchFavorites.pickedHomeChoices(for: store.currentMemberID)
        #expect(savedWatchOrder == .custom([.diaper, .sleep]))
        #expect(savedWatchHome == [.action(.sleep)])

        try sync.activateStore(for: accountA.rawValue)

        #expect(store.currentMemberID == accountA)
        #expect(model.unitSystem == chosenUnits)
        #expect(model.quickActions.actions == [.sleep, .diaper])
        #expect(model.loggingStyle == LoggingStyle(moments: [.breastfeed]))
        #expect(model.haptics == false)
        #expect(model.opensEditorOnTimerStart == false)
        #expect(model.watchFavoritesOrderMode == savedWatchOrder)
        #expect(model.watchFavorites.pickedHomeChoices(for: accountA) == savedWatchHome)

        try sync.activateStore(for: accountA.rawValue)
        #expect(model.unitSystem == chosenUnits)
        #expect(model.quickActions.actions == [.sleep, .diaper])
        #expect(model.loggingStyle == LoggingStyle(moments: [.breastfeed]))
        #expect(model.haptics == false)
        #expect(model.opensEditorOnTimerStart == false)
        #expect(model.watchFavoritesOrderMode == savedWatchOrder)
        #expect(model.watchFavorites.pickedHomeChoices(for: accountA) == savedWatchHome)

        try sync.activateStore(for: accountB.rawValue)

        #expect(store.currentMemberID == accountB)
        #expect(UnitPreferences(defaults: defaults, locale: Locale(identifier: "en_US")).unitSystem(for: accountB) == .imperial)
        #expect(UnitPreferences(defaults: defaults, locale: Locale(identifier: "en_GB")).unitSystem(for: accountB) == .metric)
        #expect(model.quickActions == QuickActionArrangement())
        #expect(model.loggingStyle == LoggingStyle())
        #expect(model.haptics == true)
        #expect(model.opensEditorOnTimerStart == true)
        #expect(model.watchFavoritesOrderMode == .followingPhone)
        #expect(model.watchFavorites.pickedHomeChoices(for: accountB) == nil)

        try sync.activateStore(for: accountA.rawValue)

        #expect(model.unitSystem == chosenUnits)
        #expect(model.quickActions.actions == [.sleep, .diaper])
        #expect(model.loggingStyle == LoggingStyle(moments: [.breastfeed]))
        #expect(model.haptics == false)
        #expect(model.opensEditorOnTimerStart == false)
        #expect(model.watchFavoritesOrderMode == savedWatchOrder)
        #expect(model.watchFavorites.pickedHomeChoices(for: accountA) == savedWatchHome)
    }

    @Test("Saved settings for the signed-in Member win over local ones")
    func savedMemberSettingsWinOverLocal() throws {
        let accountA = MemberID(rawValue: "_accountA")
        let units = UnitPreferences(defaults: defaults, locale: Locale(identifier: "en_US"))
        let quickActions = QuickActionPreferences(defaults: defaults)
        let watchFavorites = WatchFavoritesPreferences(defaults: defaults)

        let store = try stores.open()
        let local = store.currentMemberID
        units.setUnitSystem(.metric, for: local)
        quickActions.setArrangement(QuickActionArrangement([.sleep]), for: local)
        quickActions.setLoggingStyle(LoggingStyle(moments: [.breastfeed]), for: local)
        quickActions.setHaptics(false, for: local)
        quickActions.setOpensEditorOnTimerStart(false, for: local)
        watchFavorites.add(.note, for: local, phoneArrangement: QuickActionArrangement([.sleep]))
        watchFavorites.setHomeChoices([.action(.sleep)], for: local)

        units.setUnitSystem(.imperial, for: accountA)
        quickActions.setArrangement(QuickActionArrangement([.bottle]), for: accountA)
        quickActions.setLoggingStyle(LoggingStyle(), for: accountA)
        quickActions.setHaptics(true, for: accountA)
        quickActions.setOpensEditorOnTimerStart(true, for: accountA)
        watchFavorites.setHomeChoices([.action(.bottle)], for: accountA)

        try stores.activate(accountA.rawValue, in: store)

        #expect(units.unitSystem(for: accountA) == .imperial)
        #expect(quickActions.arrangement(for: accountA).actions == [.bottle])
        #expect(quickActions.loggingStyle(for: accountA) == LoggingStyle())
        #expect(quickActions.haptics(for: accountA) == true)
        #expect(quickActions.opensEditorOnTimerStart(for: accountA) == true)
        #expect(watchFavorites.orderMode(for: accountA) == .custom([.sleep, .note]))
        #expect(watchFavorites.pickedHomeChoices(for: accountA) == [.action(.bottle)])
    }

    @Test("An activation interrupted after adopting the store still copies remaining settings on retry")
    func interruptedFirstSignInCopiesRemainingSettings() throws {
        let accountA = MemberID(rawValue: "_accountA")
        let units = UnitPreferences(defaults: defaults, locale: Locale(identifier: "en_US"))
        let quickActions = QuickActionPreferences(defaults: defaults)
        let watchFavorites = WatchFavoritesPreferences(defaults: defaults)

        let store = try stores.open()
        let local = store.currentMemberID
        units.setUnitSystem(.metric, for: local)
        quickActions.setArrangement(QuickActionArrangement([.sleep]), for: local)
        quickActions.setLoggingStyle(LoggingStyle(moments: [.breastfeed]), for: local)
        quickActions.setHaptics(false, for: local)
        quickActions.setOpensEditorOnTimerStart(false, for: local)
        watchFavorites.add(.note, for: local, phoneArrangement: QuickActionArrangement([.sleep]))
        watchFavorites.setHomeChoices([.action(.sleep)], for: local)

        try store.adoptMemberID(accountA)
        units.setUnitSystem(.metric, for: accountA)

        let reopened = try stores.open()
        #expect(reopened.currentMemberID == local)
        try stores.activate(accountA.rawValue, in: reopened)

        #expect(units.unitSystem(for: accountA) == .metric)
        #expect(quickActions.arrangement(for: accountA).actions == [.sleep])
        #expect(quickActions.loggingStyle(for: accountA) == LoggingStyle(moments: [.breastfeed]))
        #expect(quickActions.haptics(for: accountA) == false)
        #expect(quickActions.opensEditorOnTimerStart(for: accountA) == false)
        #expect(watchFavorites.orderMode(for: accountA) == .custom([.sleep, .note]))
        #expect(watchFavorites.pickedHomeChoices(for: accountA) == [.action(.sleep)])
    }

    @Test("An interrupted upgrade keeps Entries with the original Member", arguments: [false, true])
    func interruptedAdoption(firstSignIn: Bool) throws {
        let member = firstSignIn ? MemberID() : MemberID(rawValue: "_A")
        let legacy = BabyLog(container: try BabyLog.container(at: url), currentMemberID: member)
        let family = try legacy.ensureFamily(named: "Family", memberDisplayName: "A")
        let baby = try legacy.addBaby(to: family.id, name: "Wren", birthDate: legacy.now, sex: .male)
        let entry = try legacy.logDiaperChange(for: baby.id, contents: .wet)
        MemberID.remember(member, in: defaults)
        defaults.set(firstSignIn ? "_A" : "_B", forKey: "syncAccount")

        let store = try stores.open()
        try stores.activate("_B", in: store)
        #expect(try store.baby(baby.id) == nil)
        #expect(try StoreSync(store: store).reconcile().isEmpty)

        let reopened = try stores.open()
        try stores.activate("_A", in: reopened)
        #expect(try reopened.entry(entry.id)?.loggedBy.rawValue == "_A")
        #expect(try reopened.family(family.id)?.ownerID?.rawValue == "_A")
    }

    @Test("An upgrade restores missing Entries and keeps the next sync history", arguments: [false, true])
    func returningAccount(originalAccount: Bool) throws {
        let home: FamilyHome = originalAccount ? .joined(owner: "_owner") : .owned
        let old = BabyLog(container: try BabyLog.inMemoryContainer(), currentMemberID: MemberID(rawValue: "_B"))
        let family = try old.ensureFamily(named: "Family", memberDisplayName: "B")
        let baby = try old.addBaby(to: family.id, name: "Robin", birthDate: old.now, sex: .female)
        let entry = try old.logDiaperChange(for: baby.id, contents: .wet)
        let records = try old.records(in: family.id)
        var ledger = SyncLedger()
        ledger.setHome(home, for: family.id)
        for record in records { ledger.markSynced(record, systemFields: Data()) }
        let root = directory.appending(path: "Sync")
        SyncFiles(directory: root.appending(path: "_B")).save(ledger)

        defaults.set(originalAccount ? "_B" : "_A", forKey: "syncAccount")
        let store = try stores.open()
        try stores.activate("_B", in: store)
        let files = SyncFiles(directory: stores.syncDirectory(for: "_B", legacyRoot: root))
        let sync = StoreSync(store: store, ledger: try files.loadLedger(for: store))
        let incoming = records.map { CloudRecord(snapshot: RecordSnapshot($0), systemFields: Data()) }
        try sync.receive(incoming, from: home)
        #expect(try store.entry(entry.id) != nil)
        files.save(sync.ledger)

        try stores.activate("_A", in: store)
        try stores.activate("_B", in: store)
        let resumed = SyncFiles(directory: stores.syncDirectory(for: "_B", legacyRoot: root))
        #expect(try StoreSync(store: store, ledger: resumed.loadLedger(for: store)).reconcile().isEmpty)
    }

    @Test("An unresolved switch stays blocked across launches until sign-out is confirmed")
    func unresolvedAccount() async throws {
        defaults.set("_A", forKey: "syncAccount")
        status = .temporarilyUnavailable
        let sync = try makeSync()
        await sync.start()
        #expect(sync.canUseStore)

        status = .available
        user = nil
        sync.accountChanged()
        #expect(throws: AccountStoreError.unavailable) { _ = try stores.open() }
        await sync.start()
        #expect(sync.account == .storeUnavailable)
        #expect(!sync.canUseStore)

        status = .temporarilyUnavailable
        let relaunched = try makeSync()
        await relaunched.start()
        #expect(!relaunched.canUseStore)
        #expect(throws: AccountStoreError.unavailable) { _ = try stores.open() }

        status = .noAccount
        await relaunched.refresh()
        #expect(relaunched.account == .signedOut)
        #expect(relaunched.canUseStore)
        #expect(try stores.open().currentMemberID.rawValue == "_A")
    }

    @Test("Widgets cannot read the previous Family when opening a different log fails")
    func failedSwitch() async throws {
        defaults.set("_A", forKey: "syncAccount")
        let store = try stores.open()
        let family = try store.ensureFamily(named: "Family", memberDisplayName: "A")
        let blocker = directory.appending(path: "accounts")
        try Data().write(to: blocker)
        user = "_B"
        let sync = try makeSync()
        await sync.start()
        #expect(!sync.canUseStore)
        #expect(throws: AccountStoreError.unavailable) { _ = try stores.open() }

        try FileManager.default.removeItem(at: blocker)
        await sync.refresh()
        #expect(sync.account == .signedIn(user: "_B"))
        #expect(try stores.open().family(family.id) == nil)
    }
}
