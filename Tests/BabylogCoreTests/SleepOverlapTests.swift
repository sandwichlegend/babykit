import BabylogCore
import Foundation
import Testing

private let gran = MemberID(rawValue: "gran")

@MainActor
@Suite("Overlapping Sleeps are flagged for review")
struct SleepOverlapTests {
    private func sleep(_ phone: Phone, _ baby: Baby, from start: Date, to end: Date? = nil) throws -> Entry {
        try phone.log.log(.sleep(Sleep(start: start, end: end)), for: baby.id)
    }

    @Test("Two Sleeps that share time are one group, sorted by start")
    func overlappingPair() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby()
        let later = try sleep(phone, robin, from: utc(2026, 3, 10, 9, 30), to: utc(2026, 3, 10, 11))
        let earlier = try sleep(phone, robin, from: utc(2026, 3, 10, 9), to: utc(2026, 3, 10, 10))
        _ = try sleep(phone, robin, from: utc(2026, 3, 10, 11, 30), to: utc(2026, 3, 10, 11, 45))

        let groups = try phone.log.overlappingSleepGroups(for: robin.id)
        #expect(groups.map(\.entryIDs) == [[earlier.id, later.id]])
        #expect(try phone.log.overlappingSleepIDs(for: robin.id) == [earlier.id, later.id])
        #expect(try phone.log.overlappingSleepIDs(in: phone.family.id) == [earlier.id, later.id])
    }

    @Test("Two running Sleeps for one Baby overlap, even started at the same instant")
    func twoRunning() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby()
        let first = try sleep(phone, robin, from: utc(2026, 3, 10, 9))
        let second = try sleep(phone, robin, from: utc(2026, 3, 10, 9))

        #expect(try phone.log.overlappingSleepIDs(for: robin.id) == [first.id, second.id])
    }

    @Test("A running Sleep overlaps an ended one that ends after it starts")
    func runningAndEnded() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby()
        let ended = try sleep(phone, robin, from: utc(2026, 3, 10, 9), to: utc(2026, 3, 10, 10))
        let running = try sleep(phone, robin, from: utc(2026, 3, 10, 9, 45))

        #expect(try phone.log.overlappingSleepIDs(for: robin.id) == [ended.id, running.id])
    }

    @Test("Sleeps that only touch, a Sleep of no length, and a deleted Sleep overlap nothing")
    func nonOverlaps() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby()
        _ = try sleep(phone, robin, from: utc(2026, 3, 10, 8), to: utc(2026, 3, 10, 9))
        _ = try sleep(phone, robin, from: utc(2026, 3, 10, 9), to: utc(2026, 3, 10, 10))
        _ = try sleep(phone, robin, from: utc(2026, 3, 10, 9, 30), to: utc(2026, 3, 10, 9, 30))
        let deleted = try sleep(phone, robin, from: utc(2026, 3, 10, 8, 30), to: utc(2026, 3, 10, 9, 30))
        #expect(try phone.log.overlappingSleepIDs(for: robin.id).count == 3)

        try phone.log.deleteEntry(deleted.id)
        #expect(try phone.log.overlappingSleepIDs(for: robin.id).isEmpty)
    }

    @Test("A running Sleep started the moment another ended doesn't overlap it")
    func runningTouchesEnded() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby()
        _ = try sleep(phone, robin, from: utc(2026, 3, 10, 9), to: utc(2026, 3, 10, 10))
        _ = try sleep(phone, robin, from: utc(2026, 3, 10, 10))

        #expect(try phone.log.overlappingSleepIDs(for: robin.id).isEmpty)
    }

    @Test("Sleeps of different Babies never overlap each other")
    func differentBabies() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby("Robin")
        let wren = try phone.addBaby("Wren")
        _ = try sleep(phone, robin, from: utc(2026, 3, 10, 9))
        _ = try sleep(phone, wren, from: utc(2026, 3, 10, 9))

        #expect(try phone.log.overlappingSleepIDs(in: phone.family.id).isEmpty)
    }

    @Test("Chained overlaps join one group, and a Sleep that overlaps neither stays out")
    func chain() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 14))
        let robin = try phone.addBaby()
        let a = try sleep(phone, robin, from: utc(2026, 3, 10, 9), to: utc(2026, 3, 10, 10))
        let b = try sleep(phone, robin, from: utc(2026, 3, 10, 9, 50), to: utc(2026, 3, 10, 11))
        let c = try sleep(phone, robin, from: utc(2026, 3, 10, 10, 55), to: utc(2026, 3, 10, 12))
        let d = try sleep(phone, robin, from: utc(2026, 3, 10, 12, 30), to: utc(2026, 3, 10, 13))
        let e = try sleep(phone, robin, from: utc(2026, 3, 10, 12, 45), to: utc(2026, 3, 10, 13, 30))

        #expect(try phone.log.overlappingSleepGroups(for: robin.id).map(\.entryIDs) == [[a.id, b.id, c.id], [d.id, e.id]])
    }

    @Test("Correcting one Sleep's times clears the flag, and nothing is merged, ended, or deleted along the way")
    func correctionClears() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby()
        let first = try sleep(phone, robin, from: utc(2026, 3, 10, 9))
        let second = try sleep(phone, robin, from: utc(2026, 3, 10, 9, 5))
        #expect(try phone.log.overlappingSleepIDs(for: robin.id) == [first.id, second.id])
        #expect(try phone.log.runningEntries(for: robin.id).count == 2)

        try phone.log.updateEntry(first.id) { $0.payload = .sleep(Sleep(start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 5))) }

        #expect(try phone.log.overlappingSleepIDs(for: robin.id).isEmpty)
        #expect(try phone.log.entries(for: robin.id, kind: .sleep).count == 2)
    }

    @Test("A Caregiver can correct another Member's overlapping Sleep but not delete it")
    func caregiverPermissions() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby()
        let mums = try sleep(phone, robin, from: utc(2026, 3, 10, 9))
        phone.log.currentMemberID = gran
        try phone.log.joinFamily(phone.family.id, displayName: "Gran")
        let grans = try sleep(phone, robin, from: utc(2026, 3, 10, 9, 10))

        #expect(throws: PermissionError.notYoursToDelete) { try phone.log.deleteEntry(mums.id) }
        #expect(try phone.log.overlappingSleepIDs(for: robin.id) == [mums.id, grans.id])

        try phone.log.updateEntry(mums.id) { $0.payload = .sleep(Sleep(start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 10))) }
        #expect(try phone.log.overlappingSleepIDs(for: robin.id).isEmpty)

        try phone.log.updateEntry(mums.id) { $0.payload = .sleep(Sleep(start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 30))) }
        try phone.log.deleteEntry(grans.id)
        #expect(try phone.log.overlappingSleepIDs(for: robin.id).isEmpty)
    }

    @Test("Logging with a given ID and creation time keeps both")
    func logKeepsIdentity() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby()
        let id = EntryID(rawValue: "from-watch")
        let entry = try phone.log.log(.diaper(DiaperChange(at: utc(2026, 3, 10, 11), contents: .wet)), for: robin.id, id: id, createdAt: utc(2026, 3, 10, 11, 1))

        #expect(entry.id == id)
        #expect(try phone.log.entry(id)?.createdAt == utc(2026, 3, 10, 11, 1))
        #expect(try phone.log.entry(id)?.loggedBy == mum)
    }
}
