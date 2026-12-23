import XCTest

final class AppearanceTests: BabylogUITestCase {
    func testOutfitAndFullPrintSurviveRelaunch() {
        launch(persist: true)
        openSettings("Appearance")
        for (name, fabric) in [("Duck pond", "Pointelle"), ("Raincloud", "Muslin"), ("Berry patch", "Quilt"), ("Tulips", "Muslin")] {
            let outfit = button(name)
            scrollTo(outfit)
            XCTAssertEqual(outfit.value as? String, fabric)
        }
        tap("Berry patch")
        scrollTo(button("Full Print"))
        tap("Full Print")
        let animations = app.switches["appearance.animateOutfits"]
        scrollTo(animations)
        XCTAssertEqual(animations.value as? String, "1")
        animations.switches.firstMatch.tap()
        eventually("Outfit animations stayed on") { animations.value as? String == "0" }
        XCTAssertFalse(button("Glass").exists)
        XCTAssertFalse(button("Fleece").exists)
        XCTAssertFalse(button("Sherpa").exists)
        scrollTo(button("Clear"))
        tap("Clear")

        relaunch()
        openSettings("Appearance")
        scrollTo(button("Berry patch"))
        XCTAssertTrue(button("Berry patch").isSelected)
        scrollTo(button("Full Print"))
        XCTAssertTrue(button("Full Print").isSelected)
        scrollTo(animations)
        XCTAssertEqual(animations.value as? String, "0")
        scrollTo(button("Clear"))
        XCTAssertTrue(button("Clear").isSelected)
    }

    func testStandardModeAndLightingSurviveRelaunch() {
        launch(persist: true)
        openSettings("Appearance")
        let style = app.segmentedControls["appearance.style"]
        let dark = app.buttons["appearance.lighting.Night"]
        scrollTo(button("Outline"))
        tap("Outline")
        scrollTo(button("Raincloud"))
        XCTAssertTrue(button("Duck pond").isSelected)
        tap("Raincloud")
        scrollTo(style, towardTop: true)
        XCTAssertTrue(style.buttons["Outfits"].isSelected)
        XCTAssertEqual(style.buttons.element(boundBy: 0).label, "Standard")
        style.buttons["Standard"].tap()
        XCTAssertTrue(button("Raincloud").disappears(within: 10))
        XCTAssertFalse(button("Full Print").exists)
        scrollTo(dark)
        dark.tap()
        XCTAssertTrue(dark.isSelected)

        app.navigationBars["Appearance"].buttons["Settings"].tap()
        let appearance = app.buttons["Appearance"].firstMatch
        XCTAssertTrue(appearance.appears(within: 10))
        XCTAssertEqual(appearance.value as? String, "Standard")
        XCTAssertFalse(button("Change").exists)
        closeSettings()

        relaunch()
        openSettings("Appearance")
        scrollTo(button("Outline"))
        XCTAssertTrue(button("Outline").isSelected)
        scrollTo(style)
        XCTAssertTrue(style.buttons["Standard"].isSelected)
        scrollTo(dark)
        XCTAssertTrue(dark.isSelected)
        scrollTo(style, towardTop: true)
        style.buttons["Outfits"].tap()
        scrollTo(button("Raincloud"))
        XCTAssertTrue(button("Raincloud").isSelected)
    }

    func testLogListStyles() {
        launch()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now)!.dayKey
        for style in ["Comfortable", "Compact"] {
            openSettings("Appearance")
            XCTAssertTrue(app.navigationBars["Appearance"].appears(within: 10))
            let choice = app.segmentedControls.buttons[style]
            scrollTo(choice)
            XCTAssertTrue(choice.appears(within: 10), "Appearance offers no \(style)")
            choice.tap()
            app.navigationBars["Appearance"].buttons["Settings"].tap()
            closeSettings()

            let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home.entry.'")).firstMatch
            XCTAssertTrue(first.appears(within: 10))
            let seen = scrollThroughLog(until: yesterday)
            XCTAssertTrue(seen.rows.contains(yesterday), "\(style) never showed Entries for \(yesterday)")
            XCTAssertTrue(seen.summaries.contains(yesterday), "\(style) never showed the summary for \(yesterday)")
            if !isShown(first) { scrollTo(first) }
            let bounds = visibleBounds(for: first)
            let visible = entryRows(in: app.collectionViews.firstMatch.snapshotIfPossible()).filter { bounds.contains($0.frame) }
            XCTAssertFalse(visible.isEmpty, "\(style) shows no row clear of the tab bar")
            let middle = visible[visible.count / 2]
            app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", middle.identifier, middle.label)).firstMatch.tap()
            XCTAssertTrue(button("Discard").appears(within: 10), "Tapping a \(style) row did not open its editor")
            discard()
            scrollToTop()
        }
    }

    func testChaptersBySleep() {
        launch()
        openSettings("Appearance")
        XCTAssertTrue(app.navigationBars["Appearance"].appears(within: 10))
        let sleep = app.segmentedControls.buttons["Sleep"]
        scrollTo(sleep)
        sleep.tap()
        app.navigationBars["Appearance"].buttons["Settings"].tap()
        closeSettings()

        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now)!.dayKey
        let closed = app.buttons.matching(
            NSPredicate(format: "identifier == %@ AND label BEGINSWITH 'Awake, ' AND value == 'Collapsed'", "home.chapter.\(yesterday)")
        ).firstMatch
        scrollTo(closed)
        let label = closed.label
        closed.tap()

        let open = app.buttons.matching(
            NSPredicate(format: "identifier == %@ AND label == %@ AND value == 'Expanded'", "home.chapter.\(yesterday)", label)
        ).firstMatch
        XCTAssertTrue(open.appears(within: 10), "Tapping \(label) did not open it")
        guard let row = rows(on: yesterday).allElementsBoundByIndex.first(where: { abs($0.frame.minY - open.frame.maxY) < 2 }) else {
            return XCTFail("\(label) shows no Entries once open")
        }
        if !isShown(row) { scrollTo(row) }
        row.tap()
        XCTAssertTrue(button("Discard").appears(within: 10), "Tapping a row inside \(label) did not open its editor")
        discard()
    }

    private func scrollThroughLog(until day: String) -> (rows: Set<String>, summaries: Set<String>) {
        var rows = Set<String>()
        var summaries = Set<String>()
        var lastVisible: [String] = []
        for _ in 0..<80 {
            var visible: [String] = []
            collectDayKeys(app.collectionViews.firstMatch.snapshotIfPossible(), rows: &rows, summaries: &summaries, visible: &visible)
            if visible == lastVisible || rows.contains(day) && summaries.contains(day) { break }
            lastVisible = visible
            let list = app.collectionViews.firstMatch
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).press(forDuration: 0.1, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        return (rows, summaries)
    }

    private func entryRows(in snapshot: XCUIElementSnapshot?) -> [XCUIElementSnapshot] {
        guard let snapshot else { return [] }
        let own = snapshot.identifier.hasPrefix("home.entry.") ? [snapshot] : []
        return own + snapshot.children.flatMap(entryRows)
    }

    private func collectDayKeys(_ snapshot: XCUIElementSnapshot?, rows: inout Set<String>, summaries: inout Set<String>, visible: inout [String]) {
        guard let snapshot else { return }
        let id = snapshot.identifier
        if id.hasPrefix("home.entry.") {
            rows.insert(String(id.dropFirst("home.entry.".count)))
            visible.append("\(snapshot.label)@\(Int(snapshot.frame.minY.rounded()))")
        }
        if id.hasPrefix("home.summary.") { summaries.insert(String(id.split(separator: ".")[2])) }
        for child in snapshot.children { collectDayKeys(child, rows: &rows, summaries: &summaries, visible: &visible) }
    }
}
