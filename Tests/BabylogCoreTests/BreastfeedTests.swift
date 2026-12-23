import BabylogCore
import Foundation
import Testing

extension TimerStart {
    var entry: Entry {
        switch self {
        case .started(let entry), .alreadyRunning(let entry): entry
        }
    }
}

extension Entry {
    var breastfeed: Breastfeed? {
        if case .breastfeed(let breastfeed) = payload { breastfeed } else { nil }
    }
}

@MainActor
@Suite("Breastfeeds")
struct BreastfeedTests {
    @Test("Starting a Breastfeed on a Side runs it from now")
    func startOnASide() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()

        let start = try phone.log.startBreastfeed(for: baby.id, on: .left)

        guard case .started(let entry) = start else { Issue.record("expected a started Breastfeed"); return }
        let stored = try #require(try phone.log.entry(entry.id)?.breastfeed?.timing.timer)
        #expect(stored.sides == [Side(breast: .left, start: utc(2026, 3, 10, 9))])
        #expect(stored.state == .running(Side(breast: .left, start: utc(2026, 3, 10, 9))))
        #expect(try phone.log.runningEntries(for: baby.id).map(\.id) == [entry.id])
    }

    @Test("Switching Sides ends the running Side and adds the other breast as the next Side")
    func switchSides() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry

        phone.clock.advance(by: .seconds(12 * 60))
        try phone.log.perform(.switchSide, on: feed.id)
        phone.clock.advance(by: .seconds(8 * 60))
        try phone.log.perform(.switchSide, on: feed.id)

        let sides = try #require(try phone.log.entry(feed.id)?.breastfeed?.timing.timer).sides
        #expect(sides == [
            Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 12)),
            Side(breast: .right, start: utc(2026, 3, 10, 9, 12), end: utc(2026, 3, 10, 9, 20)),
            Side(breast: .left, start: utc(2026, 3, 10, 9, 20)),
        ])
    }

    @Test("Ending a Breastfeed ends its running Side and stops it running")
    func endWhileRunning() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry

        phone.clock.advance(by: .seconds(20 * 60))
        let ended = try phone.log.perform(.end, on: feed.id)

        #expect(ended.breastfeed == Breastfeed(
            sides: [Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 20))],
            endedAt: utc(2026, 3, 10, 9, 20)
        ))
        #expect(try phone.log.runningEntries(for: baby.id).isEmpty)
        #expect(throws: TimerError.alreadyEnded) { try phone.log.perform(.switchSide, on: feed.id) }
    }

    @Test("A legacy paused Breastfeed with closed Sides and no endedAt reads as ended")
    func legacyPausedReadsAsEnded() throws {
        let start = utc(2026, 3, 10, 9)
        let stop = utc(2026, 3, 10, 9, 10)
        let legacy = Breastfeed(sides: [Side(breast: .left, start: start, end: stop)], endedAt: nil)

        #expect(legacy.timing.timer?.state == .ended)
        #expect(!legacy.timing.isRunning)
        #expect(legacy.timing.endedAt == stop)
    }

    @Test("A running Side's start can be moved earlier")
    func editRunningSideStart() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry

        let edited = try phone.log.updateEntry(feed.id) {
            guard case .breastfeed(let breastfeed) = $0.payload, var timer = breastfeed.timing.timer else { return }
            timer.sides[0].start = utc(2026, 3, 10, 8, 50)
            $0.payload = .breastfeed(Breastfeed(.timed(timer)))
        }

        #expect(edited.breastfeed?.timing.timer?.state == .running(Side(breast: .left, start: utc(2026, 3, 10, 8, 50))))
        #expect(edited.startedAt == utc(2026, 3, 10, 8, 50))
    }

    @Test("A running Side cannot start in the future")
    func runningSideStartInFuture() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry

        #expect(throws: TimerError.inFuture) {
            try phone.log.updateEntry(feed.id) {
                $0.payload = .breastfeed(Breastfeed(sides: [Side(breast: .left, start: utc(2026, 3, 10, 9, 5))]))
            }
        }
    }

    @Test("Every Side's start and end can be edited after the Breastfeed ends")
    func editSidesAfterEnd() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(10 * 60))
        try phone.log.perform(.switchSide, on: feed.id)
        phone.clock.advance(by: .seconds(10 * 60))
        try phone.log.perform(.end, on: feed.id)

        let fixed = Breastfeed(
            sides: [
                Side(breast: .left, start: utc(2026, 3, 10, 8, 55), end: utc(2026, 3, 10, 9, 8)),
                Side(breast: .right, start: utc(2026, 3, 10, 9, 9), end: utc(2026, 3, 10, 9, 15)),
            ],
            endedAt: utc(2026, 3, 10, 9, 15)
        )
        try phone.log.updateEntry(feed.id) { $0.payload = .breastfeed(fixed) }

        #expect(try phone.log.entry(feed.id)?.breastfeed == fixed)
    }

    @Test("A Side that ends before it starts is rejected and the Breastfeed stays as it was")
    func sideEndsBeforeStart() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left, at: utc(2026, 3, 10, 8, 30)).entry
        let ended = try phone.log.perform(.end, on: feed.id)

        #expect(throws: TimerError.endsBeforeStart) {
            try phone.log.updateEntry(feed.id) {
                $0.payload = .breastfeed(Breastfeed(
                    sides: [Side(breast: .left, start: utc(2026, 3, 10, 8, 30), end: utc(2026, 3, 10, 8, 20))],
                    endedAt: utc(2026, 3, 10, 8, 20)
                ))
            }
        }
        #expect(try phone.log.entry(feed.id) == ended)
    }

    @Test("Sides that overlap are rejected")
    func overlappingSides() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()

        #expect(throws: TimerError.sidesOverlap) {
            try phone.log.log(.breastfeed(Breastfeed(
                sides: [
                    Side(breast: .left, start: utc(2026, 3, 10, 8), end: utc(2026, 3, 10, 8, 20)),
                    Side(breast: .right, start: utc(2026, 3, 10, 8, 15), end: utc(2026, 3, 10, 8, 30)),
                ],
                endedAt: utc(2026, 3, 10, 8, 30)
            )), for: baby.id)
        }
        #expect(try phone.log.entries(for: baby.id).isEmpty)
    }

    @Test("A Breastfeed that ends before its last Side ends is rejected")
    func endedBeforeLastSide() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()

        #expect(throws: TimerError.endsBeforeStart) {
            try phone.log.log(.breastfeed(Breastfeed(
                sides: [Side(breast: .left, start: utc(2026, 3, 10, 8), end: utc(2026, 3, 10, 8, 20))],
                endedAt: utc(2026, 3, 10, 8, 10)
            )), for: baby.id)
        }
    }

    @Test("Only one Breastfeed runs per Baby, and starting another hands back the running one")
    func oneRunningBreastfeedPerBaby() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let first = try phone.log.startBreastfeed(for: baby.id, on: .left).entry

        let second = try phone.log.startBreastfeed(for: baby.id, on: .right)

        #expect(second == .alreadyRunning(first))
        #expect(try phone.log.entries(for: baby.id).map(\.id) == [first.id])
    }

    @Test("Once a Breastfeed stops, a new Breastfeed can start right away")
    func stoppedBreastfeedAllowsNextStart() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let first = try phone.log.startBreastfeed(for: baby.id, on: .left).entry
        phone.clock.advance(by: .seconds(60))
        try phone.log.perform(.end, on: first.id)

        guard case .started = try phone.log.startBreastfeed(for: baby.id, on: .right) else {
            Issue.record("the next Breastfeed should start once the first stopped")
            return
        }
    }

    @Test("Twins can each have a running Breastfeed")
    func breastfeedsForDifferentBabiesOverlap() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try phone.addBaby("Robin")
        let sparrow = try phone.addBaby("Sparrow")

        let robinFeed = try phone.log.startBreastfeed(for: robin.id, on: .left)
        let sparrowFeed = try phone.log.startBreastfeed(for: sparrow.id, on: .right)

        guard case .started = robinFeed, case .started = sparrowFeed else {
            Issue.record("each Baby should get a running Breastfeed")
            return
        }
    }

    @Test("A Breastfeed keeps running past any length until someone ends it")
    func timersNeverStopOnTheirOwn() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        let feed = try phone.log.startBreastfeed(for: baby.id, on: .left).entry

        phone.clock.advance(by: .seconds(30 * 60 * 60))

        #expect(try phone.log.entry(feed.id)?.payload.isRunning == true)
        #expect(try phone.log.runningEntries(for: baby.id).map(\.id) == [feed.id])
    }
}

@MainActor
@Suite("Next Side")
struct NextSideTests {
    private func feed(_ phone: Phone, _ baby: Baby, _ sides: [(Breast, minutes: Int)]) throws {
        let start = phone.clock.now
        var time = start
        var built: [Side<Breast>] = []
        for (breast, minutes) in sides {
            let end = time + TimeInterval(minutes * 60)
            built.append(Side(breast: breast, start: time, end: end))
            time = end
        }
        phone.clock.set(time)
        try phone.log.log(.breastfeed(Breastfeed(sides: built, endedAt: time)), for: baby.id)
        phone.clock.advance(by: .seconds(2 * 60 * 60))
    }

    @Test("There is no suggestion before the first Breastfeed")
    func noBreastfeedYet() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        #expect(try phone.log.nextSide(for: baby.id) == nil)
    }

    @Test("After a Breastfeed on one breast, the other breast is next")
    func oneSidedFeed() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        try feed(phone, baby, [(.left, minutes: 15)])

        #expect(try phone.log.nextSide(for: baby.id) == .right)
    }

    @Test("After a Breastfeed on both breasts, the one that got less time is next")
    func lessTimeIsNext() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        try feed(phone, baby, [(.right, minutes: 6), (.left, minutes: 15)])

        #expect(try phone.log.nextSide(for: baby.id) == .right)
    }

    @Test("When both breasts got the same time, the one the Breastfeed ended on is next")
    func tieGoesToTheLastSide() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        try feed(phone, baby, [(.left, minutes: 10), (.right, minutes: 10)])

        #expect(try phone.log.nextSide(for: baby.id) == .right)
    }

    @Test("Only the most recent Breastfeed counts, and a running one does not")
    func latestEndedBreastfeedCounts() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        try feed(phone, baby, [(.right, minutes: 15)])
        try feed(phone, baby, [(.left, minutes: 15)])
        _ = try phone.log.startBreastfeed(for: baby.id, on: .left)

        #expect(try phone.log.nextSide(for: baby.id) == .right)
    }
}
