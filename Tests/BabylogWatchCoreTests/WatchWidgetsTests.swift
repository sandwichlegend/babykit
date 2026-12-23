import BabylogCore
import BabylogTestSupport
import BabylogWatchCore
import Foundation
import Testing

@MainActor
@Suite("Watch complication and Smart Stack")
struct WatchWidgetsTests {
    private func paired(_ home: Household) throws -> WatchLink {
        let link = try WatchLink(phone: home.mums)
        try link.refresh()
        return link
    }

    private func complication(_ link: WatchLink) -> WatchComplicationState {
        WatchComplicationModel.build(from: link.resolved, now: link.now)
    }

    private func smartStack(_ link: WatchLink) -> WatchSmartStackState {
        WatchSmartStackModel.build(from: link.resolved, now: link.now)
    }

    private func rows(_ state: WatchSmartStackState) -> [WatchCareQueryTopic: WatchRecentEntry?] {
        guard case .care(let rows) = state.content else { return [:] }
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.topic, $0.entry) })
    }

    @Test("The complication shows the newest running timer on top, counts all running timers, and opens the timer list")
    func timerOrdering() throws {
        let home = try Household()
        let log = home.mums.log
        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        guard case .started(let sleep) = try log.startSleep(for: home.baby.id, at: utc(2026, 3, 10, 9, 5)) else {
            throw WatchEngineError.timerNotFound
        }
        home.mums.clock.set(utc(2026, 3, 10, 9, 10))
        guard case .started(let feed) = try log.startBreastfeed(for: home.baby.id, on: .left) else { throw WatchEngineError.timerNotFound }
        home.mums.clock.set(utc(2026, 3, 10, 9, 30))
        let link = try paired(home)

        let state = complication(link)
        guard case .timer(let top, let count) = state.content else {
            Issue.record("Expected a timer, got \(state.content)")
            return
        }
        #expect(top.entryID == feed.id)
        #expect(count == 2)
        #expect(state.tapTarget == .timerList)
        #expect(state.babyName == "Robin")
        #expect(link.resolved.activeTimers(for: home.baby.id).map(\.entryID) == [feed.id, sleep.id])

        _ = try link.watch.endTimer(feed.id, now: link.now)
        let alone = complication(link)
        guard case .timer(let remaining, 1) = alone.content else {
            Issue.record("Expected one running timer, got \(alone.content)")
            return
        }
        #expect(remaining.entryID == sleep.id)
        #expect(alone.tapTarget == .timerControls(sleep.id))
    }

    @Test("With no timer, the complication shows the newest Feed, Breastfeed or Bottle, the Watch's own saves included")
    func lastFeed() throws {
        let home = try Household()
        let link = try paired(home)
        #expect(complication(link).content == .noFeedYet)
        #expect(complication(link).tapTarget == .app)

        let log = home.mums.log
        _ = try log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 7), sides: [.left]))), for: home.baby.id)
        _ = try log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 8), amount: Volume(milliliters: 90))), for: home.baby.id)
        try link.refresh()
        guard case .lastFeed(let bottle) = complication(link).content else {
            Issue.record("Expected the Bottle feed")
            return
        }
        #expect(bottle.kind == .bottle && bottle.startedAt == utc(2026, 3, 10, 8))

        link.isOnline = false
        let pending = try link.watch.logBreastfeedMoment(sides: [.right], at: utc(2026, 3, 10, 8, 45), now: link.now)
        guard case .lastFeed(let feed) = complication(link).content else {
            Issue.record("Expected the pending Breastfeed")
            return
        }
        #expect(feed.entryID == pending.command.entryID)
        #expect(feed.isPendingOnWatch)
    }

    @Test("A stale snapshot keeps its last values and says when they're from")
    func stale() throws {
        let home = try Household()
        let link = try paired(home)
        let syncedAt = link.now
        #expect(!complication(link).isStale)

        home.mums.clock.set(syncedAt + 16 * 60)
        let state = complication(link)
        #expect(state.isStale)
        #expect(state.lastUpdated == syncedAt)
        let stack = smartStack(link)
        #expect(stack.isStale)
        #expect(rows(stack)[.diaper]??.entryID == home.entry.id)
    }

    @Test("Before setup, and while no Baby is chosen, the widgets say so and open the app")
    func setupAndNoBaby() throws {
        let link = try WatchLink(phone: try Device(member: mum))
        #expect(complication(link).content == .needsSetup)
        #expect(smartStack(link).content == .needsSetup)

        try link.refresh()
        #expect(complication(link).content == .noBaby)
        #expect(smartStack(link).content == .noBaby)

        let home = try Household()
        _ = try home.mums.log.addBaby(to: try home.mums.family.id, name: "Wren", birthDate: utc(2026, 1, 5), sex: .male)
        let twins = try paired(home)
        #expect(twins.resolved.selectedBaby == nil)
        #expect(complication(twins).content == .noBaby)
        #expect(complication(twins).tapTarget == .app)
        try twins.watch.selectBaby(home.baby.id)
        #expect(complication(twins).content == .noFeedYet)
    }

    @Test("The Smart Stack shows the latest Feed, Sleep, and Diaper change, running and pending ones included")
    func smartStackRows() throws {
        let home = try Household()
        let link = try paired(home)
        var stack = smartStack(link)
        #expect(!stack.isEmpty)
        #expect(rows(stack)[.feed]! == nil)
        #expect(rows(stack)[.sleep]! == nil)
        #expect(rows(stack)[.diaper]??.entryID == home.entry.id)

        let sleep = try link.watch.startSleep(now: link.now)
        let diaper = try link.watch.logDiaper(.dirty, now: link.now + 60)
        stack = smartStack(link)
        guard case .started(let sleepAction) = sleep else { throw WatchEngineError.timerNotFound }
        #expect(rows(stack)[.sleep]??.entryID == sleepAction.command.entryID)
        #expect(rows(stack)[.sleep]??.isRunning == true)
        #expect(rows(stack)[.diaper]??.entryID == diaper.command.entryID)
        #expect(rows(stack)[.diaper]??.isPendingOnWatch == true)

        let undone = try link.watch.undoLastNewEntry(now: link.now + 65)
        #expect(undone == .cancelledLocally)
        #expect(rows(smartStack(link))[.diaper]??.entryID == home.entry.id)
    }

    @Test("A Baby with nothing logged reads empty")
    func emptyStack() throws {
        let device = try Device(member: mum)
        _ = try device.log.addBaby(to: try device.family.id, name: "Robin", birthDate: utc(2026, 1, 5), sex: .female)
        let link = try WatchLink(phone: device)
        try link.refresh()
        let stack = smartStack(link)
        #expect(stack.isEmpty)
        #expect(stack.babyName == "Robin")
    }

    @Test("Preview fixtures use the Member's favorites and never touch the store", arguments: WatchPreviewFixtures.Mode.allCases)
    func previews(mode: WatchPreviewFixtures.Mode) throws {
        let family = FamilyID(rawValue: "home")
        let tummy = CustomCategory(familyID: family, name: "Tummy time", mode: .timed)
        let favorites = [QuickAction.diaper, .custom(tummy.id), .sleep].map {
            WatchFavoriteItem(action: $0, baby: nil, medicationUnit: nil, unitSystem: .imperial)
        }
        let now = utc(2026, 3, 10, 12)
        let preview = WatchPreviewFixtures.makePreviewState(
            favorites: favorites, units: .imperial, loggingStyle: LoggingStyle(moments: [.breastfeed]), mode: mode, now: now,
            babyName: "Robin", categories: [tummy]
        )
        #expect(preview.setup == .ready)
        #expect(preview.family?.favorites == favorites)
        #expect(preview.family?.momentActions == [.breastfeed])
        #expect(preview.family?.unitSystem == .imperial)
        #expect(preview.selectedBaby?.name == "Robin")
        #expect(preview.awaitingPhone.isEmpty)

        let timers = preview.activeTimers(for: preview.selectedBabyID)
        let state = WatchComplicationModel.build(from: preview, now: now)
        switch mode {
        case .noTimer:
            #expect(timers.isEmpty)
            guard case .lastFeed = state.content else {
                Issue.record("Expected the sample Bottle feed, got \(state.content)")
                return
            }
        case .timerRunning:
            #expect(timers.map(\.customCategoryID) == [tummy.id])
            let elapsed = try #require(timers.first).elapsed(at: now)
            #expect(elapsed == 25 * 60)
            guard case .timer(_, 1) = state.content else {
                Issue.record("Expected the running Tummy time, got \(state.content)")
                return
            }
        }
    }
}
