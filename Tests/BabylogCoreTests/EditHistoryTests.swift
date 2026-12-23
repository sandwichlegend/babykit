import BabylogCore
import Foundation
import Testing

private let gran = MemberID(rawValue: "gran")

@MainActor
@Suite("Edit history")
struct EditHistoryTests {
    /// Mum owns the Family and Gran joined as a Caregiver. Both share one store; `as(_:)` switches who is using it.
    struct Home {
        let phone: Phone
        let baby: Baby

        @MainActor
        init() throws {
            phone = try Phone(member: mum)
            baby = try phone.addBaby()
            phone.log.currentMemberID = gran
            try phone.log.joinFamily(phone.family.id, displayName: "Gran")
            phone.log.currentMemberID = mum
        }

        var log: BabyLog { phone.log }
        var family: FamilyID { phone.family.id }

        @MainActor
        @discardableResult
        func `as`(_ member: MemberID) -> BabyLog {
            phone.log.currentMemberID = member
            return phone.log
        }

        @MainActor
        func later(_ minutes: Int = 1) {
            phone.clock.advance(by: .seconds(minutes * 60))
        }
    }

    // MARK: What counts as a change

    @Test("Logging, running a timer, answering a check-in, and deleting or restoring record nothing")
    func timerAndTrashRecordNothing() throws {
        let home = try Home()
        let log = home.log
        let diaper = try log.logDiaperChange(for: home.baby.id, contents: .wet)
        let feed = try log.startBreastfeed(for: home.baby.id, on: .left).entry
        home.later()
        try log.perform(.switchSide, on: feed.id)
        try log.updateEntry(feed.id) { $0.notes = "sleepy" }
        let since = try #require(try log.entry(feed.id)?.payload.runningSince)
        try log.answer(.stillGoing, toCheckInFor: feed.id, since: since)
        home.later()
        try log.perform(.end, on: feed.id)
        home.later()
        _ = try log.continueTimer(feed.id, on: .breastfeed(.right))
        home.later()
        try log.answer(.endedAgo(.seconds(0)), toCheckInFor: feed.id, since: try #require(try log.entry(feed.id)?.payload.runningSince))
        let sleep = try log.log(.sleep(Sleep(start: log.now - 3600, end: log.now)), for: home.baby.id)
        _ = try log.continueTimer(sleep.id)
        home.later()
        try log.perform(.end, on: sleep.id)
        try log.deleteEntry(diaper.id)
        try log.restoreEntry(diaper.id)

        #expect(try log.editHistory(in: home.family) == [])
    }

    @Test("Editing an ended Entry records one change per save, with only the details that changed")
    func editingEndedEntry() throws {
        let home = try Home()
        let start = home.log.now
        let diaper = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        home.later(5)

        try home.log.updateEntry(diaper.id) {
            $0.payload = .diaper(DiaperChange(at: start, contents: .dirty))
            $0.notes = "blowout"
        }
        home.later()
        try home.log.updateEntry(diaper.id) { $0.notes = "blowout" }

        let history = try home.log.editHistory(for: diaper.id)
        #expect(history.count == 1)
        let change = try #require(history.first)
        #expect(change.target == .entry(diaper.id))
        #expect(change.editedBy == mum)
        #expect(change.editedByName == "Mum")
        #expect(change.editedAt == start + 5 * 60)
        #expect(!change.isUndo)
        #expect(change.diffs == [
            EditFieldDiff(key: .diaperContents, before: .string("wet"), after: .string("dirty")),
            EditFieldDiff(key: .notes, before: .string(""), after: .string("blowout")),
        ])
    }

    @Test("Editing a Moment's time records its time as the change")
    func editingMoment() throws {
        let home = try Home()
        let at = home.log.now
        let moment = try home.log.log(.breastfeed(Breastfeed(.moment(at: at, sides: [.left]))), for: home.baby.id)
        let earlier = at - 30 * 60

        try home.log.updateEntry(moment.id) { $0.payload = .breastfeed(Breastfeed(.moment(at: earlier, sides: [.left]))) }

        let change = try #require(try home.log.editHistory(for: moment.id).first)
        #expect(change.diffs.map(\.key) == [.endedAt, .sides, .startedAt])
        #expect(change.diffs.last == EditFieldDiff(key: .startedAt, before: .date(at), after: .date(earlier)))
    }

    @Test("Renaming, changing the unit or icon, Archiving, and unarchiving a Medication each record a change")
    func editingMedication() throws {
        let home = try Home()
        let medication = try home.log.createMedication(in: home.family, name: "Tylenol", unit: .milliliters)

        try home.log.updateMedication(medication.id) { $0.name = "Calpol" }
        home.later()
        try home.log.updateMedication(medication.id) { $0.unit = .milligrams }
        home.later()
        try home.log.updateMedication(medication.id) { $0.symbol = "pills" }
        home.later()
        try home.log.archiveMedication(medication.id)
        let archivedAt = home.log.now
        home.later()
        try home.log.unarchiveMedication(medication.id)
        try home.log.updateMedication(medication.id) { $0.name = " Calpol " }

        #expect(try home.log.editHistory(for: medication.id).reversed().map(\.diffs) == [
            [EditFieldDiff(key: .name, before: .string("Tylenol"), after: .string("Calpol"))],
            [EditFieldDiff(key: .unit, before: .string(MedicationUnit.milliliters.rawValue), after: .string(MedicationUnit.milligrams.rawValue))],
            [EditFieldDiff(key: .symbol, before: .null, after: .string("pills"))],
            [EditFieldDiff(key: .archivedAt, before: .null, after: .date(archivedAt))],
            [EditFieldDiff(key: .archivedAt, before: .date(archivedAt), after: .null)],
        ])
    }

    @Test("Setting, changing, and clearing a Default dose each record a change on its Medication")
    func editingDefaultDose() throws {
        let home = try Home()
        let medication = try home.log.createMedication(in: home.family, name: "Tylenol", unit: .milliliters)

        try home.log.setDefaultDose(2.5, of: medication.id, for: home.baby.id)
        home.later()
        try home.log.setDefaultDose(5, of: medication.id, for: home.baby.id)
        try home.log.setDefaultDose(5, of: medication.id, for: home.baby.id)
        home.later()
        try home.log.setDefaultDose(nil, of: medication.id, for: home.baby.id)

        let history = try home.log.editHistory(for: medication.id)
        #expect(history.allSatisfy { $0.target == .defaultDose(medicationID: medication.id, babyID: home.baby.id) })
        #expect(history.reversed().map(\.diffs) == [
            [EditFieldDiff(key: .amount, before: .null, after: .double(2.5))],
            [EditFieldDiff(key: .amount, before: .double(2.5), after: .double(5))],
            [EditFieldDiff(key: .amount, before: .double(5), after: .null)],
        ])
    }

    @Test("Deleting a Medication with no Doses deletes its Edit history")
    func deletingMedicationDeletesHistory() throws {
        let home = try Home()
        let medication = try home.log.createMedication(in: home.family, name: "Tylenol", unit: .milliliters)
        try home.log.updateMedication(medication.id) { $0.name = "Calpol" }
        try home.log.setDefaultDose(2.5, of: medication.id, for: home.baby.id)

        try home.log.deleteMedication(medication.id)

        #expect(try home.log.editHistory(for: medication.id) == [])
        #expect(try home.log.records(in: home.family).filter { $0.ref.type == .editChange } == [])
    }

    // MARK: Undo

    @Test("Undo puts back the changed details, keeps later edits to others, and records itself")
    func undoKeepsLaterEdits() throws {
        let home = try Home()
        let diaper = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        try home.log.updateEntry(diaper.id) { $0.payload = .diaper(DiaperChange(at: diaper.startedAt, contents: .dirty)) }
        let first = try #require(try home.log.editHistory(for: diaper.id).first)
        home.later()
        try home.log.updateEntry(diaper.id) { $0.notes = "blowout" }
        home.later()

        let undo = try home.log.undoEdit(first.id, in: home.family)

        let entry = try #require(try home.log.entry(diaper.id))
        #expect(entry.payload == .diaper(DiaperChange(at: diaper.startedAt, contents: .wet)))
        #expect(entry.notes == "blowout")
        #expect(undo.undoOf == first.id)
        #expect(undo.diffs == [EditFieldDiff(key: .diaperContents, before: .string("dirty"), after: .string("wet"))])
        #expect(try home.log.editHistory(for: diaper.id).map(\.id).first == undo.id)
        #expect(try home.log.editHistory(for: diaper.id).count == 3)
    }

    @Test("Undo refuses, changing nothing, when a detail it touched changed since")
    func undoRefusesWhenChangedSince() throws {
        let home = try Home()
        let diaper = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        try home.log.updateEntry(diaper.id) { $0.payload = .diaper(DiaperChange(at: diaper.startedAt, contents: .dirty)) }
        let first = try #require(try home.log.editHistory(for: diaper.id).first)
        home.later()
        try home.log.updateEntry(diaper.id) { $0.payload = .diaper(DiaperChange(at: diaper.startedAt, contents: .both)) }
        let records = try home.log.records(in: home.family)

        #expect(throws: EditHistoryError.changedSince) { try home.log.undoEdit(first.id, in: home.family) }

        #expect(Set(try home.log.records(in: home.family)) == Set(records))
    }

    @Test("Undo refuses while the Entry is in the Trash")
    func undoRefusesInTrash() throws {
        let home = try Home()
        let diaper = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        try home.log.updateEntry(diaper.id) { $0.notes = "blowout" }
        let change = try #require(try home.log.editHistory(for: diaper.id).first)
        try home.log.deleteEntry(diaper.id)

        #expect(throws: EditHistoryError.targetInTrash) { try home.log.undoEdit(change.id, in: home.family) }
    }

    @Test("An undo can itself be undone")
    func undoAnUndo() throws {
        let home = try Home()
        let diaper = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        try home.log.updateEntry(diaper.id) { $0.notes = "blowout" }
        let change = try #require(try home.log.editHistory(for: diaper.id).first)
        home.later()
        let undo = try home.log.undoEdit(change.id, in: home.family)
        home.later()

        let redo = try home.log.undoEdit(undo.id, in: home.family)

        #expect(try home.log.entry(diaper.id)?.notes == "blowout")
        #expect(redo.undoOf == undo.id)
        #expect(redo.diffs == change.diffs)
    }

    @Test("Undo works on a Medication and on a Default dose")
    func undoMedicationAndDefaultDose() throws {
        let home = try Home()
        let medication = try home.log.createMedication(in: home.family, name: "Tylenol", unit: .milliliters)
        try home.log.updateMedication(medication.id) { $0.name = "Calpol" }
        let rename = try #require(try home.log.editHistory(for: medication.id).first)
        home.later()
        try home.log.setDefaultDose(2.5, of: medication.id, for: home.baby.id)
        let setDose = try #require(try home.log.editHistory(for: medication.id).first)
        home.later()

        try home.log.undoEdit(rename.id, in: home.family)
        home.later()
        let clear = try home.log.undoEdit(setDose.id, in: home.family)

        #expect(try home.log.medication(medication.id)?.name == "Tylenol")
        #expect(try home.log.defaultDose(of: medication.id, for: home.baby.id) == nil)
        home.later()
        try home.log.undoEdit(clear.id, in: home.family)
        #expect(try home.log.defaultDose(of: medication.id, for: home.baby.id) == 2.5)
    }

    @Test("A Parent can undo anyone's change, a Caregiver only their own")
    func undoPermissions() throws {
        let home = try Home()
        let diaper = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        let sleep = try home.log.log(.sleep(Sleep(start: diaper.startedAt - 3600, end: diaper.startedAt)), for: home.baby.id)
        try home.as(gran).updateEntry(diaper.id) { $0.notes = "Gran's" }
        let grans = try #require(try home.log.editHistory(for: diaper.id).first)
        try home.as(mum).updateEntry(sleep.id) { $0.notes = "Mum's" }
        let mums = try #require(try home.log.editHistory(for: sleep.id).first)

        #expect(throws: PermissionError.notYoursToUndo) { try home.as(gran).undoEdit(mums.id, in: home.family) }
        #expect(try home.log.entry(sleep.id)?.notes == "Mum's")
        let granUndo = try home.as(gran).undoEdit(grans.id, in: home.family)
        #expect(try home.log.entry(diaper.id)?.notes == "")
        try home.as(mum).undoEdit(granUndo.id, in: home.family)

        #expect(try home.log.entry(diaper.id)?.notes == "Gran's")
    }

    @Test("A change still names its Member after they leave the Family")
    func changeNamesRemovedMember() throws {
        let home = try Home()
        let diaper = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        try home.as(gran).updateEntry(diaper.id) { $0.notes = "Gran's" }

        try home.log.apply(remote: [], removing: [RecordRef(familyID: home.family, type: .member, id: gran.rawValue)])

        #expect(try home.log.member(gran, in: home.family) == nil)
        #expect(try home.log.editHistory(for: diaper.id).first?.editedByName == "Gran")
    }

    @Test("A change made before the phone learned its iCloud user is credited to that user")
    func adoptedMemberKeepsChanges() throws {
        let home = try Home()
        let diaper = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        try home.log.updateEntry(diaper.id) { $0.notes = "blowout" }
        let icloudMum = MemberID(rawValue: "_mum")

        try home.log.adoptMemberID(icloudMum)

        let change = try #require(try home.log.editHistory(for: diaper.id).first)
        #expect(change.editedBy == icloudMum)
        #expect(try home.log.permissions(in: home.family).canUndo(change))
    }

    // MARK: The Family's list

    @Test("The Family's list shows every change newest first, leaving out Entries in the Trash until they're restored")
    func familyList() throws {
        let home = try Home()
        let diaper = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        let medication = try home.log.createMedication(in: home.family, name: "Tylenol", unit: .milliliters)
        try home.log.updateEntry(diaper.id) { $0.notes = "blowout" }
        home.later()
        try home.log.updateMedication(medication.id) { $0.name = "Calpol" }

        let all = try home.log.editHistory(in: home.family)
        #expect(all.map(\.target) == [.medication(medication.id), .entry(diaper.id)])

        try home.log.deleteEntry(diaper.id)
        #expect(try home.log.editHistory(in: home.family).map(\.target) == [.medication(medication.id)])

        try home.log.restoreEntry(diaper.id)
        #expect(try home.log.editHistory(in: home.family) == all)
    }

    // MARK: Purging

    @Test("Purging the Trash purges an expired Entry's Edit history with it")
    func purgeTrashPurgesHistory() throws {
        let home = try Home()
        let diaper = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        let kept = try home.log.logDiaperChange(for: home.baby.id, contents: .dirty)
        try home.log.updateEntry(diaper.id) { $0.notes = "blowout" }
        try home.log.updateEntry(kept.id) { $0.notes = "fine" }
        try home.log.deleteEntry(diaper.id)
        home.later(8 * 24 * 60)

        try home.log.purgeTrash()

        let left = try home.log.records(in: home.family).filter { $0.ref.type == .editChange }
        #expect(try left.map { try $0.decoded(as: EditChange.self).target } == [.entry(kept.id)])
    }

    @Test("Changes older than 30 days are purged and newer ones stay")
    func purgeOldChanges() throws {
        let home = try Home()
        let diaper = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        try home.log.updateEntry(diaper.id) { $0.notes = "old" }
        home.later(20 * 24 * 60)
        try home.log.updateEntry(diaper.id) { $0.notes = "new" }
        home.later(11 * 24 * 60)

        #expect(try home.log.editHistory(for: diaper.id).map { $0.diffs.first?.after } == [.string("new")])

        try home.log.purgeEditHistory()

        let left = try home.log.records(in: home.family).filter { $0.ref.type == .editChange }
        #expect(left.count == 1)
        #expect(try home.log.editHistory(for: diaper.id).count == 1)
    }

    @Test("Undoing a Dose's Medication change after deleting the old Medication is refused and leaves Export restorable")
    func undoDoseToDeletedMedicationRefused() throws {
        let home = try Home()
        let oldMed = try home.log.createMedication(in: home.family, name: "Tylenol", unit: .milliliters)
        let newMed = try home.log.createMedication(in: home.family, name: "Advil", unit: .milliliters)
        let dose = try home.log.logDose(oldMed.id, for: home.baby.id, amount: 2.5)
        home.later()
        try home.log.updateEntry(dose.id) {
            $0.payload = .dose(Dose(medicationID: newMed.id, at: dose.startedAt, amount: 2.5))
        }
        let change = try #require(try home.log.editHistory(for: dose.id).first)
        try home.log.deleteMedication(oldMed.id)

        #expect(throws: EditHistoryError.changedSince) {
            try home.log.undoEdit(change.id, in: home.family)
        }
        #expect(try home.log.entry(dose.id)?.payload.medicationID == newMed.id)
        #expect(try home.log.editHistory(for: dose.id).count == 1)

        let archive = try home.log.archive(of: home.family)
        let other = try Phone(member: mum)
        try other.log.restore(archive, into: other.family.id)
    }
}
