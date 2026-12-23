import BabylogCore
import SwiftUI
import XCTest
@testable import babylog

@MainActor
final class SettingsSnapshotTests: XCTestCase {
    func testSettings() throws {
        let fixture = try Fixture()
        assertScreen(fixture, height: .tall(2600)) { SettingsScreen() }
    }

    func testFamily() throws {
        let fixture = try Fixture()
        assertScreen(fixture, height: .tall(1250)) { NavigationStack { FamilySettingsScreen() } }
    }

    func testActions() throws {
        let fixture = try Fixture()
        assertScreen(fixture, height: .tall(1200)) { NavigationStack { ActionsSettingsScreen() } }
    }

    func testWatchSettings() throws {
        let fixture = try Fixture()
        assertScreen(fixture, height: .tall(1060)) { NavigationStack { WatchSettingsScreen() } }
    }

    func testAppearance() throws {
        let fixture = try Fixture()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "snapshots"))
        defaults.set(OutfitCloset().rawValue, forKey: OutfitCloset.storageKey)
        assertScreen(fixture, height: .tall(2630)) {
            NavigationStack { AppearanceSettingsScreen() }
                .defaultAppStorage(defaults)
        }
    }

    func testAppearanceStandard() throws {
        let fixture = try Fixture()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "snapshots"))
        var closet = OutfitCloset()
        closet.preferences.style = .standard
        defaults.set(closet.rawValue, forKey: OutfitCloset.storageKey)
        assertScreen(fixture, height: .tall(1510)) {
            NavigationStack { AppearanceSettingsScreen() }
                .defaultAppStorage(defaults)
                .environment(\.outfitLook, closet.look(for: fixture.baby.id, reduceTransparency: false))
        }
    }

    func testMedications() throws {
        let fixture = try Fixture()
        assertScreen(fixture) { NavigationStack { MedicationsSettingsScreen() } }
    }

    func testMedicationEditor() throws {
        let fixture = try Fixture()
        let item = try XCTUnwrap(try fixture.store.medicationList(in: fixture.model.familyID).current.first)
        let draft = try fixture.store.medicationDraft(editing: item.id, in: fixture.model.familyID)
        assertScreen(fixture) { MedicationEditorScreen(item: item, draft: draft) }
    }

    func testCustomCategoryEditor() throws {
        let fixture = try Fixture()
        let category = try XCTUnwrap(fixture.model.customCategories.first)
        assertScreen(fixture) { CustomCategoryEditorScreen(editing: category) }
    }

    func testEditBaby() throws {
        let fixture = try Fixture()
        assertScreen(fixture) { BabyEditorScreen(editing: fixture.baby, now: Fixture.now) }
    }

    func testAddBaby() throws {
        let fixture = try Fixture()
        assertScreen(fixture) { BabyEditorScreen(id: BabyID(rawValue: "snapshot-new-baby"), now: Fixture.now) }
    }

    func testTrash() throws {
        let fixture = try Fixture()
        assertScreen(fixture) { NavigationStack { TrashScreen() } }
    }

    func testImport() throws {
        let fixture = try Fixture()
        assertScreen(fixture) { ImportScreen(now: Fixture.now) }
    }
}
