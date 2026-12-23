import BabylogCore
import Foundation
import Testing

@Suite("Editing a custom schedule")
struct CustomScheduleDraftTests {
    let start = CalendarDay(year: 2026, month: 3, day: 30)

    func april(_ day: Int) -> CalendarDay { CalendarDay(year: 2026, month: 4, day: day) }

    @Test("The end date and the number of days set the same length")
    func endAndDayCount() {
        var draft = CustomScheduleDraft(start: start, dayCount: 7, target: 600)
        #expect(draft.end(in: .utc) == april(5))

        draft.dayCount = 3
        #expect(draft.end(in: .utc) == april(1))

        draft.setEnd(april(2), in: .utc)
        #expect(draft.dayCount == 4)
        #expect(draft.targets.count == 4)

        draft.setEnd(start, in: .utc)
        #expect(draft.dayCount == 1)
    }

    @Test("Moving the start keeps every target and the number of days")
    func movingStart() {
        var draft = CustomScheduleDraft(start: start, targets: [600, 500, 400])
        draft.start = april(10)

        #expect(draft.targets == [600, 500, 400])
        #expect(draft.end(in: .utc) == april(12))
    }

    @Test("Shortening then lengthening brings back the targets entered, and new days repeat the last one")
    func resizing() {
        var draft = CustomScheduleDraft(start: start, targets: [600, 500, 400])
        draft.dayCount = 1
        #expect(draft.targets == [600])

        draft.dayCount = 5
        #expect(draft.targets == [600, 500, 400, 400, 400])
    }

    @Test("The length stays between a day and a year")
    func limits() {
        var draft = CustomScheduleDraft(start: start, dayCount: 7, target: 600)
        draft.setEnd(CalendarDay(year: 2026, month: 3, day: 1), in: .utc)
        #expect(draft.dayCount == 1)

        draft.setEnd(CalendarDay(year: 2030, month: 1, day: 1), in: .utc)
        #expect(draft.dayCount == 365)
    }

    @Test("Shortening a long imported schedule by a day keeps the remaining targets")
    func importedSchedule() {
        var draft = CustomScheduleDraft(start: start, targets: Array(1...400))
        draft.dayCount -= 1
        #expect(draft.targets.last == 399)
        draft.dayCount += 1
        #expect(draft.targets.last == 400)
    }

    @Test("A steady target carries over until a day has its own")
    func reseeding() {
        var draft = CustomScheduleDraft(start: start, dayCount: 2, target: 600)
        draft.reseed(700)
        #expect(draft.targets == [700, 700])

        draft[1] = 650
        draft.reseed(800)
        #expect(draft.targets == [700, 650])
    }
}
