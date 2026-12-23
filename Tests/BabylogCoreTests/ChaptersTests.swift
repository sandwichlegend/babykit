import BabylogCore
import Foundation
import Testing

@Suite("Chapters")
struct ChaptersTests {
    private let day = utc(2026, 3, 10)

    @Test("Sleep splits the day, and the stretch between two Sleeps runs from the older one's end to the newer one's start")
    func sleepAnchors() {
        let nap = sleep(13, end: 14)
        let bottle = self.bottle(12)
        let diaper = self.diaper(11.5)
        let night = sleep(2, end: 6)
        let early = self.diaper(1)

        let chapters = DayEntries(day: day, entries: [nap, bottle, diaper, night, early]).chapters(anchoredBy: .sleep)

        #expect(chapters == [
            .anchor(nap),
            .between(entries: [bottle, diaper], after: night.id, gap: 7 * 3600),
            .anchor(night),
            .between(entries: [early], after: nil, gap: nil),
        ])
    }

    @Test("Breastfeeds and Bottle feeds both split the day for Feeds, measured start to start")
    func feedsAnchors() {
        let bottle = self.bottle(15)
        let diaper = self.diaper(13)
        let sleep = self.sleep(12, end: 12.75)
        let breastfeed = self.breastfeed(11.5)

        let chapters = DayEntries(day: day, entries: [bottle, diaper, sleep, breastfeed]).chapters(anchoredBy: .feeds)

        #expect(chapters == [
            .anchor(bottle),
            .between(entries: [diaper, sleep], after: breastfeed.id, gap: 3.5 * 3600),
            .anchor(breastfeed),
        ])
    }

    @Test("Pumping sessions split the day for Pumping, measured start to start")
    func pumpingAnchors() {
        let later = pumping(16)
        let feed = bottle(14)
        let earlier = pumping(10.25)

        let chapters = DayEntries(day: day, entries: [later, feed, earlier]).chapters(anchoredBy: .pumping)

        #expect(chapters == [.anchor(later), .between(entries: [feed], after: earlier.id, gap: 5.75 * 3600), .anchor(earlier)])
    }

    @Test("The stretch after a Sleep that is still running has no gap")
    func runningSleep() {
        let later = sleep(10, end: 11)
        let feed = breastfeed(9)
        let running = sleep(8, end: nil)
        let diaper = self.diaper(7)
        let earlier = sleep(5, end: 6)

        let endsRunning = DayEntries(day: day, entries: [running, diaper, earlier]).chapters(anchoredBy: .sleep)
        let startsRunning = DayEntries(day: day, entries: [later, feed, running]).chapters(anchoredBy: .sleep)

        #expect(endsRunning == [.anchor(running), .between(entries: [diaper], after: earlier.id, gap: 2 * 3600), .anchor(earlier)])
        #expect(startsRunning == [.anchor(later), .between(entries: [feed], after: running.id, gap: nil), .anchor(running)])
    }

    @Test("A day with no anchors is one stretch with no gap")
    func noAnchors() {
        let entries = [diaper(14), bottle(12), diaper(9)]

        #expect(DayEntries(day: day, entries: entries).chapters(anchoredBy: .pumping) == [.between(entries: entries, after: nil, gap: nil)])
        #expect(DayEntries(day: day, entries: []).chapters(anchoredBy: .sleep).isEmpty)
    }

    @Test("Two anchors in a row have no stretch between them")
    func adjacentAnchors() {
        let later = bottle(12)
        let earlier = breastfeed(10)

        #expect(DayEntries(day: day, entries: [later, earlier]).chapters(anchoredBy: .feeds) == [.anchor(later), .anchor(earlier)])
    }

    @Test("A stretch stays the same stretch while Entries join it or leave it, oldest included")
    func stableID() {
        let anchor = sleep(5, end: 6)
        let oldest = diaper(7)
        let newer = bottle(8)
        let stretch = { (entries: [Entry]) in DayEntries(day: day, entries: entries).chapters(anchoredBy: .sleep).first?.id }

        #expect(stretch([oldest, anchor]) == stretch([newer, oldest, anchor]))
        #expect(stretch([newer, oldest, anchor]) == stretch([newer, anchor]))
    }

    @Test("Every Chapter of a day has its own ID")
    func uniqueIDs() {
        let chapters = DayEntries(day: day, entries: [diaper(15), sleep(13, end: 14), bottle(12), sleep(2, end: 6), diaper(1)])
            .chapters(anchoredBy: .sleep)

        #expect(Set(chapters.map(\.id)).count == chapters.count)
    }

    private func at(_ hour: Double) -> Date { day.addingTimeInterval(hour * 3600) }

    private func entry(_ payload: EntryPayload) -> Entry {
        Entry(
            id: EntryID(rawValue: "\(payload)"),
            babyID: BabyID(rawValue: "robin"),
            payload: payload,
            loggedBy: mum,
            lastEditedBy: mum,
            createdAt: payload.startedAt ?? day
        )
    }

    private func sleep(_ start: Double, end: Double?) -> Entry {
        entry(.sleep(Sleep(start: at(start), end: end.map(at))))
    }

    private func diaper(_ hour: Double) -> Entry {
        entry(.diaper(DiaperChange(at: at(hour), contents: .wet)))
    }

    private func bottle(_ hour: Double) -> Entry {
        entry(.bottle(BottleFeed(at: at(hour))))
    }

    private func breastfeed(_ hour: Double) -> Entry {
        entry(.breastfeed(Breastfeed(.moment(at: at(hour), sides: [.left]))))
    }

    private func pumping(_ hour: Double) -> Entry {
        entry(.pumping(PumpingSession(.moment(at: at(hour), sides: [.both]))))
    }
}
