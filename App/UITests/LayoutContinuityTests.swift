import XCTest

final class LayoutContinuityTests: BabylogUITestCase {
    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Rotation continuity runs on iPad")
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
        try await super.tearDown()
    }

    func testRotationKeepsRunningTimerAndOpenEditor() {
        launch()
        openNew("Breastfeed")
        tap("Play Left")
        assertEditorRunsLeft("after starting it")

        XCUIDevice.shared.orientation = .landscapeLeft
        assertEditorRunsLeft("after turning to landscape")

        XCUIDevice.shared.orientation = .portrait
        assertEditorRunsLeft("after turning back to portrait")

        done()
        let card = app.otherElements["timerBar.card.breastfeed"]
        XCTAssertTrue(card.appears(within: 10), "The Timer bar lost the Breastfeed")
        XCTAssertTrue(card.staticTexts["Left Side"].appears(within: 10), "The Timer bar does not track the Left Side")

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(card.appears(within: 10), "Home lost the Timer bar in landscape")
        XCTAssertTrue(app.staticTexts["Quick actions"].appears(within: 10), "Landscape does not show Home")
        XCTAssertTrue(app.staticTexts["Last 24 hours"].appears(within: 10), "Landscape does not show Last 24 hours beside Today")

        tap("Growth")
        XCTAssertTrue(app.staticTexts["Measurements"].appears(within: 10), "The Growth tab did not open")

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.staticTexts["Measurements"].appears(within: 10), "Rotating to portrait did not stay on Growth")
        XCTAssertTrue(app.staticTexts["Quick actions"].disappears(within: 10), "Rotating to portrait brought Home back")
    }

    func testRotationKeepsHomeScrollPosition() {
        launch()
        let todayLog = app.collectionViews.matching(NSPredicate(format: "identifier BEGINSWITH 'home.seed.'")).firstMatch
        let firstRow = row("label == %@", rows().firstMatch.label)
        XCTAssertTrue(firstRow.isHittable)
        for _ in 0..<4 { todayLog.swipeUp() }
        XCTAssertFalse(firstRow.isHittable, "Precondition: Today's log must be scrolled past its first Entry")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.staticTexts["Last 24 hours"].appears(within: 10))
        XCTAssertFalse(firstRow.isHittable, "Rotation reset Today's log to the top instead of preserving scroll position")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertFalse(firstRow.isHittable, "Rotating back reset Today's log to the top instead of preserving scroll position")
    }

    func testWideHomeShowsTodaySummaryWithLast24Hours() {
        launch()
        XCTAssertTrue(app.staticTexts["Last 24 hours"].appears(within: 10), "Wide Home did not show Last 24 hours")
        XCTAssertTrue(summary("breastfeed").appears(within: 10), "Wide Home hid Today's Breastfeed summary")

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.staticTexts["Last 24 hours"].appears(within: 10), "Landscape wide Home did not show Last 24 hours")
        XCTAssertTrue(summary("breastfeed").appears(within: 10), "Landscape wide Home hid Today's Breastfeed summary")
    }

    private func assertEditorRunsLeft(_ moment: String) {
        XCTAssertTrue(app.navigationBars["Breastfeed"].appears(within: 10), "The Breastfeed editor closed \(moment)")
        XCTAssertTrue(button("Pause Left").appears(within: 10), "The Left Side stopped running \(moment)")
        XCTAssertFalse(button("End Feed").exists, "The editor showed a redundant End Feed \(moment)")
    }
}
