import BabylogCore
import Foundation
import Testing
@testable import babylog

@MainActor
@Suite("Milk flow chart")
struct MilkFlowChartTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }()

    private func day(_ offset: Int, from now: Date) -> Date {
        let start = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: offset, to: start)!
    }

    private func milkFlow(range: ChartRange, now: Date, entries: [EntryPayload]) throws -> MilkFlow {
        let store = BabyLog(
            container: try BabyLog.inMemoryContainer(),
            clock: FakeClock(now: now),
            currentMemberID: MemberID(rawValue: "member-alex")
        )
        let family = try store.createFamily(named: "Home", memberDisplayName: "Alex")
        let baby = try store.addBaby(to: family.id, name: "Robin", birthDate: day(-90, from: now), sex: .female)
        for entry in entries {
            try store.log(entry, for: baby.id)
        }
        return try #require(try store.milkFlow(in: family.id, range: range, calendar: calendar))
    }

    private func pumped(at date: Date, _ milliliters: Double) -> EntryPayload {
        .pumping(PumpingSession(.moment(at: date, sides: [.both]), amounts: [.both: Volume(milliliters: milliliters)]))
    }

    private func bottle(at date: Date, _ milliliters: Double, _ contents: BottleContents = .breastMilk) -> EntryPayload {
        .bottle(BottleFeed(at: date, amount: Volume(milliliters: milliliters), contents: contents))
    }

    @Test("Plotted days omit pre-logging days and tooltips report signed daily net instead of 7-day rolling average")
    func plottedDaysAndTooltips() throws {
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12)))
        let flow = try milkFlow(
            range: .sevenDays,
            now: now,
            entries: [
                pumped(at: day(-4, from: now).addingTimeInterval(6 * 3600), 200),
                bottle(at: day(-4, from: now).addingTimeInterval(8 * 3600), 80),
                bottle(at: day(-2, from: now).addingTimeInterval(8 * 3600), 150),
                pumped(at: day(0, from: now).addingTimeInterval(6 * 3600), 100),
                bottle(at: day(0, from: now).addingTimeInterval(8 * 3600), 100),
            ]
        )
        let chart = MilkFlowChart(flow: flow, unitSystem: .metric)

        #expect(chart.dailyNetDays.map(\.net) == [120, 0, -150, 0, 0])
        #expect(chart.tooltipText(at: 0).hasSuffix(" · in 0 · out 0"))
        #expect(chart.tooltipText(at: 2).hasSuffix(" · in 200 · out 80 · net +120"))
        #expect(chart.tooltipText(at: 3).hasSuffix(" · in 0 · out 0 · net 0"))
        #expect(chart.tooltipText(at: 4).hasSuffix(" · in 0 · out 150 · net −150"))
        #expect(chart.tooltipText(at: 6).hasSuffix(" · in 100 · out 100 · net 0"))
    }

    @Test("Imperial tooltips and scales convert daily net to fluid ounces")
    func imperialUnitsAndScale() throws {
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12)))
        let oz = DisplayUnit.fluidOunces.metric(from: 1)
        let flow = try milkFlow(
            range: .fourteenDays,
            now: now,
            entries: [
                pumped(at: day(-15, from: now).addingTimeInterval(6 * 3600), 100 * oz),
                pumped(at: day(-1, from: now).addingTimeInterval(6 * 3600), 8 * oz),
                bottle(at: day(-1, from: now).addingTimeInterval(8 * 3600), 3 * oz),
            ]
        )
        let chart = MilkFlowChart(flow: flow, unitSystem: .imperial)
        let scale = MilkFlowChart.Scale(flow: flow, perUnit: oz)

        #expect(chart.tooltipText(at: 12).hasSuffix(" · in 8 · out 3 · net +5"))
        #expect(scale.ticks == [-5, 0, 5, 10])
    }
}
