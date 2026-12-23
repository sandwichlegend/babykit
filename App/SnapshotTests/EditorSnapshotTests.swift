import BabylogCore
import XCTest
@testable import babylog

@MainActor
final class EditorSnapshotTests: XCTestCase {
    private func assertEditor(_ kind: EntryKind, file: StaticString = #filePath, testName: String = #function, line: UInt = #line,
                              where matches: (Entry) -> Bool = { _ in true }) throws {
        let fixture = try Fixture()
        let entry = try fixture.latest(kind, where: matches)
        assertScreen(fixture, file: file, testName: testName, line: line) { EntryEditorScreen(editing: entry) }
    }

    func testBreastfeed() throws { try assertEditor(.breastfeed) { $0.payload.endedAt != $0.payload.startedAt } }
    func testBreastfeedMoment() throws { try assertEditor(.breastfeed) { $0.payload.endedAt == $0.payload.startedAt } }
    func testPumping() throws { try assertEditor(.pumping) { $0.payload.endedAt != $0.payload.startedAt } }
    func testBottleFeed() throws { try assertEditor(.bottle) }
    func testDiaperChange() throws { try assertEditor(.diaper) }
    func testSleep() throws { try assertEditor(.sleep) }
    func testMeasurement() throws { try assertEditor(.measurement) }
    func testCustomEntry() throws { try assertEditor(.custom) }
    func testDose() throws { try assertEditor(.dose) }
    func testNote() throws { try assertEditor(.note) }

    func testNewMeasurement() throws {
        let fixture = try Fixture()
        assertScreen(fixture) {
            EntryEditorScreen(logging: .measurement(BabyMeasurement(at: Fixture.now, kind: .weight, value: 0)), for: fixture.baby.id)
        }
    }

    func testNewNote() throws {
        let fixture = try Fixture()
        assertScreen(fixture) {
            EntryEditorScreen(logging: .note(Note(at: Fixture.now)), for: fixture.baby.id)
        }
    }
}
