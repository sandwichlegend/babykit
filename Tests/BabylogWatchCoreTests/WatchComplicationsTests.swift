import BabylogCore
import BabylogTestSupport
import BabylogWatchCore
import Foundation
import Testing

@MainActor
@Suite("Watch care complications and Smart Complication")
struct WatchComplicationsTests {
    private func paired(_ home: Household) throws -> WatchLink {
        let link = try WatchLink(phone: home.mums)
        try link.refresh()
        return link
    }

    private func care(_ action: QuickAction, _ link: WatchLink) -> WatchCareComplicationState {
        WatchCareComplicationModel.build(for: action, from: link.resolved)
    }

    private func smart(_ topics: Set<WatchCareQueryTopic>, takeover: Bool, _ link: WatchLink) -> WatchSmartComplicationState {
        WatchSmartComplicationModel.build(WatchSmartComplicationOptions(topics: topics, timerTakesOver: takeover), from: link.resolved)
    }

    private func columns(_ state: WatchSmartComplicationState) -> [WatchCareQueryTopic: WatchCareReading] {
        guard case .columns(let columns) = state.content else { return [:] }
        return Dictionary(uniqueKeysWithValues: columns.map { ($0.topic, $0.reading) })
    }

    @Test("Each built-in complication counts from its own newest Entry and opens its editor", arguments: QuickAction.builtIn)
    func sinceLast(action: QuickAction) throws {
        let home = try Household()
        let link = try paired(home)
        let empty = care(action, link)
        #expect(empty.subject == .baby(name: "Robin"))
        #expect(empty.tapTarget == .editor(action))
        if action != .diaper { #expect(empty.reading == .none) }

        home.mums.clock.set(link.now + 3600)
        let at = link.now - 20 * 60
        let saved: WatchPendingAction =
            switch action {
            case .breastfeed: try link.watch.logBreastfeedMoment(sides: [.left], at: at, now: link.now)
            case .bottle: try link.watch.logBottle(amount: Volume(milliliters: 90), contents: nil, at: at, now: link.now)
            case .diaper: try link.watch.logDiaper(.wet, at: at, now: link.now)
            case .pumping: try link.watch.logPumpingMoment(sides: [.left], at: at, now: link.now)
            case .measurement: try link.watch.logMeasurement(.weight, value: 4, unit: .kilograms, at: at, now: link.now)
            case .note: try link.watch.logNote("Hiccups", at: at, now: link.now)
            case .sleep:
                try link.watch.log(.sleep(Sleep(start: at - 3600, end: at)), now: link.now)
            case .custom, .dose: throw WatchEngineError.notSetUp
            }

        let state = care(action, link)
        switch state.reading {
        case .since(let from, let entry), .awake(let from, let entry):
            #expect(entry.entryID == saved.command.entryID)
            #expect(from == at)
            #expect(entry.kind == action.kind)
        default:
            Issue.record("Expected a reading for \(action), got \(state.reading)")
        }
        if action == .sleep {
            guard case .awake = state.reading else {
                Issue.record("A finished Sleep reads as time awake")
                return
            }
        }
        #expect(state.tapTarget == .editor(action))
    }

    @Test("A running timer shows on its own complication and opens its controls, and Sleep turns to time awake when it ends")
    func sleepTimer() throws {
        let home = try Household()
        let link = try paired(home)
        guard case .started(let started) = try link.watch.startSleep(at: link.now - 600, now: link.now) else {
            throw WatchEngineError.timerNotFound
        }
        let sleepID = started.command.entryID
        let asleep = care(.sleep, link)
        #expect(asleep.reading.isTimer(sleepID))
        #expect(asleep.tapTarget == .timerControls(sleepID))
        #expect(care(.diaper, link).tapTarget == .editor(.diaper))

        home.mums.clock.set(link.now + 300)
        _ = try link.watch.endTimer(sleepID, now: link.now)
        guard case .awake(let since, let entry) = care(.sleep, link).reading else {
            Issue.record("Expected time awake")
            return
        }
        #expect(entry.entryID == sleepID)
        #expect(since == link.now)
    }

    @Test("Before setup, and while no Baby is chosen, complications open the app")
    func setup() throws {
        let link = try WatchLink(phone: try Device(member: mum))
        #expect(care(.bottle, link).subject == .needsSetup)
        #expect(smart([.feed], takeover: true, link).content == .needsSetup)
        try link.refresh()
        #expect(care(.bottle, link).subject == .noBaby)
        #expect(care(.bottle, link).tapTarget == .app)
        #expect(smart([.feed], takeover: true, link).content == .noBaby)
        #expect(smart([.feed], takeover: true, link).tapTarget == .app)
    }

    @Test("Smart columns follow Diaper, Sleep, Feed order, and none chosen means all three")
    func smartColumns() throws {
        let home = try Household()
        let link = try paired(home)
        let all = smart([], takeover: true, link)
        guard case .columns(let shown) = all.content else {
            Issue.record("Expected columns, got \(all.content)")
            return
        }
        #expect(shown.map(\.topic) == [.diaper, .sleep, .feed])
        #expect(all.tapTarget == .app)
        #expect(smart([.feed, .diaper], takeover: false, link).columns.map(\.topic) == [.diaper, .feed])

        _ = try link.watch.logBottle(amount: nil, contents: nil, at: link.now - 3600, now: link.now)
        let breastfeed = try link.watch.logBreastfeedMoment(sides: [.right], at: link.now - 600, now: link.now)
        let feed = smart([.feed], takeover: true, link)
        guard case .since(_, let newest)? = columns(feed)[.feed] else {
            Issue.record("Expected the newest Feed")
            return
        }
        #expect(newest.entryID == breastfeed.command.entryID)
        #expect(feed.tapTarget == .editor(.breastfeed))
        #expect(smart([.diaper], takeover: true, link).tapTarget == .editor(.diaper))
    }

    @Test("A timer takes over the Smart Complication, or replaces only its own column, and every timer stays one tap away")
    func smartTimers() throws {
        let home = try Household()
        let link = try paired(home)
        guard case .started(let sleep) = try link.watch.startSleep(at: link.now - 900, now: link.now) else { throw WatchEngineError.timerNotFound }
        let sleepID = sleep.command.entryID

        let takeover = smart([.diaper, .sleep, .feed], takeover: true, link)
        guard case .timer(let top, 1) = takeover.content else {
            Issue.record("Expected the Sleep timer across the whole complication, got \(takeover.content)")
            return
        }
        #expect(top.entryID == sleepID)
        #expect(takeover.tapTarget == .timerControls(sleepID))

        let inColumn = smart([.diaper, .sleep, .feed], takeover: false, link)
        #expect(columns(inColumn)[.sleep]?.isTimer(sleepID) == true)
        if case .since(_, let diaper)? = columns(inColumn)[.diaper] {
            #expect(diaper.entryID == home.entry.id)
        } else {
            Issue.record("Expected the Diaper change beside the timer")
        }
        #expect(inColumn.tapTarget == .timerControls(sleepID))

        // A timer no column shows still opens from a tap.
        let diaperOnly = smart([.diaper], takeover: false, link)
        #expect(diaperOnly.tapTarget == .timerControls(sleepID))

        guard case .started = try link.watch.startPumping(on: .left, now: link.now + 30) else { throw WatchEngineError.timerNotFound }
        let two = smart([.feed], takeover: true, link)
        guard case .timer(_, 2) = two.content else {
            Issue.record("Expected two timers counted, got \(two.content)")
            return
        }
        #expect(two.tapTarget == .timerList)
        #expect(smart([.feed], takeover: false, link).tapTarget == .timerList)
    }
}

extension WatchCareReading {
    fileprivate func isTimer(_ id: EntryID) -> Bool {
        if case .timer(let timer) = self { timer.entryID == id } else { false }
    }
}

extension WatchSmartComplicationState {
    fileprivate var columns: [Column] {
        if case .columns(let columns) = content { columns } else { [] }
    }
}

@Test(
    "Complications shorten elapsed time to fit",
    arguments: [(0.0, "Now"), (59.0, "Now"), (60.0, "1m"), (38.0 * 60, "38m"), (3600.0, "1h"), (72.0 * 60, "1h 12m"), (86400.0, "1d"), (27.0 * 3600 + 59, "1d 3h"), (-60.0, "Now")] as [(TimeInterval, String)]
)
func compactElapsed(seconds: TimeInterval, expected: String) {
    let start = Date(timeIntervalSinceReferenceDate: 0)
    #expect(WatchCompactElapsed.text(from: start, to: start + seconds) == expected)
}
