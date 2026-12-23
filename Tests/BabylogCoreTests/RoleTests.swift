import BabylogCore
import Foundation
import Testing

private let gran = MemberID(rawValue: "gran")

@MainActor
@Suite("Parents and Caregivers")
struct RoleTests {
    /// Mum owns the Family. Dad was invited as a Parent and Gran joined with no role picked, so as a Caregiver.
    /// All three share one store; `as(_:)` switches who is using it.
    struct Home {
        let phone: Phone
        let baby: Baby

        @MainActor
        init() throws {
            phone = try Phone(member: mum)
            baby = try phone.addBaby()
            try phone.log.setPendingRole(.parent, for: dad.rawValue, in: phone.family.id)
            phone.log.currentMemberID = dad
            try phone.log.joinFamily(phone.family.id, displayName: "Dad")
            phone.log.currentMemberID = gran
            try phone.log.joinFamily(phone.family.id, displayName: "Gran")
            phone.log.currentMemberID = mum
        }

        var log: BabyLog { phone.log }
        var family: FamilyID { phone.family.id }

        @MainActor
        func `as`(_ member: MemberID) -> BabyLog {
            phone.log.currentMemberID = member
            return phone.log
        }
    }

    // MARK: Parent-only changes

    @Test("A Caregiver can't change the Family's name, defaults, or Timer limits")
    func caregiverCantChangeFamily() throws {
        let home = try Home()
        let log = home.as(gran)

        #expect(throws: PermissionError.parentOnly) { try log.updateFamily(home.family) { $0.name = "Gran's" } }
        #expect(throws: PermissionError.parentOnly) { try log.updateFamily(home.family) { $0.settings.bottleContentsDefault = .formula } }
        #expect(throws: PermissionError.parentOnly) { try log.updateFamily(home.family) { $0.settings.diaperContentsDefault = .dirty } }
        #expect(throws: PermissionError.parentOnly) { try log.updateFamily(home.family) { $0.settings.timerLimits.sleep = nil } }
        #expect(try log.family(home.family) == home.phone.family)
    }

    @Test("A Caregiver can't add or edit a Baby")
    func caregiverCantChangeBabies() throws {
        let home = try Home()
        let log = home.as(gran)

        #expect(throws: PermissionError.parentOnly) {
            try log.addBaby(to: home.family, name: "Sky", birthDate: utc(2026, 2, 1), sex: .male)
        }
        #expect(throws: PermissionError.parentOnly) { try log.updateBaby(home.baby.id) { $0.name = "Robbie" } }
        #expect(try log.babies(in: home.family) == [home.baby])
    }

    @Test("A Caregiver can't create, edit, or delete a Custom category")
    func caregiverCantChangeCustomCategories() throws {
        let home = try Home()
        let bath = try home.log.createCustomCategory(in: home.family, name: "Bath", mode: .timed)
        let log = home.as(gran)

        #expect(throws: PermissionError.parentOnly) { try log.createCustomCategory(in: home.family, name: "Walk", mode: .moment) }
        #expect(throws: PermissionError.parentOnly) { try log.updateCustomCategory(bath.id) { $0.name = "Swim" } }
        #expect(throws: PermissionError.parentOnly) { try log.deleteCustomCategory(bath.id) }
        #expect(try log.customCategories(in: home.family) == [bath])
    }

    @Test("A Caregiver can't Export, Restore, or Import Data")
    func caregiverCantExportOrImport() throws {
        let home = try Home()
        let archive = try home.log.archive(of: home.family)
        let mango = try #require(Bundle.module.url(forResource: "mango-synthetic", withExtension: "zip", subdirectory: "Fixtures"))
        let zip = try Data(contentsOf: mango)
        let plan = try home.log.planMangoImport(zip, for: home.baby.id)
        let babylogPlan = try home.log.planBabylogImport(archive, into: home.family)
        let empty = try home.log.createFamily(named: "Cabin", memberDisplayName: "Mum")
        home.log.currentMemberID = gran
        try home.log.joinFamily(empty.id, displayName: "Gran")
        let log = home.log

        #expect(throws: PermissionError.parentOnly) { try log.archive(of: home.family) }
        #expect(throws: PermissionError.parentOnly) { try log.exportFiles(of: home.family) }
        #expect(throws: PermissionError.parentOnly) { try log.exportZip(of: home.family) }
        #expect(throws: PermissionError.parentOnly) { try log.restore(archive, into: empty.id) }
        #expect(throws: PermissionError.parentOnly) { try log.planMangoImport(zip, for: home.baby.id) }
        #expect(throws: PermissionError.parentOnly) { try log.planMangoImport(zip, forNewBabyIn: home.family) }
        #expect(throws: PermissionError.parentOnly) { try log.importMango(plan) }
        #expect(throws: PermissionError.parentOnly) { try log.defaultBabyTargets(for: archive, in: home.family) }
        #expect(throws: PermissionError.parentOnly) { try log.planBabylogImport(archive, into: empty.id) }
        #expect(throws: PermissionError.parentOnly) { try log.importBabylog(babylogPlan) }
        #expect(try log.entries(for: home.baby.id).isEmpty)
    }

    @Test("A Caregiver can't change roles, pick an invitee's role, or remove a Member")
    func caregiverCantManageMembers() throws {
        let home = try Home()
        let log = home.as(gran)

        #expect(throws: PermissionError.parentOnly) { try log.setMemberRole(.caregiver, for: dad, in: home.family) }
        #expect(throws: PermissionError.parentOnly) { try log.setMemberRole(.parent, for: gran, in: home.family) }
        #expect(throws: PermissionError.parentOnly) { try log.setPendingRole(.parent, for: "aunt", in: home.family) }
        #expect(throws: PermissionError.parentOnly) { try log.removePendingRole(for: dad.rawValue, in: home.family) }
        #expect(throws: PermissionError.parentOnly) { try log.validateRemoveMember(dad, from: home.family) }
        #expect(throws: PermissionError.parentOnly) { try log.saveMember(Member(id: dad, familyID: home.family, displayName: "Grandad")) }
        #expect(try log.role(of: gran, in: home.family) == .caregiver)
    }

    @Test("A Caregiver can rename themselves, but saving a Member never changes a role")
    func savingAMemberKeepsTheRole() throws {
        let home = try Home()
        let log = home.as(gran)

        try log.saveMember(Member(id: gran, familyID: home.family, displayName: "Nana", role: .parent))

        let saved = try #require(try log.member(gran, in: home.family))
        #expect(saved.displayName == "Nana")
        #expect(saved.role == .caregiver)
    }

    // MARK: What a Caregiver can do

    @Test("A Caregiver can log Entries and edit anyone's")
    func caregiverLogsAndEdits() throws {
        let home = try Home()
        let mums = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        let log = home.as(gran)

        let grans = try log.logDiaperChange(for: home.baby.id, contents: .dirty)
        try log.updateEntry(mums.id) { $0.notes = "rash" }

        #expect(try log.entry(grans.id)?.loggedBy == gran)
        #expect(try log.entry(mums.id)?.notes == "rash")
        #expect(try log.entry(mums.id)?.lastEditedBy == gran)
    }

    @Test("A Caregiver can start, pause, switch, end, and continue a timer someone else started")
    func caregiverRunsTimers() throws {
        let home = try Home()
        guard case .started(let feed) = try home.log.startBreastfeed(for: home.baby.id, on: .left) else {
            Issue.record("The Breastfeed didn't start")
            return
        }
        let log = home.as(gran)

        home.phone.clock.advance(by: .seconds(60))
        try log.switchSide(feed.id, to: .breastfeed(.right))
        home.phone.clock.advance(by: .seconds(60))
        try log.perform(.end, on: feed.id)
        home.phone.clock.advance(by: .seconds(60))
        let continued = try log.continueTimer(feed.id, on: .breastfeed(.left))
        guard case .started = continued else {
            Issue.record("The Breastfeed didn't continue")
            return
        }
        let sleep = try log.startSleep(for: home.baby.id)

        #expect(try log.entry(feed.id)?.payload.isRunning == true)
        if case .started(let entry) = sleep { #expect(entry.loggedBy == gran) } else { Issue.record("Sleep didn't start") }
    }

    @Test("A Caregiver can delete and restore their own Entry, and undo the delete")
    func caregiverDeletesOwn() throws {
        let home = try Home()
        let log = home.as(gran)
        let grans = try log.logDiaperChange(for: home.baby.id, contents: .wet)

        let deletion = try log.deleteEntry(grans.id)
        #expect(try log.entry(grans.id)?.deletedBy == gran)
        home.phone.clock.advance(by: .seconds(10))
        try log.undo(deletion)
        #expect(try log.entry(grans.id)?.deletedAt == nil)

        try log.deleteEntry(grans.id)
        home.phone.clock.advance(by: .seconds(60 * 60))
        try log.restoreEntry(grans.id)

        let restored = try #require(try log.entry(grans.id))
        #expect(restored.deletedAt == nil)
        #expect(restored.deletedBy == nil)
    }

    @Test("A Caregiver can't delete an Entry someone else logged")
    func caregiverCantDeleteOthers() throws {
        let home = try Home()
        let mums = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        let log = home.as(gran)

        #expect(throws: PermissionError.notYoursToDelete) { try log.deleteEntry(mums.id) }
        #expect(try log.entry(mums.id)?.deletedAt == nil)
    }

    @Test("A Caregiver can't restore an Entry someone else deleted, even one they logged")
    func caregiverCantRestoreOthersDeletes() throws {
        let home = try Home()
        let mums = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        let grans = try home.as(gran).logDiaperChange(for: home.baby.id, contents: .dirty)
        let parent = home.as(mum)
        try parent.deleteEntry(mums.id)
        try parent.deleteEntry(grans.id)
        let log = home.as(gran)

        #expect(throws: PermissionError.notYoursToRestore) { try log.restoreEntry(mums.id) }
        #expect(throws: PermissionError.notYoursToRestore) { try log.restoreEntry(grans.id) }
        #expect(try log.trash(in: home.family).count == 2)
    }

    @Test("A Caregiver can manage Medications and Default doses")
    func caregiverManagesMedications() throws {
        let home = try Home()
        let log = home.as(gran)

        let tylenol = try log.createMedication(in: home.family, name: "Tylenol", unit: .milliliters)
        try log.updateMedication(tylenol.id) { $0.name = "Tylenol Infant" }
        try log.setDefaultDose(2.5, of: tylenol.id, for: home.baby.id)
        #expect(try log.defaultDose(of: tylenol.id, for: home.baby.id) == 2.5)
        try log.setDefaultDose(nil, of: tylenol.id, for: home.baby.id)
        #expect(try log.defaultDose(of: tylenol.id, for: home.baby.id) == nil)
        try log.archiveMedication(tylenol.id)
        try log.unarchiveMedication(tylenol.id)
        try log.deleteMedication(tylenol.id)

        #expect(try log.medications(in: home.family, includeArchived: true).isEmpty)
    }

    // MARK: Parents

    @Test("A Parent can delete any Entry and restore any deleted one")
    func parentDeletesAny() throws {
        let home = try Home()
        let grans = try home.as(gran).logDiaperChange(for: home.baby.id, contents: .wet)
        let deletedByGran = try home.as(gran).logDiaperChange(for: home.baby.id, contents: .dirty)
        try home.as(gran).deleteEntry(deletedByGran.id)
        let log = home.as(dad)

        try log.deleteEntry(grans.id)
        #expect(try log.entry(grans.id)?.deletedBy == dad)
        try log.restoreEntry(grans.id)
        try log.restoreEntry(deletedByGran.id)

        #expect(try log.trash(in: home.family).isEmpty)
    }

    @Test("A Parent can promote and demote any Member but the Family owner, and demote themselves")
    func parentChangesRoles() throws {
        let home = try Home()

        try home.as(dad).setMemberRole(.parent, for: gran, in: home.family)
        #expect(try home.log.role(of: gran, in: home.family) == .parent)
        try home.as(gran).setMemberRole(.caregiver, for: dad, in: home.family)
        #expect(try home.log.role(of: dad, in: home.family) == .caregiver)
        try home.as(gran).setMemberRole(.caregiver, for: gran, in: home.family)
        #expect(try home.log.role(of: gran, in: home.family) == .caregiver)
        #expect(throws: PermissionError.parentOnly) { try home.as(gran).setMemberRole(.parent, for: gran, in: home.family) }
    }

    @Test("Changing the role of someone who isn't a Member says so")
    func roleOfStranger() throws {
        let home = try Home()

        #expect(throws: StoreError.notFound(.member, id: "aunt")) {
            try home.log.setMemberRole(.caregiver, for: MemberID(rawValue: "aunt"), in: home.family)
        }
    }

    // MARK: Family owner

    @Test("The Family owner is always a Parent, and can't be demoted or removed")
    func ownerIsProtected() throws {
        let home = try Home()

        #expect(throws: PermissionError.cannotDemoteFamilyOwner) { try home.as(dad).setMemberRole(.caregiver, for: mum, in: home.family) }
        #expect(throws: PermissionError.cannotDemoteFamilyOwner) { try home.as(mum).setMemberRole(.caregiver, for: mum, in: home.family) }
        #expect(throws: PermissionError.cannotRemoveFamilyOwner) { try home.as(dad).validateRemoveMember(mum, from: home.family) }
        try home.as(mum).validateRemoveMember(gran, from: home.family)
        #expect(try home.log.role(of: mum, in: home.family) == .parent)
        #expect(try home.log.family(home.family)?.ownerID == mum)
    }

    @Test("A Family made before roles gets an owner once, and keeps it")
    func ownerBackfillsOnce() throws {
        let home = try Home()
        try home.log.apply(remote: [ownerless(home)])
        #expect(try home.log.family(home.family)?.ownerID == nil)

        try home.log.setFamilyOwner(dad, in: home.family)
        try home.log.setFamilyOwner(gran, in: home.family)

        #expect(try home.log.family(home.family)?.ownerID == dad)
    }

    private func ownerless(_ home: Home) throws -> FieldRecord {
        var record = try #require(try home.log.record(for: RecordRef(familyID: home.family, type: .family, id: home.family.rawValue)))
        record.fields[.ownerID] = .null
        record.fieldModifiedAt[.ownerID] = home.phone.clock.now + 1
        return record
    }

    // MARK: Joining

    @Test("Someone joins with the role picked when they were invited", arguments: MemberRole.allCases)
    func joinsWithPickedRole(_ role: MemberRole) throws {
        let phone = try Phone(member: mum)
        try phone.log.setPendingRole(role, for: "aunt-participant", in: phone.family.id)
        phone.log.currentMemberID = MemberID(rawValue: "aunt")

        let member = try phone.log.joinFamily(phone.family.id, displayName: "Aunt", participantKeys: ["aunt-participant"])

        #expect(member.role == role)
        #expect(try phone.log.role(of: member.id, in: phone.family.id) == role)
    }

    @Test("A role changed before they join is the one they join with")
    func pendingRoleChanges() throws {
        let phone = try Phone(member: mum)
        try phone.log.setPendingRole(.caregiver, for: "aunt", in: phone.family.id)
        try phone.log.setPendingRole(.parent, for: "aunt", in: phone.family.id)
        #expect(try phone.log.pendingRoles(in: phone.family.id) == ["aunt": .parent])
        phone.log.currentMemberID = MemberID(rawValue: "aunt")

        #expect(try phone.log.joinFamily(phone.family.id, displayName: "Aunt").role == .parent)
    }

    @Test("Someone nobody picked a role for joins as a Caregiver, and joining twice changes nothing")
    func joinsAsCaregiver() throws {
        let phone = try Phone(member: mum)
        try phone.log.setPendingRole(.parent, for: "aunt", in: phone.family.id)
        try phone.log.removePendingRole(for: "aunt", in: phone.family.id)
        #expect(try phone.log.pendingRole(for: "aunt", in: phone.family.id) == nil)
        phone.log.currentMemberID = MemberID(rawValue: "aunt")

        let joined = try phone.log.joinFamily(phone.family.id, displayName: "Aunt")
        let again = try phone.log.joinFamily(phone.family.id, displayName: "Auntie", participantKeys: ["aunt"])

        #expect(joined.role == .caregiver)
        #expect(again == joined)
    }

    @Test("Reinviting a removed Parent as a Caregiver gives them Caregiver access, and a later promotion sticks")
    func reinvitedParentGetsPickedCaregiverRole() throws {
        let phone = try Phone(member: mum)
        let family = phone.family.id
        let returning = MemberID(rawValue: "returning")
        try phone.log.setPendingRole(.parent, for: returning.rawValue, in: family)
        phone.log.currentMemberID = returning
        try phone.log.joinFamily(family, displayName: "Returning")

        phone.log.currentMemberID = mum
        try phone.log.validateRemoveMember(returning, from: family)
        try phone.log.removePendingRole(for: returning.rawValue, in: family)
        try phone.log.setPendingRole(.caregiver, for: returning.rawValue, in: family)

        phone.log.currentMemberID = returning
        let rejoined = try phone.log.joinFamily(family, displayName: "Returning")
        #expect(rejoined.role == .caregiver)
        #expect(try phone.log.role(of: returning, in: family) == .caregiver)

        phone.clock.advance(by: .seconds(60))
        phone.log.currentMemberID = mum
        try phone.log.setMemberRole(.parent, for: returning, in: family)

        phone.log.currentMemberID = returning
        let kept = try phone.log.joinFamily(family, displayName: "Returning")
        #expect(kept.role == .parent)
    }

    @Test("Reinviting a Parent who left via a new participantID picks the newer Caregiver PendingRole")
    func reinvitedAfterLeavingGetsNewerPendingRole() throws {
        let phone = try Phone(member: mum)
        let family = phone.family.id
        let returning = MemberID(rawValue: "returning")
        try phone.log.setPendingRole(.parent, for: returning.rawValue, in: family)
        phone.log.currentMemberID = returning
        try phone.log.joinFamily(family, displayName: "Returning")

        phone.clock.advance(by: .seconds(60))
        phone.log.currentMemberID = mum
        try phone.log.setPendingRole(.caregiver, for: "new-participant-id", in: family)

        phone.log.currentMemberID = returning
        let rejoined = try phone.log.joinFamily(family, displayName: "Returning", participantKeys: [returning.rawValue, "new-participant-id"])
        #expect(rejoined.role == .caregiver)
        #expect(try phone.log.role(of: returning, in: family) == .caregiver)
    }

    @Test("Reinviting a promoted Member under the same key with their original role refreshes the invite timestamp")
    func reinviteSamePendingRoleRefreshesTimestamp() throws {
        let phone = try Phone(member: mum)
        let family = phone.family.id
        let returning = MemberID(rawValue: "returning")
        try phone.log.setPendingRole(.caregiver, for: returning.rawValue, in: family)
        phone.log.currentMemberID = returning
        try phone.log.joinFamily(family, displayName: "Returning")

        phone.clock.advance(by: .seconds(60))
        phone.log.currentMemberID = mum
        try phone.log.setMemberRole(.parent, for: returning, in: family)

        phone.clock.advance(by: .seconds(60))
        try phone.log.setPendingRole(.caregiver, for: returning.rawValue, in: family)

        phone.log.currentMemberID = returning
        let rejoined = try phone.log.joinFamily(family, displayName: "Returning")
        #expect(rejoined.role == .caregiver)

        phone.clock.advance(by: .seconds(60))
        phone.log.currentMemberID = mum
        try phone.log.setPendingRole(.parent, for: "other-key", in: family)
        phone.clock.advance(by: .seconds(60))
        try phone.log.setPendingRole(.caregiver, for: returning.rawValue, in: family)
        #expect(try phone.log.pendingRole(for: [returning.rawValue, "other-key"], in: family) == .caregiver)
    }

    // MARK: Permissions

    @Test("What each Member may do matches their role")
    func permissionsMatchRole() throws {
        let home = try Home()
        let mums = try home.log.logDiaperChange(for: home.baby.id, contents: .wet)
        let grans = try home.as(gran).logDiaperChange(for: home.baby.id, contents: .wet)

        let owner = try home.as(mum).permissions(in: home.family)
        #expect(owner.isParent && owner.isFamilyOwner && owner.canDeleteFamily)
        #expect(owner.canEditFamilySetup && owner.canImportOrExport && owner.canManageMembers)
        #expect(owner.canChangeRole(of: dad) && owner.canChangeRole(of: gran) && !owner.canChangeRole(of: mum))
        #expect(owner.canRemove(dad) && owner.canRemove(gran) && !owner.canRemove(mum))
        #expect(owner.canDelete(grans) && owner.canRestore(grans))

        let parent = try home.as(dad).permissions(in: home.family)
        #expect(parent.isParent && !parent.isFamilyOwner && !parent.canDeleteFamily)
        #expect(parent.canEditFamilySetup && parent.canImportOrExport && parent.canManageMembers)
        #expect(parent.canChangeRole(of: dad) && parent.canChangeRole(of: gran) && !parent.canChangeRole(of: mum))
        #expect(!parent.canRemove(dad) && parent.canRemove(gran) && !parent.canRemove(mum))
        #expect(parent.canDelete(mums) && parent.canRestore(mums))

        let caregiver = try home.as(gran).permissions(in: home.family)
        #expect(caregiver.role == .caregiver && !caregiver.isFamilyOwner && !caregiver.canDeleteFamily)
        #expect(!caregiver.canEditFamilySetup && !caregiver.canImportOrExport && !caregiver.canManageMembers)
        #expect(!caregiver.canChangeRole(of: dad) && !caregiver.canChangeRole(of: gran))
        #expect(!caregiver.canRemove(dad) && !caregiver.canRemove(gran))
        #expect(caregiver.canDelete(grans) && !caregiver.canDelete(mums))
        var deletedByMum = grans
        deletedByMum.deletedBy = mum
        #expect(caregiver.canRestore(grans) && !caregiver.canRestore(deletedByMum) && !caregiver.canRestore(mums))
    }

    // MARK: Learning the iCloud Member

    @Test("Adopting an iCloud Member moves ownership, role, and who deleted what")
    func adoptingMovesRoles() throws {
        let local = MemberID(rawValue: "local-gran")
        let iCloud = MemberID(rawValue: "_gran")
        let home = try Home()
        let log = home.as(local)
        try log.joinFamily(home.family, displayName: "Gran")
        let entry = try log.logDiaperChange(for: home.baby.id, contents: .wet)
        try log.deleteEntry(entry.id)

        try log.adoptMemberID(iCloud)

        #expect(try log.member(iCloud, in: home.family)?.role == .caregiver)
        #expect(try log.member(local, in: home.family) == nil)
        #expect(try log.entry(entry.id)?.deletedBy == iCloud)
        try log.restoreEntry(entry.id)

        let owner = try Phone(member: MemberID(rawValue: "local-mum"))
        try owner.log.adoptMemberID(MemberID(rawValue: "_mum"))
        #expect(try owner.log.family(owner.family.id)?.ownerID == MemberID(rawValue: "_mum"))
        #expect(try owner.log.permissions(in: owner.family.id).isFamilyOwner)
    }
}
