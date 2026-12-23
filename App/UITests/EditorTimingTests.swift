import XCTest

final class EditorTimingTests: BabylogUITestCase {
    func testTimePillShowsSuggestionsUntilTimeIsPicked() {
        launch()

        openNew("Sleep")
        segment("Earlier")
        let earlierStart = pill("editor.start")
        XCTAssertTrue(earlierStart.becomesHittable(within: 10))
        earlierStart.tap()
        XCTAssertTrue(button("30 min ago").appears(within: 10), "Tapping an unpicked Earlier start did not open suggested times")
        XCTAssertFalse(app.pickerWheels.firstMatch.exists, "Tapping an unpicked Earlier start opened the wheels instead of suggested times")
        tap("30 min ago")
        XCTAssertTrue(earlierStart.becomesHittable(within: 10))
        earlierStart.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.appears(within: 10), "Tapping a picked Earlier start did not open the wheels directly")
        XCTAssertFalse(button("30 min ago").exists, "Tapping a picked Earlier start still showed suggested times")
        closeWheels()
        discard(confirming: true)

        openNew("Diaper change")
        let newTime = pill("editor.time")
        XCTAssertTrue(newTime.becomesHittable(within: 10))
        XCTAssertEqual(newTime.label, "Now")
        newTime.tap()
        XCTAssertTrue(button("15 min ago").appears(within: 10), "Tapping Now did not open suggested times")
        XCTAssertFalse(app.pickerWheels.firstMatch.exists, "Tapping Now opened the wheels instead of suggested times")
        tap("15 min ago")

        eventually("Picking 15 min ago did not replace Now") { newTime.label != "Now" }
        newTime.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.appears(within: 10), "Tapping a picked time did not open the wheels directly")
        XCTAssertFalse(button("15 min ago").exists, "Tapping a picked time still showed suggested times")
        closeWheels()
        discard(confirming: true)

        openNew("Breastfeed")
        let liveStart = pill("editor.start")
        XCTAssertTrue(liveStart.becomesHittable(within: 10))
        liveStart.tap()
        XCTAssertTrue(button("10 min ago").appears(within: 10), "Tapping Breastfeed Started did not open suggested times")
        XCTAssertTrue(button("5 min ago").exists, "Suggested times did not include 5 min ago")
        XCTAssertFalse(button("1 hour ago").exists, "Suggested times still included 1 hour ago")
        tap("10 min ago")
        eventually("Picking 10 min ago did not replace Now") { liveStart.label != "Now" }
        segment("Earlier")
        segment("Now")
        XCTAssertTrue(liveStart.becomesHittable(within: 10))
        liveStart.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.appears(within: 10), "Picked Breastfeed Started did not open wheels after Now -> Earlier -> Now")
        XCTAssertFalse(button("Pick a time…").exists, "Picked Breastfeed Started showed suggested times after mode switch")
        closeWheels()
        discard(confirming: true)

        openNew("Bottle feed")
        let toggle = app.switches["Start and end times"]
        XCTAssertTrue(toggle.becomesHittable(within: 10))
        toggle.tap()
        let bottleStart = pill("editor.start")
        XCTAssertTrue(bottleStart.becomesHittable(within: 10))
        bottleStart.tap()
        tap("30 min ago")
        toggle.tap()
        let bottleTime = pill("editor.time")
        XCTAssertTrue(bottleTime.becomesHittable(within: 10))
        bottleTime.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.appears(within: 10), "Picked Bottle Time did not open wheels after toggling Start and end times off")
        XCTAssertFalse(button("Pick a time…").exists, "Picked Bottle Time showed suggested times after toggling Start and end times off")
        closeWheels()
        discard(confirming: true)

        let (diaper, _) = findRow("label BEGINSWITH 'Diaper change, '")
        diaper.tap()
        let existingTime = pill("editor.time")
        XCTAssertTrue(existingTime.becomesHittable(within: 10))
        existingTime.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.appears(within: 10), "Tapping an existing Entry's time did not open the wheels directly")
        XCTAssertFalse(button("Pick a time…").exists, "Tapping an existing Entry's time showed suggested times")
        closeWheels()
        discard()
    }

    func testPickedTimesAreSaved() {
        launch()
        openNew("Sleep")
        segment("Earlier")
        // Start a minute before this hour and move it into this hour, so the hour wheel passes now on the way.
        // Start keeps the length, so a start this late ends now: the entry shrinks by the minutes Start moved.
        let hour = Calendar.current.component(.hour, from: .now) * 60
        let start = hour - 1
        let later = hour + Calendar.current.component(.minute, from: .now) / 2
        setTime("editor.start", to: today(at: start))
        let length = lengthMinutes()
        setTime("editor.start", to: today(at: later))
        XCTAssertEqual(minuteOfDay(time(in: "editor.start")), later, "Start snapped back")
        XCTAssertEqual(lengthMinutes(), length - (later - start), accuracy: 1, "Length did not shrink to end now")
        done()
        assertNoFutureAlert()
        let moved = sleepRow(startingAt: later)
        XCTAssertEqual(Tally.minutes(in: moved), length - (later - start), accuracy: 1, moved)

        openNew("Sleep")
        segment("Earlier")
        let earlier = minuteOfDay(time(in: "editor.start"))
        let earlierLength = lengthMinutes()
        let end = minuteOfDay(time(in: "editor.end"))
        XCTAssertEqual(end, earlier + earlierLength, accuracy: 1)
        setTime("editor.end", to: today(at: end - 10))
        XCTAssertEqual(minuteOfDay(time(in: "editor.end")), end - 10, "End snapped back")
        done()
        assertNoFutureAlert()
        XCTAssertEqual(Tally.minutes(in: sleepRow(startingAt: earlier)), earlierLength - 10, accuracy: 1)

        openNew("Breastfeed")
        skipTimer()
        let now = minuteOfDay(time(in: "editor.time"))
        setTime("editor.time", to: today(at: now - 10))
        XCTAssertEqual(minuteOfDay(time(in: "editor.time")), now - 10, "Time snapped back")
        done()
        assertNoFutureAlert()
        XCTAssertFalse(shownRow("label BEGINSWITH 'Breastfeed, ' AND label ENDSWITH %@", clock(now - 10)).isEmpty)

        openNew("Sleep")
        let timerStart = minuteOfDay(time(in: "editor.start"))
        setTime("editor.start", to: today(at: timerStart - 10))
        XCTAssertEqual(minuteOfDay(time(in: "editor.start")), timerStart - 10, "Start snapped back")
        tap("Start sleep")
        XCTAssertTrue(button("Wake up").appears(within: 10), "Start sleep did not start the timer")
        assertNoFutureAlert()
        done()
        let card = timerCard("sleep")
        XCTAssertTrue(card.appears(within: 10))
        assertCounts(card, fromMinute: timerStart - 10)
    }

    func testTimedKindsOpenOnTheirTimer() {
        launch()
        openNew("Breastfeed")
        assertOpensOnTimer("Breastfeed", skippable: true)
        XCTAssertTrue(button("Play Left").exists, "Breastfeed shows no big Side buttons")
        XCTAssertTrue(button("Play Right").exists, "Breastfeed shows no big Side buttons")
        discard()

        openNew("Pumping")
        assertOpensOnTimer("Pumping", skippable: true)
        for side in ["Left", "Both", "Right"] {
            XCTAssertTrue(button(side).exists, "Pumping offers no \(side) Side")
        }
        XCTAssertTrue(button("Both").isSelected, "Pumping does not default to Both")
        XCTAssertTrue(button("Start").exists, "Pumping shows no Start button")
        tap("Right")
        XCTAssertTrue(button("Right").isSelected, "Pumping did not select Right")
        skipTimer()
        XCTAssertEqual(pickedSides(), ["Right"], "Skip timer did not keep the picked Pumping Side")
        skipTimerToggle.tap()
        eventually("Skip timer did not turn off") { self.skipTimerToggle.value as? String == "Off" }
        XCTAssertTrue(button("Right").isSelected, "Returning to the Pumping timer did not keep Right")
        discard(confirming: true)

        openNew("Sleep")
        assertOpensOnTimer("Sleep", skippable: false)
        XCTAssertTrue(button("Start sleep").exists)
        discard()

        tap("All actions")
        tap("Tummy time")
        XCTAssertTrue(app.navigationBars["Tummy time"].appears(within: 10))
        assertOpensOnTimer("Tummy time", skippable: true)
        XCTAssertTrue(button("Start").exists)
        discard()

        for kind in ["Bottle feed", "Diaper change"] {
            openNew(kind)
            XCTAssertFalse(app.segmentedControls.buttons["Now"].exists, "\(kind) offers a timer")
            discard()
        }
    }

    private func sleepRow(startingAt minute: Int) -> String {
        shownRow("(label BEGINSWITH 'Nap, ' OR label BEGINSWITH 'Night sleep, ') AND label ENDSWITH %@", clock(minute))
    }

    private func assertOpensOnTimer(_ kind: String, skippable: Bool) {
        let now = app.segmentedControls.buttons["Now"]
        XCTAssertTrue(now.appears(within: 10), "\(kind) offers no Now")
        XCTAssertTrue(now.isSelected, "\(kind) does not open on Now")
        if skippable {
            XCTAssertEqual(skipTimerToggle.value as? String, "Off", "\(kind) opens on Skip timer")
        } else {
            XCTAssertFalse(skipTimerToggle.exists, "\(kind) offers Skip timer")
        }
    }

    private func assertNoFutureAlert() {
        XCTAssertFalse(app.alerts.staticTexts["Times can't be in the future."].exists, "The editor raised Times can't be in the future.")
    }
}
