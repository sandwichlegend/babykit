import XCTest

final class GoalTests: BabylogUITestCase {
    func testNewbornDiaperChartLifecycle() {
        launch()
        openData()
        openNewGoal()
        tapElement("goal.preset.newbornDiaperChart")
        // Robin has no Birth time yet, so the preset asks before it adds.
        tapElement("goal.preset.useCalendarDays")
        XCTAssertTrue(app.navigationBars["New Goal"].disappears(within: 10), "New Goal did not close after Use calendar days")

        let chartOnData = dataGoal(labeled: "Newborn diaper chart")
        scrollTo(chartOnData, towardTop: true)
        chartOnData.tap()
        XCTAssertTrue(app.navigationBars["Newborn diaper chart"].appears(within: 10), "The Newborn diaper chart did not open")
        let earlier = app.buttons["Show earlier days"]
        scrollTo(earlier, in: app.collectionViews.firstMatch)
        earlier.tap()
        let firstDay = element("goal.detail.day.86")
        scrollTo(firstDay, towardTop: true, in: app.collectionViews.firstMatch)
        firstDay.tap()
        XCTAssertTrue(app.staticTexts["Mixed"].firstMatch.appears(within: 10))
        firstDay.tap()
        XCTAssertTrue(app.staticTexts["Mixed"].firstMatch.disappears(within: 10))
        for day in 1...7 {
            let row = element("goal.detail.day.\(day)")
            scrollTo(row, in: app.collectionViews.firstMatch)
        }

        let archive = element("goal.detail.archive")
        scrollTo(archive, in: app.collectionViews.firstMatch)
        archive.tap()
        XCTAssertTrue(element("goal.detail.unarchive").appears(within: 10), "Archive did not archive the Newborn diaper chart")
        back(from: "Newborn diaper chart")

        let archived = element("data.goals.archived")
        scrollTo(archived, towardTop: true)
        XCTAssertFalse(dataGoals.firstMatch.exists, "Data still lists the archived Newborn diaper chart")
        archived.tap()
        XCTAssertTrue(app.navigationBars["Archived Goals"].appears(within: 10), "Archived Goals did not open")
        let archivedChart = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'archivedGoals.goal.' AND label CONTAINS 'Newborn diaper chart'")).firstMatch
        XCTAssertTrue(archivedChart.appears(within: 10), "Archived Goals does not list the Newborn diaper chart")
        archivedChart.tap()
        XCTAssertTrue(app.navigationBars["Newborn diaper chart"].appears(within: 10))

        let delete = element("goal.detail.delete")
        scrollTo(delete, in: app.collectionViews.firstMatch)
        delete.tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Delete' AND NOT identifier BEGINSWITH 'goal.'")).firstMatch
        XCTAssertTrue(confirm.becomesHittable(within: 10), "Delete did not ask first")
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Newborn diaper chart"].disappears(within: 10), "Delete did not leave the Goal")
        XCTAssertTrue(app.staticTexts["No Archived Goals"].appears(within: 10), "Archived Goals still lists the deleted chart")
    }

    func testCustomGoalLivesOnDataOnly() {
        launch()
        openData()
        openNewGoal()
        let name = app.textFields["goal.editor.name"]
        scrollTo(name, in: app.collectionViews.firstMatch)
        XCTAssertEqual(name.placeholderValue, "Ex: Diaper changes")
        XCTAssertTrue(app.staticTexts["Type"].exists, "Custom Goal picker is not labeled Type")
        type("Diaper total", into: name)
        tap("goal.editor.save")
        XCTAssertTrue(app.navigationBars["New Goal"].disappears(within: 10), "New Goal did not close after Add")
        scrollTo(dataGoal(labeled: "Diaper total"), towardTop: true)

        tap("Home")
        XCTAssertTrue(app.otherElements["home.quickActions"].appears(within: 10))
        XCTAssertFalse(element("home.goalsCard").exists, "Home should not show a Goals card")
    }

    func testCustomBottleLimitsSurviveRelaunch() throws {
        launch(persist: true)
        openData()
        openNewGoal()
        let form = app.collectionViews.firstMatch
        scrollTo(element("goal.editor.subject"), in: form)
        choose("Bottle feeds", in: "Type")
        choose("Breast milk", in: "Contents")
        choose("Custom", in: "Schedule")
        choose("Total amount", in: "Measure by")
        scrollTo(element("goal.editor.comparison"), in: form)
        choose("At most", in: "Target")

        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: .now))
        scrollTo(element("goal.editor.customEnd"), in: form)
        try pickDate("goal.editor.customEnd", tomorrow)
        let secondDay = app.textFields["goal.editor.day.2"]
        scrollTo(secondDay, in: form)
        type("20", into: secondDay)
        let firstDay = app.textFields["goal.editor.day.1"]
        scrollTo(firstDay, towardTop: true, in: form)
        type("21", into: firstDay)
        type("24", into: firstDay)
        tap("goal.editor.save")
        XCTAssertTrue(app.navigationBars["New Goal"].disappears(within: 10))

        relaunch()
        openData()
        let goal = dataGoal(labeled: "Breast milk bottles")
        scrollTo(goal, towardTop: true)
        XCTAssertTrue(goal.label.contains("≤ 24 fl oz"), goal.label)
        goal.tap()
        let chart = element("goal.detail.chart")
        XCTAssertTrue(chart.becomesHittable(within: 10))
        let scheduled = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.4))
        let today = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.4))
        scheduled.tap()
        XCTAssertTrue(app.staticTexts["Scheduled"].appears(within: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '≤ 20 fl oz'")).firstMatch.appears(within: 10))
        scheduled.press(forDuration: 0.6, thenDragTo: today)
        XCTAssertTrue(app.staticTexts["Scheduled"].exists, "Scrubbing changed the selected Goal window")
        today.tap()
        XCTAssertTrue(app.staticTexts["Scheduled"].disappears(within: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '≤ 24 fl oz'")).firstMatch.appears(within: 10))
    }

    func testOvernightSettingsAndBabyBirthTime() {
        launch()
        openSettings()
        for id in ["settings.overnight.start", "settings.overnight.end"] {
            scrollTo(element(id))
        }

        let family = app.buttons["Family"].firstMatch
        scrollTo(family, towardTop: true)
        family.tap()
        editRobin()
        let hasBirthTime = app.switches["baby.hasBirthTime"]
        XCTAssertTrue(hasBirthTime.appears(within: 10), "Edit Baby has no Birth time")
        XCTAssertEqual(hasBirthTime.value as? String, "0", "Robin starts with a Birth time")
        XCTAssertFalse(element("baby.birthTime").exists, "The Birth time shows while it is off")
        hasBirthTime.switches.firstMatch.tap()
        eventually("Birth time did not turn on") { hasBirthTime.value as? String == "1" }
        XCTAssertTrue(element("baby.birthTime").appears(within: 10), "Turning on Birth time showed no time")
        save()

        editRobin()
        XCTAssertTrue(hasBirthTime.appears(within: 10))
        XCTAssertEqual(hasBirthTime.value as? String, "1", "Robin's Birth time did not save")
        XCTAssertTrue(element("baby.birthTime").exists, "Robin's saved Birth time does not show")
        cancel()
    }

    private var dataGoals: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'data.goal.'"))
    }

    private func dataGoal(labeled name: String) -> XCUIElement {
        dataGoals.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tapElement(_ id: String) {
        let target = element(id)
        XCTAssertTrue(target.becomesHittable(within: 10), "No \(id) to tap")
        target.tap()
    }

    private func openData() {
        tap("Data")
        XCTAssertTrue(app.staticTexts["Last 24 hours"].appears(within: 10), "Data did not open")
    }

    private func openNewGoal() {
        let add = app.buttons["data.goals.add"]
        scrollTo(add, towardTop: true)
        add.tap()
        XCTAssertTrue(app.navigationBars["New Goal"].appears(within: 10), "Add Goal did not open New Goal")
    }

    private func editRobin() {
        let robin = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Robin, '")).firstMatch
        scrollTo(robin, towardTop: true)
        robin.tap()
        XCTAssertTrue(app.navigationBars["Edit Baby"].appears(within: 10))
    }
}
