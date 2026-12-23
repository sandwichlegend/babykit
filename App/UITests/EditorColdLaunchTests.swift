import XCTest

final class EditorColdLaunchTests: BabylogUITestCase {
    func testEditorsStayOpenAfterColdLaunch() {
        launch()
        tap("Bottle feed", timeout: 2)
        let bottle = app.navigationBars["Bottle feed"]
        XCTAssertTrue(bottle.appears(within: 5))
        assertStaysOpen(bottle)
        discard()

        launch()
        tap("Edit", timeout: 2)
        let arrangement = app.navigationBars["Quick actions"]
        XCTAssertTrue(arrangement.appears(within: 5))
        assertStaysOpen(arrangement)
        tap("Done")
        XCTAssertTrue(arrangement.disappears(within: 10))

        launch()
        tap("Growth", timeout: 2)
        tap("Add Measurement")
        let measurement = app.navigationBars["Measurement"]
        XCTAssertTrue(measurement.appears(within: 5))
        assertStaysOpen(measurement)
        discard()
        XCTAssertTrue(button("Add Measurement").appears(within: 10), "Discard did not return to Growth")
    }

    func testBackFromFeatureTourReturnsToWelcome() {
        app.launchArguments = ["-BabylogSeed", "onboarding", "-BabylogInMemory", "1"]
        app.launch()
        tap("Continue")
        tap("Back")
        XCTAssertTrue(app.staticTexts["Welcome to BabyKit"].appears(within: 5))
        tap("Continue")
        XCTAssertTrue(button("Back").appears(within: 5))
    }

    func testFirstEntryFromWelcome() {
        launchWelcome()
        XCTAssertTrue(button("Import Data").appears(within: 5))
        tap("Add Baby")
        XCTAssertTrue(app.navigationBars["Add Baby"].appears(within: 10))

        type("Juno", into: app.textFields["Name"])
        segment("Female")
        save()

        XCTAssertTrue(babyHeader("Juno").appears(within: 10), "Home did not open for Juno")
        XCTAssertTrue(app.staticTexts["No Entries yet"].appears(within: 10), "A new Baby did not open with an empty log")

        openNew("Bottle feed")
        type("4", into: field("amount"))
        tap("Formula")
        done()

        XCTAssertTrue(app.staticTexts["No Entries yet"].disappears(within: 10), "Empty state remained after logging the first Entry")
        XCTAssertTrue(row("label BEGINSWITH %@", "Bottle feed, 4 fl oz, Formula").appears(within: 10), "The first Bottle feed did not appear on Home")
    }

    private func assertStaysOpen(_ screen: XCUIElement) {
        XCTAssertFalse(screen.disappears(within: 3), "\(screen) dismissed itself")
    }
}
