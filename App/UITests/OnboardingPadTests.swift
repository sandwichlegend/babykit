import XCTest

final class OnboardingPadTests: BabylogUITestCase {
    func testPrivacyPolicyRequiresReadingToTheEnd() throws {
        XCUIDevice.shared.orientation = .portrait
        launch(.week, persist: true)
        app.terminate()
        app.launchArguments = ["-terms.acceptedVersion", "previous"]
        app.launch()

        let terms = button("Continue to Privacy Policy")
        XCTAssertTrue(terms.appears(within: 10))
        if !terms.isEnabled { app.swipeUp() }
        terms.tap()

        let next = button("Continue to MIT License")
        XCTAssertTrue(next.appears(within: 10))
        let policy = app.scrollViews.firstMatch
        let lastParagraph = try XCTUnwrap(policy.staticTexts.allElementsBoundByIndex.last)
        for _ in 0..<8 {
            if lastParagraph.frame.maxY > policy.frame.maxY {
                XCTAssertFalse(next.isEnabled, "Continue unlocked while the last line of the Privacy Policy was offscreen")
            }
            if next.isEnabled { break }
            policy.swipeUp()
        }
        eventually("Reaching the end should unlock Continue") { next.isEnabled }
        XCTAssertLessThanOrEqual(lastParagraph.frame.maxY, policy.frame.maxY)

        policy.swipeDown()
        XCTAssertTrue(next.isEnabled, "Rereading an earlier paragraph should keep Continue unlocked")
    }
}
