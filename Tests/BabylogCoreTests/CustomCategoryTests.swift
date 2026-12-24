import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Custom categories")
struct CustomCategoryTests {
    @Test("A single-moment Custom category with a number and unit logs Entries carrying the number")
    func momentWithNumber() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let temperature = try phone.log.createCustomCategory(
            in: phone.family.id, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°C"
        )

        let entry = try phone.log.logCustomMoment(temperature.id, for: baby.id, value: 37.2, notes: "after bath")

        #expect(try phone.log.customCategory(temperature.id)?.unit == "°C")
        #expect(entry.payload == .custom(CustomEntry(categoryID: temperature.id, timing: .moment(at: utc(2026, 3, 10, 9)), value: 37.2)))
        #expect(try phone.log.entries(for: baby.id).map(\.id) == [entry.id])
        #expect(entry.loggedBy == mum)
    }

    @Test("A Custom category without a number keeps no unit and drops any number given")
    func momentWithoutNumber() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let solids = try phone.log.createCustomCategory(in: phone.family.id, name: "Solids", mode: .moment, unit: "g")

        let entry = try phone.log.logCustomMoment(solids.id, for: baby.id, value: 12, at: utc(2026, 3, 10, 8))

        #expect(solids.unit == nil)
        #expect(!solids.tracksNumber)
        #expect(entry.payload == .custom(CustomEntry(categoryID: solids.id, timing: .moment(at: utc(2026, 3, 10, 8)))))
    }

    @Test("A timed Custom category has no Timer limit unless the Family sets one")
    func timedLimitDefault() throws {
        let phone = try Phone()
        let tummyTime = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)

        #expect(try phone.log.customCategory(tummyTime.id)?.timerLimit == nil)

        try phone.log.updateCustomCategory(tummyTime.id) { $0.timerLimit = .seconds(20 * 60) }

        #expect(try phone.log.customCategory(tummyTime.id)?.timerLimit == .seconds(20 * 60))
    }

    @Test("A timed Custom category's new Entry runs from the time it starts")
    func timedNewEntryRuns() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let bath = try phone.log.createCustomCategory(in: phone.family.id, name: "Bath", mode: .timed)

        let entry = try phone.log.log(.custom(bath.newEntry(at: phone.clock.now)), for: baby.id)

        #expect(entry.payload == .custom(CustomEntry(categoryID: bath.id, timing: .timed(start: utc(2026, 3, 10, 9), end: nil))))
        #expect(try phone.log.runningEntries(for: baby.id).map(\.id) == [entry.id])
    }

    @Test("A single moment carries no Timer limit")
    func momentHasNoLimit() throws {
        let phone = try Phone()

        let medicine = try phone.log.createCustomCategory(
            in: phone.family.id, name: "Medicine", mode: .moment, timerLimit: .seconds(60)
        )

        #expect(medicine.timerLimit == nil)
    }

    @Test("Editing a Custom category changes its name, number, and unit")
    func editCategory() throws {
        let phone = try Phone()
        let category = try phone.log.createCustomCategory(in: phone.family.id, name: "Medicine", mode: .moment)

        try phone.log.updateCustomCategory(category.id) {
            $0.name = "Vitamin D"
            $0.tracksNumber = true
            $0.unit = " drops "
        }

        let edited = try #require(try phone.log.customCategory(category.id))
        #expect(edited.name == "Vitamin D")
        #expect(edited.tracksNumber)
        #expect(edited.unit == "drops")
    }

    @Test("Custom categories are listed by name and a deleted one leaves the list but keeps its Entries")
    func deleteCategory() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let walk = try phone.log.createCustomCategory(in: phone.family.id, name: "walk", mode: .moment)
        let bath = try phone.log.createCustomCategory(in: phone.family.id, name: "Bath", mode: .timed)
        let medicine = try phone.log.createCustomCategory(in: phone.family.id, name: "Medicine", mode: .moment)
        let dose = try phone.log.logCustomMoment(medicine.id, for: baby.id)

        #expect(try phone.log.customCategories(in: phone.family.id).map(\.name) == ["Bath", "Medicine", "walk"])

        try phone.log.deleteCustomCategory(medicine.id)

        #expect(try phone.log.customCategories(in: phone.family.id).map(\.id) == [bath.id, walk.id])
        #expect(try phone.log.customCategory(medicine.id)?.name == "Medicine")
        #expect(try phone.log.entries(for: baby.id).map(\.id) == [dose.id])
    }

    @Test("A Custom category syncs as a record of its own")
    func categoryIsARecord() throws {
        let phone = try Phone()
        let category = try phone.log.createCustomCategory(
            in: phone.family.id, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°C",
            iconSymbol: "thermometer.medium", colorName: "orange"
        )

        let record = try #require(try phone.log.record(for: RecordRef(familyID: phone.family.id, type: .customCategory, id: category.id.rawValue)))
        #expect(try record.decoded(as: CustomCategory.self) == category)
    }
}
