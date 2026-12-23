import BabylogCore
import Foundation
import Testing

@Suite("App links")
struct AppLinkTests {
    static let links: [AppLink] = (QuickAction.builtIn + [.custom(CustomCategoryID(rawValue: "medicine"))])
        .map { .newEntry($0, BabyID(rawValue: "baby-1")) }
        + [
            .newEntry(.dose(MedicationID(rawValue: "vit-d")), BabyID(rawValue: "baby-1")),
            .editEntry(EntryID(rawValue: "entry-42"), BabyID(rawValue: "baby-1")),
            .chooseNewEntry(BabyID(rawValue: "baby-1")),
            .act(.diaper, BabyID(rawValue: "baby-1"), diaper: .both),
        ]

    @Test("A link reads back from the URL it writes under each channel's scheme", arguments: ["babykit", "babykit-dev"])
    func roundTrip(scheme: String) throws {
        for link in Self.links {
            let url = link.url(scheme: scheme)
            #expect(url.scheme == scheme)
            #expect(AppLink(url, scheme: scheme) == link)
        }
    }

    @Test("A Measurement link keeps the URL earlier builds wrote")
    func measurementURL() {
        #expect(AppLink.newEntry(.measurement, BabyID(rawValue: "baby-1")).url(scheme: "babykit").absoluteString == "babykit://log/measurement?baby=baby-1")
    }

    @Test("Incomplete entry links and unknown add paths open nothing")
    func malformedEntryLinks() {
        for path in ["entry?baby=robin", "entry/entry-1?baby=", "entry/entry-1", "add/extra?baby=robin", "add"] {
            #expect(AppLink(URL(string: "babykit://\(path)")!, scheme: "babykit") == nil)
        }
    }

    @MainActor
    @Test("Edit links resolve only live entries for the specified baby")
    func editTarget() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby("Robin")
        let wren = try phone.addBaby("Wren")
        let change = try phone.log.logDiaperChange(for: robin.id, contents: .wet)

        #expect(try phone.log.entryToEdit(change.id, for: robin.id) == change)
        #expect(try phone.log.entryToEdit(change.id, for: wren.id) == nil)
        #expect(try phone.log.entryToEdit(EntryID(), for: robin.id) == nil)
        try phone.log.deleteEntry(change.id)
        #expect(try phone.log.entryToEdit(change.id, for: robin.id) == nil)
    }

    @Test("A link from the other channel's scheme opens nothing")
    func otherChannel() {
        for link in Self.links {
            #expect(AppLink(link.url(scheme: "babykit"), scheme: "babykit-dev") == nil)
            #expect(AppLink(link.url(scheme: "babykit-dev"), scheme: "babykit") == nil)
        }
    }
}
