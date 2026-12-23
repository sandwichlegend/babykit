import BabylogCore
import BabylogWatchCore
import Foundation
import Testing
@testable import babylog

@MainActor
@Suite("Watch integration")
struct WatchIntegrationTests {
    private static let now = Date(timeIntervalSince1970: 1_781_704_800)
    private static let member = MemberID(rawValue: "member-alex")

    private func makeModel() throws -> (AppModel, Baby) {
        let suite = "app-tests.watch.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = BabyLog(container: try BabyLog.inMemoryContainer(), clock: FakeClock(now: Self.now), currentMemberID: Self.member)
        let model = try AppModel(store: store, defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        let baby = try store.addBaby(to: model.familyID, name: "Robin", birthDate: Date(timeIntervalSince1970: 1_770_000_000), sex: .female)
        return (model, baby)
    }

    private func favoriteActions(_ model: AppModel, _ baby: Baby) -> [QuickAction] {
        model.watchFavoriteItems(for: baby.id).map(\.action)
    }

    @Test("Watch favorites follow iPhone Quick actions until customized, and never change them")
    func favoritesFollowPhone() throws {
        let (model, baby) = try makeModel()
        #expect(model.watchFavoritesOrderMode == .followingPhone)
        #expect(favoriteActions(model, baby) == model.quickActions.actions)

        model.quickActions.move(.sleep, before: model.quickActions.actions.first)
        #expect(favoriteActions(model, baby).first == .sleep)

        let phoneActions = model.quickActions
        model.removeWatchFavorite(.sleep)
        model.moveWatchFavorite(.diaper, before: nil)
        #expect(model.watchFavoritesOrderMode != .followingPhone)
        #expect(!favoriteActions(model, baby).contains(.sleep))
        #expect(favoriteActions(model, baby).last == .diaper)
        #expect(model.quickActions == phoneActions)
        #expect(model.addableWatchFavorites.contains(.sleep))
    }

    @Test("Previews use the Member's favorites and never log an Entry", arguments: WatchPreviewFixtures.Mode.allCases)
    func previewsLeaveStoreAlone(mode: WatchPreviewFixtures.Mode) throws {
        let (model, baby) = try makeModel()
        try model.store.logDiaperChange(for: baby.id, contents: .wet, at: Self.now - 600)
        let before = try model.store.entries(for: baby.id)

        let favorites = model.watchFavoriteItems(for: baby.id)
        let state = WatchPreviewFixtures.makePreviewState(
            favorites: favorites,
            units: model.unitSystem,
            loggingStyle: model.loggingStyle,
            mode: mode,
            now: Self.now,
            babyName: baby.name,
            categories: model.customCategories
        )
        let complication = WatchComplicationModel.build(from: state, now: Self.now)
        let stack = WatchSmartStackModel.build(from: state, now: Self.now)

        #expect(state.family?.favorites == favorites)
        #expect(state.selectedBaby?.name == "Robin")
        switch (mode, complication.content) {
        case (.noTimer, .lastFeed), (.timerRunning, .timer(_, runningCount: 1)): break
        default: Issue.record("Unexpected complication \(complication.content) for \(mode)")
        }
        guard case .care(let rows) = stack.content else {
            Issue.record("Smart Stack shows no care rows")
            return
        }
        #expect(rows.map(\.topic) == [.feed, .sleep, .diaper])
        #expect(try model.store.entries(for: baby.id) == before)
    }

    private func makeSession(_ model: AppModel, account: PhoneWatchSession.Account = .known(nil)) -> PhoneWatchSession {
        PhoneWatchSession(model: model, session: nil, account: { account }, receiptStore: InMemoryWatchReceiptStore(), afterSave: {})
    }

    private func diaperAction(_ model: AppModel, _ baby: Baby, id: String, sequence: UInt64, at: Date) -> WatchPendingAction {
        action(model, baby, id: id, sequence: sequence, at: at, payload: .diaper(DiaperChange(at: at, contents: .wet)), notes: "")
    }

    private func action(
        _ model: AppModel,
        _ baby: Baby,
        id: String,
        sequence: UInt64,
        at: Date,
        payload: EntryPayload,
        notes: String
    ) -> WatchPendingAction {
        WatchPendingAction(
            sequence: sequence,
            scope: WatchScope(channel: AppModel.watchChannel, accountID: nil, familyID: model.familyID, memberID: Self.member),
            babyID: baby.id,
            createdAt: at,
            command: .createEntry(entryID: EntryID(rawValue: id), payload: payload, notes: notes),
            displayTitle: "Watch save",
            canUndo: true
        )
    }

    @Test("A Watch save lands in the store once, with its Entry ID and Member, however often it arrives")
    func receivesWatchActions() async throws {
        let (model, baby) = try makeModel()
        let session = makeSession(model)
        let action = diaperAction(model, baby, id: "watch-diaper", sequence: 1, at: Self.now - 60)
        let wire = try WatchWireEnvelope.decode(WatchWireEnvelope.actions([action]).encoded())

        let first = await session.receive(wire)
        guard case .receipts(let receipts, let snapshot)? = first else {
            Issue.record("No receipts")
            return
        }
        #expect(receipts.map(\.outcome) == [.saved])
        #expect(receipts.first?.entryID == EntryID(rawValue: "watch-diaper"))
        let entry = try #require(try model.store.entry(EntryID(rawValue: "watch-diaper")))
        #expect(entry.loggedBy == Self.member)
        guard case .ready(let family)? = snapshot?.state else {
            Issue.record("No snapshot")
            return
        }
        #expect(family.recentEntries.contains { $0.entryID == entry.id })

        let again = await session.receive(wire)
        guard case .receipts(let repeated, _)? = again else {
            Issue.record("No receipts the second time")
            return
        }
        #expect(repeated == receipts)
        #expect(try model.store.entries(for: baby.id).count == 1)
    }

    @Test("Actions ahead of the iPhone's clock, and those after them, wait to be sent again")
    func waitsForClock() async throws {
        let (model, baby) = try makeModel()
        let session = makeSession(model)
        let early = diaperAction(model, baby, id: "watch-early", sequence: 1, at: Self.now - 60)
        let ahead = action(model, baby, id: "watch-ahead", sequence: 2, at: Self.now + 60, payload: .note(Note(at: Self.now + 60)), notes: "Hiccups")
        let after = diaperAction(model, baby, id: "watch-after", sequence: 3, at: Self.now - 30)

        guard case .receipts(let receipts, _)? = await session.receive(.actions([after, ahead, early])) else {
            Issue.record("No receipts")
            return
        }
        #expect(receipts.map(\.entryID) == [EntryID(rawValue: "watch-early")])
        #expect(try model.store.entry(EntryID(rawValue: "watch-ahead")) == nil)
        #expect(try model.store.entry(EntryID(rawValue: "watch-after")) == nil)
    }

    @Test("A Watch reply never pairs a previous account's receipt with the next account's log")
    func accountChangesDuringSave() async throws {
        let (model, baby) = try makeModel()
        var current = PhoneWatchSession.Account.known(nil)
        let session = PhoneWatchSession(
            model: model,
            session: nil,
            account: { current },
            receiptStore: InMemoryWatchReceiptStore(),
            afterSave: { current = .known("another-account") }
        )
        let action = diaperAction(model, baby, id: "watch-switch", sequence: 1, at: Self.now - 60)
        guard case .receipts(let receipts, let snapshot)? = await session.receive(.actions([action])) else {
            Issue.record("Missing receipt for an Entry already saved")
            return
        }
        #expect(receipts.map(\.outcome) == [.saved])
        #expect(snapshot == nil)
    }

    @Test("Watch saves wait while the iPhone's iCloud account is unknown")
    func waitsForAccount() async throws {
        let (model, baby) = try makeModel()
        let session = makeSession(model, account: .unknown)
        let action = diaperAction(model, baby, id: "watch-diaper", sequence: 1, at: Self.now - 60)

        #expect(await session.receive(.actions([action])) == nil)
        #expect(try model.store.entry(action.command.entryID) == nil)
    }

    @Test("Watch channel derives from the channel-unique URL scheme so Dev, Prod, and R2 stay isolated")
    func watchChannelMatchesUniqueScheme() {
        #expect(AppModel.watchChannel == AppConfig.urlScheme)
    }

    @Test("Unavailable iCloud falls back to the last known account so offline and local iPhones keep syncing with Watch")
    func unavailableAccountUsesCachedAccount() {
        let defaults = UserDefaults(suiteName: "watch-account-tests-\(UUID().uuidString)")!
        #expect(PhoneWatchSession.Account(.checking, defaults: defaults) == .unknown)
        #expect(PhoneWatchSession.Account(.storeUnavailable, defaults: defaults) == .unknown)
        #expect(PhoneWatchSession.Account(.unavailable, defaults: defaults) == .known(nil))
        #expect(PhoneWatchSession.Account(.signedIn(user: "user-1"), defaults: defaults) == .known("user-1"))
        #expect(PhoneWatchSession.Account(.storeUnavailable, defaults: defaults) == .unknown)
        #expect(PhoneWatchSession.Account(.unavailable, defaults: defaults) == .known("user-1"))
        #expect(PhoneWatchSession.Account(.signedOut, defaults: defaults) == .known(nil))
        #expect(PhoneWatchSession.Account(.unavailable, defaults: defaults) == .known(nil))
    }

    @Test("A cold background Watch wake resolves the account before saving")
    func coldBackgroundWakeResolvesAccount() async throws {
        let (model, baby) = try makeModel()
        var current = PhoneWatchSession.Account.unknown
        let session = PhoneWatchSession(
            model: model,
            session: nil,
            account: { current },
            ensureAccount: { current = .known(nil) },
            receiptStore: InMemoryWatchReceiptStore(),
            afterSave: {}
        )
        let action = diaperAction(model, baby, id: "watch-bg-diaper", sequence: 1, at: Self.now - 60)

        guard case .receipts(let receipts, _)? = await session.receive(.actions([action])) else {
            Issue.record("Expected receipts after resolving account")
            return
        }
        #expect(receipts.map(\.outcome) == [.saved])
        #expect(try model.store.entry(action.command.entryID) != nil)
    }
}
