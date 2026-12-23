import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Medications in Settings")
struct MedicationSettingsTests {
    @Test("With one Baby, the draft has a single Default dose row")
    func oneBaby() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()

        let draft = try phone.log.medicationDraft(in: phone.family.id)

        #expect(draft.defaultDoses.map(\.babyID) == [robin.id])
        #expect(draft.defaultDoses.map(\.title) == [.defaultDose])
        #expect(draft.defaultDoses.map(\.amount) == [nil])
    }

    @Test("With several Babies, each gets a named Default dose row, and a new Baby starts with none")
    func severalBabies() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)
        let sky = try phone.addBaby("Sky", born: utc(2026, 2, 1))

        let draft = try phone.log.medicationDraft(editing: tylenol.id, in: phone.family.id)

        #expect(draft.defaultDoses.map(\.babyID) == [robin.id, sky.id])
        #expect(draft.defaultDoses.map(\.title) == [.baby("Robin"), .baby("Sky")])
        #expect(draft.defaultDoses.map(\.amount) == [2.5, nil])
    }

    @Test("A Medication with no Doses can be deleted, and one with a Dose can only be Archived")
    func deleteOrArchive() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let saline = try phone.log.createMedication(in: phone.family.id, name: "Saline", unit: .sprays)
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.logDose(tylenol.id, for: robin.id, amount: 2.5)

        let list = try phone.log.medicationList(in: phone.family.id)

        #expect(list.current.map(\.medication.name) == ["Saline", "Tylenol"])
        #expect(list.current.map(\.canDelete) == [true, false])
        #expect(list.current.map(\.canArchive) == [false, true])
        #expect(try !phone.log.medicationDraft(editing: saline.id, in: phone.family.id).isUnitLocked)
    }

    @Test("Archived Medications list separately, and come back when un-archived")
    func archivedSection() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let amoxicillin = try phone.log.createMedication(in: phone.family.id, name: "Amoxicillin", unit: .milliliters)
        try phone.log.createMedication(in: phone.family.id, name: "Vitamin D", unit: .drops)
        try phone.log.logDose(amoxicillin.id, for: robin.id)
        try phone.log.archiveMedication(amoxicillin.id)

        let archived = try phone.log.medicationList(in: phone.family.id)
        #expect(archived.current.map(\.medication.name) == ["Vitamin D"])
        #expect(archived.archived.map(\.medication.name) == ["Amoxicillin"])
        #expect(archived.archived.map(\.canArchive) == [false])
        #expect(archived.archived.map(\.canDelete) == [false])

        try phone.log.unarchiveMedication(amoxicillin.id)

        let restored = try phone.log.medicationList(in: phone.family.id)
        #expect(restored.current.map(\.medication.name) == ["Amoxicillin", "Vitamin D"])
        #expect(restored.archived.isEmpty)
    }

    @Test("Once a Medication has a Dose, its unit is locked and saving a new unit fails")
    func unitLock() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.logDose(tylenol.id, for: robin.id)

        var draft = try phone.log.medicationDraft(editing: tylenol.id, in: phone.family.id)
        #expect(draft.isUnitLocked)

        draft.name = "Children's Tylenol"
        try phone.log.save(draft, in: phone.family.id)
        #expect(try phone.log.medication(tylenol.id)?.name == "Children's Tylenol")

        draft.unitChoice = .listed(.milligrams)
        #expect(throws: MedicationError.unitLocked) { try phone.log.save(draft, in: phone.family.id) }
        #expect(try phone.log.medication(tylenol.id)?.unit == .milliliters)
    }

    @Test("Saving a new draft creates the Medication with an Other unit and each Baby's Default dose")
    func saveNew() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let sky = try phone.addBaby("Sky", born: utc(2026, 2, 1))
        var draft = try phone.log.medicationDraft(in: phone.family.id)
        draft.name = "Gripe water"
        draft.unitChoice = .other
        #expect(!draft.canSave)

        draft.otherUnit = "squirts"
        draft.defaultDoses[0].amount = 2
        #expect(draft.canSave)
        let saved = try phone.log.save(draft, in: phone.family.id)

        #expect(saved.unit == .other("squirts"))
        #expect(try phone.log.defaultDose(of: saved.id, for: robin.id) == 2)
        #expect(try phone.log.defaultDose(of: saved.id, for: sky.id) == nil)

        var edit = try phone.log.medicationDraft(editing: saved.id, in: phone.family.id)
        #expect(edit.unitChoice == .other)
        #expect(edit.otherUnit == "squirts")
        edit.defaultDoses[0].amount = nil
        try phone.log.save(edit, in: phone.family.id)
        #expect(try phone.log.defaultDose(of: saved.id, for: robin.id) == nil)
    }

    @Test("A Default dose of zero or less can't be saved", arguments: [0, -2])
    func defaultDoseMustBePositive(amount: Double) throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)

        var draft = try phone.log.medicationDraft(editing: tylenol.id, in: phone.family.id)
        draft.defaultDoses[0].amount = amount
        #expect(draft.hasInvalidDefaultDose)
        #expect(!draft.canSave)

        #expect(throws: MedicationError.invalidDefaultDose) {
            try phone.log.setDefaultDose(amount, of: tylenol.id, for: robin.id)
        }
        #expect(try phone.log.defaultDose(of: tylenol.id, for: robin.id) == 2.5)

        draft.defaultDoses[0].amount = nil
        #expect(!draft.hasInvalidDefaultDose)
        #expect(draft.canSave)
    }

    @Test("A Member picks a Medication's icon when adding it, and can go back to the unit's glyph")
    func pickIcon() throws {
        let phone = try Phone()
        try phone.addBaby()
        var draft = try phone.log.medicationDraft(in: phone.family.id)
        #expect(draft.symbol == nil)
        draft.name = "Tylenol"
        draft.symbol = "cross.vial"

        let tylenol = try phone.log.save(draft, in: phone.family.id)
        #expect(try phone.log.medication(tylenol.id)?.symbol == "cross.vial")

        var edit = try phone.log.medicationDraft(editing: tylenol.id, in: phone.family.id)
        #expect(edit.symbol == "cross.vial")
        edit.symbol = nil
        try phone.log.save(edit, in: phone.family.id)
        #expect(try phone.log.medication(tylenol.id)?.symbol == nil)
    }

    @Test("Saving a Medication without touching its icon keeps the icon another Member picked meanwhile")
    func keepsOtherMembersIcon() throws {
        let phone = try Phone()
        try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        var draft = try phone.log.medicationDraft(editing: tylenol.id, in: phone.family.id)

        try phone.log.updateMedication(tylenol.id) { $0.symbol = "syringe" }
        draft.name = "Children's Tylenol"
        try phone.log.save(draft, in: phone.family.id)

        #expect(try phone.log.medication(tylenol.id)?.symbol == "syringe")
        #expect(try phone.log.medication(tylenol.id)?.name == "Children's Tylenol")
    }
}
