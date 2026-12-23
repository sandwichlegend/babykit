import XCTest

final class WatchSettingsTests: BabylogUITestCase {
    func testHomeAndScrollingKeepSeparateLists() {
        launch()
        openSettings("Watch")
        let screens = app.segmentedControls["watchSettings.screen"]
        let activity = app.buttons["watchSettings.previewActivity"].firstMatch
        let sleep = app.buttons["watchSettings.activity.sleep"]

        XCTAssertTrue(activity.appears(within: 10))
        XCTAssertTrue(screens.buttons["Home"].isSelected)

        activity.tap()
        XCTAssertTrue(activity.disappears(within: 10))
        XCTAssertTrue(screens.buttons["When scrolling"].isSelected)

        for _ in 0..<3 where !sleep.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(sleep.isSelected)
        sleep.tap()
        XCTAssertTrue(sleep.wait(for: \.isSelected, toEqual: false, timeout: 10))

        for _ in 0..<3 where !screens.isHittable { app.swipeDown(velocity: .slow) }
        screens.buttons["Home"].tap()
        for _ in 0..<3 where !sleep.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(sleep.isSelected)
    }
}
