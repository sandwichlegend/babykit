import BabylogCore
import XCTest
@testable import babylog

@MainActor
final class TabSnapshotTests: XCTestCase {
    func testData() throws {
        let fixture = try Fixture()
        assertScreen(fixture, height: .tall(2400)) { DataScreen(baby: fixture.baby) }
    }

    func testHighlightDetail() throws {
        let fixture = try Fixture(.insights)
        let highlight = try XCTUnwrap(fixture.model.insights.highlight)
        assertScreen(fixture, height: .tall(1800)) {
            HighlightDetailSheet(highlight: highlight, baby: fixture.baby, then: { _ in })
        }
    }

    func testAskAboutHighlight() throws {
        let fixture = try Fixture(.insights)
        let highlight = try XCTUnwrap(fixture.model.insights.highlight)
        assertScreen(fixture, height: .tall(1200)) {
            AskSheet(baby: fixture.baby, controller: fixture.model.makeAskController(for: fixture.baby, seedHighlight: highlight))
        }
    }

    func testGrowth() throws {
        let fixture = try Fixture()
        assertScreen(fixture, height: .tall(1800)) { GrowthScreen(baby: fixture.baby) }
    }
}
