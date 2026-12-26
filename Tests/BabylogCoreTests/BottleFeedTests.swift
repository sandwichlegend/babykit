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

    @Test("Turning Start and end times on and off restores the original time for new and existing Bottle feeds")
    func toggleStartAndEndRestoresOriginalTime() {
        let now = utc(2026, 3, 10, 10, 7)
        var newBottle = BottleFeed(at: now)
        var unpicked: Date? = now
        var newEditor = BottleTimingEditor()

        newEditor.setTimed(true, on: &newBottle, isNew: true, unpickedStart: &unpicked)
        #expect(newBottle.start == utc(2026, 3, 10, 9, 52))
        #expect(newBottle.end == now)
        #expect(unpicked == utc(2026, 3, 10, 9, 52))

        newEditor.setTimed(false, on: &newBottle, isNew: true, unpickedStart: &unpicked)
        #expect(newBottle.at == now)
        #expect(newBottle.start == nil)
        #expect(newBottle.end == nil)
        #expect(unpicked == now)

        let pickedTime = utc(2026, 3, 10, 9, 30)
        var pickedNewBottle = BottleFeed(at: pickedTime)
        var pickedUnpicked: Date? = nil
        var pickedEditor = BottleTimingEditor()
        pickedEditor.setTimed(true, on: &pickedNewBottle, isNew: true, unpickedStart: &pickedUnpicked)
        pickedEditor.setTimed(false, on: &pickedNewBottle, isNew: true, unpickedStart: &pickedUnpicked)
        #expect(pickedNewBottle.at == pickedTime)
        #expect(pickedUnpicked == nil)

        let savedTime = utc(2026, 3, 10, 15, 0)
        var existingBottle = BottleFeed(at: savedTime)
        var existingUnpicked: Date? = nil
        var existingEditor = BottleTimingEditor()
        existingEditor.setTimed(true, on: &existingBottle, isNew: false, unpickedStart: &existingUnpicked)
        #expect(existingBottle.start == utc(2026, 3, 10, 14, 45))
        #expect(existingBottle.end == savedTime)
        existingEditor.setTimed(false, on: &existingBottle, isNew: false, unpickedStart: &existingUnpicked)
        #expect(existingBottle.at == savedTime)
        #expect(existingBottle.start == nil)
        #expect(existingBottle.end == nil)
        #expect(existingUnpicked == nil)
    }

    @Test("Turning Start and end times off keeps a picked start or end, and restores the original time if only length changed")
    func toggleStartAndEndKeepsPickedTimes() {
        let now = utc(2026, 3, 10, 10, 7)

        var startPicked = BottleFeed(at: now)
        var startUnpicked: Date? = now
        var startEditor = BottleTimingEditor()
        startEditor.setTimed(true, on: &startPicked, isNew: true, unpickedStart: &startUnpicked)
        let chosenStart = utc(2026, 3, 10, 9, 37)
        let afterStart = DateInterval(start: startPicked.start!, end: startPicked.end!).starting(at: chosenStart, endingBy: now)
        startUnpicked = nil
        startEditor.apply(afterStart, picked: .start, to: &startPicked)
        startEditor.setTimed(false, on: &startPicked, isNew: true, unpickedStart: &startUnpicked)
        #expect(startPicked.at == chosenStart)
        #expect(startPicked.start == nil)
        #expect(startPicked.end == nil)
        #expect(startUnpicked == nil)

        var bothPicked = BottleFeed(at: now)
        var bothUnpicked: Date? = now
        var bothEditor = BottleTimingEditor()
        bothEditor.setTimed(true, on: &bothPicked, isNew: true, unpickedStart: &bothUnpicked)
        let bothAfterStart = DateInterval(start: bothPicked.start!, end: bothPicked.end!).starting(at: utc(2026, 3, 10, 9, 20), endingBy: now)
        bothEditor.apply(bothAfterStart, picked: .start, to: &bothPicked)
        let bothAfterEnd = DateInterval(start: bothPicked.start!, end: bothPicked.end!).ending(at: utc(2026, 3, 10, 9, 45), endingBy: now)
        bothEditor.apply(bothAfterEnd, picked: .end, to: &bothPicked)
        bothEditor.setTimed(false, on: &bothPicked, isNew: true, unpickedStart: &bothUnpicked)
        #expect(bothPicked.at == utc(2026, 3, 10, 9, 20))
        #expect(bothUnpicked == nil)

        var endAfterAutoStart = BottleFeed(at: now)
        var endUnpicked: Date? = now
        var endEditor = BottleTimingEditor()
        endEditor.setTimed(true, on: &endAfterAutoStart, isNew: true, unpickedStart: &endUnpicked)
        let chosenEnd = utc(2026, 3, 10, 10, 2)
        let afterEnd = DateInterval(start: endAfterAutoStart.start!, end: endAfterAutoStart.end!).ending(at: chosenEnd, endingBy: now)
        endEditor.apply(afterEnd, picked: .end, to: &endAfterAutoStart)
        endEditor.setTimed(false, on: &endAfterAutoStart, isNew: true, unpickedStart: &endUnpicked)
        #expect(endAfterAutoStart.at == chosenEnd)
        #expect(endUnpicked == nil)

        var endBeforeAutoStart = BottleFeed(at: now)
        var earlierEndUnpicked: Date? = nil
        var earlierEndEditor = BottleTimingEditor()
        earlierEndEditor.setTimed(true, on: &endBeforeAutoStart, isNew: false, unpickedStart: &earlierEndUnpicked)
        let earlierEnd = utc(2026, 3, 10, 9, 30)
        let afterEarlierEnd = DateInterval(start: endBeforeAutoStart.start!, end: endBeforeAutoStart.end!).ending(at: earlierEnd, endingBy: now)
        earlierEndEditor.apply(afterEarlierEnd, picked: .end, to: &endBeforeAutoStart)
        earlierEndEditor.setTimed(false, on: &endBeforeAutoStart, isNew: false, unpickedStart: &earlierEndUnpicked)
        #expect(endBeforeAutoStart.at == earlierEnd)

        var lengthOnly = BottleFeed(at: now)
        var lengthUnpicked: Date? = now
        var lengthEditor = BottleTimingEditor()
        lengthEditor.setTimed(true, on: &lengthOnly, isNew: true, unpickedStart: &lengthUnpicked)
        let afterLength = DateInterval(start: lengthOnly.start!, end: lengthOnly.end!).lasting(20 * 60, endingBy: now)
        lengthEditor.apply(afterLength, picked: nil, to: &lengthOnly)
        lengthEditor.setTimed(false, on: &lengthOnly, isNew: true, unpickedStart: &lengthUnpicked)
        #expect(lengthOnly.at == now)
        #expect(lengthUnpicked == now)

        var alreadyTimed = BottleFeed(at: utc(2026, 3, 10, 8, 40), start: utc(2026, 3, 10, 8, 40), end: utc(2026, 3, 10, 9, 0))
        var alreadyTimedUnpicked: Date? = nil
        var alreadyTimedEditor = BottleTimingEditor()
        alreadyTimedEditor.setTimed(false, on: &alreadyTimed, isNew: false, unpickedStart: &alreadyTimedUnpicked)
        #expect(alreadyTimed.at == utc(2026, 3, 10, 8, 40))
        #expect(alreadyTimed.start == nil)
        #expect(alreadyTimed.end == nil)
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
