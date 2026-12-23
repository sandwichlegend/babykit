import XCTest

final class LoggingTests: BabylogUITestCase {
    func testLogBottleFeed() {
        launch()
        let before = Tally(summaryText("bottle"), unit: "fl oz")

        openNew("Bottle feed")
        type("4", into: field("amount"))
        tap("Formula")
        done()

        XCTAssertTrue(row("label BEGINSWITH %@", "Bottle feed, 4 fl oz, Formula").appears(within: 10))
        eventually("Today's Bottle summary did not add one 4 fl oz feed to \(before)") {
            let after = Tally(self.summaryText("bottle"), unit: "fl oz")
            return after.count == before.count + 1 && abs(after.amount - before.amount - 4) < 0.011
        }
    }

    func testBottleKeepsHundredthsOfAFluidOunce() {
        launch()

        openNew("Bottle feed")
        type("2.25", into: field("amount"))
        tap("More")
        eventually("More did not show the 2.75 fl oz it saves") { self.field("amount").value as? String == "2.75" }
        done()

        let bottle = row("label BEGINSWITH %@", "Bottle feed, 2.75 fl oz")
        XCTAssertTrue(bottle.appears(within: 10))
        bottle.tap()
        eventually("The saved Bottle feed reopened as \(self.field("amount").value ?? "nothing"), not 2.75") {
            self.field("amount").value as? String == "2.75"
        }
        discard()
    }

    func testLogNote() {
        launch()

        openNew("Note")
        let text = app.descendants(matching: .any)["field.note"].firstMatch
        XCTAssertTrue(text.appears(within: 10), "The Note editor has no text field")
        XCTAssertFalse(button("Done").isEnabled, "An empty Note can be saved")
        text.typeText("Giggled at the dog")
        done()

        let logged = row("label BEGINSWITH 'Note, ' AND label CONTAINS %@", "Giggled at the dog")
        XCTAssertTrue(logged.appears(within: 10), "Today has no Note row with the typed text")

        logged.tap()
        XCTAssertTrue(app.navigationBars["Note"].appears(within: 10))
        type("Giggled at the dog twice", into: text)
        done()

        XCTAssertTrue(row("label BEGINSWITH 'Note, ' AND label CONTAINS %@", "Giggled at the dog twice").appears(within: 10))
    }

    func testLogDiaperChange() {
        launch()
        let before = diaperTally()

        openNew("Diaper change")
        tap("Mixed")
        done()

        XCTAssertTrue(row("label BEGINSWITH %@", "Diaper change, Mixed").appears(within: 10))
        eventually("Today's Diaper summary did not add one Mixed to \(before)") { self.diaperTally() == (before.wet, before.dirty, before.mixed + 1) }
    }

    func testLogBreastfeedMoment() {
        launch()
        let before = Tally(summaryText("breastfeed"), unit: "min")
        let beforeMinutes = Tally.minutes(in: summaryText("breastfeed"))

        openNew("Breastfeed")
        skipTimer()
        pickSides("Left", "Right")
        done()

        let moment = row("label BEGINSWITH %@", "Breastfeed, Left · Right,")
        XCTAssertTrue(moment.appears(within: 10))
        XCTAssertFalse(moment.label.contains("min"), "A Moment row shows durations: \(moment.label)")
        eventually("Today's Breastfeed summary did not add one feed") { Tally(self.summaryText("breastfeed"), unit: "min").count == before.count + 1 }
        XCTAssertEqual(Tally.minutes(in: summaryText("breastfeed")), beforeMinutes)

        moment.tap()
        XCTAssertTrue(pill("editor.time").appears(within: 10), "The saved Breastfeed did not reopen as a Moment")
        XCTAssertFalse(pill("editor.start").exists, "The saved Breastfeed reopened with Side times")
        XCTAssertEqual(pickedSides(), ["Left", "Right"])
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Continue'")).firstMatch.exists)
        discard()
    }

    func testLogSleepEarlier() {
        launch()
        let before = Tally(summaryText("sleep"), unit: "hr")
        let beforeMinutes = Tally.minutes(in: summaryText("sleep"))

        openNew("Sleep")
        segment("Earlier")
        tap("Crib")
        let period = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Counts as, '")).firstMatch.label
            .replacingOccurrences(of: "Counts as, ", with: "")
        let start = time(in: "editor.start")
        let length = lengthMinutes()
        XCTAssertGreaterThan(length, 0)
        done()

        XCTAssertFalse(shownRow("label BEGINSWITH %@ AND label CONTAINS 'Crib' AND label ENDSWITH %@", "\(period), ", start).isEmpty)
        eventually("Today's Sleep summary did not add one Sleep") { Tally(self.summaryText("sleep"), unit: "hr").count == before.count + 1 }
        XCTAssertEqual(Tally.minutes(in: summaryText("sleep")) - beforeMinutes, length, accuracy: 1)
    }

    func testLogMeasurement() {
        launch()
        let before = Int(summaryText("measurement")) ?? 0

        openNew("Measurement")
        type("13", into: field("pounds"))
        type("4", into: field("ounces"))
        done()

        let weight = row("label BEGINSWITH %@ AND label CONTAINS 'percentile'", "Weight, 13 lb 4 oz")
        XCTAssertTrue(weight.appears(within: 10))
        eventually("Today's Measurement summary did not add one") { Int(self.summaryText("measurement")) == before + 1 }

        tap("Growth")
        let point = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "13 lb 4 oz, ")).firstMatch
        XCTAssertTrue(point.appears(within: 10), "Growth does not list the new Weight")
        XCTAssertTrue(point.label.contains("percentile"))
    }

    func testSixteenOuncesRollIntoAPound() {
        launch()

        openNew("Measurement")
        type("13", into: field("pounds"))
        type("15.5", into: field("ounces"))
        let ouncesMore = app.buttons.matching(identifier: "More").allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY }
        ouncesMore?.tap()
        eventually("16 oz shows \(self.field("pounds").value ?? "nothing") lb \(self.field("ounces").value ?? "nothing") oz, not 14 lb and an empty 0 oz") {
            self.field("pounds").value as? String == "14" && ["", "0"].contains(self.field("ounces").value as? String)
        }
        done()

        XCTAssertTrue(row("label BEGINSWITH %@", "Weight, 14 lb").appears(within: 10))
    }

    func testLogMeasurementWithDecimalComma() {
        launch(.week, "-AppleLocale", "de_DE")

        openNew("Measurement")
        type("4,25", into: field("amount"))
        done()

        let weight = row("label BEGINSWITH %@", "Weight, 4,25 kg")
        XCTAssertTrue(weight.appears(within: 10), "A weight typed with a decimal comma was not saved as 4,25 kg")
    }

    func testLogCustomCategoryEntry() {
        launch()
        let line = "custom-sample-category-tummy-time"
        let before = Tally(summaryText(line), unit: "min")
        let beforeMinutes = Tally.minutes(in: summaryText(line))

        tap("All actions")
        tap("Tummy time")
        XCTAssertTrue(app.navigationBars["Tummy time"].appears(within: 10))
        segment("Earlier")
        let start = time(in: "editor.start")
        let length = lengthMinutes()
        done()

        XCTAssertFalse(shownRow("label BEGINSWITH 'Tummy time, ' AND label ENDSWITH %@", start).isEmpty)
        eventually("Today's Tummy time summary did not add one") { Tally(self.summaryText(line), unit: "min").count == before.count + 1 }
        XCTAssertEqual(Tally.minutes(in: summaryText(line)) - beforeMinutes, length, accuracy: 1)
    }

    func testCustomNumberKeepsThousandths() {
        launch()
        openSettings("Add Custom Category")
        XCTAssertTrue(app.navigationBars["New Custom Category"].appears(within: 10))
        type("Saline drops", into: field("name"))
        let recordsNumber = app.switches["Record a number"].firstMatch
        XCTAssertTrue(recordsNumber.becomesHittable(within: 10), "No Record a number switch")
        recordsNumber.switches.firstMatch.tap()
        type("mL", into: field("unit"))
        save()
        closeSettings()

        tap("Saline drops")
        XCTAssertTrue(app.navigationBars["Saline drops"].appears(within: 10))
        type("0.001", into: field("amount"))
        done()

        let logged = row("label BEGINSWITH %@", "Saline drops, 0.001 mL")
        XCTAssertTrue(logged.appears(within: 10), "Today has no Saline drops row showing 0.001 mL")
        logged.tap()
        eventually("The saved 0.001 mL reopened as \(self.field("amount").value ?? "nothing")") {
            self.field("amount").value as? String == "0.001"
        }
        tap("More")
        eventually("More turned 0.001 into \(self.field("amount").value ?? "nothing"), not 1.001") {
            self.field("amount").value as? String == "1.001"
        }
        done()

        XCTAssertTrue(row("label BEGINSWITH %@", "Saline drops, 1.001 mL").appears(within: 10), "The edited row does not show 1.001 mL")
    }

    func testLogDose() {
        launch()
        addQuickAction("Vitamin D")

        tap("Vitamin D")
        XCTAssertTrue(app.navigationBars["Vitamin D"].appears(within: 10))
        eventually("The Dose does not start at the 1 mL default") { self.field("amount").value as? String == "1" }
        done()

        XCTAssertTrue(row("label BEGINSWITH %@ AND label CONTAINS %@", "Vitamin D, 1 mL", "Logged by You").appears(within: 10))
        XCTAssertEqual(rows().firstMatch.label.hasPrefix("Vitamin D, 1 mL"), true, "The new Dose is not the newest row under Today")
        let tile = app.buttons.matching(NSPredicate(format: "label == 'Vitamin D'")).firstMatch
        eventually("The Vitamin D tile does not say Just now · You") { (tile.value as? String) == "Just now · You" }

        tap("Vitamin D")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Last given'")).firstMatch.appears(within: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Just now'")).firstMatch.exists)
        discard()
    }

    private func diaperTally() -> (wet: Int, dirty: Int, mixed: Int) {
        let text = summaryText("diaper")
        return (
            Int(Tally.number(before: "wet", in: text) ?? 0),
            Int(Tally.number(before: "dirty", in: text) ?? 0),
            Int(Tally.number(before: "mixed", in: text) ?? 0)
        )
    }
}
