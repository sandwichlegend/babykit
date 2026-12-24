import XCTest

final class TimerTests: BabylogUITestCase {
    func testShortReverseScrollRevealsTimerBar() {
        launch(.running)
        tap("Data")
        let pause = timerBarButton("pause.breastfeed")
        XCTAssertTrue(pause.becomesHittable(within: 10))
        let expandedY = pause.frame.midY
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        let end = start.withOffset(CGVector(dx: 0, dy: -360))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.2)
        eventually("Timer did not fold beside Data") { pause.frame.midY > expandedY + 30 }

        end.press(forDuration: 0.05, thenDragTo: end.withOffset(CGVector(dx: 0, dy: 30)), withVelocity: .slow, thenHoldForDuration: 0.3)
        eventually("Timer stayed folded after a short scroll back") { abs(pause.frame.midY - expandedY) < 5 }
        XCTAssertTrue(pause.isHittable)

        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.2)
        eventually("Timer did not fold again on the next swipe") { pause.frame.midY > expandedY + 30 }
        tap("Show tabs")
        XCTAssertTrue(button("Growth").becomesHittable(within: 5))
    }

    func testTimerBarDragRoundTrip() {
        launch(.running)
        let card = timerCard("breastfeed")
        XCTAssertTrue(card.appears(within: 10))
        let center = CGVector(dx: 0.5, dy: 0.5)
        let start = card.coordinate(withNormalizedOffset: center)
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -350)))
        XCTAssertTrue(button("Pause Left").becomesHittable(within: 10), "Pulling up did not open the running feed")

        let header = app.navigationBars["Breastfeed"].coordinate(withNormalizedOffset: center)
        for title in ["Done", "Discard"] {
            let button = app.navigationBars.buttons[title].coordinate(withNormalizedOffset: center)
            button.press(forDuration: 0.05, thenDragTo: button.withOffset(CGVector(dx: 0, dy: 70)), withVelocity: .slow, thenHoldForDuration: 0.3)
            XCTAssertTrue(app.navigationBars["Breastfeed"].exists, "A short pull must not activate \(title)")
        }
        tap("Play Right")
        XCTAssertTrue(button("Pause Right").appears(within: 10), "A short pull should leave the editor usable")

        header.press(forDuration: 0.05, thenDragTo: header.withOffset(CGVector(dx: 0, dy: 350)))
        XCTAssertTrue(card.staticTexts["Right Side"].appears(within: 10), "Pulling down did not restore the running feed")
        XCTAssertTrue(timerBarButton("pause.breastfeed").isHittable)
    }

    func testBreastfeedTimerLifecycle() {
        launch()
        openNew("Breastfeed")
        tap("Play Left")
        XCTAssertTrue(button("Pause Left").appears(within: 10))
        XCTAssertFalse(button("End Feed").exists)
        tap("Play Right")
        XCTAssertTrue(button("Pause Right").appears(within: 10))
        eventually("The Right Side never counts up") { self.button("Pause Right").staticTexts.allElementsBoundByIndex.contains { $0.label.hasPrefix("0:0") && $0.label != "0:00" } }
        done()

        let card = timerCard("breastfeed")
        XCTAssertTrue(card.appears(within: 10))
        XCTAssertTrue(card.staticTexts["Right Side"].appears(within: 10), "The Timer bar does not track the Right Side")
        XCTAssertTrue(timerBarButton("pause.breastfeed").exists)
        XCTAssertFalse(timerBarButton("end.breastfeed").exists)

        timerBarButton("edit.breastfeed").tap()
        tap("Pause Right")
        XCTAssertTrue(button("Continue on Left").appears(within: 10), "Pausing did not complete the feed")
        XCTAssertTrue(app.staticTexts["Tap a side to continue. The break won’t count."].exists)
        XCTAssertFalse(button("End Feed").exists)
        done()

        XCTAssertTrue(card.appears(within: 10), "Stopped Breastfeed did not stay on the Timer bar")
        XCTAssertTrue(card.staticTexts["Paused on Right"].appears(within: 10))
        XCTAssertTrue(timerBarButton("play.left").exists)
        XCTAssertTrue(timerBarButton("play.right").exists)
        XCTAssertFalse(timerBarButton("pause.breastfeed").exists)

        timerBarButton("play.right").tap()
        XCTAssertTrue(card.staticTexts["Right Side"].appears(within: 10), "Tapping Play Right did not continue the feed")
        XCTAssertTrue(timerBarButton("pause.breastfeed").appears(within: 10))

        timerBarButton("pause.breastfeed").tap()
        XCTAssertTrue(card.staticTexts["Paused on Right"].appears(within: 10))
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 2.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(card.disappears(within: 10), "Swiping down did not dismiss the stopped card")

        let feed = rows().firstMatch
        eventually("The newest row is not the paused feed on both Sides") { feed.label.hasPrefix("Breastfeed, L ") && feed.label.contains(" · R ") }

        feed.tap()
        assertSides("Left", "Right", "Right")
        assertSidesInOrder()
    }

    func testContinueLastFeedOrNewFeed() {
        launch()
        let feeds = Tally(summaryText("breastfeed"), unit: "min").count + 1
        openNew("Breastfeed")
        tap("Play Left")
        tap("Pause Left")
        XCTAssertTrue(button("Continue on Left").appears(within: 10), "Pause Left did not complete the feed")
        done()
        eventually("Pausing a feed did not add it to today's summary") { Tally(self.summaryText("breastfeed"), unit: "min").count == feeds }

        let card = timerCard("breastfeed")
        XCTAssertTrue(card.appears(within: 10))
        card.swipeLeft()
        XCTAssertTrue(card.disappears(within: 10), "Swiping left did not dismiss the stopped card")

        let tile = button("Breastfeed")
        tile.tap()
        let dialog = app.sheets["Continue the last feed?"]
        XCTAssertTrue(dialog.appears(within: 10))
        XCTAssertTrue(dialog.buttons["Continue Last Feed"].exists)
        XCTAssertTrue(dialog.buttons["New Feed"].exists)
        XCTAssertTrue(dialog.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'It ended at '")).firstMatch.exists)
        XCTAssertTrue(tile.frame.insetBy(dx: -40, dy: -40).intersects(dialog.frame), "The Continue prompt is not anchored to the Breastfeed tile: \(dialog.frame) vs \(tile.frame)")
        dialog.buttons["Continue Last Feed"].tap()

        tap("Continue on Right")
        XCTAssertTrue(button("Pause Right").appears(within: 10))
        done()
        XCTAssertEqual(Tally(summaryText("breastfeed"), unit: "min").count, feeds, "Continuing dropped or double-counted the feed in today's summary")

        timerBarButton("pause.breastfeed").tap()
        XCTAssertTrue(card.staticTexts["Paused on Right"].appears(within: 10))
        let feed = rows().firstMatch
        let continued = NSPredicate(format: "SELF MATCHES 'Breastfeed, L [0-9]+ min · R [0-9]+ min,.*'")
        eventually("The newest row is not the continued feed on both Sides") { continued.evaluate(with: feed.label) }
        XCTAssertEqual(Tally(summaryText("breastfeed"), unit: "min").count, feeds, "Continue Last Feed created a new Entry")
        feed.tap()
        assertSides("Left", "Right")
        discard()

        tile.tap()
        XCTAssertTrue(dialog.appears(within: 10))
        dialog.buttons["New Feed"].tap()
        XCTAssertTrue(app.navigationBars["Breastfeed"].appears(within: 10))
        XCTAssertTrue(app.segmentedControls.buttons["Now"].isSelected, "New Feed does not open on Now")
        tap("Play Left")
        tap("Pause Left")
        XCTAssertTrue(button("Continue on Left").appears(within: 10), "Pause Left did not complete the new feed")
        done()
        eventually("New Feed did not add a feed") { Tally(self.summaryText("breastfeed"), unit: "min").count == feeds + 1 }
    }

    func testPumpingOnBoth() {
        launch()
        let before = Tally(summaryText("pumping"), unit: "fl oz")
        openNew("Pumping")
        tap("Both")
        tap("Start")
        XCTAssertTrue(button("Pause").appears(within: 10), "Start did not start Pumping")
        XCTAssertFalse(button("End Pumping").exists)
        XCTAssertTrue(button("Both").isSelected, "Pumping did not start on Both")
        tap("Both")
        XCTAssertTrue(button("Pause").exists, "Tapping the picked Side paused Pumping")
        done()

        let card = timerCard("pumping")
        XCTAssertTrue(card.appears(within: 10))
        XCTAssertTrue(card.staticTexts["Both"].appears(within: 10))
        XCTAssertTrue(timerBarButton("pause.pumping").exists)
        XCTAssertFalse(timerBarButton("end.pumping").exists)

        timerBarButton("edit.pumping").tap()
        tap("Pause")
        XCTAssertTrue(button("Continue on Both").appears(within: 10), "Pause did not complete Pumping")
        let amount = field("amount")
        XCTAssertTrue(waitForSettledFrame(amount), "The Amount field did not settle after Pause")
        type("3.5", into: amount)
        done()

        XCTAssertTrue(card.appears(within: 10), "Stopped Pumping did not stay on the Timer bar")
        XCTAssertTrue(card.staticTexts["Paused"].appears(within: 10))
        XCTAssertTrue(timerBarButton("play.both").exists)
        XCTAssertFalse(timerBarButton("pause.pumping").exists)
        card.swipeRight()
        XCTAssertTrue(card.disappears(within: 10), "Swiping right did not dismiss the stopped Pumping card")
        XCTAssertFalse(app.navigationBars["Pumping"].exists, "Swiping right opened the Pumping editor")

        let session = rows().firstMatch
        eventually("The newest row is not the 3.5 fl oz Pumping on Both") { session.label.hasPrefix("Pumping, Both ") && session.label.contains("3.5 fl oz") }
        eventually("Today's Pumping summary did not add one 3.5 fl oz session to \(before)") {
            let after = Tally(self.summaryText("pumping"), unit: "fl oz")
            return after.count == before.count + 1 && abs(after.amount - before.amount - 3.5) < 0.011
        }
    }

    func testSleepTimer() {
        launch()
        let before = Tally(summaryText("sleep"), unit: "hr").count
        let homeX = button("Home").frame.midX
        openNew("Sleep")
        tap("Crib")
        let tapped = Date.now
        tap("Start sleep")
        XCTAssertTrue(button("Wake up").appears(within: 10), "Start sleep did not start the timer")
        let started = [tapped, Date.now].map { clock(Calendar.current.component(.hour, from: $0) * 60 + Calendar.current.component(.minute, from: $0)) }
        done()

        let card = timerCard("sleep")
        XCTAssertTrue(card.appears(within: 10))
        XCTAssertTrue(card.staticTexts["Crib"].appears(within: 10))
        XCTAssertEqual(button("Home").frame.midX, homeX, accuracy: 1, "Starting Sleep moved the tabs")
        timerBarButton("open.sleep").tap()
        tap("Contact")
        done()
        XCTAssertTrue(card.staticTexts["Contact"].appears(within: 10))
        timerBarButton("end.sleep").tap()

        XCTAssertTrue(card.disappears(within: 10))
        XCTAssertTrue(row("label CONTAINS 'Contact' AND (label ENDSWITH %@ OR label ENDSWITH %@)", started[0], started[1]).appears(within: 10),
                      "No Sleep row with Contact starting between \(started[0]) and \(started[1])")
        eventually("Ending the Sleep did not add it to today's summary") { Tally(self.summaryText("sleep"), unit: "hr").count == before + 1 }
    }

    func testTimerLimitStaysRunningPastLimit() {
        launch()
        openSettings("Each Side, 45 min")
        tap("15 min")
        XCTAssertTrue(button("Each Side, 15 min").appears(within: 10))
        closeSettings()

        openNew("Breastfeed")
        tap("Play Left")
        XCTAssertTrue(button("Pause Left").appears(within: 10))
        let start = minuteOfDay(time(in: "editor.start")) - 20
        setTime("editor.start", to: today(at: start))
        done()
        XCTAssertFalse(app.alerts.firstMatch.exists, "Saving a Side past its limit raised \(app.alerts.firstMatch.label)")

        let card = timerCard("breastfeed")
        XCTAssertTrue(card.appears(within: 10))
        XCTAssertTrue(card.staticTexts["Left Side"].appears(within: 10))
        assertCounts(card, fromMinute: start)

        openSettings()
        scrollTo(button("Each Side, 15 min"))
    }

    func testTimerBarStacksTwoTimers() {
        launch()
        openNew("Sleep")
        tap("Start sleep")
        XCTAssertTrue(button("Wake up").appears(within: 10), "Start sleep did not start the timer")
        done()
        let sleep = timerCard("sleep")
        XCTAssertTrue(sleep.appears(within: 10))
        openNew("Breastfeed")
        tap("Play Left")
        XCTAssertTrue(button("Pause Left").appears(within: 10))
        done()

        let feed = timerCard("breastfeed")
        XCTAssertTrue(feed.appears(within: 10), "The newest timer is not on top of the Timer bar")
        XCTAssertTrue(sleep.disappears(within: 10), "The collapsed Timer bar shows more than its top timer")

        timerBarButton("edit.breastfeed").tap()
        XCTAssertTrue(button("Pause Left").appears(within: 10), "The Kind icon did not open the top timer's editor")
        done()
        XCTAssertFalse(sleep.exists, "Opening the top timer's editor expanded the Timer bar")

        timerBarButton("expand").tap()
        XCTAssertTrue(sleep.appears(within: 10), "The Timer bar did not expand to both timers")
        XCTAssertTrue(feed.exists)

        let row = timerBarButton("open.sleep")
        let start = sleep.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -60)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(row.becomesHittable(within: 5), "Cancelling a short pull should leave the Sleep row in the expanded stack")
        row.tap()
        XCTAssertTrue(button("Wake up").appears(within: 10), "A row did not open its timer's editor")
        done()
        XCTAssertTrue(feed.appears(within: 10))
        XCTAssertFalse(sleep.exists, "Opening a row's editor left the Timer bar expanded")

        timerBarButton("expand").tap()
        XCTAssertTrue(sleep.appears(within: 10))
        timerBarButton("pause.breastfeed").tap()
        XCTAssertTrue(feed.staticTexts["Paused on Left"].appears(within: 10), "Paused Breastfeed did not stay in the expanded stack")
        XCTAssertTrue(sleep.frame.minY < feed.frame.minY, "Running Sleep did not stack above paused Breastfeed")

        timerBarButton("scrim").tap()
        XCTAssertTrue(sleep.appears(within: 10))
        XCTAssertTrue(feed.disappears(within: 10))
        sleep.swipeLeft()
        XCTAssertTrue(sleep.exists, "Swiping left dismissed a collapsed stack")
        XCTAssertTrue(timerBarButton("expand").exists, "Swiping left changed a collapsed stack")
        sleep.swipeRight()
        XCTAssertTrue(sleep.exists, "Swiping right dismissed a collapsed stack")
        XCTAssertTrue(timerBarButton("expand").exists, "Swiping right changed a collapsed stack")

        timerBarButton("expand").tap()
        XCTAssertTrue(feed.appears(within: 10))
        sleep.swipeLeft()
        XCTAssertTrue(sleep.exists, "Swiping left dismissed a running card")
        sleep.swipeRight()
        XCTAssertTrue(sleep.exists, "Swiping right dismissed a running card")
        feed.swipeLeft()
        XCTAssertTrue(feed.disappears(within: 10), "Swiping left did not dismiss the stopped row")
        XCTAssertTrue(timerBarButton("open.sleep").appears(within: 10), "The Timer bar did not collapse to the timer left running")
        XCTAssertTrue(timerBarButton("scrim").disappears(within: 10))
    }

    /// A running timer's start reaches the store, and so its Live Activity, as soon as it's picked, not on Done.
    func testRunningStartSavesWhenPicked() {
        launch()
        openNew("Breastfeed")
        tap("Play Left")
        XCTAssertTrue(button("Pause Left").appears(within: 10))
        done()
        let card = timerCard("breastfeed")
        XCTAssertTrue(card.appears(within: 10))

        timerBarButton("edit.breastfeed").tap()
        XCTAssertTrue(button("Pause Left").appears(within: 10))
        let start = minuteOfDay(time(in: "editor.start")) - 20
        setTime("editor.start", to: today(at: start))
        discard()
        XCTAssertTrue(card.appears(within: 10))
        assertCounts(card, fromMinute: start)
    }

    /// Moving Side 2's start before Side 1's overlaps them until Side 1 moves too, so that step stays a draft.
    func testBackdatingSidesOneAtATimeKeepsEditorOpen() {
        launch()
        openNew("Breastfeed")
        tap("Play Left")
        XCTAssertTrue(button("Pause Left").appears(within: 10))
        tap("Play Right")
        XCTAssertTrue(button("Pause Right").appears(within: 10))
        done()
        let card = timerCard("breastfeed")
        XCTAssertTrue(card.appears(within: 10))

        timerBarButton("edit.breastfeed").tap()
        XCTAssertTrue(button("Pause Right").appears(within: 10))
        let second = pill("editor.start", at: 1)
        XCTAssertTrue(second.becomesHittable(within: 10))
        second.tap()
        tap("10 min ago")
        let alert = app.alerts.firstMatch
        XCTAssertFalse(alert.appears(within: 3), "Moving Side 2 alone raised \(alert.label)")
        XCTAssertTrue(app.navigationBars.buttons["Done"].exists, "Moving Side 2 alone closed the editor")

        let first = pill("editor.start", at: 0)
        XCTAssertTrue(first.becomesHittable(within: 10))
        first.tap()
        tap("15 min ago")
        done()
        XCTAssertFalse(alert.appears(within: 3), "Saving both Sides raised \(alert.label)")
        XCTAssertTrue(card.appears(within: 10))
    }

    func testClosingTimeWheelsKeepsFeedRunning() {
        launch()
        openNew("Breastfeed")
        tap("Play Left")
        let pauseLeft = button("Pause Left")
        XCTAssertTrue(pauseLeft.appears(within: 10))
        XCTAssertFalse(button("End Feed").exists)
        let start = pill("editor.start")
        XCTAssertTrue(start.becomesHittable(within: 10))
        start.tap()
        tap("Pick a time…")
        XCTAssertTrue(app.pickerWheels.firstMatch.appears(within: 10))
        closeWheels()
        XCTAssertFalse(pauseLeft.disappears(within: 3), "Closing the time wheels ended the feed")
        XCTAssertTrue(pauseLeft.exists, "Closing the time wheels ended the feed")
    }

    /// The Sides of an ended Breastfeed, in order.
    private func assertSides(_ sides: String...) {
        let first = app.buttons["Side 1"]
        XCTAssertTrue(first.appears(within: 10), "The feed shows no Sides")
        let shown = (1...sides.count).map { app.buttons["Side \($0)"].value as? String ?? "" }
        XCTAssertEqual(shown, sides)
    }

    private func assertSidesInOrder() {
        let count = app.buttons.matching(identifier: "editor.start").count
        XCTAssertGreaterThanOrEqual(count, 2)
        let starts = (0..<count).map { minuteOfDay(time(in: "editor.start", at: $0)) }
        XCTAssertEqual(starts, starts.sorted(), "Sides are out of order")
        done()
        XCTAssertFalse(app.alerts.firstMatch.exists, "Saving the ended feed raised \(app.alerts.firstMatch.label)")
    }
}
