import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Logging a Dose from a Quick action")
struct DoseLoggingTests {
    private let nine = utc(2026, 3, 10, 9)

    @Test("A long-press logs the Baby's Default dose, opens the editor without one, and offers nothing for an Archived Medication")
    func longPressDecision() {
        let tylenol = Medication(familyID: FamilyID(rawValue: "family"), name: "Tylenol", unit: .milliliters)
        var archived = tylenol
        archived.archivedAt = nine

        #expect(DoseQuickLog(tylenol, defaultDose: 2.5) == .log(amount: 2.5))
        #expect(DoseQuickLog(tylenol, defaultDose: nil) == .openEditor)
        #expect(DoseQuickLog(archived, defaultDose: 2.5) == nil)
        #expect(DoseQuickLog(archived, defaultDose: nil) == nil)
    }

    @Test("Long-pressing a Medication logs that Baby's Default dose now, and another Baby with none gets the editor")
    func longPressPerBaby() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()
        let sky = try phone.addBaby("Sky", born: utc(2024, 6, 1))
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)

        #expect(try phone.log.longPress(.dose(tylenol.id), style: LoggingStyle(), for: robin.id)
            == .log(.dose(Dose(medicationID: tylenol.id, at: nine, amount: 2.5))))
        #expect(try phone.log.longPress(.dose(tylenol.id), style: LoggingStyle(), for: sky.id) == .openEditor)
        #expect(try phone.log.logNow(.dose(tylenol.id), style: LoggingStyle(), for: sky.id) == .openEditor)
        #expect(try phone.log.entries(for: sky.id, kind: .dose).isEmpty)

        let logged = try #require(try phone.log.logNow(.dose(tylenol.id), style: LoggingStyle(), for: robin.id).entry)
        #expect(try phone.log.lastDose(of: tylenol.id, for: robin.id)?.id == logged.id)
    }

    @Test("Long-pressing an Archived Medication logs nothing")
    func longPressArchived() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)
        try phone.log.archiveMedication(tylenol.id)

        #expect(try phone.log.doseQuickLog(tylenol.id, for: robin.id) == nil)
        #expect(throws: MedicationError.archived) { try phone.log.longPress(.dose(tylenol.id), style: LoggingStyle(), for: robin.id) }
        #expect(try phone.log.entries(for: robin.id, kind: .dose).isEmpty)
    }

    @Test("A Dose records medicine already given, so its time can't be in the future, when logged or edited")
    func doseInFuture() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)

        #expect(throws: TimerError.inFuture) {
            try phone.log.log(.dose(Dose(medicationID: tylenol.id, at: utc(2026, 3, 10, 9, 1), amount: 2.5)), for: robin.id)
        }
        let given = try phone.log.log(.dose(Dose(medicationID: tylenol.id, at: nine, amount: 2.5)), for: robin.id)
        #expect(throws: TimerError.inFuture) {
            try phone.log.updateEntry(given.id) { $0.payload = .dose(Dose(medicationID: tylenol.id, at: utc(2026, 3, 10, 10), amount: 2.5)) }
        }
        #expect(try phone.log.lastDose(of: tylenol.id, for: robin.id)?.startedAt == nine)
    }

    @Test(
        "The editor asks for a Default dose until the Baby has one, and offers to save a typed amount that differs",
        arguments: [
            (nil, nil, DefaultDoseBanner.setDefault(babyName: "Lily")),
            (0, nil, .setDefault(babyName: "Lily")),
            (2.5, nil, .saveAsDefault(amount: 2.5, unit: .milliliters, babyName: "Lily")),
            (5, 2.5, .saveAsDefault(amount: 5, unit: .milliliters, babyName: "Lily")),
            (2.5, 2.5, nil),
            (nil, 2.5, nil),
        ] as [(Double?, Double?, DefaultDoseBanner?)]
    )
    func banner(typed: Double?, defaultDose: Double?, expected: DefaultDoseBanner?) {
        #expect(DefaultDoseBanner(typed: typed, defaultDose: defaultDose, unit: .milliliters, babyName: "Lily") == expected)
    }

    @Test("Every Medication that isn't Archived can be added as a Quick action, and an Archived one drops out until it's back")
    func quickActions() throws {
        let phone = try Phone()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        let vitaminD = try phone.log.createMedication(in: phone.family.id, name: "Vitamin D", unit: .drops)
        var arrangement = QuickActionArrangement()
        arrangement.add(.dose(tylenol.id))

        try phone.log.archiveMedication(vitaminD.id)
        var medications = try phone.log.medications(in: phone.family.id)
        #expect(arrangement.addable(categories: [], medications: medications) == [])
        #expect(QuickAction.all(categories: [], medications: medications).filter { $0.kind == .dose } == [.dose(tylenol.id)])

        arrangement.add(.dose(vitaminD.id))
        #expect(arrangement.shown(categories: [], medications: medications) == QuickAction.defaultSet + [.dose(tylenol.id)])

        try phone.log.archiveMedication(tylenol.id)
        try phone.log.unarchiveMedication(vitaminD.id)
        medications = try phone.log.medications(in: phone.family.id)
        #expect(arrangement.shown(categories: [], medications: medications) == QuickAction.defaultSet + [.dose(vitaminD.id)])
    }
}
