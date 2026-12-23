import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("A device learns its iCloud Member")
struct AdoptMemberTests {
    let local = MemberID(rawValue: "this-phone")
    let iCloud = MemberID(rawValue: "_icloud-user")

    @Test("Entries logged before signing in are credited to the iCloud Member")
    func earlierEntriesMove() throws {
        let phone = try Phone(member: local)
        let baby = try phone.addBaby()
        let entry = try phone.log.logDiaperChange(for: baby.id, contents: .wet)

        try phone.log.adoptMemberID(iCloud)

        let stored = try #require(try phone.log.entry(entry.id))
        #expect(stored.loggedBy == iCloud)
        #expect(stored.lastEditedBy == iCloud)
        #expect(phone.log.currentMemberID == iCloud)
    }

    @Test("The Member keeps their display name under the new ID, and the old Member is gone")
    func memberMoves() throws {
        let phone = try Phone(member: local)

        try phone.log.adoptMemberID(iCloud)

        #expect(try phone.log.members(in: phone.family.id) == [Member(id: iCloud, familyID: phone.family.id, displayName: "Mum")])
    }

    @Test("Entries in Trash are credited too, and stay in Trash")
    func deletedEntriesMove() throws {
        let phone = try Phone(member: local)
        let baby = try phone.addBaby()
        let entry = try phone.log.logDiaperChange(for: baby.id, contents: .wet)
        try phone.log.updateEntry(entry.id) { $0.deletedAt = phone.log.now }

        try phone.log.adoptMemberID(iCloud)

        let stored = try #require(try phone.log.entry(entry.id))
        #expect(stored.loggedBy == iCloud)
        #expect(stored.deletedAt == phone.log.now)
    }

    @Test("Another Member's Entries keep their credit")
    func othersKeepCredit() throws {
        let phone = try Phone(member: local)
        let baby = try phone.addBaby()
        phone.log.currentMemberID = dad
        let dads = try phone.log.logDiaperChange(for: baby.id, contents: .dirty)
        phone.log.currentMemberID = local

        try phone.log.adoptMemberID(iCloud)

        #expect(try phone.log.entry(dads.id)?.loggedBy == dad)
    }

    @Test("The move is announced as one local change, so it syncs")
    func moveIsAnnounced() async throws {
        let phone = try Phone(member: local)
        let baby = try phone.addBaby()
        let entry = try phone.log.logDiaperChange(for: baby.id, contents: .wet)
        var changes = phone.log.changes().makeAsyncIterator()

        try phone.log.adoptMemberID(iCloud)

        let family = phone.family.id
        #expect(await changes.next() == StoreChange(
            saved: [
                RecordRef(familyID: family, type: .family, id: family.rawValue),
                RecordRef(familyID: family, type: .entry, id: entry.id.rawValue),
                RecordRef(familyID: family, type: .member, id: iCloud.rawValue),
            ],
            removed: [RecordRef(familyID: family, type: .member, id: local.rawValue)],
            origin: .local
        ))
    }

    @Test("Adopting the same Member again changes nothing")
    func adoptingTwice() throws {
        let phone = try Phone(member: local)
        let baby = try phone.addBaby()
        try phone.log.logDiaperChange(for: baby.id, contents: .wet)
        try phone.log.adoptMemberID(iCloud)
        let before = try phone.log.records(in: phone.family.id)

        phone.clock.advance(by: .seconds(60))
        try phone.log.adoptMemberID(iCloud)

        #expect(Set(try phone.log.records(in: phone.family.id)) == Set(before))
    }
}

@Suite("Likely duplicates")
struct LikelyDuplicateTests {
    let baby = BabyID(rawValue: "robin")
    let nine = utc(2026, 3, 10, 9)

    func entry(_ payload: EntryPayload, by member: MemberID, baby: BabyID? = nil, deletedAt: Date? = nil) -> Entry {
        Entry(babyID: baby ?? self.baby, payload: payload, loggedBy: member, lastEditedBy: member, deletedAt: deletedAt, createdAt: nine)
    }

    func diaper(at minute: Int, by member: MemberID, baby: BabyID? = nil, deletedAt: Date? = nil) -> Entry {
        entry(.diaper(DiaperChange(at: utc(2026, 3, 10, 9, minute), contents: .wet)), by: member, baby: baby, deletedAt: deletedAt)
    }

    @Test("Two Members logging the same Diaper change within 5 minutes are both flagged")
    func sameEventTwice() {
        let mums = diaper(at: 0, by: mum)
        let dads = diaper(at: 4, by: dad)

        #expect(Entry.likelyDuplicates(among: [mums, dads]) == [mums.id, dads.id])
    }

    @Test("Entries more than 5 minutes apart are not duplicates")
    func tooFarApart() {
        #expect(Entry.likelyDuplicates(among: [diaper(at: 0, by: mum), diaper(at: 6, by: dad)]).isEmpty)
    }

    @Test("One Member logging twice in a row is not a duplicate")
    func sameMember() {
        #expect(Entry.likelyDuplicates(among: [diaper(at: 0, by: mum), diaper(at: 1, by: mum)]).isEmpty)
    }

    @Test("Entries of different kinds are not duplicates")
    func differentKinds() {
        let sleep = entry(.sleep(Sleep(start: nine)), by: dad)

        #expect(Entry.likelyDuplicates(among: [diaper(at: 0, by: mum), sleep]).isEmpty)
    }

    @Test("Entries for different Babies are not duplicates")
    func differentBabies() {
        let twin = diaper(at: 1, by: dad, baby: BabyID(rawValue: "wren"))

        #expect(Entry.likelyDuplicates(among: [diaper(at: 0, by: mum), twin]).isEmpty)
    }

    @Test("A weight and a height taken together are not duplicates, but two weights are")
    func measurements() {
        let weight = entry(.measurement(BabyMeasurement(at: nine, kind: .weight, value: 4.2)), by: mum)
        let height = entry(.measurement(BabyMeasurement(at: nine, kind: .height, value: 55)), by: dad)
        let again = entry(.measurement(BabyMeasurement(at: nine, kind: .weight, value: 4.25)), by: dad)

        #expect(Entry.likelyDuplicates(among: [weight, height]).isEmpty)
        #expect(Entry.likelyDuplicates(among: [weight, height, again]) == [weight.id, again.id])
    }

    @Test("Custom entries are duplicates only within one Custom category")
    func customCategories() {
        let tummy = CustomCategoryID(rawValue: "tummy-time")
        let medicine = CustomCategoryID(rawValue: "medicine")
        let mums = entry(.custom(CustomEntry(categoryID: tummy, timing: .moment(at: nine))), by: mum)
        let dads = entry(.custom(CustomEntry(categoryID: medicine, timing: .moment(at: nine))), by: dad)
        let dadsTummy = entry(.custom(CustomEntry(categoryID: tummy, timing: .moment(at: nine))), by: dad)

        #expect(Entry.likelyDuplicates(among: [mums, dads]).isEmpty)
        #expect(Entry.likelyDuplicates(among: [mums, dads, dadsTummy]) == [mums.id, dadsTummy.id])
    }

    @Test("An Entry in Trash is not flagged and flags nothing, so deleting one copy clears the mark")
    func deletedCopy() {
        let kept = diaper(at: 0, by: mum)
        let deleted = diaper(at: 1, by: dad, deletedAt: nine)

        #expect(Entry.likelyDuplicates(among: [kept, deleted]).isEmpty)
    }
}
