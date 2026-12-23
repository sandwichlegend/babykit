import XCTest

final class DataChartsTests: BabylogUITestCase {
    func testDataCardsComeInFeedingFirstOrder() throws {
        launch()
        openData()
        let expected = ["bottle", "breastfeed", "pumping", "milkFlow", "diaper", "sleep", "custom.sample-category-tummy-time"]
        let cards = app.otherElements.matching(NSPredicate(format: "identifier BEGINSWITH 'data.card.'"))
        var seen: [String] = []
        for id in expected {
            scrollTo(app.otherElements["data.card.\(id)"])
            let screen = app.frame
            let visible = try cards.allElementsBoundByIndex.map { try $0.snapshot() }.filter { screen.intersects($0.frame) }
            for card in visible.sorted(by: { $0.frame.minY < $1.frame.minY }) {
                let name = String(card.identifier.dropFirst("data.card.".count))
                if !seen.contains(name) { seen.append(name) }
            }
        }
        XCTAssertEqual(seen, expected)
    }

    func testLast24HoursShowsOnlyLoggedActivities() {
        launch(.empty)
        openData()
        let card = app.otherElements["data.last24Hours"]
        let activities = ["Feeds", "Breastfeed", "Bottle feed", "Diaper change", "Sleep", "Pumping"]
        func shown() -> [String] {
            activities.filter { card.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", $0)).firstMatch.exists }
        }
        let empty = card.staticTexts["No Entries in the last 24 hours."]
        XCTAssertTrue(empty.appears(within: 10), "Last 24 hours does not say nothing was logged")
        XCTAssertEqual(shown(), [], "Last 24 hours lists activities with no Entries")

        tap("Home")
        openNew("Diaper change")
        tap("Wet")
        done()
        openData()
        eventually("Last 24 hours did not pick up the Diaper change") { shown() == ["Diaper change"] }
        XCTAssertFalse(empty.exists, "Last 24 hours still says nothing was logged")
    }

    func testPressAndHoldScrubsAChart() {
        launch()
        openData()
        let chart = app.otherElements["data.chart.diaper"]
        scrollTo(chart)
        centerAndSettle(chart)
        let tooltip = app.staticTexts["data.chart.tooltip"]
        let today = Date.now.formatted(.dateTime.month(.defaultDigits).day())
        let shown = whileScrubbing(chart, to: 0.98)
        XCTAssertGreaterThan(shown.count, 1, "The tooltip did not follow the drag: \(shown)")
        XCTAssertFalse(shown.first?.hasPrefix("\(today) · ") ?? true, "Scrubbing did not start on an earlier day: \(shown)")
        let label = shown.last ?? "nothing"
        XCTAssertTrue(label.hasPrefix("\(today) · "), "Scrubbing to today showed \(label)")
        XCTAssertNotNil(Int(label.components(separatedBy: " · ").last ?? ""), "The tooltip shows no diaper count: \(label)")
        XCTAssertFalse(tooltip.exists, "The tooltip stayed after release")

        let top = chart.frame.minY
        chart.swipeUp(velocity: .fast)
        XCTAssertFalse(tooltip.exists, "A quick swipe scrubbed the chart")
        XCTAssertTrue(!chart.exists || chart.frame.minY < top - 50, "A quick swipe over the chart did not scroll the list")
    }

    func testFeedingDetailPages() {
        launch()
        openData()
        openDetail("breastfeed", title: "Breastfeed")
        for id in ["feeds", "average", "longest", "sides"] {
            XCTAssertTrue(stat(id).appears(within: 10), "Breastfeed has no \(id) stat")
        }
        let shown = whileScrubbing(app.otherElements["data.chart.breastfeed"], to: 0.98)
        XCTAssertTrue(shown.last?.contains(" · avg ") ?? false, "Scrubbing a feeding chart did not read the day's average: \(shown)")
        let noted = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Fussy on the right'")).firstMatch
        scrollTo(noted, in: app.scrollViews.firstMatch)
        XCTAssertEqual(noted.value as? String, "Collapsed")
        noted.tap()
        eventually("Tapping the row did not expand its notes") { noted.value as? String == "Expanded" }
        XCTAssertTrue(app.navigationBars["Breastfeed"].exists, "Tapping a row left the page")

        scrollTo(app.segmentedControls.firstMatch, towardTop: true, in: app.scrollViews.firstMatch)
        segment("14 days")
        back(from: "Breastfeed")
        let dataRange = app.descendants(matching: .any)["data.range"].firstMatch
        scrollTo(dataRange, towardTop: true)
        XCTAssertTrue(dataRange.label.contains("14 days"), "The Data tab did not follow the detail page's range")

        openDetail("bottle", title: "Bottle feed")
        XCTAssertTrue(app.segmentedControls.buttons["14 days"].isSelected, "The Bottle page did not open on the Data tab's range")
        for id in ["feeds", "average", "largest"] {
            XCTAssertTrue(stat(id).appears(within: 10), "Bottle feed has no \(id) stat")
        }
        XCTAssertEqual(stat("feeds").label, "Feeds, 12", "The Bottle feed count does not cover every seeded Bottle feed")
        back(from: "Bottle feed")

        openDetail("pumping", title: "Pumping")
        for id in ["sessions", "average", "time", "largest"] {
            XCTAssertTrue(stat(id).appears(within: 10), "Pumping has no \(id) stat")
        }
        segment("7 days")
        back(from: "Pumping")
    }

    func testGrowthPercentiles() throws {
        launch()
        tap("Growth")
        let caption = app.staticTexts["Gray lines show percentiles. WHO curves to 24 months, CDC after."]
        for kind in ["Weight", "Height", "Head"] {
            segment(kind)
            XCTAssertTrue(app.staticTexts["Tap a point to see its Percentile."].appears(within: 10), "\(kind) kept the last selection")
            XCTAssertTrue(caption.exists)
            XCTAssertEqual(app.otherElements["growth.chart"].value as? String, "3, 15, 50, 85, and 97", "\(kind) chart does not draw the five percentile lines")
            let point = app.buttons.matching(NSPredicate(format: "label CONTAINS ' percentile'")).firstMatch
            XCTAssertTrue(point.appears(within: 10), "\(kind) lists no Measurements")
            let parts = point.label.components(separatedBy: ", ")
            XCTAssertTrue(app.staticTexts["Measurements"].exists)
            let date = try Date(parts.dropFirst().dropLast().joined(separator: ", "), strategy: .dateTime.year().month().day())
            point.tap()
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Age, '")).firstMatch.appears(within: 10))
            XCTAssertFalse(app.staticTexts["Tap a point to see its Percentile."].exists)
            XCTAssertEqual(app.staticTexts["growth.detail.value"].label, parts[0])
            XCTAssertTrue(app.staticTexts["growth.detail.date"].label.hasPrefix(date.formatted(.dateTime.month(.wide).day())))
            XCTAssertEqual(app.staticTexts["growth.detail.percentile"].label, parts.last)
        }
    }

    private func openDetail(_ kind: String, title: String) {
        let header = app.buttons["data.open.\(kind)"]
        scrollTo(header)
        header.tap()
        XCTAssertTrue(app.navigationBars[title].appears(within: 10), "The \(title) page did not open")
    }

    private func stat(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "feeding.stat.\(id)").firstMatch
    }

    private func openData() {
        tap("Data")
        XCTAssertTrue(app.staticTexts["Last 24 hours"].appears(within: 10), "Data did not open")
    }

    // XCTest retries a missing tooltip for over a second, which can hide the start of the drag.
    // The chart stays in the accessibility tree even when its tooltip is absent.
    private func whileScrubbing(_ chart: XCUIElement, to x: CGFloat) -> [String] {
        let seen = Seen()
        let timer = Timer(timeInterval: 0.25, repeats: true) { _ in
            MainActor.assumeIsolated {
                let tooltip = chart.snapshotIfPossible()?.children.first { $0.identifier == "data.chart.tooltip" }
                if let text = tooltip?.label, text != seen.texts.last {
                    seen.texts.append(text)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        let start = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6))
        start.press(forDuration: 0.6, thenDragTo: chart.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.6)), withVelocity: .slow, thenHoldForDuration: 2)
        timer.invalidate()
        return seen.texts
    }
}

@MainActor private final class Seen {
    var texts: [String] = []
}
