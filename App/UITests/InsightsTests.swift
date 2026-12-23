import XCTest

final class InsightsTests: BabylogUITestCase {
    func testHighlightCardEvidenceAndDismiss() {
        launch(.insights, "-BabylogIntelligenceStub", "available")
        tap("Data")
        let card = app.buttons["highlight.card"]
        XCTAssertTrue(card.appears(within: 30), "Data shows no Highlight")
        XCTAssertTrue(card.label.contains("Fewer wet diapers"), card.label)
        XCTAssertEqual(app.buttons.matching(identifier: "highlight.card").count, 1, "Data shows more than one Highlight")

        settledTap(card)
        XCTAssertTrue(app.navigationBars["Highlight"].appears(within: 10), "The Highlight did not open")
        XCTAssertTrue(app.descendants(matching: .any)["highlight.detail.chart.wetDiapers"].exists, "The wet diaper change has no chart")
        let values = app.buttons["highlight.detail.values.wetDiapers"]
        scrollTo(values)
        values.tap()
        XCTAssertTrue(app.staticTexts["7"].firstMatch.appears(within: 10))
        values.tap()
        scrollTo(app.buttons["highlight.detail.jump.wetDiapers"])
        tap("highlight.detail.jump.wetDiapers")
        XCTAssertTrue(app.navigationBars["Highlight"].disappears(within: 10))
        eventually("Show the chart did not scroll to the Diaper chart") { self.isShown(self.app.otherElements["data.card.diaper"]) }

        scrollTo(card, towardTop: true)
        XCTAssertTrue(card.label.contains("Fewer wet diapers"), "Opening the Highlight cleared it")
        settledTap(card)
        let jump = app.buttons["highlight.detail.jump.breastfeeds"]
        scrollTo(jump)
        jump.tap()
        XCTAssertTrue(app.navigationBars["Breastfeed"].appears(within: 10))
        back(from: "Breastfeed")
        scrollTo(card, towardTop: true)
        settledTap(card)
        scrollTo(app.buttons["highlight.detail.dismiss"])
        tap("highlight.detail.dismiss")
        XCTAssertTrue(app.navigationBars["Highlight"].disappears(within: 10))
        eventually("Dismiss left the same Highlight on Data") { !card.exists || !card.label.contains("Fewer wet diapers") }
    }

    func testAppleIntelligenceAcknowledgmentAndOnDeviceOnly() {
        launch(.insights, persist: true, "-BabylogIntelligenceStub", "available")
        tap("Data")
        XCTAssertTrue(app.buttons["highlight.card"].appears(within: 30), "The Highlight waited on Apple Intelligence")
        tap("data.ask")
        for (point, words) in [("medical", "medical advice"), ("mistakes", "can make mistakes"), ("doctor", "pediatrician"), ("privacy", "Private Cloud Compute")] {
            let element = app.descendants(matching: .any)["intelligence.ack.\(point)"]
            XCTAssertTrue(element.appears(within: 10), "The acknowledgment has no \(point) point")
            XCTAssertTrue(element.label.contains(words), element.label)
        }
        XCTAssertTrue(app.descendants(matching: .any)["intelligence.ack.privacy"].label.contains("Nothing goes to a BabyKit server"))
        tap("intelligence.ack.confirm")
        XCTAssertTrue(app.navigationBars["Ask about Robin"].appears(within: 10), "Ask did not open after the acknowledgment")
        tap("ask.done")

        tap("Home")
        openSettings()
        let onDeviceOnly = app.switches["settings.onDeviceOnly"]
        scrollTo(onDeviceOnly)
        XCTAssertEqual(onDeviceOnly.value as? String, "0")
        onDeviceOnly.switches.firstMatch.tap()
        eventually("On-Device Only did not turn on") { onDeviceOnly.value as? String == "1" }
        closeSettings()

        relaunch("-BabylogIntelligenceStub", "available")
        tap("Data")
        tap("data.ask")
        XCTAssertTrue(app.navigationBars["Ask about Robin"].appears(within: 10), "The acknowledgment did not last past a relaunch")
        tap("ask.done")
        tap("Home")
        openSettings()
        scrollTo(onDeviceOnly)
        XCTAssertEqual(onDeviceOnly.value as? String, "1", "On-Device Only did not last past a relaunch")
        closeSettings()
    }

    func testAskSheetAndAskAboutThis() {
        launch(.insights, "-BabylogIntelligenceStub", "available")
        tap("Data")
        tap("data.ask")
        tap("intelligence.ack.confirm")
        XCTAssertTrue(app.navigationBars["Ask about Robin"].appears(within: 10), "Ask did not open after the acknowledgment")
        let privacy = app.descendants(matching: .any)["ask.privacyNotice"]
        let warning = app.descendants(matching: .any)["ask.medicalWarning"]
        XCTAssertTrue(privacy.exists, "Ask has no privacy notice")
        XCTAssertTrue(warning.exists, "Ask has no medical warning")
        let starter = app.buttons["ask.starter.0"]
        XCTAssertTrue(starter.appears(within: 10), "Ask offers no starter questions")
        XCTAssertTrue(app.buttons["ask.starter.2"].exists, "Ask offers fewer than three starter questions")
        starter.tap()
        let answers = app.staticTexts.matching(identifier: "ask.answer")
        eventually("The starter question got no answer") { answers.count == 1 }
        XCTAssertTrue(answers.firstMatch.label.contains(where: \.isNumber), "The answer quotes no logged number: \(answers.firstMatch.label)")
        type("How many diapers today?", into: app.textFields["ask.input"])
        let keyboardVisible = app.keyboards.firstMatch.frame.intersects(app.frame)
        XCTAssertEqual(privacy.exists, !keyboardVisible, "Privacy notice should only appear with the keyboard dismissed")
        XCTAssertEqual(warning.exists, !keyboardVisible, "Medical warning should only appear with the keyboard dismissed")
        tap("ask.send")
        eventually("The typed question got no answer") { answers.count == 2 }
        XCTAssertEqual(app.staticTexts.matching(identifier: "ask.question").element(boundBy: 1).label, "How many diapers today?")
        XCTAssertTrue(app.keyboards.firstMatch.disappears(within: 5))
        XCTAssertTrue(privacy.appears(within: 5), "The privacy notice did not return")
        XCTAssertTrue(warning.exists, "The medical warning did not return")
        tap("ask.done")
        XCTAssertTrue(app.navigationBars["Ask about Robin"].disappears(within: 10))

        tap("data.ask")
        XCTAssertTrue(app.navigationBars["Ask about Robin"].appears(within: 10), "Ask asked for the acknowledgment twice")
        XCTAssertTrue(starter.appears(within: 10))
        XCTAssertEqual(answers.count, 0, "Closing Ask kept its answers")
        XCTAssertEqual(app.staticTexts.matching(identifier: "ask.question").count, 0, "Closing Ask kept its questions")
        tap("ask.done")

        let card = app.buttons["highlight.card"]
        XCTAssertTrue(card.appears(within: 10))
        settledTap(card)
        scrollTo(app.buttons["highlight.detail.ask"])
        tap("highlight.detail.ask")
        let seed = app.descendants(matching: .any)["ask.seed"]
        XCTAssertTrue(seed.appears(within: 10), "Ask about this did not carry the Highlight")
        XCTAssertTrue(seed.label.contains("Fewer wet diapers"), seed.label)
        type("Why is this?", into: app.textFields["ask.input"])
        tap("ask.send")
        eventually("Ask about this got no answer") { answers.count == 1 }
        XCTAssertTrue(answers.firstMatch.label.hasPrefix("About “Fewer wet diapers"), answers.firstMatch.label)
        tap("ask.done")
    }

    func testAskWithoutAHighlight() {
        launch(.week, "-BabylogIntelligenceStub", "available")
        tap("Data")
        let ask = app.buttons["data.ask"]
        XCTAssertTrue(ask.appears(within: 10), "Ask is missing when there is no Highlight")
        XCTAssertFalse(app.buttons["highlight.card"].exists, "A week of logging shows a Highlight")
        ask.tap()
        tap("intelligence.ack.confirm")
        XCTAssertTrue(app.navigationBars["Ask about Robin"].appears(within: 10), "Ask did not open without a Highlight")
        tap("ask.done")
    }

    func testAskHidesWithoutAppleIntelligence() {
        launch(.insights, "-BabylogIntelligenceStub", "ineligible")
        tap("Data")
        let card = app.buttons["highlight.card"]
        XCTAssertTrue(card.appears(within: 30), "Ineligible iPhones lost their Highlight")
        XCTAssertFalse(app.buttons["data.ask"].exists, "Ask shows on an iPhone without Apple Intelligence")
        settledTap(card)
        XCTAssertTrue(app.navigationBars["Highlight"].appears(within: 10))
        XCTAssertFalse(app.buttons["highlight.detail.ask"].exists, "Ask about this shows without Apple Intelligence")
        app.navigationBars["Highlight"].buttons["Done"].tap()
        tap("Home")
        openSettings()
        XCTAssertFalse(app.switches["settings.onDeviceOnly"].exists, "On-Device Only shows without Private Cloud Compute")
        closeSettings()

        launch(.insights, "-BabylogIntelligenceStub", "notEnabled")
        tap("Data")
        XCTAssertTrue(card.appears(within: 30))
        XCTAssertFalse(app.buttons["data.ask"].exists, "Ask shows while Apple Intelligence is off")
    }

    private func settledTap(_ element: XCUIElement) {
        centerAndSettle(element)
        element.tap()
    }
}
