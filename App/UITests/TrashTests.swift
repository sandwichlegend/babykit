import XCTest

final class TrashTests: BabylogUITestCase {
    func testDeleteThenRestoreFromTrash() {
        launch(.editAndRestore)
        let (found, day) = findRow("label BEGINSWITH 'Diaper change, ' AND label CONTAINS 'Logged by Sam'")
        let label = found.label
        let diaper = row(on: day, "label == %@", label)
        let before = diaperCount(in: revealedSummary("diaper", on: day))
        scrollTo(diaper)

        diaper.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: diaper.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.3)
        tap("Delete")
        XCTAssertTrue(app.staticTexts["Entry deleted"].appears(within: 10))
        XCTAssertTrue(button("Undo").exists)
        XCTAssertTrue(row(on: day, "label == %@", label).disappears(within: 10))
        _ = revealedSummary("diaper", on: day)
        eventually("The Diaper count did not drop by one") { self.diaperCount(in: self.summaryText("diaper", on: day)) == before - 1 }

        openSettings("Trash")
        let trashed = app.otherElements.matching(identifier: "trash.entry")
            .containing(NSPredicate(format: "label == %@", time(of: label)))
            .containing(NSPredicate(format: "label BEGINSWITH 'Deleted '")).firstMatch
        XCTAssertTrue(trashed.appears(within: 10), "Trash does not list the deleted Diaper change")
        trashed.buttons["Restore"].tap()
        XCTAssertTrue(trashed.disappears(within: 10))
        app.navigationBars["Trash"].buttons["Settings"].tap()
        closeSettings()

        scrollToTop()
        let restored = row(on: day, "label BEGINSWITH 'Diaper change, ' AND label ENDSWITH %@", time(of: label))
        scrollTo(restored)
        XCTAssertEqual(restored.label, label, "The restored Diaper change does not read as it did before the delete")
        XCTAssertFalse(restored.label.contains("edited by"), "Restoring credited an editor")
        _ = revealedSummary("diaper", on: day)
        eventually("The Diaper count did not come back") { self.diaperCount(in: self.summaryText("diaper", on: day)) == before }
    }

    func testDeleteEntryFromEditor() {
        launch()
        let (bottle, day) = findRow("label BEGINSWITH 'Bottle feed, '")
        let label = bottle.label
        let bottleRow = row(on: day, "label == %@", label)
        scrollTo(bottleRow)
        bottleRow.tap()
        XCTAssertTrue(app.navigationBars["Bottle feed"].appears(within: 10))

        let deleteButton = button("Delete Entry")
        scrollTo(deleteButton)
        XCTAssertTrue(deleteButton.becomesHittable(within: 10))
        deleteButton.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()

        XCTAssertTrue(app.navigationBars["Bottle feed"].disappears(within: 5))
        XCTAssertTrue(row(on: day, "label == %@", label).disappears(within: 10))
    }

    private func diaperCount(in text: String) -> Int {
        ["wet", "dirty", "mixed"].reduce(0) { $0 + Int(Tally.number(before: $1, in: text) ?? 0) }
    }

    private func time(of rowLabel: String) -> String {
        String(rowLabel.split(separator: ", ").last ?? "")
    }
}
