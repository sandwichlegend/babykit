import BabylogCore
import Foundation
import Testing

@Suite("Editing a Timed entry's times")
struct TimedEntryTimesTests {
    let logged = DateInterval(start: utc(2026, 3, 10, 20), end: utc(2026, 3, 10, 21))

    @Test("A later start the Member picks keeps the length, so the end moves with it")
    func laterStartKeepsLength() {
        let picked = logged.starting(at: utc(2026, 3, 10, 20, 20), endingBy: utc(2026, 3, 10, 22))

        #expect(picked == DateInterval(start: utc(2026, 3, 10, 20, 20), end: utc(2026, 3, 10, 21, 20)))
    }

    @Test("An earlier start the Member picks keeps the length, so the end moves earlier too")
    func earlierStartKeepsLength() {
        let picked = logged.starting(at: utc(2026, 3, 10, 19, 30), endingBy: utc(2026, 3, 10, 21))

        #expect(picked == DateInterval(start: utc(2026, 3, 10, 19, 30), end: utc(2026, 3, 10, 20, 30)))
    }

    @Test("A start too late to fit the length before now keeps the start and ends now")
    func startTooLateEndsAtLatest() {
        let picked = logged.starting(at: utc(2026, 3, 10, 20, 40), endingBy: utc(2026, 3, 10, 21, 10))

        #expect(picked == DateInterval(start: utc(2026, 3, 10, 20, 40), end: utc(2026, 3, 10, 21, 10)))
    }

    @Test("A start after now stops at now")
    func startAfterLatestStopsAtLatest() {
        let picked = logged.starting(at: utc(2026, 3, 10, 22), endingBy: utc(2026, 3, 10, 21, 30))

        #expect(picked == DateInterval(start: utc(2026, 3, 10, 21, 30), end: utc(2026, 3, 10, 21, 30)))
    }

    @Test("With no latest time, a picked start keeps the length")
    func startWithoutLatest() {
        let picked = logged.starting(at: utc(2026, 3, 10, 22), endingBy: nil)

        #expect(picked == DateInterval(start: utc(2026, 3, 10, 22), end: utc(2026, 3, 10, 23)))
    }

    @Test("Spec example: at 17:10 a 16:55 start keeps a 5 minute length but moves to 16:40 for 30 minutes")
    func lengthMovesStartOnlyWhenItMust() {
        let now = utc(2026, 3, 10, 17, 10)
        let times = DateInterval(start: utc(2026, 3, 10, 16, 55), end: utc(2026, 3, 10, 17, 5))

        #expect(times.lasting(5 * 60, endingBy: now).start == utc(2026, 3, 10, 16, 55))
        #expect(times.lasting(30 * 60, endingBy: now) == DateInterval(start: utc(2026, 3, 10, 16, 40), end: now))
    }

    @Test("A length the Member picks is kept, and the start moves earlier when it would end after now")
    func longerLengthMovesStartEarlier() {
        let picked = logged.lasting(90 * 60, endingBy: utc(2026, 3, 10, 21))

        #expect(picked == DateInterval(start: utc(2026, 3, 10, 19, 30), end: utc(2026, 3, 10, 21)))
    }

    @Test("A shorter length keeps the start")
    func shorterLengthKeepsStart() {
        let picked = logged.lasting(20 * 60, endingBy: utc(2026, 3, 10, 21))

        #expect(picked == DateInterval(start: utc(2026, 3, 10, 20), end: utc(2026, 3, 10, 20, 20)))
    }

    @Test("A later end the Member picks keeps the start, and stops at now")
    func laterEndKeepsStart() {
        #expect(logged.ending(at: utc(2026, 3, 10, 21, 30), endingBy: utc(2026, 3, 10, 22))
            == DateInterval(start: utc(2026, 3, 10, 20), end: utc(2026, 3, 10, 21, 30)))
        #expect(logged.ending(at: utc(2026, 3, 10, 23), endingBy: utc(2026, 3, 10, 22))
            == DateInterval(start: utc(2026, 3, 10, 20), end: utc(2026, 3, 10, 22)))
    }

    @Test("An end before the start keeps the length, so the start moves earlier with it")
    func endBeforeStartKeepsLength() {
        let picked = logged.ending(at: utc(2026, 3, 10, 19, 30), endingBy: utc(2026, 3, 10, 22))

        #expect(picked == DateInterval(start: utc(2026, 3, 10, 18, 30), end: utc(2026, 3, 10, 19, 30)))
    }
}
