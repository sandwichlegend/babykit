import BabylogCore
import BabylogTestSupport
import BabylogWatchCore
import Foundation
import Testing

@MainActor
@Suite("Siri on the Watch")
struct WatchSiriTests {
    private func paired(_ home: Household) throws -> WatchLink {
        let link = try WatchLink(phone: home.mums)
        try link.refresh()
        return link
    }

    private func siri(_ link: WatchLink) -> WatchSiriEngine { WatchSiriEngine(engine: link.watch) }

    private func ask(_ link: WatchLink, _ request: WatchSiriRequest) -> WatchSiriReply {
        siri(link).handle(request, now: link.now)
    }

    private func savedAction(_ reply: WatchSiriReply) throws -> WatchPendingAction {
        guard case .saved(let saved) = reply else {
            Issue.record("Expected a save, got \(reply)")
            throw WatchEngineError.nothingToUndo
        }
        return saved.action
    }

    private func answer(_ reply: WatchSiriReply) throws -> WatchRecentCareAnswer {
        guard case .recentCare(let answer) = reply else {
            Issue.record("Expected a recent-care answer, got \(reply)")
            throw WatchEngineError.notSetUp
        }
        return answer
    }

    private func familyID(_ home: Household) throws -> FamilyID { try home.mums.family.id }

    @Test("Every kind Siri can log reaches the iPhone once, with what was said")
    func allKinds() throws {
        let home = try Household()
        let log = home.mums.log
        let tylenol = try log.createMedication(in: try familyID(home), name: "Tylenol", unit: .milliliters)
        try log.setDefaultDose(2.5, of: tylenol.id, for: home.baby.id)
        _ = try log.createCustomCategory(in: try familyID(home), name: "Tummy time", mode: .timed)
        let link = try paired(home)

        let intents: [(WatchSiriIntent, WatchDoseConfirmation?)] = [
            (.diaper(.dirty), nil),
            (.bottle(amount: 4, unit: .fluidOunces, contents: .formula), nil),
            (.note("Fussy after lunch"), nil),
            (.measurement(.weight, value: 4.2, unit: nil), nil),
            (.dose(medicationName: "tylenol", amount: nil), .confirmed(babyID: home.baby.id, medicationID: tylenol.id, amount: 2.5, unit: .milliliters)),
            (.sleep(.start), nil),
            (.breastfeed(.moment, side: .right), nil),
            (.pumping(.start, side: .both), nil),
            (.custom(categoryName: "Tummy time", verb: .start, value: nil), nil),
        ]
        var saved: [EntryID] = []
        for (intent, doseConfirmation) in intents {
            let reply = ask(link, WatchSiriRequest(intent: intent, doseConfirmation: doseConfirmation))
            saved.append(try savedAction(reply).command.entryID)
            #expect(reply.spokenText.hasSuffix("It goes to your iPhone when it's in reach."))
        }
        try link.deliver()
        try home.settle()

        let entries = try saved.map { try #require(try home.dads.log.entry($0)) }
        #expect(entries.map(\.kind) == [.diaper, .bottle, .note, .measurement, .dose, .sleep, .breastfeed, .pumping, .custom])
        #expect(entries[0].payload == .diaper(DiaperChange(at: link.now, contents: .dirty)))
        #expect(entries[2].notes == "Fussy after lunch")
        #expect(entries[3].payload == .measurement(BabyMeasurement(at: link.now, kind: .weight, value: 4.2)))
        #expect(entries[4].payload == .dose(Dose(medicationID: tylenol.id, at: link.now, amount: 2.5)))
        #expect(entries[5].payload.isRunning && entries[7].payload.isRunning && entries[8].payload.isRunning)
        #expect(entries[6].payload == .breastfeed(Breastfeed(.moment(at: link.now, sides: [.right]))))
        #expect(entries.allSatisfy { $0.loggedBy == mum && $0.babyID == home.baby.id })
        #expect(try home.dads.log.entries(for: home.baby.id, kind: .diaper).count == 2)
    }

    @Test("Siri asks for each missing detail and saves nothing until it has them")
    func prompts() throws {
        let home = try Household()
        let log = home.mums.log
        _ = try log.createMedication(in: try familyID(home), name: "Saline", unit: .drops)
        _ = try log.createCustomCategory(in: try familyID(home), name: "Bath", mode: .timed)
        _ = try log.createCustomCategory(in: try familyID(home), name: "Spit up", mode: .moment, tracksNumber: true, unit: "mL")
        let link = try paired(home)

        let expected: [(WatchSiriIntent, WatchSiriPrompt)] = [
            (.diaper(nil), .diaperContents),
            (.bottle(amount: nil, unit: nil, contents: .formula), .bottleAmount),
            (.note("  "), .noteText),
            (.measurement(nil, value: 50, unit: nil), .measurementKind),
            (.measurement(.height, value: nil, unit: nil), .measurementValue(.height)),
            (.dose(medicationName: nil, amount: nil), .medication(["Saline"])),
            (.dose(medicationName: "saline", amount: nil), .doseAmount(medication: "Saline")),
            (.custom(categoryName: "Bath", verb: nil, value: nil), .customTiming(category: "Bath")),
            (.custom(categoryName: "Spit up", verb: nil, value: nil), .customValue(category: "Spit up", unit: "mL")),
        ]
        for (intent, prompt) in expected {
            #expect(ask(link, WatchSiriRequest(intent: intent)) == .needsValue(prompt))
        }
        #expect(link.watch.actionsToSend().isEmpty)

        let skipped = ask(link, WatchSiriRequest(intent: .custom(categoryName: "Spit up", verb: nil, value: nil), skipsValue: true))
        guard case .createEntry(_, .custom(let entry), _) = try savedAction(skipped).command else {
            Issue.record("Expected a Custom entry")
            return
        }
        #expect(entry.value == nil)
    }

    @Test("A Custom category name that matches none lists every category")
    func customAmbiguity() throws {
        let home = try Household()
        _ = try home.mums.log.createCustomCategory(in: try familyID(home), name: "Bath", mode: .timed)
        _ = try home.mums.log.createCustomCategory(in: try familyID(home), name: "Tummy time", mode: .timed)
        let link = try paired(home)

        guard case .needsValue(.customCategory(let names)) = ask(link, WatchSiriRequest(intent: .custom(categoryName: "Reading", verb: .start, value: nil)))
        else {
            Issue.record("Expected Siri to ask which category")
            return
        }
        #expect(Set(names) == ["Bath", "Tummy time"])
        #expect(link.watch.actionsToSend().isEmpty)
        _ = try savedAction(ask(link, WatchSiriRequest(intent: .custom(categoryName: "bath", verb: .start, value: nil))))
    }

    @Test("With two Babies, Siri confirms the chosen one or asks which, and logs for the one named")
    func multiBaby() throws {
        let home = try Household()
        let wren = try home.mums.log.addBaby(to: try familyID(home), name: "Wren", birthDate: utc(2026, 1, 5), sex: .male)
        let link = try paired(home)
        let wet = WatchSiriIntent.diaper(.wet)

        guard case .chooseBaby(let babies) = ask(link, WatchSiriRequest(intent: wet)) else {
            Issue.record("Expected Siri to ask which Baby")
            return
        }
        #expect(Set(babies.map(\.name)) == ["Robin", "Wren"])

        try link.watch.selectBaby(home.baby.id)
        guard case .confirmBaby(let selected) = ask(link, WatchSiriRequest(intent: wet)) else {
            Issue.record("Expected Siri to confirm Robin")
            return
        }
        #expect(selected.id == home.baby.id)
        #expect(link.watch.actionsToSend().isEmpty)

        #expect(try savedAction(ask(link, WatchSiriRequest(intent: wet, confirmedBabyID: home.baby.id))).babyID == home.baby.id)
        #expect(try savedAction(ask(link, WatchSiriRequest(intent: wet, babyName: "wren"))).babyID == wren.id)
        guard case .chooseBaby(let all) = ask(link, WatchSiriRequest(intent: wet, babyName: "Sam")) else {
            Issue.record("Expected Siri to ask which Baby")
            return
        }
        #expect(all.count == 2)
    }

    @Test("Siri reads every Dose back, saves it only once confirmed, and won't log an Archived Medication")
    func doseConfirmation() throws {
        let home = try Household()
        let log = home.mums.log
        let tylenol = try log.createMedication(in: try familyID(home), name: "Tylenol", unit: .milliliters)
        try log.setDefaultDose(2.5, of: tylenol.id, for: home.baby.id)
        let saline = try log.createMedication(in: try familyID(home), name: "Saline", unit: .drops)
        try log.archiveMedication(saline.id)
        let link = try paired(home)
        let dose = WatchSiriIntent.dose(medicationName: "Tylenol", amount: nil)

        let readBack = ask(link, WatchSiriRequest(intent: dose))
        #expect(readBack == .confirmDose(babyID: home.baby.id, babyName: "Robin", medicationID: tylenol.id, medication: "Tylenol", amount: 2.5, unit: .milliliters))
        #expect(readBack.spokenText == "Log 2.5 mL of Tylenol for Robin?")
        #expect(ask(link, WatchSiriRequest(intent: dose, doseConfirmation: .declined)) == .cancelled)
        #expect(link.watch.actionsToSend().isEmpty)

        #expect(
            ask(link, WatchSiriRequest(intent: .dose(medicationName: "Tylenol", amount: 5)))
                == .confirmDose(
                    babyID: home.baby.id, babyName: "Robin", medicationID: tylenol.id, medication: "Tylenol", amount: 5, unit: .milliliters
                ))
        _ = try savedAction(
            ask(
                link,
                WatchSiriRequest(
                    intent: dose,
                    doseConfirmation: .confirmed(babyID: home.baby.id, medicationID: tylenol.id, amount: 2.5, unit: .milliliters)
                )
            ))

        let archived = ask(
            link,
            WatchSiriRequest(
                intent: .dose(medicationName: "Saline", amount: 1),
                doseConfirmation: .confirmed(babyID: home.baby.id, medicationID: saline.id, amount: 1, unit: .drops)
            )
        )
        #expect(archived == .failed("Saline is Archived, so the Dose wasn't saved."))
        #expect(link.watch.actionsToSend().count == 1)
    }

    @Test("A cancelled request saves nothing, even with every detail given")
    func cancelled() throws {
        let link = try paired(try Household())
        let reply = ask(link, WatchSiriRequest(intent: .diaper(.wet), isCancelled: true))
        #expect(reply == .cancelled)
        #expect(reply.spokenText == "OK, nothing was saved.")
        #expect(link.watch.actionsToSend().isEmpty)
        #expect(link.resolved.undo == nil)
    }

    @Test("Start Breastfeed by voice starts a new one even inside the Continue window")
    func explicitStartIgnoresContinue() throws {
        let home = try Household()
        let log = home.mums.log
        guard case .started(let earlier) = try log.startBreastfeed(for: home.baby.id, on: .left, at: utc(2026, 3, 10, 8, 30)) else {
            throw WatchEngineError.timerNotFound
        }
        _ = try log.perform(.end, on: earlier.id, at: utc(2026, 3, 10, 8, 50))
        let link = try paired(home)
        #expect(link.resolved.continuable(.breastfeed, for: home.baby.id, at: link.now) != nil)
        guard case .offerContinue = link.watch.resolveTap(on: .breastfeed, now: link.now) else {
            Issue.record("A tap should offer Continue")
            return
        }

        let started = try savedAction(ask(link, WatchSiriRequest(intent: .breastfeed(.start, side: .right))))
        #expect(started.command.entryID != earlier.id)
        try link.deliver()

        #expect(try log.entries(for: home.baby.id, kind: .breastfeed).count == 2)
        #expect(try log.entry(earlier.id)?.payload.endedAt == utc(2026, 3, 10, 8, 50))
        #expect(try log.entry(started.command.entryID)?.payload.isRunning == true)
    }

    @Test("Siri starts on the updated next Side after a Breastfeed paused away from the iPhone")
    func siriUsesUpdatedNextSideOffline() throws {
        let home = try Household()
        let link = try paired(home)
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .left)

        link.isOnline = false
        let first = try savedAction(ask(link, WatchSiriRequest(intent: .breastfeed(.start, side: .left))))
        home.mums.clock.set(utc(2026, 3, 10, 9, 15))
        _ = try savedAction(ask(link, WatchSiriRequest(intent: .breastfeed(.end, side: nil))))
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .right)

        home.mums.clock.set(utc(2026, 3, 10, 12, 0))
        let reply = ask(link, WatchSiriRequest(intent: .breastfeed(.start, side: nil)))
        let second = try savedAction(reply)
        guard case .createEntry(_, .breastfeed(let feed), _) = second.command else {
            Issue.record("Expected Breastfeed create command")
            return
        }
        #expect(second.command.entryID != first.command.entryID)
        #expect(feed.timing.breasts == [.right])
        #expect(reply.spokenText.contains("Right"))

        link.isOnline = true
        try link.deliver()
        let synced = try #require(try home.mums.log.entry(second.command.entryID))
        guard case .breastfeed(let syncedFeed) = synced.payload else {
            Issue.record("Expected Breastfeed on iPhone")
            return
        }
        #expect(syncedFeed.timing.breasts == [.right])
    }

    @Test("Saying Start again while a timer runs changes nothing")
    func repeatedStart() throws {
        let link = try paired(try Household())
        let first = try savedAction(ask(link, WatchSiriRequest(intent: .sleep(.start))))
        let again = ask(link, WatchSiriRequest(intent: .sleep(.start)))
        guard case .alreadyRunning(let timer) = again else {
            Issue.record("Expected the running Sleep, got \(again)")
            return
        }
        #expect(timer.entryID == first.command.entryID)
        #expect(again.spokenText == "Sleep is already running.")
        #expect(link.watch.actionsToSend().count == 1)
    }

    @Test("End with nothing running changes nothing, and a stale End can't move the iPhone's end time")
    func staleEnd() throws {
        let home = try Household()
        let link = try paired(home)
        #expect(ask(link, WatchSiriRequest(intent: .sleep(.end))) == .noActiveTimer)
        #expect(ask(link, WatchSiriRequest(intent: .breastfeed(.switchSide, side: nil))) == .noActiveTimer)
        #expect(link.watch.actionsToSend().isEmpty)

        guard case .started(let sleep) = try home.mums.log.startSleep(for: home.baby.id) else { throw WatchEngineError.timerNotFound }
        try link.refresh()
        home.mums.clock.set(utc(2026, 3, 10, 9, 40))
        _ = try home.mums.log.perform(.end, on: sleep.id)

        home.mums.clock.set(utc(2026, 3, 10, 9, 45))
        let stale = try savedAction(ask(link, WatchSiriRequest(intent: .sleep(.end))))
        #expect(stale.command.entryID == sleep.id)
        try link.deliver()

        #expect(try home.mums.log.entry(sleep.id)?.payload.endedAt == utc(2026, 3, 10, 9, 40))
        #expect(link.resolved.rejectedActions.map(\.actionID) == [stale.actionID])
        #expect(ask(link, WatchSiriRequest(intent: .sleep(.end))) == .noActiveTimer)
    }

    @Test("Ending or updating a timer names the Entry, whether started on the Watch or iPhone")
    func timerCommandsNameEntryOfflineAndOnline() throws {
        let home = try Household()
        _ = try home.mums.log.createCustomCategory(in: try familyID(home), name: "Tummy time", mode: .timed)
        guard case .started(let phoneSleep) = try home.mums.log.startSleep(for: home.baby.id) else {
            throw WatchEngineError.timerNotFound
        }
        let link = try paired(home)

        let endedPhoneSleep = ask(link, WatchSiriRequest(intent: .sleep(.end)))
        #expect(try savedAction(endedPhoneSleep).command.entryID == phoneSleep.id)
        #expect(endedPhoneSleep.spokenText.hasPrefix("Saved Sleep for Robin"))

        link.isOnline = false

        _ = try savedAction(ask(link, WatchSiriRequest(intent: .sleep(.start))))
        home.mums.clock.set(link.now + 60)
        let endedSleep = ask(link, WatchSiriRequest(intent: .sleep(.end)))
        #expect(endedSleep.spokenText.hasPrefix("Saved Sleep for Robin"))

        _ = try savedAction(ask(link, WatchSiriRequest(intent: .breastfeed(.start, side: .left))))
        home.mums.clock.set(link.now + 60)
        let switchedBreastfeed = ask(link, WatchSiriRequest(intent: .breastfeed(.switchSide, side: .right)))
        #expect(switchedBreastfeed.spokenText.hasPrefix("Saved Breastfeed"))
        home.mums.clock.set(link.now + 60)
        let endedBreastfeed = ask(link, WatchSiriRequest(intent: .breastfeed(.end, side: nil)))
        #expect(endedBreastfeed.spokenText.hasPrefix("Saved Breastfeed"))

        _ = try savedAction(ask(link, WatchSiriRequest(intent: .pumping(.start, side: .both))))
        home.mums.clock.set(link.now + 60)
        let endedPumping = ask(link, WatchSiriRequest(intent: .pumping(.end, side: nil)))
        #expect(endedPumping.spokenText.hasPrefix("Saved Pumping"))

        _ = try savedAction(ask(link, WatchSiriRequest(intent: .custom(categoryName: "Tummy time", verb: .start, value: nil))))
        home.mums.clock.set(link.now + 60)
        let endedCustom = ask(link, WatchSiriRequest(intent: .custom(categoryName: "Tummy time", verb: .end, value: nil)))
        #expect(endedCustom.spokenText.hasPrefix("Saved Tummy time for Robin"))
    }

    @Test("Retrying a request, even after a restart, returns its first save and never logs twice")
    func retryByRequestID() throws {
        let home = try Household()
        let link = try paired(home)
        let request = WatchSiriRequest(intent: .diaper(.wet))

        let first = try savedAction(ask(link, request))
        #expect(try savedAction(ask(link, request)) == first)
        try link.restartWatch()
        #expect(try savedAction(ask(link, request)).actionID == first.actionID)
        #expect(link.watch.actionsToSend().count == 1)

        try link.deliver()
        guard case .saved(let confirmed) = ask(link, request) else {
            Issue.record("Expected the earlier save")
            return
        }
        #expect(confirmed.action.actionID == first.actionID)
        #expect(confirmed.isConfirmedByPhone)
        #expect(try home.mums.log.entries(for: home.baby.id, kind: .diaper).count == 2)
    }

    @Test("Recent care answers from what the Watch knows and says when that may be out of date")
    func recentCare() throws {
        let offline = try WatchLink(phone: try Device(member: mum))
        let unavailable = try answer(siri(offline).answerRecentCare(.feed, babyID: nil, confirmedBaby: false, now: offline.now))
        #expect(unavailable.finding == .unavailable)

        let home = try Household()
        let link = try paired(home)
        let care = { (topic: WatchCareQueryTopic) in
            try self.answer(self.siri(link).answerRecentCare(topic, babyID: nil, confirmedBaby: false, now: link.now))
        }

        let empty = try care(.feed)
        #expect(empty.finding == .noneKnown)
        #expect(empty.spokenText == "No Feed logged for Robin yet.")
        guard case .latest(let diaper) = try care(.diaper).finding else {
            Issue.record("Expected the Diaper change")
            return
        }
        #expect(diaper.entryID == home.entry.id)

        guard case .started(let sleep) = try home.mums.log.startSleep(for: home.baby.id) else { throw WatchEngineError.timerNotFound }
        try link.refresh()
        guard case .running(let running) = try care(.sleep).finding else {
            Issue.record("Expected the running Sleep")
            return
        }
        #expect(running.entryID == sleep.id)

        link.isOnline = false
        let bottle = try link.watch.logBottle(amount: Volume(milliliters: 90), contents: .formula, now: link.now)
        guard case .latest(let pending) = try care(.feed).finding else {
            Issue.record("Expected the pending Bottle feed")
            return
        }
        #expect(pending.entryID == bottle.command.entryID && pending.isPendingOnWatch)
        #expect(try link.watch.undoLastNewEntry(now: link.now + 5) == .cancelledLocally)
        #expect(try care(.feed).finding == .noneKnown)

        home.mums.clock.set(link.now + 20 * 60)
        let stale = try care(.feed)
        #expect(stale.isStale)
        #expect(stale.finding == .noneKnown)
        #expect(stale.spokenText.contains("there may be newer ones"))
        #expect(link.watch.actionsToSend().isEmpty)
    }

    @Test("Recent care counts a finished Sleep from its end, while Feeds, Diaper changes, and running Sleeps count from start")
    func recentCareSleepCountsFromEnd() throws {
        let home = try Household()
        home.mums.clock.set(utc(2026, 3, 11, 6, 10))
        let log = home.mums.log
        let overnight = try log.log(.sleep(Sleep(start: utc(2026, 3, 10, 19), end: utc(2026, 3, 11, 6))), for: home.baby.id)
        _ = try log.log(
            .breastfeed(Breastfeed(sides: [Side(breast: .left, start: utc(2026, 3, 11, 5), end: utc(2026, 3, 11, 5, 30))], endedAt: utc(2026, 3, 11, 5, 30))),
            for: home.baby.id
        )
        _ = try log.log(.diaper(DiaperChange(at: utc(2026, 3, 11, 5, 45), contents: .wet)), for: home.baby.id)

        let link = try paired(home)

        let sleep = try answer(siri(link).answerRecentCare(.sleep, babyID: home.baby.id, confirmedBaby: true, now: link.now))
        guard case .latest(let lastSleep) = sleep.finding else {
            Issue.record("Expected finished Sleep, got \(sleep.finding)")
            return
        }
        #expect(lastSleep.entryID == overnight.id)
        #expect(sleep.spokenText == "Robin's last Sleep ended 10 minutes ago.")

        let feed = try answer(siri(link).answerRecentCare(.feed, babyID: home.baby.id, confirmedBaby: true, now: link.now))
        #expect(feed.spokenText == "Robin's last Feed was Breastfeed · Left, 1 hour 10 minutes ago.")

        let diaper = try answer(siri(link).answerRecentCare(.diaper, babyID: home.baby.id, confirmedBaby: true, now: link.now))
        #expect(diaper.spokenText == "Robin's last Diaper change was Wet diaper, 25 minutes ago.")

        guard case .started = try log.startSleep(for: home.baby.id, at: utc(2026, 3, 11, 6, 5)) else {
            throw WatchEngineError.timerNotFound
        }
        try link.refresh()
        let running = try answer(siri(link).answerRecentCare(.sleep, babyID: home.baby.id, confirmedBaby: true, now: link.now))
        #expect(running.spokenText == "Robin's Sleep started 5 minutes ago and is still going.")
    }

    @Test("With two Babies, a recent-care question confirms which Baby first")
    func recentCareConfirmsBaby() throws {
        let home = try Household()
        _ = try home.mums.log.addBaby(to: try familyID(home), name: "Wren", birthDate: utc(2026, 1, 5), sex: .male)
        let link = try paired(home)
        let engine = siri(link)
        guard case .chooseBaby = engine.answerRecentCare(.diaper, babyID: nil, confirmedBaby: false, now: link.now) else {
            Issue.record("Expected Siri to ask which Baby")
            return
        }
        guard case .confirmBaby(let baby) = engine.answerRecentCare(.diaper, babyID: home.baby.id, confirmedBaby: false, now: link.now) else {
            Issue.record("Expected Siri to confirm Robin")
            return
        }
        #expect(baby.id == home.baby.id)
        #expect(try answer(engine.answerRecentCare(.diaper, babyID: home.baby.id, confirmedBaby: true, now: link.now)).babyName == "Robin")
    }

    @Test("Confirmed Siri Dose saves the amount read back even if Default dose changed mid-conversation")
    func doseConfirmationPreservesReadbackAcrossSnapshotChange() throws {
        let home = try Household()
        let log = home.mums.log
        let tylenol = try log.createMedication(in: try familyID(home), name: "Tylenol", unit: .milliliters)
        try log.setDefaultDose(2.5, of: tylenol.id, for: home.baby.id)
        let link = try paired(home)

        let requestID = UUID()
        let intent = WatchSiriIntent.dose(medicationName: "Tylenol", amount: nil)
        guard
            case .confirmDose(let babyID, _, let medID, _, let readAmount, let unit) = ask(
                link, WatchSiriRequest(requestID: requestID, intent: intent)
            )
        else {
            Issue.record("Expected Dose read-back")
            return
        }
        #expect(readAmount == 2.5)

        try log.setDefaultDose(5.0, of: tylenol.id, for: home.baby.id)
        home.mums.clock.set(link.now + 5)
        try link.refresh()

        let reply = ask(
            link,
            WatchSiriRequest(
                requestID: requestID,
                intent: intent,
                doseConfirmation: .confirmed(babyID: babyID, medicationID: medID, amount: readAmount, unit: unit)
            )
        )
        guard case .createEntry(_, .dose(let dose), _) = try savedAction(reply).command else {
            Issue.record("Expected saved Dose")
            return
        }
        #expect(dose.amount == 2.5)
    }

    @Test("Siri rejects non-positive Dose amounts before asking for confirmation")
    func doseRejectsNonPositiveBeforeConfirmation() throws {
        let home = try Household()
        _ = try home.mums.log.createMedication(in: try familyID(home), name: "Vitamin D", unit: .milliliters)
        let link = try paired(home)

        for badAmount in [0.0, -2.5] {
            guard case .failed = ask(link, WatchSiriRequest(intent: .dose(medicationName: "Vitamin D", amount: badAmount))) else {
                Issue.record("Expected failure for non-positive Dose \(badAmount)")
                return
            }
        }
        #expect(link.watch.actionsToSend().isEmpty)
    }

    @Test("Siri Bottle feed rejects non-volume units instead of converting them into milliliters")
    func bottleRejectsNonVolumeUnits() throws {
        let home = try Household()
        let link = try paired(home)

        for badUnit in [DisplayUnit.pounds, .kilograms, .centimeters, .inches] {
            guard case .failed = ask(link, WatchSiriRequest(intent: .bottle(amount: 4, unit: badUnit, contents: .formula))) else {
                Issue.record("Expected failure for non-volume unit \(badUnit)")
                return
            }
        }
        #expect(link.watch.actionsToSend().isEmpty)
    }

    @Test("Siri switchSide disambiguates when multiple matching timers run")
    func switchSideDisambiguatesMultipleTimers() throws {
        let home = try Household()
        let first = try home.mums.log.log(
            .breastfeed(Breastfeed(sides: [Side(breast: .left, start: utc(2026, 3, 10, 8, 50))])),
            for: home.baby.id
        )
        let second = try home.mums.log.log(
            .breastfeed(Breastfeed(sides: [Side(breast: .left, start: utc(2026, 3, 10, 8, 55))])),
            for: home.baby.id
        )
        let link = try paired(home)

        guard case .chooseTimer(let choices) = ask(link, WatchSiriRequest(intent: .breastfeed(.switchSide, side: .right))) else {
            Issue.record("Expected Siri to ask which Breastfeed to switch")
            return
        }
        #expect(Set(choices.map(\.entryID)) == [first.id, second.id])
        #expect(link.watch.actionsToSend().isEmpty)

        let picked = ask(link, WatchSiriRequest(intent: .breastfeed(.switchSide, side: .right), timerEntryID: first.id))
        guard case .timerCommand(let targetID, .switchBreastfeedSide(.right, _), _) = try savedAction(picked).command else {
            Issue.record("Expected targeted switchSide command")
            return
        }
        #expect(targetID == first.id)
    }

    @Test("Siri End on a Moment-only Custom category creates nothing")
    func endOnMomentCustomCategoryCreatesNothing() throws {
        let home = try Household()
        _ = try home.mums.log.createCustomCategory(in: try familyID(home), name: "Bath", mode: .moment)
        let link = try paired(home)

        #expect(ask(link, WatchSiriRequest(intent: .custom(categoryName: "Bath", verb: .end, value: nil))) == .noActiveTimer)
        #expect(link.watch.actionsToSend().isEmpty)
    }

    @Test("Siri fails immediately when the Family has no Medications or Custom categories")
    func emptyMedicationsAndCategoriesDoNotLoop() throws {
        let home = try Household()
        let link = try paired(home)

        guard case .failed = ask(link, WatchSiriRequest(intent: .dose(medicationName: nil, amount: nil))) else {
            Issue.record("Expected failure with no Medications")
            return
        }
        guard case .failed = ask(link, WatchSiriRequest(intent: .custom(categoryName: nil, verb: .start, value: nil))) else {
            Issue.record("Expected failure with no Custom categories")
            return
        }
        #expect(ask(link, WatchSiriRequest(intent: .custom(categoryName: nil, verb: .end, value: nil))) == .noActiveTimer)
        #expect(link.watch.actionsToSend().isEmpty)
    }

    @Test("Siri with an unmatched explicit timerEntryID does not end a different running timer")
    func explicitTimerIDNeverEndsDifferentTimer() throws {
        let home = try Household()
        let link = try paired(home)

        guard case .started(let first) = try home.mums.log.startSleep(for: home.baby.id) else { throw WatchEngineError.timerNotFound }
        home.mums.clock.set(utc(2026, 3, 10, 9, 35))
        _ = try home.mums.log.perform(.end, on: first.id)
        home.mums.clock.set(utc(2026, 3, 10, 9, 40))
        guard case .started(let second) = try home.mums.log.startSleep(for: home.baby.id) else { throw WatchEngineError.timerNotFound }
        try link.refresh()

        let reply = ask(link, WatchSiriRequest(intent: .sleep(.end), timerEntryID: first.id))
        #expect(reply == .noActiveTimer)
        #expect(link.watch.actionsToSend().isEmpty)
        #expect(try home.mums.log.entry(second.id)?.payload.isRunning == true)
    }

    @Test("Offline side switch updates Siri recent-care summary before the iPhone syncs")
    func offlineSideSwitchUpdatesRecentCareSummary() throws {
        let home = try Household()
        let link = try paired(home)

        _ = try savedAction(ask(link, WatchSiriRequest(intent: .breastfeed(.start, side: .left))))
        home.mums.clock.set(utc(2026, 3, 10, 9, 40))
        _ = try savedAction(ask(link, WatchSiriRequest(intent: .breastfeed(.switchSide, side: .right))))

        let reply = try answer(siri(link).answerRecentCare(.feed, babyID: home.baby.id, confirmedBaby: true, now: link.now))
        #expect(reply.spokenText.contains("Right"))
        #expect(!reply.spokenText.contains("Left"))
    }
}
