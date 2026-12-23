import BabylogCore
import SwiftUI
import XCTest
@testable import babylog

final class OutfitLookTests: XCTestCase {
    private let robin = BabyID(rawValue: "robin")
    private let wren = BabyID(rawValue: "wren")

    private let preStyleClosetJSON = """
        {"preferences":{"material":"clear","tint":"ocean","quickActions":"compact","settings":"grouped"},
         "worn":{"robin":{"outfit":"berry","placement":"allOver"},"wren":{"outfit":"cloud","placement":"gradient"}}}
        """

    func testLegacyClosetIgnoresRetiredSettingsLayoutAndKeepsOutfits() throws {
        let closet = try XCTUnwrap(OutfitCloset(rawValue: preStyleClosetJSON))

        XCTAssertEqual(closet.preferences, OutfitPreferences(style: .outfits, material: .clear, tint: .ocean, quickActions: .compact))
        XCTAssertEqual(closet[robin], BabyOutfit(outfit: .berry, placement: .fullPrint))
        XCTAssertEqual(closet[wren], BabyOutfit(outfit: .cloud, placement: .gradientColor))
    }

    func testUnknownStyleFallsBackToOutfits() throws {
        let closet = try XCTUnwrap(OutfitCloset(rawValue: #"{"preferences":{"style":"neon"},"worn":{}}"#))

        XCTAssertEqual(closet.preferences.style, .outfits)
    }

    func testOnboardingOutfitAppliesToNewBabiesWithoutReplacingIndividualChoices() throws {
        var closet = OutfitCloset()
        closet[nil].outfit = .berry
        for placement in OutfitPlacement.allCases {
            closet[nil].placement = placement
            let restored = try XCTUnwrap(OutfitCloset(rawValue: closet.rawValue))
            XCTAssertEqual(restored[robin], BabyOutfit(outfit: .berry, placement: placement))
            XCTAssertEqual(WidgetSurface(restored, baby: robin), .outfit(.berry, placement))
        }

        closet[robin].outfit = .cloud
        XCTAssertEqual(closet[wren].outfit, .berry)
        XCTAssertEqual(closet[robin].outfit, .cloud)
    }

    func testStandardSetsOutfitsAsideAndOutfitsRestoresThem() throws {
        var closet = try XCTUnwrap(OutfitCloset(rawValue: preStyleClosetJSON))
        let before = closet.look(for: robin, reduceTransparency: false)

        closet.preferences.style = .standard
        let standard = try XCTUnwrap(OutfitCloset(rawValue: closet.rawValue)).look(for: robin, reduceTransparency: false)
        XCTAssertTrue(standard.isStandard)
        XCTAssertNil(standard.activeOutfit)
        XCTAssertEqual(standard.summaryTitle, "Standard")

        closet.preferences.style = .outfits
        let restored = try XCTUnwrap(OutfitCloset(rawValue: closet.rawValue))
        XCTAssertEqual(restored.look(for: robin, reduceTransparency: false), before)
        XCTAssertEqual(restored[robin], BabyOutfit(outfit: .berry, placement: .fullPrint))
        XCTAssertEqual(restored[wren], BabyOutfit(outfit: .cloud, placement: .gradientColor))
        XCTAssertEqual(before.activeOutfit, .berry)
        XCTAssertEqual(before.summaryTitle, "Berry patch")
    }

    func testEntryGlowFollowsStyleUntilChosen() throws {
        var closet = try XCTUnwrap(OutfitCloset(rawValue: preStyleClosetJSON))
        XCTAssertTrue(closet.look(for: robin, reduceTransparency: false).showsEntryGlow)
        closet.preferences.style = .standard
        XCTAssertFalse(closet.look(for: robin, reduceTransparency: false).showsEntryGlow)

        for enabled in [true, false] {
            closet.preferences.entryColorGlow = enabled
            var restored = try XCTUnwrap(OutfitCloset(rawValue: closet.rawValue))
            for style in AppearanceStyle.allCases {
                restored.preferences.style = style
                XCTAssertEqual(restored.look(for: wren, reduceTransparency: false).showsEntryGlow, enabled)
            }
        }
    }

    func testLightingTitlesAndSchemesKeepSavedValues() {
        XCTAssertEqual(DesignLighting.storageKey, "comparisonLighting")
        XCTAssertEqual(DesignLighting.allCases.map(\.title), ["System", "Light", "Dark"])
        XCTAssertEqual(DesignLighting.allCases.map(\.scheme), [nil, .light, .dark])
        XCTAssertEqual(DesignLighting.allCases.map(\.rawValue), ["System", "Day", "Night"])
    }

    func testReduceTransparencyMakesOutfitsOpaqueAndLeavesStandardAlone() {
        var closet = OutfitCloset()
        closet.preferences.material = .clear
        closet[robin] = BabyOutfit(outfit: .tulip, placement: .gradientPrint)

        XCTAssertEqual(
            closet.look(for: robin, reduceTransparency: true).surface,
            .outfit(.tulip, placement: .gradientPrint, material: .opaque, tint: .matchOutfit)
        )

        closet.preferences.style = .standard
        XCTAssertEqual(closet.look(for: robin, reduceTransparency: true).surface, .standard)
    }
}
