import BabylogCore
import BabylogSync
import BabylogTestSupport
import Foundation
import Testing

/// Two Members start a Sleep for the same Baby while out of touch. Both Sleeps survive iCloud, whichever phone
/// reconnects first, and each phone flags the pair for review until one is corrected.
@MainActor
@Suite("Overlapping Sleeps from two phones")
struct SleepOverlapSyncTests {
    private func startSleep(on device: Device, _ baby: BabyID, at time: Date) throws -> Entry {
        device.clock.set(time)
        guard case .started(let sleep) = try device.log.startSleep(for: baby) else {
            Issue.record("No Sleep started")
            throw TimerError.notATimer
        }
        return sleep
    }

    @Test("Both Sleeps keep their identity, start, and Member, and both phones flag them", arguments: [true, false])
    func bothOrders(mumFirst: Bool) throws {
        let home = try Household()
        let mums = try startSleep(on: home.mums, home.baby.id, at: utc(2026, 3, 10, 13))
        let dads = try startSleep(on: home.dads, home.baby.id, at: utc(2026, 3, 10, 13, 4))

        let (first, second) = mumFirst ? (home.mums, home.dads) : (home.dads, home.mums)
        try first.sync(with: home.cloud)
        try second.sync(with: home.cloud)
        try home.settle()

        for device in [home.mums, home.dads] {
            let sleeps = try device.log.entries(for: home.baby.id, kind: .sleep)
            #expect(Set(sleeps.map(\.id)) == [mums.id, dads.id])
            #expect(try device.log.entry(mums.id)?.loggedBy == mum)
            #expect(try device.log.entry(mums.id)?.startedAt == utc(2026, 3, 10, 13))
            #expect(try device.log.entry(dads.id)?.loggedBy == dad)
            #expect(try device.log.entry(dads.id)?.startedAt == utc(2026, 3, 10, 13, 4))
            #expect(try device.log.overlappingSleepIDs(in: try device.family.id) == [mums.id, dads.id])
        }
    }

    @Test("The same Sleep synced again and again is never flagged against itself")
    func sameEntryRetried() throws {
        let home = try Household()
        let mums = try startSleep(on: home.mums, home.baby.id, at: utc(2026, 3, 10, 13))
        for _ in 0..<3 {
            try home.settle()
            try home.dads.relaunch()
        }
        #expect(try home.dads.log.entries(for: home.baby.id, kind: .sleep).map(\.id) == [mums.id])
        #expect(try home.dads.log.overlappingSleepIDs(for: home.baby.id).isEmpty)
    }

    @Test("Dad ending his Sleep before Mum's started clears the flag on both phones")
    func correctionSyncs() throws {
        let home = try Household()
        let mums = try startSleep(on: home.mums, home.baby.id, at: utc(2026, 3, 10, 13))
        let dads = try startSleep(on: home.dads, home.baby.id, at: utc(2026, 3, 10, 12, 30))
        try home.settle()
        #expect(try home.mums.log.overlappingSleepIDs(for: home.baby.id) == [mums.id, dads.id])

        home.dads.clock.set(utc(2026, 3, 10, 13, 10))
        try home.dads.log.updateEntry(dads.id) { $0.payload = .sleep(Sleep(start: utc(2026, 3, 10, 12, 30), end: utc(2026, 3, 10, 12, 55))) }
        try home.settle()

        for device in [home.mums, home.dads] {
            #expect(try device.log.overlappingSleepIDs(for: home.baby.id).isEmpty)
            #expect(try device.log.entries(for: home.baby.id, kind: .sleep).count == 2)
        }
    }

    @Test("Sleeps that don't overlap, or belong to different Babies, are never flagged")
    func noFalseFlags() throws {
        let home = try Household()
        let wren = try home.mums.log.addBaby(to: try home.mums.family.id, name: "Wren", birthDate: utc(2026, 1, 5), sex: .male)
        try home.settle()
        _ = try startSleep(on: home.mums, home.baby.id, at: utc(2026, 3, 10, 13))
        _ = try startSleep(on: home.dads, wren.id, at: utc(2026, 3, 10, 13))
        home.dads.clock.set(utc(2026, 3, 10, 13, 5))
        try home.dads.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 11), end: utc(2026, 3, 10, 12))), for: home.baby.id)
        try home.settle()

        #expect(try home.mums.log.overlappingSleepIDs(in: try home.mums.family.id).isEmpty)
        #expect(try home.dads.log.overlappingSleepIDs(in: try home.dads.family.id).isEmpty)
    }
}
