import XCTest

final class LayoutDataRotationTests: BabylogUITestCase {
    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Rotation continuity runs on iPad")
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
        try await super.tearDown()
    }

    func testDataStaysOpenAcrossRotation() {
        launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        let patterns = app.staticTexts["Patterns"]
        let quickActions = app.staticTexts["Quick actions"]
        XCTAssertTrue(quickActions.appears(within: 10), "Landscape does not open on Home")

        tap("Data")
        XCTAssertTrue(patterns.appears(within: 10), "Data does not open on Patterns")
        XCTAssertTrue(quickActions.disappears(within: 10), "Data left Home on screen")

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(patterns.appears(within: 10), "Rotating to portrait did not stay on Data")
        XCTAssertTrue(quickActions.disappears(within: 10), "Rotating to portrait showed Home")

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(patterns.appears(within: 10), "Rotating back to landscape lost Data")

        tap("Home")
        XCTAssertTrue(quickActions.appears(within: 10), "Home did not come back")
    }

    func testRotationKeepsNewGoalSheet() {
        launch()
        tap("Add Goal")
        XCTAssertTrue(app.navigationBars["New Goal"].appears(within: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.navigationBars["New Goal"].appears(within: 10), "Rotation dismissed the open New Goal sheet")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.navigationBars["New Goal"].appears(within: 10), "Rotating back dismissed the open New Goal sheet")
    }

    func testRotationKeepsEditGoalSheet() {
        launch(.goals)
        let goalRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'data.goal.' AND label CONTAINS 'Diaper total'")).firstMatch
        XCTAssertTrue(goalRow.appears(within: 10), "Seeded active Goal did not appear")
        scrollTo(goalRow, towardTop: true)
        goalRow.tap()
        XCTAssertTrue(app.navigationBars["Diaper total"].appears(within: 10))

        tap("goal.detail.edit")
        XCTAssertTrue(app.navigationBars["Edit Goal"].appears(within: 10), "Edit Goal sheet did not open")

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.navigationBars["Edit Goal"].appears(within: 10), "Rotation dismissed the open Edit Goal sheet")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.navigationBars["Edit Goal"].appears(within: 10), "Rotating back dismissed the open Edit Goal sheet")
    }

    func testRotationKeepsArchivedGoalDetail() {
        launch(.goals)
        let archived = app.buttons["data.goals.archived"]
        XCTAssertTrue(archived.appears(within: 10), "Seeded Archived Goals row did not appear")
        scrollTo(archived, towardTop: true)
        archived.tap()
        XCTAssertTrue(app.navigationBars["Archived Goals"].appears(within: 10))
        let archivedRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'archivedGoals.goal.' AND label CONTAINS 'Archived check'")).firstMatch
        XCTAssertTrue(archivedRow.appears(within: 10))
        archivedRow.tap()
        XCTAssertTrue(app.navigationBars["Archived check"].appears(within: 10))

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.navigationBars["Archived check"].appears(within: 10), "Rotation popped GoalDetailScreen pushed from ArchivedGoalsScreen")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.navigationBars["Archived check"].appears(within: 10), "Rotating back popped GoalDetailScreen pushed from ArchivedGoalsScreen")
    }
}
