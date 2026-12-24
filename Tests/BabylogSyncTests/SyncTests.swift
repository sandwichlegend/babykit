import BabylogCore
import BabylogSync
import BabylogTestSupport
import Foundation
import Testing

@MainActor
@Suite("Two phones sync through iCloud")
struct TwoPhoneSyncTests {
    @Test("A Family started on one phone shows up whole on the other")
    func familyArrives() throws {
        let home = try Household()

        #expect(try home.dads.log.families() == home.mums.log.families())
        #expect(try home.dads.log.babies(in: home.dads.family.id) == [home.baby])
        #expect(try home.dads.log.entries(for: home.baby.id) == [home.entry])
        #expect(try home.dads.records() == home.mums.records())
    }

    @Test("An Entry logged on one phone appears on the other")
    func entryArrives() throws {
        let home = try Household()

        let sleep = try home.dads.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 8))), for: home.baby.id)
        try home.settle()

        #expect(try home.mums.log.entry(sleep.id) == sleep)
        #expect(sleep.loggedBy == dad)
    }

    @Test("Edits to different fields of one Entry on two phones both survive on both")
    func concurrentEditsToDifferentFields() throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.updateEntry(home.entry.id) { $0.notes = "rash" }
        home.dads.clock.set(utc(2026, 3, 10, 9, 6))
        try home.dads.log.updateEntry(home.entry.id) { $0.payload = .diaper(DiaperChange(at: utc(2026, 3, 10, 9), contents: .both)) }

        try home.settle()

        let onMums = try #require(try home.mums.log.entry(home.entry.id))
        #expect(onMums.notes == "rash")
        #expect(onMums.payload == .diaper(DiaperChange(at: utc(2026, 3, 10, 9), contents: .both)))
        #expect(onMums.loggedBy == mum)
        #expect(onMums.lastEditedBy == dad)
        #expect(try home.dads.log.entry(home.entry.id) == onMums)
    }

    @Test("When two phones edit the same field, the later edit wins on both, whichever syncs first", arguments: [true, false])
    func laterEditWins(mumSyncsFirst: Bool) throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.updateEntry(home.entry.id) { $0.notes = "earlier" }
        home.dads.clock.set(utc(2026, 3, 10, 9, 6))
        try home.dads.log.updateEntry(home.entry.id) { $0.notes = "later" }

        let (first, second) = mumSyncsFirst ? (home.mums, home.dads) : (home.dads, home.mums)
        try first.sync(with: home.cloud)
        try second.sync(with: home.cloud)
        try first.sync(with: home.cloud)

        #expect(try home.mums.log.entry(home.entry.id)?.notes == "later")
        #expect(try home.dads.log.entry(home.entry.id)?.notes == "later")
        #expect(home.cloud.record(try home.entryRef)?.fields[.notes] == .string("later"))
    }

    @Test("Two edits at the same instant settle on the same value on both phones")
    func tiesConverge() throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        home.dads.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.updateEntry(home.entry.id) { $0.notes = "apple" }
        try home.dads.log.updateEntry(home.entry.id) { $0.notes = "banana" }

        try home.settle()

        #expect(try home.mums.log.entry(home.entry.id)?.notes == "banana")
        #expect(try home.dads.records() == home.mums.records())
    }

    @Test("A delete on one phone racing an edit on the other leaves the Entry in Trash with the edit kept", arguments: [true, false])
    func deleteRacesEdit(deleteSyncsFirst: Bool) throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.updateEntry(home.entry.id) { $0.deletedAt = utc(2026, 3, 10, 9, 5) }
        home.dads.clock.set(utc(2026, 3, 10, 9, 6))
        try home.dads.log.updateEntry(home.entry.id) { $0.notes = "rash" }

        let (first, second) = deleteSyncsFirst ? (home.mums, home.dads) : (home.dads, home.mums)
        try first.sync(with: home.cloud)
        try second.sync(with: home.cloud)
        try first.sync(with: home.cloud)

        let onMums = try #require(try home.mums.log.entry(home.entry.id))
        #expect(onMums.deletedAt == utc(2026, 3, 10, 9, 5))
        #expect(onMums.notes == "rash")
        #expect(try home.dads.log.entry(home.entry.id) == onMums)
        #expect(try home.dads.log.entries(for: home.baby.id).isEmpty)
    }

    @Test("A delete after an edit on the other phone keeps the editor credited on both", arguments: [true, false])
    func deleteAfterEditKeepsEditor(deleteSyncsFirst: Bool) throws {
        let home = try Household()
        home.dads.clock.set(utc(2026, 3, 10, 9, 5))
        try home.dads.log.updateEntry(home.entry.id) { $0.notes = "rash" }
        home.mums.clock.set(utc(2026, 3, 10, 9, 6))
        try home.mums.log.deleteEntry(home.entry.id)

        let (first, second) = deleteSyncsFirst ? (home.mums, home.dads) : (home.dads, home.mums)
        try first.sync(with: home.cloud)
        try second.sync(with: home.cloud)
        try first.sync(with: home.cloud)

        let onMums = try #require(try home.mums.log.entry(home.entry.id))
        #expect(onMums.notes == "rash")
        #expect(onMums.lastEditedBy == dad)
        #expect(try home.dads.log.entry(home.entry.id) == onMums)
    }

    @Test("Restoring an Entry after another phone deleted it brings it back on both")
    func restoreAfterDelete() throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.updateEntry(home.entry.id) { $0.deletedAt = utc(2026, 3, 10, 9, 5) }
        try home.settle()

        home.dads.clock.set(utc(2026, 3, 10, 9, 7))
        try home.dads.log.updateEntry(home.entry.id) { $0.deletedAt = nil }
        try home.settle()

        #expect(try home.mums.log.entries(for: home.baby.id).map(\.id) == [home.entry.id])
        #expect(home.cloud.record(try home.entryRef)?.fields[.deletedAt] == .null)
    }

    @Test("A detail removed on one phone is removed on the other")
    func clearedFieldSyncs() throws {
        let home = try Household()
        try home.mums.log.updateBaby(home.baby.id) { $0.dueDate = utc(2026, 1, 20) }
        try home.settle()
        #expect(try home.dads.log.baby(home.baby.id)?.dueDate == utc(2026, 1, 20))

        home.dads.clock.advance(by: .seconds(60))
        try home.dads.log.updateBaby(home.baby.id) { $0.dueDate = nil }
        try home.settle()

        #expect(try #require(try home.mums.log.baby(home.baby.id)).dueDate == nil)
    }

    @Test(
        "Both phones and iCloud end up identical whatever order the phones sync in",
        arguments: [
            ["mum", "dad", "mum", "dad"],
            ["dad", "mum", "dad", "mum"],
            ["mum", "mum", "dad", "dad", "mum"],
            ["dad", "dad", "mum", "mum", "dad"],
            ["dad", "mum", "mum", "dad", "dad", "mum"],
        ]
    )
    func convergence(order: [String]) throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        home.dads.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.updateEntry(home.entry.id) { $0.notes = "apple" }
        try home.dads.log.updateEntry(home.entry.id) { $0.notes = "banana" }
        try home.mums.log.updateBaby(home.baby.id) { $0.name = "Robyn" }
        try home.dads.log.updateBaby(home.baby.id) { $0.dueDate = utc(2026, 1, 20) }
        let bottle = try home.mums.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 9, 5))), for: home.baby.id)
        try home.dads.log.updateEntry(home.entry.id) { $0.deletedAt = utc(2026, 3, 10, 9, 5) }
        home.dads.clock.set(utc(2026, 3, 10, 9, 6))
        try home.dads.log.saveMember(Member(id: dad, familyID: try home.dads.family.id, displayName: "Dad"))

        for name in order {
            try (name == "mum" ? home.mums : home.dads).sync(with: home.cloud)
        }

        let onMums = try home.mums.records()
        #expect(try home.dads.records() == onMums)
        #expect(home.cloud.allRecords == onMums)
        #expect(try home.mums.log.baby(home.baby.id)?.name == "Robyn")
        #expect(try home.mums.log.baby(home.baby.id)?.dueDate == utc(2026, 1, 20))
        #expect(try home.mums.log.entry(home.entry.id)?.notes == "banana")
        #expect(try home.mums.log.entry(home.entry.id)?.deletedAt == utc(2026, 3, 10, 9, 5))
        #expect(try home.dads.log.entry(bottle.id) == bottle)
        #expect(try home.mums.log.member(dad, in: home.mums.family.id)?.displayName == "Dad")
    }

    @Test("An Entry removed for good is not brought back by a copy of it arriving before the delete is sent")
    func purgeOutlastsIncomingCopy() throws {
        let home = try Household()
        home.dads.clock.advance(by: .seconds(60))
        try home.dads.log.updateEntry(home.entry.id) { $0.notes = "rash" }
        try home.dads.sync(with: home.cloud)
        try home.mums.log.purge([try home.entryRef])

        try home.mums.pull(from: home.cloud)
        #expect(try home.mums.log.entry(home.entry.id) == nil)
        try home.settle()

        #expect(try home.dads.log.entry(home.entry.id) == nil)
        #expect(home.cloud.record(try home.entryRef) == nil)
    }

    @Test("An Entry removed for good on one phone is removed on the other")
    func purgeSyncs() throws {
        let home = try Household()

        try home.mums.log.purge([try home.entryRef])
        try home.settle()

        #expect(try home.dads.log.entry(home.entry.id) == nil)
        #expect(home.cloud.record(try home.entryRef) == nil)
    }

    @Test("An edit to an Entry another phone already removed for good does not bring it back")
    func editAfterPurge() throws {
        let home = try Household()
        try home.mums.log.purge([try home.entryRef])
        try home.mums.sync(with: home.cloud)
        home.dads.clock.advance(by: .seconds(60))
        try home.dads.log.updateEntry(home.entry.id) { $0.notes = "rash" }

        try home.dads.push(to: home.cloud)
        try home.settle()

        #expect(try home.dads.log.entry(home.entry.id) == nil)
        #expect(try home.mums.log.entry(home.entry.id) == nil)
        #expect(home.cloud.record(try home.entryRef) == nil)
    }

    @Test("The Member who edited an Entry last is credited on both phones, even when they also edited it before")
    func lastEditorAfterRepeatEdit() throws {
        let home = try Household()
        home.dads.clock.set(utc(2026, 3, 10, 9, 10))
        try home.dads.log.updateEntry(home.entry.id) { $0.notes = "x" }
        try home.settle()

        home.mums.clock.set(utc(2026, 3, 10, 9, 20))
        try home.mums.log.updateEntry(home.entry.id) { $0.notes = "rash" }
        home.dads.clock.set(utc(2026, 3, 10, 9, 25))
        try home.dads.log.updateEntry(home.entry.id) { $0.payload = .diaper(DiaperChange(at: utc(2026, 3, 10, 9), contents: .both)) }
        try home.settle()

        #expect(try home.mums.log.entry(home.entry.id)?.lastEditedBy == dad)
        #expect(try home.dads.log.entry(home.entry.id)?.lastEditedBy == dad)
        #expect(try home.dads.records() == home.mums.records())
    }

    @Test("Ending a Breastfeed on one phone while the other switches Side leaves one valid ended feed on both")
    func endRacesSideSwitch() throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 9))
        home.dads.clock.set(utc(2026, 3, 10, 9))
        guard case .started(let feed) = try home.mums.log.startBreastfeed(for: home.baby.id, on: .left) else {
            Issue.record("no start")
            return
        }
        try home.settle()

        home.mums.clock.set(utc(2026, 3, 10, 9, 10))
        try home.mums.log.perform(.end, on: feed.id)
        home.dads.clock.set(utc(2026, 3, 10, 9, 11))
        try home.dads.log.perform(.switchSide, on: feed.id)
        try home.settle()

        let onMums = try #require(try home.mums.log.entry(feed.id))
        #expect(onMums.payload == .breastfeed(Breastfeed(
            sides: [Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 11))],
            endedAt: utc(2026, 3, 10, 9, 11)
        )))
        #expect(try home.dads.log.entry(feed.id) == onMums)
        #expect(try home.dads.records() == home.mums.records())
        #expect(try home.mums.log.runningEntries(for: home.baby.id).isEmpty)
        #expect(try home.dads.log.nextSide(for: home.baby.id) == .right)

        home.mums.clock.set(utc(2026, 3, 10, 15))
        let corrected = try home.mums.log.updateEntry(feed.id) { entry in
            guard case .breastfeed(let breastfeed) = entry.payload, var timer = breastfeed.timing.timer else { return }
            timer.sides[0].start = utc(2026, 3, 10, 8, 59)
            entry.payload = .breastfeed(Breastfeed(.timed(timer)))
        }
        #expect(corrected.payload.startedAt == utc(2026, 3, 10, 8, 59))
        try home.settle()
        #expect(try home.mums.log.entry(feed.id)?.payload == corrected.payload)
        #expect(try home.dads.log.entry(feed.id)?.payload == corrected.payload)
    }

    @Test("A Moment logged on one phone, given times on the other, and made a Moment again syncs to both")
    func momentSwitchesSync() throws {
        let home = try Household()
        home.dads.clock.set(utc(2026, 3, 10, 21))
        home.mums.clock.set(utc(2026, 3, 10, 21))
        let moment = Breastfeed(.moment(at: utc(2026, 3, 10, 20, 30), sides: [.left, .right]))
        let feed = try home.dads.log.log(.breastfeed(moment), for: home.baby.id)
        try home.settle()
        #expect(try home.mums.log.entry(feed.id)?.payload == .breastfeed(moment))

        let timed = Breastfeed(moment.timing.timed(sideLength: 600, now: utc(2026, 3, 10, 21)))
        home.mums.clock.set(utc(2026, 3, 10, 21, 1))
        try home.mums.log.updateEntry(feed.id) { $0.payload = .breastfeed(timed) }
        try home.settle()
        #expect(try home.dads.log.entry(feed.id)?.payload == .breastfeed(timed))

        home.dads.clock.set(utc(2026, 3, 10, 21, 2))
        try home.dads.log.updateEntry(feed.id) { $0.payload = .breastfeed(Breastfeed(timed.timing.asMoment)) }
        try home.settle()
        #expect(try home.mums.log.entry(feed.id)?.payload == .breastfeed(moment))
        #expect(try home.dads.records() == home.mums.records())
    }

    @Test("Making a Breastfeed a Moment on one phone while the other edits its Sides later keeps the later timed edit on both")
    func momentRacesSideEdit() throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 9, 30))
        home.dads.clock.set(utc(2026, 3, 10, 9, 30))
        let feed = try home.mums.log.log(.breastfeed(Breastfeed(
            sides: [Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 10))],
            endedAt: utc(2026, 3, 10, 9, 10)
        )), for: home.baby.id)
        try home.settle()

        home.mums.clock.set(utc(2026, 3, 10, 9, 40))
        try home.mums.log.updateEntry(feed.id) { entry in
            guard case .breastfeed(let breastfeed) = entry.payload else { return }
            entry.payload = .breastfeed(Breastfeed(breastfeed.timing.asMoment))
        }
        home.dads.clock.set(utc(2026, 3, 10, 9, 41))
        let edited = Breastfeed(
            sides: [Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 10)), Side(breast: .right, start: utc(2026, 3, 10, 9, 10), end: utc(2026, 3, 10, 9, 20))],
            endedAt: utc(2026, 3, 10, 9, 20)
        )
        try home.dads.log.updateEntry(feed.id) { $0.payload = .breastfeed(edited) }
        try home.settle()

        let onMums = try #require(try home.mums.log.entry(feed.id))
        #expect(onMums.payload == .breastfeed(edited))
        #expect(try home.dads.log.entry(feed.id) == onMums)
        #expect(try home.dads.records() == home.mums.records())
    }

    @Test("Ending a Pumping session on one phone while the other switches Side later reconciles cleanly on both")
    func endRacesLaterSwitch() throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 10, 9))
        home.dads.clock.set(utc(2026, 3, 10, 9))
        guard case .started(let session) = try home.mums.log.startPumping(for: home.baby.id, on: .left) else {
            Issue.record("no start")
            return
        }
        try home.settle()

        home.mums.clock.set(utc(2026, 3, 10, 9, 10))
        try home.mums.log.perform(.end, on: session.id)
        home.dads.clock.set(utc(2026, 3, 10, 9, 12))
        try home.dads.log.switchPumping(session.id, to: .right)
        try home.settle()

        let onDads = try #require(try home.dads.log.entry(session.id))
        #expect(onDads.payload == .pumping(PumpingSession(
            sides: [Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 12))],
            endedAt: utc(2026, 3, 10, 9, 12)
        )))
        #expect(try home.mums.log.entry(session.id) == onDads)
        #expect(try home.dads.records() == home.mums.records())
    }

    @Test("A field from a newer babylog survives an edit and a sync on an older phone")
    func newerFieldSurvivesOlderPhone() throws {
        let home = try Household()
        let ref = RecordRef(familyID: try home.mums.family.id, type: .baby, id: home.baby.id.rawValue)
        var newer = try #require(try home.mums.log.record(for: ref))
        newer.set(["photo": .string("robin.heic"), "encryptedAllergies": .string("peanuts")], at: home.mums.log.now)
        try home.mums.log.apply(remote: [newer])
        try home.mums.log.updateBaby(home.baby.id) { $0.sex = .male }
        try home.settle()

        home.dads.clock.advance(by: .seconds(60))
        try home.dads.log.updateBaby(home.baby.id) { $0.name = "Robyn" }
        try home.settle()

        let onMums = try #require(try home.mums.log.record(for: ref))
        #expect(onMums.fields["photo"] == .string("robin.heic"))
        #expect(onMums.fields["encryptedAllergies"] == .string("peanuts"))
        #expect(onMums.fields[.name] == .string("Robyn"))
    }
}

@MainActor
@Suite("Pending uploads")
struct PendingUploadTests {
    @Test("Entries logged while offline are sent once the phone is back online")
    func offlineEntriesSync() throws {
        let home = try Household()

        let first = try home.mums.log.logDiaperChange(for: home.baby.id, contents: .dirty)
        home.mums.clock.advance(by: .seconds(3600))
        let second = try home.mums.log.log(.sleep(Sleep(start: home.mums.log.now)), for: home.baby.id)
        try home.dads.sync(with: home.cloud)
        #expect(try home.dads.log.entry(first.id) == nil)

        try home.settle()

        #expect(try home.dads.log.entry(first.id) == first)
        #expect(try home.dads.log.entry(second.id) == second)
    }

    @Test("An Entry logged just before the app quit is still sent after it reopens")
    func unsentEntrySurvivesRelaunch() throws {
        let home = try Household()
        let entry = try home.mums.log.logDiaperChange(for: home.baby.id, contents: .dirty)

        try home.mums.relaunch()
        let plan = try home.mums.sync.reconcile()

        #expect(plan.saves == [RecordRef(familyID: try home.mums.family.id, type: .entry, id: entry.id.rawValue)])
        #expect(plan.deletes.isEmpty)
        #expect(plan.newFamilies.isEmpty)
    }

    @Test("An Entry removed for good while nothing was listening is deleted from iCloud after the app reopens")
    func unsentPurgeSurvivesRelaunch() throws {
        let home = try Household()
        try home.mums.log.purge([try home.entryRef])

        try home.mums.relaunch()

        #expect(try home.mums.sync.reconcile().deletes == [try home.entryRef])
    }

    @Test("A phone in step with iCloud has nothing to send, also after it reopens")
    func nothingPending() throws {
        let home = try Household()

        #expect(try home.mums.sync.reconcile().isEmpty)
        try home.mums.relaunch()
        #expect(try home.mums.sync.reconcile().isEmpty)
        #expect(try home.dads.sync.reconcile().isEmpty)
    }

    @Test("A change made here is planned for sending, and a change that came from iCloud is not")
    func planForChange() throws {
        let home = try Household()
        let ref = try home.entryRef

        let local = try home.mums.sync.plan(for: StoreChange(saved: [ref], origin: .local))
        let remote = try home.mums.sync.plan(for: StoreChange(saved: [ref], origin: .remote))
        let purged = try home.mums.sync.plan(for: StoreChange(removed: [ref], origin: .local))

        #expect(local.saves == [ref])
        #expect(remote.isEmpty)
        #expect(purged.deletes == [ref])
    }

    @Test("A Family with no Baby yet is not sent")
    func placeholderFamilyStaysHome() throws {
        let phone = try Device(member: mum)
        let cloud = FakeCloud()

        #expect(try phone.sync.reconcile().isEmpty)
        try phone.sync(with: cloud)

        #expect(cloud.allRecords.isEmpty)
        #expect(try phone.sync.home(of: phone.family.id) == nil)
    }

    @Test("Adding the first Baby sends the whole Family as one this account owns")
    func firstBabySendsFamily() throws {
        let phone = try Device(member: mum)
        let family = try phone.family.id
        let baby = try phone.log.addBaby(to: family, name: "Robin", birthDate: utc(2026, 1, 5), sex: .female)

        let plan = try phone.sync.plan(for: StoreChange(saved: [RecordRef(familyID: family, type: .baby, id: baby.id.rawValue)], origin: .local))

        #expect(plan.newFamilies == [family])
        #expect(Set(plan.saves) == [
            RecordRef(familyID: family, type: .family, id: family.rawValue),
            RecordRef(familyID: family, type: .member, id: mum.rawValue),
            RecordRef(familyID: family, type: .baby, id: baby.id.rawValue),
        ])
        #expect(phone.sync.home(of: family) == .owned)
    }

    @Test("The empty Family a new phone starts with goes away once the Family from iCloud arrives")
    func placeholderFamilyIsDropped() throws {
        let home = try Household()

        #expect(try home.dads.log.families() == home.mums.log.families())
        #expect(try home.dads.log.families().map(\.name) == ["My Family"])
        #expect(try home.dads.log.members(in: home.dads.family.id).map(\.id) == [mum])
    }

    @Test("A phone that already has a Baby keeps its own Family when another arrives")
    func usedFamilyIsKept() throws {
        let cloud = FakeCloud()
        let mums = try Device(member: mum)
        try mums.log.addBaby(to: try mums.family.id, name: "Robin", birthDate: utc(2026, 1, 5), sex: .female)
        try mums.sync(with: cloud)
        let dads = try Device(member: dad, now: utc(2026, 3, 10, 10))
        try dads.log.addBaby(to: try dads.family.id, name: "Wren", birthDate: utc(2026, 2, 1), sex: .male)

        try dads.sync(with: cloud)

        #expect(try dads.log.families().count == 2)
    }

    @Test("A Family claimed before it has a Baby is sent, so it can be shared")
    func claimedFamilyIsSent() throws {
        let phone = try Device(member: mum)
        let cloud = FakeCloud()

        phone.sync.claim(try phone.family.id)
        try phone.sync(with: cloud)

        #expect(cloud.allRecords == (try phone.records()))
        #expect(cloud.allRecords.count == 2)
    }

    @Test("A Member added under a default name takes the name they already chose on another phone")
    func defaultMemberYieldsToChosenName() throws {
        let home = try Household()
        let family = try home.mums.family.id
        try home.dads.log.saveMember(Member(id: dad, familyID: family, displayName: "Dad"))
        try home.dads.sync(with: home.cloud)
        let dadsOtherPhone = try Device(member: dad, now: utc(2026, 3, 11, 9))

        try dadsOtherPhone.sync.addDefaultMember(Member(id: dad, familyID: family, displayName: "Parent"))
        try dadsOtherPhone.sync(with: home.cloud)
        try home.settle()

        #expect(try dadsOtherPhone.log.member(dad, in: family)?.displayName == "Dad")
        #expect(try home.mums.log.member(dad, in: family)?.displayName == "Dad")
    }

    @Test("A Member added under a default name keeps it when they never chose another")
    func defaultMemberIsSent() throws {
        let home = try Household()
        let family = try home.mums.family.id

        try home.dads.sync.addDefaultMember(Member(id: dad, familyID: family, displayName: "Parent"))
        try home.settle()

        #expect(try home.mums.log.member(dad, in: family)?.displayName == "Parent")
    }

    @Test("Replacing the Family owner's default Parent name reaches the other phone and does not overwrite a real name")
    func replaceDefaultMemberNameSyncsOwnerName() throws {
        let home = try Household()
        let family = try home.mums.family.id
        #expect(try home.dads.log.member(mum, in: family)?.displayName == "Parent")

        let changed = try home.mums.sync.replaceDefaultMemberName(
            "Alex",
            for: mum,
            in: family,
            ifIn: ["Parent", "Caregiver"]
        )
        try home.settle()

        #expect(changed)
        #expect(try home.mums.log.member(mum, in: family)?.displayName == "Alex")
        #expect(try home.dads.log.member(mum, in: family)?.displayName == "Alex")

        let secondChange = try home.mums.sync.replaceDefaultMemberName(
            "Other",
            for: mum,
            in: family,
            ifIn: ["Parent", "Caregiver"]
        )
        #expect(!secondChange)
        #expect(try home.mums.log.member(mum, in: family)?.displayName == "Alex")
    }

    @Test("Replacing a default name on an offline phone does not overwrite a name already chosen on another phone")
    func replaceDefaultMemberNameYieldsToChosenName() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let mumsOtherPhone = try Device(member: mum, now: utc(2026, 3, 10, 9))
        try mumsOtherPhone.sync(with: home.cloud)
        #expect(try mumsOtherPhone.log.member(mum, in: family)?.displayName == "Parent")

        home.mums.clock.advance(by: .seconds(5 * 60))
        try home.mums.log.saveMember(Member(id: mum, familyID: family, displayName: "Mama"))
        try home.mums.sync(with: home.cloud)

        mumsOtherPhone.clock.advance(by: .seconds(10 * 60))
        let changed = try mumsOtherPhone.sync.replaceDefaultMemberName(
            "Alex",
            for: mum,
            in: family,
            ifIn: ["Parent", "Caregiver"]
        )
        #expect(changed)
        try mumsOtherPhone.sync(with: home.cloud)
        try home.settle()

        #expect(try mumsOtherPhone.log.member(mum, in: family)?.displayName == "Mama")
        #expect(try home.mums.log.member(mum, in: family)?.displayName == "Mama")
        #expect(try home.dads.log.member(mum, in: family)?.displayName == "Mama")
    }

    @Test("Replacing a joining Member's Caregiver placeholder at distantPast reaches the other phone and still yields to a chosen name")
    func replaceDefaultMemberNameFromDistantPast() throws {
        let home = try Household()
        let family = try home.mums.family.id
        try home.dads.sync.addDefaultMember(Member(id: dad, familyID: family, displayName: "Caregiver", role: .caregiver))
        try home.settle()
        #expect(try home.mums.log.member(dad, in: family)?.displayName == "Caregiver")

        let changed = try home.dads.sync.replaceDefaultMemberName(
            "Maren",
            for: dad,
            in: family,
            ifIn: ["Parent", "Caregiver"]
        )
        try home.settle()

        #expect(changed)
        #expect(try home.mums.log.member(dad, in: family)?.displayName == "Maren")
        #expect(try home.mums.log.member(dad, in: family)?.role == .caregiver)

        let dadsOtherPhone = try Device(member: dad, now: utc(2026, 3, 11, 9))
        try dadsOtherPhone.sync(with: home.cloud)
        try dadsOtherPhone.log.saveMember(Member(id: dad, familyID: family, displayName: "Mom"))
        try dadsOtherPhone.sync(with: home.cloud)
        try home.settle()

        #expect(try home.mums.log.member(dad, in: family)?.displayName == "Mom")
    }

    @Test("A Family that left this phone is not deleted record by record from iCloud")
    func removedFamilyLeavesCloudAlone() throws {
        let home = try Household()
        let family = try home.dads.family.id

        try home.dads.sync.removeFamily(family)
        try home.dads.push(to: home.cloud)

        #expect(try home.dads.log.families().isEmpty)
        #expect(home.cloud.allRecords == (try home.mums.records()))
    }

    @Test("After iCloud loses a Family's records, the phone sends them all again")
    func resendAfterReset() throws {
        let home = try Household()
        let family = try home.mums.family.id

        home.mums.sync.forgetRecords(in: family)

        #expect(Set(try home.mums.sync.reconcile().saves) == Set(try home.mums.log.records(in: family).map(\.ref)))
    }

    @Test("A record from a newer babylog that this version cannot read is reported and skipped")
    func unreadableRecord() throws {
        let home = try Household()
        let photo = CloudRecord(
            snapshot: RecordSnapshot(recordType: "Photo", recordName: "Photo.1", zoneName: try home.mums.family.id.rawValue, plainFields: [:], encryptedFields: [:]),
            systemFields: Data()
        )
        let before = try home.mums.records()

        let receipt = try home.mums.sync.receive([photo], from: .owned)

        #expect(receipt.unreadable == ["Photo.1"])
        #expect(try home.mums.records() == before)
    }

    @Test("A second edit survives a delayed upload confirmation and relaunch")
    func editDuringUploadSurvivesRelaunch() throws {
        let home = try Household()
        let ref = try home.entryRef

        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.updateEntry(home.entry.id) { $0.notes = "v1" }
        let outgoingV1 = try #require(try home.mums.sync.outgoing(ref))
        guard case .saved(let confirmedV1) = home.cloud.save(outgoingV1.snapshot, systemFields: outgoingV1.systemFields) else {
            Issue.record("Expected v1 save to succeed")
            return
        }

        home.mums.clock.set(utc(2026, 3, 10, 9, 6))
        try home.mums.log.updateEntry(home.entry.id) { $0.notes = "v2" }
        #expect(home.mums.sync.didSend(confirmedV1))

        try home.mums.relaunch()
        #expect(try home.mums.sync.reconcile().saves.contains(ref))
        try home.settle()
        #expect(try home.dads.log.entry(home.entry.id)?.notes == "v2")
        #expect(try home.mums.sync.reconcile().isEmpty)
    }

    @Test("A Custom category's icon and color sync, merge across phones, and clear when removed")
    func customCategoryStyleSyncs() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let bath = try home.mums.log.createCustomCategory(
            in: family, name: "Bath", mode: .timed, iconSymbol: "bathtub.fill", colorName: "blue"
        )
        try home.settle()

        #expect(try home.dads.log.customCategory(bath.id) == bath)

        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.updateCustomCategory(bath.id) { $0.iconSymbol = "drop.fill" }
        home.dads.clock.set(utc(2026, 3, 10, 9, 6))
        try home.dads.log.updateCustomCategory(bath.id) { $0.colorName = "teal" }
        try home.settle()

        for phone in [home.mums, home.dads] {
            let merged = try #require(try phone.log.customCategory(bath.id))
            #expect(merged.iconSymbol == "drop.fill")
            #expect(merged.colorName == "teal")
        }

        home.mums.clock.set(utc(2026, 3, 10, 9, 7))
        try home.mums.log.updateCustomCategory(bath.id) {
            $0.iconSymbol = nil
            $0.colorName = nil
        }
        try home.settle()

        for phone in [home.mums, home.dads] {
            let cleared = try #require(try phone.log.customCategory(bath.id))
            #expect(cleared.iconSymbol == nil)
            #expect(cleared.colorName == nil)
        }
    }
}
