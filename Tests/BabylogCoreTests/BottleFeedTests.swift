import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Bottle feeds")
struct BottleFeedTests {
    @Test("A new Bottle feed starts with the Family default contents")
    func contentsDefault() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        #expect(try phone.log.newBottleFeed(for: baby.id).contents == nil)

        try phone.log.updateFamily(phone.family.id) { $0.settings.bottleContentsDefault = .formula }

        let bottle = try phone.log.newBottleFeed(for: baby.id)
        #expect(bottle.contents == .formula)
        #expect(bottle.at == phone.clock.now)
    }

    @Test("A new Bottle feed starts at the amount of this Baby's last Bottle feed, and twins keep their own")
    func amountPrefillPerBaby() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try phone.addBaby("Robin")
        let wren = try phone.addBaby("Wren")
        #expect(try phone.log.newBottleFeed(for: robin.id).amount == nil)

        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 6), amount: Volume(milliliters: 90))), for: robin.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 8), amount: Volume(milliliters: 120))), for: robin.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 8, 30), amount: Volume(milliliters: 60))), for: wren.id)
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 7), amount: Volume(milliliters: 150))), for: robin.id)

        #expect(try phone.log.newBottleFeed(for: robin.id).amount == Volume(milliliters: 120))
        #expect(try phone.log.newBottleFeed(for: wren.id).amount == Volume(milliliters: 60))
    }

    @Test("A Bottle feed saves with no amount, and the next one still starts at the last amount recorded")
    func savingWithNoAmount() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 6), amount: Volume(milliliters: 100))), for: baby.id)

        let logged = try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 8), contents: .breastMilk)), for: baby.id)

        #expect(try phone.log.entry(logged.id)?.payload == .bottle(BottleFeed(at: utc(2026, 3, 10, 8), contents: .breastMilk)))
        #expect(try phone.log.newBottleFeed(for: baby.id).amount == Volume(milliliters: 100))
    }

    @Test("A Bottle feed keeps its start and end times")
    func startAndEnd() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()
        let bottle = BottleFeed(at: utc(2026, 3, 10, 7), amount: Volume(milliliters: 80), contents: .mixed, start: utc(2026, 3, 10, 7), end: utc(2026, 3, 10, 7, 20))

        let logged = try phone.log.log(.bottle(bottle), for: baby.id)

        let entry = try #require(try phone.log.entry(logged.id))
        #expect(entry.payload == .bottle(bottle))
        #expect(entry.startedAt == utc(2026, 3, 10, 7))
    }

    @Test("A deleted Bottle feed no longer sets the next amount")
    func deletedBottleIgnored() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let baby = try phone.addBaby()
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 6), amount: Volume(milliliters: 100))), for: baby.id)
        let mistake = try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 8), amount: Volume(milliliters: 400))), for: baby.id)

        try phone.log.updateEntry(mistake.id) { $0.deletedAt = utc(2026, 3, 10, 9) }

        #expect(try phone.log.newBottleFeed(for: baby.id).amount == Volume(milliliters: 100))
    }
}
