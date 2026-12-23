import BabylogCore
import XCTest
@testable import babylog

final class WidgetLinkTests: XCTestCase {
    private let robin = BabyID(rawValue: "robin")

    func testOnlyRecentConfirmedLogsHaveAReceipt() throws {
        let suite = "WidgetLinkTests.receipt"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let expiry = Date(timeIntervalSinceReferenceDate: 100)
        let before = expiry.addingTimeInterval(-1)
        let entry = EntryID()
        let command = WidgetCommand.log(.diaper(.wet)).storageKey

        XCTAssertNil(WidgetLogReceipt.current(at: before, in: defaults))
        WidgetLogReceipt(entry: entry, command: command, expires: expiry).save(in: defaults)
        let receipt = try XCTUnwrap(WidgetLogReceipt.current(at: before, in: defaults))
        XCTAssertEqual(receipt.entry, entry)
        XCTAssertEqual(receipt.command, command)
        XCTAssertEqual(receipt.hideCheckmark(after: expiry.addingTimeInterval(-6)), expiry.addingTimeInterval(-4))
        XCTAssertEqual(receipt.hideCheckmark(after: before), expiry)
        XCTAssertNil(WidgetLogReceipt.current(at: expiry, in: defaults))
    }

    func testWidgetsWearEachBabysOutfitOnceShared() {
        let suite = "WidgetLinkTests.closet"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        var closet = OutfitCloset()
        closet[robin] = BabyOutfit(outfit: .tulip, placement: .fullPrint)
        XCTAssertEqual(WidgetSurface(OutfitCloset.shared(in: defaults), baby: robin), .outfit(.duck, .gradientPrint))

        XCTAssertTrue(closet.share(in: defaults))
        XCTAssertFalse(closet.share(in: defaults), "An unchanged closet shouldn't redraw the widgets")
        XCTAssertEqual(WidgetSurface(OutfitCloset.shared(in: defaults), baby: robin), .outfit(.tulip, .fullPrint))

        closet.preferences.style = .standard
        XCTAssertTrue(closet.share(in: defaults))
        XCTAssertEqual(WidgetSurface(OutfitCloset.shared(in: defaults), baby: robin), .standard)
    }
}
