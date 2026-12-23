import SwiftUI
import XCTest
@testable import babylog

final class ChartBarCapTests: XCTestCase {
    func testOnlyTheCappedEndIsRounded() {
        XCTAssertEqual(ChartBarCap.top.cornerRadii, RectangleCornerRadii(topLeading: 5, topTrailing: 5))
        XCTAssertEqual(ChartBarCap.bottom.cornerRadii, RectangleCornerRadii(bottomLeading: 5, bottomTrailing: 5))
        XCTAssertEqual(ChartBarCap.none.cornerRadii, RectangleCornerRadii())
    }

    func testTheTopmostPartCapsAFullStack() {
        XCTAssertEqual(ChartBarCap.stacked([2, 1, 3]), [.none, .none, .top])
    }

    func testTheLastPartWithAValueCapsAStackWithEmptyPartsAboveIt() {
        XCTAssertEqual(ChartBarCap.stacked([4, 0]), [.top, .none])
        XCTAssertEqual(ChartBarCap.stacked([0, 2, 0]), [.none, .top, .none])
    }

    func testAnEmptyDayHasNoCap() {
        XCTAssertEqual(ChartBarCap.stacked([0, 0]), [.none, .none])
    }
}
