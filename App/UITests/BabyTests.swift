import XCTest

final class BabyTests: BabylogUITestCase {
    func testAddSecondBaby() {
        launch()
        addBaby("Juno", from: .babyMenu)
        XCTAssertTrue(babyHeader("Juno").appears(within: 10))
        XCTAssertTrue(app.staticTexts["No Entries yet"].appears(within: 10))
        openBabyMenu("Juno")
        XCTAssertTrue(menuItem("Robin").appears(within: 10))
        dismissMenu(showing: "Add Baby")

        openSettings("Family")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Robin, '")).firstMatch.appears(within: 10))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Juno, '")).firstMatch.appears(within: 10))
    }

    func testSwitchingBabiesScopesEveryTab() {
        launch()
        let robinDiapers = lastDayDiapers()
        tap("Growth")
        XCTAssertTrue(points.firstMatch.appears(within: 10), "Robin's Growth lists no Measurements")
        let robinPoints = points.count
        tap("Home")

        addBaby("Juno", from: .babyMenu)
        openNew("Diaper change")
        tap("Wet")
        done()
        let junoDiaper = rows().firstMatch
        XCTAssertTrue(junoDiaper.appears(within: 10))
        let junoLabel = junoDiaper.label

        openBabyMenu("Juno")
        menuItem("Robin").tap()
        XCTAssertTrue(babyHeader("Robin").appears(within: 10))
        XCTAssertTrue(row("label == %@", junoLabel).disappears(within: 10), "Robin's Home shows Juno's Diaper change")
        XCTAssertEqual(lastDayDiapers(), robinDiapers, "Robin's Data counts Juno's Diaper change")
        tap("Growth")
        XCTAssertTrue(babyHeader("Robin").appears(within: 10))
        eventually("Robin's Growth does not list exactly Robin's \(robinPoints) Measurements") { self.points.count == robinPoints }
        tap("Home")

        openBabyMenu("Robin")
        menuItem("Juno").tap()
        XCTAssertTrue(babyHeader("Juno").appears(within: 10))
        XCTAssertTrue(row("label == %@", junoLabel).appears(within: 10))
        eventually("Juno's Home shows Entries that aren't Juno's") { self.rows().count == 1 }
        XCTAssertEqual(lastDayDiapers(), "1")
    }

    func testPerBabyDefaultDoseNeedsTwoBabies() {
        launch()
        openSettings("Medications")
        tap("Vitamin D, mL")
        XCTAssertTrue(app.staticTexts["Default dose"].appears(within: 10))
        XCTAssertFalse(medicationEditor.staticTexts["Robin"].exists)
        XCTAssertEqual(app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH 'medication.defaultDose.'")).count, 1)
        cancel()
        app.navigationBars["Medications"].buttons["Settings"].tap()

        let family = app.buttons["Family"].firstMatch
        scrollTo(family, towardTop: true)
        family.tap()
        addBaby("Juno", from: .settings)
        back(from: "Family")
        openSettingsRow("Medications")
        tap("Vitamin D, mL")
        XCTAssertTrue(medicationEditor.staticTexts["Robin"].appears(within: 10))
        XCTAssertTrue(app.staticTexts["Default dose"].exists)
        XCTAssertTrue(medicationEditor.staticTexts["Juno"].exists)
        let doses = app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH 'medication.defaultDose.'"))
        XCTAssertEqual(doses.count, 2)
        let robin = app.textFields["medication.defaultDose.sample-baby-robin"]
        let juno = doses.matching(NSPredicate(format: "identifier != 'medication.defaultDose.sample-baby-robin'")).firstMatch
        type("1.5", into: robin)
        type("0.5", into: juno)
        save()

        tap("Vitamin D, mL")
        XCTAssertTrue(robin.appears(within: 10))
        XCTAssertEqual(robin.value as? String, "1.5")
        XCTAssertEqual(juno.value as? String, "0.5")
    }

    func testBabyHeaderShowsAgeAndOpensTheBabyMenuOnEveryTab() {
        launch()
        for tab in ["Home", "Data", "Growth"] {
            tap(tab)
            let header = babyHeader("Robin")
            XCTAssertTrue(header.appears(within: 10), "\(tab) has no Baby header")
            let age = header.value as? String ?? ""
            let calendarAge = NSPredicate(format: "SELF MATCHES %@", "[0-9]+ (weeks?|months?)(, [0-9]+ days?)?")
            XCTAssertTrue(calendarAge.evaluate(with: age), "\(tab) shows Robin's age as “\(age)”")
            openBabyMenu("Robin")
            XCTAssertTrue(menuItem("Robin").exists)
            dismissMenu(showing: "Add Baby")
        }
    }

    func testEmojiAvatar() {
        launch()
        openSettings("Family")
        editRobin()
        XCTAssertEqual(app.buttons["baby.avatar.menu"].label, "Add Photo or Emoji")
        tap("baby.avatar.menu")
        XCTAssertFalse(button("Remove Emoji").appears(within: 2), "Robin starts with an emoji")
        tap("Choose Emoji")
        tap("emoji.🦊")
        tap("emoji.color.sky")
        tap("Done")
        XCTAssertTrue(app.navigationBars["Choose Emoji"].disappears(within: 10), "The emoji sheet did not close")
        eventually("Robin's avatar did not change to the emoji") { self.app.buttons["baby.avatar.menu"].label == "Edit" }
        save()

        editRobin()
        tap("baby.avatar.menu")
        tap("Choose Emoji")
        XCTAssertTrue(button("emoji.color.sky").appears(within: 10))
        XCTAssertTrue(button("emoji.color.sky").isSelected, "Robin's Sky background was not saved")
        app.navigationBars["Choose Emoji"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Choose Emoji"].disappears(within: 10), "The emoji sheet did not close")
        tap("baby.avatar.menu")
        tap("Remove Emoji")
        save()

        editRobin()
        tap("baby.avatar.menu")
        XCTAssertTrue(button("Choose Emoji").appears(within: 10))
        XCTAssertFalse(button("Remove Emoji").exists, "Remove Emoji did not go back to initials")
    }

    func testSwipingAndTappingSwitchesBabies() {
        launch()
        addBaby("Juno", from: .babyMenu)
        XCTAssertTrue(babyHeader("Juno").appears(within: 10))

        babyHeader("Juno").swipeRight()
        XCTAssertTrue(babyHeader("Robin").appears(within: 10), "Swiping right from Juno did not switch to Robin")
        babyHeader("Robin").swipeRight()
        XCTAssertFalse(babyHeader("Juno").appears(within: 2), "Two Babies wrapped around")
        tapPeek("Juno")
        XCTAssertTrue(babyHeader("Juno").appears(within: 10), "Tapping Juno's circle did not switch to Juno")
        tap("Growth")
        XCTAssertTrue(babyHeader("Juno").appears(within: 10), "Growth did not follow the switch")
        tap("Home")

        addBaby("Kit", from: .babyMenu, current: "Juno")
        XCTAssertTrue(babyHeader("Kit").appears(within: 10))
        openBabyMenu("Kit")
        menuItem("Robin").tap()
        XCTAssertTrue(babyHeader("Robin").appears(within: 10))
        babyHeader("Robin").swipeRight()
        XCTAssertFalse(babyHeader("Robin").disappears(within: 2), "Swiping right from the first Baby wrapped around")

        // Juno and Kit share a birth date, so either can come second.
        babyHeader("Robin").swipeLeft()
        eventually("Swiping left from Robin did not switch Babies") { !self.babyHeader("Robin").exists }
        let middle = babyHeader("Juno").exists ? "Juno" : "Kit"
        let last = middle == "Juno" ? "Kit" : "Juno"
        babyHeader(middle).swipeLeft()
        XCTAssertTrue(babyHeader(last).appears(within: 10), "Swiping left from \(middle) did not switch to \(last)")
        babyHeader(last).swipeLeft()
        XCTAssertFalse(babyHeader(last).disappears(within: 2), "Swiping left from the last Baby wrapped around")

        tapPeek("Robin")
        XCTAssertTrue(babyHeader("Robin").appears(within: 10), "Tapping Robin's circle, two away from \(last), did not switch to Robin")
    }

    enum Entrance { case babyMenu, settings }

    private func addBaby(_ name: String, from entrance: Entrance, current: String = "Robin") {
        switch entrance {
        case .babyMenu:
            openBabyMenu(current)
            tap("Add Baby")
        case .settings:
            let add = app.buttons["Add Baby"]
            scrollTo(add, towardTop: true)
            add.tap()
        }
        let field = app.textFields["Name"]
        XCTAssertTrue(field.appears(within: 10))
        field.tap()
        field.typeText(name)
        segment("Female")
        save()
    }

    private var medicationEditor: XCUIElement {
        app.collectionViews.containing(.staticText, identifier: "Default dose").firstMatch
    }

    private func menuItem(_ baby: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT (identifier BEGINSWITH 'baby.')", "\(baby), ")).firstMatch
    }

    private func tapPeek(_ baby: String) {
        let peek = app.buttons.matching(NSPredicate(format: "identifier == 'baby.header.peek' AND label == %@", baby)).firstMatch
        XCTAssertTrue(peek.appears(within: 10), "\(baby) is not peeking")
        let shown = peek.frame.intersection(app.frame)
        XCTAssertFalse(shown.isEmpty, "\(baby)'s circle is off screen")
        // Nearer circles cover a peek's inner side, so tap toward its outer edge.
        let x = shown.midX > app.frame.midX ? shown.maxX - shown.width / 4 : shown.minX + shown.width / 4
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: shown.midY)).tap()
    }

    private func editRobin() {
        let robin = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Robin, '")).firstMatch
        XCTAssertTrue(robin.appears(within: 10))
        robin.tap()
        XCTAssertTrue(app.navigationBars["Edit Baby"].appears(within: 10))
    }

    private func openSettingsRow(_ row: String) {
        let element = app.buttons[row].firstMatch
        scrollTo(element)
        element.tap()
    }

    private func lastDayDiapers() -> String {
        tap("Data")
        let diapers = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Diaper change, '")).firstMatch
        XCTAssertTrue(diapers.appears(within: 10))
        let count = String(diapers.label.split(separator: ", ").last ?? "")
        tap("Home")
        XCTAssertTrue(button("Edit").appears(within: 10), "Home did not come back")
        return count
    }

    private var points: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label CONTAINS ' percentile'"))
    }
}
