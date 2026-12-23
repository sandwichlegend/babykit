import XCTest

final class MedicationTests: BabylogUITestCase {
    func testAddMedicationWithDefaultDose() {
        launch()
        openSettings("Medications")
        tap("Add Medication")
        let name = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Tylenol, Vitamin D…'")).firstMatch
        XCTAssertTrue(name.appears(within: 10))
        name.tap()
        name.typeText("Infant Tylenol")
        choose("mL", in: "Unit")
        type("2.5", into: app.textFields["medication.defaultDose.sample-baby-robin"])
        save()
        XCTAssertTrue(app.buttons["Infant Tylenol, mL"].appears(within: 10))
        app.navigationBars["Medications"].buttons["Settings"].tap()
        closeSettings()

        tap("All actions")
        tap("Infant Tylenol")
        XCTAssertTrue(app.navigationBars["Infant Tylenol"].appears(within: 10))
        eventually("The Dose does not start at the 2.5 mL default") { self.field("amount").value as? String == "2.5" }
        done()
        XCTAssertTrue(row("label BEGINSWITH 'Infant Tylenol, 2.5 mL,'").appears(within: 10))
    }

    func testArchiveMedicationWithDoses() {
        launch()
        addQuickAction("Probiotic")
        tap("Probiotic")
        XCTAssertTrue(app.navigationBars["Probiotic"].appears(within: 10))
        done()
        let dose = row("label BEGINSWITH 'Probiotic, 5 drops,'")
        XCTAssertTrue(dose.appears(within: 10))
        let doseLabel = dose.label

        openSettings("Medications")
        tap("Probiotic, drops")
        XCTAssertTrue(app.navigationBars["Edit Medication"].appears(within: 10))
        let unit = app.buttons["Unit, drops"]
        XCTAssertTrue(unit.appears(within: 10))
        XCTAssertFalse(unit.isEnabled, "The Unit of a Medication with Doses can be changed")
        let archive = button("Archive Medication")
        scrollTo(archive, in: app.collectionViews.firstMatch)
        XCTAssertFalse(app.buttons["Delete Medication"].exists, "A Medication with Doses offers Delete")
        archive.tap()
        XCTAssertTrue(app.staticTexts["Archived"].appears(within: 10))
        XCTAssertTrue(app.buttons["Probiotic, drops"].exists)
        app.navigationBars["Medications"].buttons["Settings"].tap()
        closeSettings()

        XCTAssertTrue(button("Probiotic").disappears(within: 10), "Probiotic is still a Quick action")
        tap("All actions")
        XCTAssertTrue(button("Vitamin D").appears(within: 10))
        XCTAssertFalse(button("Probiotic").exists, "All actions still offers Probiotic")
        dismissMenu(showing: "New Medication")
        XCTAssertTrue(row("label == %@", doseLabel).appears(within: 10), "The Probiotic Dose left Home")
    }
}
