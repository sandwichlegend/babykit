import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Import Data")
struct BabylogImportTests {
    private func twoBabyFamily() throws -> (phone: Phone, robin: Baby, wren: Baby) {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let log = phone.log
        try log.saveMember(Member(id: dad, familyID: phone.family.id, displayName: "Dad"))
        try log.updateFamily(phone.family.id) {
            $0.name = "The Robins"
            $0.settings.bottleContentsDefault = .formula
        }
        let robin = try log.addBaby(to: phone.family.id, name: "Robin", birthDate: utc(2026, 1, 5), sex: .female, avatar: .emoji("🦉"))
        let wren = try log.addBaby(to: phone.family.id, name: "Wren", birthDate: utc(2026, 1, 6), sex: .male)
        let bath = try log.createCustomCategory(
            in: phone.family.id, name: "Bath", mode: .timed, iconSymbol: "bathtub.fill", colorName: "blue"
        )
        let tylenol = try log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)

        try log.logDiaperChange(for: robin.id, contents: .wet, at: utc(2026, 3, 9, 6).addingTimeInterval(0.1236))
        try log.log(.sleep(Sleep(start: utc(2026, 3, 9, 10), end: utc(2026, 3, 9, 11, 30))), for: robin.id)
        try log.log(.custom(CustomEntry(categoryID: bath.id, timing: .timed(start: utc(2026, 3, 9, 18), end: utc(2026, 3, 9, 18, 15)))), for: wren.id)
        try log.logDose(tylenol.id, for: robin.id, amount: 2.5, at: utc(2026, 3, 9, 20), notes: "fever")
        try log.log(.diaper(DiaperChange(at: utc(2026, 3, 9, 16), contents: .dirty)), for: wren.id, isImported: true)
        log.currentMemberID = dad
        try log.log(.bottle(BottleFeed(at: utc(2026, 3, 9, 8), amount: Volume(milliliters: 90))), for: wren.id)
        let mistake = try log.logDiaperChange(for: wren.id, contents: .wet, at: utc(2026, 3, 9, 15))
        try log.deleteEntry(mistake.id)
        log.currentMemberID = mum
        return (phone, robin, wren)
    }

    private func exported(_ phone: Phone) throws -> FamilyArchive {
        try FamilyArchive.decode(try phone.log.exportZip(of: phone.family.id))
    }

    private func babylog(_ source: ImportSource) throws -> FamilyArchive {
        guard case .babylog(let archive) = source else { throw ImportFileError.unrecognizedFile }
        return archive
    }

    @Test("A babylog Export zip is read as babylog, though it holds spreadsheets named like Mango's")
    func detectsBabylogZip() throws {
        let (phone, _, _) = try twoBabyFamily()
        let zip = try phone.log.exportZip(of: phone.family.id)
        let names = try ZipArchive(zip).files.keys

        let archive = try babylog(try ImportSource.detect(zip))

        #expect(names.contains("Sleep.csv"))
        #expect(archive.family.name == "The Robins")
    }

    @Test("A babylog zip with Notes and Sleep sheets is babylog, not Mango")
    func detectsBabylogBeforeMango() throws {
        let (phone, _, _) = try twoBabyFamily()
        let json = try phone.log.archive(of: phone.family.id).encoded()
        let zip = ZipArchive.make([("Notes.csv", Data("Time,Notes\n".utf8)), ("Sleep.csv", Data("Time,Duration\n".utf8)), (FamilyArchive.fileName, json)])

        #expect(try babylog(try ImportSource.detect(zip)).babies.count == 2)
    }

    @Test("The JSON file on its own is read as babylog")
    func detectsJSON() throws {
        let (phone, _, _) = try twoBabyFamily()

        let archive = try babylog(try ImportSource.detect(try phone.log.archive(of: phone.family.id).encoded()))

        #expect(archive.babies.map(\.name) == ["Robin", "Wren"])
    }

    @Test("Finder's __MACOSX copies and ._ resource forks are not the JSON file")
    func skipsResourceForks() throws {
        let (phone, _, _) = try twoBabyFamily()
        let json = try phone.log.archive(of: phone.family.id).encoded()
        let fork = Data([0x00, 0x05, 0x16, 0x07])
        let wrapped = ZipArchive.make([
            ("__MACOSX/babylog Export/._babylog-family.json", fork),
            ("babylog Export/._babylog-family.json", fork),
            ("babylog Export/babylog-family.json", json),
        ])
        let mango = ZipArchive.make([("__MACOSX/babylog-family.json", fork), ("Sleep.csv", Data("Time,Duration\n2026-03-09 10:00,1:30\n".utf8))])

        #expect(try babylog(try ImportSource.detect(wrapped)).family.name == "The Robins")
        guard case .mango = try ImportSource.detect(mango) else {
            Issue.record("A zip whose only JSON file is a resource fork should be read as Mango")
            return
        }
    }

    @Test("Mango's export zip is read as Mango")
    func detectsMango() throws {
        let url = try #require(Bundle.module.url(forResource: "mango-synthetic", withExtension: "zip", subdirectory: "Fixtures"))

        guard case .mango = try ImportSource.detect(try Data(contentsOf: url)) else {
            Issue.record("Expected a Mango export")
            return
        }
    }

    @Test("A newer babylog Export says so, in a zip or on its own")
    func newerVersion() throws {
        let phone = try twoBabyFamily().phone
        var archive = try phone.log.archive(of: phone.family.id)
        archive.version = FamilyArchive.currentVersion + 1
        let json = try archive.encoded()

        #expect(throws: FamilyArchiveError.newerVersion(FamilyArchive.currentVersion + 1)) { try ImportSource.detect(json) }
        #expect(throws: FamilyArchiveError.newerVersion(FamilyArchive.currentVersion + 1)) {
            try ImportSource.detect(ZipArchive.make([(FamilyArchive.fileName, json)]))
        }
    }

    @Test("A damaged babylog Export reports the damage rather than calling it unrecognized")
    func damagedExport() throws {
        let json = """
        {
          "format": "babylog.family", "version": 7, "exportedAt": "2026-03-10T09:00:00Z",
          "family": {"id": "f", "name": "Imported", "settings": {"timerLimits": {}}},
          "members": [], "customCategories": [], "medications": [],
          "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male"}],
          "entries": [{"id": "e", "babyID": "b", "kind": "measurement", "loggedBy": "m", "createdAt": "2026-03-10T09:00:00Z",
                       "details": {"at": "2026-03-10T09:00:00Z", "kind": "weight", "value": 9, "unit": "lb"}}]
        }
        """

        #expect(throws: FamilyArchiveError.wrongUnit("lb")) { try ImportSource.detect(Data(json.utf8)) }
    }

    @Test("A file that is neither export is unrecognized", arguments: [
        Data("hello".utf8),
        Data(#"{"format": "something.else", "version": 1}"#.utf8),
        ZipArchive.make([("photo.jpg", Data([0xFF, 0xD8]))]),
    ])
    func unrecognized(data: Data) {
        #expect(throws: ImportFileError.unrecognizedFile) { try ImportSource.detect(data) }
    }

    @Test("Into an empty Family, an Export comes back whole: name, settings, Members, Default doses, and Trash")
    func restoresEmptyFamily() throws {
        let (original, _, _) = try twoBabyFamily()
        let archive = try exported(original)
        let phone = try Phone(now: utc(2026, 3, 11, 9))

        let plan = try phone.log.planBabylogImport(archive, into: phone.family.id)
        let summary = try phone.log.importBabylog(plan)

        #expect(plan.babies.map(\.target) == [.newBaby, .newBaby])
        #expect(summary.restoredFamilySettings)
        #expect(summary.createdBabies == ["Robin", "Wren"])
        #expect(summary.imported == 6 && summary.trashedImported == 1)
        #expect(summary.kinds.map(\.kind) == [.diaper, .bottle, .sleep, .custom, .dose])
        let restored = try phone.log.archive(of: phone.family.id)
        #expect(restored.withoutIDs == archive.withoutIDs)
        #expect(try phone.log.family(phone.family.id)?.settings.bottleContentsDefault == .formula)
        #expect(try phone.log.members(in: phone.family.id).map(\.id).sorted { $0.rawValue < $1.rawValue } == [dad, mum])
    }

    @Test("Into a Family with data, an Export adds what's missing and keeps the Family's settings and Default doses")
    func mergesWithoutClobbering() throws {
        let (original, _, _) = try twoBabyFamily()
        let archive = try exported(original)
        let phone = try Phone(now: utc(2026, 3, 11, 9))
        let robin = try phone.log.addBaby(to: phone.family.id, name: " robin ", birthDate: utc(2026, 1, 5, 7), sex: .female)
        try phone.log.updateFamily(phone.family.id) { $0.settings.bottleContentsDefault = .breastMilk }
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "tylenol", unit: .milliliters)
        try phone.log.setDefaultDose(5, of: tylenol.id, for: robin.id)

        let summary = try phone.log.importBabylog(archive, into: phone.family.id)

        #expect(!summary.restoredFamilySettings)
        #expect(summary.createdBabies == ["Wren"])
        #expect(summary.createdMedications.isEmpty && summary.createdCategories == ["Bath"])
        let importedBath = try #require(try phone.log.customCategories(in: phone.family.id).first { $0.name == "Bath" })
        #expect(importedBath.iconSymbol == "bathtub.fill")
        #expect(importedBath.colorName == "blue")
        #expect(summary.trashedImported == 0)
        #expect(try phone.log.family(phone.family.id)?.name == "Home")
        #expect(try phone.log.family(phone.family.id)?.settings.bottleContentsDefault == .breastMilk)
        #expect(try phone.log.defaultDose(of: tylenol.id, for: robin.id) == 5)
        #expect(try phone.log.entries(for: robin.id).count == 3)
        #expect(try phone.log.trash(in: phone.family.id).isEmpty)
        #expect(try phone.log.members(in: phone.family.id).contains { $0.id == dad })
    }

    @Test("Importing an Export back into its own Family adds nothing")
    func idempotentSameFamily() throws {
        let (phone, _, _) = try twoBabyFamily()
        let archive = try exported(phone)

        let plan = try phone.log.planBabylogImport(archive, into: phone.family.id)

        #expect(plan.babies.map(\.target) == archive.babies.map { .existing(BabyID(rawValue: $0.id)) })
        #expect(plan.summary.imported == 0 && plan.summary.alreadyImported == 6)
        #expect(!plan.summary.hasChanges)
    }

    @Test("Importing the same Export into another Family twice adds it once, times kept to the millisecond")
    func idempotentAcrossFamilies() throws {
        let (original, _, _) = try twoBabyFamily()
        let archive = try exported(original)
        let phone = try Phone(now: utc(2026, 3, 11, 9))
        _ = try phone.addBaby("Someone else")

        let first = try phone.log.importBabylog(archive, into: phone.family.id)
        let second = try phone.log.planBabylogImport(archive, into: phone.family.id)

        #expect(first.imported == 6)
        #expect(second.babies.allSatisfy { if case .existing = $0.target { true } else { false } })
        #expect(second.summary.imported == 0 && second.summary.alreadyImported == 6)
        #expect(!second.summary.hasChanges)
    }

    @Test("Two identical Entries in the same second both import, and both match on the next import")
    func sameSecondDuplicates() throws {
        let original = try Phone()
        let kit = try original.addBaby("Kit")
        try original.log.logDiaperChange(for: kit.id, contents: .wet, at: utc(2026, 3, 9, 6))
        try original.log.logDiaperChange(for: kit.id, contents: .wet, at: utc(2026, 3, 9, 6))
        let archive = try exported(original)
        let phone = try Phone()
        _ = try phone.addBaby("Someone else")

        let first = try phone.log.importBabylog(archive, into: phone.family.id)
        let second = try phone.log.planBabylogImport(archive, into: phone.family.id)

        #expect(first.imported == 2)
        #expect(second.summary.imported == 0 && second.summary.alreadyImported == 2)
    }

    @Test("An Entry in the Family's Trash stays there when the Export that has it is imported again")
    func respectsTrash() throws {
        let (phone, robin, _) = try twoBabyFamily()
        let archive = try exported(phone)
        let sleep = try #require(try phone.log.entries(for: robin.id, kind: .sleep).first)
        try phone.log.deleteEntry(sleep.id)

        let summary = try phone.log.importBabylog(archive, into: phone.family.id)

        #expect(summary.imported == 0)
        #expect(try phone.log.entries(for: robin.id, kind: .sleep).isEmpty)
    }

    @Test("Each Baby matches by name, sex, and birth date, and a picked target overrides the match")
    func babyTargets() throws {
        let (original, robin, wren) = try twoBabyFamily()
        let archive = try exported(original)
        let phone = try Phone()
        let robyn = try phone.log.addBaby(to: phone.family.id, name: "ROBIN", birthDate: utc(2026, 1, 5, 12), sex: .female)
        try phone.log.addBaby(to: phone.family.id, name: "Wren", birthDate: utc(2026, 1, 6), sex: .female)

        let targets = try phone.log.defaultBabyTargets(for: archive, in: phone.family.id)
        let plan = try phone.log.planBabylogImport(archive, into: phone.family.id, targets: [wren.id.rawValue: .existing(robyn.id)])

        #expect(targets == [robin.id.rawValue: .existing(robyn.id), wren.id.rawValue: .newBaby])
        #expect(plan.babies.map(\.resolvedID) == [robyn.id, robyn.id])
        #expect(plan.summary.createdBabies.isEmpty)
        #expect(plan.entries(of: .bottle).map(\.babyID) == [robyn.id])
        #expect(plan.babyName(robyn.id) == "ROBIN")
        #expect(throws: StoreError.notFound(.baby, id: "nobody")) {
            try phone.log.planBabylogImport(archive, into: phone.family.id, targets: [robin.id.rawValue: .existing(BabyID(rawValue: "nobody"))])
        }
    }

    @Test("A Baby from another Family that happens to share an ID with a different Baby here does not merge by ID")
    func crossFamilyIDCollisionDoesNotMerge() throws {
        let (original, robin, _) = try twoBabyFamily()
        var archive = try exported(original)
        archive.babies[0].name = "Juniper"
        let phone = try Phone()
        _ = try phone.log.addBaby(id: robin.id, to: phone.family.id, name: "Robin", birthDate: utc(2026, 1, 5), sex: .female)

        let targets = try phone.log.defaultBabyTargets(for: archive, in: phone.family.id)

        #expect(targets[robin.id.rawValue] == .newBaby)
    }

    @Test("A Dose of a Medication the Family keeps in another unit keeps its amount in the notes, not the number")
    func medicationUnitMismatch() throws {
        let (original, robin, _) = try twoBabyFamily()
        let archive = try exported(original)
        let phone = try Phone()
        let baby = try phone.log.addBaby(to: phone.family.id, name: "Robin", birthDate: utc(2026, 1, 5), sex: .female)
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milligrams)

        let plan = try phone.log.planBabylogImport(archive, into: phone.family.id)
        try phone.log.importBabylog(plan)

        #expect(plan.babies.first { $0.id == robin.id.rawValue }?.resolvedID == baby.id)
        let dose = try #require(try phone.log.entries(for: baby.id, kind: .dose).first)
        #expect(dose.payload == .dose(Dose(medicationID: tylenol.id, at: utc(2026, 3, 9, 20))))
        #expect(dose.notes == "2.5 ml · fever")
        #expect(plan.medicationName(tylenol.id) == "Tylenol")
        #expect(try phone.log.defaultDose(of: tylenol.id, for: baby.id) == nil)
        #expect(try phone.log.planBabylogImport(archive, into: phone.family.id).summary.imported == 0)
    }

    @Test("Entries keep who logged them, when, and whether they came from another app")
    func keepsProvenance() throws {
        let (original, _, wren) = try twoBabyFamily()
        let archive = try exported(original)
        let phone = try Phone(now: utc(2026, 3, 11, 9))

        try phone.log.importBabylog(archive, into: phone.family.id)

        let imported = try #require(try phone.log.babies(in: phone.family.id).first { $0.name == wren.name })
        let entries = try phone.log.entries(for: imported.id)
        #expect(entries.filter(\.isImported).map(\.payload) == [.diaper(DiaperChange(at: utc(2026, 3, 9, 16), contents: .dirty))])
        #expect(entries.first { $0.kind == .bottle }?.loggedBy == dad)
        #expect(entries.allSatisfy { $0.createdAt == utc(2026, 3, 10, 9) })
    }

    @Test("A file with a broken reference is refused before anything is written")
    func validatesUpfront() throws {
        let (original, _, _) = try twoBabyFamily()
        var archive = try exported(original)
        archive.entries[archive.entries.count - 1].babyID = "ghost"
        let phone = try Phone()

        #expect(throws: FamilyArchiveError.unknownBaby("ghost")) { try phone.log.importBabylog(archive, into: phone.family.id) }
        #expect(try phone.log.babies(in: phone.family.id).isEmpty)
    }

    @Test("Re-importing an Export with a deleted Custom category into another Family skips duplicates")
    func deletedCustomCategoryAcrossFamilies() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let bath = try original.log.createCustomCategory(in: original.family.id, name: "Bath", mode: .timed)
        try original.log.log(.custom(CustomEntry(categoryID: bath.id, timing: .timed(start: utc(2026, 3, 9, 18), end: utc(2026, 3, 9, 18, 15)))), for: robin.id)
        try original.log.deleteCustomCategory(bath.id)
        let archive = try exported(original)

        let populated = try Phone(now: utc(2026, 3, 11, 9))
        _ = try populated.addBaby("Someone else")
        let first = try populated.log.importBabylog(archive, into: populated.family.id)
        let second = try populated.log.planBabylogImport(archive, into: populated.family.id)
        #expect(first.imported == 1 && first.createdCategories == ["Bath"])
        #expect(second.summary.imported == 0 && second.summary.alreadyImported == 1)
        #expect(second.summary.createdCategories.isEmpty && !second.summary.hasChanges)

        let empty = try Phone(now: utc(2026, 3, 11, 9))
        try empty.log.importBabylog(archive, into: empty.family.id)
        let afterRestore = try empty.log.planBabylogImport(archive, into: empty.family.id)
        #expect(afterRestore.summary.imported == 0 && afterRestore.summary.alreadyImported == 1)
        #expect(afterRestore.summary.createdCategories.isEmpty && !afterRestore.summary.hasChanges)
    }

    @Test("Re-importing an Export with both a deleted and a live Custom category of the same name skips duplicates")
    func deletedAndLiveCustomCategorySameName() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let oldBath = try original.log.createCustomCategory(in: original.family.id, name: "Bath", mode: .timed)
        try original.log.log(.custom(CustomEntry(categoryID: oldBath.id, timing: .timed(start: utc(2026, 3, 8, 18), end: utc(2026, 3, 8, 18, 15)))), for: robin.id)
        try original.log.deleteCustomCategory(oldBath.id)
        original.clock.advance(by: .seconds(60))
        let newBath = try original.log.createCustomCategory(in: original.family.id, name: "Bath", mode: .timed)
        try original.log.log(.custom(CustomEntry(categoryID: newBath.id, timing: .timed(start: utc(2026, 3, 9, 18), end: utc(2026, 3, 9, 18, 15)))), for: robin.id)
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        let first = try phone.log.importBabylog(archive, into: phone.family.id)
        let second = try phone.log.planBabylogImport(archive, into: phone.family.id)

        #expect(first.imported == 2)
        #expect(second.summary.imported == 0 && second.summary.alreadyImported == 2)
        #expect(second.summary.createdCategories.isEmpty && !second.summary.hasChanges)
    }

    @Test("Timestamps across millisecond boundaries and double round-trips still deduplicate", arguments: [0.123, 0.1239995, 0.9999995])
    func subMillisecondBoundaryDeduplicates(fraction: Double) throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        try original.log.logDiaperChange(for: robin.id, contents: .wet, at: utc(2026, 3, 9, 6).addingTimeInterval(fraction))
        let firstExport = try exported(original)

        let secondPhone = try Phone(now: utc(2026, 3, 11, 9))
        let secondRobin = try secondPhone.addBaby("Robin")
        try secondPhone.log.logDiaperChange(for: secondRobin.id, contents: .wet, at: utc(2026, 3, 9, 6).addingTimeInterval(fraction))
        let plan = try secondPhone.log.planBabylogImport(firstExport, into: secondPhone.family.id)

        #expect(plan.summary.imported == 0 && plan.summary.alreadyImported == 1 && !plan.summary.hasChanges)

        let thirdPhone = try Phone(now: utc(2026, 3, 12, 9))
        try thirdPhone.log.importBabylog(firstExport, into: thirdPhone.family.id)
        let secondExport = try exported(thirdPhone)
        let recheck = try secondPhone.log.planBabylogImport(secondExport, into: secondPhone.family.id)
        #expect(recheck.summary.imported == 0 && recheck.summary.alreadyImported == 1)
    }

    @Test("An Export that only adds a missing Default dose reports changes and adds it")
    func defaultDoseOnlyImportHasChanges() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let tylenol = try original.log.createMedication(in: original.family.id, name: "Tylenol", unit: .milliliters)
        try original.log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        let localRobin = try phone.addBaby("Robin")
        let localTylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)

        let plan = try phone.log.planBabylogImport(archive, into: phone.family.id)
        #expect(plan.summary.imported == 0 && plan.summary.addedDefaultDoses == 1 && plan.summary.hasChanges)

        let summary = try phone.log.importBabylog(plan)
        #expect(summary.addedDefaultDoses == 1)
        #expect(try phone.log.defaultDose(of: localTylenol.id, for: localRobin.id) == 2.5)
        #expect(try !phone.log.planBabylogImport(archive, into: phone.family.id).summary.hasChanges)
    }

    @Test("Confirming a stale preview does not overwrite a Default dose or Family settings added after previewing")
    func stalePreviewPreservesNewerData() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        try original.log.updateFamily(original.family.id) { $0.name = "Old Name" }
        let tylenol = try original.log.createMedication(in: original.family.id, name: "Tylenol", unit: .milliliters)
        try original.log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        let localRobin = try phone.addBaby("Robin")
        let localTylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        let dosePlan = try phone.log.planBabylogImport(archive, into: phone.family.id)
        try phone.log.setDefaultDose(5, of: localTylenol.id, for: localRobin.id)

        let doseSummary = try phone.log.importBabylog(dosePlan)
        #expect(doseSummary.addedDefaultDoses == 0)
        #expect(try phone.log.defaultDose(of: localTylenol.id, for: localRobin.id) == 5)

        let emptyPhone = try Phone(now: utc(2026, 3, 11, 9))
        let emptyPlan = try emptyPhone.log.planBabylogImport(archive, into: emptyPhone.family.id)
        try emptyPhone.log.updateFamily(emptyPhone.family.id) { $0.name = "Synced Family" }
        _ = try emptyPhone.addBaby("Synced Baby")

        let emptySummary = try emptyPhone.log.importBabylog(emptyPlan)
        #expect(!emptySummary.restoredFamilySettings)
        #expect(try emptyPhone.log.family(emptyPhone.family.id)?.name == "Synced Family")
    }

    @Test("Confirming a stale empty-Family preview after another device restores the same Export adds nothing")
    func staleEmptyPreviewAfterConcurrentRestore() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        try original.log.logDiaperChange(for: robin.id, contents: .wet, at: utc(2026, 3, 9, 6))
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        let stalePlan = try phone.log.planBabylogImport(archive, into: phone.family.id)
        try phone.log.importBabylog(archive, into: phone.family.id)

        let summary = try phone.log.importBabylog(stalePlan)
        #expect(!summary.hasChanges && summary.imported == 0 && summary.createdBabies.isEmpty)
        #expect(try phone.log.babies(in: phone.family.id).count == 1)
        #expect(try phone.log.entries(for: try #require(try phone.log.babies(in: phone.family.id).first).id).count == 1)
    }

    @Test("Confirming a stale same-Family preview does not overwrite a Baby or Entry that arrived meanwhile")
    func staleSameFamilyPreviewPreservesSyncedRecords() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let entry = try original.log.logDiaperChange(for: robin.id, contents: .wet, at: utc(2026, 3, 9, 6), notes: "old note")
        let archive = try exported(original)

        let newer = BabyLog(container: try BabyLog.inMemoryContainer(), clock: FakeClock(now: utc(2026, 3, 11, 9)), currentMemberID: mum)
        try newer.apply(remote: try original.log.records(in: original.family.id))
        try newer.updateBaby(robin.id) { $0.name = "Robin Newer" }
        try newer.updateEntry(entry.id) { $0.notes = "newer synced note" }

        let phone = BabyLog(container: try BabyLog.inMemoryContainer(), clock: FakeClock(now: utc(2026, 3, 11, 10)), currentMemberID: mum)
        let familyRecord = try #require(try original.log.record(for: RecordRef(familyID: original.family.id, type: .family, id: original.family.id.rawValue)))
        let memberRecord = try #require(try original.log.record(for: RecordRef(familyID: original.family.id, type: .member, id: mum.rawValue)))
        try phone.apply(remote: [familyRecord, memberRecord])
        let stalePlan = try phone.planBabylogImport(archive, into: original.family.id)
        try phone.apply(remote: try newer.records(in: original.family.id))

        let summary = try phone.importBabylog(stalePlan)
        #expect(!summary.hasChanges && summary.imported == 0)
        #expect(try phone.baby(robin.id)?.name == "Robin Newer")
        #expect(try phone.entry(entry.id)?.notes == "newer synced note")
    }

    @Test("A Custom entry whose matched category uses another unit moves its value into notes instead of changing unit")
    func customCategoryUnitMismatch() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let celsius = try original.log.createCustomCategory(in: original.family.id, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°C")
        try original.log.logCustomMoment(celsius.id, for: robin.id, value: 37, at: utc(2026, 3, 9, 13), notes: "before nap")
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        let localRobin = try phone.addBaby("Robin")
        let fahrenheit = try phone.log.createCustomCategory(in: phone.family.id, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°F")

        try phone.log.importBabylog(archive, into: phone.family.id)

        let entry = try #require(try phone.log.entries(for: localRobin.id, kind: .custom).first)
        #expect(entry.payload == .custom(CustomEntry(categoryID: fahrenheit.id, timing: .moment(at: utc(2026, 3, 9, 13)), value: nil)))
        #expect(entry.notes == "37 °C · before nap")
        #expect(try !phone.log.planBabylogImport(archive, into: phone.family.id).summary.hasChanges)
    }

    @Test("An unused deleted Custom category with an earlier ID does not steal the match of a used deleted category")
    func unusedDeletedCategoryDoesNotStealMatch() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let unused = try original.log.createCustomCategory(in: original.family.id, name: "Bath", mode: .timed)
        try original.log.deleteCustomCategory(unused.id)
        original.clock.advance(by: .seconds(60))
        let used = try original.log.createCustomCategory(in: original.family.id, name: "Bath", mode: .timed)
        try original.log.log(.custom(CustomEntry(categoryID: used.id, timing: .timed(start: utc(2026, 3, 9, 18), end: utc(2026, 3, 9, 18, 15)))), for: robin.id)
        try original.log.deleteCustomCategory(used.id)
        var archive = try exported(original)
        // Put the unused category first so deterministic sorting tests exact matching over order.
        archive.customCategories.sort { ($0.id == unused.id.rawValue ? 0 : 1) < ($1.id == unused.id.rawValue ? 0 : 1) }

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        _ = try phone.addBaby("Someone else")
        let first = try phone.log.importBabylog(archive, into: phone.family.id)
        let second = try phone.log.planBabylogImport(archive, into: phone.family.id)

        #expect(first.imported == 1 && first.createdCategories == ["Bath"])
        #expect(second.summary.imported == 0 && second.summary.alreadyImported == 1)
        #expect(second.summary.createdCategories.isEmpty && !second.summary.hasChanges)
    }

    @Test("Two same-named Medications from offline sync deduplicate on re-import into another Family")
    func duplicateNamedMedicationsDeduplicate() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let offline = BabyLog(container: try BabyLog.inMemoryContainer(), clock: FakeClock(now: utc(2026, 3, 10, 9)), currentMemberID: dad)
        try offline.apply(remote: try original.log.records(in: original.family.id))
        let medA = try original.log.createMedication(in: original.family.id, name: "Tylenol", unit: .milliliters)
        let medB = try offline.createMedication(in: original.family.id, name: "Tylenol", unit: .milligrams)
        try original.log.apply(remote: try offline.records(in: original.family.id))
        try original.log.logDose(medA.id, for: robin.id, amount: 2.5, at: utc(2026, 3, 9, 10))
        try original.log.logDose(medB.id, for: robin.id, amount: 160, at: utc(2026, 3, 9, 14))
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        let first = try phone.log.importBabylog(archive, into: phone.family.id)
        let second = try phone.log.planBabylogImport(archive, into: phone.family.id)

        #expect(first.imported == 2 && first.createdMedications.count == 2)
        #expect(second.summary.imported == 0 && second.summary.alreadyImported == 2)
        #expect(second.summary.createdMedications.isEmpty && !second.summary.hasChanges)
    }

    @Test("A unitless Custom entry matched to a unit-bearing category moves its value into notes instead of attaching the unit")
    func unitlessCustomCategoryMatchedToUnitCategory() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let unitless = try original.log.createCustomCategory(in: original.family.id, name: "Reading", mode: .moment, tracksNumber: true)
        try original.log.logCustomMoment(unitless.id, for: robin.id, value: 3, at: utc(2026, 3, 9, 13), notes: "bedtime")
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        let localRobin = try phone.addBaby("Robin")
        let minutes = try phone.log.createCustomCategory(in: phone.family.id, name: "Reading", mode: .moment, tracksNumber: true, unit: "min")

        try phone.log.importBabylog(archive, into: phone.family.id)

        let entry = try #require(try phone.log.entries(for: localRobin.id, kind: .custom).first)
        #expect(entry.payload == .custom(CustomEntry(categoryID: minutes.id, timing: .moment(at: utc(2026, 3, 9, 13)), value: nil)))
        #expect(entry.notes == "3 · bedtime")
        #expect(try !phone.log.planBabylogImport(archive, into: phone.family.id).summary.hasChanges)
    }

    @Test("Re-importing after editing a matched Custom category's unit still skips already imported Entries")
    func reimportAfterCustomCategoryUnitEdit() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let celsius = try original.log.createCustomCategory(in: original.family.id, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°C")
        try original.log.logCustomMoment(celsius.id, for: robin.id, value: 37, at: utc(2026, 3, 9, 13))
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        _ = try phone.addBaby("Robin")
        try phone.log.importBabylog(archive, into: phone.family.id)
        let imported = try #require(try phone.log.customCategories(in: phone.family.id).first { $0.name == "Temperature" })
        try phone.log.updateCustomCategory(imported.id) { $0.unit = "°F" }

        let second = try phone.log.planBabylogImport(archive, into: phone.family.id)
        #expect(second.summary.imported == 0 && second.summary.alreadyImported == 1 && !second.summary.hasChanges)
    }

    @Test("Two deleted Custom categories deleted in the same second with different units deduplicate regardless of archive order")
    func deletedCategoriesSameSecondDifferentUnits() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let celsius = try original.log.createCustomCategory(in: original.family.id, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°C")
        let fahrenheit = try original.log.createCustomCategory(in: original.family.id, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°F")
        try original.log.logCustomMoment(celsius.id, for: robin.id, value: 37, at: utc(2026, 3, 9, 13))
        try original.log.logCustomMoment(fahrenheit.id, for: robin.id, value: 98.6, at: utc(2026, 3, 9, 14))
        try original.log.deleteCustomCategory(celsius.id)
        try original.log.deleteCustomCategory(fahrenheit.id)
        let archive = try exported(original)
        var reversed = archive
        reversed.customCategories.reverse()

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        let first = try phone.log.importBabylog(archive, into: phone.family.id)
        let forward = try phone.log.planBabylogImport(archive, into: phone.family.id)
        let backward = try phone.log.planBabylogImport(reversed, into: phone.family.id)

        #expect(first.imported == 2)
        #expect(forward.summary.imported == 0 && forward.summary.alreadyImported == 2 && !forward.summary.hasChanges)
        #expect(backward.summary.imported == 0 && backward.summary.alreadyImported == 2 && !backward.summary.hasChanges)
    }

    @Test("Re-importing after editing a mismatched Custom category unit to match skips already imported Entries")
    func reimportAfterMismatchedUnitBecomesMatching() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let celsius = try original.log.createCustomCategory(in: original.family.id, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°C")
        try original.log.logCustomMoment(celsius.id, for: robin.id, value: 37, at: utc(2026, 3, 9, 13))
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        _ = try phone.addBaby("Robin")
        let local = try phone.log.createCustomCategory(in: phone.family.id, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°F")
        try phone.log.importBabylog(archive, into: phone.family.id)
        try phone.log.updateCustomCategory(local.id) { $0.unit = "°C" }

        let second = try phone.log.planBabylogImport(archive, into: phone.family.id)
        #expect(second.summary.imported == 0 && second.summary.alreadyImported == 1 && !second.summary.hasChanges)
    }

    @Test("Preserving a small numeric value in notes keeps up to six decimal places")
    func preservedNoteValueKeepsSixDecimals() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let grams = try original.log.createCustomCategory(in: original.family.id, name: "Supplement", mode: .moment, tracksNumber: true, unit: "g")
        try original.log.logCustomMoment(grams.id, for: robin.id, value: 0.0004, at: utc(2026, 3, 9, 13))
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        let localRobin = try phone.addBaby("Robin")
        _ = try phone.log.createCustomCategory(in: phone.family.id, name: "Supplement", mode: .moment, tracksNumber: true, unit: "mg")
        try phone.log.importBabylog(archive, into: phone.family.id)

        let entry = try #require(try phone.log.entries(for: localRobin.id, kind: .custom).first)
        #expect(entry.notes == "0.0004 g")
    }

    @Test("An unused archived Medication with a Default dose does not attach its Default dose to a live same-named Medication on re-import")
    func unusedArchivedMedicationDoesNotAttachDefaultDose() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let offline = BabyLog(container: try BabyLog.inMemoryContainer(), clock: FakeClock(now: utc(2026, 3, 10, 9)), currentMemberID: dad)
        try offline.apply(remote: try original.log.records(in: original.family.id))
        let archived = try original.log.createMedication(in: original.family.id, name: "Tylenol", unit: .milliliters)
        try original.log.setDefaultDose(2.5, of: archived.id, for: robin.id)
        try original.log.archiveMedication(archived.id)
        let live = try offline.createMedication(in: original.family.id, name: "Tylenol", unit: .milliliters)
        try original.log.apply(remote: try offline.records(in: original.family.id))
        try original.log.logDose(live.id, for: robin.id, amount: 5, at: utc(2026, 3, 9, 10))
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        _ = try phone.addBaby("Someone else")
        let first = try phone.log.importBabylog(archive, into: phone.family.id)
        let second = try phone.log.planBabylogImport(archive, into: phone.family.id)

        #expect(first.imported == 1 && first.addedDefaultDoses == 0)
        #expect(second.summary.imported == 0 && second.summary.alreadyImported == 1 && second.summary.addedDefaultDoses == 0 && !second.summary.hasChanges)
    }

    @Test("Independently logged Entries with the same number in different units are not treated as duplicates")
    func differentUnitsAreNotFalseDuplicates() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let grams = try original.log.createCustomCategory(in: original.family.id, name: "Supplement", mode: .moment, tracksNumber: true, unit: "g")
        try original.log.logCustomMoment(grams.id, for: robin.id, value: 2, at: utc(2026, 3, 9, 10))
        let medML = try original.log.createMedication(in: original.family.id, name: "Tylenol", unit: .milliliters)
        try original.log.logDose(medML.id, for: robin.id, amount: 2, at: utc(2026, 3, 9, 10))
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let localRobin = try phone.addBaby("Robin")
        let mg = try phone.log.createCustomCategory(in: phone.family.id, name: "Supplement", mode: .moment, tracksNumber: true, unit: "mg")
        try phone.log.logCustomMoment(mg.id, for: localRobin.id, value: 2, at: utc(2026, 3, 9, 10))
        let medMG = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milligrams)
        try phone.log.logDose(medMG.id, for: localRobin.id, amount: 2, at: utc(2026, 3, 9, 10))

        let summary = try phone.log.importBabylog(archive, into: phone.family.id)
        #expect(summary.imported == 2 && summary.alreadyImported == 0)
        let customEntries = try phone.log.entries(for: localRobin.id, kind: .custom)
        let doseEntries = try phone.log.entries(for: localRobin.id, kind: .dose)
        #expect(customEntries.count == 2 && Set(customEntries.map(\.notes)) == ["", "2 g"])
        #expect(doseEntries.count == 2 && Set(doseEntries.map(\.notes)) == ["", "2 ml"])
        #expect(try !phone.log.planBabylogImport(archive, into: phone.family.id).summary.hasChanges)
    }

    @Test("Editing an imported Entry or renaming an imported Baby in another Family still skips duplicates on re-import")
    func editedEntryAndRenamedBabyDeduplicateAcrossFamilies() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        try original.log.log(.sleep(Sleep(start: utc(2026, 3, 9, 10), end: utc(2026, 3, 9, 11, 30))), for: robin.id)
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        _ = try phone.addBaby("Someone else")
        let first = try phone.log.importBabylog(archive, into: phone.family.id)
        #expect(first.imported == 1 && first.createdBabies == ["Robin"])

        let importedBaby = try #require(try phone.log.babies(in: phone.family.id).first { $0.name == "Robin" })
        try phone.log.updateBaby(importedBaby.id) { $0.name = "Robin G" }
        let importedSleep = try #require(try phone.log.entries(for: importedBaby.id, kind: .sleep).first)
        try phone.log.updateEntry(importedSleep.id) { $0.notes = "slept well" }

        let second = try phone.log.planBabylogImport(archive, into: phone.family.id)
        #expect(second.babies.first?.target == .existing(importedBaby.id))
        #expect(second.summary.imported == 0 && second.summary.alreadyImported == 1 && second.summary.createdBabies.isEmpty && !second.summary.hasChanges)
    }

    @Test("Renaming a pre-existing Baby after merging another Family's Export into it still matches that Baby on re-import")
    func renamedPreexistingBabyDeduplicatesOnReimport() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        try original.log.logDiaperChange(for: robin.id, contents: .wet, at: utc(2026, 3, 9, 6))
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        let localRobin = try phone.addBaby("Robin")
        let first = try phone.log.importBabylog(archive, into: phone.family.id)
        #expect(first.imported == 1 && first.createdBabies.isEmpty)

        try phone.log.updateBaby(localRobin.id) { $0.name = "Robin G" }

        let second = try phone.log.planBabylogImport(archive, into: phone.family.id)
        #expect(second.babies.first?.target == .existing(localRobin.id))
        #expect(second.summary.imported == 0 && second.summary.alreadyImported == 1 && second.summary.createdBabies.isEmpty && !second.summary.hasChanges)
    }

    @Test("Re-importing after merging two archived Babies into one existing Baby remembers both targets")
    func manyToOneBabyMergeDeduplicatesOnReimport() throws {
        let (original, robin, wren) = try twoBabyFamily()
        let archive = try exported(original)

        let phone = try Phone(now: utc(2026, 3, 11, 9))
        let local = try phone.addBaby("Local")
        let first = try phone.log.importBabylog(
            archive,
            into: phone.family.id,
            targets: [robin.id.rawValue: .existing(local.id), wren.id.rawValue: .existing(local.id)]
        )
        #expect(first.imported == 6 && first.createdBabies.isEmpty)

        let second = try phone.log.planBabylogImport(archive, into: phone.family.id)
        #expect(second.babies.map(\.target) == [.existing(local.id), .existing(local.id)])
        #expect(second.summary.imported == 0 && second.summary.alreadyImported == 6 && second.summary.createdBabies.isEmpty && !second.summary.hasChanges)
    }

    @Test("Importing a v8 Export restores Overnight, Birth time, and paired Goals without duplicating on re-import")
    func importsGoalsBirthTimeAndOvernightIdempotently() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        try original.log.updateFamily(original.family.id) {
            $0.settings.overnight = OvernightWindow(start: ClockTime(hour: 20), end: ClockTime(hour: 6, minute: 30))
        }
        let robin = try original.log.addBaby(
            to: original.family.id,
            name: "Robin",
            birthDate: utc(2026, 3, 1),
            sex: .female,
            birthTime: ClockTime(hour: 7, minute: 25)
        )
        let chart = try original.log.addGoals(GoalPresets.newbornDiaperChart(familyID: original.family.id, babyID: robin.id, now: utc(2026, 3, 10, 9)))
        let sleep = try original.log.addGoal(GoalPresets.overnightSleepStretch(familyID: original.family.id, babyID: robin.id, now: utc(2026, 3, 10, 9)))
        try original.log.archiveGoal(sleep.id)
        let archive = try exported(original)

        let fresh = try Phone(now: utc(2026, 3, 11, 9))
        let first = try fresh.log.importBabylog(archive, into: fresh.family.id)
        #expect(first.restoredFamilySettings)
        #expect(first.addedGoals == 3)
        #expect(try fresh.log.family(fresh.family.id)?.settings.overnight == OvernightWindow(start: ClockTime(hour: 20), end: ClockTime(hour: 6, minute: 30)))
        let importedBaby = try #require(try fresh.log.babies(in: fresh.family.id).first)
        #expect(importedBaby.birthTime == ClockTime(hour: 7, minute: 25))
        let importedGoals = try fresh.log.goals(for: importedBaby.id, includeArchived: true)
        #expect(importedGoals.count == 3)
        let importedPairs = importedGoals.filter { $0.preset?.kind == .newbornDiaperChart }
        #expect(importedPairs.count == 2)
        #expect(importedPairs[0].preset?.groupID == importedPairs[1].preset?.groupID)
        #expect(importedPairs[0].preset?.groupID != chart[0].preset?.groupID)
        #expect(importedGoals.contains { $0.preset?.kind == .overnightSleepStretch && $0.isArchived })

        let second = try fresh.log.planBabylogImport(archive, into: fresh.family.id)
        #expect(second.summary.addedGoals == 0)
        #expect(!second.summary.hasChanges)
    }
}
