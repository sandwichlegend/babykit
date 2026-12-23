import BabylogCore
import BabylogSync
import BabylogTestSupport
import Foundation
import Testing

/// A running timer is the one record two phones fight over by the second. These follow it through iCloud
/// the way the app's timer surfaces (Home card, Live Activity, check-ins) read it on each phone.
@MainActor
@Suite("A running timer syncs between two phones")
struct RemoteTimerSyncTests {
    private func runningBreastfeed(on device: Device, _ baby: BabyID) throws -> Entry {
        let running = try device.log.runningEntries(for: baby)
        try #require(running.count == 1)
        return running[0]
    }

    private func started(_ result: TimerStart) -> Entry? {
        if case .started(let entry) = result { entry } else { nil }
    }

    @Test("A Breastfeed started on Mum's phone runs on Dad's, announced as a remote change")
    func startArrives() async throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 9, 10))
        guard case .started(let feed) = try home.mums.log.startBreastfeed(for: home.baby.id, on: .left) else {
            Issue.record("No Breastfeed started")
            return
        }
        try home.mums.sync(with: home.cloud)

        var changes = home.dads.log.changes().makeAsyncIterator()
        try home.dads.pull(from: home.cloud)

        let change = try #require(await changes.next())
        #expect(change.origin == .remote)
        #expect(change.saved.contains(RecordRef(familyID: try home.dads.family.id, type: .entry, id: feed.id.rawValue)))

        let onDads = try runningBreastfeed(on: home.dads, home.baby.id)
        #expect(onDads == feed)
        let reading = try #require(TimerReading(onDads.payload))
        #expect(reading == TimerReading(feed.payload))
        #expect(reading.breast == .left)
        #expect(reading.stretchStart == utc(2026, 3, 10, 9, 10))
    }

    @Test("Dad pausing, continuing, and stopping Mum's Breastfeed each reach Mum's phone, and in-app dismissal stays on one phone")
    func remoteControlsReachStarter() throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 9, 10))
        guard case .started(let feed) = try home.mums.log.startBreastfeed(for: home.baby.id, on: .left) else {
            Issue.record("No Breastfeed started")
            return
        }
        try home.settle()

        home.dads.clock.set(utc(2026, 3, 10, 9, 20))
        home.mums.clock.set(utc(2026, 3, 10, 9, 20))
        try home.dads.log.perform(.end, on: feed.id)
        try home.settle()
        #expect(try home.mums.log.runningEntries(for: home.baby.id).isEmpty)
        let paused = try #require(try home.mums.log.entry(feed.id))
        #expect(paused == (try home.dads.log.entry(feed.id)))
        #expect(paused.lastEditedBy == dad)
        #expect(paused.payload.endedAt == utc(2026, 3, 10, 9, 20))
        #expect(home.mums.log.showsStoppedTimer(feed.id))
        #expect(home.dads.log.showsStoppedTimer(feed.id))

        home.mums.log.dismissStoppedTimer(feed.id)
        #expect(!home.mums.log.showsStoppedTimer(feed.id))
        #expect(home.dads.log.showsStoppedTimer(feed.id))

        home.dads.clock.set(utc(2026, 3, 10, 9, 25))
        home.mums.clock.set(utc(2026, 3, 10, 9, 25))
        _ = try home.dads.log.continueTimer(feed.id, on: .breastfeed(.right))
        try home.settle()
        let continued = try runningBreastfeed(on: home.mums, home.baby.id)
        #expect(continued == (try home.dads.log.entry(feed.id)))
        let continuedReading = try #require(TimerReading(continued.payload))
        #expect(continuedReading.breast == .right)
        #expect(continuedReading.stretchStart == utc(2026, 3, 10, 9, 25))
        #expect(continuedReading.left == TimerReading.SideTime(finished: 600, runningStart: nil))

        home.dads.clock.set(utc(2026, 3, 10, 9, 40))
        home.mums.clock.set(utc(2026, 3, 10, 9, 40))
        try home.dads.log.perform(.end, on: feed.id)
        try home.settle()
        #expect(try home.mums.log.runningEntries(for: home.baby.id).isEmpty)
        let ended = try #require(try home.mums.log.entry(feed.id))
        #expect(ended == (try home.dads.log.entry(feed.id)))
        #expect(!ended.payload.isRunning)
        #expect(TimerReading(ended.payload) == nil)
        #expect(ended.payload.endedAt == utc(2026, 3, 10, 9, 40))
        #expect(home.mums.log.showsStoppedTimer(feed.id))
    }

    @Test("The first stop wins even when the other phone uploads first", arguments: [true, false])
    func competingStops(firstStopUploadsFirst: Bool) throws {
        let home = try Household()
        let feed = try #require(started(try home.mums.log.startBreastfeed(for: home.baby.id, on: .left)))
        try home.settle()

        home.mums.clock.set(utc(2026, 3, 10, 9, 15))
        let first = try home.mums.log.perform(.end, on: feed.id)
        home.dads.clock.set(utc(2026, 3, 10, 9, 30))
        try home.dads.log.perform(.end, on: feed.id)
        try home.dads.relaunch()

        if firstStopUploadsFirst {
            try home.mums.push(to: home.cloud)
            try home.dads.pull(from: home.cloud)
        } else {
            try home.dads.push(to: home.cloud)
            try home.mums.push(to: home.cloud)
        }
        try home.settle()

        #expect(try home.mums.log.entry(feed.id)?.payload == first.payload)
        #expect(try home.dads.log.entry(feed.id)?.payload == first.payload)
        #expect(try home.dads.records() == home.cloud.allRecords)
    }

    @Test("A third phone switching Side cannot extend the first of two stops", arguments: [true, false])
    func switchAndCompetingStops(switchSyncsFirst: Bool) throws {
        let home = try Household()
        let nan = try Device(member: MemberID(rawValue: "_nan"))
        let feed = try #require(started(try home.mums.log.startBreastfeed(for: home.baby.id, on: .left)))
        try home.settle()
        try nan.sync(with: home.cloud)

        home.mums.clock.set(utc(2026, 3, 10, 9, 15))
        let first = try home.mums.log.perform(.end, on: feed.id)
        home.dads.clock.set(utc(2026, 3, 10, 9, 18))
        try home.dads.log.perform(.end, on: feed.id)
        nan.clock.set(utc(2026, 3, 10, 9, 20))
        try nan.log.perform(.switchSide, on: feed.id)

        let phones = switchSyncsFirst ? [nan, home.mums, home.dads] : [home.mums, home.dads, nan]
        for _ in 0..<3 {
            for phone in phones { try phone.sync(with: home.cloud) }
        }
        for phone in phones {
            #expect(try phone.log.entry(feed.id)?.payload == first.payload)
            #expect(try phone.records() == home.cloud.allRecords)
        }
    }

    @Test("A late stop after a Side switch keeps the corrected Side and original end")
    func sideEditBeforeLateStop() throws {
        let home = try Household()
        let feed = try #require(started(try home.mums.log.startBreastfeed(for: home.baby.id, on: .left)))
        try home.settle()

        let firstEnd = utc(2026, 3, 10, 9, 10)
        let switched = utc(2026, 3, 10, 9, 11)
        home.mums.clock.set(firstEnd)
        try home.mums.log.perform(.end, on: feed.id)
        home.dads.clock.set(switched)
        try home.dads.log.perform(.switchSide, on: feed.id)
        try home.dads.push(to: home.cloud)
        try home.mums.sync(with: home.cloud)

        let start = utc(2026, 3, 10, 8, 59)
        func corrected(endingAt end: Date) -> EntryPayload {
            .breastfeed(Breastfeed(sides: [Side(breast: .right, start: start, end: end)], endedAt: end))
        }
        home.mums.clock.set(utc(2026, 3, 10, 9, 15))
        try home.mums.log.updateEntry(feed.id) { $0.payload = corrected(endingAt: switched) }
        try home.mums.sync(with: home.cloud)
        home.dads.clock.set(utc(2026, 3, 10, 9, 20))
        try home.dads.log.perform(.end, on: feed.id)
        try home.settle()

        #expect(try home.mums.log.entry(feed.id)?.payload == corrected(endingAt: firstEnd))
        #expect(try home.dads.log.entry(feed.id)?.payload == corrected(endingAt: firstEnd))
    }

    @Test("A Sleep keeps the first stop and a separate note, and its end can still be corrected or continued")
    func sleepEndEdits() throws {
        let home = try Household()
        let sleep = try #require(started(try home.mums.log.startSleep(for: home.baby.id)))
        try home.settle()

        let firstStop = utc(2026, 3, 10, 9, 15)
        home.mums.clock.set(firstStop)
        try home.mums.log.perform(.end, on: sleep.id)
        home.dads.clock.set(utc(2026, 3, 10, 9, 30))
        try home.dads.log.perform(.end, on: sleep.id)
        try home.dads.log.updateEntry(sleep.id) { $0.notes = "In the crib" }
        try home.settle()
        #expect(try home.dads.log.entry(sleep.id)?.payload.endedAt == firstStop)
        #expect(try home.mums.log.entry(sleep.id)?.notes == "In the crib")

        home.dads.clock.set(utc(2026, 3, 10, 9, 35))
        _ = try home.dads.log.continueTimer(sleep.id)
        let nextStop = utc(2026, 3, 10, 9, 40)
        home.dads.clock.set(nextStop)
        try home.dads.log.perform(.end, on: sleep.id)
        try home.settle()
        #expect(try home.mums.log.entry(sleep.id)?.payload.endedAt == nextStop)

        let corrected = utc(2026, 3, 10, 9, 45)
        home.mums.clock.set(utc(2026, 3, 10, 9, 50))
        try home.mums.log.updateEntry(sleep.id) {
            $0.payload = .sleep(Sleep(start: sleep.startedAt, end: corrected))
        }
        try home.settle()
        #expect(try home.dads.log.entry(sleep.id)?.payload.endedAt == corrected)
    }

    @Test("Syncing the same running timer again and again changes nothing on either phone")
    func repeatedSyncsAreIdempotent() async throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 9, 10))
        guard case .started(let feed) = try home.mums.log.startBreastfeed(for: home.baby.id, on: .right) else {
            Issue.record("No Breastfeed started")
            return
        }
        try home.settle()
        let mumsRecords = try home.mums.records()
        let dadsRecords = try home.dads.records()

        var mumsChanges = home.mums.log.changes().makeAsyncIterator()
        var dadsChanges = home.dads.log.changes().makeAsyncIterator()
        for _ in 0..<5 {
            try home.settle()
            try home.dads.relaunch()
        }

        #expect(try home.mums.records() == mumsRecords)
        #expect(try home.dads.records() == dadsRecords)
        #expect(try runningBreastfeed(on: home.mums, home.baby.id) == feed)
        #expect(try runningBreastfeed(on: home.dads, home.baby.id) == feed)
        #expect(try home.dads.log.entries(for: home.baby.id, kind: .breastfeed).map(\.id) == [feed.id])

        // Neither store announced anything while settling, so the first change each stream yields is this marker
        // and the Edit history change it records.
        try home.mums.log.updateEntry(home.entry.id) { $0.notes = "marker" }
        try home.dads.log.updateEntry(home.entry.id) { $0.notes = "marker" }
        let entryRef = try home.entryRef
        func marker(on device: Device) throws -> StoreChange {
            let edit = try #require(try device.log.editHistory(for: home.entry.id).first)
            let editRef = RecordRef(familyID: entryRef.familyID, type: .editChange, id: edit.id.rawValue)
            return StoreChange(saved: [entryRef, editRef], origin: .local)
        }
        #expect(await mumsChanges.next() == (try marker(on: home.mums)))
        #expect(await dadsChanges.next() == (try marker(on: home.dads)))
    }

    @Test("Dad isn't reminded about his Breastfeed once Mum ends it on her phone")
    func remoteEndClearsCheckIn() throws {
        let home = try Household()
        let family = try home.dads.family.id
        home.dads.clock.set(utc(2026, 3, 10, 9, 10))
        guard case .started(let feed) = try home.dads.log.startBreastfeed(for: home.baby.id, on: .left) else {
            Issue.record("No Breastfeed started")
            return
        }
        #expect(try home.dads.log.checkIns(in: family).map(\.entryID) == [feed.id])
        try home.settle()
        #expect(try home.mums.log.checkIns(in: family).isEmpty)

        home.mums.clock.set(utc(2026, 3, 10, 9, 30))
        try home.mums.log.perform(.end, on: feed.id)
        try home.settle()

        #expect(try home.dads.log.checkIns(in: family).isEmpty)
        #expect(try home.dads.log.runningEntries(for: home.baby.id).isEmpty)
        #expect(try home.dads.log.entry(feed.id)?.payload.endedAt == utc(2026, 3, 10, 9, 30))
    }

    @Test("Correcting or continuing a stopped Sleep beats two stale stops across three phones", arguments: [false, true])
    func threePhonesConvergeAfterCorrectionOrContinue(continues: Bool) throws {
        let home = try Household()
        let nan = try Device(member: MemberID(rawValue: "_nan"))
        let sleep = try #require(started(try home.mums.log.startSleep(for: home.baby.id)))
        try home.settle()
        try nan.sync(with: home.cloud)
        home.mums.clock.set(utc(2026, 3, 10, 9, 15))
        try home.mums.log.perform(.end, on: sleep.id)
        home.dads.clock.set(utc(2026, 3, 10, 9, 20))
        try home.dads.log.perform(.end, on: sleep.id)
        home.dads.clock.set(utc(2026, 3, 10, 9, 21))
        let expected: EntryPayload
        if continues {
            expected = try #require(started(try home.dads.log.continueTimer(sleep.id))).payload
        } else {
            expected = .sleep(Sleep(start: sleep.startedAt, end: utc(2026, 3, 10, 9, 18)))
            try home.dads.log.updateEntry(sleep.id) { $0.payload = expected }
        }
        nan.clock.set(utc(2026, 3, 10, 9, 30))
        try nan.log.perform(.end, on: sleep.id)

        let phones = [nan, home.mums, home.dads]
        for _ in 0..<3 {
            for phone in phones { try phone.sync(with: home.cloud) }
        }
        for phone in phones {
            #expect(try phone.log.entry(sleep.id)?.payload == expected)
            #expect(try phone.records() == home.cloud.allRecords)
            #expect(try phone.sync.reconcile().isEmpty)
        }
    }

    @Test("Moving a Sleep's start past an earlier stop keeps the earlier stop's time range")
    func sleepStartMovedPastEarlierStop() throws {
        let home = try Household()
        let sleep = try #require(started(try home.mums.log.startSleep(for: home.baby.id)))
        try home.settle()
        home.mums.clock.set(utc(2026, 3, 10, 9, 15))
        let first = try home.mums.log.perform(.end, on: sleep.id)
        home.dads.clock.set(utc(2026, 3, 10, 9, 25))
        try home.dads.log.updateEntry(sleep.id) { $0.payload = .sleep(Sleep(start: utc(2026, 3, 10, 9, 20), end: nil)) }
        home.dads.clock.set(utc(2026, 3, 10, 9, 30))
        try home.dads.log.perform(.end, on: sleep.id)
        try home.settle()

        #expect(try home.mums.log.entry(sleep.id)?.payload == first.payload)
        #expect(try home.dads.log.entry(sleep.id)?.payload == first.payload)
    }

    @Test("A stale stop from the first run does not erase a continued Breastfeed", arguments: [false, true])
    func staleStopDoesNotEraseContinuedBreastfeed(endedAgain: Bool) throws {
        let home = try Household()
        let feed = try #require(started(try home.mums.log.startBreastfeed(for: home.baby.id, on: .left)))
        try home.settle()
        home.mums.clock.set(utc(2026, 3, 10, 9, 15))
        try home.mums.log.perform(.end, on: feed.id)
        home.mums.clock.set(utc(2026, 3, 10, 9, 20))
        var expected = try #require(started(try home.mums.log.continueTimer(feed.id, on: .breastfeed(.right))))
        if endedAgain {
            home.mums.clock.set(utc(2026, 3, 10, 9, 25))
            expected = try home.mums.log.perform(.end, on: feed.id)
        }
        try home.mums.push(to: home.cloud)
        home.dads.clock.set(utc(2026, 3, 10, 9, 30))
        try home.dads.log.perform(.end, on: feed.id)
        try home.settle()

        #expect(try home.mums.log.entry(feed.id)?.payload == expected.payload)
        #expect(try home.dads.log.entry(feed.id)?.payload == expected.payload)
    }

    @Test("An end correction and a later Side edit on the same ended Breastfeed both sync")
    func endCorrectionAndSideEdit() throws {
        let home = try Household()
        let feed = try #require(started(try home.mums.log.startBreastfeed(for: home.baby.id, on: .left)))
        let original = utc(2026, 3, 10, 9, 15)
        let corrected = utc(2026, 3, 10, 9, 20)
        home.mums.clock.set(original)
        try home.mums.log.perform(.end, on: feed.id)
        try home.settle()

        func payload(_ breast: Breast, endingAt end: Date) -> EntryPayload {
            .breastfeed(Breastfeed(sides: [Side(breast: breast, start: feed.startedAt, end: end)], endedAt: end))
        }
        home.mums.clock.set(utc(2026, 3, 10, 9, 25))
        try home.mums.log.updateEntry(feed.id) { $0.payload = payload(.left, endingAt: corrected) }
        home.dads.clock.set(utc(2026, 3, 10, 9, 30))
        try home.dads.log.updateEntry(feed.id) { $0.payload = payload(.right, endingAt: original) }
        try home.settle()

        #expect(try home.mums.log.entry(feed.id)?.payload == payload(.right, endingAt: corrected))
        #expect(try home.dads.log.entry(feed.id)?.payload == payload(.right, endingAt: corrected))
    }

    @Test("Editing Left to Right after a losing stop keeps Right and the first end")
    func sideEditAfterLosingStopKeepsBreastAndFirstEnd() throws {
        let home = try Household()
        let feed = try #require(started(try home.mums.log.startBreastfeed(for: home.baby.id, on: .left)))
        try home.settle()
        let firstEnd = utc(2026, 3, 10, 9, 15)
        let secondEnd = utc(2026, 3, 10, 9, 30)
        home.mums.clock.set(firstEnd)
        try home.mums.log.perform(.end, on: feed.id)
        home.dads.clock.set(secondEnd)
        try home.dads.log.perform(.end, on: feed.id)
        home.dads.clock.set(utc(2026, 3, 10, 9, 35))
        try home.dads.log.updateEntry(feed.id) {
            $0.payload = .breastfeed(Breastfeed(sides: [Side(breast: .right, start: feed.startedAt, end: secondEnd)], endedAt: secondEnd))
        }
        try home.settle()

        let expected = EntryPayload.breastfeed(Breastfeed(sides: [Side(breast: .right, start: feed.startedAt, end: firstEnd)], endedAt: firstEnd))
        #expect(try home.mums.log.entry(feed.id)?.payload == expected)
        #expect(try home.dads.log.entry(feed.id)?.payload == expected)
    }

    @Test("When two phones continue the same paused Breastfeed offline, the later Continue wins on both", arguments: [true, false])
    func competingContinues(laterUploadsFirst: Bool) throws {
        let home = try Household()
        let feed = try #require(started(try home.mums.log.startBreastfeed(for: home.baby.id, on: .left)))
        home.mums.clock.set(utc(2026, 3, 10, 9, 10))
        try home.mums.log.perform(.end, on: feed.id)
        try home.settle()

        home.mums.clock.set(utc(2026, 3, 10, 9, 15))
        _ = try home.mums.log.continueTimer(feed.id, on: .breastfeed(.right))
        home.mums.clock.set(utc(2026, 3, 10, 9, 18))
        try home.mums.log.perform(.end, on: feed.id)

        home.dads.clock.set(utc(2026, 3, 10, 9, 16))
        let later = try #require(started(try home.dads.log.continueTimer(feed.id, on: .breastfeed(.left))))

        if laterUploadsFirst {
            try home.dads.push(to: home.cloud)
            try home.mums.sync(with: home.cloud)
        } else {
            try home.mums.push(to: home.cloud)
            try home.dads.sync(with: home.cloud)
        }
        try home.settle()

        for device in [home.mums, home.dads] {
            let running = try runningBreastfeed(on: device, home.baby.id)
            #expect(running.payload == later.payload)
        }
    }
}
