import XCTest

final class RolesAndEditHistoryTests: BabylogUITestCase {
    func testCaregiverGatingInSettingsEditorAndTrash() {
        launch(.caregiver)

        let (sams, _) = findRow("label BEGINSWITH 'Diaper change, ' AND label CONTAINS 'Logged by Sam'")
        sams.tap()
        XCTAssertTrue(app.navigationBars["Diaper change"].appears(within: 10))
        XCTAssertTrue(button("Discard").becomesHittable(within: 10))
        XCTAssertFalse(button("Delete Entry").exists, "A Caregiver can delete Sam's Entry")
        discard()

        let (yours, _) = findRow("label BEGINSWITH 'Diaper change, ' AND label CONTAINS 'Logged by You'")
        yours.tap()
        XCTAssertTrue(app.navigationBars["Diaper change"].appears(within: 10))
        XCTAssertTrue(button("Delete Entry").appears(within: 10), "A Caregiver can't delete their own Entry")
        discard()

        openSettings("Family")
        XCTAssertTrue(app.navigationBars["Family"].appears(within: 10))
        XCTAssertTrue(app.staticTexts["Only a Parent can add or edit Babies."].appears(within: 10))
        XCTAssertFalse(button("Add Baby").exists)
        XCTAssertTrue(app.staticTexts["iCloud"].appears(within: 10))
        XCTAssertTrue(app.staticTexts["Parents can invite, remove, and change roles for Members."].appears(within: 10))
        XCTAssertFalse(button("Invite a Member").exists)
        back(from: "Family")
        for footer in [
            "Only a Parent can change Family defaults.",
            "Only a Parent can change Custom categories.",
            "Only a Parent can change Timer limits.",
            "Only a Parent can import or export the Family's data.",
        ] {
            let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", footer)).firstMatch
            scrollTo(text)
        }
        for hidden in ["Add Custom Category", "Export All Data", "Import Data"] {
            XCTAssertFalse(button(hidden).exists, "A Caregiver sees \(hidden)")
        }

        let trash = app.buttons["Trash"].firstMatch
        scrollTo(trash)
        trash.tap()
        let trashed = app.otherElements.matching(identifier: "trash.entry")
        eventually("Trash does not list both deleted Entries") { trashed.count == 2 }
        XCTAssertEqual(trashed.containing(.button, identifier: "Restore").count, 1, "A Caregiver can restore an Entry Sam deleted")
        let restorable = trashed.containing(.button, identifier: "Restore").firstMatch
        XCTAssertTrue(restorable.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Diaper change'")).firstMatch.exists,
                      "The Entry a Caregiver can restore is not their own Diaper change")
        app.navigationBars["Trash"].buttons["Settings"].tap()

        let history = app.buttons["settings.editHistory"].firstMatch
        scrollTo(history)
        history.tap()
        XCTAssertTrue(app.navigationBars["Edit History"].appears(within: 10))
        let changes = app.otherElements.matching(identifier: "editHistory.change")
        eventually("Edit History does not list the seed's four changes") { changes.count == 4 }
        XCTAssertEqual(app.buttons.matching(identifier: "editHistory.undo").count, 1, "A Caregiver can undo someone else's change")
        let undoable = changes.containing(.button, identifier: "editHistory.undo").firstMatch
        XCTAssertTrue(undoable.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'You · '")).firstMatch.exists,
                      "The change a Caregiver can undo is not their own")
    }

    func testEditHistoryAndUndo() {
        launch()
        let (bottle, day) = findRow("label BEGINSWITH 'Bottle feed, ' AND label CONTAINS 'Formula'")
        let label = bottle.label
        bottle.tap()
        XCTAssertTrue(app.navigationBars["Bottle feed"].appears(within: 10))
        XCTAssertFalse(app.buttons["editor.editHistory"].exists, "An Entry no one edited shows Edit history")
        let notes = notesField
        type("Spit up a little", into: notes)
        done()

        let edited = row(on: day, "label CONTAINS 'Spit up a little'")
        XCTAssertTrue(edited.appears(within: 10), "The edited Bottle feed does not show its notes")
        scrollTo(edited)
        edited.tap()
        let link = app.buttons["editor.editHistory"]
        XCTAssertTrue(link.appears(within: 10), "The editor does not link to the Entry's Edit history")
        XCTAssertTrue(link.label.hasPrefix("Edited by You · "), "The link reads \(link.label)")
        link.tap()
        XCTAssertTrue(app.navigationBars["Edit History"].appears(within: 10))
        let changes = app.otherElements.matching(identifier: "editHistory.change")
        XCTAssertTrue(changes.firstMatch.appears(within: 10))
        XCTAssertEqual(changes.count, 1)
        XCTAssertTrue(diff("Notes: None to Spit up a little").exists, "The change does not show the notes before and after")

        tap("editHistory.undo")
        eventually("Undo was not recorded as a change of its own") { changes.count == 2 }
        XCTAssertTrue(app.staticTexts["Undid a change"].exists)
        XCTAssertTrue(diff("Notes: Spit up a little to None").exists, "The undo does not show the notes put back")

        app.navigationBars["Edit History"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Bottle feed"].appears(within: 10))
        eventually("The editor still shows the undone notes") { (notes.value as? String ?? "") != "Spit up a little" }
        discard()
        scrollToTop()
        let time = String(label.split(separator: ", ").last ?? "")
        let reverted = row(on: day, "label BEGINSWITH 'Bottle feed, ' AND label ENDSWITH %@", time)
        scrollTo(reverted)
        XCTAssertFalse(reverted.label.contains("Spit up a little"), "Undo left the notes on the Bottle feed")

        openSettings("settings.editHistory")
        XCTAssertTrue(app.navigationBars["Edit History"].appears(within: 10))
        eventually("The Family's Edit History does not list both changes") { changes.count == 2 }
        let target = app.buttons.matching(NSPredicate(format: "identifier == 'editHistory.target' AND label BEGINSWITH 'Bottle feed'")).firstMatch
        XCTAssertTrue(target.exists, "The Family's Edit History does not name the Bottle feed")
        target.tap()
        XCTAssertTrue(app.navigationBars["Bottle feed"].appears(within: 10), "Tapping the change did not open its Entry")
        discard()
        app.navigationBars["Edit History"].buttons["Settings"].tap()
        closeSettings()
    }

    private func diff(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }
}
