import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Medications and Doses")
struct MedicationTests {
    @Test("A Family's Medications list by name with their units, Archived ones only when asked for")
    func listing() throws {
        let phone = try Phone()
        let vitaminD = try phone.log.createMedication(in: phone.family.id, name: "Vitamin D", unit: .drops)
        let saline = try phone.log.createMedication(in: phone.family.id, name: " Saline ", unit: .other(" squirts "))
        let amoxicillin = try phone.log.createMedication(in: phone.family.id, name: "Amoxicillin", unit: .milliliters)
        try phone.log.archiveMedication(amoxicillin.id)

        #expect(try phone.log.medications(in: phone.family.id).map(\.name) == ["Saline", "Vitamin D"])
        #expect(try phone.log.medications(in: phone.family.id, includeArchived: true).map(\.name) == ["Amoxicillin", "Saline", "Vitamin D"])
        #expect(try phone.log.medication(saline.id)?.unit == .other("squirts"))
        #expect(try phone.log.medication(vitaminD.id)?.unit == .drops)
        #expect(try phone.log.medication(amoxicillin.id)?.isArchived == true)
    }

    @Test("Each Baby has their own Default dose of a Medication, and clearing one leaves the other")
    func defaultDosePerBaby() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let sky = try phone.addBaby("Sky", born: utc(2024, 6, 1))
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)

        try phone.log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)
        try phone.log.setDefaultDose(5, of: tylenol.id, for: sky.id)
        try phone.log.setDefaultDose(3.75, of: tylenol.id, for: sky.id)

        #expect(try phone.log.defaultDose(of: tylenol.id, for: robin.id) == 2.5)
        #expect(try phone.log.defaultDose(of: tylenol.id, for: sky.id) == 3.75)

        try phone.log.setDefaultDose(nil, of: tylenol.id, for: sky.id)

        #expect(try phone.log.defaultDose(of: tylenol.id, for: sky.id) == nil)
        #expect(try phone.log.defaultDose(of: tylenol.id, for: robin.id) == 2.5)
    }

    @Test("A Dose is a Moment at its time, with or without an amount")
    func doseIsMoment() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)

        let given = try phone.log.logDose(tylenol.id, for: robin.id, amount: 2.5, at: utc(2026, 3, 10, 8), notes: "before nap")
        let unsure = try phone.log.logDose(tylenol.id, for: robin.id)

        #expect(given.payload == .dose(Dose(medicationID: tylenol.id, at: utc(2026, 3, 10, 8), amount: 2.5)))
        #expect(given.payload.startedAt == utc(2026, 3, 10, 8))
        #expect(given.payload.endedAt == utc(2026, 3, 10, 8))
        #expect(!given.payload.isRunning)
        #expect(given.notes == "before nap")
        #expect(unsure.payload == .dose(Dose(medicationID: tylenol.id, at: utc(2026, 3, 10, 9))))
        #expect(try phone.log.entries(for: robin.id, kind: .dose).map(\.id) == [unsure.id, given.id])
        #expect(try phone.log.runningEntries(for: robin.id) == [])
    }

    @Test("An Archived Medication can't be logged, keeps its Doses, and logs again once brought back")
    func archived() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let amoxicillin = try phone.log.createMedication(in: phone.family.id, name: "Amoxicillin", unit: .milliliters)
        let dose = try phone.log.logDose(amoxicillin.id, for: robin.id, amount: 5)

        try phone.log.archiveMedication(amoxicillin.id)

        #expect(throws: MedicationError.archived) { try phone.log.logDose(amoxicillin.id, for: robin.id, amount: 5) }
        #expect(throws: MedicationError.archived) {
            try phone.log.log(.dose(Dose(medicationID: amoxicillin.id, at: phone.clock.now)), for: robin.id)
        }
        #expect(try phone.log.entries(for: robin.id).map(\.id) == [dose.id])

        try phone.log.unarchiveMedication(amoxicillin.id)

        #expect(try phone.log.medication(amoxicillin.id)?.isArchived == false)
        #expect(try phone.log.logDose(amoxicillin.id, for: robin.id, amount: 5).kind == .dose)
    }

    @Test("A Dose of a Medication from another Family is refused")
    func otherFamilyMedication() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let other = try phone.log.createFamily(named: "Grandma's", memberDisplayName: "Mum")
        let tylenol = try phone.log.createMedication(in: other.id, name: "Tylenol", unit: .milliliters)

        #expect(throws: StoreError.notFound(.medication, id: tylenol.id.rawValue)) {
            try phone.log.logDose(tylenol.id, for: robin.id)
        }
    }

    @Test("The unit can change until the Medication has a Dose, even one in the Trash; the name can always change")
    func unitLocks() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)

        try phone.log.updateMedication(tylenol.id) { $0.unit = .milligrams }
        let dose = try phone.log.logDose(tylenol.id, for: robin.id, amount: 160)
        try phone.log.deleteEntry(dose.id)

        #expect(throws: MedicationError.unitLocked) { try phone.log.updateMedication(tylenol.id) { $0.unit = .milliliters } }
        try phone.log.updateMedication(tylenol.id) { $0.name = "Children's Tylenol" }

        #expect(try phone.log.medication(tylenol.id) == Medication(id: tylenol.id, familyID: phone.family.id, name: "Children's Tylenol", unit: .milligrams))
    }

    @Test("Only a Medication with no Doses, even in the Trash, can be deleted, and its Default doses go with it")
    func deleting() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        let saline = try phone.log.createMedication(in: phone.family.id, name: "Saline", unit: .drops)
        try phone.log.setDefaultDose(2, of: saline.id, for: robin.id)
        let dose = try phone.log.logDose(tylenol.id, for: robin.id, amount: 2.5)
        try phone.log.deleteEntry(dose.id)

        #expect(throws: MedicationError.hasDoses) { try phone.log.deleteMedication(tylenol.id) }
        try phone.log.deleteMedication(saline.id)

        #expect(try phone.log.medications(in: phone.family.id, includeArchived: true).map(\.id) == [tylenol.id])
        #expect(try phone.log.defaultDose(of: saline.id, for: robin.id) == nil)
    }

    @Test("A Dose goes to the Trash and comes back like any Entry")
    func trashAndRestore() throws {
        let phone = try Phone()
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        let dose = try phone.log.logDose(tylenol.id, for: robin.id, amount: 2.5)

        try phone.log.deleteEntry(dose.id)

        #expect(try phone.log.entries(for: robin.id) == [])
        #expect(try phone.log.trash(in: phone.family.id).map(\.id) == [dose.id])

        try phone.log.restoreEntry(dose.id)

        #expect(try phone.log.entries(for: robin.id) == [dose])
    }

    @Test("The last Dose of a Medication for a Baby is the latest one given, outside the Trash, with who logged it")
    func lastDose() throws {
        let clock = FakeClock(now: utc(2026, 3, 10, 12))
        let store = BabyLog(container: try BabyLog.inMemoryContainer(), clock: clock, currentMemberID: mum)
        let phone = try Phone(clock: clock, log: store)
        let robin = try phone.addBaby()
        let sky = try phone.addBaby("Sky", born: utc(2024, 6, 1))
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        let vitaminD = try phone.log.createMedication(in: phone.family.id, name: "Vitamin D", unit: .drops)

        #expect(try phone.log.lastDose(of: tylenol.id, for: robin.id) == nil)

        try phone.log.logDose(tylenol.id, for: robin.id, amount: 2.5, at: utc(2026, 3, 10, 6))
        store.currentMemberID = dad
        let latest = try phone.log.logDose(tylenol.id, for: robin.id, amount: 2.5, at: utc(2026, 3, 10, 10))
        let trashed = try phone.log.logDose(tylenol.id, for: robin.id, amount: 2.5, at: utc(2026, 3, 10, 11))
        try phone.log.deleteEntry(trashed.id)
        try phone.log.logDose(vitaminD.id, for: robin.id, at: utc(2026, 3, 10, 11, 30))
        try phone.log.logDose(tylenol.id, for: sky.id, amount: 5, at: utc(2026, 3, 10, 11, 45))

        let last = try #require(try phone.log.lastDose(of: tylenol.id, for: robin.id))
        #expect(last.id == latest.id)
        #expect(last.loggedBy == dad)
    }

    @Test("Doses stay out of summaries, daily charts, and daily patterns")
    func dosesStayOutOfSummaries() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        let charts = try phone.log.dailyCharts(for: robin.id, range: .sevenDays, calendar: .utc)
        let patterns = try phone.log.dailyPatterns(for: robin.id, calendar: .utc)

        let dose = try phone.log.logDose(tylenol.id, for: robin.id, amount: 2.5, at: utc(2026, 3, 10, 8))

        let day = DateInterval(start: utc(2026, 3, 10), end: utc(2026, 3, 11))
        #expect(DaySummary(of: day, entries: [dose]) == DaySummary(of: day, entries: []))
        #expect(RollingSummary(of: day, entries: [dose], categories: []) == RollingSummary(of: day, entries: [], categories: []))
        #expect(try phone.log.dailyCharts(for: robin.id, range: .sevenDays, calendar: .utc) == charts)
        #expect(try phone.log.dailyPatterns(for: robin.id, calendar: .utc) == patterns)
    }
}
