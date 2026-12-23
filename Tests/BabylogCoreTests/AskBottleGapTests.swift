import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Ask Bottle feed gaps")
struct AskBottleGapTests {
    static func breastfeedsBetweenBottles() throws -> InsightLog {
        let book = try InsightLog()
        try book.logDays(-11 ... -1) { day in
            day >= -4
                ? InsightLog.Day(breastfeeds: [60, 600, 940], bottles: [480, 720, 960, 1140].map { ($0, 90) })
                : InsightLog.Day(breastfeeds: [60, 1200], bottles: [480, 660, 840, 1020].map { ($0, 90) })
        }
        return book
    }

    @Test("Compares the Highlight's days: Breastfeeds between Bottle feeds, with denominators, dates, and every Feed")
    func breastfeedsBetween() throws {
        let book = try Self.breastfeedsBetweenBottles()
        let highlight = try #require(try book.highlight())

        let comparison = try book.log.askBottleGapComparison(for: book.baby.id, calendar: .utc)

        #expect(comparison.isComparable)
        #expect(comparison.recent.bottleGaps == 12)
        #expect(comparison.recent.gapsWithBreastfeed == 8)
        #expect(comparison.baseline.bottleGaps == 21)
        #expect(comparison.baseline.gapsWithBreastfeed == 0)
        let bottleGap = try #require(highlight.observations.first { $0.measure == .bottleInterval })
        #expect(comparison.recent.bottleSpacing == bottleGap.recentLevel)
        #expect(comparison.recent.medianDistanceToNearestBottle == 70 * 60.0)
        #expect(comparison.recent.feedsPerDay == 7)
        #expect(comparison.baseline.feedsPerDay == 6)
        #expect(comparison.formattedForTool.contains("Mar 6 – Mar 9: 8 of 12 intervals (67%)"))
        #expect(comparison.formattedForTool.contains("Feb 27 – Mar 5: 0 of 21 intervals (0%)"))
        #expect(comparison.formattedForTool.contains("Not recorded:"))
    }

    @Test("A Breastfeed can fall in a 12-hour gap across midnight while daily Feed frequency holds steady")
    func midnight() throws {
        let book = try InsightLog()
        try book.logDays(-11 ... -1) { day in
            day >= -4
                ? InsightLog.Day(breastfeeds: [540, 900, 1260], bottles: [360, 720, 1080].map { ($0, 120) })
                : InsightLog.Day(breastfeeds: [], bottles: [360, 540, 720, 900, 1080, 1260].map { ($0, 120) })
        }
        let comparison = try book.log.askBottleGapComparison(for: book.baby.id, calendar: .utc)
        #expect(comparison.recent.bottleGaps == 12)
        #expect(comparison.recent.gapsWithBreastfeed == 11)
        #expect(comparison.baseline.bottleGaps == 41)
        #expect(comparison.formattedForTool.contains("from 3h to 6h"))
        #expect(comparison.formattedForTool.contains("Median total feeds per day: unchanged"))
    }

    @Test("Only distinct gaps count, excluding equal starts, long gaps, Notes and another Baby’s Feeds")
    func boundaries() throws {
        let book = try InsightLog()
        let wren = try book.phone.addBaby("Wren")
        try book.logDays(-11 ... -1) { _ in
            InsightLog.Day(breastfeeds: [5, 480, 481, 483, 660, 1300], bottles: [480, 660, 840, 1020].map { ($0, 90) })
        }
        try book.add(.note(Note(at: book.at(-1, 13))), notes: "Breastfeeding between bottles")
        let start = book.at(-1, 16)
        let end = book.at(-1, 16, 15)
        try book.add(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: start, end: end)], endedAt: end)), for: wren)
        let recent = try book.log.askBottleGapComparison(for: book.baby.id, calendar: .utc).recent
        #expect(recent.bottleGaps == 12)
        #expect(recent.gapsWithBreastfeed == 4)
        #expect(recent.medianDistanceToNearestBottle == 120)
    }

    @Test("No intervening Breastfeeds when fewer Feeds were logged overall")
    func fewerFeeds() throws {
        let book = try InsightLog()
        try book.logDays(-11 ... -1) { day in
            let bottles = day >= -4 ? [60, 540, 1020] : [60, 300, 540, 780, 1020, 1260]
            return InsightLog.Day(breastfeeds: [], bottles: bottles.map { ($0, 120) })
        }
        let answer = try book.log.askBottleGapComparison(for: book.baby.id, calendar: .utc).formattedForTool
        #expect(answer.contains("0 of 12 intervals (0%)"))
        #expect(answer.contains("Median total feeds per day: decreased from 6 to 3"))
    }

    @Test("Sparse recent or baseline days cannot support a comparison", arguments: [0, 2, 6])
    func sparse(missing: Int) throws {
        let book = try InsightLog()
        try book.logDays(-11 ... -1) { day in
            let partial = missing == 0 || (missing == 2 ? day >= -2 : day <= -6)
            let bottles = partial ? [420, 480] : [60, 300, 540, 780, 1020, 1260]
            return InsightLog.Day(breastfeeds: [], bottles: bottles.map { ($0, 90) })
        }
        let comparison = try book.log.askBottleGapComparison(for: book.baby.id, calendar: .utc)
        #expect(!comparison.isComparable)
        #expect(comparison.formattedForTool.contains("Insufficient feeding history"))
    }
}
