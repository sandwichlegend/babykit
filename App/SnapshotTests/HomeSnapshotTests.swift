import BabylogCore
import SwiftUI
import XCTest
@testable import babylog

@MainActor
final class HomeSnapshotTests: XCTestCase {
    func testComfortable() throws {
        let fixture = try Fixture(logListStyle: .comfortable)
        assertScreen(fixture, height: .tall(1800)) { HomeScreen(baby: fixture.baby) }
    }

    func testCompact() throws {
        let fixture = try Fixture(logListStyle: .compact)
        assertScreen(fixture, height: .tall(1800)) { HomeScreen(baby: fixture.baby) }
    }

    func testStandardCompactQuickActions() throws {
        let fixture = try Fixture()
        assertScreen(fixture) {
            HomeScreen(baby: fixture.baby)
                .environment(\.outfitLook, OutfitLook(surface: .standard, quickActions: .compact))
        }
    }

    func testChaptersBySleep() throws {
        let fixture = try Fixture()
        fixture.model.homeChapterAnchor = .sleep
        assertScreen(fixture, height: .tall(1800)) { HomeScreen(baby: fixture.baby) }
    }

    func testRunningTimer() throws {
        let fixture = try Fixture(.running)
        assertScreen(fixture) { MainTabView(baby: fixture.baby) }
    }

    func testPausedTimer() throws {
        let fixture = try Fixture(.running)
        let running = try XCTUnwrap(try fixture.store.runningEntries(for: fixture.baby.id).first)
        _ = try fixture.store.perform(.end, on: running.id)
        assertScreen(fixture) { MainTabView(baby: fixture.baby) }
    }

    func testEmpty() throws {
        let fixture = try Fixture(.empty)
        assertScreen(fixture) { HomeScreen(baby: fixture.baby) }
    }

    func testQuickActionsEditor() throws {
        let fixture = try Fixture()
        assertScreen(fixture) { QuickActionsEditor() }
    }

    func testOverlappingSleeps() throws {
        let fixture = try Fixture()
        let now = fixture.store.now
        _ = try fixture.store.log(.sleep(Sleep(start: now - 50 * 60, end: now - 10 * 60)), for: fixture.baby.id)
        _ = try fixture.store.log(.sleep(Sleep(start: now - 30 * 60)), for: fixture.baby.id)
        assertScreen(fixture, height: .tall(1800)) { MainTabView(baby: fixture.baby) }
    }
}
