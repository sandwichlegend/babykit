import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Merging an open editor's changes with changes made elsewhere")
struct EntryEditMergeTests {
    @Test("Editing notes while a pause lands elsewhere keeps both")
    func notesAndPause() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let base = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        let edit = EntryEdit(payload: base.payload, notes: "Fussy at the start")

        phone.clock.advance(by: .seconds(300))
        let paused = try phone.log.perform(.end, on: base.id)
        let saved = try save(edit, from: base, in: phone)

        #expect(saved.notes == "Fussy at the start")
        #expect(saved.payload == paused.payload)
        #expect(saved.breastfeed?.timing.timer?.state == .ended)
    }

    @Test("Editing a pumped amount while a Side switch lands elsewhere keeps both")
    func amountAndSideSwitch() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let base = try phone.log.startPumping(for: baby.id, on: .left).entry
        var edited = try #require(base.pumping)
        edited.amounts[.left] = Volume(milliliters: 60)
        let edit = EntryEdit(payload: .pumping(edited), notes: base.notes)

        phone.clock.advance(by: .seconds(600))
        let switched = try phone.log.perform(.switchSide, on: base.id)
        let saved = try save(edit, from: base, in: phone)

        #expect(saved.pumping?.amounts == [.left: Volume(milliliters: 60)])
        #expect(saved.pumping?.timing == switched.pumping?.timing)
        #expect(saved.pumping?.timing.breasts == [.left, .right])
    }

    @Test("Editing one breast's amount keeps the other breast's amount set elsewhere")
    func amountsMergePerBreast() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let base = try phone.log.startPumping(for: baby.id, on: .both).entry
        var edited = try #require(base.pumping)
        edited.amounts[.left] = Volume(milliliters: 60)
        let edit = EntryEdit(payload: .pumping(edited), notes: base.notes)

        try phone.log.updateEntry(base.id) { entry in
            guard case .pumping(var pumping) = entry.payload else { return }
            pumping.amounts[.right] = Volume(milliliters: 45)
            entry.payload = .pumping(pumping)
        }
        let saved = try save(edit, from: base, in: phone)

        #expect(saved.pumping?.amounts == [.left: Volume(milliliters: 60), .right: Volume(milliliters: 45)])
    }

    @Test("Editing a Dose keeps time, Medication, or amount changed elsewhere")
    func doseFieldsMerge() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 10))
        let baby = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: baby.familyID, name: "Tylenol", unit: .milliliters)
        let motrin = try phone.log.createMedication(in: baby.familyID, name: "Motrin", unit: .milliliters)

        func dose(_ medication: Medication, at hour: Int, amount: Double?) -> EntryPayload {
            .dose(Dose(medicationID: medication.id, at: utc(2026, 3, 10, hour), amount: amount))
        }

        func mergeSave(edited: EntryPayload, elsewhere: EntryPayload) throws -> EntryPayload {
            let base = try phone.log.log(dose(tylenol, at: 9, amount: 5), for: baby.id)
            try phone.log.updateEntry(base.id) { $0.payload = elsewhere }
            let saved = try save(EntryEdit(payload: edited, notes: base.notes), from: base, in: phone)
            return saved.payload
        }

        #expect(try mergeSave(edited: dose(tylenol, at: 9, amount: 2.5), elsewhere: dose(tylenol, at: 8, amount: 5)) == dose(tylenol, at: 8, amount: 2.5))
        #expect(try mergeSave(edited: dose(tylenol, at: 8, amount: 5), elsewhere: dose(tylenol, at: 9, amount: 2.5)) == dose(tylenol, at: 8, amount: 2.5))
        #expect(try mergeSave(edited: dose(tylenol, at: 9, amount: 2.5), elsewhere: dose(motrin, at: 9, amount: 5)) == dose(motrin, at: 9, amount: 2.5))
        #expect(try mergeSave(edited: dose(motrin, at: 9, amount: 5), elsewhere: dose(tylenol, at: 9, amount: 2.5)) == dose(motrin, at: 9, amount: 2.5))
        #expect(try mergeSave(edited: dose(motrin, at: 9, amount: 5), elsewhere: dose(tylenol, at: 8, amount: 5)) == dose(motrin, at: 8, amount: 5))
    }

    @Test("Editing the Sides keeps the Member's Sides over a pause elsewhere")
    func sideEditWins() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let base = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        let editedTiming = SideTiming<Breast>.timed(SideTimer(sides: [Side(breast: .right, start: utc(2026, 3, 10, 9))]))
        let edit = EntryEdit(payload: .breastfeed(Breastfeed(editedTiming)), notes: base.notes)

        phone.clock.advance(by: .seconds(300))
        try phone.log.perform(.end, on: base.id)
        let saved = try save(edit, from: base, in: phone)

        #expect(saved.breastfeed?.timing == editedTiming)
    }

    @Test("An open editor follows changes made elsewhere and keeps what the Member typed")
    func liveRebase() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        var base = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        var edit = EntryEdit(payload: base.payload, notes: base.notes)

        phone.clock.advance(by: .seconds(300))
        let switched = try phone.log.perform(.switchSide, on: base.id)
        edit = edit.merged(from: base, onto: switched)
        base = switched
        #expect(edit == EntryEdit(payload: switched.payload, notes: ""))

        edit.notes = "Latched well"
        phone.clock.advance(by: .seconds(300))
        let paused = try phone.log.perform(.end, on: base.id)
        edit = edit.merged(from: base, onto: paused)
        base = paused
        #expect(edit == EntryEdit(payload: paused.payload, notes: "Latched well"))

        let saved = try save(edit, from: base, in: phone)
        #expect(saved.payload == paused.payload)
        #expect(saved.notes == "Latched well")
    }

    @Test("A change elsewhere to a field the Member left alone replaces it")
    func untouchedFieldsFollowLatest() {
        let base = sleepEntry(Sleep(start: utc(2026, 3, 10, 13), location: .crib), notes: "Nap")
        var latest = base
        latest.payload = .sleep(Sleep(start: utc(2026, 3, 10, 13), end: utc(2026, 3, 10, 14), location: .crib))
        latest.notes = "Nap in the crib"
        let edit = EntryEdit(payload: .sleep(Sleep(start: utc(2026, 3, 10, 13), location: .contact)), notes: "Nap")

        let merged = edit.merged(from: base, onto: latest)

        #expect(merged.payload == .sleep(Sleep(start: utc(2026, 3, 10, 13), end: utc(2026, 3, 10, 14), location: .contact)))
        #expect(merged.notes == "Nap in the crib")
    }

    private func save(_ edit: EntryEdit, from base: Entry, in phone: Phone) throws -> Entry {
        try phone.log.updateEntry(base.id) { entry in
            let merged = edit.merged(from: base, onto: entry)
            entry.payload = merged.payload
            entry.notes = merged.notes
        }
    }

    private func sleepEntry(_ sleep: Sleep, notes: String) -> Entry {
        Entry(babyID: BabyID(), payload: .sleep(sleep), notes: notes, loggedBy: mum, lastEditedBy: mum, createdAt: sleep.start)
    }
}
