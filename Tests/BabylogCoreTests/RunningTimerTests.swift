import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Running timers on the Timer bar")
struct RunningTimerTests {
    private let now = utc(2026, 3, 10, 9)

    private func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    private func timer(_ id: String, _ payload: EntryPayload) throws -> RunningTimer {
        let entry = Entry(id: EntryID(rawValue: id), babyID: BabyID(rawValue: "robin"), payload: payload, loggedBy: mum, lastEditedBy: mum, createdAt: now)
        return try #require(RunningTimer(entry))
    }

    private func stoppedTimer(_ id: String, _ payload: EntryPayload) throws -> RunningTimer {
        let entry = Entry(id: EntryID(rawValue: id), babyID: BabyID(rawValue: "robin"), payload: payload, loggedBy: mum, lastEditedBy: mum, createdAt: now)
        return try #require(RunningTimer(stopped: entry))
    }

    private func stacked(_ timers: [RunningTimer]) -> [String] {
        timers.sorted { $0.stacksAbove($1) }.map(\.id.rawValue)
    }

    @Test("The Family's running Timed entries are listed for every Baby")
    func runningEntriesAcrossBabies() throws {
        let phone = try Phone(now: now)
        let robin = try phone.addBaby("Robin")
        let wren = try phone.addBaby("Wren")
        let feed = try phone.log.log(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: ago(4))])), for: robin.id)
        let sleep = try phone.log.log(.sleep(Sleep(start: ago(40))), for: wren.id)

        #expect(try phone.log.runningEntries(in: phone.family.id) == [feed, sleep])
    }

    @Test("Ended, deleted, and Moment Entries, and another Family's timers, are left out")
    func runningEntriesLeaveOutTheRest() throws {
        let phone = try Phone(now: now)
        let robin = try phone.addBaby("Robin")
        let wren = try phone.addBaby("Wren")
        let running = try phone.log.log(.sleep(Sleep(start: ago(40))), for: wren.id)
        try phone.log.log(.sleep(Sleep(start: ago(120), end: ago(60))), for: robin.id)
        try phone.log.logDiaperChange(for: robin.id, contents: .wet)
        let deleted = try phone.log.log(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: ago(4))])), for: robin.id)
        try phone.log.updateEntry(deleted.id) { $0.deletedAt = now }
        let ended = try phone.log.log(.pumping(PumpingSession(sides: [Side(breast: .both, start: ago(9))])), for: robin.id)
        try phone.log.perform(.end, on: ended.id)
        let other = try phone.log.createFamily(named: "Grandma's", memberDisplayName: "Mum")
        let finch = try phone.log.addBaby(to: other.id, name: "Finch", birthDate: utc(2026, 1, 1), sex: .male)
        let elsewhere = try phone.log.log(.sleep(Sleep(start: ago(15))), for: finch.id)

        #expect(try phone.log.runningEntries(in: phone.family.id) == [running])
        #expect(try phone.log.runningEntries(in: other.id) == [elsewhere])
    }

    @Test("A timer that is counting sits above a stopped one, however long ago it started")
    func countingAboveStopped() throws {
        let stopped = try stoppedTimer("a", .breastfeed(Breastfeed(sides: [Side(breast: .left, start: ago(3), end: ago(1))], endedAt: ago(1))))
        let counting = try timer("b", .sleep(Sleep(start: ago(90))))

        #expect(stopped.reading.isEnded)
        #expect(stacked([stopped, counting]) == ["b", "a"])
        #expect(stacked([counting, stopped]) == ["b", "a"])
    }

    @Test("Among timers that are counting, and among stopped ones, the most recently started is on top")
    func newestStartOnTop() throws {
        let olderSleep = try timer("a", .sleep(Sleep(start: ago(90))))
        let newerFeed = try timer("b", .breastfeed(Breastfeed(sides: [Side(breast: .left, start: ago(5))])))
        let olderStopped = try stoppedTimer("c", .pumping(PumpingSession(sides: [Side(breast: .both, start: ago(30), end: ago(20))], endedAt: ago(20))))
        let newerStopped = try stoppedTimer("d", .breastfeed(Breastfeed(sides: [Side(breast: .right, start: ago(10), end: ago(8))], endedAt: ago(8))))

        #expect(stacked([olderStopped, olderSleep, newerStopped, newerFeed]) == ["b", "a", "d", "c"])
    }

    @Test("Timers started at the same instant keep one order, by ID")
    func equalStartsKeepOneOrder() throws {
        let first = try timer("a", .sleep(Sleep(start: ago(5))))
        let second = try timer("b", .breastfeed(Breastfeed(sides: [Side(breast: .left, start: ago(5))])))

        #expect(stacked([second, first]) == ["a", "b"])
        #expect(stacked([first, second]) == ["a", "b"])
    }

    @Test("An Entry that isn't running makes no timer")
    func endedEntriesMakeNoTimer() {
        let ended = Entry(babyID: BabyID(rawValue: "robin"), payload: .sleep(Sleep(start: ago(60), end: ago(5))), loggedBy: mum, lastEditedBy: mum, createdAt: now)
        let moment = Entry(babyID: BabyID(rawValue: "robin"), payload: .diaper(DiaperChange(at: now, contents: .wet)), loggedBy: mum, lastEditedBy: mum, createdAt: now)

        #expect(RunningTimer(ended) == nil)
        #expect(RunningTimer(moment) == nil)
    }

    @Test("The Timer bar stacks every Baby's timers and names each Baby when the Family has more than one")
    func timerBarAcrossBabies() throws {
        let phone = try Phone(now: now)
        let robin = try phone.addBaby("Robin")
        let wren = try phone.addBaby("Wren")
        let sleep = try phone.log.log(.sleep(Sleep(start: ago(40))), for: wren.id)
        let feed = try phone.log.log(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: ago(4))])), for: robin.id)
        let pumping = try phone.log.log(.pumping(PumpingSession(sides: [Side(breast: .both, start: ago(2))])), for: robin.id)
        try phone.log.perform(.end, on: pumping.id)

        let bar = try phone.log.timerBar(in: phone.family.id)

        #expect(bar.map(\.id) == [feed.id, sleep.id, pumping.id])
        #expect(bar.map(\.baby?.name) == ["Robin", "Wren", "Robin"])
        #expect(bar.map(\.reading.isEnded) == [false, false, true])
        #expect(bar.allSatisfy { $0.customCategory == nil })
    }

    @Test("The Timer bar names no Baby in a Family with one")
    func timerBarWithOneBaby() throws {
        let phone = try Phone(now: now)
        let robin = try phone.addBaby("Robin")
        try phone.log.log(.sleep(Sleep(start: ago(40))), for: robin.id)

        #expect(try phone.log.timerBar(in: phone.family.id).map(\.baby) == [nil])
    }

    @Test("A timed Custom entry carries its Custom category, even after the Family deletes it")
    func timerBarCustomCategory() throws {
        let phone = try Phone(now: now)
        let robin = try phone.addBaby("Robin")
        let tummyTime = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)
        try phone.log.log(.custom(tummyTime.newEntry(at: ago(6))), for: robin.id)

        #expect(try phone.log.timerBar(in: phone.family.id).map(\.customCategory?.name) == ["Tummy time"])

        try phone.log.deleteCustomCategory(tummyTime.id)

        #expect(try phone.log.timerBar(in: phone.family.id).map(\.customCategory?.name) == ["Tummy time"])
    }

    @Test("The Timer bar empties when Sleep ends")
    func timerBarEmpties() throws {
        let phone = try Phone(now: now)
        let robin = try phone.addBaby("Robin")
        let sleep = try phone.log.log(.sleep(Sleep(start: ago(40))), for: robin.id)

        try phone.log.perform(.end, on: sleep.id)

        #expect(try phone.log.timerBar(in: phone.family.id).isEmpty)
    }

    @Test("Stopped Breastfeed and Pumping controls stay on the Timer bar for 5 minutes, restart on each new pause, and clear on new same-kind start")
    func stoppedControlsWindowAndClear() throws {
        let phone = try Phone(now: now)
        let robin = try phone.addBaby("Robin")
        let wren = try phone.addBaby("Wren")
        let feed = try phone.log.startBreastfeed(for: robin.id, on: .left).entry
        let wrenFeed = try phone.log.startBreastfeed(for: wren.id, on: .right).entry
        phone.clock.advance(by: .seconds(5 * 60))
        try phone.log.perform(.end, on: feed.id)
        try phone.log.perform(.end, on: wrenFeed.id)

        phone.clock.advance(by: .seconds(4 * 60 + 59))
        #expect(Set(try phone.log.timerBar(in: phone.family.id).map(\.id)) == [feed.id, wrenFeed.id])
        #expect(phone.log.showsStoppedTimer(feed.id))

        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.right))
        phone.clock.advance(by: .seconds(2 * 60))
        try phone.log.perform(.end, on: feed.id)
        #expect(try phone.log.timerBar(in: phone.family.id).map(\.id) == [feed.id])

        let second = try phone.log.startBreastfeed(for: robin.id, on: .left).entry
        #expect(try phone.log.timerBar(in: phone.family.id).map(\.id) == [second.id])
        #expect(!phone.log.showsStoppedTimer(feed.id))

        phone.clock.advance(by: .seconds(60))
        try phone.log.perform(.end, on: second.id)
        phone.clock.advance(by: .seconds(5 * 60))
        #expect(try phone.log.timerBar(in: phone.family.id).isEmpty)
    }

    @Test("Correcting the feed duration leaves the five-minute window anchored to Pause")
    func correctedDuration() throws {
        let phone = try Phone(now: now)
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left, at: ago(5)).entry
        try phone.log.perform(.end, on: feed.id)
        try phone.log.updateEntry(feed.id) {
            $0.payload = .breastfeed(Breastfeed(sides: [Side(breast: .left, start: ago(5), end: ago(2))], endedAt: ago(2)))
        }
        phone.clock.advance(by: .seconds(4 * 60))
        #expect(try phone.log.timerBar(in: phone.family.id).map(\.id) == [feed.id])
        #expect(phone.log.nextStoppedTimerExpiry() == now + 5 * 60)
    }

    @Test("Dismissing a stopped card clears it without touching saved data or the 30-minute Continue window, and a new pause brings it back")
    func dismissStoppedCard() throws {
        let phone = try Phone(now: now)
        let robin = try phone.addBaby("Robin")
        let feed = try phone.log.startBreastfeed(for: robin.id, on: .left).entry
        phone.clock.advance(by: .seconds(5 * 60))
        let paused = try phone.log.perform(.end, on: feed.id)

        phone.log.dismissStoppedTimer(feed.id)

        #expect(try phone.log.timerBar(in: phone.family.id).isEmpty)
        #expect(!phone.log.showsStoppedTimer(feed.id))
        #expect(try phone.log.entry(feed.id) == paused)
        #expect(try phone.log.continuableEntry(.breastfeed, for: robin.id)?.id == feed.id)

        phone.clock.advance(by: .seconds(2 * 60))
        _ = try phone.log.continueTimer(feed.id, on: .breastfeed(.right))
        phone.clock.advance(by: .seconds(3 * 60))
        try phone.log.perform(.end, on: feed.id)
        #expect(try phone.log.timerBar(in: phone.family.id).map(\.id) == [feed.id])
    }

    @Test("Historical ended entries never appear on the Timer bar, and stopped shelf state survives restart within 5 minutes")
    func historicalEntriesAndRestart() throws {
        let suite = "StoppedTimerShelfTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: "store.store")

        let clock = FakeClock(now: now)
        let firstStore = BabyLog(container: try BabyLog.container(at: url), clock: clock, currentMemberID: mum, stoppedTimersDefaults: defaults)
        let family = try firstStore.createFamily(named: "Home", memberDisplayName: "Mum")
        let robin = try firstStore.addBaby(to: family.id, name: "Robin", birthDate: utc(2026, 1, 5), sex: .female)

        _ = try firstStore.log(
            .breastfeed(Breastfeed(sides: [Side(breast: .left, start: ago(15), end: now)], endedAt: now)),
            for: robin.id
        )
        #expect(try firstStore.timerBar(in: family.id).isEmpty)

        let live = try firstStore.startBreastfeed(for: robin.id, on: .right).entry
        clock.advance(by: .seconds(3 * 60))
        try firstStore.perform(.end, on: live.id)
        clock.advance(by: .seconds(2 * 60))

        let reopened = BabyLog(container: try BabyLog.container(at: url), clock: clock, currentMemberID: mum, stoppedTimersDefaults: defaults)
        let bar = try reopened.timerBar(in: family.id)
        #expect(bar.map(\.id) == [live.id])
        #expect(bar.first?.reading.isEnded == true)
        #expect(try reopened.runningEntries(for: robin.id).isEmpty)

        clock.advance(by: .seconds(3 * 60))
        let afterExpiry = BabyLog(container: try BabyLog.container(at: url), clock: clock, currentMemberID: mum, stoppedTimersDefaults: defaults)
        #expect(try afterExpiry.timerBar(in: family.id).isEmpty)
    }
}
