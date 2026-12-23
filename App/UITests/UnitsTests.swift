import XCTest

final class UnitsTests: BabylogUITestCase {
    func testSwitchFluidOuncesToMillilitersAndBack() {
        launch()
        let (bottle, day) = findRow("label BEGINSWITH 'Bottle feed, '")
        let imperialRow = bottle.label
        let time = String(imperialRow.split(separator: ", ").last!)
        let ounces = Tally.number(before: "fl oz", in: imperialRow)!
        let imperialTotal = revealedSummary("bottle", on: day)

        setUnits("Metric")
        let metricRow = row(on: day, "label BEGINSWITH 'Bottle feed, ' AND label ENDSWITH %@", time)
        scrollTo(metricRow)
        let milliliters = Tally.number(before: "ml", in: metricRow.label)
        XCTAssertNotNil(milliliters, metricRow.label)
        XCTAssertEqual(milliliters ?? 0, ounces * 29.5735, accuracy: 0.5)
        let metricTotal = revealedSummary("bottle", on: day)
        XCTAssertEqual(Tally(metricTotal, unit: "ml").amount, Tally(imperialTotal, unit: "fl oz").amount * 29.5735, accuracy: 1)
        XCTAssertTrue(metricTotal.hasSuffix(" ml"), metricTotal)

        tap("Data")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' ml'")).firstMatch.appears(within: 10), "Data shows no ml")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'fl oz'")).firstMatch.exists, "Data still shows fl oz")
        tap("Growth")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS ' kg, '")).firstMatch.appears(within: 10), "Growth shows no kg")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS ' lb '")).firstMatch.exists)
        tap("Home")

        setUnits("Imperial")
        let restored = row(on: day, "label == %@", imperialRow)
        scrollTo(restored)
        XCTAssertEqual(revealedSummary("bottle", on: day), imperialTotal)
    }

    func testDayTotalsKeepDecimals() {
        launch()
        let before = Tally(summaryText("bottle"), unit: "fl oz")
        for amount in ["2.25", "1.5"] {
            openNew("Bottle feed")
            type(amount, into: field("amount"))
            done()
            XCTAssertTrue(row("label BEGINSWITH %@", "Bottle feed, \(amount) fl oz,").appears(within: 10))
        }
        tap("All actions")
        tap("Vitamin D")
        type("1.25", into: field("amount"))
        done()
        XCTAssertTrue(row("label BEGINSWITH 'Vitamin D, 1.25 mL,'").appears(within: 10))

        let expected = "\(before.count + 2) · \((before.amount + 3.75).formatted(.number.precision(.fractionLength(0...2)))) fl oz"
        eventually("Today's Bottle summary is not \(expected)") { self.summaryText("bottle") == expected }
        let after = Tally(summaryText("bottle"), unit: "fl oz")
        XCTAssertEqual(after.count, before.count + 2)
        XCTAssertEqual(after.amount, before.amount + 3.75, accuracy: 0.011)
    }

    func testCorrectedAgeForBabyBornEarly() throws {
        launch(.empty)
        let birth = Calendar.current.date(byAdding: .month, value: -3, to: .now)!
        let due = Calendar.current.date(byAdding: .day, value: 35, to: birth)!
        openBabyMenu("Robin")
        tap("Add Baby")
        let name = app.textFields["Name"]
        XCTAssertTrue(name.appears(within: 10))
        name.tap()
        name.typeText("Wren")
        try pickDate("baby.birthDate", birth)
        segment("Female")
        app.switches["Due date"].switches.firstMatch.tap()
        try pickDate("baby.dueDate", due)
        save()
        XCTAssertTrue(babyHeader("Wren").appears(within: 10))

        openNew("Measurement")
        type("11", into: field("pounds"))
        done()

        tap("Growth")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'more than 3 weeks early'")).firstMatch.appears(within: 10),
                      "Growth does not say Wren was born early")
        let point = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '11 lb'")).firstMatch
        scrollTo(point)
        let corrected = percentile(in: point.label)
        point.tap()
        let correctedAge = app.descendants(matching: .any)["growth.detail.correctedAge"].firstMatch
        scrollTo(correctedAge)
        XCTAssertTrue(app.descendants(matching: .any)["growth.detail.age"].firstMatch.exists)

        tap("Home")
        openSettings("Family")
        let wren = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Wren, '")).firstMatch
        scrollTo(wren)
        wren.tap()
        app.switches["Due date"].switches.firstMatch.tap()
        save()
        back(from: "Family")
        closeSettings()
        tap("Growth")
        scrollTo(point)
        eventually("The Percentile \(corrected) is not charted against Corrected age") { self.percentile(in: point.label) < corrected }
    }

    private func setUnits(_ system: String) {
        openSettings()
        let units = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Units, '")).firstMatch
        scrollTo(units)
        units.tap()
        tap(system)
        XCTAssertTrue(app.buttons["Units, \(system)"].appears(within: 10))
        closeSettings()
    }

    private func percentile(in label: String) -> Int {
        let match = label.firstMatch(of: /([0-9]+)(st|nd|rd|th) percentile/)
        XCTAssertNotNil(match, "No Percentile in \(label)")
        return Int(match?.output.1 ?? "") ?? 0
    }
}
