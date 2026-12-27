import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Milk flow")
struct MilkFlowTests {
    @Test("There's no Milk flow until a Pumping session in the range records an amount")
    func needsPumpedAmount() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(bottle(at: utc(2026, 3, 10, 7), 120, .breastMilk), for: baby.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 8), sides: [.both]))), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 1, 8), 100), for: baby.id)

        #expect(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc) == nil)

        try phone.log.log(pumped(at: utc(2026, 3, 9, 8), 60), for: baby.id)

        let flow = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))
        #expect(flow.days.map(\.day) == (4...10).map { utc(2026, 3, $0) })
        #expect(flow.days.map(\.pumped) == [0, 0, 0, 0, 0, 60, 0])
        #expect(flow.days.map(\.used) == [0, 0, 0, 0, 0, 0, 120])
    }

    @Test("Formula isn't used breast milk, mixed bottles count in full, and bottles with no contents are counted apart")
    func bottleContents() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(pumped(at: utc(2026, 3, 10, 6), 200), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 10, 7), 90, .formula), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 10, 8), 80, .breastMilk), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 10, 8, 30), 60, .mixed), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 10, 8, 40), 50, nil), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 10, 8, 50), nil, .breastMilk), for: baby.id)

        let flow = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))
        let today = flow.days.last

        #expect(today?.breastMilk == 80)
        #expect(today?.mixed == 60)
        #expect(today?.used == 140)
        #expect(today?.net == 60)
        #expect(flow.hasMixed)
        #expect(flow.unlabeledBottles == 1)
    }

    @Test("Every Baby in the Family counts, and no other Family's Entries do")
    func familyWide() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try phone.addBaby("Robin")
        let wren = try phone.addBaby("Wren")
        let other = try phone.log.createFamily(named: "Grandma's", memberDisplayName: "Mum")
        let cousin = try phone.log.addBaby(to: other.id, name: "Ash", birthDate: utc(2026, 1, 5), sex: .male)
        try phone.log.log(pumped(at: utc(2026, 3, 9, 6), 300), for: robin.id)
        try phone.log.log(bottle(at: utc(2026, 3, 9, 7), 100, .breastMilk), for: robin.id)
        try phone.log.log(bottle(at: utc(2026, 3, 9, 8), 70, .mixed), for: wren.id)
        try phone.log.log(pumped(at: utc(2026, 3, 9, 6), 500), for: cousin.id)
        try phone.log.log(bottle(at: utc(2026, 3, 9, 7), 400, .breastMilk), for: cousin.id)

        let flow = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))

        #expect(flow.pumped == 300)
        #expect(flow.used == 170)
        #expect(flow.usedByBaby == [robin.id: 100, wren.id: 70])
    }

    @Test("Deleted Entries are left out")
    func deletedLeftOut() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(pumped(at: utc(2026, 3, 9, 6), 150), for: baby.id)
        let pump = try phone.log.log(pumped(at: utc(2026, 3, 9, 7), 500), for: baby.id)
        let feed = try phone.log.log(bottle(at: utc(2026, 3, 9, 8), 100, .breastMilk), for: baby.id)
        try phone.log.deleteEntry(pump.id)
        try phone.log.deleteEntry(feed.id)

        let flow = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))

        #expect(flow.pumped == 150)
        #expect(flow.used == 0)
    }

    @Test("The run rate averages the days that are over, from the first with any milk, leaving out today")
    func runRate() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(pumped(at: utc(2026, 3, 4, 6), 420), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 8, 7), 210, .breastMilk), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 10, 6), 1000), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 10, 7), 500, .breastMilk), for: baby.id)

        let flow = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))

        #expect(flow.runRate?.pumped == 70)
        #expect(flow.runRate?.used == 35)
        #expect(flow.runRate?.net == 35)
        #expect(flow.net == 710)

        let month = try #require(try phone.log.milkFlow(in: phone.family.id, range: .thirtyDays, calendar: .utc))
        #expect(month.activeDays.first?.day == utc(2026, 3, 4))
        #expect(month.runRate?.pumped == 70)
    }

    @Test("There's no run rate while today is the first day with any milk")
    func noRunRateOnFirstDay() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(pumped(at: utc(2026, 3, 10, 6), 120), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 10, 7), 30, .breastMilk), for: baby.id)

        let flow = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))

        #expect(flow.runRate == nil)
        #expect(flow.net == 90)
    }

    @Test("Leading zero days count in active days and run rate when the Family logged milk before the range")
    func runRateCountsLeadingZeroDaysAfterPriorMilk() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(pumped(at: utc(2026, 2, 20, 8), 300), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 9, 8), 300), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 9, 9), 120, .breastMilk), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 10, 8), 500), for: baby.id)

        let flow = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))

        #expect(flow.activeDays.map(\.day) == (4...10).map { utc(2026, 3, $0) })
        #expect(flow.runRate?.pumped == 50)
        #expect(flow.runRate?.used == 20)
        #expect(flow.runRate?.net == 30)

        let lookback = try Phone(now: utc(2026, 3, 10, 9))
        let lookbackBaby = try lookback.addBaby()
        try lookback.log.log(bottle(at: utc(2026, 3, 2, 8), 120, .breastMilk), for: lookbackBaby.id)
        try lookback.log.log(pumped(at: utc(2026, 3, 9, 8), 300), for: lookbackBaby.id)

        let lookbackFlow = try #require(try lookback.log.milkFlow(in: lookback.family.id, range: .sevenDays, calendar: .utc))

        #expect(lookbackFlow.activeDays.map(\.day) == (4...10).map { utc(2026, 3, $0) })
        #expect(lookbackFlow.runRate?.pumped == 50)
        #expect(lookbackFlow.runRate?.used == 0)
        #expect(lookbackFlow.runRate?.net == 50)

        let todayOnly = try Phone(now: utc(2026, 3, 10, 9))
        let todayOnlyBaby = try todayOnly.addBaby()
        try todayOnly.log.log(pumped(at: utc(2026, 2, 20, 8), 300), for: todayOnlyBaby.id)
        try todayOnly.log.log(pumped(at: utc(2026, 3, 10, 8), 120), for: todayOnlyBaby.id)

        let todayOnlyFlow = try #require(try todayOnly.log.milkFlow(in: todayOnly.family.id, range: .sevenDays, calendar: .utc))

        #expect(todayOnlyFlow.activeDays.map(\.day) == (4...10).map { utc(2026, 3, $0) })
        #expect(todayOnlyFlow.runRate?.pumped == 0)
        #expect(todayOnlyFlow.runRate?.used == 0)
        #expect(todayOnlyFlow.runRate?.net == 0)
    }

    @Test("When a Family's first milk falls inside the range, active days and run rate start on that day")
    func runRateStartsAtFirstMilkInsideRange() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(bottle(at: utc(2026, 2, 20, 6), 120, .formula), for: baby.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 2, 20, 8), sides: [.both]))), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 6, 8), 200), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 8, 9), 80, .breastMilk), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 10, 8), 500), for: baby.id)

        let flow = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))

        #expect(flow.activeDays.map(\.day) == (6...10).map { utc(2026, 3, $0) })
        #expect(flow.runRate?.pumped == 50)
        #expect(flow.runRate?.used == 20)
        #expect(flow.runRate?.net == 30)
    }

    @Test("The 7-day average ramps up from the first day with any milk, with no value on the days before it")
    func rollingNetRampsUp() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(pumped(at: utc(2026, 3, 5, 6), 600), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 6, 7), 60, .breastMilk), for: baby.id)

        let flow = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))

        #expect(flow.rollingNet == [nil, 600, 270, 180, 135, 108, 90])
    }

    @Test("The 7-day average on the range's first days counts milk logged in the 6 days before the range")
    func rollingNetReachesBeforeRange() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(pumped(at: utc(2026, 2, 26, 6), 700), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 5, 6), 70), for: baby.id)

        let flow = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))

        #expect(flow.days.first?.day == utc(2026, 3, 4))
        #expect(flow.rollingNet == [100, 10, 10, 10, 10, 10, 10])
        #expect(flow.pumped == 70)
    }

    @Test("After a long break, every range still divides by 7 days so 7-day and 30-day views agree")
    func rollingNetStaysRangeInvariantAfterLongBreak() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(pumped(at: utc(2026, 2, 20, 6), 500), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 8, 6), 140), for: baby.id)

        let week = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))
        let month = try #require(try phone.log.milkFlow(in: phone.family.id, range: .thirtyDays, calendar: .utc))

        #expect(week.rollingNet == [0, 0, 0, 0, 20, 20, 20])
        #expect(week.rollingNet == Array(month.rollingNet.suffix(7)))
    }

    @Test("Earlier formula or empty pumping does not count as prior milk flow")
    func priorFormulaDoesNotSkipRampUp() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(bottle(at: utc(2026, 2, 20, 6), 120, .formula), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 2, 20, 7), 120, nil), for: baby.id)
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 2, 20, 8), sides: [.both]))), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 8, 6), 90), for: baby.id)

        let week = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))
        let month = try #require(try phone.log.milkFlow(in: phone.family.id, range: .thirtyDays, calendar: .utc))

        #expect(week.rollingNet == [nil, nil, nil, nil, 90, 45, 30])
        #expect(week.rollingNet == Array(month.rollingNet.suffix(7)))
    }

    @Test("A day's 7-day average is the same whichever range shows it")
    func rollingNetIsRangeInvariant() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        for (offset, day) in (0..<19).map({ ($0, utc(2026, 2, 20).addingTimeInterval(Double($0) * 86400)) }) where offset % 5 != 3 {
            try phone.log.log(pumped(at: day.addingTimeInterval(6 * 3600), Double(100 + offset * 13)), for: baby.id)
            try phone.log.log(bottle(at: day.addingTimeInterval(7 * 3600), Double(80 + offset * 17), .breastMilk), for: baby.id)
        }

        let week = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))
        let fortnight = try #require(try phone.log.milkFlow(in: phone.family.id, range: .fourteenDays, calendar: .utc))
        let month = try #require(try phone.log.milkFlow(in: phone.family.id, range: .thirtyDays, calendar: .utc))

        #expect(week.rollingNet.allSatisfy { $0 != nil })
        #expect(week.rollingNet == Array(fortnight.rollingNet.suffix(7)))
        #expect(week.rollingNet == Array(month.rollingNet.suffix(7)))
        #expect(month.rollingNet.prefix(11).allSatisfy { $0 == nil })
        #expect(month.rollingNet[11] != nil)
    }

    @Test("Days that feed more than was pumped pull the 7-day average below zero")
    func rollingNetGoesNegative() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(pumped(at: utc(2026, 3, 8, 6), 100), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 9, 7), 250, .breastMilk), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 10, 7), 150, .mixed), for: baby.id)

        let flow = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))

        #expect(flow.rollingNet.suffix(3) == [100, -75, -100])
    }

    @Test("Bottles in the days before the range feed only the 7-day average")
    func lookbackBottlesStayOutOfTotals() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(bottle(at: utc(2026, 3, 2, 7), 140, .breastMilk), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 2, 8), 50, nil), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 4, 6), 70), for: baby.id)

        let flow = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))

        #expect(flow.used == 0)
        #expect(flow.usedByBaby.isEmpty)
        #expect(flow.unlabeledBottles == 0)
        #expect(flow.rollingNet.first == -70.0 / 3)
    }

    @Test("Pumping only in the days before the range still leaves no Milk flow")
    func lookbackPumpingAloneShowsNothing() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(pumped(at: utc(2026, 3, 1, 6), 400), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 9, 7), 100, .breastMilk), for: baby.id)

        #expect(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc) == nil)
    }

    @Test("A midnight DST transition does not shift day keys or break range agreement")
    func midnightDSTPreservesDaysAndRangeAgreement() throws {
        var santiago = Calendar(identifier: .gregorian)
        santiago.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
        let now = try #require(santiago.date(from: DateComponents(year: 2026, month: 9, day: 12, hour: 12)))
        let phone = try Phone(now: now)
        let baby = try phone.addBaby()
        for day in 5...12 {
            let at = try #require(santiago.date(from: DateComponents(year: 2026, month: 9, day: day, hour: 10)))
            try phone.log.log(pumped(at: at, 140), for: baby.id)
        }

        let week = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: santiago))
        let fortnight = try #require(try phone.log.milkFlow(in: phone.family.id, range: .fourteenDays, calendar: santiago))

        #expect(week.days.map(\.pumped) == Array(repeating: 140, count: 7))
        #expect(week.rollingNet == Array(fortnight.rollingNet.suffix(7)))
    }

    @Test("Daily net is nil before the first milk day, signed after, and agrees across 7, 14, and 30 days")
    func dailyNetMasksPreLoggingAndStaysRangeInvariant() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(bottle(at: utc(2026, 3, 2, 6), 120, .formula), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 5, 6), 300), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 5, 7), 100, .breastMilk), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 7, 7), 150, .mixed), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 8, 6), 120), for: baby.id)
        try phone.log.log(bottle(at: utc(2026, 3, 8, 7), 120, .breastMilk), for: baby.id)

        let week = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))
        let fortnight = try #require(try phone.log.milkFlow(in: phone.family.id, range: .fourteenDays, calendar: .utc))
        let month = try #require(try phone.log.milkFlow(in: phone.family.id, range: .thirtyDays, calendar: .utc))

        #expect(week.dailyNet == [nil, 200, 0, -150, 0, 0, 0])
        #expect(Array(fortnight.dailyNet.prefix(8)).allSatisfy { $0 == nil })
        #expect(Array(fortnight.dailyNet.suffix(7)) == week.dailyNet)
        #expect(Array(month.dailyNet.prefix(24)).allSatisfy { $0 == nil })
        #expect(Array(month.dailyNet.suffix(7)) == week.dailyNet)
    }

    @Test("Daily net includes zero days at the start of a range when the Family logged milk earlier")
    func dailyNetKeepsLeadingZerosWhenPriorMilkExists() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(pumped(at: utc(2026, 2, 20, 6), 500), for: baby.id)
        try phone.log.log(pumped(at: utc(2026, 3, 8, 6), 140), for: baby.id)

        let week = try #require(try phone.log.milkFlow(in: phone.family.id, range: .sevenDays, calendar: .utc))
        let month = try #require(try phone.log.milkFlow(in: phone.family.id, range: .thirtyDays, calendar: .utc))

        #expect(week.dailyNet == [0, 0, 0, 0, 140, 0, 0])
        #expect(week.dailyNet == Array(month.dailyNet.suffix(7)))
    }

    private func pumped(at: Date, _ milliliters: Double) -> EntryPayload {
        .pumping(PumpingSession(.moment(at: at, sides: [.both]), amounts: [.both: Volume(milliliters: milliliters)]))
    }

    private func bottle(at: Date, _ milliliters: Double?, _ contents: BottleContents?) -> EntryPayload {
        .bottle(BottleFeed(at: at, amount: milliliters.map(Volume.init(milliliters:)), contents: contents))
    }
}
