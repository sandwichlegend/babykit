import BabylogCore
import Foundation
import Testing
@testable import babylog

@MainActor
@Suite("Daily chart axis titles")
struct ChartScaleTests {
    private let now = Date(timeIntervalSince1970: 1_781_704_800)
    private var yesterday: Date { Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: now))! }

    private func charts(_ entries: [EntryPayload]) throws -> DailyCharts {
        let suite = "app-tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let store = BabyLog(container: try BabyLog.inMemoryContainer(), clock: FakeClock(now: now), currentMemberID: MemberID(rawValue: "member-alex"))
        let model = try AppModel(store: store, defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        let baby = try store.addBaby(to: model.familyID, name: "Robin", birthDate: now.addingTimeInterval(-90 * 86_400), sex: .female)
        for entry in entries {
            try store.log(entry, for: baby.id)
        }
        return try store.dailyCharts(for: baby.id, range: .sevenDays)
    }

    private func breastfeed(minutes: Double, hour: Double) -> EntryPayload {
        let start = yesterday.addingTimeInterval(hour * 3600)
        let end = start.addingTimeInterval(minutes * 60)
        return .breastfeed(Breastfeed(sides: [Side(breast: .left, start: start, end: end)], endedAt: end))
    }

    @Test func aShortBreastfeedDayNamesMinutesOnBothAxes() throws {
        let series = try #require(try charts([breastfeed(minutes: 20, hour: 9)]).breastfeed)
        let titles = try #require(ChartScale(series, unitSystem: .metric, perEntry: "Avg per feed").axisTitles)
        #expect(titles.daily == "Daily total (min)")
        #expect(titles.perEntry == "Avg per feed (min)")
    }

    @Test func aLongBreastfeedDayNamesHoursForTheBarsAndMinutesPerFeed() throws {
        let series = try #require(try charts([breastfeed(minutes: 90, hour: 8), breastfeed(minutes: 60, hour: 14)]).breastfeed)
        let titles = try #require(ChartScale(series, unitSystem: .metric, perEntry: "Avg per feed").axisTitles)
        #expect(titles.daily == "Daily total (hr)")
        #expect(titles.perEntry == "Avg per feed (min)")
    }

    @Test(arguments: [(UnitSystem.metric, "ml"), (.imperial, "fl oz")])
    func bottlesNameTheVolumeUnitOnBothAxes(unitSystem: UnitSystem, symbol: String) throws {
        let bottle = EntryPayload.bottle(BottleFeed(at: yesterday.addingTimeInterval(9 * 3600), amount: Volume(milliliters: 120)))
        let series = try #require(try charts([bottle]).bottle)
        let titles = try #require(ChartScale(series, unitSystem: unitSystem, perEntry: "Avg per feed").axisTitles)
        #expect(titles.daily == "Daily total (\(symbol))")
        #expect(titles.perEntry == "Avg per feed (\(symbol))")
    }

    @Test func bottlesWithNoAmountKeepOneAxis() throws {
        let series = try #require(try charts([.bottle(BottleFeed(at: yesterday.addingTimeInterval(9 * 3600)))]).bottle)
        #expect(ChartScale(series, unitSystem: .metric, perEntry: "Avg per feed").axisTitles == nil)
    }

    @Test func aKindNotAveragedPerEntryKeepsOneAxis() throws {
        let series = try #require(try charts([breastfeed(minutes: 20, hour: 9)]).breastfeed)
        #expect(ChartScale(series, unitSystem: .metric).axisTitles == nil)
    }
}
