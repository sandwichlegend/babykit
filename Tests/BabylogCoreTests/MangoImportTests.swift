import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Mango Import")
struct MangoImportTests {
    private func fixture() throws -> Data {
        let url = try #require(Bundle.module.url(forResource: "mango-synthetic", withExtension: "zip", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    private func zip(_ files: [String: String]) -> Data {
        ZipArchive.make(files.sorted { $0.key < $1.key }.map { ($0.key, Data($0.value.utf8)) })
    }

    /// The layout of a real Mango export: every central directory entry marks its sizes 0xFFFFFFFF and keeps
    /// them in a ZIP64 extra field.
    private func zip64(_ files: [String: String]) -> Data {
        var bytes = [UInt8](zip(files))
        func u16(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 }
        func u32(_ at: Int) -> Int { u16(at) | u16(at + 2) << 16 }
        func le(_ value: Int, _ width: Int) -> [UInt8] { (0..<width).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
        let end = bytes.count - 22
        let start = u32(end + 16)
        var directory: [UInt8] = []
        var offset = start
        for _ in 0..<u16(end + 10) {
            let compressed = u32(offset + 20), size = u32(offset + 24), nameLength = u16(offset + 28)
            var entry = Array(bytes[offset..<(offset + 46 + nameLength)])
            entry.replaceSubrange(4..<6, with: le(45, 2))
            entry.replaceSubrange(20..<28, with: [UInt8](repeating: 0xFF, count: 8))
            entry.replaceSubrange(30..<32, with: le(20, 2))
            directory += entry + le(1, 2) + le(16, 2) + le(size, 8) + le(compressed, 8)
            offset += 46 + nameLength + u16(offset + 30) + u16(offset + 32)
        }
        var tail = Array(bytes[end...])
        tail.replaceSubrange(12..<16, with: le(directory.count, 4))
        bytes = Array(bytes[..<start]) + directory + tail
        return Data(bytes)
    }

    private func payloads(_ phone: Phone, _ baby: Baby, _ kind: EntryKind) throws -> [EntryPayload] {
        try phone.log.entries(for: baby.id, kind: kind).reversed().map(\.payload)
    }

    private func category(_ phone: Phone, _ name: String) throws -> CustomCategory {
        try #require(try phone.log.customCategories(in: phone.family.id).first { $0.name == name })
    }

    @Test("Each nursing row becomes one Breastfeed with back-to-back Sides, starting Side first, zero-length Sides dropped")
    func nursing() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        try phone.log.importMango(try fixture(), for: baby.id)

        #expect(try payloads(phone, baby, .breastfeed) == [
            .breastfeed(Breastfeed(
                sides: [
                    Side(breast: .right, start: utc(2026, 11, 20, 13), end: utc(2026, 11, 20, 13, 6)),
                    Side(breast: .left, start: utc(2026, 11, 20, 13, 6), end: utc(2026, 11, 20, 13, 10) + 14),
                ],
                endedAt: utc(2026, 11, 20, 13, 10) + 14
            )),
            .breastfeed(Breastfeed(sides: [Side(breast: .left, start: utc(2026, 11, 20, 16, 30), end: utc(2026, 11, 20, 16, 40))], endedAt: utc(2026, 11, 20, 16, 40))),
            .breastfeed(Breastfeed(sides: [Side(breast: .left, start: utc(2026, 11, 20, 19), end: utc(2026, 11, 20, 20, 5) + 3)], endedAt: utc(2026, 11, 20, 20, 5) + 3)),
        ])
        #expect(try phone.log.entries(for: baby.id, kind: .breastfeed).last?.notes == "")
        #expect(try phone.log.entries(for: baby.id, kind: .breastfeed).dropLast().last?.notes == "left only")
    }

    @Test("An export whose zip keeps its sizes in ZIP64 fields imports like any other")
    func zip64Export() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let data = zip64([
            "Diaper.csv": "Time,Kind,Notes\n2026-11-20T12:00:00-05:00,Wet,\n2026-11-20T15:00:00-05:00,Mixed,\n",
            "Bath.csv": "Time,Duration,Notes\n",
        ])

        let summary = try phone.log.importMango(data, for: baby.id)

        #expect(summary.imported == 2)
        #expect(try payloads(phone, baby, .diaper).count == 2)
    }

    @Test("Mango's Wet, Dirty, and Mixed diapers become wet, dirty, and both")
    func diapers() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        try phone.log.importMango(try fixture(), for: baby.id)

        #expect(try payloads(phone, baby, .diaper) == [
            .diaper(DiaperChange(at: utc(2026, 11, 20, 12), contents: .wet)),
            .diaper(DiaperChange(at: utc(2026, 11, 20, 14, 15), contents: .dirty)),
            .diaper(DiaperChange(at: utc(2026, 11, 20, 17), contents: .both)),
        ])
        #expect(try phone.log.entries(for: baby.id, kind: .diaper).map(\.notes).contains("big one, again"))
    }

    @Test("Unit-suffixed Measurements become metric and the percentile column is ignored")
    func measurements() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        try phone.log.importMango(try fixture(), for: baby.id)

        let measurements = try phone.log.entries(for: baby.id, kind: .measurement).compactMap { entry -> BabyMeasurement? in
            if case .measurement(let measurement) = entry.payload { return measurement }
            return nil
        }
        let byKind = Dictionary(uniqueKeysWithValues: measurements.map { ($0.kind, $0) })
        #expect(abs(byKind[.weight]!.value - (6 * 0.45359237 + 13 * 0.028349523125)) < 1e-9)
        #expect(abs(byKind[.height]!.value - 19.75 * 2.54) < 1e-9)
        #expect(abs(byKind[.headCircumference]!.value - 13.5 * 2.54) < 1e-9)
        #expect(byKind[.weight]!.at == utc(2026, 11, 20, 14))
        #expect(try phone.log.entries(for: baby.id, kind: .measurement).map(\.notes).sorted() == ["", "", "checkup"])
    }

    @Test("Bottle feeds read ounces, milliliters, and plain numbers as milliliters, and Pumping sessions keep amounts per breast")
    func volumes() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        try phone.log.importMango(try fixture(), for: baby.id)

        let bottles = try payloads(phone, baby, .bottle)
        #expect(bottles.count == 3)
        if case .bottle(let formula) = bottles[0] {
            #expect(formula.at == utc(2026, 11, 20, 15))
            #expect(formula.contents == .formula)
            #expect(abs(formula.amount!.milliliters - 4 * 29.5735295625) < 1e-9)
        }
        #expect(bottles[1] == .bottle(BottleFeed(at: utc(2026, 11, 20, 18), amount: Volume(milliliters: 120), contents: .breastMilk)))
        #expect(bottles[2] == .bottle(BottleFeed(at: utc(2026, 11, 20, 20), amount: Volume(milliliters: 90), contents: .mixed)))

        let pumping = try #require(try payloads(phone, baby, .pumping).first)
        guard case .pumping(let session) = pumping else { Issue.record("not a Pumping session"); return }
        let timer = try #require(session.timing.timer)
        #expect(timer.sides == [
            Side(breast: .both, start: utc(2026, 11, 20, 11), end: utc(2026, 11, 20, 11, 15)),
        ])
        #expect(timer.elapsed(at: utc(2026, 11, 20, 11, 15)) == 15 * 60)
        #expect(abs(session.amounts[.left]!.milliliters - 2 * 29.5735295625) < 1e-9)
        #expect(abs(session.amounts[.right]!.milliliters - 3 * 29.5735295625) < 1e-9)
        #expect(timer.endedAt == utc(2026, 11, 20, 11, 15))
    }

    @Test("Imported Pumping sessions keep one non-overlapping Side with the row's duration and can be edited")
    func pumpingDurationAndEdit() throws {
        let phone = try Phone(now: utc(2026, 11, 22, 9))
        let baby = try phone.addBaby()
        let data = zip(["Pumping.csv": """
            Time,Duration,Left Amount,Right Amount,Total Amount,Notes
            2026-11-20T06:00:00-05:00,15m 0s,2 oz,3 oz,5 oz,
            2026-11-20T08:00:00-05:00,12m 0s,,,4 oz,
            2026-11-20T10:00:00-05:00,10m 0s,2 oz,,2 oz,
            2026-11-20T12:00:00-05:00,8m 0s,,3 oz,3 oz,

            """])

        try phone.log.importMango(data, for: baby.id)

        let entries = Array(try phone.log.entries(for: baby.id, kind: .pumping).reversed())
        #expect(entries.count == 4)

        let bothAmounts = entries[0]
        guard case .pumping(let bothSession) = bothAmounts.payload else { Issue.record("not a Pumping session"); return }
        let bothTimer = try #require(bothSession.timing.timer)
        #expect(bothTimer.sides == [Side(breast: .both, start: utc(2026, 11, 20, 11), end: utc(2026, 11, 20, 11, 15))])
        #expect(bothTimer.elapsed(at: utc(2026, 11, 20, 11, 15)) == 15 * 60)
        #expect(abs(bothSession.amounts[.left]!.milliliters - 2 * 29.5735295625) < 1e-9)
        #expect(abs(bothSession.amounts[.right]!.milliliters - 3 * 29.5735295625) < 1e-9)

        let edited = try phone.log.updateEntry(bothAmounts.id) { entry in
            guard case .pumping(var pumping) = entry.payload else { return }
            pumping.amounts[.left] = Volume(milliliters: 50)
            entry.payload = .pumping(pumping)
        }
        guard case .pumping(let updatedBoth) = edited.payload else { Issue.record("not a Pumping session"); return }
        #expect(updatedBoth.amounts[.left] == Volume(milliliters: 50))

        let noSideAmounts = entries[1]
        guard case .pumping(let emptySession) = noSideAmounts.payload else { Issue.record("not a Pumping session"); return }
        let emptyTimer = try #require(emptySession.timing.timer)
        #expect(emptyTimer.sides == [Side(breast: .both, start: utc(2026, 11, 20, 13), end: utc(2026, 11, 20, 13, 12))])
        #expect(emptyTimer.elapsed(at: utc(2026, 11, 20, 13, 12)) == 12 * 60)
        #expect(emptySession.amounts.isEmpty)
        #expect(noSideAmounts.notes == "Total 4 oz")
        _ = try phone.log.updateEntry(noSideAmounts.id) { entry in
            guard case .pumping(var pumping) = entry.payload else { return }
            pumping.amounts[.both] = Volume(milliliters: 120)
            entry.payload = .pumping(pumping)
        }

        let leftOnly = entries[2]
        guard case .pumping(let leftSession) = leftOnly.payload else { Issue.record("not a Pumping session"); return }
        #expect(leftSession.timing.timer?.sides == [Side(breast: .left, start: utc(2026, 11, 20, 15), end: utc(2026, 11, 20, 15, 10))])

        let rightOnly = entries[3]
        guard case .pumping(let rightSession) = rightOnly.payload else { Issue.record("not a Pumping session"); return }
        #expect(rightSession.timing.timer?.sides == [Side(breast: .right, start: utc(2026, 11, 20, 17), end: utc(2026, 11, 20, 17, 8))])
    }

    @Test("Re-importing a Mango file recognizes an earlier overlapping-Sides Pumping session and leaves it unchanged")
    func reimportRecognizesEarlierOverlappingPumping() throws {
        let seed = try Phone(now: utc(2026, 11, 22, 9))
        let seedBaby = try seed.addBaby()
        let start = utc(2026, 11, 20, 11)
        let end = utc(2026, 11, 20, 11, 15)
        let amounts: [PumpingBreast: Volume] = [
            .left: Volume(milliliters: 2 * 29.5735295625),
            .right: Volume(milliliters: 3 * 29.5735295625),
        ]
        try seed.log.log(
            .pumping(PumpingSession(sides: [Side(breast: .both, start: start, end: end)], amounts: amounts, endedAt: end)),
            for: seedBaby.id,
            isImported: true
        )
        var archive = try seed.log.archive(of: seed.family.id)
        let legacy = EntryPayload.pumping(PumpingSession(
            sides: [Side(breast: .left, start: start, end: end), Side(breast: .right, start: start, end: end)],
            amounts: amounts,
            endedAt: end
        ))
        archive.entries[0].payload = legacy

        let phone = try Phone(now: utc(2026, 11, 22, 9))
        let familyID = try phone.log.replaceAll(with: archive)
        let baby = try #require(try phone.log.babies(in: familyID).first)

        let summary = try phone.log.importMango(try fixture(), for: baby.id)

        let pumping = try #require(summary.files.first { $0.file == .pumping })
        #expect(pumping.imported == 0)
        #expect(pumping.alreadyImported == 1)
        #expect(try payloads(phone, baby, .pumping) == [legacy])
    }

    @Test("A Sleep row runs from its time for its duration")
    func sleep() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        try phone.log.importMango(try fixture(), for: baby.id)

        #expect(try payloads(phone, baby, .sleep) == [.sleep(Sleep(start: utc(2026, 11, 21, 0), end: utc(2026, 11, 21, 1, 30)))])
    }

    @Test("Mango kinds babylog lacks become Custom categories, created only when their file has rows")
    func customCategories() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        let summary = try phone.log.importMango(try fixture(), for: baby.id)

        #expect(summary.createdCategories == ["Bath", "Temperature", "Solids", "Notes"])
        let bath = try category(phone, "Bath")
        let temperature = try category(phone, "Temperature")
        let solids = try category(phone, "Solids")
        let notes = try category(phone, "Notes")
        #expect(bath.mode == .timed && bath.timerLimit == nil)
        #expect(temperature.mode == .moment && temperature.tracksNumber && temperature.unit == "°C")
        #expect(solids.mode == .moment && !solids.tracksNumber)
        #expect(notes.mode == .moment && !notes.tracksNumber)

        let custom = try phone.log.entries(for: baby.id, kind: .custom).reversed()
        let rows = custom.map { entry -> (CustomEntry, String) in
            guard case .custom(let custom) = entry.payload else { fatalError() }
            return (custom, entry.notes)
        }
        #expect(rows.map(\.0) == [
            CustomEntry(categoryID: solids.id, timing: .moment(at: utc(2026, 11, 20, 17, 30))),
            CustomEntry(categoryID: bath.id, timing: .timed(start: utc(2026, 11, 20, 23), end: utc(2026, 11, 20, 23, 12))),
            CustomEntry(categoryID: temperature.id, timing: .moment(at: utc(2026, 11, 20, 23, 30)), value: 37.5),
            CustomEntry(categoryID: notes.id, timing: .moment(at: utc(2026, 11, 21, 1))),
        ])
        #expect(rows.map(\.1) == ["Banana · 2 tbsp · loved it", "bubbles", "", "First smile"])
    }

    @Test("Medicine rows become Doses of a Medication created once, with its unit and no Default dose")
    func medicineRowsBecomeDoses() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        let summary = try phone.log.importMango(try fixture(), for: baby.id)

        #expect(summary.createdMedications == ["Vitamin D"])
        let medications = try phone.log.medications(in: phone.family.id)
        let vitaminD = try #require(medications.first)
        #expect(medications.count == 1)
        #expect(vitaminD.name == "Vitamin D" && vitaminD.unit == .milliliters && !vitaminD.isArchived)
        #expect(try payloads(phone, baby, .dose) == [
            .dose(Dose(medicationID: vitaminD.id, at: utc(2026, 11, 20, 13, 30), amount: 1)),
            .dose(Dose(medicationID: vitaminD.id, at: utc(2026, 11, 21, 13, 30), amount: 1)),
        ])
        #expect(try phone.log.entries(for: baby.id, kind: .dose).map(\.notes) == ["with breakfast", ""])
        #expect(try phone.log.defaultDose(of: vitaminD.id, for: baby.id) == nil)
    }

    @Test("Medicine rows go to the Family's Medication of the same name, ignoring case, even an Archived one")
    func medicineMatchesByName() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        let amoxicillin = try phone.log.createMedication(in: phone.family.id, name: "Amoxicillin", unit: .milliliters)
        try phone.log.archiveMedication(amoxicillin.id)
        let data = zip(["Medication.csv": "Time,Medication,Amount,Notes\n2026-11-20T10:00:00Z,TYLENOL,2.5 ml,\n2026-11-20T11:00:00Z,amoxicillin,5 mL,\n"])

        let summary = try phone.log.importMango(data, for: baby.id)

        #expect(summary.createdMedications.isEmpty)
        #expect(try phone.log.medications(in: phone.family.id, includeArchived: true).count == 2)
        #expect(try payloads(phone, baby, .dose) == [
            .dose(Dose(medicationID: tylenol.id, at: utc(2026, 11, 20, 10), amount: 2.5)),
            .dose(Dose(medicationID: amoxicillin.id, at: utc(2026, 11, 20, 11), amount: 5)),
        ])
    }

    @Test("A Medication's unit comes from Mango's amount, and an unknown unit becomes Other with its text")
    func medicineUnits() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let data = zip(["Medication.csv": """
            Time,Medication,Amount,Notes
            2026-11-20T08:00:00Z,Ibuprofen,50 mg,
            2026-11-20T09:00:00Z,Vitamin D,400 IU,
            2026-11-20T10:00:00Z,Saline,2 Drops,
            2026-11-20T11:00:00Z,Zinc,1 tab,
            2026-11-20T12:00:00Z,Probiotic,1 capsule,

            """])

        try phone.log.importMango(data, for: baby.id)

        let units = Dictionary(uniqueKeysWithValues: try phone.log.medications(in: phone.family.id).map { ($0.name, $0.unit) })
        #expect(units == [
            "Ibuprofen": .milligrams, "Vitamin D": .units, "Saline": .drops, "Zinc": .tablets,
            "Probiotic": .other("capsule"),
        ])
    }

    @Test("A new Medication takes its unit from any row of that name in the file, even a later one")
    func medicineUnitFromLaterRow() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let data = zip(["Medication.csv": "Time,Medication,Amount,Notes\n2026-11-20T13:00:00Z,Gripe water,,\n2026-11-20T14:00:00Z,gripe water,5 ml,\n"])

        let summary = try phone.log.importMango(data, for: baby.id)

        #expect(summary.createdMedications == ["Gripe water"])
        let medications = try phone.log.medications(in: phone.family.id)
        let gripeWater = try #require(medications.first)
        #expect(medications.count == 1)
        #expect(gripeWater.unit == .milliliters)
        #expect(try payloads(phone, baby, .dose) == [
            .dose(Dose(medicationID: gripeWater.id, at: utc(2026, 11, 20, 13))),
            .dose(Dose(medicationID: gripeWater.id, at: utc(2026, 11, 20, 14), amount: 5)),
        ])
    }

    @Test("Rows of a new Medication with no unit anywhere in the file are skipped, and no Medication is created")
    func medicineWithoutUnitIsSkipped() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let data = zip(["Medication.csv": "Time,Medication,Amount,Notes\n2026-11-20T13:00:00Z,Gripe water,,\n2026-11-20T14:00:00Z,Gripe water,2,\n2026-11-20T15:00:00Z,Tylenol,2.5 ml,\n"])

        let summary = try phone.log.importMango(data, for: baby.id)

        let medication = try #require(summary.files.first { $0.file == .medication })
        #expect(medication.skipped.map(\.row) == [1, 2])
        #expect(medication.skipped.map(\.reason) == [.medicationWithoutUnit(name: "Gripe water"), .medicationWithoutUnit(name: "Gripe water")])
        #expect(medication.imported == 1)
        #expect(summary.createdMedications == ["Tylenol"])
        #expect(try phone.log.medications(in: phone.family.id, includeArchived: true).map(\.name) == ["Tylenol"])
    }

    @Test("Once the parent adds a Medication with no unit in the file, importing again brings its rows in")
    func medicineWithoutUnitImportsAfterParentAddsIt() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let data = zip(["Medication.csv": "Time,Medication,Amount,Notes\n2026-11-20T13:00:00Z,Gripe water,2,\n"])
        try phone.log.importMango(data, for: baby.id)
        let gripeWater = try phone.log.createMedication(in: phone.family.id, name: "Gripe water", unit: .milliliters)

        let summary = try phone.log.importMango(data, for: baby.id)

        #expect(summary.unreadable == 0 && summary.imported == 1)
        #expect(try payloads(phone, baby, .dose) == [.dose(Dose(medicationID: gripeWater.id, at: utc(2026, 11, 20, 13), amount: 2))])
    }

    @Test("An amount in another unit than the Medication's goes to the notes instead of changing meaning")
    func medicineUnitMismatch() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        let data = zip(["Medication.csv": "Time,Medication,Amount,Notes\n2026-11-20T10:00:00Z,Tylenol,160 mg,after lunch\n2026-11-20T14:00:00Z,Tylenol,5,\n"])

        try phone.log.importMango(data, for: baby.id)

        let doses = try phone.log.entries(for: baby.id, kind: .dose).reversed()
        #expect(doses.map(\.payload) == [
            .dose(Dose(medicationID: tylenol.id, at: utc(2026, 11, 20, 10))),
            .dose(Dose(medicationID: tylenol.id, at: utc(2026, 11, 20, 14), amount: 5)),
        ])
        #expect(doses.map(\.notes) == ["160 mg · after lunch", ""])
    }

    @Test("A medicine row with no Medication name is skipped and says so")
    func medicineNeedsName() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let data = zip(["Medication.csv": "Time,Medication,Amount,Notes\n2026-11-20T10:00:00Z,,1 ml,\n"])

        let summary = try phone.log.importMango(data, for: baby.id)

        #expect(summary.files.first?.skipped.map(\.reason) == [.missingValue(column: "Medication")])
        #expect(try phone.log.medications(in: phone.family.id, includeArchived: true).isEmpty)
    }

    @Test("Medicine rows an earlier Import brought in as a Medication Custom category don't come in again as Doses or create a Medication")
    func medicineAfterCustomImport() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let legacy = try phone.log.createCustomCategory(in: phone.family.id, name: "Medication", mode: .moment, tracksNumber: true, unit: "ml")
        for at in [utc(2026, 11, 20, 13, 30), utc(2026, 11, 21, 13, 30)] {
            try phone.log.log(.custom(CustomEntry(categoryID: legacy.id, timing: .moment(at: at), value: 1)), for: baby.id, isImported: true)
        }

        let summary = try phone.log.importMango(try fixture(), for: baby.id)

        #expect(summary.files.first { $0.file == .medication }?.alreadyImported == 2)
        #expect(try phone.log.entries(for: baby.id, kind: .dose).isEmpty)
        #expect(summary.createdMedications.isEmpty)
        #expect(try phone.log.medications(in: phone.family.id, includeArchived: true).isEmpty)
    }

    @Test("Imported Entries are marked imported and credited to the Member who ran the Import")
    func credit() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        phone.log.currentMemberID = dad

        try phone.log.importMango(try fixture(), for: baby.id)

        let entries = try phone.log.entries(for: baby.id)
        #expect(entries.count == 20)
        #expect(entries.allSatisfy { $0.isImported && $0.loggedBy == dad && $0.lastEditedBy == dad })
    }

    @Test("Rows that can't be read are skipped and counted, and the rest still import")
    func unreadableRows() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        let summary = try phone.log.importMango(try fixture(), for: baby.id)

        #expect(summary.imported == 20)
        #expect(summary.unreadable == 2)
        #expect(summary.files.first { $0.file == .nursing }?.unreadable == 1)
        #expect(summary.files.first { $0.file == .bottle }?.unreadable == 1)
        #expect(summary.files.map(\.file).contains(.tummyTime) == false)
    }

    @Test("Previewing an export shows what would come in and changes nothing until it is confirmed")
    func previewThenConfirm() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        let plan = try phone.log.planMangoImport(try fixture(), for: baby.id)

        #expect(plan.summary.imported == 20)
        #expect(plan.entries(from: .nursing).count == 3)
        #expect(try phone.log.entries(for: baby.id).isEmpty)
        #expect(try phone.log.customCategories(in: phone.family.id).isEmpty)

        let summary = try phone.log.importMango(plan)

        #expect(summary == plan.summary)
        #expect(try phone.log.entries(for: baby.id).count == 20)
    }

    @Test("Each skipped row says which row it was, what it held, and why it was skipped")
    func skippedRowsExplainThemselves() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        let summary = try phone.log.importMango(try fixture(), for: baby.id)

        let nursing = try #require(summary.files.first { $0.file == .nursing }?.skipped.first)
        #expect(nursing.row == 4)
        #expect(nursing.reason == .noDuration)
        #expect(nursing.cells.first { $0.column == "Left Duration" }?.value == "0s")
        let bottle = try #require(summary.files.first { $0.file == .bottle }?.skipped.first)
        #expect(bottle.row == 4)
        #expect(bottle.reason == .unreadableValue(column: "Amount", value: "lots"))
    }

    @Test("A row with no readable time is skipped with its Time cell named")
    func unreadableTime() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let data = zip(["Diaper.csv": "Time,Kind,Notes\n2026-11-20 12:00,Wet,\n,Dirty,\n"])

        let summary = try phone.log.importMango(data, for: baby.id)

        #expect(summary.files.first?.skipped.map(\.reason) == [
            .unreadableValue(column: "Time", value: "2026-11-20 12:00"),
            .missingValue(column: "Time"),
        ])
    }

    @Test("Importing the same zip again adds nothing")
    func reimport() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        try phone.log.importMango(try fixture(), for: baby.id)
        let before = try phone.log.archive(of: phone.family.id)
        phone.clock.advance(by: .seconds(3600))

        let again = try phone.log.importMango(try fixture(), for: baby.id)

        #expect(again.imported == 0)
        #expect(again.alreadyImported == 20)
        #expect(again.createdCategories.isEmpty)
        #expect(again.createdMedications.isEmpty)
        var after = try phone.log.archive(of: phone.family.id)
        after.exportedAt = before.exportedAt
        #expect(after == before)
    }

    @Test("A first Import keeps two Bottle feeds logged in the same second, and importing again adds neither")
    func sameSecondRowsInOneImport() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let data = zip([
            "Bottle.csv": "Time,Kind,Amount,Notes\n2026-11-20T10:00:00Z,Formula,60 ml,\n2026-11-20T10:00:00Z,Breastmilk,30 ml,top-up\n",
        ])

        let first = try phone.log.importMango(data, for: baby.id)

        #expect(first.imported == 2)
        #expect(first.alreadyImported == 0)
        #expect(try payloads(phone, baby, .bottle).count == 2)

        let again = try phone.log.importMango(data, for: baby.id)

        #expect(again.imported == 0)
        #expect(again.alreadyImported == 2)
        #expect(try payloads(phone, baby, .bottle).count == 2)
    }

    @Test("A re-import skips a deleted imported Entry too, so a delete sticks")
    func reimportRespectsTrash() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        try phone.log.importMango(try fixture(), for: baby.id)
        let wet = try #require(try phone.log.entries(for: baby.id, kind: .diaper).last)
        try phone.log.deleteEntry(wet.id)

        let again = try phone.log.importMango(try fixture(), for: baby.id)

        #expect(again.imported == 0)
        #expect(try phone.log.entries(for: baby.id, kind: .diaper).count == 2)
    }

    @Test("An Entry a Member logged by hand at the same time is not mistaken for an imported one")
    func handLoggedIsNotADuplicate() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        try phone.log.logDiaperChange(for: baby.id, contents: .wet, at: utc(2026, 11, 20, 12))

        let summary = try phone.log.importMango(try fixture(), for: baby.id)

        #expect(summary.files.first { $0.file == .diaper }?.imported == 3)
        #expect(try phone.log.entries(for: baby.id, kind: .diaper).count == 4)
    }

    @Test("Another Baby's import doesn't count as already imported")
    func perBaby() throws {
        let phone = try Phone()
        let robin = try phone.addBaby("Robin")
        let wren = try phone.addBaby("Wren")
        try phone.log.importMango(try fixture(), for: robin.id)

        let summary = try phone.log.importMango(try fixture(), for: wren.id)

        #expect(summary.imported == 20)
        #expect(try phone.log.customCategories(in: phone.family.id).count == 4)
        #expect(try phone.log.medications(in: phone.family.id).count == 1)
    }

    @Test("Durations of an hour or more, colon durations, metric amounts, Celsius, and files in a folder all read")
    func formats() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let data = zip([
            "Mango Export/Sleep.csv": "Time,Duration,Notes\r\n2026-11-20T19:00:00Z,2h 0m 5s,\r\n2026-11-21T19:00:00Z,1:00:00,\r\n",
            "Mango Export/Bottle.csv": "Time,Kind,Amount,Notes\n2026-11-20T10:00:00+01:00,Breastmilk,85 ml,\n",
            "Mango Export/Weight.csv": "\u{FEFF}Time,Weight,Percentile,Notes\n2026-11-20T10:00:00Z,3.4 kg,,\n2026-11-21T10:00:00Z,3410 g,,\n",
            "Mango Export/Temperature.csv": "Time,Temperature,Notes\n2026-11-20T10:00:00Z,37.1 °C,\n",
            "__MACOSX/Mango Export/._Sleep.csv": "garbage",
        ])

        let summary = try phone.log.importMango(data, for: baby.id)

        #expect(summary.imported == 6)
        #expect(summary.unreadable == 0)
        #expect(try payloads(phone, baby, .sleep) == [
            .sleep(Sleep(start: utc(2026, 11, 20, 19), end: utc(2026, 11, 20, 21) + 5)),
            .sleep(Sleep(start: utc(2026, 11, 21, 19), end: utc(2026, 11, 21, 20))),
        ])
        #expect(try payloads(phone, baby, .bottle) == [.bottle(BottleFeed(at: utc(2026, 11, 20, 9), amount: Volume(milliliters: 85), contents: .breastMilk))])
        let weights = try payloads(phone, baby, .measurement).compactMap { payload -> Double? in
            if case .measurement(let measurement) = payload { return measurement.value }
            return nil
        }
        #expect(weights.count == 2 && abs(weights[0] - 3.4) < 1e-9 && abs(weights[1] - 3.41) < 1e-9)
        let temperature = try category(phone, "Temperature")
        #expect(try payloads(phone, baby, .custom) == [.custom(CustomEntry(categoryID: temperature.id, timing: .moment(at: utc(2026, 11, 20, 10)), value: 37.1))])
    }

    @Test("A zip without any Mango file is refused and imports nothing")
    func notMango() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        #expect(throws: MangoImportError.notAMangoExport) {
            try phone.log.importMango(zip(["photo.csv": "a,b\n1,2\n"]), for: baby.id)
        }
        #expect(throws: ZipError.notAZip) {
            try phone.log.importMango(Data("not a zip".utf8), for: baby.id)
        }
        #expect(try phone.log.entries(for: baby.id).isEmpty)
    }

    @Test("Planning a Mango Import for a new Baby previews rows and skipped rows without writing")
    func planForNewBaby() throws {
        let phone = try Phone()
        let data = zip([
            "Diaper.csv": "Time,Kind,Notes\n2026-11-20T07:00:00-05:00,Wet,\n2026-11-20T08:00:00-05:00,Unknown,\n"
        ])

        let plan = try phone.log.planMangoImport(data, forNewBabyIn: phone.family.id)

        #expect(plan.summary.imported == 1)
        #expect(plan.summary.unreadable == 1)
        #expect(try phone.log.babies(in: phone.family.id).isEmpty)
    }
}
