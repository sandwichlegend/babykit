import BabylogCore
import BabylogSync
import BabylogTestSupport
import Foundation
import Testing

@MainActor
@Suite("Medications sync between two phones")
struct MedicationSyncTests {
    @Test("A Medication with its icon, a Default dose, and a Dose set up on one phone appear on the other")
    func everythingArrives() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let tylenol = try home.mums.log.createMedication(in: family, name: "Tylenol", unit: .milliliters, symbol: "cross.vial")
        try home.mums.log.setDefaultDose(2.5, of: tylenol.id, for: home.baby.id)
        let dose = try home.mums.log.logDose(tylenol.id, for: home.baby.id, amount: 2.5)

        try home.settle()

        #expect(try home.dads.log.medications(in: family) == [tylenol])
        #expect(try home.dads.log.defaultDose(of: tylenol.id, for: home.baby.id) == 2.5)
        let last = try #require(try home.dads.log.lastDose(of: tylenol.id, for: home.baby.id))
        #expect(last == dose)
        #expect(last.loggedBy == mum)
        #expect(try home.dads.records() == home.mums.records())
    }

    @Test("Archiving on one phone archives on the other, and bringing it back does too")
    func archiveSyncs() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let tylenol = try home.mums.log.createMedication(in: family, name: "Tylenol", unit: .milliliters)
        try home.settle()

        try home.dads.log.archiveMedication(tylenol.id)
        try home.settle()

        #expect(try home.mums.log.medications(in: family) == [])
        #expect(throws: MedicationError.archived) { try home.mums.log.logDose(tylenol.id, for: home.baby.id) }

        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.unarchiveMedication(tylenol.id)
        try home.settle()

        #expect(try home.dads.log.medications(in: family).map(\.id) == [tylenol.id])
    }

    @Test("Two Members setting Default doses for different Babies both keep theirs")
    func defaultDosesForDifferentBabies() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let sky = try home.mums.log.addBaby(to: family, name: "Sky", birthDate: utc(2024, 6, 1), sex: .male)
        let tylenol = try home.mums.log.createMedication(in: family, name: "Tylenol", unit: .milliliters)
        try home.settle()

        try home.mums.log.setDefaultDose(2.5, of: tylenol.id, for: home.baby.id)
        try home.dads.log.setDefaultDose(5, of: tylenol.id, for: sky.id)
        try home.settle()

        for phone in [home.mums, home.dads] {
            #expect(try phone.log.defaultDose(of: tylenol.id, for: home.baby.id) == 2.5)
            #expect(try phone.log.defaultDose(of: tylenol.id, for: sky.id) == 5)
        }
    }

    @Test("Two Members first setting the same Baby's Default dose end up with one, the later one")
    func sameDefaultDoseConverges() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let tylenol = try home.mums.log.createMedication(in: family, name: "Tylenol", unit: .milliliters)
        try home.settle()

        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.setDefaultDose(2.5, of: tylenol.id, for: home.baby.id)
        home.dads.clock.set(utc(2026, 3, 10, 9, 6))
        try home.dads.log.setDefaultDose(3, of: tylenol.id, for: home.baby.id)
        try home.settle()

        #expect(try home.mums.log.defaultDose(of: tylenol.id, for: home.baby.id) == 3)
        #expect(try home.dads.log.defaultDose(of: tylenol.id, for: home.baby.id) == 3)
        #expect(home.cloud.allRecords.filter { $0.ref.type == .defaultDose }.count == 1)
    }

    @Test("Saving a draft opened before another Member's change keeps their unit and Default dose")
    func staleDraftKeepsOthersChanges() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let vitamin = try home.mums.log.createMedication(in: family, name: "Vitamin", unit: .drops)
        try home.mums.log.setDefaultDose(1, of: vitamin.id, for: home.baby.id)
        try home.settle()
        var draft = try home.mums.log.medicationDraft(editing: vitamin.id, in: family)

        home.dads.clock.set(utc(2026, 3, 10, 9, 5))
        try home.dads.log.updateMedication(vitamin.id) { $0.unit = .milliliters }
        try home.dads.log.setDefaultDose(2.5, of: vitamin.id, for: home.baby.id)
        try home.settle()
        home.mums.clock.set(utc(2026, 3, 10, 9, 6))
        draft.name = "Vitamin D"
        try home.mums.log.save(draft, in: family)
        try home.settle()

        for phone in [home.mums, home.dads] {
            let saved = try #require(try phone.log.medication(vitamin.id))
            #expect(saved.name == "Vitamin D")
            #expect(saved.unit == .milliliters)
            #expect(try phone.log.defaultDose(of: vitamin.id, for: home.baby.id) == 2.5)
        }
    }

    @Test("Saving one Baby's Default dose from an old draft leaves the other Baby's new one alone")
    func staleDraftKeepsOtherBabysDose() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let sky = try home.mums.log.addBaby(to: family, name: "Sky", birthDate: utc(2024, 6, 1), sex: .male)
        let tylenol = try home.mums.log.createMedication(in: family, name: "Tylenol", unit: .milliliters)
        try home.mums.log.setDefaultDose(2.5, of: tylenol.id, for: home.baby.id)
        try home.mums.log.setDefaultDose(5, of: tylenol.id, for: sky.id)
        try home.settle()
        var draft = try home.mums.log.medicationDraft(editing: tylenol.id, in: family)

        home.dads.clock.set(utc(2026, 3, 10, 9, 5))
        try home.dads.log.setDefaultDose(6, of: tylenol.id, for: sky.id)
        try home.settle()
        home.mums.clock.set(utc(2026, 3, 10, 9, 6))
        let robinRow = try #require(draft.defaultDoses.firstIndex { $0.babyID == home.baby.id })
        draft.defaultDoses[robinRow].amount = 3
        try home.mums.log.save(draft, in: family)
        try home.settle()

        for phone in [home.mums, home.dads] {
            #expect(try phone.log.defaultDose(of: tylenol.id, for: home.baby.id) == 3)
            #expect(try phone.log.defaultDose(of: tylenol.id, for: sky.id) == 6)
        }
    }

    @Test("Clearing a Default dose on one phone clears it on the other")
    func clearingSyncs() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let tylenol = try home.mums.log.createMedication(in: family, name: "Tylenol", unit: .milliliters)
        try home.mums.log.setDefaultDose(2.5, of: tylenol.id, for: home.baby.id)
        try home.settle()

        try home.dads.log.setDefaultDose(nil, of: tylenol.id, for: home.baby.id)
        try home.settle()

        #expect(try home.mums.log.defaultDose(of: tylenol.id, for: home.baby.id) == nil)
    }

    @Test("A Dose put in the Trash on one phone is in the Trash on the other, and restores there")
    func doseTrashSyncs() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let tylenol = try home.mums.log.createMedication(in: family, name: "Tylenol", unit: .milliliters)
        let dose = try home.mums.log.logDose(tylenol.id, for: home.baby.id, amount: 2.5)
        try home.settle()

        try home.dads.log.deleteEntry(dose.id)
        try home.settle()

        #expect(try home.mums.log.trash(in: family).map(\.id) == [dose.id])
        #expect(try home.mums.log.lastDose(of: tylenol.id, for: home.baby.id) == nil)

        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try home.mums.log.restoreEntry(dose.id)
        try home.settle()

        #expect(try home.dads.log.lastDose(of: tylenol.id, for: home.baby.id)?.id == dose.id)
    }

    @Test("A Medication deleted on one phone is gone from the other, with its Default doses")
    func deleteSyncs() throws {
        let home = try Household()
        let family = try home.mums.family.id
        let saline = try home.mums.log.createMedication(in: family, name: "Saline", unit: .drops)
        try home.mums.log.setDefaultDose(2, of: saline.id, for: home.baby.id)
        try home.settle()

        try home.dads.log.deleteMedication(saline.id)
        try home.settle()

        #expect(try home.mums.log.medications(in: family, includeArchived: true) == [])
        #expect(try home.mums.log.defaultDose(of: saline.id, for: home.baby.id) == nil)
        #expect(!home.cloud.allRecords.contains { $0.ref.type == .medication || $0.ref.type == .defaultDose })
    }
}
