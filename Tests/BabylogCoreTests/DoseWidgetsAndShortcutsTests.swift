import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Doses from widgets, Baby status, and Shortcuts")
struct DoseWidgetsAndShortcutsTests {
    private let nine = utc(2026, 3, 10, 9)

    @Test("A Log widget shows chosen Medications in order, and an Archived one leaves until it's back")
    func logWidgetMedications() throws {
        let phone = try Phone(now: nine)
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        let vitaminD = try phone.log.createMedication(in: phone.family.id, name: "Vitamin D", unit: .drops)
        let chosen: [QuickAction] = [.dose(vitaminD.id), .sleep, .dose(tylenol.id), .diaper]

        try phone.log.archiveMedication(vitaminD.id)
        var medications = try phone.log.medications(in: phone.family.id)
        #expect(LogWidgetActions.shown(chosen: chosen, categories: [], medications: medications, capacity: 6) == [.sleep, .dose(tylenol.id), .diaper])

        try phone.log.unarchiveMedication(vitaminD.id)
        medications = try phone.log.medications(in: phone.family.id)
        #expect(LogWidgetActions.shown(chosen: chosen, categories: [], medications: medications, capacity: 6) == chosen)
    }

    @Test("A Log widget's Medication button logs the Baby's Default dose, and opens the Dose editor for a Baby without one")
    func logWidgetTap() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()
        let sky = try phone.addBaby("Sky", born: utc(2024, 6, 1))
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)

        #expect(try phone.log.doseQuickLog(tylenol.id, for: robin.id) == .log(amount: 2.5))
        let logged = try #require(try phone.log.logNow(.dose(tylenol.id), style: LoggingStyle(), for: robin.id).entry)
        #expect(logged.payload == .dose(Dose(medicationID: tylenol.id, at: nine, amount: 2.5)))

        #expect(try phone.log.doseQuickLog(tylenol.id, for: sky.id) == .openEditor)
        #expect(try phone.log.logNow(.dose(tylenol.id), style: LoggingStyle(), for: sky.id) == .openEditor)
        #expect(try phone.log.entries(for: sky.id, kind: .dose).isEmpty)
    }

    @Test("When the Default dose is cleared after a widget showed it, the tap opens the Dose editor and a Shortcut says there's none")
    func defaultDoseClearedBeforeTap() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)
        #expect(try phone.log.doseQuickLog(tylenol.id, for: robin.id) == .log(amount: 2.5))

        try phone.log.setDefaultDose(nil, of: tylenol.id, for: robin.id)

        #expect(try phone.log.logNow(.dose(tylenol.id), style: LoggingStyle(), for: robin.id) == .openEditor)
        #expect(throws: NamedDoseError.noDefaultDose(medication: "Tylenol", baby: "Robin")) {
            try phone.log.logDose(named: "Tylenol", amount: nil, for: robin.id)
        }
        #expect(try phone.log.entries(for: robin.id, kind: .dose).isEmpty)
    }

    @Test("Baby status shows the most recent Dose across every Medication, Archived ones included, outside the Trash")
    func latestDose() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby()
        let sky = try phone.addBaby("Sky", born: utc(2024, 6, 1))
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        let vitaminD = try phone.log.createMedication(in: phone.family.id, name: "Vitamin D", unit: .drops)

        #expect(try phone.log.latestDose(for: robin.id) == nil)

        try phone.log.logDose(tylenol.id, for: robin.id, amount: 2.5, at: utc(2026, 3, 10, 8))
        let latest = try phone.log.logDose(vitaminD.id, for: robin.id, amount: 1, at: utc(2026, 3, 10, 10))
        let trashed = try phone.log.logDose(tylenol.id, for: robin.id, amount: 2.5, at: utc(2026, 3, 10, 11))
        try phone.log.deleteEntry(trashed.id)
        try phone.log.logDose(tylenol.id, for: sky.id, amount: 5, at: utc(2026, 3, 10, 11, 30))
        try phone.log.archiveMedication(vitaminD.id)

        #expect(try phone.log.latestDose(for: robin.id)?.id == latest.id)
    }

    @Test("A Shortcut logs a Dose of a Medication named in any case, with the Default dose or the amount given")
    func shortcutLogs() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)

        let byDefault = try phone.log.logDose(named: " tYLENOL ", amount: nil, for: robin.id)
        #expect(byDefault.medication.id == tylenol.id)
        #expect(byDefault.entry.payload == .dose(Dose(medicationID: tylenol.id, at: nine, amount: 2.5)))

        let given = try phone.log.logDose(named: "tylenol", amount: 5, for: robin.id)
        #expect(given.entry.payload == .dose(Dose(medicationID: tylenol.id, at: nine, amount: 5)))
    }

    @Test("A Shortcut logs nothing and says why for an unknown name, an Archived Medication, no Default dose, or an amount of zero")
    func shortcutErrors() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        let amoxicillin = try phone.log.createMedication(in: phone.family.id, name: "Amoxicillin", unit: .milliliters)
        try phone.log.setDefaultDose(5, of: amoxicillin.id, for: robin.id)
        try phone.log.archiveMedication(amoxicillin.id)

        #expect(throws: NamedDoseError.unknownMedication(name: "Motrin")) { try phone.log.logDose(named: "Motrin", amount: nil, for: robin.id) }
        #expect(throws: NamedDoseError.archived(medication: "Amoxicillin")) { try phone.log.logDose(named: "amoxicillin", amount: 5, for: robin.id) }
        #expect(throws: NamedDoseError.noDefaultDose(medication: "Tylenol", baby: "Robin")) { try phone.log.logDose(named: "Tylenol", amount: nil, for: robin.id) }
        #expect(throws: NamedDoseError.invalidAmount) { try phone.log.logDose(named: "Tylenol", amount: 0, for: robin.id) }
        #expect(try phone.log.entries(for: robin.id, kind: .dose).isEmpty)
        #expect(try phone.log.lastDose(of: tylenol.id, for: robin.id) == nil)
    }
}
