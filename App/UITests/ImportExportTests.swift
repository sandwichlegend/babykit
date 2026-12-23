import BabylogCore
import XCTest

final class ImportExportTests: BabylogUITestCase {
    func testExportAllData() throws {
        let before = Date.now
        launch()
        openSettings("Export All Data")
        let sheet = app.otherElements["export.sheet"]
        XCTAssertTrue(sheet.appears(within: 30), "The share sheet did not open")
        XCTAssertFalse(app.alerts.firstMatch.exists, "Export raised \(app.alerts.firstMatch.label)")
        let name = try XCTUnwrap(sheet.value as? String, "The share sheet names no file")
        XCTAssertTrue(name.hasPrefix("BabyKit Export ") && name.hasSuffix(".zip"), name)
        XCTAssertEqual(name, "BabyKit Export \(today).zip", "The share sheet is not sharing today's Export")

        let file = try appContainer().appending(path: "tmp/Export/\(name)")
        let archive = try FamilyArchive.decode(Data(contentsOf: file))
        XCTAssertEqual(archive.babies.map(\.name), ["Robin"])
        XCTAssertEqual(Set(archive.members.map(\.displayName)), ["Alex", "Sam"])
        XCTAssertEqual(archive.customCategories.map(\.name), ["Tummy time"])
        XCTAssertEqual(Set(archive.medications.map(\.name)), ["Vitamin D", "Probiotic"])
        let exported = Set(archive.entries.map(\.payload))
        func seeded(at now: Date) -> Set<EntryPayload> {
            Set(FamilyArchive.sample(.week, now: now, calendar: .current, member: MemberID(rawValue: "you")).entries.map(\.payload))
        }
        XCTAssertTrue(seeded(at: before).isSubset(of: exported), "The Export is missing seeded Entries")
        XCTAssertTrue(exported.isSubset(of: seeded(at: .now)), "The Export has Entries the seed never logged")
        XCTAssertGreaterThan(exported.count, 0)
    }

    func testImportMangoFile() throws {
        try placeInFiles("mango-synthetic.zip")
        launch()
        let birth = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 1))!

        openSettings("Import Data")
        chooseFile("mango-synthetic.zip")
        XCTAssertTrue(app.staticTexts["Detected a Mango export. Imported Entries are marked as imported, and importing again skips what's already here."].appears(within: 10), "The Mango export was not detected")
        choose("New Baby", in: "Import into")
        type("Juniper", into: app.textFields["Name"])
        app.textFields["Name"].typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.disappears(within: 10))
        try pickDate("mango.birthDate", birth)
        segment("Female")

        let skipped = app.buttons["2 skipped rows"]
        scrollTo(skipped)
        skipped.tap()
        for (file, reason) in [("Nursing", "Both sides are 0 seconds, so there's no feed time to import."), ("Bottle", "BabyKit can't read Amount “lots”.")] {
            let row = app.staticTexts["\(file), row 4"]
            scrollTo(row)
            let why = app.staticTexts[reason]
            XCTAssertTrue(why.appears(within: 10), "\(file) row 4 does not say why it was skipped")
        }

        let importButton = app.navigationBars["Import Data"].buttons["Import"]
        eventually("Import is not enabled") { importButton.isEnabled }
        importButton.tap()
        XCTAssertTrue(app.staticTexts["Imported 20 Entries"].appears(within: 30), "The summary did not show 20 imported Entries")
        let unreadable = app.staticTexts["Skipped 2 rows BabyKit couldn't read."]
        scrollTo(unreadable)
        tap("Done")
        closeSettings()
        XCTAssertTrue(babyHeader("Juniper").appears(within: 10), "Home did not switch to the imported Baby")

        openSettings("Import Data")
        chooseFile("mango-synthetic.zip")
        XCTAssertTrue(app.buttons["Import into, Juniper"].appears(within: 10), "The second import did not target Juniper")
        let rerun = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'already imported, so skipped.'")).firstMatch
        XCTAssertTrue(rerun.appears(within: 10), "The second import did not skip already imported rows")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label MATCHES '.*: [1-9][0-9]* Entr(y|ies) to import'")).count, 0, "The second import found new Entries")
        XCTAssertFalse(importButton.isEnabled, "Import stays enabled with nothing new to add")
        tap("Cancel")
    }

    func testImportingAnotherFamilysExportAddsItsBaby() throws {
        var archive = FamilyArchive.sample(.week, now: .now, calendar: .current, member: MemberID(rawValue: "you"))
        archive.family.id = "ui-test-other-family"
        archive.babies[0].name = "Juniper"
        let name = "babylog-export.zip"
        try placeInFiles(name, data: ZipArchive.make([(FamilyArchive.fileName, try archive.encoded())]))
        launch()

        openSettings("Import Data")
        chooseFile(name)
        XCTAssertTrue(app.staticTexts["Detected a BabyKit Export."].appears(within: 10), "The BabyKit Export was not detected")
        XCTAssertTrue(app.buttons["Juniper, New Baby"].appears(within: 10), "Juniper is not headed for a new Baby")
        let toImport = NSPredicate(format: "label MATCHES '.*: [1-9][0-9]* Entr(y|ies) to import'")
        XCTAssertGreaterThan(app.staticTexts.matching(toImport).count, 0, "The preview shows nothing to import")

        let importButton = app.navigationBars["Import Data"].buttons["Import"]
        eventually("Import is not enabled") { importButton.isEnabled }
        importButton.tap()
        let summary = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Imported ' AND label ENDSWITH 'Entries'")).firstMatch
        XCTAssertTrue(summary.appears(within: 30), "The summary did not show the imported Entries")
        tap("Done")
        closeSettings()
        XCTAssertTrue(babyHeader("Juniper").appears(within: 10), "Home did not switch to the imported Baby")

        openSettings("Import Data")
        chooseFile(name)
        XCTAssertTrue(app.buttons["Juniper, Juniper"].appears(within: 10), "The second import did not match Juniper")
        let rerun = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'already here, so skipped.'")).firstMatch
        XCTAssertTrue(rerun.appears(within: 10), "The second import did not skip Entries already here")
        XCTAssertEqual(app.staticTexts.matching(toImport).count, 0, "The second import found new Entries")
        XCTAssertFalse(importButton.isEnabled, "Import stays enabled with nothing new to add")
        tap("Cancel")
    }

    private func appContainer() throws -> URL {
        let id = try XCTUnwrap(Bundle(for: ImportExportTests.self).object(forInfoDictionaryKey: "BabylogBundleID") as? String)
        let apps = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        return try XCTUnwrap(FileManager.default.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil).first {
            (NSDictionary(contentsOf: $0.appending(path: ".com.apple.mobile_container_manager.metadata.plist"))?["MCMMetadataIdentifier"] as? String) == id
        }, "No data container for \(id)")
    }

    private func chooseFile(_ name: String) {
        tap("Choose File")
        let file = app.cells["\(name), zip"]
        let browse = app.tabBars["Tab Bar"].buttons["Browse"]
        XCTAssertTrue(firstToAppear(file, browse, timeout: 30), "The file picker did not open")
        if !file.exists {
            browse.tap()
            let onMyiPhone = button("On My iPhone")
            XCTAssertTrue(firstToAppear(file, onMyiPhone, timeout: 15), "Browse shows neither \(name) nor On My iPhone")
            if !file.exists { onMyiPhone.tap() }
        }
        XCTAssertTrue(file.appears(within: 15), "\(name) is not in On My iPhone")
        file.tap()
        XCTAssertTrue(app.staticTexts[name].appears(within: 15), "The picked file name is not shown")
    }

    private func placeInFiles(_ fixture: String) throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Tests/BabylogCoreTests/Fixtures/\(fixture)")
        try placeInFiles(fixture, data: Data(contentsOf: source))
    }

    private func placeInFiles(_ name: String, data: Data) throws {
        let devices = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let groups = devices.appending(path: "Containers/Shared/AppGroup")
        let local = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: groups, includingPropertiesForKeys: nil).first {
            (NSDictionary(contentsOf: $0.appending(path: ".com.apple.mobile_container_manager.metadata.plist"))?["MCMMetadataIdentifier"] as? String) == "group.com.apple.FileProvider.LocalStorage"
        }, "The Simulator has no On My iPhone storage").appending(path: "File Provider Storage")
        let target = local.appending(path: name)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        try data.write(to: target)
    }
}
