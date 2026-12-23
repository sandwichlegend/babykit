import BabylogCore
import Foundation
import Testing

@Suite("Start timer, Log now, or Log earlier")
struct NewEntryTimingTests {
    private let nine = utc(2026, 3, 10, 9)
    private let tummyTime = CustomCategory(familyID: FamilyID(), name: "Tummy time", mode: .timed)
    private let medicine = CustomCategory(familyID: FamilyID(), name: "Medicine", mode: .moment)

    @Test("Kinds that can be a Moment offer all three; Sleep can't be a Moment; other kinds offer none")
    func offered() {
        let sleep = EntryPayload.sleep(Sleep(start: nine))

        #expect(EntryPayload.breastfeed(Breastfeed(sides: [])).timings(category: nil) == NewEntryTiming.allCases)
        #expect(EntryPayload.pumping(PumpingSession(sides: [])).timings(category: nil) == NewEntryTiming.allCases)
        #expect(sleep.timings(category: nil) == [.startTimer, .logEarlier])
        #expect(EntryPayload.custom(tummyTime.newEntry(at: nine)).timings(category: tummyTime) == NewEntryTiming.allCases)
        #expect(EntryPayload.custom(medicine.newEntry(at: nine)).timings(category: medicine).isEmpty)
        #expect(EntryPayload.diaper(DiaperChange(at: nine, contents: .wet)).timings(category: nil).isEmpty)
    }

    @Test("A Breastfeed keeps its Sides through every timing, and starting a timer starts on the first")
    func breastfeed() {
        let moment = EntryPayload.breastfeed(Breastfeed(.moment(at: nine, sides: [.right, .left])))

        let earlier = moment.with(.logEarlier, now: nine)
        #expect(earlier == .breastfeed(Breastfeed(sides: [
            Side(breast: .right, start: utc(2026, 3, 10, 8, 30), end: utc(2026, 3, 10, 8, 45)),
            Side(breast: .left, start: utc(2026, 3, 10, 8, 45), end: nine),
        ], endedAt: nine)))
        #expect(earlier.newEntryTiming == .logEarlier)

        let started = earlier.with(.startTimer, now: nine)
        #expect(started == .breastfeed(Breastfeed(sides: [Side(breast: .right, start: nine)])))
        #expect(started.newEntryTiming == .startTimer)

        #expect(started.with(.logNow, now: nine) == .breastfeed(Breastfeed(.moment(at: nine, sides: [.right]))))
        #expect(moment.newEntryTiming == .logNow)
    }

    @Test("A Pumping session keeps its amounts and its Both Side")
    func pumping() {
        let amounts: [PumpingBreast: Volume] = [.both: Volume(milliliters: 60)]
        let running = EntryPayload.pumping(PumpingSession(sides: [Side(breast: .both, start: nine)], amounts: amounts))

        #expect(running.with(.logNow, now: nine) == .pumping(PumpingSession(.moment(at: nine, sides: [.both]), amounts: amounts)))
    }

    @Test("With no Side picked, a Breastfeed starts on Left and a Pumping session on Both")
    func noSide() {
        #expect(EntryPayload.breastfeed(Breastfeed(.moment(at: nine, sides: []))).with(.startTimer, now: nine)
            == .breastfeed(Breastfeed(sides: [Side(breast: .left, start: nine)])))
        #expect(EntryPayload.pumping(PumpingSession(.moment(at: nine, sides: []))).with(.startTimer, now: nine)
            == .pumping(PumpingSession(sides: [Side(breast: .both, start: nine)])))
    }

    @Test("A Sleep keeps its location, and logging it earlier ends it now after an hour")
    func sleep() {
        let running = EntryPayload.sleep(Sleep(start: nine, location: .crib))

        let earlier = running.with(.logEarlier, now: nine)
        #expect(earlier == .sleep(Sleep(start: utc(2026, 3, 10, 8), end: nine, location: .crib)))
        #expect(earlier.with(.startTimer, now: nine) == running)
    }

    @Test("A timed Custom category keeps its number through every timing")
    func custom() {
        let running = EntryPayload.custom(CustomEntry(categoryID: tummyTime.id, timing: .timed(start: nine, end: nil), value: 3))

        #expect(running.with(.logNow, now: nine) == .custom(CustomEntry(categoryID: tummyTime.id, timing: .moment(at: nine), value: 3)))
        #expect(running.with(.logEarlier, now: nine)
            == .custom(CustomEntry(categoryID: tummyTime.id, timing: .timed(start: utc(2026, 3, 10, 8, 30), end: nine), value: 3)))
    }
}
