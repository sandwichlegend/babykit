import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Ask queries")
struct AskQueriesTests {
    @Test("The summary counts each kind over the last days, in the Member's units")
    func summary() throws {
        let book = try InsightLog()
        try book.logDays(-2...0) { _ in InsightLog.Day(bottles: [(420, 90)], pumped: [120]) }

        let summary = try book.log.askSummary(for: book.baby.id, days: 2, unitSystem: .imperial, calendar: .utc)

        #expect(summary.window == DateInterval(start: book.at(-2, 21), end: book.at(0, 21)))
        #expect(summary.breastfeeds == 16)
        #expect(summary.bottleFeeds == 2)
        #expect(summary.feeds == 18)
        #expect(summary.bottleMilliliters == 180)
        #expect(summary.wetDiapers == 12)
        #expect(summary.dirtyDiapers == 4)
        #expect(summary.diaperChanges == 16)
        #expect(summary.pumpingSessions == 2)
        #expect(summary.sleep == 19 * 3600.0)
        #expect(summary.formattedForTool.contains("avg 3 oz per measured bottle"))
        #expect(summary.formattedForTool.contains("Last 2 days (Mar 8 – Mar 10, 2026):"))
        #expect(summary.formattedForTool.contains("Pumping 2 sessions total, 2 measured. Pumped 8.1 oz total, avg 4.1 oz per day, avg 4.1 oz per measured session"))
    }

    @Test("A historical summary includes both dates and averages only measured sessions")
    func dateSummary() throws {
        let book = try InsightLog()
        let other = try book.phone.addBaby("Wren")
        func pump(_ at: Date, _ milliliters: Double?, for baby: Baby? = nil) throws {
            let amounts = milliliters.map { [PumpingBreast.both: Volume(milliliters: $0)] } ?? [:]
            try book.add(.pumping(PumpingSession(.moment(at: at, sides: [.both]), amounts: amounts)), for: baby)
        }
        try pump(utc(2026, 1, 19, 23, 59), 500)
        try pump(utc(2026, 1, 20, 0), 100)
        try pump(utc(2026, 1, 20, 12), nil)
        try pump(utc(2026, 1, 22, 23, 59), 140)
        try pump(utc(2026, 1, 23, 0), 500)
        try pump(utc(2026, 1, 20, 9), 500, for: other)
        let deleted = try #require(try book.add(.pumping(PumpingSession(.moment(at: utc(2026, 1, 21, 9), sides: [.both]), amounts: [.both: Volume(milliliters: 500)]))))
        _ = try book.log.deleteEntry(deleted.id)
        try book.add(.sleep(Sleep(start: utc(2026, 1, 19, 22), end: utc(2026, 1, 20, 2))))

        let range = try AskSummaryPeriod(startDate: "2026-01-20", endDate: "2026-01-22", now: book.now, calendar: .utc)
        let summary = try book.log.askSummary(for: book.baby.id, period: range, unitSystem: .metric, calendar: .utc)

        #expect(summary.days == 3)
        #expect(summary.window == DateInterval(start: utc(2026, 1, 20, 0), end: utc(2026, 1, 23, 0)))
        #expect(summary.pumpingSessions == 3)
        #expect(summary.measuredPumpingSessions == 2)
        #expect(summary.pumpedMilliliters == 240)
        #expect(summary.sleep == 2 * 3600)
        #expect(summary.longestSleep == nil)
        let text = summary.formattedForTool
        #expect(text.hasPrefix("Jan 20 – Jan 22, 2026 (3 days):"))
        #expect(text.contains("Pumping 3 sessions total, 2 measured. Pumped 240 mL total, avg 80 mL per day, avg 120 mL per measured session (1 without an amount, excluded from the session average)"))

        let imperial = try book.log.askSummary(for: book.baby.id, period: range, unitSystem: .imperial, calendar: .utc)
        #expect(imperial.formattedForTool.contains("8.1 oz total, avg 2.7 oz per day, avg 4.1 oz per measured session"))
    }

    @Test("A date range through today stops at now, and a day with nothing logged says so")
    func dateSummaryToday() throws {
        let book = try InsightLog()
        try book.add(.pumping(PumpingSession(.moment(at: book.at(0, 8), sides: [.both]), amounts: [.both: Volume(milliliters: 90)])))
        try book.add(.pumping(PumpingSession(.moment(at: book.now, sides: [.both]), amounts: [.both: Volume(milliliters: 30)])))
        let now = book.now
        book.phone.clock.set(book.at(0, 23))
        try book.add(.pumping(PumpingSession(.moment(at: book.at(0, 22), sides: [.both]), amounts: [.both: Volume(milliliters: 500)])))
        book.phone.clock.set(now)

        let today = try AskSummaryPeriod(startDate: "2026-03-09", endDate: "2026-03-10", now: book.now, calendar: .utc)
        let summary = try book.log.askSummary(for: book.baby.id, period: today, calendar: .utc)
        #expect(summary.window == DateInterval(start: book.at(-1, 0), end: book.now))
        #expect(summary.pumpedMilliliters == 120)
        #expect(summary.formattedForTool.hasPrefix("Mar 9 – Mar 10, 2026 (2 days, today up to now):"))
        #expect(summary.formattedForTool.contains("avg 60 mL per day, avg 60 mL per measured session"))

        let empty = try AskSummaryPeriod(startDate: "2025-12-31", endDate: "2025-12-31", now: book.now, calendar: .utc)
        #expect(try book.log.askSummary(for: book.baby.id, period: empty, calendar: .utc).formattedForTool.contains("Pumping: no sessions logged"))
        let rolling = try book.log.askSummary(for: book.baby.id, days: 1, calendar: .utc).formattedForTool
        #expect(rolling.contains("Pumping 2 sessions"))
        #expect(rolling.contains("avg 120 mL per day, avg 60 mL per measured session"))
    }

    @Test("Pumping without measured amounts never reports zero volume")
    func missingPumpingAmounts() throws {
        let book = try InsightLog()
        try book.add(.pumping(PumpingSession(.moment(at: book.at(0, 8), sides: [.both]))))
        let text = try book.log.askSummary(for: book.baby.id, days: 1, calendar: .utc).formattedForTool
        #expect(text.contains("Pumping 1 session, no amounts recorded"))
        #expect(!text.contains("mL"))
    }

    @Test("Dates are local days, so a range across the spring clock change still starts and ends at local midnight")
    func dateSummaryDST() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        let book = try InsightLog()
        let range = try AskSummaryPeriod(startDate: "2026-03-07", endDate: "2026-03-08", now: book.now, calendar: newYork)
        let summary = try book.log.askSummary(for: book.baby.id, period: range, calendar: newYork)
        #expect(summary.days == 2)
        #expect(summary.window == DateInterval(start: utc(2026, 3, 7, 5), end: utc(2026, 3, 9, 4)))
        #expect(summary.window.duration == 47 * 3600)

        var havana = Calendar(identifier: .gregorian)
        havana.timeZone = try #require(TimeZone(identifier: "America/Havana"))
        let midnightChange = try AskSummaryPeriod(startDate: "2026-03-08", endDate: "2026-03-09", now: book.now, calendar: havana)
        #expect(midnightChange.days == 2)
    }

    @Test("Dates that can't be read, don't exist, run backwards, or haven't happened yet say why instead of picking other days")
    func invalidDates() {
        func error(_ start: String, _ end: String) -> AskDateRangeError? {
            do {
                _ = try AskSummaryPeriod(startDate: start, endDate: end, now: utc(2026, 3, 10, 21), calendar: .utc)
                return nil
            } catch {
                return error
            }
        }
        #expect(error("٢٠٢٦-٠٣-٠١", "2026-03-02") == .malformed("٢٠٢٦-٠٣-٠١"))
        #expect(error("03/01/2026", "2026-03-02") == .malformed("03/01/2026"))
        #expect(error("2026-3-1", "2026-03-02") == .malformed("2026-3-1"))
        #expect(error("2026-02-29", "2026-03-01") == .impossible("2026-02-29"))
        #expect(error("2026-13-01", "2026-03-01") == .impossible("2026-13-01"))
        #expect(error("2026-03-05", "2026-03-01") == .reversed(start: "2026-03-05", end: "2026-03-01"))
        #expect(error("2026-03-09", "2026-03-11") == .future("2026-03-11", today: "2026-03-10"))
        #expect(error("2024-02-29", "2026-03-10") == nil)
    }

    @Test("Intervals give the time between Feeds, wake windows, and Sleep stretches")
    func intervals() throws {
        let book = try InsightLog()
        try book.logDays(-14...0)

        let intervals = try book.log.askIntervals(for: book.baby.id, days: 7, calendar: .utc)

        #expect(intervals.feedIntervalAverage == 3 * 3600.0)
        #expect(intervals.feedIntervalShortest == 3 * 3600.0)
        #expect(intervals.lastFeedAt == book.at(0, 18, 30))
        #expect(intervals.sinceLastFeed == 2.5 * 3600)
        #expect(intervals.wakeWindowAverage == 2.25 * 3600)
        #expect(intervals.longestNightSleep == 3.5 * 3600)
        #expect(intervals.formattedForTool.contains("All Feeds combined: avg 3h, median 3h"))
    }

    @Test("A Bottle feed between Breastfeeds splits the combined gaps but leaves the Breastfeed interval whole")
    func combinedIntervals() throws {
        let book = try InsightLog()
        try book.breastfeed(book.at(0, 8))
        try book.add(.bottle(BottleFeed(at: book.at(0, 8, 20), amount: Volume(milliliters: 90))))
        try book.breastfeed(book.at(0, 11))

        let intervals = try book.log.askIntervals(for: book.baby.id, days: 1, calendar: .utc)

        #expect(intervals.feedIntervalShortest == 20 * 60.0)
        #expect(intervals.feedIntervalLongest == 2 * 3600 + 40 * 60.0)
        #expect(intervals.breastfeedIntervalAverage == 3 * 3600.0)
        #expect(intervals.bottleIntervalAverage == nil)
        #expect(intervals.formattedForTool.contains("shortest 20m, longest 2h 40m"))
        #expect(intervals.formattedForTool.contains("Breastfeeds only: avg 3h, median 3h"))
    }

    @Test("Bottle and Breastfeed medians stay separate from the combined Feed median")
    func medianByKind() throws {
        let book = try InsightLog()
        try book.logDays(-1...(-1)) { _ in
            InsightLog.Day(breastfeeds: [120, 420, 720], bottles: [60, 300, 540, 1020].map { ($0, 90) })
        }

        let intervals = try book.log.askIntervals(for: book.baby.id, days: 2, calendar: .utc)

        #expect(intervals.bottleIntervalMedian == 4 * 3600.0)
        #expect(intervals.breastfeedIntervalMedian == 5 * 3600.0)
        #expect(intervals.feedIntervalMedian == 150 * 60.0)
        #expect(intervals.formattedForTool.contains("Bottle feeds only: avg 5h 20m, median 4h"))
    }

    @Test("Trends list every metric with enough in both weeks, marking the notable ones")
    func trends() throws {
        let book = try InsightLog()
        try book.logDays(-20...0) { InsightLog.Day(breastfeeds: Array(stride(from: 30, to: 1440, by: $0 >= -7 ? 240 : 180))) }

        let trends = try book.log.askTrends(for: book.baby.id, calendar: .utc)
        let rows = Dictionary(uniqueKeysWithValues: trends.rows.map { ($0.name, $0) })

        #expect(rows["Feeds per day"]?.isNotable == true)
        #expect(rows["Feeds per day"]?.recent == "6.0 a day")
        #expect(rows["Diaper changes per day"]?.isNotable == false)
        #expect(rows["Diaper changes per day"]?.change == "+0%")
        #expect(rows["Bottle feed amount"] == nil)
        #expect(trends.formattedForTool.hasPrefix("Last 7 days vs. prior 7 days"))

        let empty = try InsightLog()
        #expect(try empty.log.askTrends(for: empty.baby.id, calendar: .utc).formattedForTool == "Not enough logged in the last 14 days to compare weeks.")
    }

    @Test("Recent Entries come newest first, filtered by kind, capped, and described in the Member's units")
    func recentEntries() throws {
        let book = try InsightLog()
        let vitaminD = try book.log.createMedication(in: book.phone.family.id, name: "Vitamin D", unit: .drops)
        try book.add(.bottle(BottleFeed(at: book.at(0, 7), amount: Volume(milliliters: 120), contents: .breastMilk)), notes: "Took it slowly")
        try book.add(.sleep(Sleep(start: book.at(0, 8), end: book.at(0, 9, 30), location: .crib)))
        try book.log.logDose(vitaminD.id, for: book.baby.id, amount: 5, at: book.at(0, 10))
        try book.add(.bottle(BottleFeed(at: book.at(-9, 7), amount: Volume(milliliters: 60))))

        let all = try book.log.askRecentEntries(for: book.baby.id, unitSystem: .imperial, calendar: .utc)
        let bottles = try book.log.askRecentEntries(for: book.baby.id, kind: .bottle, days: 30, calendar: .utc)

        #expect(all.map(\.details) == ["Dose of Vitamin D 5 drops", "Sleep 1h 30m, crib", "Bottle feed 4.1 oz breast milk"])
        #expect(all.last?.formattedForTool == "Mar 10, 7:00 AM Bottle feed 4.1 oz breast milk | note: Took it slowly")
        #expect(bottles.map(\.details) == ["Bottle feed 120 mL breast milk", "Bottle feed 60 mL"])
        #expect(try book.log.askRecentEntries(for: book.baby.id, limit: 1, calendar: .utc).count == 1)
    }

    @Test("Note search matches ignoring case and accents, and a blank query returns every Note")
    func searchNotes() throws {
        let book = try InsightLog()
        let wren = try book.phone.addBaby("Wren")
        try book.add(.note(Note(at: book.at(-2, 9))), notes: "Café trip, slept in the stroller")
        try book.add(.diaper(DiaperChange(at: book.at(-1, 9), contents: .dirty)), notes: "Rash on the left side")
        try book.add(.note(Note(at: book.at(-1, 10))), for: wren, notes: "Cafe with Wren")

        let matches = try book.log.askSearchNotes(for: book.baby.id, query: "CAFE", calendar: .utc)
        let everything = try book.log.askSearchNotes(for: book.baby.id, query: "  ", calendar: .utc)

        #expect(matches.map(\.text) == ["Café trip, slept in the stroller"])
        #expect(everything.map(\.text) == ["Rash on the left side", "Café trip, slept in the stroller"])
        #expect(everything.first?.formattedForTool == "Mar 9, 9:00 AM (on a Diaper change): Rash on the left side")
    }

    @Test("Growth gives the newest Measurement of each kind with its Percentile, in the Member's units")
    func growth() throws {
        let book = try InsightLog()
        try book.add(.measurement(BabyMeasurement(at: book.at(-30, 10), kind: .weight, value: 5.2)))
        try book.add(.measurement(BabyMeasurement(at: book.at(-2, 10), kind: .weight, value: 5.85)))
        try book.add(.measurement(BabyMeasurement(at: book.at(-2, 10), kind: .height, value: 59.6)))

        let growth = try book.log.askGrowth(for: book.baby.id, unitSystem: .imperial, calendar: .utc)

        #expect(growth.age == "3 months, 1 day")
        #expect(!growth.usesCorrectedAge)
        #expect(growth.latest.map(\.kind) == [.weight, .height])
        #expect(growth.latest.first?.formattedValue == "12 lb 14.3 oz")
        #expect(growth.latest.allSatisfy { $0.percentile != nil && $0.standard == .who })
        #expect(growth.recent.count == 3)
        #expect(growth.formattedForTool.contains("Earlier:"))
        let empty = try InsightLog()
        #expect(try empty.log.askGrowth(for: empty.baby.id, calendar: .utc).formattedForTool == "No Measurements logged.")
    }

    @Test("Medications list Doses and the days they were given, with archived ones only when given")
    func medications() throws {
        let book = try InsightLog()
        let family = book.phone.family.id
        let vitaminD = try book.log.createMedication(in: family, name: "Vitamin D", unit: .drops)
        try book.log.createMedication(in: family, name: "Iron", unit: .milliliters)
        let old = try book.log.createMedication(in: family, name: "Amoxicillin", unit: .milliliters)
        try book.log.archiveMedication(old.id)
        for day in [-3, -1, -1] { try book.log.logDose(vitaminD.id, for: book.baby.id, amount: 1, at: book.at(day, 9)) }

        let summaries = try book.log.askMedications(for: book.baby.id, days: 7, calendar: .utc)

        #expect(summaries.map(\.name) == ["Iron", "Vitamin D"])
        let given = try #require(summaries.last)
        #expect(given.doses == 3)
        #expect(given.daysWithDose == 2)
        #expect(given.totalAmount == 3)
        #expect(given.formattedForTool == "Vitamin D: 3 Doses on 2 of 7 days, 3 drops total, last Mar 9, 9:00 AM")
        #expect(summaries.first?.doses == 0)
    }

    @Test("Custom categories count Entries, days, time, and recorded numbers")
    func customCategories() throws {
        let book = try InsightLog()
        let tummy = try book.log.createCustomCategory(in: book.phone.family.id, name: "Tummy time", mode: .timed)
        let teeth = try book.log.createCustomCategory(in: book.phone.family.id, name: "Teeth", mode: .moment, tracksNumber: true, unit: "teeth")
        for day in [-2, -1] {
            try book.add(.custom(CustomEntry(categoryID: tummy.id, timing: .timed(start: book.at(day, 11), end: book.at(day, 11, 15)))))
        }
        try book.log.logCustomMoment(teeth.id, for: book.baby.id, value: 2, at: book.at(-1, 8))

        let summaries = try book.log.askCustomCategories(for: book.baby.id, calendar: .utc)

        #expect(summaries.map(\.formattedForTool) == ["Teeth: 1 on 1 of 14 days, 2 teeth total", "Tummy time: 2 on 2 of 14 days, 30m total"])
    }

    @Test("Dose amounts, Medication totals, and Custom category numbers keep their decimals while whole numbers stay whole")
    func doseAndCustomDecimalPrecision() throws {
        let book = try InsightLog()
        let family = book.phone.family.id
        let iron = try book.log.createMedication(in: family, name: "Iron", unit: .milliliters)
        let vitaminD = try book.log.createMedication(in: family, name: "Vitamin D", unit: .drops)
        let temp = try book.log.createCustomCategory(in: family, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°C")

        try book.log.logDose(iron.id, for: book.baby.id, amount: 1.25, at: book.at(0, 8))
        try book.log.logDose(iron.id, for: book.baby.id, amount: 0.04, at: book.at(0, 9))
        try book.log.logDose(vitaminD.id, for: book.baby.id, amount: 5, at: book.at(0, 10))
        try book.log.logCustomMoment(temp.id, for: book.baby.id, value: 37.25, at: book.at(0, 11))
        try book.log.logCustomMoment(temp.id, for: book.baby.id, value: 0.125, at: book.at(0, 12))

        let recent = try book.log.askRecentEntries(for: book.baby.id, calendar: .utc)
        let medications = try book.log.askMedications(for: book.baby.id, days: 7, calendar: .utc)
        let categories = try book.log.askCustomCategories(for: book.baby.id, calendar: .utc)

        #expect(recent.map(\.details) == [
            "Temperature 0.125 °C",
            "Temperature 37.25 °C",
            "Dose of Vitamin D 5 drops",
            "Dose of Iron 0.04 mL",
            "Dose of Iron 1.25 mL",
        ])
        #expect(medications.map(\.formattedForTool) == [
            "Iron: 2 Doses on 1 of 7 days, 1.29 mL total, last Mar 10, 9:00 AM",
            "Vitamin D: 1 Doses on 1 of 7 days, 5 drops total, last Mar 10, 10:00 AM",
        ])
        #expect(categories.map(\.formattedForTool) == [
            "Temperature: 2 on 1 of 14 days, 37.375 °C total",
        ])
    }

    @Test("Starter questions follow what the Baby's log holds, and fall back to everyday questions with nothing logged")
    func starterQuestions() throws {
        let now = utc(2026, 3, 10, 21)
        let phone = try Phone(now: now)
        let family = try phone.log.replaceAll(with: .sample(.insights, now: now, calendar: .utc, member: mum))
        let babies = try phone.log.babies(in: family)
        let robin = try #require(babies.first { $0.name == "Robin" })

        let questions = try phone.log.askStarterQuestions(for: robin.id, calendar: .utc)

        #expect(questions.count == 4)
        #expect(questions.allSatisfy { $0.contains("Robin") && $0.hasSuffix("?") })
        #expect(questions.first == "How many wet diapers has Robin had each day this week?")
        #expect(questions.contains("How far apart have Robin's Feeds been this week?"))

        let book = try InsightLog()
        #expect(try book.log.askStarterQuestions(for: book.baby.id, calendar: .utc) == [
            "What did we log for Robin today?",
            "How many Feeds has Robin had in the last 24 hours?",
            "When was Robin's last Diaper change?",
        ])

        let pumping = "How much did I pump for Robin in the last 7 days?"
        try book.add(.pumping(PumpingSession(.moment(at: book.at(-1, 9), sides: [.both]))))
        #expect(try !book.log.askStarterQuestions(for: book.baby.id, calendar: .utc).contains(pumping))
        try book.add(.pumping(PumpingSession(.moment(at: book.at(-1, 12), sides: [.both]), amounts: [.both: Volume(milliliters: 90)])))
        #expect(try book.log.askStarterQuestions(for: book.baby.id, calendar: .utc).contains(pumping))
    }

    @Test("Every Ask query only reads: the store holds the same records afterwards")
    func readOnly() throws {
        let now = utc(2026, 3, 10, 21)
        let phone = try Phone(now: now)
        let family = try phone.log.replaceAll(with: .sample(.insights, now: now, calendar: .utc, member: mum))
        let robin = try #require(try phone.log.babies(in: family).first)
        let before = Set(try phone.log.records(in: family))

        _ = try phone.log.askSummary(for: robin.id, calendar: .utc)
        _ = try phone.log.askIntervals(for: robin.id, calendar: .utc)
        _ = try phone.log.askTrends(for: robin.id, calendar: .utc)
        _ = try phone.log.askRecentEntries(for: robin.id, calendar: .utc)
        _ = try phone.log.askSearchNotes(for: robin.id, query: "shots", calendar: .utc)
        _ = try phone.log.askGrowth(for: robin.id, calendar: .utc)
        _ = try phone.log.askMedications(for: robin.id, calendar: .utc)
        _ = try phone.log.askCustomCategories(for: robin.id, calendar: .utc)
        _ = try phone.log.askStarterQuestions(for: robin.id, calendar: .utc)
        _ = try phone.log.insights(for: robin.id, calendar: .utc)

        #expect(Set(try phone.log.records(in: family)) == before)
    }

    @Test("askMedications and askCustomCategories never report more logged days than the requested window")
    func daysCountBoundedByWindow() throws {
        let book = try InsightLog(now: utc(2026, 3, 10, 21))
        let vitaminD = try book.log.createMedication(in: book.phone.family.id, name: "Vitamin D", unit: .drops)
        let tummy = try book.log.createCustomCategory(in: book.phone.family.id, name: "Tummy time", mode: .moment)
        try book.log.logDose(vitaminD.id, for: book.baby.id, amount: 5, at: utc(2026, 3, 9, 22))
        try book.log.logDose(vitaminD.id, for: book.baby.id, amount: 5, at: utc(2026, 3, 10, 9))
        try book.add(.custom(CustomEntry(categoryID: tummy.id, timing: .moment(at: utc(2026, 3, 9, 22)))))
        try book.add(.custom(CustomEntry(categoryID: tummy.id, timing: .moment(at: utc(2026, 3, 10, 9)))))

        let med = try #require(try book.log.askMedications(for: book.baby.id, days: 1, calendar: .utc).first)
        let custom = try #require(try book.log.askCustomCategories(for: book.baby.id, days: 1, calendar: .utc).first)

        #expect(med.daysWithDose == 1)
        #expect(med.daysWithDose <= med.days)
        #expect(custom.daysLogged == 1)
        #expect(custom.daysLogged <= custom.days)
    }
}
