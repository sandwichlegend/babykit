import BabylogCore
import Foundation
import Testing

@Suite("At a glance on the Home Screen")
struct GlanceItemTests {
    private let four = utc(2026, 3, 10, 16)
    private let baby = BabyID()

    private func entry(_ payload: EntryPayload) -> Entry {
        Entry(babyID: baby, payload: payload, loggedBy: MemberID(), lastEditedBy: MemberID(), createdAt: four)
    }

    private func hours(_ count: Double) -> Date {
        four.addingTimeInterval(-count * 60 * 60)
    }

    @Test("Items keep the parent's order once each, drop gone categories and Medications, and stop at the size's capacity")
    func shownItems() {
        let family = FamilyID()
        let books = CustomCategory(familyID: family, name: "Books read", mode: .moment)
        let vitamin = Medication(familyID: family, name: "Vitamin D", unit: .drops)
        let gone = CustomCategoryID()
        let chosen: [GlanceItem] = [
            .action(.sleep), .action(.custom(gone)), .action(.custom(books.id)), .action(.sleep), .action(.dose(vitamin.id)), .nextSide, .lastFeed,
        ]

        let small = GlanceItem.shown(chosen, categories: [books], medications: [vitamin], capacity: 3)
        #expect(small == [.action(.sleep), .action(.custom(books.id)), .action(.dose(vitamin.id))])
        let large = GlanceItem.shown(chosen, categories: [books], medications: [], capacity: 6)
        #expect(large == [.action(.sleep), .action(.custom(books.id)), .nextSide, .lastFeed])
        #expect(GlanceItem.shown(nil, categories: [], medications: [], capacity: 3) == GlanceItem.defaultItems)
        #expect(GlanceItem.shown([.action(.custom(gone))], categories: [], medications: [], capacity: 2) == [.lastFeed, .action(.diaper)])
    }

    @Test("Items survive Edit Widget's storage, and Measurements and Notes are never items")
    func storage() {
        for item in GlanceItem.builtIn + [.action(.custom(CustomCategoryID())), .action(.dose(MedicationID()))] {
            #expect(GlanceItem(storageKey: item.storageKey) == item)
        }
        #expect(GlanceItem(storageKey: QuickAction.measurement.storageKey) == nil)
        #expect(GlanceItem(storageKey: QuickAction.note.storageKey) == nil)
    }

    @Test("Sleep spans are clipped to the window and feeds are dots even when timed")
    func marks() {
        let window = GlanceWindow(ending: four)
        let feed = Breastfeed(sides: [Side(breast: .left, start: hours(3), end: hours(2.75))], endedAt: hours(2.75))
        let cases: [(Entry, GlanceMark?)] = [
            (entry(.sleep(Sleep(start: hours(0.01)))), .span(hours(0.01), four)),
            (entry(.sleep(Sleep(start: hours(0.5)))), .span(hours(0.5), four)),
            (entry(.diaper(DiaperChange(at: hours(2), contents: .wet))), .moment(hours(2))),
            (entry(.sleep(Sleep(start: hours(8), end: hours(5)))), .span(hours(6), hours(5))),
            (entry(.breastfeed(feed)), .moment(hours(3))),
            (entry(.diaper(DiaperChange(at: hours(7), contents: .dirty))), nil),
            (entry(.sleep(Sleep(start: hours(10), end: hours(9)))), nil),
        ]
        for (entry, mark) in cases {
            #expect(window.mark(entry) == mark)
        }
        #expect(window.position(hours(3)) == 0.5)
        #expect(window.position(hours(9)) == 0)
    }

    @Test("Awake rows show the gaps between naps and end at the present")
    func awakeHistory() {
        let window = GlanceWindow(ending: four)
        let sleeps = [
            entry(.sleep(Sleep(start: hours(3), end: hours(1)))),
            entry(.sleep(Sleep(start: hours(2), end: hours(1.5)))),
            entry(.sleep(Sleep(start: hours(8), end: hours(5)))),
        ]
        #expect(window.awakeMarks(sleeps, lastWake: hours(1)) == [
            .span(hours(5), hours(3)), .span(hours(1), four),
        ])
        #expect(window.awakeMarks([], lastWake: hours(8)) == [.span(hours(6), four)])
    }

    @Test("The six-hour axis anchors both edges and stays aligned between full hours")
    func axis() {
        let now = four.addingTimeInterval(30 * 60)
        let window = GlanceWindow(ending: now)
        #expect(window.hours(everyOther: true) == [hours(5.5), hours(3.5), hours(1.5), now])
        #expect(window.hours() == [hours(5.5), hours(4.5), hours(3.5), hours(2.5), hours(1.5), hours(0.5), now])
    }
}
