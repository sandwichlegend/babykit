import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Delete, Undo, and Trash")
struct TrashTests {
    @Test("A deleted Entry leaves the 7-day list and every query but waits in the Trash")
    func deleteMovesToTrash() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let kept = try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 3, 10, 7))
        let deleted = try phone.log.logDiaperChange(for: baby.id, contents: .dirty, at: utc(2026, 3, 10, 8))

        let deletion = try phone.log.deleteEntry(deleted.id)

        #expect(deletion.deletedAt == utc(2026, 3, 10, 9))
        #expect(try phone.log.recentDays(for: baby.id, calendar: .utc).flatMap(\.entries) == [kept])
        #expect(try phone.log.entries(for: baby.id) == [kept])
        #expect(try phone.log.entries(for: baby.id, kind: .diaper) == [kept])
        #expect(try phone.log.trash(in: phone.family.id).map(\.id) == [deleted.id])
        #expect(try phone.log.entry(deleted.id)?.deletedAt == utc(2026, 3, 10, 9))
    }

    @Test("A deleted running Timed entry is no longer running")
    func deletedTimerStopsShowing() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let sleep = try phone.log.log(.sleep(Sleep(start: phone.clock.now)), for: baby.id)

        try phone.log.deleteEntry(sleep.id)

        #expect(try phone.log.runningEntries(for: baby.id).isEmpty)
    }

    @Test("Undo within 15 seconds puts the Entry back as it was")
    func undoWithinWindow() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let logged = try phone.log.logDiaperChange(for: baby.id, contents: .both, notes: "blowout")
        let deletion = try phone.log.deleteEntry(logged.id)

        phone.clock.advance(by: .seconds(15))
        try phone.log.undo(deletion)

        let entry = try #require(try phone.log.entry(logged.id))
        #expect(entry.deletedAt == nil)
        #expect(entry.payload == logged.payload)
        #expect(entry.notes == "blowout")
        #expect(try phone.log.entries(for: baby.id).map(\.id) == [logged.id])
        #expect(try phone.log.trash(in: phone.family.id).isEmpty)
    }

    @Test("Undo is no longer offered after 15 seconds, and the Entry stays in the Trash")
    func undoExpires() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let logged = try phone.log.logDiaperChange(for: baby.id, contents: .wet)
        let deletion = try phone.log.deleteEntry(logged.id)

        phone.clock.advance(by: .seconds(16))

        #expect(deletion.undoableUntil == utc(2026, 3, 10, 9) + 15)
        #expect(throws: TrashError.undoExpired) { try phone.log.undo(deletion) }
        #expect(try phone.log.trash(in: phone.family.id).map(\.id) == [logged.id])
    }

    @Test("Any Member can delete and restore another Member's Entry, and it comes back credited as before")
    func anyMemberRestores() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let logged = try phone.log.logDiaperChange(for: baby.id, contents: .wet)
        phone.log.currentMemberID = dad
        try phone.log.deleteEntry(logged.id)
        #expect(try phone.log.entry(logged.id)?.lastEditedBy == mum)

        phone.clock.advance(by: .seconds(3 * 24 * 60 * 60))
        try phone.log.restoreEntry(logged.id)

        let entry = try #require(try phone.log.entry(logged.id))
        #expect(entry.deletedAt == nil)
        #expect(entry.loggedBy == mum)
        #expect(entry.lastEditedBy == mum)
        #expect(try phone.log.entries(for: baby.id).map(\.id) == [logged.id])
    }

    @Test("Restoring a running Sleep while another Sleep runs brings it back ended when it was deleted")
    func restoreRunningSleepWhileAnotherRuns() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        guard case .started(let first) = try phone.log.startSleep(for: baby.id) else { Issue.record("no start"); return }
        phone.clock.advance(by: .seconds(20 * 60))
        try phone.log.deleteEntry(first.id)
        phone.clock.advance(by: .seconds(60))
        guard case .started(let second) = try phone.log.startSleep(for: baby.id) else { Issue.record("no second start"); return }

        phone.log.currentMemberID = dad
        try phone.log.restoreEntry(first.id)

        #expect(try phone.log.runningEntries(for: baby.id).map(\.id) == [second.id])
        let restored = try #require(try phone.log.entry(first.id))
        #expect(restored.deletedAt == nil)
        #expect(restored.payload == .sleep(Sleep(start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 20))))
        #expect(restored.lastEditedBy == dad)
    }

    @Test("Restoring a running Breastfeed while another runs closes its running Side when it was deleted")
    func restoreRunningBreastfeedWhileAnotherRuns() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        guard case .started(let first) = try phone.log.startBreastfeed(for: baby.id, on: .left) else { Issue.record("no start"); return }
        phone.clock.advance(by: .seconds(5 * 60))
        try phone.log.perform(.switchSide, on: first.id)
        phone.clock.advance(by: .seconds(5 * 60))
        try phone.log.deleteEntry(first.id)
        phone.clock.advance(by: .seconds(60))
        _ = try phone.log.startBreastfeed(for: baby.id, on: .left)

        try phone.log.restoreEntry(first.id)

        let restored = try #require(try phone.log.entry(first.id))
        #expect(restored.payload == .breastfeed(Breastfeed(
            sides: [
                Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 5)),
                Side(breast: .right, start: utc(2026, 3, 10, 9, 5), end: utc(2026, 3, 10, 9, 10)),
            ],
            endedAt: utc(2026, 3, 10, 9, 10)
        )))
        #expect(try phone.log.runningEntries(for: baby.id).count == 1)
    }

    @Test("Restoring a running Sleep when no other Sleep runs brings it back still running")
    func restoreRunningSleepAlone() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        guard case .started(let sleep) = try phone.log.startSleep(for: baby.id) else { Issue.record("no start"); return }
        try phone.log.deleteEntry(sleep.id)
        phone.clock.advance(by: .seconds(60))

        try phone.log.restoreEntry(sleep.id)

        #expect(try phone.log.entry(sleep.id)?.payload == sleep.payload)
        #expect(try phone.log.runningEntries(for: baby.id).map(\.id) == [sleep.id])
    }

    @Test("The Trash lists the most recently deleted Entry first, across Babies")
    func trashOrder() throws {
        let phone = try Phone()
        let robin = try phone.addBaby("Robin")
        let wren = try phone.addBaby("Wren")
        let first = try phone.log.logDiaperChange(for: robin.id, contents: .wet)
        let second = try phone.log.logDiaperChange(for: wren.id, contents: .dirty)

        try phone.log.deleteEntry(first.id)
        phone.clock.advance(by: .seconds(60))
        try phone.log.deleteEntry(second.id)

        #expect(try phone.log.trash(in: phone.family.id).map(\.id) == [second.id, first.id])
    }

    @Test("Entries deleted more than 7 days ago are purged for good, newer ones stay")
    func purgeAfterSevenDays() throws {
        let phone = try Phone(now: utc(2026, 3, 1, 9))
        let baby = try phone.addBaby()
        let old = try phone.log.logDiaperChange(for: baby.id, contents: .wet)
        let recent = try phone.log.logDiaperChange(for: baby.id, contents: .dirty)
        let alive = try phone.log.logDiaperChange(for: baby.id, contents: .both)
        try phone.log.deleteEntry(old.id)
        phone.clock.set(utc(2026, 3, 5, 9))
        try phone.log.deleteEntry(recent.id)

        phone.clock.set(utc(2026, 3, 8, 9, 1))
        try phone.log.purgeTrash()

        #expect(try phone.log.entry(old.id) == nil)
        #expect(try phone.log.entry(recent.id) != nil)
        #expect(try phone.log.trash(in: phone.family.id).map(\.id) == [recent.id])
        #expect(try phone.log.entries(for: baby.id).map(\.id) == [alive.id])
    }

    @Test("A purge tells other devices the Entry is gone")
    func purgeAnnouncesRemoval() async throws {
        let phone = try Phone(now: utc(2026, 3, 1, 9))
        let baby = try phone.addBaby()
        let old = try phone.log.logDiaperChange(for: baby.id, contents: .wet)
        try phone.log.deleteEntry(old.id)
        phone.clock.set(utc(2026, 3, 9, 9))
        var changes = phone.log.changes().makeAsyncIterator()

        try phone.log.purgeTrash()
        try phone.log.purgeTrash()

        let change = try #require(await changes.next())
        #expect(change.removed.map(\.id) == [old.id.rawValue])
        #expect(change.origin == .local)
    }

    @Test("Deleting syncs as a change to the Entry's deletion time")
    func deleteIsAFieldChange() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let logged = try phone.log.logDiaperChange(for: baby.id, contents: .wet)
        phone.clock.advance(by: .seconds(30))

        try phone.log.deleteEntry(logged.id)

        let ref = RecordRef(familyID: phone.family.id, type: .entry, id: logged.id.rawValue)
        let record = try #require(try phone.log.record(for: ref))
        #expect(record.fields[.deletedAt] == .date(utc(2026, 3, 10, 9) + 30))
        #expect(record.fieldModifiedAt[.deletedAt] == utc(2026, 3, 10, 9) + 30)
    }
}
