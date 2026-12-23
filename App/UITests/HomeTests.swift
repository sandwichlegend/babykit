import XCTest

final class HomeTests: BabylogUITestCase {
    func testEditQuickActions() {
        launch()
        tap("Edit")
        XCTAssertTrue(app.navigationBars["Quick actions"].appears(within: 10))
        let seeded = ["Breastfeed", "Pumping", "Bottle feed", "Diaper change", "Sleep", "Measurement", "Note"]
        eventually("The arrangement is \(editorOrder()), not \(seeded)") { self.editorOrder() == seeded }
        XCTAssertFalse(app.buttons["Reorder All actions"].exists, "All actions can be rearranged")
        let moved = ["Breastfeed", "Pumping", "Bottle feed", "Sleep", "Diaper change", "Measurement", "Note"]
        drag("Reorder Sleep", toTopOf: "Reorder Diaper change")
        eventually("The arrangement is \(editorOrder()), not \(moved)") { self.editorOrder() == moved }
        hideQuickAction("Measurement")
        tap("Tummy time")
        let arranged = ["Breastfeed", "Pumping", "Bottle feed", "Sleep", "Diaper change", "Note", "Tummy time"]
        eventually("The arrangement is \(editorOrder()), not \(arranged)") { self.editorOrder() == arranged }
        tap("Done")

        XCTAssertTrue(button("Measurement").disappears(within: 10), "The hidden Measurement tile is still on Home")
        XCTAssertEqual(tileOrder(), arranged + ["All actions"])
    }

    func testAllActionsOpensHiddenKind() {
        launch()
        tap("Edit")
        hideQuickAction("Pumping")
        tap("Done")
        XCTAssertTrue(button("Pumping").disappears(within: 10))

        tap("All actions")
        for item in ["Breastfeed", "Bottle feed", "Diaper change", "Sleep", "Pumping", "Measurement", "Note", "Tummy time", "Probiotic", "Vitamin D", "New Medication"] {
            XCTAssertTrue(button(item).appears(within: 5), "All actions does not list \(item)")
        }
        tap("Pumping")
        XCTAssertTrue(app.navigationBars["Pumping"].appears(within: 10))
        XCTAssertTrue(button("Start").appears(within: 10), "Pumping did not open on its timer")
        XCTAssertTrue(button("Both").exists, "Pumping offers no Both Side")
    }

    func testLoggingStyle() {
        launch()
        openSettings("Actions")
        choose("Moment", in: "Breastfeed")
        XCTAssertTrue(app.buttons["Breastfeed, Moment"].appears(within: 10))
        app.navigationBars["Actions"].buttons["Settings"].tap()
        closeSettings()

        openNew("Breastfeed")
        XCTAssertEqual(skipTimerToggle.value as? String, "On", "Breastfeed does not open as a Moment")
        discard()

        openNew("Pumping")
        XCTAssertTrue(button("Both").isSelected, "Pumping does not open on Both")
        discard()

        let feeds = Tally(summaryText("breastfeed"), unit: "min").count
        let minutes = Tally.minutes(in: summaryText("breastfeed"))
        button("Breastfeed").press(forDuration: 1.2)
        eventually("A long-press did not log a Breastfeed") { Tally(self.summaryText("breastfeed"), unit: "min").count == feeds + 1 }
        XCTAssertEqual(Tally.minutes(in: summaryText("breastfeed")), minutes)
        XCTAssertFalse(timerCard("breastfeed").exists, "A long-press started a Breastfeed timer")
        XCTAssertFalse(rows().firstMatch.label.contains(" min"), rows().firstMatch.label)

        button("Pumping").press(forDuration: 1.2)
        XCTAssertTrue(button("Pause").appears(within: 10), "A long-press did not start Pumping")
        XCTAssertTrue(button("Both").isSelected, "A long-press did not start Pumping on Both")
        done()
        XCTAssertTrue(timerCard("pumping").staticTexts["Both"].appears(within: 10))
    }

    private func hideQuickAction(_ name: String) {
        let row = app.cells.containing(NSPredicate(format: "label == %@", "Reorder \(name)")).firstMatch
        XCTAssertTrue(row.appears(within: 10), "No \(name) row to hide")
        let remove = row.images["remove"].firstMatch
        XCTAssertTrue(waitForSettledFrame(remove), "The \(name) row's remove control never settled on screen")
        remove.tap()
        tap("Hide")
        XCTAssertTrue(app.buttons["Reorder \(name)"].disappears(within: 10))
    }

    private func drag(_ handle: String, toTopOf target: String) {
        let from = app.buttons[handle]
        let to = app.buttons[target]
        let bounds = app.frame
        var start = CGRect.null
        var end = CGRect.null
        let settled = poll(10) {
            let nextStart = from.snapshotIfPossible()?.frame ?? .null
            let nextEnd = to.snapshotIfPossible()?.frame ?? .null
            defer {
                start = nextStart
                end = nextEnd
            }
            return !nextStart.isEmpty && !nextEnd.isEmpty
                && bounds.contains(nextStart) && bounds.contains(nextEnd)
                && nextStart.isClose(to: start) && nextEnd.isClose(to: end)
        }
        guard settled else {
            XCTFail("Reorder handles did not settle: \(handle) \(start), \(target) \(end)")
            return
        }
        let screen = app.coordinate(withNormalizedOffset: .zero)
        screen.withOffset(CGVector(dx: start.midX, dy: start.midY)).press(
            forDuration: 0.5,
            thenDragTo: screen.withOffset(CGVector(dx: end.midX, dy: end.minY)),
            withVelocity: .slow,
            thenHoldForDuration: 0.5
        )
    }

    private func editorOrder() -> [String] {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder '")).allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map { String($0.label.dropFirst("Reorder ".count)) }
    }

    private func tileOrder() -> [String] {
        let grid = app.otherElements["home.quickActions"]
        XCTAssertTrue(grid.appears(within: 10))
        let tiles = grid.buttons.allElementsBoundByIndex.filter { $0.frame.height > 40 && !$0.label.isEmpty }
        return tiles.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }.map(\.label)
    }
}
