import XCTest

enum Seed: String {
    case week, running, empty, caregiver, insights, goals, editAndRestore
}

@MainActor
class BabylogUITestCase: XCTestCase {
    let app = XCUIApplication()

    private static let region = ["-AppleLocale", "en_US"]
    private static let language = ["-AppleLanguages", "(en)"]

    /// Tests count minutes back from now within today, so the app and this runner share a fixed-offset zone
    /// where it is about noon, and no run starts near midnight or crosses it.
    private static let middayZone: String = {
        let utcHour = Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "UTC")!, from: .now).hour!
        let offset = 12 - utcHour
        let zone = offset == 0 ? "Etc/GMT" : offset > 0 ? "Etc/GMT-\(offset)" : "Etc/GMT+\(-offset)"
        setenv("TZ", zone, 1)
        NSTimeZone.resetSystemTimeZone()
        NSTimeZone.default = TimeZone(identifier: zone)!
        return zone
    }()

    func launch(_ seed: Seed = .week, persist: Bool = false, _ arguments: String...) {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "System prompt") { alert in
            guard let answer = ["Allow", "Open"].map({ alert.buttons[$0] }).first(where: \.exists) else { return false }
            answer.tap()
            return true
        }
        var args = ["-BabylogSeed", seed.rawValue]
        if !persist { args += ["-BabylogInMemory", "1"] }
        openFresh(args + arguments, seed: seed)
        XCTAssertTrue(babyHeader("Robin").appears(within: 30), "babylog did not open on the \(seed) seed")
        if seed != .empty {
            let anyRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home.entry.'")).firstMatch
            XCTAssertTrue(anyRow.appears(within: 30), "Home did not list the \(seed) seed's Entries")
        }
    }

    /// Opens babylog again on the store and preferences the last launch left, planting no seed.
    func relaunch(_ arguments: String...) {
        app.terminate()
        open(arguments)
        XCTAssertTrue(babyHeader("Robin").appears(within: 30), "babylog did not open again")
    }

    func launchWelcome() {
        // Planting a sample resets shared preferences and keeps CloudSync off across the unseeded launch.
        launch(.empty)
        app.terminate()
        openFresh(["-BabylogInMemory", "1"], seed: nil)
    }

    private func openFresh(_ arguments: [String], seed: Seed?) {
        open(arguments)
        let home = app.collectionViews.matching(NSPredicate(format: "identifier BEGINSWITH 'home.seed.'")).firstMatch
        let welcome = app.staticTexts["Let’s meet your baby"]
        XCTAssertTrue(firstToAppear(home, welcome, timeout: 30), "Neither Home nor Welcome appeared")
        let screen = seed.map { app.collectionViews["home.seed.\($0.rawValue)"] } ?? welcome
        if !screen.exists {
            // Live Activities can start the app without XCTest's arguments before the test launch takes effect.
            XCTContext.runActivity(named: "Missing launch arguments. Launch again") { _ in
                app.terminate()
                open(arguments)
            }
            XCTAssertTrue(screen.appears(within: 30), "Missing \(screen) after a fresh launch")
        }
    }

    private func open(_ arguments: [String]) {
        // A test that passes its own -AppleLocale keeps it; the rest run in en_US.
        app.launchArguments = arguments + (arguments.contains("-AppleLocale") ? [] : Self.region) + Self.language
        app.launchEnvironment["TZ"] = Self.middayZone
        app.launch()
    }

    var today: String { Date.now.dayKey }

    func summary(_ line: String, on day: String? = nil) -> XCUIElement {
        app.staticTexts["home.summary.\(day ?? today).\(line)"]
    }

    func summaryText(_ line: String, on day: String? = nil) -> String {
        let element = summary(line, on: day)
        return element.exists ? element.label : ""
    }

    func rows(on day: String? = nil) -> XCUIElementQuery {
        app.buttons.matching(identifier: "home.entry.\(day ?? today)")
    }

    func row(on day: String? = nil, _ format: String, _ arguments: CVarArg...) -> XCUIElement {
        rows(on: day).matching(NSPredicate(format: format, argumentArray: arguments)).firstMatch
    }

    func shownRow(_ format: String, _ arguments: CVarArg...) -> String {
        let match = rows().matching(NSPredicate(format: format, argumentArray: arguments)).firstMatch
        if !match.appears(within: 5) { scrollTo(match) }
        let label = match.label
        scrollToTop()
        return label
    }

    func babyHeader(_ baby: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'baby.header.menu' AND label == %@", baby)).firstMatch
    }

    func openBabyMenu(_ baby: String) {
        let header = babyHeader(baby)
        revealHeaderControl(header)
        XCTAssertTrue(header.appears(within: 10), "No Baby header for \(baby)")
        header.tap()
        XCTAssertTrue(button("Add Baby").appears(within: 10), "The Baby menu did not open")
    }

    /// The Timer bar stays in the hierarchy behind an open editor and can share button names with the editor,
    /// so its controls are left out here. `timerBarButton` finds those.
    func button(_ label: String) -> XCUIElement {
        buttons(label).firstMatch
    }

    private func buttons(_ label: String) -> XCUIElementQuery {
        app.buttons.matching(identifier: label).matching(NSPredicate(format: "NOT identifier BEGINSWITH 'timerBar.'"))
    }

    /// Taps the match a finger would reach. A sheet's buttons exist before the sheet is on screen, and the screen
    /// under a sheet keeps its own buttons, such as Settings' Done under the Choose Emoji sheet's Done.
    func tap(_ label: String, timeout: TimeInterval = 10) {
        var reachable: XCUIElement?
        let found = poll(timeout) {
            reachable = buttons(label).allElementsBoundByIndex.first { $0.exists && $0.isHittable }
            return reachable != nil
        }
        XCTAssertTrue(found, "No button “\(label)” to tap")
        reachable?.tap()
    }

    func openNew(_ kind: String, title: String? = nil) {
        tap(kind)
        let editor = app.navigationBars[title ?? kind]
        let newFeed = app.buttons["New Feed"]
        let newSession = app.buttons["New Pumping"]
        var prompt: XCUIElement?
        let opened = poll(10) {
            if editor.exists { return true }
            if newFeed.exists { prompt = newFeed; return true }
            if newSession.exists { prompt = newSession; return true }
            return false
        }
        XCTAssertTrue(opened, "\(kind) opened neither its editor nor the Continue prompt")
        if let prompt {
            prompt.tap()
            XCTAssertTrue(editor.appears(within: 10), "\(kind) editor did not open")
        }
    }

    /// Saves a screen with Save and Cancel, such as the Baby or Medication editor. The Entry editor has Done instead.
    func save() {
        tap("Save")
        XCTAssertTrue(button("Save").disappears(within: 10), "The editor did not close after Save")
    }

    func cancel() {
        tap("Cancel")
        XCTAssertTrue(button("Cancel").disappears(within: 10), "The editor did not close after Cancel")
    }

    /// Keeps the Entry editor's edits and closes it. A running timer keeps running.
    func done() {
        tap("Done")
        XCTAssertTrue(app.navigationBars.buttons["Discard"].disappears(within: 10), "The Entry editor did not close after Done")
    }

    /// Closes the Entry editor without its edits. It asks first only when the editor shows changes, and `confirming`
    /// says whether it should.
    func discard(confirming: Bool = false) {
        let toolbar = app.navigationBars.buttons["Discard"]
        tap("Discard")
        let confirm = app.sheets.buttons["Discard"].firstMatch
        XCTAssertTrue(poll(10) { confirm.exists || !toolbar.exists }, "Discard neither closed the Entry editor nor asked")
        if confirming {
            XCTAssertTrue(confirm.exists, "Discard closed the Entry editor without asking to drop its changes")
            confirm.tap()
        } else {
            XCTAssertFalse(confirm.exists, "Discard asked to drop changes no one made")
        }
        XCTAssertTrue(toolbar.disappears(within: 10), "The Entry editor did not close after Discard")
    }

    /// A time (`editor.start`, `editor.end`, `editor.time`) or length (`editor.length`) in the Entry editor. Each Side
    /// of a Breastfeed or Pumping session has its own, in order.
    func pill(_ id: String, at index: Int = 0) -> XCUIElement {
        app.buttons.matching(identifier: id).element(boundBy: index)
    }

    /// The clock time a time pill holds, which it reads out even while it shows "Now".
    func time(in id: String, at index: Int = 0) -> String {
        let element = pill(id, at: index)
        XCTAssertTrue(element.appears(within: 10), "No time \(id)")
        return element.value as? String ?? ""
    }

    func lengthMinutes(at index: Int = 0) -> Int {
        let element = pill("editor.length", at: index)
        XCTAssertTrue(element.appears(within: 10), "No Length")
        return Tally.minutes(in: element.value as? String ?? "")
    }

    /// Picks a time today on a time pill's wheels. The pill takes the time when the wheels close.
    func setTime(_ id: String, index: Int = 0, to date: Date) {
        let control = pill(id, at: index)
        XCTAssertTrue(control.becomesHittable(within: 10), "No time \(id)")
        control.tap()
        let pickATime = button("Pick a time…")
        let wheels = app.pickerWheels
        eventually("Neither suggested times nor time wheels opened") { pickATime.exists || wheels.firstMatch.exists }
        if pickATime.exists { pickATime.tap() }
        XCTAssertTrue(wheels.firstMatch.appears(within: 10), "The time wheels did not open")
        let target = Calendar.current.dateComponents([.hour, .minute], from: date)
        let count = wheels.count
        let hours = wheels.element(boundBy: count - 3)
        let minutes = wheels.element(boundBy: count - 2)
        let period = wheels.element(boundBy: count - 1)
        func shown(_ wheel: XCUIElement) -> String { String((wheel.value as? String ?? "").split(separator: " ").first ?? "") }
        func shownHour() -> Int { (Int(shown(hours)) ?? 0) % 12 + (shown(period) == "PM" ? 12 : 0) }
        var steps = 0
        while shownHour() != target.hour!, steps < 24 {
            steps += 1
            let before = hours.value as? String
            let step = shownHour() > target.hour! ? -36.0 : 36.0
            hours.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: step)).tap()
            eventually("The hour wheel did not move from \(before ?? "")") { hours.value as? String != before }
        }
        minutes.adjust(toPickerWheelValue: String(format: "%02d", target.minute!))
        steps = 0
        while Int(shown(minutes)) != target.minute!, steps < 60 {
            steps += 1
            let before = minutes.value as? String
            let step = (Int(shown(minutes)) ?? 0) > target.minute! ? -36.0 : 36.0
            minutes.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: step)).tap()
            eventually("The minute wheel did not move from \(before ?? "")") { minutes.value as? String != before }
        }
        XCTAssertEqual([shownHour(), Int(shown(minutes)) ?? -1], [target.hour!, target.minute!], "The time wheels did not reach \(date)")
        closeWheels()
    }

    /// Taps the dimmed editor above the wheels' sheet, which closes it.
    func closeWheels() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.disappears(within: 10), "The wheels did not close")
    }

    var skipTimerToggle: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "Skip timer").firstMatch
    }

    /// Turns on Skip timer, so a new timed Kind logs a Moment now instead of starting its timer.
    func skipTimer() {
        let toggle = skipTimerToggle
        XCTAssertTrue(toggle.becomesHittable(within: 10), "No Skip timer")
        toggle.tap()
        eventually("Skip timer did not turn on") { toggle.value as? String == "On" }
    }

    var notesField: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "field.notes").firstMatch
    }

    func type(_ text: String, into field: XCUIElement) {
        XCTAssertTrue(field.becomesHittable(within: 10), "No field \(field) to tap")
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.appears(within: 5), "Tapping \(field) did not open the keyboard")
        func isCleared() -> Bool {
            let current = field.value as? String ?? ""
            return current.isEmpty || current == field.placeholderValue
        }
        for _ in 0..<4 where !isCleared() {
            let current = field.value as? String ?? ""
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
            _ = poll(0.5) { isCleared() }
        }
        field.typeText(text)
        eventually("Typing \(text) left \(field.value ?? "nothing")", timeout: 5) {
            (field.value as? String) == text
        }
    }

    func field(_ key: String) -> XCUIElement {
        app.textFields["field.\(key)"].firstMatch
    }

    func choose(_ option: String, in menu: String) {
        let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(menu), ")).firstMatch
        XCTAssertTrue(picker.appears(within: 10), "No menu “\(menu)”")
        picker.tap()
        tap(option)
    }

    func segment(_ option: String) {
        let segment = app.segmentedControls.buttons[option].firstMatch
        XCTAssertTrue(segment.appears(within: 10), "No segment “\(option)”")
        segment.tap()
    }

    func dismissMenu(showing item: String) {
        let menuItem = app.buttons[item].firstMatch
        let window = app.windows.firstMatch
        let dx: CGFloat = menuItem.exists && menuItem.frame.midX < window.frame.midX ? 0.95 : 0.05
        let dy: CGFloat = menuItem.exists && menuItem.frame.midY < window.frame.midY ? 0.85 : 0.15
        window.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap()
        XCTAssertTrue(menuItem.disappears(within: 10), "The menu did not close")
    }

    func firstToAppear(_ elements: XCUIElement..., timeout: TimeInterval = 10) -> Bool {
        poll(timeout) { elements.contains { $0.exists } }
    }

    func eventually(_ message: @autoclosure () -> String, timeout: TimeInterval = 10, _ condition: () -> Bool) {
        if !poll(timeout, until: condition) { XCTFail(message()) }
    }

    func scrollTo(_ element: XCUIElement, towardTop: Bool = false, in container: XCUIElement? = nil, maxSwipes: Int = 40) {
        let screen = app.frame
        var cachedVisible: CGRect?
        func visible() -> CGRect {
            if let cachedVisible { return cachedVisible }
            let computed = visibleBounds(for: element, in: screen)
            cachedVisible = computed
            return computed
        }
        scroll(container, toward: element, towardTop: towardTop, maxSwipes: maxSwipes, screen: screen, visible: visible) {
            guard element.exists else { return false }
            let frame = element.frame
            return !frame.isEmpty && visible().contains(frame) && element.isHittable
        }
        XCTAssertTrue(isShown(element), "Could not scroll to \(element)")
    }

    func scrollUntilLoaded(_ element: XCUIElement, towardTop: Bool = false, in container: XCUIElement? = nil, maxSwipes: Int = 40) {
        let screen = app.frame
        var cachedVisible: CGRect?
        func visible() -> CGRect {
            if let cachedVisible { return cachedVisible }
            let computed = visibleBounds(for: element, in: screen)
            cachedVisible = computed
            return computed
        }
        scroll(container, toward: element, towardTop: towardTop, maxSwipes: maxSwipes, screen: screen, visible: visible) {
            element.exists && !element.label.isEmpty
        }
    }

    func isShown(_ element: XCUIElement) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        return !frame.isEmpty && visibleBounds(for: element).contains(frame) && element.isHittable
    }

    func waitForSettledFrame(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        var last: CGRect?
        while Date.now < deadline {
            let frame = element.exists ? element.frame : .null
            let onScreen = !frame.isEmpty && app.frame.contains(frame)
            if onScreen, let last, frame.isClose(to: last) { return true }
            last = onScreen ? frame : nil
            Thread.sleep(forTimeInterval: 0.2)
        }
        return false
    }

    func visibleBounds(for element: XCUIElement, in screen: CGRect? = nil) -> CGRect {
        let screen = screen ?? app.frame
        let rowsUnderHeaderAndTabBar = ["home.", "highlight."]
        guard rowsUnderHeaderAndTabBar.contains(where: element.identifier.hasPrefix) else { return screen }
        var top = screen.minY
        var bottom = screen.maxY
        let header = app.buttons["baby.header.menu"].firstMatch
        if header.exists, !header.frame.isEmpty { top = max(top, header.frame.maxY) }
        let tabBar = app.tabBars.firstMatch
        if tabBar.exists, !tabBar.frame.isEmpty { bottom = min(bottom, tabBar.frame.minY) }
        let banner = app.staticTexts["Entry deleted"].firstMatch
        let undoBannerCapsulePadding: CGFloat = 20
        if banner.exists, !banner.frame.isEmpty { bottom = min(bottom, banner.frame.minY - undoBannerCapsulePadding) }
        return CGRect(x: screen.minX, y: top, width: screen.width, height: max(0, bottom - top))
    }

    private func scroll(
        _ container: XCUIElement?,
        toward element: XCUIElement,
        towardTop: Bool,
        maxSwipes: Int,
        screen: CGRect,
        visible: () -> CGRect,
        until found: () -> Bool
    ) {
        let list = container ?? app.collectionViews.firstMatch
        var searchingUp = towardTop
        var swipes = 0
        while !found(), swipes < maxSwipes {
            swipes += 1
            let frame = element.exists ? element.frame : .null
            if !frame.isEmpty {
                scrollFrameIntoView(frame, in: list, screen: screen, visible: visible(), fallbackTowardTop: towardTop)
            } else {
                advanceSearch(in: list, searchingUp: &searchingUp)
            }
        }
    }

    private func scrollFrameIntoView(_ frame: CGRect, in list: XCUIElement, screen: CGRect, visible: CGRect, fallbackTowardTop: Bool) {
        if frame.minY < visible.minY {
            dragList(list, towardTop: true)
        } else if frame.maxY > visible.maxY, frame.minY < screen.maxY {
            dragList(list, towardTop: false, distance: 200)
        } else if frame.maxY > visible.maxY {
            dragList(list, towardTop: false)
        } else if fallbackTowardTop {
            dragList(list, towardTop: true)
        } else {
            dragList(list, towardTop: false)
        }
    }

    private func advanceSearch(in list: XCUIElement, searchingUp: inout Bool) {
        let before = scrollPosition(of: list)
        dragList(list, towardTop: searchingUp)
        if searchingUp, !before.isNull, scrollPosition(of: list) == before { searchingUp = false }
    }

    /// Drags in the List's side margin and holds briefly before lifting, so the list stops without coasting
    /// and a chart under the finger can't claim the drag as a scrub.
    private func dragList(_ list: XCUIElement, towardTop: Bool, distance: CGFloat = 380) {
        let startY: CGFloat = towardTop ? 0.35 : 0.72
        let dy: CGFloat = towardTop ? distance : -distance
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: startY))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .fast, thenHoldForDuration: 0.08)
    }

    private func scrollPosition(of list: XCUIElement) -> CGRect {
        let probe = [list.cells.firstMatch, list.staticTexts.firstMatch].first(where: \.exists)
        return probe?.frame ?? .null
    }

    func scrollToTop() {
        let edit = app.buttons["Edit"].firstMatch
        var swipes = 0
        while !isShown(edit), swipes < 40 {
            swipes += 1
            app.collectionViews.firstMatch.swipeDown(velocity: .fast)
        }
        XCTAssertTrue(isShown(edit), "Could not scroll Home to the top")
    }

    func revealedSummary(_ line: String, on day: String) -> String {
        let element = summary(line, on: day)
        scrollUntilLoaded(element, towardTop: true)
        let text = summaryText(line, on: day)
        XCTAssertFalse(text.isEmpty, "Could not reveal \(element)")
        return text
    }

    func openSettings(_ destination: String? = nil) {
        revealHeaderControl(button("Settings"))
        tap("Settings")
        XCTAssertTrue(app.navigationBars["Settings"].appears(within: 10))
        guard let destination else { return }
        let row = app.buttons[destination].firstMatch
        scrollTo(row)
        row.tap()
    }

    /// A scrolled list tucks the header's Settings and Baby menu away until the list scrolls back up a little.
    /// A tucked control still exists, but no tap reaches it.
    private func revealHeaderControl(_ control: XCUIElement) {
        if control.becomesHittable(within: 1) { return }
        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        guard list.exists else { return }
        for _ in 0..<6 {
            list.swipeDown(velocity: .default)
            if control.becomesHittable(within: 1) { return }
        }
    }

    func closeSettings() {
        let done = app.navigationBars["Settings"].buttons["Done"]
        XCTAssertTrue(done.appears(within: 10), "Settings has no Done button")
        done.tap()
        XCTAssertTrue(done.disappears(within: 10))
    }

    func tapTitle() {
        app.navigationBars.element(boundBy: app.navigationBars.count - 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    func back(from title: String) {
        let back = app.navigationBars[title].buttons.firstMatch
        XCTAssertTrue(back.appears(within: 10), "\(title) has no back button")
        back.tap()
        XCTAssertTrue(app.navigationBars[title].disappears(within: 10), "Back did not leave \(title)")
    }

    func centerAndSettle(_ element: XCUIElement) {
        let offset = element.frame.midY - app.frame.midY
        if abs(offset) > app.frame.height / 4 {
            let start = app.collectionViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -offset)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertTrue(waitForSettledFrame(element), "\(element) did not come to rest")
    }

    func minuteOfDay(_ time: String) -> Int {
        let parts = time.split(whereSeparator: { !$0.isNumber && !$0.isLetter })
        let hour = Int(parts[0])! % 12 + (parts[2] == "PM" ? 12 : 0)
        return hour * 60 + Int(parts[1])!
    }

    func timerCard(_ kind: String) -> XCUIElement {
        app.otherElements["timerBar.card.\(kind)"]
    }

    /// A Timer bar control by the part of its identifier after `timerBar.`: `edit.<kind>` on the Kind icon,
    /// `open.<kind>` on the rest of a card that opens its editor, `expand` on the rest of the top card of a
    /// collapsed stack, `play.<side>`, `end.<kind>`, and `scrim` behind the expanded stack.
    func timerBarButton(_ name: String) -> XCUIElement {
        app.buttons["timerBar.\(name)"].firstMatch
    }

    func knownBug(_ bug: String, when applies: Bool = true, strict: Bool = true, _ checks: () -> Void) {
        guard applies else { return checks() }
        continueAfterFailure = true
        let options = XCTExpectedFailure.Options()
        options.isStrict = strict
        XCTExpectFailure(bug, options: options) { checks() }
        continueAfterFailure = false
    }

    func assertCounts(_ card: XCUIElement, fromMinute minute: Int) {
        let elapsed = card.staticTexts.matching(NSPredicate(format: "label MATCHES '([0-9]+:)?[0-9]+:[0-9]{2}'")).firstMatch
        XCTAssertTrue(elapsed.appears(within: 10), "\(card) shows no elapsed time")
        let start = today(at: minute)
        let before = Date.now
        let shown = elapsed.label
        let after = Date.now
        let seconds = shown.split(separator: ":").compactMap { Double($0) }.reduce(0) { $0 * 60 + $1 }
        let earliest = before.timeIntervalSince(start) - 62
        let latest = after.timeIntervalSince(start) + 1
        XCTAssertTrue((earliest...latest).contains(seconds), "The timer shows \(shown), not the time since \(clock(minute))")
    }

    func today(at minuteOfDay: Int) -> Date {
        Calendar.current.date(byAdding: .minute, value: minuteOfDay, to: Calendar.current.startOfDay(for: .now))!
    }

    func clock(_ minuteOfDay: Int) -> String {
        today(at: minuteOfDay).formatted(date: .omitted, time: .shortened)
    }

    func findRow(_ format: String, _ arguments: CVarArg...) -> (XCUIElement, String) {
        let predicate = NSPredicate(format: "identifier BEGINSWITH 'home.entry.' AND (\(format))", argumentArray: arguments)
        let match = app.buttons.matching(predicate).firstMatch
        scrollTo(match)
        let day = String(match.identifier.dropFirst("home.entry.".count))
        return (match, day)
    }

    /// The Sides a Breastfeed or Pumping Moment holds, in the order they were fed.
    func pickedSides() -> [String] {
        let sides = app.buttons.matching(NSPredicate(format: "value BEGINSWITH 'Side '")).allElementsBoundByIndex
        return sides.sorted { ($0.value as? String ?? "") < ($1.value as? String ?? "") }.map(\.label)
    }

    /// Picks a Moment's Sides in order. A tap adds a Side to the end or takes it out, and the last one can't go.
    func pickSides(_ wanted: String...) {
        if !pickedSides().contains(wanted[0]) { tap(wanted[0]) }
        for side in pickedSides() where side != wanted[0] { tap(side) }
        for side in wanted.dropFirst() { tap(side) }
        eventually("The Sides are \(pickedSides()), not \(wanted)") { self.pickedSides() == wanted }
    }

    func addQuickAction(_ name: String) {
        tap("Edit")
        XCTAssertTrue(app.navigationBars["Quick actions"].appears(within: 10))
        let add = app.buttons[name].firstMatch
        scrollTo(add)
        add.tap()
        XCTAssertTrue(app.buttons["Reorder \(name)"].appears(within: 10), "\(name) did not join the Quick actions")
        tap("Done")
        XCTAssertTrue(app.navigationBars["Quick actions"].disappears(within: 10))
        XCTAssertTrue(app.buttons[name].appears(within: 10))
    }

    func pickDate(_ identifier: String, _ date: Date) throws {
        let picker = app.datePickers[identifier]
        XCTAssertTrue(picker.appears(within: 10), "No date picker \(identifier)")
        let field = picker.buttons.firstMatch
        let style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        let selected = try XCTUnwrap(try? Date(field.value as? String ?? "", strategy: style.parseStrategy), "\(identifier) shows no date")
        field.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -20, dy: 0)).tap()
        let previous = app.buttons["Previous Month"]
        XCTAssertTrue(previous.appears(within: 10), "The calendar did not open")
        let calendar = Calendar.current
        let months = calendar.dateComponents([.month], from: calendar.dateInterval(of: .month, for: selected)!.start, to: calendar.dateInterval(of: .month, for: date)!.start).month!
        for _ in 0..<abs(months) { tap(months < 0 ? "Previous Month" : "Next Month") }
        let day = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", ", " + date.formatted(.dateTime.month(.wide).day()))).firstMatch
        XCTAssertTrue(waitForSettledFrame(day), "No day \(date) holding still in the calendar")
        day.tap()
        tapTitle()
        XCTAssertTrue(previous.disappears(within: 10), "The calendar did not close")
        let picked = date.formatted(style)
        eventually("\(identifier) does not show \(picked)") { field.value as? String == picked }
    }
}

/// XCTest's own waits (`waitForExistence`, `XCTNSPredicateExpectation`) check about once a second, so even a
/// condition that already holds costs a second. This checks every 50 ms.
@MainActor
func poll(_ timeout: TimeInterval, until condition: () -> Bool) -> Bool {
    let deadline = Date.now.addingTimeInterval(timeout)
    while !condition() {
        guard Date.now < deadline else { return false }
        Thread.sleep(forTimeInterval: 0.05)
    }
    return true
}

extension XCUIElement {
    func appears(within timeout: TimeInterval) -> Bool { poll(timeout) { exists } }

    func disappears(within timeout: TimeInterval) -> Bool { poll(timeout) { !exists } }

    /// A sheet's controls exist before the sheet is on screen, and a tap before then reaches nothing.
    func becomesHittable(within timeout: TimeInterval) -> Bool { poll(timeout) { exists && isHittable } }

    func snapshotIfPossible() -> XCUIElementSnapshot? {
        try? snapshot()
    }
}

extension CGRect {
    func isClose(to other: CGRect) -> Bool {
        abs(minX - other.minX) <= 1 && abs(minY - other.minY) <= 1 && abs(width - other.width) <= 1 && abs(height - other.height) <= 1
    }
}

extension Date {
    var dayKey: String {
        formatted(Date.ISO8601FormatStyle(timeZone: Calendar.current.timeZone).year().month().day())
    }
}

struct Tally: Equatable {
    var count: Int
    var amount: Double

    init(count: Int = 0, amount: Double = 0) {
        self.count = count
        self.amount = amount
    }

    init(_ text: String, unit: String) {
        count = Int(text.prefix { $0.isNumber }) ?? 0
        amount = Self.number(before: unit, in: text) ?? 0
    }

    static func number(before unit: String, in text: String) -> Double? {
        let pattern = try! Regex("([0-9]+(?:\\.[0-9]+)?) \(unit)")
        return text.firstMatch(of: pattern).flatMap { Double($0.output[1].substring ?? "") }
    }

    static func minutes(in text: String) -> Int {
        let hours = number(before: "hr", in: text) ?? 0
        let minutes = number(before: "min", in: text) ?? 0
        return Int(hours) * 60 + Int(minutes)
    }
}
