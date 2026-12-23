import BabylogCore
import BabylogTestSupport
import BabylogWatchCore
import Foundation
import Testing

@MainActor
struct WatchTimelineTests {
    private let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func paired(_ home: Household) throws -> WatchLink {
        let link = try WatchLink(phone: home.mums)
        try link.refresh()
        try link.watch.selectBaby(home.baby.id)
        return link
    }

    @Test("Each of the seven days holds its own Entries, and one that crosses midnight shows on both")
    func splitsByDay() throws {
        let home = try Household()
        let log = home.mums.log
        home.mums.clock.set(utc(2026, 3, 10, 12))
        _ = try log.log(.sleep(Sleep(start: utc(2026, 3, 9, 22), end: utc(2026, 3, 10, 1, 30))), for: home.baby.id)
        _ = try log.log(.bottle(BottleFeed(at: utc(2026, 3, 4, 6), amount: Volume(milliliters: 90))), for: home.baby.id)
        _ = try log.log(.diaper(DiaperChange(at: utc(2026, 3, 2, 6), contents: .wet)), for: home.baby.id)
        let link = try paired(home)

        let days = link.resolved.timeline(for: home.baby.id, now: link.now, calendar: utcCalendar)
        #expect(days.count == 7)
        #expect(days[0].marks.map(\.action) == [.sleep, .diaper])
        #expect(days[0].marks[0].start == 0 && days[0].marks[0].end == 1.5)
        #expect(days[1].marks.map(\.detail) == ["3h 30m"])
        #expect(days[1].marks[0].start == 22 && days[1].marks[0].end == 24)
        #expect(days[6].marks.map(\.detail) == ["90 mL"])
        #expect(days[6].marks[0].end == nil)
    }

    @Test("Unsent Watch saves show at once: a running timer reaches now, ends, and a deleted one goes")
    func overlaysPendingSaves() throws {
        let home = try Household()
        let link = try paired(home)
        link.isOnline = false
        let start = link.now
        let action = try link.watch.log(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: start)])), now: start)
        let id = action.command.entryID
        func mark(_ now: Date) -> WatchTimelineMark? {
            link.watch.resolvedState(now: now).timeline(for: home.baby.id, now: now, calendar: utcCalendar)[0].marks.first { $0.entryID == id }
        }

        let running = try #require(mark(start + 1800))
        #expect(running.isRunning)
        #expect(running.start == 9 && running.end == 9.5)
        _ = try link.watch.endTimer(id, now: start + 600)
        #expect(mark(start + 1800)?.detail == "Left · 10m")
        _ = try link.watch.continueBreastfeed(id, on: .left, now: start + 1200)
        _ = try link.watch.endTimer(id, now: start + 1800)
        let ended = try #require(mark(start + 7200))
        #expect(!ended.isRunning)
        #expect(ended.end == 9.5)
        #expect(ended.detail == "Left · 20m")

        let second = try link.watch.log(.sleep(Sleep(start: start + 3600)), now: start + 3600)
        _ = try link.watch.deleteTimer(second.command.entryID, now: start + 3700)
        let left = link.watch.resolvedState(now: start + 7200).timeline(for: home.baby.id, now: start + 7200, calendar: utcCalendar)[0]
        #expect(!left.marks.contains { $0.action == .sleep })
    }

    @Test("A save the iPhone already sent back, but hasn't answered, has one mark")
    func savedButUnanswered() throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 12))
        // Enough newer Entries that the backdated one is in the week but not among the recent ones.
        for index in 0..<24 {
            _ = try home.mums.log.log(.diaper(DiaperChange(at: utc(2026, 3, 10, 11, 50) - Double(index) * 1500, contents: .wet)), for: home.baby.id)
        }
        let link = try paired(home)
        let saved = try link.watch.log(.diaper(DiaperChange(at: link.now - 11 * 3600, contents: .dirty)), now: link.now)
        try link.deliver(.dropReplies)
        home.mums.clock.set(utc(2026, 3, 10, 12, 1))
        try link.refresh()

        let today = link.resolved.timeline(for: home.baby.id, now: link.now, calendar: utcCalendar)[0]
        #expect(today.marks.count { $0.entryID == saved.command.entryID } == 1)
    }

    @Test("A busy Family's week still fits in one WatchConnectivity message")
    func weekFits() throws {
        let home = try Household()
        let log = home.mums.log
        home.mums.clock.set(utc(2026, 3, 10, 12))
        let category = try log.createCustomCategory(in: try home.mums.family.id, name: "Tummy time on the big mat", mode: .timed)
        for index in 0..<600 {
            let start = utc(2026, 3, 10, 11) - Double(index) * 900
            _ = try log.log(.custom(CustomEntry(categoryID: category.id, timing: .timed(start: start, end: start + 600))), for: home.baby.id)
        }
        let link = try WatchLink(phone: home.mums)
        let snapshot = try link.builder.build(from: log)

        #expect(try WatchWireEnvelope.receipts([], latestSnapshot: snapshot).encoded().count < 60_000)
        guard case .ready(let family) = snapshot.state else { return #expect(Bool(false)) }
        #expect(family.history?.first?.startedAt == utc(2026, 3, 10, 11))
    }

    @Test("A snapshot from an older iPhone app still draws the Entries it has")
    func olderPhone() throws {
        let home = try Household()
        let link = try paired(home)
        var resolved = link.resolved
        resolved.family?.history = nil
        #expect(resolved.timeline(for: home.baby.id, now: link.now, calendar: utcCalendar)[0].marks.map(\.action) == [.diaper])
    }

    @Test("Home puts a running timer first and keeps Breastfeed, Bottle feed, and Last feed apart")
    func homePlaces() throws {
        let home = try Household()
        let log = home.mums.log
        home.mums.clock.set(utc(2026, 3, 10, 12))
        _ = try log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 8), sides: [.left]))), for: home.baby.id)
        _ = try log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 10))), for: home.baby.id)
        let link = try paired(home)
        WatchFavoritesPreferences(defaults: link.defaults).setHomeChoices(
            [.action(.breastfeed), .lastFeed, .action(.bottle), .action(.pumping)], for: mum
        )
        try link.refresh()

        let calm = link.resolved.homeSummaryItems(for: home.baby.id, now: link.now)
        #expect(calm.map(\.choice) == [.action(.breastfeed), .lastFeed, .action(.bottle)])
        #expect(calm.map(\.action) == [.breastfeed, .bottle, .bottle])

        _ = try log.log(.sleep(Sleep(start: link.now - 600)), for: home.baby.id)
        _ = try log.log(.sleep(Sleep(start: link.now - 300)), for: home.baby.id)
        try link.refresh()
        #expect(link.resolved.homeSummaryItems(for: home.baby.id, now: link.now).map(\.action) == [.sleep, .breastfeed, .bottle, .bottle])
    }
}
