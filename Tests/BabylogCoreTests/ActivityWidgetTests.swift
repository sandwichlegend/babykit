import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("One activity widget")
struct ActivityWidgetTests {
    private let nine = utc(2026, 3, 10, 9)

    @Test("Breastfeed shows the next Side while idle, nothing before the first feed, and the running Side with its time")
    func breastfeedFace() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()

        let first = try phone.log.activityWidget(.breastfeed, for: baby.id)
        #expect(first.subject == .breastfeed(side: nil))
        #expect(first.clock == .none)
        #expect(first.command == .start(.side))

        try phone.log.startSide(.left, for: baby.id)
        phone.clock.advance(by: .seconds(600))
        let feed = try #require(try phone.log.endTimer(.side, for: baby.id))
        let idle = try phone.log.activityWidget(.breastfeed, for: baby.id)
        #expect(idle.subject == .breastfeed(side: .right))
        #expect(idle.clock == .since(nine))
        #expect(idle.latestEntryID == feed.id)

        try phone.log.startSide(.right, for: baby.id)
        let running = try phone.log.activityWidget(.breastfeed, for: baby.id)
        #expect(running.subject == .breastfeed(side: .right))
        #expect(running.clock.isRunning)
        #expect(running.command == .end(.side))
        #expect(running.sideCommand(.right) == .end(.side))
        #expect(running.sideCommand(.left) == .switchSide(.left))
    }

    @Test("The circular widget starts the Side it displayed even after another feed syncs")
    func displayedSide() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        try phone.log.startSide(.left, for: baby.id)
        phone.clock.advance(by: .seconds(300))
        try phone.log.endTimer(.side, for: baby.id)
        let shown = try phone.log.activityWidget(.breastfeed, for: baby.id)
        #expect(shown.subject == .breastfeed(side: .right))

        try phone.log.startSide(.right, for: baby.id)
        phone.clock.advance(by: .seconds(300))
        try phone.log.endTimer(.side, for: baby.id)
        #expect(try phone.log.nextSide(for: baby.id) == .left)
        try phone.log.perform(shown.command, expecting: shown.latestEntryID, for: baby.id)
        #expect(try phone.log.runningTimer(.side, for: baby.id)?.payload.runningBreast == .right)
    }

    @Test("Stop ends only the displayed nap when two devices have logged overlapping Sleeps")
    func overlappingStops() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let first = try phone.log.log(.sleep(Sleep(start: nine)), for: baby.id)
        phone.clock.advance(by: .seconds(60))
        let second = try phone.log.log(.sleep(Sleep(start: phone.log.now)), for: baby.id)

        try phone.log.perform(.end(.sleep), expecting: first.id, for: baby.id)
        #expect(try phone.log.runningEntries(for: baby.id).map(\.id) == [second.id])
    }

    @Test("A stale Stop button cannot end a new nap")
    func staleStop() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        _ = try phone.log.startSleep(for: baby.id)
        let shown = try phone.log.activityWidget(.sleep, for: baby.id)
        phone.clock.advance(by: .seconds(1800))
        try phone.log.endTimer(.sleep, for: baby.id)
        phone.clock.advance(by: .seconds(3600))
        _ = try phone.log.startSleep(for: baby.id)
        let nap = try #require(try phone.log.runningTimer(.sleep, for: baby.id))
        try phone.log.perform(shown.command, expecting: shown.latestEntryID, for: baby.id)
        #expect(try phone.log.runningTimer(.sleep, for: baby.id)?.id == nap.id)
    }

    @Test("A Side button switches the running Breastfeed without restarting it, and a second tap changes nothing")
    func breastfeedSides() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()

        try phone.log.perform(.startSide(.left), expecting: nil, for: baby.id)
        let shown = try phone.log.activityWidget(.breastfeed, for: baby.id)
        phone.clock.advance(by: .seconds(300))
        try phone.log.perform(shown.sideCommand(.right), expecting: shown.latestEntryID, for: baby.id)
        try phone.log.perform(shown.sideCommand(.right), expecting: shown.latestEntryID, for: baby.id)

        let feeds = try phone.log.entries(for: baby.id, kind: .breastfeed)
        #expect(feeds.count == 1)
        guard case .breastfeed(let feed) = feeds.first?.payload, let timer = feed.timing.timer else {
            Issue.record("expected a running Breastfeed")
            return
        }
        #expect(timer.sides.map(\.breast) == [.left, .right])
        #expect(feeds.first?.startedAt == nine)

        try phone.log.perform(.end(.side), expecting: shown.latestEntryID, for: baby.id)
        try phone.log.perform(.end(.side), expecting: shown.latestEntryID, for: baby.id)
        #expect(try phone.log.runningTimer(.side, for: baby.id) == nil)
    }

    @Test("Sleep reads awake since the last Sleep ended, and asleep while one runs")
    func sleepFace() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        #expect(try phone.log.activityWidget(.sleep, for: baby.id).clock == .none)

        try phone.log.perform(.start(.sleep), expecting: nil, for: baby.id)
        try phone.log.perform(.start(.sleep), expecting: nil, for: baby.id)
        let asleep = try phone.log.activityWidget(.sleep, for: baby.id)
        #expect(asleep.clock.isRunning)
        #expect(asleep.command == .end(.sleep))
        #expect(try phone.log.entries(for: baby.id, kind: .sleep).count == 1)

        phone.clock.advance(by: .seconds(3600))
        try phone.log.perform(.end(.sleep), expecting: asleep.latestEntryID, for: baby.id)
        let awake = try phone.log.activityWidget(.sleep, for: baby.id)
        #expect(awake.clock == .since(nine.addingTimeInterval(3600)))
        #expect(awake.command == .start(.sleep))
    }

    @Test("Both widgets count awake time from the latest end when Sleeps overlap")
    func lastWakeUp() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let wake = utc(2026, 3, 10, 8, 30)
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 6), end: wake)), for: baby.id)
        try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 7), end: utc(2026, 3, 10, 8))), for: baby.id)
        #expect(try phone.log.activityWidget(.sleep, for: baby.id).clock == .since(wake))
        #expect(try WidgetClock(phone.log.glance(for: baby.id).lastSleep) == .since(wake))
    }

    @Test("Pumping starts on Both")
    func pumping() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        #expect(try phone.log.activityWidget(.pumping, for: baby.id).command == .start(.pumping))

        try phone.log.perform(.start(.pumping), expecting: nil, for: baby.id)

        let running = try #require(try phone.log.runningTimer(.pumping, for: baby.id))
        #expect(TimerReading(running.payload)?.breast == .both)
        #expect(try phone.log.activityWidget(.pumping, for: baby.id).command == .end(.pumping))
    }

    @Test("A Diaper widget logs the last change's contents, Wet before the first, or the type a parent fixed")
    func diaperChoice() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        #expect(try phone.log.activityWidget(.diaper(.mostRecent), for: baby.id).command == .log(.diaper(.wet)))

        try phone.log.logDiaperChange(for: baby.id, contents: .both)

        #expect(try phone.log.activityWidget(.diaper(.mostRecent), for: baby.id).subject == .diaper(.both))
        #expect(try phone.log.activityWidget(.diaper(.fixed(.dirty)), for: baby.id).command == .log(.diaper(.dirty)))
    }

    @Test("A repeated tap before refresh logs nothing, but a different diaper button still logs")
    func repeatedTap() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let drawn = try phone.log.activityWidget(.diaper(.fixed(.wet)), for: baby.id)

        let first = try phone.log.perform(drawn.command, expecting: drawn.latestEntryID, for: baby.id)
        phone.clock.advance(by: .seconds(2))
        let second = try phone.log.perform(drawn.command, expecting: drawn.latestEntryID, for: baby.id)
        #expect(first.isLogged)
        #expect(second == .repeated)
        #expect(try phone.log.entries(for: baby.id, kind: .diaper).count == 1)

        try phone.log.perform(.log(.diaper(.dirty)), expecting: drawn.latestEntryID, for: baby.id)
        #expect(try phone.log.entries(for: baby.id, kind: .diaper).count == 2)

        let redrawn = try phone.log.activityWidget(.diaper(.fixed(.wet)), for: baby.id)
        #expect(try phone.log.perform(redrawn.command, expecting: redrawn.latestEntryID, for: baby.id).isLogged)
        #expect(try phone.log.entries(for: baby.id, kind: .diaper).count == 3)
    }

    @Test("A second tap while the checkmark is visible saves only one dose, even after refresh")
    func repeatedDoseAfterRefresh() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let med = try phone.log.createMedication(in: phone.family.id, name: "Example", unit: .drops)
        try phone.log.setDefaultDose(1, of: med.id, for: baby.id)
        for _ in 0..<2 {
            let face = try phone.log.activityWidget(.dose(med.id), for: baby.id)
            try phone.log.perform(face.command, expecting: face.latestEntryID, for: baby.id)
            phone.clock.advance(by: .seconds(1))
        }
        #expect(try phone.log.entries(for: baby.id, kind: .dose).count == 1)
    }

    @Test("A stale widget still logs once the last log is older than the repeat window")
    func staleWidgetLogs() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let drawn = try phone.log.activityWidget(.diaper(.fixed(.wet)), for: baby.id)
        try phone.log.logDiaperChange(for: baby.id, contents: .wet)

        phone.clock.advance(by: .seconds(60))

        #expect(try phone.log.perform(drawn.command, expecting: drawn.latestEntryID, for: baby.id).isLogged)
    }

    @Test("A Bottle widget logs the amount a parent set, or the last recorded one, and opens the editor with neither")
    func bottleAmount() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        #expect(try phone.log.activityWidget(.bottle(amount: nil), for: baby.id).command == .openEditor(.bottle))
        #expect(try phone.log.perform(.openEditor(.bottle), expecting: nil, for: baby.id) == .openEditor(.bottle))
        #expect(try phone.log.entries(for: baby.id, kind: .bottle).isEmpty)

        try phone.log.logBottleFeed(for: baby.id, amount: Volume(milliliters: 90))
        for invalid in [0.0, -1, .infinity] {
            let widget = try phone.log.activityWidget(.bottle(amount: Volume(milliliters: invalid)), for: baby.id)
            #expect(widget.command == .openEditor(.bottle))
        }
        let last = try phone.log.activityWidget(.bottle(amount: nil), for: baby.id)
        #expect(last.subject == .bottle(Volume(milliliters: 90)))

        let fixed = try phone.log.activityWidget(.bottle(amount: Volume(milliliters: 120)), for: baby.id)
        #expect(fixed.command == .log(.bottle(Volume(milliliters: 120))))
        let logged = try #require(try phone.log.perform(fixed.command, expecting: fixed.latestEntryID, for: baby.id).entry)
        guard case .bottle(let bottle) = logged.payload else {
            Issue.record("expected a Bottle feed")
            return
        }
        #expect(bottle.amount == Volume(milliliters: 120))
    }

    @Test("Megaliter-corrupted Bottle amounts open the editor from cached commands, widget settings, and persisted fallback")
    func corruptedBottleVolumeOpensEditor() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let oneMegaliter = Measurement(value: 1, unit: UnitVolume.megaliters).converted(to: .milliliters).value
        let corrupted = Volume(milliliters: 150 * oneMegaliter)

        let cachedCommand = try #require(WidgetCommand(storageKey: "log/bottle/150000000000"))
        #expect(cachedCommand == .openEditor(.bottle))
        #expect(WidgetCommand(storageKey: "log/bottle/500000000") == .openEditor(.bottle))
        #expect(WidgetCommand(storageKey: "log/bottle/150") == .log(.bottle(Volume(milliliters: 150))))
        #expect(try phone.log.perform(cachedCommand, expecting: nil, for: baby.id) == .openEditor(.bottle))
        #expect(try phone.log.perform(.log(.bottle(corrupted)), expecting: nil, for: baby.id) == .openEditor(.bottle))
        #expect(try phone.log.perform(.log(.bottle(Volume(milliliters: oneMegaliter))), expecting: nil, for: baby.id) == .openEditor(.bottle))
        #expect(try phone.log.entries(for: baby.id, kind: .bottle).isEmpty)

        let fixedCorrupted = try phone.log.activityWidget(.bottle(amount: corrupted), for: baby.id)
        #expect(fixedCorrupted.subject == .bottle(nil))
        #expect(fixedCorrupted.command == .openEditor(.bottle))

        let savedWrong = try phone.log.logBottleFeed(for: baby.id, amount: corrupted)
        let fallback = try phone.log.activityWidget(.bottle(amount: nil), for: baby.id)
        #expect(fallback.subject == .bottle(nil))
        #expect(fallback.command == .openEditor(.bottle))
        #expect(try phone.log.perform(.log(.bottle(corrupted)), expecting: savedWrong.id, for: baby.id) == .openEditor(.bottle))
        let storedEntries = try phone.log.entries(for: baby.id, kind: .bottle)
        #expect(storedEntries.count == 1)
        if case .bottle(let persisted) = storedEntries.first?.payload {
            #expect(persisted.amount == corrupted)
        } else {
            Issue.record("expected persisted Bottle feed to remain intact")
        }
    }

    @Test("A widget's Bottle amount offers sizes in the Member's unit and keeps the unit it was set in")
    func bottleAmountChoice() throws {
        let metric = BottleAmountChoice.suggested(for: .metric)
        #expect(metric.first == .mostRecent)
        #expect(metric.dropFirst().allSatisfy { if case .fixed(let amount) = $0 { amount.unit == .milliliters } else { false } })
        let imperial = BottleAmountChoice.suggested(for: .imperial)
        let fourAndAHalf = try #require(BottleAmount(4.5, .fluidOunces))
        #expect(imperial.contains(.fixed(fourAndAHalf)))
        #expect(imperial.dropFirst().allSatisfy { if case .fixed(let amount) = $0 { amount.unit == .fluidOunces } else { false } })

        let saved = try #require(BottleAmount(120, .milliliters))
        let restored = try #require(BottleAmountChoice(storageKey: BottleAmountChoice.fixed(saved).storageKey))
        #expect(restored == .fixed(saved))
        #expect(BottleAmountChoice.amount(chosen: restored, saved: nil) == Volume(milliliters: 120))
        let four = try #require(BottleAmount(4, .fluidOunces))
        let ounces = try #require(BottleAmountChoice(storageKey: BottleAmountChoice.fixed(four).storageKey))
        #expect(abs((BottleAmountChoice.amount(chosen: ounces, saved: nil)?.milliliters ?? 0) - 118.29) < 0.01)
        #expect(BottleAmountChoice(storageKey: BottleAmountChoice.mostRecent.storageKey) == .mostRecent)
        for bad in ["", "ml", "ml:0", "ml:-30", "floz:nan", "ml:1e30", "cup:2", "120"] {
            #expect(BottleAmountChoice(storageKey: bad) == nil)
        }

        #expect(BottleAmountChoice.matching("4.5 oz", units: .metric) == [.fixed(fourAndAHalf)])
        #expect(BottleAmountChoice.matching("120ml", units: .imperial) == [.fixed(saved)])
        #expect(BottleAmountChoice.matching("120", units: .metric).first == .fixed(saved))
        #expect(BottleAmountChoice.matching("4,5", units: .imperial).first == .fixed(fourAndAHalf))
        #expect(BottleAmountChoice.matching(" 4.5 fl oz ", units: .metric) == [.fixed(fourAndAHalf)])
        #expect(BottleAmountChoice.matching("4.5", units: .metric) == [.fixed(fourAndAHalf)])
        for bad in ["0", "-4", "cups", "0.2 ml", "4 cups", "2 3 oz", "120 litres", "120ml oz", "1.2 ml"] {
            #expect(BottleAmountChoice.matching(bad, units: .metric).isEmpty)
        }
    }

    @Test("Elapsed widgets refresh as the next displayed date turns a day old")
    func dayBoundary() {
        let yesterday = nine.addingTimeInterval(-24 * 60 * 60)
        #expect(WidgetClock.nextDayBoundary(after: nine, for: [yesterday, nine, yesterday.addingTimeInterval(60)]) == nine.addingTimeInterval(60))
        #expect(WidgetClock.nextDayBoundary(after: nine, for: [yesterday]) == nil)
    }

    @Test("The old WidgetKit picker delivered milliliters as ML on iOS 27")
    func legacyBottleUnits() {
        for unit in [UnitVolume.milliliters, .megaliters] {
            #expect(BottleAmountChoice.legacyVolume(Measurement(value: 150, unit: unit)) == Volume(milliliters: 150))
        }
        let ounces = BottleAmountChoice.legacyVolume(Measurement(value: 2.5, unit: .fluidOunces))
        #expect(ounces.value(in: .fluidOunces) == 2.5)
    }

    @Test("A widget placed before Bottle amount offered only ml and fl oz keeps its amount until a parent chooses another")
    func savedBottleAmount() throws {
        let saved = Volume(milliliters: 150)
        #expect(BottleAmountChoice.amount(chosen: nil, saved: saved) == saved)
        #expect(BottleAmountChoice.amount(chosen: .mostRecent, saved: saved) == nil)
        let chosen = try #require(BottleAmount(90, .milliliters))
        #expect(BottleAmountChoice.amount(chosen: .fixed(chosen), saved: saved) == Volume(milliliters: 90))
        for invalid in [0.0, -1, .infinity, .nan] {
            #expect(BottleAmountChoice.amount(chosen: nil, saved: Volume(milliliters: invalid)) == nil)
        }
        #expect(BottleAmountChoice.amount(chosen: nil, saved: nil) == nil)
    }

    @Test("A timed Custom category starts and stops, a plain Moment logs, and a counted one logs the widget's quantity")
    func custom() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let tummy = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)
        let bath = try phone.log.createCustomCategory(in: phone.family.id, name: "Bath", mode: .moment)
        let books = try phone.log.createCustomCategory(in: phone.family.id, name: "Books", mode: .moment, tracksNumber: true, unit: "books")

        try phone.log.perform(try phone.log.activityWidget(.custom(tummy.id, quantity: nil), for: baby.id).command, expecting: nil, for: baby.id)
        #expect(try phone.log.runningTimer(.custom(tummy.id), for: baby.id) != nil)
        #expect(try phone.log.activityWidget(.custom(tummy.id, quantity: nil), for: baby.id).command == .end(.custom(tummy.id)))

        #expect(try phone.log.activityWidget(.custom(bath.id, quantity: 3), for: baby.id).command == .log(.custom(bath.id, value: nil)))

        #expect(try phone.log.activityWidget(.custom(books.id, quantity: nil), for: baby.id).command == .openEditor(.custom(books.id)))
        let counted = try phone.log.activityWidget(.custom(books.id, quantity: 2), for: baby.id)
        #expect(counted.subject == .custom(books, quantity: 2))
        let logged = try #require(try phone.log.perform(counted.command, expecting: counted.latestEntryID, for: baby.id).entry)
        guard case .custom(let entry) = logged.payload else {
            Issue.record("expected a Custom entry")
            return
        }
        #expect(entry.value == 2)
        #expect(try phone.log.activityWidget(.custom(books.id, quantity: 2), for: baby.id).latestEntryID == logged.id)
    }

    @Test("A Medication widget logs only the Baby's saved Default dose, and opens the editor without one")
    func dose() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()
        let sky = try phone.addBaby("Sky")
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)

        let drawn = try phone.log.activityWidget(.dose(tylenol.id), for: robin.id)
        #expect(drawn.subject == .dose(tylenol, amount: 2.5))
        #expect(try phone.log.perform(drawn.command, expecting: drawn.latestEntryID, for: robin.id).isLogged)

        #expect(try phone.log.activityWidget(.dose(tylenol.id), for: sky.id).command == .openEditor(.dose(tylenol.id)))
    }

    @Test("A Dose shown before the Default dose changed opens the editor instead of giving the old amount")
    func doseChangedAfterDraw() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.setDefaultDose(2.5, of: tylenol.id, for: baby.id)
        let drawn = try phone.log.activityWidget(.dose(tylenol.id), for: baby.id)

        try phone.log.setDefaultDose(3, of: tylenol.id, for: baby.id)

        #expect(try phone.log.perform(drawn.command, expecting: drawn.latestEntryID, for: baby.id) == .openEditor(.dose(tylenol.id)))
        #expect(try phone.log.entries(for: baby.id, kind: .dose).isEmpty)
    }

    @Test("A Custom category or Medication that's deleted, Archived, or another Family's is unavailable and logs nothing")
    func unavailable() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let other = try phone.log.createFamily(named: "Grandma's", memberDisplayName: "Mum")
        let theirs = try phone.log.createCustomCategory(in: other.id, name: "Swim", mode: .moment)
        let theirMedication = try phone.log.createMedication(in: other.id, name: "Vitamin D", unit: .drops)
        let bath = try phone.log.createCustomCategory(in: phone.family.id, name: "Bath", mode: .moment)
        let tylenol = try phone.log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters)
        try phone.log.setDefaultDose(2.5, of: tylenol.id, for: baby.id)
        try phone.log.deleteCustomCategory(bath.id)
        try phone.log.archiveMedication(tylenol.id)

        for setting: ActivityWidgetSetting in [.custom(theirs.id, quantity: nil), .custom(bath.id, quantity: nil), .dose(theirMedication.id), .dose(tylenol.id)] {
            #expect(throws: WidgetError.unavailable) { try phone.log.activityWidget(setting, for: baby.id) }
        }
        #expect(throws: WidgetError.unavailable) {
            try phone.log.perform(.log(.custom(theirs.id, value: nil)), expecting: nil, for: baby.id)
        }
        #expect(throws: WidgetError.unavailable) {
            try phone.log.perform(.log(.dose(theirMedication.id, amount: 1)), expecting: nil, for: baby.id)
        }
        #expect(throws: WidgetError.unavailable) {
            try phone.log.perform(.openEditor(.custom(theirs.id)), expecting: nil, for: baby.id)
        }
        #expect(try phone.log.entries(for: baby.id).isEmpty)
    }

    @Test("A command reads back from the text a widget button carries", arguments: [
        WidgetCommand.start(.side), .start(.custom(CustomCategoryID(rawValue: "c1"))), .startSide(.right), .switchSide(.left), .end(.sleep), .end(.pumping),
        .log(.diaper(.both)), .log(.bottle(Volume(milliliters: 118.29))), .log(.custom(CustomCategoryID(rawValue: "c2"), value: nil)),
        .log(.custom(CustomCategoryID(rawValue: "c2"), value: 1.5)), .log(.dose(MedicationID(rawValue: "m1"), amount: 2.5)),
        .openEditor(.dose(MedicationID(rawValue: "m1"))),
    ])
    func storageKey(command: WidgetCommand) {
        #expect(WidgetCommand(storageKey: command.storageKey) == command)
    }

    @Test("Text that isn't a command reads as none", arguments: ["", "start/diaper", "log/bottle", "log/diaper/soggy", "side/both", "nap/sleep"])
    func badStorageKey(text: String) {
        #expect(WidgetCommand(storageKey: text) == nil)
    }
}

private extension WidgetOutcome {
    var entry: Entry? {
        if case .logged(let entry) = self { entry } else { nil }
    }

    var isLogged: Bool { entry != nil }
}
