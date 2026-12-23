import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Quick action long-press and Side buttons")
struct QuickLogTests {
    private let nine = utc(2026, 3, 10, 9)

    private func style(_ change: (inout LoggingStyle) -> Void = { _ in }) -> LoggingStyle {
        var style = LoggingStyle()
        change(&style)
        return style
    }

    @Test("Long-pressing Breastfeed on timer starts a timer on the suggested Side")
    func breastfeedTimer() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        try phone.log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 6), sides: [.left, .right]))), for: baby.id)

        let log = try phone.log.longPress(.breastfeed, style: style(), for: baby.id)

        #expect(log == .startTimer(.breastfeed(Breastfeed(sides: [Side(breast: .right, start: nine)]))))
    }

    @Test("Long-pressing Breastfeed on Moment logs a Moment on the suggested Side, Left before the first one")
    func breastfeedMoment() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()

        let log = try phone.log.longPress(.breastfeed, style: style { $0[.breastfeed] = .moment }, for: baby.id)

        #expect(log == .log(.breastfeed(Breastfeed(.moment(at: nine, sides: [.left])))))
    }

    @Test("Long-pressing a Moment-style Breastfeed or Pumping while a timer of that kind runs starts a timer, so the conflict prompt shows")
    func momentWhileRunning() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let moments = style { $0[.breastfeed] = .moment; $0[.pumping] = .moment }
        _ = try phone.log.startBreastfeed(for: baby.id, on: .left, at: utc(2026, 3, 10, 8, 50))

        #expect(try phone.log.longPress(.breastfeed, style: moments, for: baby.id)
            == .startTimer(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: nine)]))))
        #expect(try phone.log.longPress(.pumping, style: moments, for: baby.id)
            == .log(.pumping(PumpingSession(.moment(at: nine, sides: [.both])))))

        _ = try phone.log.startPumping(for: baby.id, on: .left, at: utc(2026, 3, 10, 8, 55))

        #expect(try phone.log.longPress(.pumping, style: moments, for: baby.id)
            == .startTimer(.pumping(PumpingSession(sides: [Side(breast: .both, start: nine)]))))
    }

    @Test("Long-pressing Pumping starts on Both, or logs a Moment on Both")
    func pumping() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()

        #expect(try phone.log.longPress(.pumping, style: style(), for: baby.id)
            == .startTimer(.pumping(PumpingSession(sides: [Side(breast: .both, start: nine)]))))
        #expect(try phone.log.longPress(.pumping, style: style { $0[.pumping] = .moment }, for: baby.id)
            == .log(.pumping(PumpingSession(.moment(at: nine, sides: [.both])))))
    }

    @Test("Long-pressing Sleep starts a Sleep")
    func sleep() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()

        #expect(try phone.log.longPress(.sleep, style: style(), for: baby.id) == .startTimer(.sleep(Sleep(start: nine))))
    }

    @Test("Long-pressing a timed Custom category follows the Logging style, and a Moment category logs one now")
    func custom() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let tummyTime = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)
        let medicine = try phone.log.createCustomCategory(in: phone.family.id, name: "Medicine", mode: .moment)

        #expect(try phone.log.longPress(.custom(tummyTime.id), style: style(), for: baby.id)
            == .startTimer(.custom(CustomEntry(categoryID: tummyTime.id, timing: .timed(start: nine, end: nil)))))
        #expect(try phone.log.longPress(.custom(tummyTime.id), style: style { $0[.custom(tummyTime.id)] = .moment }, for: baby.id)
            == .log(.custom(CustomEntry(categoryID: tummyTime.id, timing: .moment(at: nine)))))
        #expect(try phone.log.longPress(.custom(medicine.id), style: style(), for: baby.id)
            == .log(.custom(CustomEntry(categoryID: medicine.id, timing: .moment(at: nine)))))
    }

    @Test("Log now on a Moment Custom category logs the Entry its long-press logs, and opens the editor for a timer")
    func logNowCustom() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let medicine = try phone.log.createCustomCategory(in: phone.family.id, name: "Medicine", mode: .moment)
        let tummyTime = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)

        let longPress = try phone.log.longPress(.custom(medicine.id), style: style(), for: baby.id)
        let logged = try #require(try phone.log.logNow(.custom(medicine.id), style: style(), for: baby.id).entry)

        #expect(longPress == .log(logged.payload))
        #expect(try phone.log.logNow(.custom(tummyTime.id), style: style(), for: baby.id) == .openEditor)
        #expect(try phone.log.entries(for: baby.id, kind: .custom).map(\.id) == [logged.id])
    }

    @Test("Log now logs nothing for a deleted Custom category or a missing Baby")
    func logNowFailsSafely() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let medicine = try phone.log.createCustomCategory(in: phone.family.id, name: "Medicine", mode: .moment)

        #expect(throws: StoreError.notFound(.baby, id: "gone")) {
            try phone.log.logNow(.custom(medicine.id), style: style(), for: BabyID(rawValue: "gone"))
        }
        try phone.log.deleteCustomCategory(medicine.id)
        #expect(throws: StoreError.notFound(.customCategory, id: medicine.id.rawValue)) {
            try phone.log.logNow(.custom(medicine.id), style: style(), for: baby.id)
        }
        #expect(try phone.log.entries(for: baby.id, kind: .custom).isEmpty)
    }

    @Test("Long-pressing Bottle feed logs one with the last amount and the Family default contents")
    func bottle() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        try phone.log.updateFamily(phone.family.id) { $0.settings.bottleContentsDefault = .formula }
        try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 6), amount: Volume(milliliters: 90))), for: baby.id)

        #expect(try phone.log.longPress(.bottle, style: style(), for: baby.id)
            == .log(.bottle(BottleFeed(at: nine, amount: Volume(milliliters: 90), contents: .formula))))
    }

    @Test("Long-pressing Diaper change logs the Family default, else the last Diaper change's contents, else Wet")
    func diaperFallback() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        let longPress = { try phone.log.longPress(.diaper, style: style(), for: baby.id) }

        #expect(try longPress() == .log(.diaper(DiaperChange(at: nine, contents: .wet))))

        try phone.log.logDiaperChange(for: baby.id, contents: .dirty, at: utc(2026, 3, 10, 8))
        #expect(try longPress() == .log(.diaper(DiaperChange(at: nine, contents: .dirty))))

        try phone.log.updateFamily(phone.family.id) { $0.settings.diaperContentsDefault = .both }
        #expect(try longPress() == .log(.diaper(DiaperChange(at: nine, contents: .both))))
    }

    @Test("Long-pressing Measurement opens the editor, as a tap does")
    func measurement() throws {
        let phone = try Phone()
        let baby = try phone.addBaby()

        #expect(try phone.log.longPress(.measurement, style: style(), for: baby.id) == .openEditor)
    }

    @Test("Breastfeed shows Left and Right; Pumping shows Both, Left, and Right; other kinds show none")
    func sideButtons() {
        #expect(QuickAction.breastfeed.sides(style: style()) == [.breastfeed(.left), .breastfeed(.right)])
        #expect(QuickAction.pumping.sides(style: style()) == [.pumping(.both), .pumping(.left), .pumping(.right)])
        #expect(QuickAction.sleep.sides(style: style()).isEmpty)
        #expect(QuickAction.diaper.sides(style: style()).isEmpty)
    }

    @Test("A Side button starts that Side, or logs it as a Moment, when nothing of its kind runs")
    func sideButtonWithNothingRunning() {
        #expect(QuickSide.breastfeed(.right).tap(running: nil, style: style(), at: nine)
            == .startTimer(.breastfeed(Breastfeed(sides: [Side(breast: .right, start: nine)]))))
        #expect(QuickSide.pumping(.left).tap(running: nil, style: style { $0[.pumping] = .moment }, at: nine)
            == .log(.pumping(PumpingSession(.moment(at: nine, sides: [.left])))))
    }

    @Test("A Side button switches the running timer of its kind to that Side, whatever the Logging style")
    func sideButtonWhileRunning() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        guard case .started(let running) = try phone.log.startPumping(for: baby.id, on: .left) else { Issue.record(); return }

        let log = QuickSide.pumping(.right).tap(running: running, style: style { $0[.pumping] = .moment }, at: nine)

        #expect(log == .switchSide(running.id, to: .pumping(.right)))
    }

    @Test("Switching Side moves a running timer to that Side and leaves one already there")
    func switchSide() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        guard case .started(let feed) = try phone.log.startBreastfeed(for: baby.id, on: .left) else { Issue.record(); return }
        let tenPast = utc(2026, 3, 10, 9, 10)
        phone.clock.set(utc(2026, 3, 10, 9, 30))

        try phone.log.switchSide(feed.id, to: .breastfeed(.left), at: tenPast)
        #expect(try phone.log.entry(feed.id)?.payload == feed.payload)

        try phone.log.switchSide(feed.id, to: .breastfeed(.right), at: tenPast)

        #expect(try phone.log.entry(feed.id)?.payload == .breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: nine, end: tenPast),
            Side(breast: .right, start: tenPast),
        ])))
    }

    @Test("A Pumping session switches to Both from a Side button")
    func switchPumpingToBoth() throws {
        let phone = try Phone(now: nine)
        let baby = try phone.addBaby()
        guard case .started(let session) = try phone.log.startPumping(for: baby.id, on: .left) else { Issue.record(); return }
        let tenPast = utc(2026, 3, 10, 9, 10)
        phone.clock.set(tenPast)

        try phone.log.switchSide(session.id, to: .pumping(.both), at: tenPast)

        #expect(try phone.log.entry(session.id)?.payload == .pumping(PumpingSession(sides: [
            Side(breast: .left, start: nine, end: tenPast),
            Side(breast: .both, start: tenPast),
        ])))
    }
}
