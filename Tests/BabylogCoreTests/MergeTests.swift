import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Later edit wins")
struct MergeTests {
    struct Pair {
        let mums: Phone
        let dads: Phone
        let baby: Baby
        let entry: Entry

        @MainActor
        init() throws {
            mums = try Phone(now: utc(2026, 3, 10, 9), member: mum)
            baby = try mums.addBaby("Robin")
            entry = try mums.log.logDiaperChange(for: baby.id, contents: .wet)

            let clock = FakeClock(now: utc(2026, 3, 10, 9))
            let log = BabyLog(container: try BabyLog.inMemoryContainer(), clock: clock, currentMemberID: dad)
            try log.apply(remote: try mums.log.records(in: mums.family.id))
            dads = try Phone(clock: clock, log: log)
        }

        @MainActor
        func sync() throws {
            let fromMum = try mums.log.records(in: mums.family.id)
            let fromDad = try dads.log.records(in: mums.family.id)
            try dads.log.apply(remote: fromMum)
            try mums.log.apply(remote: fromDad)
        }
    }

    @Test("A change in Edit history reaches the other phone once, and syncing back adds none")
    func editHistorySyncs() throws {
        let pair = try Pair()
        pair.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try pair.mums.log.updateEntry(pair.entry.id) { $0.notes = "blowout" }

        try pair.sync()
        try pair.sync()

        let history = try pair.mums.log.editHistory(for: pair.entry.id)
        #expect(history.count == 1)
        #expect(try pair.dads.log.editHistory(for: pair.entry.id) == history)
        #expect(try pair.dads.log.entry(pair.entry.id)?.notes == "blowout")
    }

    @Test("A role picked before someone joins reaches their phone, and they join with it")
    func pendingRoleSyncs() throws {
        let pair = try Pair()
        let family = pair.mums.family.id
        try pair.mums.log.setPendingRole(.caregiver, for: "dad-participant", in: family)
        try pair.sync()

        let joined = try pair.dads.log.joinFamily(family, displayName: "Dad", participantKeys: ["dad-participant"])
        try pair.sync()

        #expect(joined.role == .caregiver)
        #expect(try pair.mums.log.member(dad, in: family)?.role == .caregiver)
        #expect(try pair.dads.log.pendingRoles(in: family) == ["dad-participant": .caregiver])
    }

    @Test("A role change on one phone reaches the other")
    func roleChangeSyncs() throws {
        let pair = try Pair()
        let family = pair.mums.family.id
        try pair.dads.log.joinFamily(family, displayName: "Dad")
        try pair.sync()
        #expect(throws: PermissionError.parentOnly) { try pair.dads.log.updateBaby(pair.baby.id) { $0.name = "Robbie" } }

        pair.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try pair.mums.log.setMemberRole(.parent, for: dad, in: family)
        try pair.sync()

        #expect(try pair.dads.log.permissions(in: family).isParent)
        try pair.dads.log.updateBaby(pair.baby.id) { $0.name = "Robbie" }
    }

    @Test("When two Parents change a Member's role, the later change wins on both phones", arguments: [true, false])
    func laterRoleWins(mumSyncsFirst: Bool) throws {
        let pair = try Pair()
        let family = pair.mums.family.id
        let gran = MemberID(rawValue: "gran")
        try pair.mums.log.setPendingRole(.parent, for: dad.rawValue, in: family)
        try pair.mums.log.saveMember(Member(id: gran, familyID: family, displayName: "Gran", role: .caregiver))
        try pair.sync()
        try pair.dads.log.joinFamily(family, displayName: "Dad")
        try pair.sync()

        pair.dads.clock.set(utc(2026, 3, 10, 9, 5))
        try pair.dads.log.setMemberRole(.parent, for: gran, in: family)
        pair.mums.clock.set(utc(2026, 3, 10, 9, 6))
        try pair.mums.log.setMemberRole(.parent, for: gran, in: family)
        pair.mums.clock.set(utc(2026, 3, 10, 9, 7))
        try pair.mums.log.setMemberRole(.caregiver, for: gran, in: family)
        if mumSyncsFirst {
            try pair.dads.log.apply(remote: try pair.mums.log.records(in: family))
            try pair.mums.log.apply(remote: try pair.dads.log.records(in: family))
        } else {
            try pair.sync()
        }

        #expect(try pair.mums.log.role(of: gran, in: family) == .caregiver)
        #expect(try pair.dads.log.role(of: gran, in: family) == .caregiver)
    }

    @Test("A Member record from before roles reads as a Parent")
    func memberWithoutRoleIsParent() throws {
        let pair = try Pair()
        let family = pair.mums.family.id
        let ref = RecordRef(familyID: family, type: .member, id: "grandad")
        let old = FieldRecord(ref: ref, fields: [.displayName: .string("Grandad")], fieldModifiedAt: [.displayName: utc(2026, 1, 1)])

        try pair.dads.log.apply(remote: [old])

        #expect(try pair.dads.log.member(MemberID(rawValue: "grandad"), in: family)?.role == .parent)
    }

    @Test("A phone that receives a Family shows the same Family, Baby, and Entries")
    func receivingAFamily() throws {
        let pair = try Pair()

        #expect(pair.dads.family == pair.mums.family)
        #expect(try pair.dads.log.babies(in: pair.dads.family.id) == [pair.baby])
        #expect(try pair.dads.log.entries(for: pair.baby.id) == [pair.entry])
    }

    @Test("A Baby's avatar switches as a whole: the later of a photo and an emoji wins, and so does a later removal")
    func avatarSwitchesAsAWhole() throws {
        let pair = try Pair()
        let photo = BabyAvatar.photo(Data([0xFF, 0xD8, 0xFF]))
        pair.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try pair.mums.log.updateBaby(pair.baby.id) { $0.avatar = photo }
        pair.dads.clock.set(utc(2026, 3, 10, 9, 6))
        try pair.dads.log.updateBaby(pair.baby.id) {
            $0.avatar = .emoji("🐣")
            $0.name = "Robin Lee"
        }

        try pair.sync()

        #expect(try pair.mums.log.baby(pair.baby.id)?.avatar == .emoji("🐣"))
        #expect(try pair.mums.log.baby(pair.baby.id) == pair.dads.log.baby(pair.baby.id))

        pair.mums.clock.set(utc(2026, 3, 10, 9, 8))
        try pair.mums.log.updateBaby(pair.baby.id) { $0.avatar = nil }
        pair.dads.clock.set(utc(2026, 3, 10, 9, 7))
        try pair.dads.log.updateBaby(pair.baby.id) { $0.avatar = photo }

        try pair.sync()

        #expect(try pair.dads.log.baby(pair.baby.id)?.avatar == nil)
        #expect(try pair.dads.log.baby(pair.baby.id)?.name == "Robin Lee")
        #expect(try pair.mums.log.baby(pair.baby.id) == pair.dads.log.baby(pair.baby.id))
    }

    @Test("Edits to different fields of one Entry on two phones both survive")
    func concurrentEditsToDifferentFields() throws {
        let pair = try Pair()
        pair.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try pair.mums.log.updateEntry(pair.entry.id) { $0.notes = "rash" }
        pair.dads.clock.set(utc(2026, 3, 10, 9, 6))
        try pair.dads.log.updateEntry(pair.entry.id) { $0.payload = .diaper(DiaperChange(at: utc(2026, 3, 10, 9), contents: .both)) }

        try pair.sync()

        let onMums = try #require(try pair.mums.log.entry(pair.entry.id))
        #expect(onMums.notes == "rash")
        #expect(onMums.payload == .diaper(DiaperChange(at: utc(2026, 3, 10, 9), contents: .both)))
        #expect(onMums.lastEditedBy == dad)
        #expect(try pair.dads.log.entry(pair.entry.id) == onMums)
    }

    @Test("When two phones edit the same field, the later edit wins on both, whichever syncs first", arguments: [true, false])
    func laterEditWins(mumSyncsFirst: Bool) throws {
        let pair = try Pair()
        pair.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try pair.mums.log.updateEntry(pair.entry.id) { $0.notes = "earlier" }
        pair.dads.clock.set(utc(2026, 3, 10, 9, 6))
        try pair.dads.log.updateEntry(pair.entry.id) { $0.notes = "later" }

        let fromMum = try pair.mums.log.records(in: pair.mums.family.id)
        let fromDad = try pair.dads.log.records(in: pair.mums.family.id)
        if mumSyncsFirst {
            try pair.dads.log.apply(remote: fromMum)
            try pair.mums.log.apply(remote: fromDad)
        } else {
            try pair.mums.log.apply(remote: fromDad)
            try pair.dads.log.apply(remote: fromMum)
        }

        #expect(try pair.mums.log.entry(pair.entry.id)?.notes == "later")
        #expect(try pair.dads.log.entry(pair.entry.id)?.notes == "later")
    }

    @Test("Two edits at the same instant settle on the same value on both phones")
    func tiesConverge() throws {
        let pair = try Pair()
        pair.mums.clock.set(utc(2026, 3, 10, 9, 5))
        pair.dads.clock.set(utc(2026, 3, 10, 9, 5))
        try pair.mums.log.updateEntry(pair.entry.id) { $0.notes = "apple" }
        try pair.dads.log.updateEntry(pair.entry.id) { $0.notes = "banana" }

        try pair.sync()

        let onMums = try #require(try pair.mums.log.entry(pair.entry.id))
        #expect(onMums.notes == "banana")
        #expect(try pair.dads.log.entry(pair.entry.id) == onMums)
    }

    @Test("Edits to a Baby's name and due date on two phones both survive")
    func babyEditsMerge() throws {
        let pair = try Pair()
        pair.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try pair.mums.log.updateBaby(pair.baby.id) { $0.name = "Robyn" }
        pair.dads.clock.set(utc(2026, 3, 10, 9, 6))
        try pair.dads.log.updateBaby(pair.baby.id) { $0.dueDate = utc(2026, 2, 14) }

        try pair.sync()

        let onMums = try #require(try pair.mums.log.baby(pair.baby.id))
        #expect(onMums.name == "Robyn")
        #expect(onMums.dueDate == utc(2026, 2, 14))
        #expect(try pair.dads.log.baby(pair.baby.id) == onMums)
    }

    @Test("An older copy of a record arriving late changes nothing")
    func staleRemoteIsIgnored() throws {
        let pair = try Pair()
        let stale = try pair.mums.log.records(in: pair.mums.family.id)
        pair.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try pair.mums.log.updateEntry(pair.entry.id) { $0.notes = "rash" }

        try pair.mums.log.apply(remote: stale)

        #expect(try pair.mums.log.entry(pair.entry.id)?.notes == "rash")
    }

    @Test("An edit stamps only the fields it changed")
    func editStampsChangedFields() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let entry = try phone.log.logDiaperChange(for: baby.id, contents: .wet)
        let ref = RecordRef(familyID: phone.family.id, type: .entry, id: entry.id.rawValue)

        phone.clock.set(utc(2026, 3, 10, 9, 5))
        try phone.log.updateEntry(entry.id) { $0.notes = "rash" }

        let stamps = try #require(try phone.log.record(for: ref)).fieldModifiedAt
        #expect(stamps[.notes] == utc(2026, 3, 10, 9, 5))
        #expect(stamps[.diaperContents] == utc(2026, 3, 10, 9))
        #expect(stamps[.startedAt] == utc(2026, 3, 10, 9))
        #expect(stamps[.babyID] == utc(2026, 3, 10, 9))
    }

    @Test("An Entry of a kind from a newer babylog is kept whole and passed on, but not listed")
    func unknownKindIsPreserved() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let ref = RecordRef(familyID: phone.family.id, type: .entry, id: "from-the-future")
        var newer = FieldRecord(ref: ref)
        newer.set(
            [
                .babyID: .string(baby.id.rawValue),
                .kind: .string("solids"),
                .startedAt: .date(phone.log.now),
                "food": .string("banana"),
            ],
            at: phone.log.now
        )

        try phone.log.apply(remote: [newer])

        #expect(try phone.log.record(for: ref) == newer)
        #expect(try phone.log.records(in: phone.family.id).contains(newer))
        #expect(try phone.log.recentDays(for: baby.id, calendar: .utc).isEmpty)
    }

    @Test("A field from a newer babylog survives an edit made here")
    func unknownFieldSurvivesLocalEdit() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let ref = RecordRef(familyID: phone.family.id, type: .baby, id: baby.id.rawValue)
        var newer = try #require(try phone.log.record(for: ref))
        newer.set(["photo": .string("robin.heic")], at: phone.log.now)
        try phone.log.apply(remote: [newer])

        try phone.log.updateBaby(baby.id) { $0.name = "Robyn" }

        let stored = try #require(try phone.log.record(for: ref))
        #expect(stored.fields["photo"] == .string("robin.heic"))
        #expect(stored.fields[.name] == .string("Robyn"))
    }

    @Test("A record removed on another phone is removed here")
    func remoteRemoval() throws {
        let pair = try Pair()
        let ref = RecordRef(familyID: pair.mums.family.id, type: .entry, id: pair.entry.id.rawValue)

        try pair.dads.log.apply(remote: [], removing: [ref])

        #expect(try pair.dads.log.entry(pair.entry.id) == nil)
    }
}

@MainActor
@Suite("Change stream")
struct ChangeStreamTests {
    @Test("Logging an Entry announces one local change naming it")
    func localChange() async throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        var changes = phone.log.changes().makeAsyncIterator()

        let entry = try phone.log.logDiaperChange(for: baby.id, contents: .wet)

        let ref = RecordRef(familyID: phone.family.id, type: .entry, id: entry.id.rawValue)
        #expect(await changes.next() == StoreChange(saved: [ref], origin: .local))
    }

    @Test("A transaction announces everything it saved as one change")
    func transactionChange() async throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        var changes = phone.log.changes().makeAsyncIterator()

        let entries = try phone.log.transaction {
            [
                try phone.log.logDiaperChange(for: baby.id, contents: .wet),
                try phone.log.logDiaperChange(for: baby.id, contents: .dirty),
            ]
        }

        let refs = Set(entries.map { RecordRef(familyID: phone.family.id, type: .entry, id: $0.id.rawValue) })
        #expect(await changes.next() == StoreChange(saved: refs, origin: .local))
    }

    @Test("Records applied from another phone are announced as remote, and purged records as removed")
    func remoteAndPurgeChanges() async throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let entry = try phone.log.logDiaperChange(for: baby.id, contents: .wet)
        let ref = RecordRef(familyID: phone.family.id, type: .entry, id: entry.id.rawValue)
        var edited = try #require(try phone.log.record(for: ref))
        edited.set([.notes: .string("from dad")], at: phone.log.now.addingTimeInterval(60))
        var changes = phone.log.changes().makeAsyncIterator()

        try phone.log.apply(remote: [edited])
        try phone.log.apply(remote: [edited])
        try phone.log.purge([ref])

        #expect(await changes.next() == StoreChange(saved: [ref], origin: .remote))
        #expect(await changes.next() == StoreChange(removed: [ref], origin: .local))
    }
}
