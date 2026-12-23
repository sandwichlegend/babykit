import BabylogCore
import SwiftUI
import XCTest
@testable import babylog

@MainActor
final class LayoutSnapshotTests: XCTestCase {
    private static let duoOuter = CGSize(width: 466, height: 678)
    private static let duoUpright = CGSize(width: 669, height: 951)
    private static let duoSideways = CGSize(width: 951, height: 669)
    private static let rail: CGFloat = 84
    private static let padLandscape = CGSize(width: 1194, height: 834)
    private static let padPortrait = CGSize(width: 834, height: 1194)

    func testDuoOuterHome() throws {
        let fixture = try Fixture(.running)
        assertScreen(fixture, windowSize: Self.duoOuter, sideRailInset: Self.rail) { MainTabView(baby: fixture.baby) }
    }

    func testDuoOuterData() throws {
        let fixture = try Fixture()
        assertScreen(fixture, windowSize: Self.duoOuter, sideRailInset: Self.rail) { shell(fixture, showing: .data) }
    }

    func testDuoOuterGrowth() throws {
        let fixture = try Fixture()
        assertScreen(fixture, windowSize: Self.duoOuter, sideRailInset: Self.rail) { shell(fixture, showing: .growth) }
    }

    func testDuoUprightHome() throws {
        let fixture = try Fixture(.running)
        assertScreen(fixture, windowSize: Self.duoUpright) { MainTabView(baby: fixture.baby) }
    }

    func testDuoUprightData() throws {
        let fixture = try Fixture()
        assertScreen(fixture, windowSize: Self.duoUpright) { shell(fixture, showing: .data) }
    }

    func testDuoUprightGrowth() throws {
        let fixture = try Fixture()
        assertScreen(fixture, windowSize: Self.duoUpright) { shell(fixture, showing: .growth) }
    }

    func testDuoSidewaysSplitData() throws {
        let fixture = try Fixture(.running)
        assertScreen(fixture, windowSize: Self.duoSideways, sideRailInset: Self.rail) { MainTabView(baby: fixture.baby) }
    }

    func testDuoSidewaysSplitGrowth() throws {
        let fixture = try Fixture(.running)
        assertScreen(fixture, windowSize: Self.duoSideways, sideRailInset: Self.rail) { shell(fixture, showing: .growth) }
    }

    func testDuoSidewaysFullScreen() throws {
        let fixture = try Fixture(.running)
        assertScreen(fixture, windowSize: Self.duoSideways, sideRailInset: Self.rail) { fullScreen(fixture) }
    }

    func testPadPortraitData() throws {
        let fixture = try Fixture(.running)
        assertScreen(fixture, windowSize: Self.padPortrait) { shell(fixture, showing: .data) }
    }

    func testPadLandscapeHome() throws {
        let fixture = try Fixture(.running)
        assertScreen(fixture, windowSize: Self.padLandscape) { MainTabView(baby: fixture.baby) }
    }

    func testPadLandscapeGrowthFullPrint() throws {
        let fixture = try Fixture()
        assertScreen(fixture, windowSize: Self.padLandscape) {
            shell(fixture, showing: .growth)
                .environment(\.outfitLook, OutfitLook(surface: .outfit(.duck, placement: .fullPrint, material: .system, tint: .matchOutfit)))
        }
    }

    private func fullScreen(_ fixture: Fixture) -> some View {
        MainTabView(baby: fixture.baby, initialNavigation: NavigationState(lastTouchedInSplit: .data, isDetailFullScreen: true))
    }

    private func shell(_ fixture: Fixture, showing pane: DetailPane) -> some View {
        MainTabView(baby: fixture.baby, initialNavigation: NavigationState(selectedTab: pane.section, splitDetail: pane))
    }
}
