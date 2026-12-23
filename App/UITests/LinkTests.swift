import XCTest

final class LinkTests: BabylogUITestCase {
    private let scheme = Bundle(for: LinkTests.self).object(forInfoDictionaryKey: "BabylogURLScheme") as! String
    private let robin = "sample-baby-robin"

    func testDeepLinkWaitsForAgreement() {
        launch(.week, persist: true)
        app.terminate()
        app.launchArguments = ["-terms.acceptedVersion", "previous"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Terms of Use"].appears(within: 10))
        open("log/bottle?baby=\(robin)")
        for label in ["Continue to Privacy Policy", "Continue to MIT License", "I agree"] {
            let next = button(label)
            XCTAssertTrue(next.appears(within: 10))
            XCTAssertFalse(next.isEnabled)
            for _ in 0..<8 {
                if next.isEnabled { break }
                app.swipeUp()
            }
            XCTAssertTrue(next.isEnabled)
            next.tap()
        }
        XCTAssertTrue(app.navigationBars["Bottle feed"].appears(within: 10))
    }

    func testDeepLinksOpenTheRightEditor() {
        launch()
        openBabyMenu("Robin")
        tap("Add Baby")
        let name = app.textFields["Name"]
        XCTAssertTrue(name.appears(within: 10))
        name.tap()
        name.typeText("Juno")
        segment("Male")
        save()
        XCTAssertTrue(babyHeader("Juno").appears(within: 10))

        open("log/bottle?baby=\(robin)")
        let bottle = app.navigationBars["Bottle feed"]
        XCTAssertTrue(bottle.appears(within: 10))
        XCTAssertTrue(babyHeader("Robin").appears(within: 10), "The link did not select Robin")
        XCTAssertFalse(bottle.disappears(within: 3), "The Bottle feed editor dismissed itself")
        let newest = rows().firstMatch.label
        discard()
        XCTAssertEqual(rows().firstMatch.label, newest, "Discard logged something")

        open("log/measurement?baby=\(robin)")
        XCTAssertTrue(app.navigationBars["Measurement"].appears(within: 10))
        discard()

        scrollTo(summary("diaper"))
        let wet = Tally.number(before: "wet", in: summaryText("diaper")) ?? 0
        open("act/diaper?baby=\(robin)&diaper=wet")
        eventually("The act link did not log a Wet Diaper change") { (Tally.number(before: "wet", in: self.summaryText("diaper")) ?? 0) == wet + 1 }
        eventually("The newest row is not the Wet Diaper change") { self.rows().firstMatch.label.hasPrefix("Diaper change, Wet,") }
        XCTAssertFalse(app.navigationBars["Diaper change"].exists, "The act link opened an editor")
    }

    private func open(_ path: String) {
        app.open(URL(string: "\(scheme)://\(path)")!)
    }
}
