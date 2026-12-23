import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Medication names")
struct MedicationNameTests {
    @Test("A new Medication can't take a name the Family already uses, ignoring case and spaces, Archived ones included")
    func createRefusesTakenName() throws {
        let phone = try Phone()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)

        #expect(throws: MedicationError.nameTaken(existing: "Tylenol", isArchived: false)) {
            try phone.log.createMedication(in: phone.family.id, name: " TYLENOL ", unit: .milligrams)
        }

        try phone.log.logDose(tylenol.id, for: try phone.addBaby().id, amount: 2.5)
        try phone.log.archiveMedication(tylenol.id)
        #expect(throws: MedicationError.nameTaken(existing: "Tylenol", isArchived: true)) {
            try phone.log.createMedication(in: phone.family.id, name: "tylenol", unit: .milligrams)
        }
        #expect(try phone.log.medications(in: phone.family.id, includeArchived: true).map(\.id) == [tylenol.id])
    }

    @Test("A rename can't take another Medication's name, but can change its own name's case")
    func renameRefusesTakenName() throws {
        let phone = try Phone()
        try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        let motrin = try phone.log.createMedication(in: phone.family.id, name: "Motrin", unit: .milliliters)

        #expect(throws: MedicationError.nameTaken(existing: "Tylenol", isArchived: false)) {
            try phone.log.updateMedication(motrin.id) { $0.name = "tylenol " }
        }
        #expect(try phone.log.medication(motrin.id)?.name == "Motrin")

        #expect(try phone.log.updateMedication(motrin.id) { $0.name = "MOTRIN" }.name == "MOTRIN")
    }

    @Test("Saving a Medication in Settings with a taken name saves nothing and says which Medication has it")
    func settingsRefusesTakenName() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.archiveMedication(tylenol.id)

        var draft = try phone.log.medicationDraft(in: phone.family.id)
        draft.name = "TYLENOL"
        draft.defaultDoses[0].amount = 160

        #expect(throws: MedicationError.nameTaken(existing: "Tylenol", isArchived: true)) {
            try phone.log.save(draft, in: phone.family.id)
        }
        #expect(try phone.log.medications(in: phone.family.id, includeArchived: true).map(\.id) == [tylenol.id])
        #expect(try phone.log.defaultDose(of: tylenol.id, for: robin.id) == nil)
    }

    @Test("A Shortcut won't guess between two live Medications whose names differ only by case")
    func shortcutRefusesAmbiguousName() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let pair = try SyncedDuplicate(on: phone, otherName: "TYLENOL")
        try phone.log.setDefaultDose(2.5, of: pair.mine.id, for: robin.id)
        try phone.log.setDefaultDose(160, of: pair.theirs.id, for: robin.id)

        for name in ["Tylenol", "TYLENOL"] {
            #expect(throws: NamedDoseError.ambiguous(name: name)) { try phone.log.logDose(named: name, amount: nil, for: robin.id) }
        }
        #expect(try phone.log.entries(for: robin.id, kind: .dose).isEmpty)
    }

    @Test("A Shortcut won't guess between two live Medications with the same name made offline on two phones")
    func shortcutRefusesSyncedDuplicate() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let pair = try SyncedDuplicate(on: phone, otherName: "Tylenol")
        try phone.log.setDefaultDose(2.5, of: pair.mine.id, for: robin.id)

        #expect(try phone.log.medications(in: phone.family.id).map(\.name) == ["Tylenol", "Tylenol"])
        #expect(throws: NamedDoseError.ambiguous(name: "tylenol")) { try phone.log.logDose(named: "tylenol", amount: 2.5, for: robin.id) }

        try phone.log.archiveMedication(pair.theirs.id)
        #expect(try phone.log.logDose(named: "tylenol", amount: nil, for: robin.id).medication.id == pair.mine.id)
    }
}

@MainActor
private struct SyncedDuplicate {
    let mine: Medication
    let theirs: Medication

    init(on phone: Phone, otherName: String) throws {
        let clock = FakeClock(now: phone.clock.now)
        let other = BabyLog(container: try BabyLog.inMemoryContainer(), clock: clock, currentMemberID: dad)
        try other.apply(remote: try phone.log.records(in: phone.family.id))

        mine = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        theirs = try other.createMedication(in: phone.family.id, name: otherName, unit: .milligrams)
        try phone.log.apply(remote: try other.records(in: phone.family.id))
    }
}
