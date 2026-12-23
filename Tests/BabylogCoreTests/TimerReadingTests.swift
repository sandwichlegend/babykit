import BabylogCore
import Foundation
import Testing

@Suite("Reading a running timer one Side at a time")
struct TimerReadingTests {
    let start = utc(2026, 3, 10, 9)

    func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    typealias SideTime = TimerReading.SideTime

    @Test("A Breastfeed running on Left ticks Left from zero and holds Right at zero")
    func runningLeft() throws {
        let reading = try #require(TimerReading(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: at(0))]))))

        #expect(reading.breast == .left)
        #expect(!reading.isEnded)
        #expect(reading.left == SideTime(finished: 0, runningStart: at(0)))
        #expect(reading.right == SideTime(finished: 0, runningStart: nil))
        #expect(reading.rows.map(\.side) == [.left, .right])
        #expect(reading.current.totalStart == at(0))
    }

    @Test("Switching to Right holds Left at its time and ticks Right")
    func switchedToRight() throws {
        let reading = try #require(TimerReading(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: at(0), end: at(3)),
            Side(breast: .right, start: at(3)),
        ]))))

        #expect(reading.breast == .right)
        #expect(reading.left == SideTime(finished: 180, runningStart: nil))
        #expect(reading.right == SideTime(finished: 0, runningStart: at(3)))
        #expect(reading.totalStart == at(0))
    }

    @Test("Switching back to Left ticks on from Left's earlier time")
    func switchedBackToLeft() throws {
        let reading = try #require(TimerReading(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: at(0), end: at(3)),
            Side(breast: .right, start: at(3), end: at(5)),
            Side(breast: .left, start: at(5)),
        ]))))

        #expect(reading.left == SideTime(finished: 180, runningStart: at(5)))
        #expect(reading.left.totalStart == at(2))
        #expect(reading.right == SideTime(finished: 120, runningStart: nil))
        #expect(reading.current == reading.left)
        #expect(reading.totalStart == at(0))
    }

    @Test("Elapsed time excludes breaks after Continue")
    func elapsedExcludesBreaks() throws {
        let reading = try #require(TimerReading(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: at(0), end: at(3)),
            Side(breast: .right, start: at(8), continued: true),
        ]))))

        #expect(reading.elapsed(at: at(10)) == 300)
        #expect(reading.left == SideTime(finished: 180, runningStart: nil))
        #expect(reading.right == SideTime(finished: 0, runningStart: at(8)))
        #expect(reading.current == reading.right)
    }

    @Test("Pumping on one breast reads Left and Right like a Breastfeed")
    func pumpingOneBreast() throws {
        let reading = try #require(TimerReading(.pumping(PumpingSession(sides: [
            Side(breast: .right, start: at(0), end: at(4)),
            Side(breast: .left, start: at(4)),
        ]))))

        #expect(!reading.isBothPumping)
        #expect(reading.rows.map(\.side) == [.left, .right])
        #expect(reading.sideTime(for: .left) == SideTime(finished: 0, runningStart: at(4)))
        #expect(reading.sideTime(for: .right) == SideTime(finished: 240, runningStart: nil))
    }

    @Test("Pumping on Both shows one row with the whole session's time")
    func pumpingBoth() throws {
        let reading = try #require(TimerReading(.pumping(PumpingSession(sides: [
            Side(breast: .left, start: at(0), end: at(2)),
            Side(breast: .both, start: at(2)),
        ]))))

        #expect(reading.isBothPumping)
        #expect(reading.both == SideTime(finished: 0, runningStart: at(2)))
        #expect(reading.rows.count == 1)
        #expect(reading.rows.first?.side == .both)
        #expect(reading.rows.first?.time.totalStart == at(0))
    }

    @Test("Sleep and Custom timers show one row with no Side")
    func withoutSides() throws {
        let sleep = try #require(TimerReading(.sleep(Sleep(start: at(0)))))
        let custom = try #require(TimerReading(.custom(CustomEntry(categoryID: CustomCategoryID(), timing: .timed(start: at(1), end: nil)))))

        #expect(sleep.breast == nil)
        #expect(sleep.rows.map(\.side) == [nil])
        #expect(sleep.rows.first?.time == SideTime(finished: 0, runningStart: at(0)))
        #expect(custom.rows.first?.time.totalStart == at(1))
    }

    @Test("Ended timers, Moments, and kinds without a timer have no reading")
    func noReading() {
        #expect(TimerReading(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: at(0), end: at(5))], endedAt: at(5)))) == nil)
        #expect(TimerReading(.breastfeed(Breastfeed(.moment(at: at(0), sides: [.left])))) == nil)
        #expect(TimerReading(.sleep(Sleep(start: at(0), end: at(30)))) == nil)
        #expect(TimerReading(.custom(CustomEntry(categoryID: CustomCategoryID(), timing: .moment(at: at(0))))) == nil)
        #expect(TimerReading(.diaper(DiaperChange(at: at(0), contents: .wet))) == nil)
    }

    @Test("Ended readings freeze per-Side and single-row times for Live Activities staying open")
    func endedReadings() throws {
        let feed = try #require(TimerReading.ended(.breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: at(0), end: at(3)),
            Side(breast: .right, start: at(4), end: at(6)),
        ], endedAt: at(6)))))
        #expect(feed.isEnded)
        #expect(feed.left == SideTime(finished: 180, runningStart: nil))
        #expect(feed.right == SideTime(finished: 120, runningStart: nil))
        #expect(feed.rows.map(\.side) == [.left, .right])
        #expect(feed.rows.allSatisfy { !$0.time.isRunning })

        let both = try #require(TimerReading.ended(.pumping(PumpingSession(sides: [
            Side(breast: .both, start: at(0), end: at(10)),
        ], endedAt: at(10)))))
        #expect(both.isEnded)
        #expect(both.isBothPumping)
        #expect(both.rows.count == 1)
        #expect(both.rows.first?.time == SideTime(finished: 600, runningStart: nil))

        let sleep = try #require(TimerReading.ended(.sleep(Sleep(start: at(0), end: at(30)))))
        #expect(sleep.isEnded)
        #expect(sleep.breast == nil)
        #expect(sleep.rows.map(\.side) == [nil])
        #expect(sleep.rows.first?.time == SideTime(finished: 1800, runningStart: nil))

        let custom = try #require(TimerReading.ended(.custom(CustomEntry(categoryID: CustomCategoryID(), timing: .timed(start: at(0), end: at(12))))))
        #expect(custom.isEnded)
        #expect(custom.rows.first?.time == SideTime(finished: 720, runningStart: nil))

        #expect(TimerReading.ended(.sleep(Sleep(start: at(0)))) == nil)
        #expect(TimerReading.ended(.breastfeed(Breastfeed(.moment(at: at(0), sides: [.left])))) == nil)
        #expect(TimerReading.ended(.diaper(DiaperChange(at: at(0), contents: .wet))) == nil)
    }

    @Test("Decoding a TimerReading saved without isEnded defaults to running when stretchStart is present and ended when nil")
    func decodesWithoutIsEnded() throws {
        let runningJSON = """
        {"breast":"left","stretchStart":0,"finished":60,"left":{"finished":60,"runningStart":0},"right":{"finished":0},"both":{"finished":0}}
        """
        let running = try JSONDecoder().decode(TimerReading.self, from: Data(runningJSON.utf8))
        #expect(!running.isEnded)
        #expect(running.breast == .left)

        let legacyPausedJSON = """
        {"breast":"left","finished":60,"left":{"finished":60},"right":{"finished":0},"both":{"finished":0}}
        """
        let legacyPaused = try JSONDecoder().decode(TimerReading.self, from: Data(legacyPausedJSON.utf8))
        #expect(legacyPaused.isEnded)
        #expect(legacyPaused.stretchStart == nil)
    }
}
