import BabylogCore
import BabylogSync
import BabylogTestSupport
import BabylogWatchCore
import Foundation
import Testing

/// Mum's Watch saves on its own, then hands each save to her iPhone, which shares it with Dad's through iCloud.
@MainActor
@Suite("Watch saves reach both phones exactly once")
struct WatchHandoffSyncTests {
    private func paired(_ home: Household) throws -> WatchLink {
        let link = try WatchLink(phone: home.mums)
        try link.refresh()
        return link
    }

    private func entryID(of action: WatchPendingAction) -> EntryID { action.command.entryID }

    private func started(_ result: WatchStartResult) throws -> WatchPendingAction {
        guard case .started(let action) = result else {
            Issue.record("Expected a new timer, got \(result)")
            throw WatchEngineError.timerNotFound
        }
        return action
    }

    @Test("An offline Diaper change survives a restart and a lost reply, and lands once on both phones")
    func offlineRestartLostReply() throws {
        let home = try Household()
        let link = try paired(home)
        #expect(link.resolved.selectedBaby?.id == home.baby.id)

        link.isOnline = false
        home.mums.clock.set(utc(2026, 3, 10, 9, 30))
        let action = try link.watch.logDiaper(.dirty, now: link.now)
        try link.deliver()
        try link.restartWatch()
        #expect(link.resolved.isAwaitingPhone(entryID(of: action)))
        #expect(link.resolved.recentEntries(for: home.baby.id).first?.isPendingOnWatch == true)

        link.isOnline = true
        home.mums.clock.set(utc(2026, 3, 10, 9, 45))
        try link.deliver(.dropReplies)
        #expect(link.watch.actionsToSend().map(\.actionID) == [action.actionID])
        try link.restartReceiver()
        try link.deliver(.twice)
        #expect(link.watch.actionsToSend().isEmpty)
        #expect(!link.resolved.isAwaitingPhone(entryID(of: action)))
        try home.settle()

        for device in [home.mums, home.dads] {
            let diapers = try device.log.entries(for: home.baby.id, kind: .diaper)
            #expect(diapers.count == 2)
            let saved = try #require(try device.log.entry(entryID(of: action)))
            #expect(saved.babyID == home.baby.id)
            #expect(saved.loggedBy == mum)
            #expect(saved.startedAt == utc(2026, 3, 10, 9, 30))
            #expect(saved.createdAt == utc(2026, 3, 10, 9, 30))
            #expect(saved.payload == .diaper(DiaperChange(at: utc(2026, 3, 10, 9, 30), contents: .dirty)))
        }
    }

    @Test("Two deliberate identical logs stay two Entries")
    func identicalLogsStayTwo() throws {
        let home = try Household()
        let link = try paired(home)
        let first = try link.watch.logDiaper(.wet, now: link.now)
        let second = try link.watch.logDiaper(.wet, now: link.now)
        try link.deliver(.twice)
        try home.settle()

        #expect(first.command.entryID != second.command.entryID)
        #expect(try home.dads.log.entries(for: home.baby.id, kind: .diaper).count == 3)
    }

    @Test("An older snapshot never hides a pending Watch save, and is ignored")
    func olderSnapshotKeepsPending() throws {
        let home = try Household()
        let link = try paired(home)
        let older = try link.builder.build(from: home.mums.log)
        home.mums.clock.set(utc(2026, 3, 10, 9, 5))
        try link.refresh()
        let action = try link.watch.logDiaper(.wet, now: link.now)

        #expect(try link.watch.applySnapshot(older) == false)
        #expect(link.resolved.lastUpdated == utc(2026, 3, 10, 9, 5))
        #expect(link.resolved.recentEntries(for: home.baby.id).contains { $0.entryID == entryID(of: action) })
    }

    @Test("A Watch save made under another Family or channel is rejected, never redirected")
    func scopeChangeRejects() throws {
        let home = try Household()
        let link = try paired(home)
        link.isOnline = false
        _ = try link.watch.logDiaper(.wet, now: link.now)
        link.isOnline = true

        let other = try WatchLink(phone: home.mums, channel: "prod")
        let action = try #require(link.watch.actionsToSend().first)
        let receipt = try other.receiver.receive(action, currentScope: try other.phoneScope, on: home.mums.log)

        #expect(receipt.outcome == .rejected(.scopeChanged))
        #expect(try home.mums.log.entries(for: home.baby.id, kind: .diaper).count == 1)
    }

    @Test("A Member whose access was revoked gets a rejection, and nothing is logged for anyone else")
    func revokedAccess() throws {
        let home = try Household()
        try home.dadJoinsAsCaregiver()
        let link = try WatchLink(phone: home.dads)
        try link.refresh()
        link.isOnline = false
        _ = try link.watch.logDiaper(.wet, now: link.now)

        let familyID = try home.dads.family.id
        try home.dads.log.purge([RecordRef(familyID: familyID, type: .member, id: dad.rawValue)])
        link.isOnline = true
        let receipts = try link.deliver()

        #expect(receipts.map(\.outcome) == [.rejected(.accessRevoked)])
        #expect(link.resolved.rejectedActions.map(\.deliveryState) == [.rejected(.accessRevoked)])
        #expect(WatchRejectionReason.accessRevoked.explanation.contains("no longer have access"))
        #expect(try home.dads.log.entries(for: home.baby.id, kind: .diaper).count == 1)
    }

    @Test("Undo before sending cancels on the Watch, and the iPhone never hears of it")
    func undoBeforeSend() throws {
        let home = try Household()
        let link = try paired(home)
        let action = try link.watch.logDiaper(.wet, now: link.now)

        #expect(try link.watch.undoLastNewEntry(now: link.now + 5) == .cancelledLocally)
        try link.deliver()
        #expect(try home.mums.log.entry(entryID(of: action)) == nil)
        #expect(link.resolved.recentEntries(for: home.baby.id).count == 1)
    }

    @Test("Undo in flight: the delete arriving first stops the late save from coming back")
    func undoInFlight() throws {
        let home = try Household()
        let link = try paired(home)
        link.isOnline = false
        let action = try link.watch.logDiaper(.wet, now: link.now)
        try link.deliver()
        guard case .deletionQueued = try link.watch.undoLastNewEntry(now: link.now + 5) else {
            Issue.record("Undo after a send attempt should queue a delete")
            return
        }
        #expect(!link.resolved.recentEntries(for: home.baby.id).contains { $0.entryID == entryID(of: action) })

        link.isOnline = true
        try link.deliver(.reversed)
        try link.deliver(.twice)
        try home.settle()
        #expect(try home.mums.log.entry(entryID(of: action)) == nil)
        #expect(try home.dads.log.entry(entryID(of: action)) == nil)
    }

    @Test("Undo after the iPhone saved it moves the Entry to the Trash on both phones")
    func undoAfterReceipt() throws {
        let home = try Household()
        let link = try paired(home)
        let action = try link.watch.logDiaper(.wet, now: link.now)
        try link.deliver()
        guard case .deletionQueued = try link.watch.undoLastNewEntry(now: link.now + 10) else {
            Issue.record("Undo after receipt should queue a delete")
            return
        }
        try link.deliver()
        try home.settle()

        #expect(try home.dads.log.entry(entryID(of: action))?.deletedAt != nil)
        #expect(throws: WatchEngineError.nothingToUndo) { try link.watch.undoLastNewEntry(now: link.now + 11) }
    }

    @Test("Undo expires after 15 seconds")
    func undoExpires() throws {
        let home = try Household()
        let link = try paired(home)
        _ = try link.watch.logDiaper(.wet, now: link.now)
        #expect(throws: WatchEngineError.undoExpired) { try link.watch.undoLastNewEntry(now: link.now + 16) }
    }

    @Test("A Caregiver's Watch can't delete another Member's Entry")
    func caregiverCannotDeleteOthers() throws {
        let home = try Household()
        try home.dadJoinsAsCaregiver()
        let link = try WatchLink(phone: home.dads)
        try link.refresh()
        let scope = try #require(try link.phoneScope)
        let delete = WatchPendingAction(
            sequence: 1, scope: scope, babyID: home.baby.id, createdAt: link.now,
            command: .deleteEntry(entryID: home.entry.id), displayTitle: "Wet diaper", canUndo: true
        )

        let receipt = try link.receiver.receive(delete, currentScope: scope, on: home.dads.log)
        #expect(receipt.outcome == .rejected(.permissionDenied))
        #expect(try home.dads.log.entry(home.entry.id)?.deletedAt == nil)
    }

    @Test("Undo is never offered after Continue, so it can't delete the earlier session")
    func noUndoAfterContinue() throws {
        let home = try Household()
        let link = try paired(home)
        let feed = try started(try link.watch.startBreastfeed(on: .left, now: link.now))
        home.mums.clock.set(utc(2026, 3, 10, 9, 20))
        try link.watch.endTimer(entryID(of: feed), now: link.now)
        try link.deliver()
        home.mums.clock.set(utc(2026, 3, 10, 9, 30))

        try link.watch.continueBreastfeed(entryID(of: feed), on: .right, now: link.now)
        #expect(throws: WatchEngineError.nothingToUndo) { try link.watch.undoLastNewEntry(now: link.now) }
        try link.deliver()
        #expect(try home.mums.log.entry(entryID(of: feed))?.deletedAt == nil)
        #expect(try home.mums.log.entry(entryID(of: feed))?.payload.isRunning == true)
    }

    @Test("A Dose keeps the amount the Watch showed, even after the iPhone's Default dose changes")
    func doseKeepsWatchAmount() throws {
        let home = try Household()
        let familyID = try home.mums.family.id
        let tylenol = try home.mums.log.createMedication(in: familyID, name: "Tylenol", unit: .milliliters)
        try home.mums.log.setDefaultDose(2.5, of: tylenol.id, for: home.baby.id)
        let link = try WatchLink(phone: home.mums)
        QuickActionPreferences(defaults: link.defaults).setArrangement(QuickActionArrangement([.dose(tylenol.id), .diaper]), for: mum)
        try link.refresh()

        #expect(link.watch.resolveTap(on: .dose(tylenol.id), now: link.now) == .openEditor(.dose(tylenol.id)))
        link.isOnline = false
        let action = try link.watch.logDose(tylenol.id, amount: 2.5, now: link.now)
        try home.mums.log.setDefaultDose(5, of: tylenol.id, for: home.baby.id)
        link.isOnline = true
        try link.deliver()

        #expect(try home.mums.log.entry(entryID(of: action))?.payload == .dose(Dose(medicationID: tylenol.id, at: link.now, amount: 2.5)))
    }

    @Test("A Dose of a Medication Archived before delivery is rejected with a reason, and nothing else is logged")
    func archivedDoseRejected() throws {
        let home = try Household()
        let familyID = try home.mums.family.id
        let saline = try home.mums.log.createMedication(in: familyID, name: "Saline", unit: .drops)
        let link = try paired(home)
        link.isOnline = false
        _ = try link.watch.logDose(saline.id, amount: 2, now: link.now)
        try home.mums.log.archiveMedication(saline.id)
        link.isOnline = true
        try link.deliver()

        #expect(try home.mums.log.entries(for: home.baby.id, kind: .dose).isEmpty)
        let rejected = try #require(link.resolved.rejectedActions.first)
        #expect(rejected.deliveryState == .rejected(.medicationArchived))
        try link.watch.dismissRejected(rejected.actionID)
        #expect(link.resolved.rejectedActions.isEmpty)
        #expect(throws: WatchEngineError.medicationUnavailable) { try link.watch.logDose(saline.id, amount: 2, now: link.now) }
    }

    @Test("A late End for a Sleep that already ended leaves the newer Sleep running and doesn't reopen the old one")
    func lateSleepEnd() throws {
        let home = try Household()
        let link = try paired(home)
        let sleep = try started(try link.watch.startSleep(now: link.now))
        try link.deliver()

        link.isOnline = false
        home.mums.clock.set(utc(2026, 3, 10, 10))
        try link.watch.endTimer(entryID(of: sleep), now: link.now)
        home.mums.clock.set(utc(2026, 3, 10, 9, 50))
        try home.mums.log.perform(.end, on: entryID(of: sleep))
        home.mums.clock.set(utc(2026, 3, 10, 9, 55))
        guard case .started(let newer) = try home.mums.log.startSleep(for: home.baby.id) else {
            Issue.record("No Sleep started on the phone")
            return
        }
        home.mums.clock.set(utc(2026, 3, 10, 10, 5))
        link.isOnline = true
        let receipts = try link.deliver()

        #expect(receipts.map(\.outcome) == [.rejected(.timerAlreadyEnded)])
        #expect(try home.mums.log.runningEntries(for: home.baby.id).map(\.id) == [newer.id])
        #expect(try home.mums.log.entry(entryID(of: sleep))?.payload.endedAt == utc(2026, 3, 10, 9, 50))
    }

    @Test("Repeating the same End is harmless")
    func repeatedEnd() throws {
        let home = try Household()
        let link = try paired(home)
        let sleep = try started(try link.watch.startSleep(now: link.now))
        home.mums.clock.set(utc(2026, 3, 10, 9, 30))
        try link.watch.endTimer(entryID(of: sleep), now: link.now)
        try link.deliver(.twice)
        try link.restartReceiver()
        try link.deliver(.reversed)
        #expect(try home.mums.log.entry(entryID(of: sleep))?.payload.endedAt == utc(2026, 3, 10, 9, 30))
    }

    @Test("Sleeps started on the Watch and the iPhone while apart both stay, flagged for review", arguments: [true, false])
    func watchAndPhoneSleeps(watchFirst: Bool) throws {
        let home = try Household()
        let link = try paired(home)
        link.isOnline = false
        let (watchStart, phoneStart) = watchFirst ? (utc(2026, 3, 10, 13), utc(2026, 3, 10, 13, 5)) : (utc(2026, 3, 10, 13, 5), utc(2026, 3, 10, 13))
        home.mums.clock.set(max(watchStart, phoneStart))
        let watchSleep = try started(try link.watch.startSleep(at: watchStart, now: link.now))
        guard case .started(let phoneSleep) = try home.mums.log.startSleep(for: home.baby.id, at: phoneStart) else {
            Issue.record("No Sleep started on the phone")
            return
        }
        link.isOnline = true
        try link.deliver()
        try home.settle()

        for device in [home.mums, home.dads] {
            #expect(try device.log.overlappingSleepIDs(for: home.baby.id) == [entryID(of: watchSleep), phoneSleep.id])
            #expect(try device.log.entry(entryID(of: watchSleep))?.startedAt == watchStart)
        }
        try link.refresh()
        #expect(link.resolved.activeTimers(for: home.baby.id).count == 2)
        #expect(link.watch.resolveTap(on: .sleep, now: link.now) == .chooseActiveTimer(link.resolved.activeTimers(for: home.baby.id).sorted { $0.startedAt > $1.startedAt }))
    }

    @Test("A Watch Sleep and Dad's phone Sleep meet through iCloud in either order and both are flagged", arguments: [true, false])
    func watchAndDadsPhone(dadFirst: Bool) throws {
        let home = try Household()
        let link = try paired(home)
        link.isOnline = false
        home.mums.clock.set(utc(2026, 3, 10, 13))
        let watchSleep = try started(try link.watch.startSleep(now: link.now))
        home.dads.clock.set(utc(2026, 3, 10, 13, 2))
        guard case .started(let dadsSleep) = try home.dads.log.startSleep(for: home.baby.id) else {
            Issue.record("No Sleep started on Dad's phone")
            return
        }
        home.mums.clock.set(utc(2026, 3, 10, 13, 10))
        if dadFirst { try home.dads.sync(with: home.cloud) }
        link.isOnline = true
        try link.deliver()
        try home.settle()

        for device in [home.mums, home.dads] {
            #expect(try device.log.overlappingSleepIDs(for: home.baby.id) == [entryID(of: watchSleep), dadsSleep.id])
            #expect(try device.log.entry(entryID(of: watchSleep))?.loggedBy == mum)
            #expect(try device.log.entry(dadsSleep.id)?.loggedBy == dad)
        }
    }

    @Test("The Watch switches Sides, pauses, continues, and pauses again on a Breastfeed Dad started, and Dad sees each step")
    func breastfeedAcrossDevices() throws {
        let home = try Household()
        guard case .started(let feed) = try home.dads.log.startBreastfeed(for: home.baby.id, on: .left) else {
            Issue.record("No Breastfeed started")
            return
        }
        try home.settle()
        let link = try paired(home)
        #expect(link.watch.resolveTap(on: .breastfeed, now: link.now) == .openTimerControls(try #require(link.resolved.activeTimers(for: home.baby.id).first)))

        let steps: [(minute: Int, step: () throws -> Void)] = [
            (10, { try link.watch.switchBreastfeedSide(feed.id, now: link.now) }),
            (20, { try link.watch.endTimer(feed.id, now: link.now) }),
            (25, { try link.watch.continueBreastfeed(feed.id, on: .right, now: link.now) }),
            (40, { try link.watch.endTimer(feed.id, now: link.now) }),
        ]
        for (minute, step) in steps {
            home.mums.clock.set(utc(2026, 3, 10, 9, minute))
            try step()
            try link.deliver(.twice)
        }
        try home.settle()

        let ended = try #require(try home.dads.log.entry(feed.id))
        #expect(
            ended.payload
                == .breastfeed(
                    Breastfeed(
                        sides: [
                            Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 10)),
                            Side(breast: .right, start: utc(2026, 3, 10, 9, 10), end: utc(2026, 3, 10, 9, 20)),
                            Side(breast: .right, start: utc(2026, 3, 10, 9, 25), end: utc(2026, 3, 10, 9, 40), continued: true),
                        ], endedAt: utc(2026, 3, 10, 9, 40))))
    }

    @Test("Continue is offered for 30 minutes after a timed Breastfeed, keeps the Entry, and leaves out the break")
    func continueWindow() throws {
        let home = try Household()
        let link = try paired(home)
        let feed = try started(try link.watch.startBreastfeed(on: .left, now: link.now))
        home.mums.clock.set(utc(2026, 3, 10, 9, 15))
        try link.watch.endTimer(entryID(of: feed), now: link.now)
        try link.deliver()

        let outside = utc(2026, 3, 10, 9, 45, 1)
        #expect(link.watch.resolveTap(on: .breastfeed, now: outside).isContinueOffer == false)

        home.mums.clock.set(utc(2026, 3, 10, 9, 45))
        guard case .offerContinue(let ended, _) = link.watch.resolveTap(on: .breastfeed, now: link.now) else {
            Issue.record("Continue should be offered at the 30-minute mark")
            return
        }
        #expect(ended.entryID == entryID(of: feed))
        try link.watch.continueBreastfeed(ended.entryID, on: .right, now: link.now)
        let elapsed = try #require(link.resolved.activeTimers(for: home.baby.id).first).elapsed(at: link.now + 60)
        #expect(elapsed == 16 * 60)
        home.mums.clock.set(utc(2026, 3, 10, 9, 50))
        try link.watch.endTimer(ended.entryID, now: link.now)
        try link.deliver(.twice)

        let continued = try #require(try home.mums.log.entry(entryID(of: feed)))
        #expect(
            continued.payload
                == .breastfeed(
                    Breastfeed(
                        sides: [
                            Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 15)),
                            Side(breast: .right, start: utc(2026, 3, 10, 9, 45), end: utc(2026, 3, 10, 9, 50), continued: true),
                        ], endedAt: utc(2026, 3, 10, 9, 50))))
        #expect(try home.mums.log.entries(for: home.baby.id, kind: .breastfeed).count == 1)
    }

    @Test("A Moment can't be continued")
    func momentNeverContinues() throws {
        let home = try Household()
        let link = try paired(home)
        try link.watch.logBreastfeedMoment(sides: [.left], now: link.now)
        #expect(link.watch.resolveTap(on: .breastfeed, now: link.now + 60).isContinueOffer == false)
        try link.deliver()
        try link.refresh()
        #expect(link.watch.resolveTap(on: .breastfeed, now: link.now + 60).isContinueOffer == false)
    }

    @Test("Suggested Side updates offline after paused and finished Breastfeeds and matches the iPhone")
    func offlineSuggestedSideMatchesPhoneRule() throws {
        let home = try Household()
        let link = try paired(home)
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .left)

        link.isOnline = false

        let paused = try started(try link.watch.startBreastfeed(on: .left, now: link.now))
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .left)
        home.mums.clock.set(utc(2026, 3, 10, 9, 15))
        try link.watch.endTimer(entryID(of: paused), now: link.now)
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .right)

        home.mums.clock.set(utc(2026, 3, 10, 10, 0))
        let nextDefault = try started(try link.watch.startBreastfeed(on: nil, now: link.now))
        guard case .createEntry(_, .breastfeed(let startedFeed), _) = nextDefault.command else {
            Issue.record("Expected Breastfeed create command")
            return
        }
        #expect(startedFeed.timing.breasts == [.right])
        home.mums.clock.set(utc(2026, 3, 10, 10, 15))
        try link.watch.switchBreastfeedSide(entryID(of: nextDefault), to: .left, now: link.now)
        home.mums.clock.set(utc(2026, 3, 10, 10, 21))
        try link.watch.endTimer(entryID(of: nextDefault), now: link.now)
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .left)

        home.mums.clock.set(utc(2026, 3, 10, 11, 0))
        let tied = try started(try link.watch.startBreastfeed(on: .left, now: link.now))
        home.mums.clock.set(utc(2026, 3, 10, 11, 10))
        try link.watch.switchBreastfeedSide(entryID(of: tied), to: .right, now: link.now)
        home.mums.clock.set(utc(2026, 3, 10, 11, 20))
        try link.watch.endTimer(entryID(of: tied), now: link.now)
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .right)

        home.mums.clock.set(utc(2026, 3, 10, 12, 0))
        try link.watch.logBreastfeedMoment(sides: [.left], now: link.now)
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .left)

        home.mums.clock.set(utc(2026, 3, 10, 13, 0))
        let finished = Breastfeed(
            sides: [Side(breast: .left, start: utc(2026, 3, 10, 12, 40), end: utc(2026, 3, 10, 12, 55))],
            endedAt: utc(2026, 3, 10, 12, 55)
        )
        try link.watch.log(.breastfeed(finished), now: link.now)
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .right)

        link.isOnline = true
        try link.deliver()
        #expect(try home.mums.log.nextSide(for: home.baby.id) == .right)
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .right)
    }

    @Test("A Watch Breastfeed older than the iPhone's latest ended one does not change the suggested Side")
    func olderWatchBreastfeedDoesNotChangeSuggestedSide() throws {
        let home = try Household()
        let latestOnPhone = Breastfeed(
            sides: [Side(breast: .left, start: utc(2026, 3, 10, 8, 30), end: utc(2026, 3, 10, 8, 45))],
            endedAt: utc(2026, 3, 10, 8, 45)
        )
        try home.mums.log.log(.breastfeed(latestOnPhone), for: home.baby.id)
        let link = try paired(home)
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .right)

        link.isOnline = false
        let olderTimed = Breastfeed(
            sides: [Side(breast: .right, start: utc(2026, 3, 10, 7, 0), end: utc(2026, 3, 10, 7, 15))],
            endedAt: utc(2026, 3, 10, 7, 15)
        )
        try link.watch.log(.breastfeed(olderTimed), now: link.now)
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .right)

        try link.watch.logBreastfeedMoment(sides: [.left], at: utc(2026, 3, 10, 8, 0), now: link.now)
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .right)

        link.isOnline = true
        try link.deliver()
        #expect(try home.mums.log.nextSide(for: home.baby.id) == .right)
    }

    @Test("Pausing a phone-started Breastfeed offline updates the suggested Side using both devices' Sides")
    func phoneStartedBreastfeedPausedOfflineUpdatesSuggestedSide() throws {
        let home = try Household()
        guard case .started(let feed) = try home.mums.log.startBreastfeed(for: home.baby.id, on: .left, at: utc(2026, 3, 10, 8, 40)) else {
            Issue.record("Expected started Breastfeed")
            return
        }
        try home.mums.log.switchSide(feed.id, to: .breastfeed(.right), at: utc(2026, 3, 10, 8, 55))
        let link = try paired(home)

        link.isOnline = false
        home.mums.clock.set(utc(2026, 3, 10, 9, 1))
        try link.watch.endTimer(feed.id, now: link.now)
        #expect(link.resolved.selectedBaby?.suggestedBreastSide == .right)

        link.isOnline = true
        try link.deliver()
        #expect(try home.mums.log.nextSide(for: home.baby.id) == .right)
    }

    @Test("A late Side command can't change a newer Side or another Entry, and a resent one adds no Side")
    func lateSideCommand() throws {
        let home = try Household()
        let link = try paired(home)
        let feed = try started(try link.watch.startBreastfeed(on: .left, now: link.now))
        try link.deliver()

        link.isOnline = false
        home.mums.clock.set(utc(2026, 3, 10, 9, 12))
        try link.watch.switchBreastfeedSide(entryID(of: feed), to: .right, now: link.now)
        home.mums.clock.set(utc(2026, 3, 10, 9, 15))
        try home.mums.log.switchSide(entryID(of: feed), to: .breastfeed(.right))
        home.mums.clock.set(utc(2026, 3, 10, 9, 20))
        try home.mums.log.switchSide(entryID(of: feed), to: .breastfeed(.left))
        let before = try home.mums.log.entry(entryID(of: feed))

        link.isOnline = true
        let receipts = try link.deliver(.twice)
        #expect(receipts.map(\.outcome) == [.rejected(.timerChangedElsewhere)])
        #expect(try home.mums.log.entry(entryID(of: feed)) == before)
    }

    @Test("A resent Side switch adds one Side")
    func resentSideSwitch() throws {
        let home = try Household()
        let link = try paired(home)
        let feed = try started(try link.watch.startBreastfeed(on: .left, now: link.now))
        home.mums.clock.set(utc(2026, 3, 10, 9, 10))
        try link.watch.switchBreastfeedSide(entryID(of: feed), now: link.now)
        try link.deliver(.dropReplies)
        try link.restartReceiver()
        try link.deliver(.twice)

        guard case .breastfeed(let breastfeed) = try home.mums.log.entry(entryID(of: feed))?.payload else {
            Issue.record("No Breastfeed")
            return
        }
        #expect(breastfeed.timing.breasts == [.left, .right])
    }

    @Test("Pumping on Both switches to one Side and ends, across devices")
    func pumpingAcrossDevices() throws {
        let home = try Household()
        let link = try paired(home)
        let pumping = try started(try link.watch.startPumping(now: link.now))
        home.mums.clock.set(utc(2026, 3, 10, 9, 10))
        try link.watch.switchPumpingSide(entryID(of: pumping), to: .left, now: link.now)
        home.mums.clock.set(utc(2026, 3, 10, 9, 20))
        try link.watch.endTimer(entryID(of: pumping), now: link.now)
        try link.deliver(.twice)
        try home.settle()

        #expect(
            try home.dads.log.entry(entryID(of: pumping))?.payload
                == .pumping(
                    PumpingSession(
                        sides: [
                            Side(breast: .both, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 10)),
                            Side(breast: .left, start: utc(2026, 3, 10, 9, 10), end: utc(2026, 3, 10, 9, 20)),
                        ], endedAt: utc(2026, 3, 10, 9, 20))))
    }

    @Test("Pumping Moments keep their amounts through delivery")
    func pumpingMomentAmounts() throws {
        let home = try Household()
        let link = try paired(home)
        let action = try link.watch.logPumpingMoment(sides: [.both], amounts: [.both: Volume(milliliters: 90)], now: link.now)
        try link.deliver()
        #expect(try home.mums.log.entry(entryID(of: action))?.payload == .pumping(PumpingSession(.moment(at: link.now, sides: [.both]), amounts: [.both: Volume(milliliters: 90)])))
    }

    @Test("A renamed Custom category keeps its pending Entry; a deleted one rejects it rather than matching by name")
    func customCategoryIdentity() throws {
        let home = try Household()
        let familyID = try home.mums.family.id
        let tummy = try home.mums.log.createCustomCategory(in: familyID, name: "Tummy time", mode: .timed)
        let link = try paired(home)
        link.isOnline = false
        let kept = try link.watch.logCustomMoment(tummy.id, now: link.now)
        try home.mums.log.updateCustomCategory(tummy.id) { $0.name = "Floor play" }
        link.isOnline = true
        try link.deliver()
        #expect(try home.mums.log.entry(entryID(of: kept))?.payload == .custom(CustomEntry(categoryID: tummy.id, timing: .moment(at: link.now))))

        link.isOnline = false
        _ = try started(try link.watch.startCustomTimer(tummy.id, now: link.now))
        try home.mums.log.deleteCustomCategory(tummy.id)
        let lookalike = try home.mums.log.createCustomCategory(in: familyID, name: "Floor play", mode: .timed)
        link.isOnline = true
        let receipts = try link.deliver()

        #expect(receipts.map(\.outcome) == [.rejected(.categoryUnavailable)])
        #expect(try home.mums.log.entries(for: home.baby.id, kind: .custom).allSatisfy { $0.payload != .custom(CustomEntry(categoryID: lookalike.id, timing: .timed(start: link.now, end: nil))) })
        #expect(try home.mums.log.runningEntries(for: home.baby.id).isEmpty)
    }

    @Test("Custom values and Bottle amounts keep their meaning through delivery")
    func valuesPreserved() throws {
        let home = try Household()
        let familyID = try home.mums.family.id
        let temperature = try home.mums.log.createCustomCategory(in: familyID, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°C")
        let link = try paired(home)
        let custom = try link.watch.logCustomMoment(temperature.id, value: 37.6, now: link.now)
        let bottle = try link.watch.logBottle(amount: Volume(4, .fluidOunces), contents: .formula, at: link.now - 20 * 60, now: link.now)
        try link.deliver()

        #expect(try home.mums.log.entry(entryID(of: custom))?.payload == .custom(CustomEntry(categoryID: temperature.id, timing: .moment(at: link.now), value: 37.6)))
        #expect(try home.mums.log.entry(entryID(of: bottle))?.payload == .bottle(BottleFeed(at: link.now - 20 * 60, amount: Volume(4, .fluidOunces), contents: .formula)))
    }

    @Test("A Watch snapshot carries each Custom category's icon and color, and decodes legacy categories without them")
    func customCategoryStyleTransport() throws {
        let home = try Household()
        let familyID = try home.mums.family.id
        let styled = try home.mums.log.createCustomCategory(
            in: familyID, name: "Bath", mode: .timed, iconSymbol: "bathtub.fill", colorName: "blue"
        )
        let plain = try home.mums.log.createCustomCategory(in: familyID, name: "Walk", mode: .moment)
        let link = try paired(home)

        let family = try #require(link.resolved.family)
        #expect(family.category(styled.id)?.iconSymbol == "bathtub.fill")
        #expect(family.category(styled.id)?.colorName == "blue")
        #expect(family.category(plain.id)?.iconSymbol == nil)
        #expect(family.category(plain.id)?.colorName == nil)

        let legacyJSON = Data("""
        {"id":"legacy","familyID":"\(familyID.rawValue)","name":"Legacy","mode":"moment","tracksNumber":false}
        """.utf8)
        let decoded = try JSONDecoder().decode(WatchCustomCategory.self, from: legacyJSON)
        #expect(decoded.iconSymbol == nil)
        #expect(decoded.colorName == nil)
    }

    @Test("A Note and a Measurement keep their words, value, and time across reconnection")
    func noteAndMeasurement() throws {
        let home = try Household()
        let link = try paired(home)
        link.isOnline = false
        let note = try link.watch.logNote("Rolled over 🎉", at: link.now - 300, now: link.now)
        let weight = try link.watch.logMeasurement(.weight, value: 9.5, unit: .pounds, now: link.now)
        let head = try link.watch.logMeasurement(.headCircumference, value: 15, unit: .inches, now: link.now)
        #expect(throws: WatchEngineError.invalid("A Note needs some text.")) { try link.watch.logNote("   ", now: link.now) }
        #expect(throws: WatchEngineError.invalid("A Measurement needs a value above zero.")) {
            try link.watch.logMeasurement(.height, value: 0, unit: .centimeters, now: link.now)
        }
        #expect(throws: WatchEngineError.invalid("That unit doesn't measure this.")) {
            try link.watch.logMeasurement(.weight, value: 50, unit: .centimeters, now: link.now)
        }
        link.isOnline = true
        try link.deliver(.twice)
        try home.settle()

        let savedNote = try #require(try home.dads.log.entry(entryID(of: note)))
        #expect(savedNote.notes == "Rolled over 🎉")
        #expect(savedNote.startedAt == link.now - 300)
        #expect(try home.dads.log.entry(entryID(of: weight))?.payload == .measurement(BabyMeasurement(at: link.now, kind: .weight, value: DisplayUnit.pounds.metric(from: 9.5))))
        #expect(try home.dads.log.entry(entryID(of: head))?.payload == .measurement(BabyMeasurement(at: link.now, kind: .headCircumference, value: 15 * 2.54)))
        #expect(try home.dads.log.entries(for: home.baby.id, kind: .measurement).count == 2)
    }

    @Test("A Watch time a little ahead of the iPhone waits for the iPhone's clock instead of being rejected")
    func clockAhead() throws {
        let home = try Household()
        let link = try paired(home)
        _ = try link.watch.logNote("Hiccups", now: link.now + 5)
        #expect(throws: WatchReceiverError.aheadOfPhoneClock) { try link.deliver() }
        home.mums.clock.set(link.now + 10)
        try link.deliver()
        #expect(try home.mums.log.entries(for: home.baby.id, kind: .note).count == 1)
    }

    @Test("The Watch keeps its own Baby across relaunches, and drops it when the Baby leaves the Family")
    func selection() throws {
        let home = try Household()
        let familyID = try home.mums.family.id
        let wren = try home.mums.log.addBaby(to: familyID, name: "Wren", birthDate: utc(2026, 1, 5), sex: .male)
        let link = try paired(home)
        #expect(link.resolved.selectedBaby == nil)
        #expect(throws: WatchEngineError.noBabySelected) { try link.watch.logDiaper(.wet, now: link.now) }

        try link.watch.selectBaby(wren.id)
        try link.restartWatch()
        try link.refresh()
        #expect(link.resolved.selectedBaby?.id == wren.id)

        try home.mums.log.purge([RecordRef(familyID: familyID, type: .baby, id: wren.id.rawValue)])
        home.mums.clock.set(utc(2026, 3, 10, 9, 1))
        try link.refresh()
        #expect(link.resolved.selectedBabyID == nil)
        #expect(link.watch.resolveTap(on: .diaper, now: link.now) == .needsBaby)
    }

    @Test("Before setup and with no Babies the Watch says what to do on iPhone")
    func setupStates() throws {
        let phone = try Device(member: mum)
        let link = try WatchLink(phone: phone)
        #expect(link.resolved.setup == .needsPhoneSetup)
        try link.refresh()
        #expect(link.resolved.setup == .noBabies(familyName: "My Family"))
    }

    @Test("Each channel and Member keeps its own selection")
    func scopesIsolated() {
        let family = FamilyID(rawValue: "f")
        let dev = WatchScope(channel: "dev", accountID: "a", familyID: family, memberID: mum)
        let prod = WatchScope(channel: "prod", accountID: "a", familyID: family, memberID: mum)
        let dads = WatchScope(channel: "dev", accountID: "a", familyID: family, memberID: dad)
        #expect(Set([dev.scopeKey, prod.scopeKey, dads.scopeKey]).count == 3)
    }

    @Test("Moment Logging style never offers Continue")
    func momentStyleNeverOffersContinue() throws {
        let home = try Household()
        let started = try home.mums.log.startBreastfeed(for: home.baby.id, on: .left, at: utc(2026, 3, 10, 8, 40))
        guard case .started(let entry) = started else { Issue.record("Expected started Breastfeed"); return }
        _ = try home.mums.log.perform(.end, on: entry.id, at: utc(2026, 3, 10, 8, 50))

        let link = try paired(home)
        QuickActionPreferences(defaults: link.defaults).setLoggingStyle(LoggingStyle(moments: [.breastfeed]), for: mum)
        home.mums.clock.set(utc(2026, 3, 10, 9, 0))
        try link.refresh()

        let outcome = link.watch.resolveTap(on: .breastfeed, now: link.now)
        #expect(!outcome.isContinueOffer)
        #expect(outcome == .openEditor(.breastfeed))
    }

    @Test("Delayed Watch End from before a remote Side switch is rejected and leaves the timer running")
    func delayedEndBeforeRemoteSwitchRejected() throws {
        let home = try Household()
        let started = try home.mums.log.startBreastfeed(for: home.baby.id, on: .left, at: utc(2026, 3, 10, 9, 0))
        guard case .started(let entry) = started else { Issue.record("Expected started Breastfeed"); return }
        let link = try paired(home)

        link.isOnline = false
        _ = try link.watch.endTimer(entry.id, now: utc(2026, 3, 10, 9, 5))

        home.mums.clock.set(utc(2026, 3, 10, 9, 8))
        _ = try home.mums.log.switchSide(entry.id, to: .breastfeed(.right), at: utc(2026, 3, 10, 9, 6))
        home.mums.clock.set(utc(2026, 3, 10, 9, 10))

        link.isOnline = true
        let receipts = try link.deliver()
        #expect(receipts.map(\.outcome) == [.rejected(.timerChangedElsewhere)])
        let after = try #require(try home.mums.log.entry(entry.id))
        #expect(after.payload.isRunning)
    }

    @Test("Starting a timer offers no Undo, while logging a Moment still does")
    func timedStartsOfferNoUndo() throws {
        let home = try Household()
        let link = try paired(home)

        _ = try started(try link.watch.startBreastfeed(on: .left, now: link.now))
        #expect(link.resolved.undo == nil)

        _ = try started(try link.watch.startPumping(on: .both, now: link.now + 1))
        #expect(link.resolved.undo == nil)

        _ = try started(try link.watch.startSleep(now: link.now + 2))
        #expect(link.resolved.undo == nil)

        _ = try link.watch.logDiaper(.wet, now: link.now + 3)
        #expect(link.resolved.undo != nil)
    }

    @Test("Deleting an unsent Watch timer with a local Side switch cancels it locally without sending anything")
    func deleteUnsentTimerWithSwitchCancelsLocally() throws {
        let home = try Household()
        let link = try paired(home)
        let action = try started(try link.watch.startPumping(on: .both, now: link.now))
        let id = entryID(of: action)
        try link.watch.switchPumpingSide(id, to: .left, now: link.now + 10)

        let result = try link.watch.deleteTimer(id, now: link.now + 15)
        #expect(result == .cancelledLocally)
        #expect(link.watch.actionsToSend().isEmpty)
        #expect(link.resolved.activeTimers(for: home.baby.id).isEmpty)
    }

    @Test("Deleting an attempted-send timer queues a delete even if the delete arrives before the create")
    func deleteAttemptedTimerQueuesDeleteAndHandlesReversedDelivery() throws {
        let home = try Household()
        let link = try paired(home)
        link.isOnline = false
        let action = try started(try link.watch.startBreastfeed(on: .left, now: link.now))
        let id = entryID(of: action)
        try link.deliver()

        guard case .deletionQueued = try link.watch.deleteTimer(id, now: link.now + 5) else {
            Issue.record("Expected queued deletion once create was attempted")
            return
        }
        #expect(link.resolved.activeTimers(for: home.baby.id).isEmpty)

        link.isOnline = true
        try link.deliver(.reversed)
        try link.deliver(.twice)
        try home.settle()
        #expect(try home.mums.log.entry(id) == nil)
        #expect(try home.dads.log.entry(id) == nil)
    }

    @Test("Deleting a phone-originated timer with an unsent Side switch still queues a delete for the iPhone")
    func deletePhoneTimerWithUnsentSwitchQueuesDelete() throws {
        let home = try Household()
        guard case .started(let entry) = try home.mums.log.startBreastfeed(for: home.baby.id, on: .left) else {
            Issue.record("Expected started timer on phone")
            return
        }
        let link = try paired(home)
        home.mums.clock.set(utc(2026, 3, 10, 9, 0, 5))
        try link.watch.switchBreastfeedSide(entry.id, to: .right, now: link.now)

        home.mums.clock.set(utc(2026, 3, 10, 9, 0, 10))
        guard case .deletionQueued = try link.watch.deleteTimer(entry.id, now: link.now) else {
            Issue.record("Phone timer must never cancel locally")
            return
        }
        #expect(link.resolved.activeTimers(for: home.baby.id).isEmpty)

        try link.deliver()
        let deleted = try #require(try home.mums.log.entry(entry.id))
        #expect(deleted.deletedAt != nil)
    }

    @Test("Deleting one of multiple active timers leaves the other running")
    func deleteOneOfMultipleTimersLeavesOtherRunning() throws {
        let home = try Household()
        let link = try paired(home)
        let feed = try started(try link.watch.startBreastfeed(on: .left, now: link.now))
        let sleep = try started(try link.watch.startSleep(now: link.now + 1))

        _ = try link.watch.deleteTimer(entryID(of: feed), now: link.now + 5)
        let remaining = link.resolved.activeTimers(for: home.baby.id)
        #expect(remaining.map(\.entryID) == [entryID(of: sleep)])
    }

    @Test("Caregiver cannot delete another Member's running or continued timer")
    func caregiverCannotDeleteOthersTimerOrContinuedTimer() throws {
        let home = try Household()
        try home.dadJoinsAsCaregiver()
        guard case .started(let mumsFeed) = try home.mums.log.startBreastfeed(for: home.baby.id, on: .left) else {
            Issue.record("Expected started Breastfeed")
            return
        }
        try home.settle()

        let dadsWatch = try WatchLink(phone: home.dads)
        try dadsWatch.refresh()
        try dadsWatch.watch.selectBaby(home.baby.id)

        let running = try #require(dadsWatch.resolved.activeTimers(for: home.baby.id).first)
        #expect(dadsWatch.resolved.family?.canDelete(running) == false)
        #expect(throws: WatchEngineError.permissionDenied) {
            try dadsWatch.watch.deleteTimer(mumsFeed.id, now: dadsWatch.now)
        }

        home.mums.clock.set(utc(2026, 3, 10, 9, 10))
        home.dads.clock.set(utc(2026, 3, 10, 9, 10))
        _ = try home.mums.log.perform(.end, on: mumsFeed.id)
        try home.settle()
        try dadsWatch.refresh()

        home.mums.clock.set(utc(2026, 3, 10, 9, 15))
        home.dads.clock.set(utc(2026, 3, 10, 9, 15))
        try dadsWatch.watch.continueBreastfeed(mumsFeed.id, on: .right, now: dadsWatch.now)
        let continued = try #require(dadsWatch.resolved.activeTimers(for: home.baby.id).first)
        #expect(continued.loggedBy == mum)
        #expect(dadsWatch.resolved.family?.canDelete(continued) == false)
        #expect(throws: WatchEngineError.permissionDenied) {
            try dadsWatch.watch.deleteTimer(mumsFeed.id, now: dadsWatch.now)
        }
    }

    @Test("An offline Watch upgrade keeps a previously paused feed in history and available to Continue")
    func pausedSnapshotUpgrade() throws {
        let home = try Household()
        _ = try home.mums.log.startBreastfeed(for: home.baby.id, on: .right)
        var state = try paired(home).watch.state
        guard case .ready(var family) = state.lastSnapshot?.state else {
            Issue.record("Expected a paired Watch")
            return
        }
        let pausedAt = utc(2026, 3, 10, 9, 10)
        var timer = try #require(family.activeTimers.first)
        timer.currentRunStartedAt = nil
        timer.elapsedBeforeCurrentRun = 8 * 60
        var fields = try PropertySerializationCheck.dictionary(for: timer)
        fields["isPaused"] = true
        fields["pausedAt"] = pausedAt
        let data = try PropertyListSerialization.data(fromPropertyList: fields, format: .binary, options: 0)
        family.activeTimers = [try PropertyListDecoder().decode(WatchTimerSummary.self, from: data)]
        state.lastSnapshot?.state = .ready(family)

        let upgraded = state.resolved(now: pausedAt + 60)
        let feed = try #require(upgraded.family?.continuable.first { $0.entryID == timer.entryID })
        #expect(feed.lastBreast == .right)
        #expect(feed.elapsed == 8 * 60)
        #expect(upgraded.recentEntries(for: home.baby.id).first { $0.entryID == timer.entryID }?.endedAt == pausedAt)
    }

    @Test("Pre-upgrade Watch queues with pause and resume decode, preserve unrelated entries, and snapshots keep isPaused=false")
    func preUpgradeWatchWireCompatibility() throws {
        let home = try Household()
        guard case .started(let feed) = try home.mums.log.startBreastfeed(for: home.baby.id, on: .right) else {
            Issue.record("Expected started Breastfeed")
            return
        }
        let link = try paired(home)
        let scope = try #require(link.watch.state.lastSnapshot?.scope)
        let pauseAt = utc(2026, 3, 10, 9, 10)
        let resumeAt = utc(2026, 3, 10, 9, 15)
        let diaperID = EntryID()

        let templateState = WatchPersistedState(
            lastSnapshot: link.watch.state.lastSnapshot,
            selectedBabyByScope: link.watch.state.selectedBabyByScope,
            pendingActions: [
                WatchPendingAction(
                    sequence: 1,
                    scope: scope,
                    babyID: home.baby.id,
                    createdAt: pauseAt,
                    command: .timerCommand(entryID: feed.id, command: .end, at: pauseAt),
                    displayTitle: "Breastfeed",
                    canUndo: false
                ),
                WatchPendingAction(
                    sequence: 2,
                    scope: scope,
                    babyID: home.baby.id,
                    createdAt: resumeAt,
                    command: .timerCommand(entryID: feed.id, command: .end, at: resumeAt),
                    displayTitle: "Breastfeed",
                    canUndo: false
                ),
                WatchPendingAction(
                    sequence: 3,
                    scope: scope,
                    babyID: home.baby.id,
                    createdAt: resumeAt,
                    command: .createEntry(entryID: diaperID, payload: .diaper(DiaperChange(at: resumeAt, contents: .wet)), notes: ""),
                    displayTitle: "Diaper change",
                    canUndo: false
                ),
            ],
            nextSequence: 4
        )
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        var xml = String(decoding: try encoder.encode(templateState), as: UTF8.self)
        let firstEnd = try #require(xml.range(of: "<key>end</key>"))
        xml.replaceSubrange(firstEnd, with: "<key>pause</key>")
        let secondEnd = try #require(xml.range(of: "<key>end</key>"))
        xml.replaceSubrange(secondEnd, with: "<key>resume</key>")

        let decoded = try PropertyListDecoder().decode(WatchPersistedState.self, from: Data(xml.utf8))
        #expect(decoded.pendingActions.count == 3)

        let overlaid = decoded.resolved(now: utc(2026, 3, 10, 9, 20))
        let localTimer = try #require(overlaid.activeTimers(for: home.baby.id).first)
        #expect(localTimer.activeBreast == .right)
        #expect(localTimer.elapsed(at: utc(2026, 3, 10, 9, 20)) == 15 * 60)
        #expect(overlaid.recentEntries(for: home.baby.id).contains { $0.entryID == diaperID })

        home.mums.clock.set(utc(2026, 3, 10, 9, 20))
        let receiver = try WatchPhoneReceiver(receiptStore: InMemoryWatchReceiptStore())
        let receipts = try receiver.receive(decoded.pendingActions, currentScope: scope, on: home.mums.log)
        #expect(receipts.map(\.outcome) == [.saved, .saved, .saved])
        #expect(try home.mums.log.entry(diaperID) != nil)

        let updated = try #require(try home.mums.log.entry(feed.id))
        guard case .breastfeed(let bf) = updated.payload, case .timed(let timer) = bf.timing else {
            Issue.record("Expected timed Breastfeed")
            return
        }
        #expect(timer.sides == [
            Side(breast: .right, start: utc(2026, 3, 10, 9), end: pauseAt),
            Side(breast: .right, start: resumeAt, continued: true),
        ])

        let summary = try #require(WatchTimerSummary(updated, categoryName: nil, loggedByName: "Mum"))
        let summaryPlist = try PropertySerializationCheck.dictionary(for: summary)
        #expect(summaryPlist["isPaused"] as? Bool == false)
    }
}

private enum PropertySerializationCheck {
    static func dictionary<T: Encodable>(for value: T) throws -> [String: Any] {
        let data = try PropertyListEncoder().encode(value)
        let raw = try PropertyListSerialization.propertyList(from: data, format: nil)
        return raw as? [String: Any] ?? [:]
    }
}

extension WatchTapOutcome {
    var isContinueOffer: Bool {
        if case .offerContinue = self { true } else { false }
    }
}

func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int) -> Date {
    utc(year, month, day, hour, minute) + TimeInterval(second)
}
