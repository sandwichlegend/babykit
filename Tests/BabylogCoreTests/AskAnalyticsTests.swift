import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Ask analytics")
struct AskAnalyticsTests {
    let book: InsightLog

    init() throws {
        book = try InsightLog()
    }

    func period(_ start: String, _ end: String, _ calendar: Calendar = .utc) throws -> AskSummaryPeriod {
        try AskSummaryPeriod(startDate: start, endDate: end, now: book.now, calendar: calendar)
    }

    func run(
        _ metric: AskAnalyticsQuery.Metric,
        _ start: String,
        _ end: String,
        units: UnitSystem = .metric,
        calendar: Calendar = .utc,
        _ configure: (inout AskAnalyticsQuery) -> Void = { _ in }
    ) throws -> AskAnalyticsResult {
        var query = AskAnalyticsQuery(metric: metric, period: try period(start, end, calendar))
        configure(&query)
        return try book.log.askAnalytics(for: book.baby.id, query: query, unitSystem: units, calendar: calendar)
    }

    func pump(_ at: Date, _ amounts: [PumpingBreast: Double], sides: [PumpingBreast] = [.both]) throws {
        try book.add(.pumping(PumpingSession(.moment(at: at, sides: sides), amounts: amounts.mapValues { Volume(milliliters: $0) })))
    }

    func bottle(_ at: Date, _ milliliters: Double?, _ contents: BottleContents? = nil) throws {
        try book.add(.bottle(BottleFeed(at: at, amount: milliliters.map { Volume(milliliters: $0) }, contents: contents)))
    }

    func sleep(_ start: Date, _ end: Date?) throws {
        try book.add(.sleep(Sleep(start: start, end: end)))
    }

    func oz(_ ounces: Double) -> Double { DisplayUnit.fluidOunces.metric(from: ounces) }

    @Test("Sleep time includes the part of each sleep inside the requested dates")
    func sleepAcrossMidnight() throws {
        try sleep(utc(2026, 3, 6, 21), utc(2026, 3, 7, 7))
        try sleep(utc(2026, 3, 7, 13), utc(2026, 3, 7, 14, 30))
        try sleep(utc(2026, 3, 7, 21), utc(2026, 3, 8, 6))
        let seventh = try run(.sleepMinutes, "2026-03-07", "2026-03-07")
        let eighth = try run(.sleepMinutes, "2026-03-08", "2026-03-08")
        #expect(seventh.value(.total) == 11.5 * 3600)
        #expect(eighth.value(.total) == 6.0 * 3600)
        let both = try run(.sleepMinutes, "2026-03-07", "2026-03-08") {
            $0.minimumSessionsPerDay = 1
            $0.group = .day
        }
        #expect(both.value(.perDay) == 8.75 * 3600)
        #expect(both.value(.total) == 17.5 * 3600)
        #expect(both.value(.count) == 3)
        #expect(both.formattedForTool.contains("11h 30m total"))
        #expect(both.formattedForTool.contains("6h total"))
        let long = try run(.sleepMinutes, "2026-03-07", "2026-03-07") { $0.minimum = 8 * 60 }
        #expect(long.value(.count) == 2)
        #expect(long.value(.total) == 10.0 * 3600)
    }

    @Test("Night sleep includes time asleep after the cutoff even when bedtime was earlier")
    func sleepHourFilters() throws {
        try sleep(utc(2026, 3, 7, 18, 30), utc(2026, 3, 8, 6))
        let night = try run(.sleepMinutes, "2026-03-07", "2026-03-07") {
            $0.startHour = 19
            $0.endHour = 7
        }
        let day = try run(.sleepMinutes, "2026-03-07", "2026-03-07") {
            $0.startHour = 7
            $0.endHour = 19
        }
        #expect(night.value(.total) == 5.0 * 3600)
        #expect(day.value(.total) == 30.0 * 60)
        let all = try run(.sleepMinutes, "2026-03-07", "2026-03-08") { $0.group = .daypart }
        #expect(all.value(.count) == 1)
        #expect(all.formattedForTool.contains("Night 12–6 AM: 1 logged, 1 measured, 6h total"))
        #expect(all.formattedForTool.contains("Evening 6 PM–12 AM: 1 logged, 1 measured, 5h 30m total"))
    }

    @Test("Volume covers inclusive dates, leaves missing amounts out, and reports coverage")
    func pumpingVolume() throws {
        try pump(utc(2026, 2, 28, 23, 59), [.both: 500])
        try pump(utc(2026, 3, 1, 8), [.both: 100])
        try pump(utc(2026, 3, 1, 12), [:])
        try pump(utc(2026, 3, 2, 8), [.both: 200])
        try pump(utc(2026, 3, 3, 23, 59), [.both: 60])
        try pump(utc(2026, 3, 4, 0), [.both: 500])

        let result = try run(.pumpingVolume, "2026-03-01", "2026-03-03")

        #expect(result.value(.count) == 4)
        #expect(result.value(.total) == 360)
        #expect(result.value(.perDay) == 120)
        #expect(result.value(.average) == 120)
        #expect(result.value(.median) == 100)
        #expect(result.value(.minimum) == 60)
        #expect(result.value(.maximum) == 200)
        let text = result.formattedForTool
        #expect(text.hasPrefix("Pumping volume, Mar 1 – Mar 3, 2026 (3 days):"))
        #expect(text.contains("4 Pumping sessions on 3 of 3 days; 3 with a value (75%), 1 without an amount left out of the figures below."))
        #expect(text.contains("Total 360 mL (measured only); 120 mL per day; per measured session average 120 mL, median 100 mL, smallest 60 mL, largest 200 mL."))

        let imperial = try run(.pumpingVolume, "2026-03-01", "2026-03-03", units: .imperial)
        #expect(imperial.formattedForTool.contains("Total 12.2 oz (measured only); 4.1 oz per day"))
    }

    @Test("Breakdowns retain the overall total and distinguish unknown contents and days with multiple sessions")
    func breakdowns() throws {
        try pump(utc(2026, 3, 1, 8), [.both: 50])
        try pump(utc(2026, 3, 1, 13), [.both: 20])
        try pump(utc(2026, 3, 2, 9), [.both: 30])
        let pumping = try run(.pumpingVolume, "2026-03-01", "2026-03-02")
        #expect(pumping.value(.perDay) == 50)
        #expect(pumping.formattedForTool.contains("70 mL per day across 1 day"))

        for (hour, amount, contents) in [(8, 90.0, BottleContents.breastMilk), (12, 90, .formula), (16, 120, nil)] {
            try bottle(utc(2026, 3, 1, hour), amount, contents)
            try sleep(utc(2026, 3, 1, hour, 10), utc(2026, 3, 1, hour, 10 + hour))
        }
        let bottles = try run(.bottleVolume, "2026-03-01", "2026-03-01")
        #expect(bottles.value(.total) == 300)
        #expect(bottles.formattedForTool.contains("breast milk: 1 logged, 1 measured, 90 mL total"))
        #expect(bottles.formattedForTool.contains("contents unknown: 1 logged, 1 measured, 120 mL total"))
        let sleep = try run(.sleepAfterBottle, "2026-03-01", "2026-03-01")
        #expect(sleep.formattedForTool.contains("90 mL bottle, average sleep was 10 minutes (2 sleeps)"))
        #expect(sleep.formattedForTool.contains("120 mL bottle, average sleep was 16 minutes"))
    }

    @Test("Nothing measured gives no totals rather than zero")
    func nothingMeasured() throws {
        try pump(utc(2026, 3, 1, 8), [:])
        let result = try run(.pumpingVolume, "2026-03-01", "2026-03-01")
        #expect(result.value(.count) == 1)
        #expect(result.value(.total) == nil)
        #expect(result.value(.perDay) == nil)
        #expect(result.formattedForTool.contains("1 pumping session. The volume was not recorded"))

        let empty = try run(.bottleVolume, "2026-03-01", "2026-03-01")
        #expect(empty.value(.count) == 0)
        #expect(empty.value(.total) == nil)
        #expect(empty.formattedForTool.hasSuffix("No matching Bottle feeds logged."))
    }

    @Test("A Side filter keeps sessions on that Side and measures only its own amount or time")
    func pumpingSide() throws {
        try pump(utc(2026, 3, 1, 8), [.left: 50, .right: 70], sides: [.left, .right])
        try pump(utc(2026, 3, 1, 12), [.both: 120])
        try pump(utc(2026, 3, 1, 16), [:], sides: [.left])
        let start = utc(2026, 3, 1, 20)
        let switched = start.addingTimeInterval(10 * 60)
        let end = switched.addingTimeInterval(15 * 60)
        try book.add(.pumping(PumpingSession(sides: [Side(breast: .left, start: start, end: switched), Side(breast: .right, start: switched, end: end)], endedAt: end)))

        let left = try run(.pumpingVolume, "2026-03-01", "2026-03-01") { $0.side = .left }
        #expect(left.value(.count) == 3)
        #expect(left.value(.total) == 50)
        #expect(left.formattedForTool.contains("Filters: the left Side's own amount only."))
        #expect(try run(.pumpingCount, "2026-03-01", "2026-03-01") { $0.side = .left }.value(.total) == 3)
        #expect(try run(.pumpingVolume, "2026-03-01", "2026-03-01") { $0.side = .both }.value(.total) == 120)
        #expect(try run(.pumpingMinutes, "2026-03-01", "2026-03-01") { $0.side = .left }.value(.total) == 600)
        #expect(try run(.pumpingMinutes, "2026-03-01", "2026-03-01").value(.total) == 1500)

        try book.add(.pumping(PumpingSession(
            sides: [Side(breast: .both, start: end, end: end + 900)],
            amounts: [.left: Volume(milliliters: 60), .right: Volume(milliliters: 60)], endedAt: end + 900
        )))
        #expect(try run(.pumpingMinutes, "2026-03-01", "2026-03-01") { $0.side = .left }.value(.average) == 600)
    }

    @Test("Hours wrap past midnight and limits are inclusive in the Member's units")
    func hoursAndLimits() throws {
        try bottle(utc(2026, 3, 1, 21), oz(4))
        try bottle(utc(2026, 3, 1, 23), oz(6))
        try bottle(utc(2026, 3, 2, 3), nil)
        try bottle(utc(2026, 3, 2, 6, 30), oz(5))
        try bottle(utc(2026, 3, 2, 7), oz(5))
        try bottle(utc(2026, 3, 2, 12), oz(3))

        let result = try run(.bottleVolume, "2026-03-01", "2026-03-02", units: .imperial) {
            $0.startHour = 19
            $0.endHour = 7
            $0.minimum = 4
            $0.maximum = 5
        }

        #expect(result.value(.count) == 2)
        #expect(try #require(result.value(.total)) == oz(9))
        let text = result.formattedForTool
        #expect(text.contains("Filters: from 7 PM up to 7 AM (start hour included, end hour not); amount per session at least 4 oz and at most 5 oz, inclusive."))
        #expect(text.contains("1 Bottle feeds without an amount couldn't be checked against the limits and are left out."))
        #expect(try run(.bottleCount, "2026-03-01", "2026-03-02") { $0.startHour = 0 }.value(.total) == 6)
        #expect(try run(.bottleCount, "2026-03-01", "2026-03-02") { $0.startHour = 12 }.value(.total) == 3)
        #expect(try run(.bottleCount, "2026-03-01", "2026-03-02") { $0.endHour = 4 }.value(.total) == 1)
    }

    @Test("Days below the session minimum leave the samples and the per-day divisor")
    func minimumSessions() throws {
        for (day, count) in [(1, 3), (2, 1), (3, 2)] {
            for index in 0..<count { try bottle(utc(2026, 3, day, 8 + index), 90) }
        }
        let result = try run(.bottleCount, "2026-03-01", "2026-03-03") { $0.minimumSessionsPerDay = 2 }
        #expect(result.value(.total) == 5)
        #expect(result.value(.perDay) == 2.5)
        #expect(result.value(.minimum) == 2)
        #expect(result.formattedForTool.contains("1 of 3 days had fewer than 2 matching Bottle feeds and are left out; per-day figures divide by the 2 remaining."))
    }

    @Test("A Sleep that starts before the bottle ends does not consume the pair")
    func overlappingBottle() throws {
        let start = utc(2026, 3, 1, 8)
        let end = utc(2026, 3, 1, 8, 30)
        try book.add(.bottle(BottleFeed(at: start, start: start, end: end)))
        try sleep(utc(2026, 3, 1, 8, 10), utc(2026, 3, 1, 8, 20))
        try sleep(utc(2026, 3, 1, 10, 30), utc(2026, 3, 1, 11))
        let result = try run(.sleepAfterBottle, "2026-03-01", "2026-03-01")
        #expect(result.value(.total) == 1800)
    }

    @Test("Sleep after a Bottle feed pairs each completed Sleep with the Feed right before it, once, within 2 hours")
    func sleepAfterBottle() throws {
        try bottle(utc(2026, 3, 1, 10), 120, .formula)
        try sleep(utc(2026, 3, 1, 10, 30), utc(2026, 3, 1, 12))
        try sleep(utc(2026, 3, 1, 12, 30), utc(2026, 3, 1, 13))
        try bottle(utc(2026, 3, 1, 14), 90, .breastMilk)
        try book.breastfeed(utc(2026, 3, 1, 14, 30))
        try sleep(utc(2026, 3, 1, 15), utc(2026, 3, 1, 16))
        try bottle(utc(2026, 3, 1, 17), 60)
        try sleep(utc(2026, 3, 1, 19, 30), utc(2026, 3, 1, 20))
        try bottle(utc(2026, 3, 1, 20, 30), nil)
        try sleep(utc(2026, 3, 1, 21), utc(2026, 3, 1, 23))

        let result = try run(.sleepAfterBottle, "2026-03-01", "2026-03-01") { $0.group = .session }

        #expect(result.value(.count) == 2)
        #expect(result.value(.total) == 12_600)
        #expect(result.value(.average) == 6_300)
        let text = result.formattedForTool
        #expect(text.contains("2 of 4 Bottle feeds and 2 of 5 completed Sleeps paired."))
        #expect(text.contains("- Bottle feed Mar 1, 10:00 AM (120 mL), then Sleep 1h 30m"))
        #expect(text.contains("- Bottle feed Mar 1, 8:30 PM (no amount), then Sleep 2h"))

        let formula = try run(.sleepAfterBottle, "2026-03-01", "2026-03-01") { $0.contents = .formula }
        #expect(formula.value(.total) == 5_400)
        let large = try run(.sleepAfterBottle, "2026-03-01", "2026-03-01") { $0.minimum = 100 }
        #expect(large.value(.count) == 1)
        #expect(large.formattedForTool.contains("1 Bottle feeds without an amount couldn't be checked"))
    }

    @Test("Counts include days with none in the per-day spread, and never show note text")
    func counts() throws {
        try book.add(.diaper(DiaperChange(at: utc(2026, 3, 1, 8), contents: .wet)), notes: "secret text")
        try book.add(.diaper(DiaperChange(at: utc(2026, 3, 1, 9), contents: .both)))
        try book.add(.diaper(DiaperChange(at: utc(2026, 3, 1, 10), contents: .dirty)))
        try book.add(.diaper(DiaperChange(at: utc(2026, 3, 3, 10), contents: .wet)))

        let wet = try run(.wetDiapers, "2026-03-01", "2026-03-03") { $0.group = .day }
        #expect(wet.value(.total) == 3)
        #expect(wet.value(.perDay) == 1)
        #expect(wet.value(.median) == 1)
        #expect(wet.value(.minimum) == 0)
        #expect(wet.value(.maximum) == 2)
        let text = wet.formattedForTool
        #expect(text.contains("Total 3; 1 per day; per day median 1, lowest 0, highest 2."))
        #expect(text.contains("By day:\n- Mar 1: 2\n- Mar 2: 0\n- Mar 3: 1"))
        #expect(try run(.dirtyDiapers, "2026-03-01", "2026-03-03").value(.total) == 2)

        let weekday = try run(.diaperCount, "2026-03-01", "2026-03-07") { $0.group = .weekday }
        #expect(weekday.formattedForTool.contains("- Sunday (1 day): 3, 3 per day"))
        #expect(weekday.formattedForTool.contains("- Monday (1 day): 0, 0 per day"))

        let notes = try run(.noteCount, "2026-03-01", "2026-03-03") { $0.group = .session }
        #expect(notes.value(.total) == 1)
        #expect(!notes.formattedForTool.contains("secret"))
    }

    @Test("Hour and daypart groups bucket by local start time")
    func hourGroups() throws {
        try bottle(utc(2026, 3, 1, 7, 10), 100)
        try bottle(utc(2026, 3, 1, 7, 50), nil)
        try bottle(utc(2026, 3, 2, 19), 80)

        let hours = try run(.bottleVolume, "2026-03-01", "2026-03-02") { $0.group = .hour }.formattedForTool
        #expect(hours.contains("- 7 AM–8 AM: 2 logged, 1 measured, 100 mL total, 50 mL per day, 100 mL avg per measured"))
        #expect(hours.contains("- 7 PM–8 PM: 1 logged, 1 measured, 80 mL total, 40 mL per day, 80 mL avg per measured"))
        let parts = try run(.bottleVolume, "2026-03-01", "2026-03-02") { $0.group = .daypart }.formattedForTool
        #expect(parts.contains("- Night 12–6 AM: 0 logged, none measured"))
        #expect(parts.contains("- Morning 6 AM–12 PM: 2 logged, 1 measured"))
    }

    @Test("Long groups show only the latest rows and say how many were left out")
    func truncation() throws {
        try book.log.transaction {
            for index in 0..<40 { try bottle(utc(2026, 3, 1).addingTimeInterval(Double(index) * 1800), 60) }
        }
        let sessions = try run(.bottleCount, "2026-03-01", "2026-03-02") { $0.group = .session }.formattedForTool
        #expect(sessions.contains("Each of the Bottle feeds (latest 31 of 40 shown; totals above include all Bottle feeds):"))
        #expect(sessions.components(separatedBy: "\n- ").count == 32)

        let days = try run(.bottleCount, "2026-01-20", "2026-03-01") { $0.group = .day }.formattedForTool
        #expect(days.contains("By day (latest 31 of 41 shown; totals above include all days):"))
        #expect(days.hasSuffix("- Mar 1: 40"))
    }

    @Test("Days follow the local calendar across a daylight saving change")
    func daylightSaving() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        for at in [utc(2026, 3, 7, 4, 59), utc(2026, 3, 8, 4, 59), utc(2026, 3, 9, 3, 30), utc(2026, 3, 9, 4, 30), utc(2026, 3, 10, 4, 30)] {
            try book.add(.diaper(DiaperChange(at: at, contents: .wet)))
        }
        let result = try run(.diaperCount, "2026-03-07", "2026-03-09", calendar: newYork) { $0.group = .day }
        #expect(result.value(.total) == 3)
        #expect(result.value(.perDay) == 1)
        #expect(result.formattedForTool.contains("By day:\n- Mar 7: 1\n- Mar 8: 1\n- Mar 9: 1"))
    }

    @Test("Rolling summaries span partial days and cannot be used as calendar buckets")
    func rollingPeriod() throws {
        let rolling = try book.log.askSummary(for: book.baby.id, days: 1, calendar: .utc)
        let query = AskAnalyticsQuery(metric: .bottleCount, period: rolling.period)
        let result = try book.log.askAnalytics(for: book.baby.id, query: query, unitSystem: .metric, calendar: .utc)
        #expect(result.value(.median) == nil)
        #expect(result.formattedForTool.contains("calendar dates"))
    }

    @Test("Invalid or mismatched filters come back as feedback, not numbers")
    func problems() throws {
        let mismatched = try run(.bottleVolume, "2026-03-01", "2026-03-01") {
            $0.side = .left
            $0.minimum = 200
            $0.maximum = 100
            $0.startHour = 7
            $0.endHour = 7
            $0.minimumSessionsPerDay = 0
        }
        #expect(mismatched.value(.count) == nil)
        #expect(mismatched.formattedForTool == """
            Can't answer this query as asked:
            - side applies only to pumpingVolume, pumpingMinutes, and pumpingCount, not bottleVolume.
            - startHour and endHour name the same clock hour; leave both out for the whole day.
            - minimum is above maximum.
            - minimumSessionsPerDay must be 1 to 1000.
            """)
        let counted = try run(.diaperCount, "2026-03-01", "2026-03-01") {
            $0.contents = .formula
            $0.minimum = 1
            $0.endHour = 25
        }.formattedForTool
        #expect(counted.contains("- contents applies only to bottleVolume, bottleCount, and sleepAfterBottle, not diaperCount."))
        #expect(counted.contains("- endHour must be 0 to 24."))
        #expect(counted.contains("- minimum and maximum apply to amounts or times, but diaperCount is a count."))
        #expect(try run(.bottleVolume, "2026-03-01", "2026-03-01") { $0.maximum = .infinity }.formattedForTool.contains("maximum must be a number from 0 to 100000."))
        #expect(try run(.bottleCount, "2000-01-01", "2026-03-01").formattedForTool.contains("pick at most 3660."))
    }

    @Test("A comparison gives the signed difference, ratio, and percent change from unrounded figures")
    func comparison() throws {
        try pump(utc(2026, 3, 1, 8), [.both: 100])
        try pump(utc(2026, 3, 2, 8), [.both: 200])
        try pump(utc(2026, 3, 3, 8), [.both: 60])
        try pump(utc(2026, 3, 4, 8), [.both: 300])
        try pump(utc(2026, 3, 5, 8), [.both: 300])
        try pump(utc(2026, 3, 5, 9), [:])
        let baseline = try run(.pumpingVolume, "2026-03-01", "2026-03-03")
        let recent = try run(.pumpingVolume, "2026-03-04", "2026-03-05")

        #expect(recent.comparison(to: baseline, statistic: .perDay, projectingDays: 7) == """
            Pumping volume per day: 300 mL for Mar 4 – Mar 5, 2026 (2 days) vs. baseline 120 mL for Mar 1 – Mar 3, 2026 (3 days).
            Higher than the baseline by 180 mL (+180 mL).
            Ratio 2.50× the baseline (250% of it); change +150%.
            Over 7 days that difference comes to +1260 mL, assuming every day matches each period's per-day figure.
            This period has 1 of 3 Pumping sessions without an amount, not counted.
            """)
        #expect(baseline.comparison(to: recent, statistic: .total).contains("Lower than the baseline by 240 mL (-240 mL).\nRatio 0.60× the baseline (60% of it); change -40%."))
        let imperial = try run(.pumpingVolume, "2026-03-04", "2026-03-05", units: .imperial)
        #expect(imperial.comparison(to: baseline, statistic: .perDay).contains("Higher than the baseline by 6.1 oz (+6.1 oz)."))

        #expect(recent.comparison(to: baseline, statistic: .total, projectingDays: 7) == "projectingDays works only with the perDay statistic.")
        #expect(recent.comparison(to: baseline, statistic: .perDay, projectingDays: 0) == "projectingDays must be between 1 and 3660.")
        let sleep = try run(.sleepMinutes, "2026-03-01", "2026-03-03")
        #expect(recent.comparison(to: sleep, statistic: .perDay).hasPrefix("Can't compare Pumping volume per day with Sleep time per day: one is a volume and the other is a time."))
        #expect(recent.comparison(to: sleep, statistic: .count).contains("Higher than the baseline by 3 (+3)."))
        #expect(sleep.comparison(to: sleep, statistic: .average) == "No Sleep time average per measured session for Mar 1 – Mar 3, 2026 (3 days): no matching Sleeps logged.")
        let bottles = try run(.bottleVolume, "2026-03-01", "2026-03-03")
        #expect(recent.comparison(to: bottles, statistic: .perDay) == "No Bottle volume per day for the baseline Mar 1 – Mar 3, 2026 (3 days): no matching Bottle feeds logged.")

        let none = try run(.bottleCount, "2026-03-01", "2026-03-03")
        let pumps = try run(.pumpingCount, "2026-03-04", "2026-03-05")
        #expect(pumps.comparison(to: none, statistic: .total).contains("Pumping sessions total: 3 for Mar 4 – Mar 5, 2026 (2 days) vs. baseline 0 for Mar 1 – Mar 3, 2026 (3 days) (Bottle feeds total).\nHigher than the baseline by 3 (+3).\nThe baseline is zero, so the ratio and percent change are undefined."))
        let invalid = try run(.bottleCount, "2026-03-01", "2026-03-01") { $0.side = .left }
        #expect(recent.comparison(to: invalid, statistic: .total).hasPrefix("Can't compare: the baseline query is invalid."))
    }
}
