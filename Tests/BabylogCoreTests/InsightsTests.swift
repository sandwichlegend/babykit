import BabylogCore
import Foundation
import Testing

@MainActor
struct InsightLog {
    struct Day {
        var breastfeeds: [Int] = stride(from: 30, to: 1440, by: 180).map { $0 }
        var bottles: [(minute: Int, milliliters: Double)] = []
        var wet = 6
        var dirty = 2
        var mixed = 0
        var sleeps: [(start: Int, end: Int)] = [(60, 240), (540, 630), (780, 840), (960, 1020), (1200, 1410)]
        var pumped: [Double] = []
        var skip: (Date) -> Bool = { _ in false }
    }

    let phone: Phone
    let baby: Baby

    init(now: Date = utc(2026, 3, 10, 21)) throws {
        phone = try Phone(now: now)
        baby = try phone.addBaby(born: utc(2025, 12, 9))
    }

    var log: BabyLog { phone.log }
    var now: Date { phone.clock.now }

    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let start = Calendar.utc.date(byAdding: .day, value: day, to: Calendar.utc.startOfDay(for: now))!
        return Calendar.utc.date(byAdding: .minute, value: hour * 60 + minute, to: start)!
    }

    @discardableResult
    func add(_ payload: EntryPayload, for baby: Baby? = nil, notes: String = "") throws -> Entry? {
        guard (payload.endedAt ?? now) <= now else { return nil }
        return try log.log(payload, for: (baby ?? self.baby).id, notes: notes)
    }

    func breastfeed(_ start: Date) throws {
        let switched = start.addingTimeInterval(8 * 60)
        let end = switched.addingTimeInterval(7 * 60)
        try add(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: start, end: switched), Side(breast: .right, start: switched, end: end)], endedAt: end)))
    }

    func logDays(_ days: ClosedRange<Int>, _ shape: (Int) -> Day = { _ in Day() }) throws {
        try log.transaction {
            for day in days {
                let spec = shape(day)
                @MainActor func log(_ moment: Date, _ payload: EntryPayload) throws {
                    if !spec.skip(moment) { try add(payload) }
                }
                for minute in spec.breastfeeds where !spec.skip(at(day, 0, minute)) {
                    try breastfeed(at(day, 0, minute))
                }
                for bottle in spec.bottles {
                    try log(at(day, 0, bottle.minute), .bottle(BottleFeed(at: at(day, 0, bottle.minute), amount: Volume(milliliters: bottle.milliliters))))
                }
                for index in 0..<spec.wet {
                    let moment = at(day, 1, index * 1440 / max(spec.wet, 6))
                    try log(moment, .diaper(DiaperChange(at: moment, contents: .wet)))
                }
                for minute in [600, 1080, 300].prefix(spec.dirty) {
                    try log(at(day, 0, minute), .diaper(DiaperChange(at: at(day, 0, minute), contents: .dirty)))
                }
                for minute in [900, 1260].prefix(spec.mixed) {
                    try log(at(day, 0, minute), .diaper(DiaperChange(at: at(day, 0, minute), contents: .both)))
                }
                for sleep in spec.sleeps {
                    try log(at(day, 0, sleep.start), .sleep(Sleep(start: at(day, 0, sleep.start), end: at(day, 0, sleep.end))))
                }
                for (index, milliliters) in spec.pumped.enumerated() {
                    let moment = at(day, 8 + index * 6)
                    try log(moment, .pumping(PumpingSession(.moment(at: moment, sides: [.both]), amounts: [.both: Volume(milliliters: milliliters)])))
                }
            }
        }
    }

    func report(units: UnitSystem = .metric, dismissals: [HighlightDismissal] = []) throws -> InsightReport {
        try log.insights(for: baby.id, unitSystem: units, calendar: .utc, dismissals: dismissals)
    }

    func highlight(units: UnitSystem = .metric, dismissals: [HighlightDismissal] = []) throws -> Highlight? {
        try report(units: units, dismissals: dismissals).highlight
    }

    func measures(_ dismissals: [HighlightDismissal] = []) throws -> [HighlightMeasure] {
        try highlight(dismissals: dismissals)?.observations.map(\.measure) ?? []
    }

    func setOvernight(_ start: Int, _ end: Int) throws {
        _ = try log.updateFamily(phone.family.id) { $0.settings.overnight = OvernightWindow(start: ClockTime(hour: start), end: ClockTime(hour: end)) }
    }
}

@MainActor
@Suite("Highlights")
struct InsightsTests {
    static let recent = -4 ... -1

    @Test("Three steady weeks, or too little history even through a big drop, show no Highlight")
    func quiet() throws {
        let steady = try InsightLog()
        try steady.logDays(-20...0)
        #expect(try steady.highlight() == nil)

        let short = try InsightLog()
        try short.logDays(-6...0) { InsightLog.Day(wet: $0 >= -4 ? 2 : 6) }
        #expect(try short.highlight() == nil)
    }

    @Test("A drop on two of the last four days doesn't qualify, and on three it does")
    func recurrence() throws {
        let twice = try InsightLog()
        try twice.logDays(-20...0) { InsightLog.Day(wet: (-2 ... -1).contains($0) ? 3 : 6) }
        #expect(try twice.highlight() == nil)

        let thrice = try InsightLog()
        try thrice.logDays(-20...0) { InsightLog.Day(wet: (-3 ... -1).contains($0) ? 3 : 6) }
        let highlight = try #require(try thrice.highlight())
        #expect(highlight.routine == .diapers)
        #expect(highlight.observations.map(\.measure) == [.wetDiapers, .totalDiapers])
        #expect(highlight.headline == "Fewer wet diapers")
        #expect(highlight.lead.detail == "3 a day (median) vs. 6 a day. 3 of 4 days outside the usual range")
    }

    @Test("Each observation carries the dates and values its chart shows")
    func evidence() throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { InsightLog.Day(wet: Self.recent.contains($0) ? 3 : 6) }
        let wet = try #require(try book.highlight()?.lead)

        #expect(wet.samples.map(\.day) == (-11 ... -1).map { book.at($0, 0) })
        #expect(wet.samples.map(\.value) == Array(repeating: 6, count: 7) + Array(repeating: 3, count: 4))
        #expect(wet.samples.filter(\.isRecent).count == 4)
        #expect(wet.samples.filter(\.standsOut).map(\.day) == Self.recent.map { book.at($0, 0) })
        #expect((wet.usualLow, wet.usualHigh) == (6, 6))
        #expect(wet.samples.last?.label == "3")
        #expect(wet.destination == .chart(.diaper))
        #expect(try book.highlight()?.windowLabel == "Mar 6 – Mar 9 vs. Feb 27 – Mar 5")
    }

    @Test("A drop inside the usual range is ordinary variation, so a clear Sleep shift wins over diaper priority")
    func usualRange() throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { day in
            var spec = InsightLog.Day(wet: Self.recent.contains(day) ? 6 : [6, 7, 8][(day + 30) % 3])
            if Self.recent.contains(day) { spec.sleeps[4] = (1170, 1430) }
            return spec
        }
        let highlight = try #require(try book.highlight())
        #expect(highlight.routine == .sleep)
        #expect(highlight.lead.measure == .firstOvernightSleep)
        #expect(highlight.lead.direction == .up)
        #expect(!highlight.observations.contains { $0.measure.routine == .diapers })
    }

    @Test("Diaper logging that stops is a gap, not fewer diapers, while feeding can still qualify")
    func diaperGap() throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { day in
            guard Self.recent.contains(day) else { return InsightLog.Day() }
            return InsightLog.Day(breastfeeds: [30, 270, 510, 750, 990], wet: 0, dirty: 0)
        }
        let highlight = try #require(try book.highlight())
        #expect(highlight.routine == .feeding)
        #expect(highlight.observations.contains { $0.measure == .breastfeeds && $0.direction == .down })
        #expect(!highlight.observations.contains { $0.measure == .totalFeeds })
    }

    @Test("A day logged only until noon counts as missing, so a drop it seems to show doesn't qualify")
    func partialDays() throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { day in
            var spec = InsightLog.Day()
            if Self.recent.contains(day) { spec.skip = { $0 >= book.at(day, 9) } }
            return spec
        }
        #expect(try book.highlight() == nil)
    }

    @Test("A mixed diaper counts as wet and as dirty, but once in the total")
    func mixedDiapers() throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { day in
            Self.recent.contains(day) ? InsightLog.Day(wet: 6, dirty: 0) : InsightLog.Day(wet: 2, dirty: 1, mixed: 1)
        }
        let observations = try #require(try book.highlight()?.observations)
        func baseline(_ measure: HighlightMeasure) -> Double? {
            observations.first { $0.measure == measure }?.samples.first?.value
        }
        #expect(baseline(.wetDiapers) == 3)
        #expect(baseline(.dirtyDiapers) == 2)
        #expect(baseline(.totalDiapers) == 4)
    }

    @Test("Feeds mentioned alongside fewer wet diapers only when the combined Feed count also changed, naming the kind that did")
    func diapersWithFeeding() throws {
        let both = [(660, 90.0), (1110, 90.0)]
        let swapped = try InsightLog()
        try swapped.logDays(-20...0) { day in
            Self.recent.contains(day)
                ? InsightLog.Day(breastfeeds: [30, 390, 750, 1110], bottles: [(210, 90), (570, 90), (930, 90), (1290, 90)], wet: 3)
                : InsightLog.Day(breastfeeds: [30, 270, 510, 750, 990, 1230], bottles: both)
        }
        #expect(try swapped.measures() == [.wetDiapers, .totalDiapers])

        let fewer = try InsightLog()
        try fewer.logDays(-20...0) { day in
            Self.recent.contains(day)
                ? InsightLog.Day(breastfeeds: [30, 390, 750, 1290], bottles: both, wet: 3)
                : InsightLog.Day(breastfeeds: [30, 270, 510, 750, 990, 1230], bottles: both)
        }
        let highlight = try #require(try fewer.highlight())
        #expect(highlight.observations.map(\.measure) == [.wetDiapers, .totalDiapers, .breastfeeds])
        #expect(highlight.headline == "Fewer wet diapers and fewer Breastfeeds")
    }

    @Test("Breastfeed spacing runs from one Breastfeed start to the next, so Bottle feeds between them leave it alone")
    func breastfeedSpacing() throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { day in
            Self.recent.contains(day) ? InsightLog.Day(bottles: [(50, 60), (590, 60), (1130, 60)]) : InsightLog.Day()
        }
        let highlight = try #require(try book.highlight())
        #expect(highlight.lead.measure == .bottleFeeds)
        #expect(highlight.lead.direction == .up)
        #expect(!highlight.observations.contains { $0.measure == .breastfeedInterval })

        let apart = try InsightLog()
        try apart.logDays(-20...0) { day in
            Self.recent.contains(day) ? InsightLog.Day(breastfeeds: Array(stride(from: 30, to: 1440, by: 240))) : InsightLog.Day()
        }
        let spacing = try #require(try apart.highlight()?.observations.first { $0.measure == .breastfeedInterval })
        #expect(spacing.title == "Breastfeeds further apart")
        #expect(spacing.samples.first?.label == "3h")
        #expect(spacing.samples.last?.label == "4h")
    }

    @Test("Two starts after a week of eight per day are too few to infer longer Feed gaps", arguments: [true, false])
    func sparseIntervals(bottles: Bool) throws {
        let book = try InsightLog()
        try book.logDays(-11 ... -1) { day in
            let starts = Self.recent.contains(day) ? [30, 600] : InsightLog.Day().breastfeeds
            return bottles
                ? InsightLog.Day(breastfeeds: [], bottles: starts.map { ($0, 90) })
                : InsightLog.Day(breastfeeds: starts)
        }
        #expect(try book.highlight() == nil)
    }

    @Test("Two starts of the same kind establish their interval even with another Feed in between", arguments: [true, false])
    func twoStarts(bottles: Bool) throws {
        let book = try InsightLog()
        try book.logDays(-11 ... -1) { day in
            let second = Self.recent.contains(day) ? 660 : 600
            return bottles
                ? InsightLog.Day(breastfeeds: [500], bottles: [(480, 90), (second, 90)])
                : InsightLog.Day(breastfeeds: [480, second], bottles: [(500, 90)])
        }
        let shift = try #require(try book.highlight()?.lead)
        #expect(shift.measure == (bottles ? .bottleInterval : .breastfeedInterval))
        #expect(shift.samples.first?.label == "2h")
        #expect(shift.samples.last?.label == "3h")
    }

    @Test("Shifting a cluster of Feeds past midnight keeps its two-hour spacing", arguments: [true, false])
    func midnightIntervals(bottles: Bool) throws {
        let book = try InsightLog()
        try book.logDays(-12 ... -1) { day in
            let starts = Self.recent.contains(day) ? [0, 120, 1320] : [1080, 1200, 1320]
            return bottles
                ? InsightLog.Day(breastfeeds: [], bottles: starts.map { ($0, 90) })
                : InsightLog.Day(breastfeeds: starts)
        }
        let measures = try book.measures()
        #expect(!measures.contains(bottles ? .bottleInterval : .breastfeedInterval))
    }

    @Test("A single daily Feed can move later without a 24-hour gap or a false shift near midnight")
    func onceDailyTiming() throws {
        let book = try InsightLog()
        try book.logDays(-11 ... -1) { day in
            InsightLog.Day(breastfeeds: [Self.recent.contains(day) ? 1320 : 1200])
        }
        #expect(try book.measures() == [.breastfeedTime])

        let midnight = try InsightLog()
        try midnight.logDays(-11 ... -1) { day in
            InsightLog.Day(breastfeeds: [], bottles: [(Self.recent.contains(day) ? 5 : 1435, 90)])
        }
        #expect(try midnight.highlight() == nil)
    }

    @Test("Filling in an earlier bottle across midnight keeps the same later shift dismissed")
    func dismissalAcrossMidnight() throws {
        let book = try InsightLog()
        try book.logDays(-10 ... -1) { day in
            InsightLog.Day(breastfeeds: [], bottles: [(Self.recent.contains(day) ? 75 : 5, 90)])
        }
        let original = try #require(try book.highlight())
        #expect(original.headline == "Later daily Bottle feed")
        try book.logDays(-11 ... -11) { _ in
            InsightLog.Day(breastfeeds: [], bottles: [(1435, 90)])
        }
        #expect(try book.highlight()?.headline == original.headline)
        #expect(try book.highlight(dismissals: HighlightDismissal.all(in: original)) == nil)
    }

    @Test("An unmeasured Pumping session cannot turn a partial total into a drop")
    func incompleteVolume() throws {
        let book = try InsightLog()
        try book.logDays(-11 ... -1) { day in
            InsightLog.Day(pumped: Self.recent.contains(day) ? [90] : [90, 90])
        }
        for day in Self.recent {
            try book.add(.pumping(PumpingSession(.moment(at: book.at(day, 14), sides: [.both]))))
        }
        #expect(try book.highlight() == nil)
    }

    @Test("Feeding and diapers must share three qualifying dates")
    func coincidentDates() throws {
        let book = try InsightLog()
        try book.logDays(-11 ... -1) { day in
            let fewer = (-4 ... -2).contains(day)
            var spec = InsightLog.Day(wet: day >= -3 ? 3 : 6)
            if fewer { spec.breastfeeds = [30, 390, 750, 1110] }
            return spec
        }
        #expect(try book.measures() == [.wetDiapers, .totalDiapers])
    }

    @Test("The first Sleep starting Overnight can change without an earlier nap")
    func firstStretch() throws {
        let book = try InsightLog()
        try book.logDays(-11 ... -1) { day in
            InsightLog.Day(sleeps: [(1200, day >= -3 ? 1560 : 1380)])
        }
        let stretch = try #require(try book.highlight()?.lead)
        #expect(stretch.measure == .firstOvernightSleep)
        #expect(stretch.samples.last?.label == "6h")
    }

    @Test("Fewer Sleep entries can cover the same hours when the first Overnight stretch grows")
    func consolidatedSleep() throws {
        let book = try InsightLog()
        try book.logDays(-11 ... -1) { day in
            InsightLog.Day(sleeps: Self.recent.contains(day)
                ? [(600, 780), (1200, 1620)]
                : [(30, 240), (540, 630), (840, 930), (1200, 1320), (1350, 1440)])
        }
        let highlight = try #require(try book.highlight())
        #expect(highlight.observations.map(\.measure) == [.firstOvernightSleep])
        #expect(highlight.lead.samples.first?.label == "2h")
        #expect(highlight.lead.samples.last?.label == "7h")
    }

    @Test("Extra nap time changes daily Sleep without changing the first Overnight stretch")
    func dailySleep() throws {
        let book = try InsightLog()
        try book.logDays(-11 ... -1) { day in
            InsightLog.Day(sleeps: [(60, 240), (540, day >= -4 ? 720 : 600), (1200, 1380)])
        }
        let highlight = try #require(try book.highlight())
        #expect(highlight.observations.map(\.measure) == [.dailySleep])
        #expect(highlight.lead.samples.first?.label == "7h")
        #expect(highlight.lead.samples.last?.label == "9h")
    }

    @Test("Larger Bottle feeds, in the Member's units")
    func bottleAmount() throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { day in
            InsightLog.Day(bottles: [(660, 0), (1110, 0)].map { ($0.0, Self.recent.contains(day) ? 150.0 : 90.0) })
        }
        let highlight = try #require(try book.highlight(units: .imperial))
        #expect(highlight.lead.measure == .bottleAmount)
        #expect(highlight.headline == "Larger Bottle feeds")
        #expect(highlight.lead.usualLabel == "3 oz")
        #expect(highlight.lead.destination == .feedingDetail(.bottle))
    }

    @Test("A once-daily bottle is compared by time of day, never as a 24-hour interval")
    func onceDailyBottle() throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { day in
            InsightLog.Day(bottles: [(Self.recent.contains(day) ? 1290 : 1170, 120)])
        }
        let highlight = try #require(try book.highlight())
        #expect(highlight.observations.map(\.measure) == [.bottleTime])
        #expect(highlight.headline == "Later daily Bottle feed")
        #expect(highlight.lead.detail == "9:30 PM (median) vs. 7:30 PM. 4 of 4 days outside the usual range")
    }

    @Test("Feeds moving out of the Family's Overnight qualify even when the daily total holds")
    func overnightShift() throws {
        func shifted(_ book: InsightLog) throws {
            try book.logDays(-20...0) { day in
                (-3...0).contains(day) ? InsightLog.Day(breastfeeds: [330, 360, 390, 570, 750, 930, 1110, 1290]) : InsightLog.Day()
            }
        }
        let usual = try InsightLog()
        try shifted(usual)
        #expect(try usual.highlight() == nil)

        let family = try InsightLog()
        try family.setOvernight(23, 5)
        try shifted(family)
        let highlight = try #require(try family.highlight())
        #expect(highlight.lead.measure == .overnightBreastfeeds)
        #expect(highlight.headline == "A larger share of Breastfeeds in Daytime")
        #expect(highlight.lead.detail.hasSuffix("4 of 4 nights outside the usual range"))
    }

    @Test("Daily pumped volume", arguments: [UnitSystem.metric, .imperial])
    func pumping(units: UnitSystem) throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { InsightLog.Day(pumped: Self.recent.contains($0) ? [120, 120] : [200, 200]) }
        let highlight = try #require(try book.highlight(units: units))
        #expect(highlight.routine == .pumping)
        #expect(highlight.headline == "Less pumped per day")
        #expect(highlight.lead.usualLabel == (units == .metric ? "400 mL" : "13.5 oz"))
    }

    @Test("Diaper changes outrank feeding, pumping, and Sleep once each qualifies")
    func priority() throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { day in
            guard Self.recent.contains(day) else { return InsightLog.Day(pumped: [200, 200]) }
            var spec = InsightLog.Day(dirty: 0, pumped: [100, 100])
            spec.sleeps[4] = (1140, 1430)
            return spec
        }
        let highlight = try #require(try book.highlight())
        #expect(highlight.routine == .diapers)
        #expect(highlight.lead.measure == .dirtyDiapers)
        #expect(highlight.observations.allSatisfy { $0.measure.routine == .diapers })
    }

    @Test("A dismissed shift stays hidden while it holds, and its reversal still shows")
    func dismissal() throws {
        let book = try InsightLog(now: utc(2026, 3, 10, 23, 59))
        try book.logDays(-20...0) { InsightLog.Day(wet: $0 >= -3 ? 3 : 6) }
        let dropped = try #require(try book.highlight())
        let dismissed = HighlightDismissal.all(in: dropped)
        #expect(try book.highlight(dismissals: dismissed) == nil)

        book.phone.clock.advance(by: .seconds(86_400))
        try book.logDays(0...0) { _ in InsightLog.Day(wet: 3) }
        #expect(try book.highlight()?.lead.measure == .wetDiapers)
        #expect(try book.highlight(dismissals: dismissed) == nil, "The same shift came back")

        book.phone.clock.advance(by: .seconds(10 * 86_400))
        try book.logDays(-9...0) { InsightLog.Day(wet: $0 >= -3 ? 6 : 3) }
        let reversal = try #require(try book.highlight(dismissals: dismissed))
        #expect(reversal.lead.measure == .wetDiapers)
        #expect(reversal.lead.direction == .up)
    }

    @Test("A later drop in bottle size can qualify once the dismissed shift has left the comparison")
    func newBaselineAfterDismissal() throws {
        let book = try InsightLog()
        func logBottles(usual: Double, recent: Double) throws {
            try book.logDays(-11 ... -1) { day in
                InsightLog.Day(bottles: [(600, Self.recent.contains(day) ? recent : usual)])
            }
        }
        try logBottles(usual: 60, recent: 45)
        let first = try #require(try book.highlight())
        let dismissed = HighlightDismissal.all(in: first)
        #expect(try book.highlight(dismissals: dismissed) == nil)
        book.phone.clock.advance(by: .seconds(60 * 86_400))
        try logBottles(usual: 150, recent: 100)
        let later = try #require(try book.highlight(dismissals: dismissed))
        #expect(later.lead.measure == .bottleAmount)
        #expect(later.lead.direction == .down)
    }

    @Test("Notes and an Entry's notes never change the Highlight or its fingerprint")
    func notesIgnored() throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { InsightLog.Day(wet: Self.recent.contains($0) ? 3 : 6) }
        let before = try book.report()

        try book.add(.note(Note(at: book.at(-3, 10))), notes: "Pediatrician visit, fewer wet diapers?")
        try book.add(.measurement(BabyMeasurement(at: book.at(-3, 11), kind: .weight, value: 5.2)), notes: "Weighed at the pharmacy")
        #expect(try book.report() == before)
        let entry = try #require(try book.add(.diaper(DiaperChange(at: book.at(-2, 4, 10), contents: .wet))))
        let after = try book.report()

        #expect(after.highlight?.headline == before.highlight?.headline)
        let lead = try #require(after.highlight?.lead)
        #expect(lead.samples.map(\.value).suffix(4) == [3, 3, 4, 3])

        try book.log.updateEntry(entry.id) { $0.notes = "After the visit" }
        #expect(try book.report() == after)
    }

    @Test("Each Baby gets their own Highlight: Robin's from the sample log, none for Wren's two days", arguments: [1, 9, 14, 21])
    func sampleSeed(hour: Int) throws {
        let now = utc(2026, 3, 10, hour)
        let phone = try Phone(now: now)
        let family = try phone.log.replaceAll(with: .sample(.insights, now: now, calendar: .utc, member: mum))
        let babies = try phone.log.babies(in: family)
        let robin = try #require(babies.first { $0.name == "Robin" })
        let wren = try #require(babies.first { $0.name == "Wren" })

        let highlight = try #require(try phone.log.insights(for: robin.id, calendar: .utc).highlight)
        #expect(highlight.headline == "Fewer wet diapers and fewer Breastfeeds")
        #expect(try phone.log.insights(for: wren.id, calendar: .utc).highlight == nil)
    }

    @Test("The fingerprint holds while nothing changes and moves with an Entry, the Family's Overnight, or a completed Overnight")
    func fingerprint() throws {
        let book = try InsightLog()
        try book.logDays(-14...0)
        let first = try book.log.insightFingerprint(for: book.baby.id, calendar: .utc)
        #expect(try book.log.insightFingerprint(for: book.baby.id, calendar: .utc) == first)

        try book.add(.diaper(DiaperChange(at: book.at(0, 20, 30), contents: .wet)))
        let added = try book.log.insightFingerprint(for: book.baby.id, calendar: .utc)
        #expect(added != first)

        try book.setOvernight(20, 6)
        let overnight = try book.log.insightFingerprint(for: book.baby.id, calendar: .utc)
        #expect(overnight != added)

        book.phone.clock.set(book.at(1, 5, 59))
        let beforeEnd = try book.log.insightFingerprint(for: book.baby.id, calendar: .utc)
        book.phone.clock.advance(by: .seconds(60))
        #expect(try book.log.insightFingerprint(for: book.baby.id, calendar: .utc) != beforeEnd)
    }

    @Test("A report survives a round trip through JSON for the on-device cache")
    func codable() throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { InsightLog.Day(wet: Self.recent.contains($0) ? 3 : 6) }
        let report = try book.report()
        #expect(report.highlight != nil)
        #expect(try JSONDecoder().decode(InsightReport.self, from: JSONEncoder().encode(report)) == report)
    }
}
