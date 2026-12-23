import BabylogCore
import Foundation
import Testing

@Suite("Baby age")
struct BabyAgeTests {
    static let english: Calendar = {
        var calendar = Calendar.utc
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    struct Case: CustomTestStringConvertible, Sendable {
        var born: Date
        var on: Date
        var age: BabyAge
        var text: String?

        var testDescription: String { text ?? "\(age)" }
    }

    static let cases: [Case] = [
        Case(born: utc(2026, 1, 15), on: utc(2026, 1, 14), age: .beforeStart, text: nil),
        Case(born: utc(2026, 1, 15, 22), on: utc(2026, 1, 15, 6), age: .newborn, text: nil),
        Case(born: utc(2026, 1, 15), on: utc(2026, 1, 19), age: .weeksAndDays(weeks: 0, days: 4), text: "4 days"),
        Case(born: utc(2026, 1, 15), on: utc(2026, 1, 16), age: .weeksAndDays(weeks: 0, days: 1), text: "1 day"),
        Case(born: utc(2026, 1, 15), on: utc(2026, 1, 22), age: .weeksAndDays(weeks: 1, days: 0), text: "1 week"),
        Case(born: utc(2026, 1, 15), on: utc(2026, 2, 28), age: .weeksAndDays(weeks: 6, days: 2), text: "6 weeks, 2 days"),
        Case(born: utc(2026, 1, 15), on: utc(2026, 4, 14), age: .weeksAndDays(weeks: 12, days: 5), text: "12 weeks, 5 days"),
        Case(born: utc(2026, 1, 15), on: utc(2026, 4, 15), age: .monthsAndDays(months: 3, days: 0), text: "3 months"),
        Case(born: utc(2026, 1, 31), on: utc(2026, 4, 29), age: .weeksAndDays(weeks: 12, days: 4), text: "12 weeks, 4 days"),
        Case(born: utc(2026, 1, 31), on: utc(2026, 4, 30), age: .monthsAndDays(months: 3, days: 0), text: "3 months"),
        Case(born: utc(2026, 1, 31), on: utc(2026, 5, 1), age: .monthsAndDays(months: 3, days: 1), text: "3 months, 1 day"),
        Case(born: utc(2027, 11, 30), on: utc(2028, 2, 28), age: .weeksAndDays(weeks: 12, days: 6), text: "12 weeks, 6 days"),
        Case(born: utc(2027, 11, 30), on: utc(2028, 2, 29), age: .monthsAndDays(months: 3, days: 0), text: "3 months"),
        Case(born: utc(2026, 1, 15), on: utc(2026, 5, 27), age: .monthsAndDays(months: 4, days: 12), text: "4 months, 12 days"),
        Case(born: utc(2026, 1, 15), on: utc(2028, 1, 14), age: .monthsAndDays(months: 23, days: 30), text: "23 months, 30 days"),
        Case(born: utc(2026, 1, 15), on: utc(2028, 1, 15), age: .yearsAndMonths(years: 2, months: 0), text: "2 years"),
        Case(born: utc(2026, 1, 15), on: utc(2028, 4, 20), age: .yearsAndMonths(years: 2, months: 3), text: "2 years, 3 months"),
        Case(born: utc(2024, 2, 29), on: utc(2026, 2, 27), age: .monthsAndDays(months: 23, days: 30), text: "23 months, 30 days"),
        Case(born: utc(2024, 2, 29), on: utc(2026, 2, 28), age: .yearsAndMonths(years: 2, months: 0), text: "2 years"),
    ]

    @Test("Age counts calendar days on start of day, in weeks, then months, then years, leaving out zero units", arguments: cases)
    func age(_ test: Case) {
        let age = BabyAge(from: test.born, to: test.on, calendar: Self.english)

        #expect(age == test.age)
        #expect(age.formattedComponents(calendar: Self.english) == test.text)
    }

    @Test("A Baby born 6 weeks early has a Corrected age from the due date until 24 months")
    func correctedAge() {
        let robin = Baby(familyID: FamilyID(), name: "Robin", birthDate: utc(2026, 1, 1), sex: .female, dueDate: utc(2026, 2, 12))

        #expect(robin.age(at: utc(2026, 2, 1), calendar: .utc) == .weeksAndDays(weeks: 4, days: 3))
        #expect(robin.correctedAge(at: utc(2026, 2, 1), calendar: .utc) == .beforeStart)
        #expect(robin.correctedAge(at: utc(2026, 2, 12), calendar: .utc) == .newborn)
        #expect(robin.correctedAge(at: utc(2026, 5, 20), calendar: .utc) == .monthsAndDays(months: 3, days: 8))
        #expect(robin.correctedAge(at: utc(2027, 12, 31), calendar: .utc) == .monthsAndDays(months: 22, days: 19))
        #expect(robin.correctedAge(at: utc(2028, 1, 2), calendar: .utc) == nil)
    }

    @Test("A Baby born on time, or with no due date, has no Corrected age")
    func noCorrectedAge() {
        let onTime = Baby(familyID: FamilyID(), name: "Wren", birthDate: utc(2026, 1, 1), sex: .male, dueDate: utc(2026, 1, 10))
        let noDueDate = Baby(familyID: FamilyID(), name: "Kit", birthDate: utc(2026, 1, 1), sex: .male)

        #expect(onTime.correctedAge(at: utc(2026, 3, 1), calendar: .utc) == nil)
        #expect(noDueDate.correctedAge(at: utc(2026, 3, 1), calendar: .utc) == nil)
    }
}

@Suite("Baby initials and avatar color")
struct BabyInitialsTests {
    @Test("Initials are the first letters of the first and last words", arguments: [
        ("Robin", "R"),
        ("robin grace lee", "RL"),
        ("  Mary   Ann ", "MA"),
        ("élise", "É"),
        ("", "?"),
        ("   ", "?"),
    ])
    func initials(name: String, initials: String) {
        #expect(Baby.initials(of: name) == initials)
    }

    @Test("A Baby's avatar color comes from their ID alone, the same on every launch")
    func colorIsStable() {
        #expect(BabyID(rawValue: "robin").avatarColorIndex(paletteCount: 1_000_003) == 413_258)
        #expect((0..<50).allSatisfy { (0..<8).contains(BabyID(rawValue: "baby-\($0)").avatarColorIndex(paletteCount: 8)) })
    }
}
