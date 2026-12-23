import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Diaper changes")
struct DiaperChangeTests {
    @Test("Logging a Diaper change records it now and credits the Member who logged it")
    func logDiaperChange() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()

        let logged = try phone.log.logDiaperChange(for: baby.id, contents: .both, notes: "blowout")

        let entry = try #require(try phone.log.entry(logged.id))
        #expect(entry.payload == .diaper(DiaperChange(at: utc(2026, 3, 10, 9), contents: .both)))
        #expect(entry.notes == "blowout")
        #expect(entry.babyID == baby.id)
        #expect(entry.loggedBy == mum)
        #expect(entry.lastEditedBy == mum)
        #expect(entry.createdAt == utc(2026, 3, 10, 9))
        #expect(!entry.isImported)
    }

    @Test("A new Diaper change starts Wet before the Family sets a default or this Baby has one")
    func newDiaperChangeStartsWet() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()

        #expect(try phone.log.newDiaperChange(for: baby.id) == DiaperChange(at: utc(2026, 3, 10, 9), contents: .wet))
    }

    @Test("A new Diaper change starts like this Baby's last one, and twins keep their own")
    func newDiaperChangeFollowsLastOne() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try phone.addBaby("Robin")
        let wren = try phone.addBaby("Wren")
        try phone.log.logDiaperChange(for: robin.id, contents: .dirty, at: utc(2026, 3, 10, 8))
        try phone.log.logDiaperChange(for: robin.id, contents: .both, at: utc(2026, 3, 10, 6))
        try phone.log.logDiaperChange(for: wren.id, contents: .both, at: utc(2026, 3, 10, 7))

        #expect(try phone.log.newDiaperChange(for: robin.id).contents == .dirty)
        #expect(try phone.log.newDiaperChange(for: wren.id).contents == .both)
    }

    @Test("A new Diaper change starts with the Family default over this Baby's last one")
    func newDiaperChangeFamilyDefault() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        try phone.log.logDiaperChange(for: baby.id, contents: .dirty)

        try phone.log.updateFamily(phone.family.id) { $0.settings.diaperContentsDefault = .both }

        #expect(try phone.log.newDiaperChange(for: baby.id).contents == .both)
    }

    @Test("A Diaper change can be logged for an earlier time")
    func logDiaperChangeInThePast() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()

        let entry = try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 7, 30))

        #expect(entry.startedAt == utc(2026, 3, 10, 7, 30))
        #expect(entry.createdAt == utc(2026, 3, 10, 9))
    }

    @Test("Editing a Diaper change keeps who logged it and records who edited it last")
    func editDiaperChange() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let logged = try phone.log.logDiaperChange(for: baby.id, contents: .wet)

        phone.log.currentMemberID = dad
        try phone.log.updateEntry(logged.id) {
            $0.payload = .diaper(DiaperChange(at: utc(2026, 3, 10, 8, 45), contents: .dirty))
            $0.notes = "after the nap"
        }

        let entry = try #require(try phone.log.entry(logged.id))
        #expect(entry.payload == .diaper(DiaperChange(at: utc(2026, 3, 10, 8, 45), contents: .dirty)))
        #expect(entry.notes == "after the nap")
        #expect(entry.loggedBy == mum)
        #expect(entry.lastEditedBy == dad)
    }

    @Test("Saving a Diaper change without changing it leaves the last editor alone")
    func savingWithoutChanges() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let logged = try phone.log.logDiaperChange(for: baby.id, contents: .wet)

        phone.log.currentMemberID = dad
        let saved = try phone.log.updateEntry(logged.id) { $0.notes = "" }

        #expect(saved.lastEditedBy == mum)
    }

    @Test("A Diaper change cannot be logged for a Baby that does not exist")
    func logForUnknownBaby() throws {
        let phone = try Phone()
        let unknown = BabyID()

        #expect(throws: StoreError.notFound(.baby, id: unknown.rawValue)) {
            try phone.log.logDiaperChange(for: unknown, contents: .wet)
        }
    }

    @Test("An Entry that does not exist cannot be edited")
    func editUnknownEntry() throws {
        let phone = try Phone()
        let unknown = EntryID()

        #expect(throws: StoreError.notFound(.entry, id: unknown.rawValue)) {
            try phone.log.updateEntry(unknown) { $0.notes = "x" }
        }
    }

    @Test("Operations in a transaction that throws leave nothing behind")
    func transactionRollsBack() throws {
        struct Interrupted: Error {}
        let phone = try Phone()
        let baby = try phone.addBaby()

        #expect(throws: Interrupted.self) {
            try phone.log.transaction {
                try phone.log.logDiaperChange(for: baby.id, contents: .wet)
                throw Interrupted()
            }
        }

        #expect(try phone.log.entries(for: baby.id).isEmpty)
    }
}
