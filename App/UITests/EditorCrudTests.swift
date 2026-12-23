import XCTest

final class EditorCrudTests: BabylogUITestCase {
    func testTappingTheAmountUnitOpensTheNumberPad() {
        launch()
        openNew("Bottle feed")
        let amount = field("amount")
        let unit = app.staticTexts.matching(NSPredicate(format: "label == 'fl oz'")).firstMatch
        XCTAssertTrue(unit.becomesHittable(within: 10), "The Amount card shows no fl oz")
        unit.tap()
        XCTAssertTrue(app.keyboards.firstMatch.appears(within: 5), "Tapping fl oz did not open the number pad")
        let current = amount.value as? String ?? ""
        if !current.isEmpty, current != amount.placeholderValue {
            app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        app.typeText("3.5")
        XCTAssertEqual(amount.value as? String, "3.5", "Typing after tapping fl oz did not reach the Amount")
        tap("Formula")
        done()
        XCTAssertTrue(row("label BEGINSWITH %@", "Bottle feed, 3.5 fl oz, Formula").appears(within: 10), "The Bottle feed did not save 3.5 fl oz")
    }

    func testEditExistingEntry() {
        launch(.editAndRestore, persist: true)
        let (bottle, day) = findRow("label BEGINSWITH 'Bottle feed, ' AND label CONTAINS 'Formula'")
        let label = bottle.label
        let before = Tally(revealedSummary("bottle", on: day), unit: "fl oz")
        let old = Tally.number(before: "fl oz", in: label) ?? 0

        let original = row(on: day, "label == %@", label)
        scrollTo(original)
        original.tap()
        XCTAssertTrue(app.navigationBars["Bottle feed"].appears(within: 10))
        type("5.5", into: field("amount"))
        tap("Breast milk")
        type("Finished fast", into: notesField)
        done()

        let edited = row(on: day, "label BEGINSWITH %@", "Bottle feed, 5.5 fl oz, Breast milk, Finished fast,")
        XCTAssertTrue(edited.appears(within: 10))
        let editedLabel = edited.label
        XCTAssertFalse(row(on: day, "label == %@", label).exists, "The old row is still there")
        let after = Tally(revealedSummary("bottle", on: day), unit: "fl oz")
        XCTAssertEqual(after.count, before.count, "Editing created a second Bottle feed")
        XCTAssertEqual(after.amount, before.amount - old + 5.5, accuracy: 0.011)

        relaunch()
        let persisted = row(on: day, "label == %@", editedLabel)
        scrollTo(persisted)
        XCTAssertFalse(row(on: day, "label == %@", label).exists, "The old row came back after relaunch")
        let afterRelaunch = Tally(revealedSummary("bottle", on: day), unit: "fl oz")
        XCTAssertEqual(afterRelaunch.count, before.count, "Relaunch changed the Bottle feed count")
        XCTAssertEqual(afterRelaunch.amount, before.amount - old + 5.5, accuracy: 0.011)
    }
}
