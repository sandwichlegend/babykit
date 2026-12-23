import BabylogCore
import BabylogSync
import BabylogTestSupport
import BabylogWatchCore
import Foundation
import Testing

@Suite("Watch favorites on iPhone")
struct WatchFavoritesTests {
    let family = FamilyID(rawValue: "home")
    let phone = QuickActionArrangement([.diaper, .sleep, .note])

    private func favorites(_ prefs: WatchFavoritesPreferences, categories: [CustomCategory] = [], medications: [Medication] = [], baby: WatchBaby? = nil)
        -> [WatchFavoriteItem]
    {
        prefs.effectiveFavorites(
            for: mum, phoneArrangement: phone, categories: categories, medications: medications, baby: baby, unitSystem: .metric
        )
    }

    @Test("Favorites follow the Member's iPhone Quick actions until the list is customized")
    func followsPhone() {
        let prefs = WatchFavoritesPreferences(defaults: freshDefaults())
        #expect(prefs.orderMode(for: mum) == .followingPhone)
        #expect(favorites(prefs).map(\.action) == [.diaper, .sleep, .note])

        let changed = QuickActionArrangement([.sleep, .bottle])
        #expect(prefs.favoriteActions(for: mum, phoneArrangement: changed) == [.sleep, .bottle])

        prefs.move(.note, before: .diaper, for: mum, phoneArrangement: phone)
        #expect(prefs.orderMode(for: mum) == .custom([.note, .diaper, .sleep]))
        #expect(prefs.favoriteActions(for: mum, phoneArrangement: changed) == [.note, .diaper, .sleep])
    }

    @Test("Adding or removing a favorite stops following, and the iPhone's own list is untouched")
    func addRemove() {
        let defaults = freshDefaults()
        let prefs = WatchFavoritesPreferences(defaults: defaults)
        let quickActions = QuickActionPreferences(defaults: defaults)
        quickActions.setArrangement(phone, for: mum)

        prefs.add(.bottle, for: mum, phoneArrangement: phone)
        prefs.remove(.note, for: mum, phoneArrangement: phone)
        #expect(prefs.orderMode(for: mum) == .custom([.diaper, .sleep, .bottle]))
        #expect(quickActions.arrangement(for: mum) == phone)
        #expect(prefs.orderMode(for: dad) == .followingPhone)
    }

    @Test("An empty list stays empty, and All actions still lists every kind")
    func emptyList() throws {
        let prefs = WatchFavoritesPreferences(defaults: freshDefaults())
        for action in phone.actions { prefs.remove(action, for: mum, phoneArrangement: phone) }
        #expect(prefs.orderMode(for: mum) == .custom([]))
        #expect(favorites(prefs).isEmpty)
        #expect(QuickAction.all(categories: [], medications: []) == QuickAction.builtIn)
    }

    @Test("An Archived Medication and a deleted Custom category hide, then come back in place")
    func unavailableComeBack() {
        let prefs = WatchFavoritesPreferences(defaults: freshDefaults())
        let tylenol = Medication(familyID: family, name: "Tylenol", unit: .milliliters)
        let tummy = CustomCategory(familyID: family, name: "Tummy time", mode: .timed)
        prefs.add(.dose(tylenol.id), for: mum, phoneArrangement: phone)
        prefs.add(.custom(tummy.id), for: mum, phoneArrangement: phone)
        prefs.move(.dose(tylenol.id), before: .sleep, for: mum, phoneArrangement: phone)

        var archived = tylenol
        archived.archivedAt = .now
        var deleted = tummy
        deleted.deletedAt = .now
        #expect(favorites(prefs, categories: [deleted], medications: [archived]).map(\.action) == [.diaper, .sleep, .note])

        let back = favorites(prefs, categories: [tummy], medications: [tylenol])
        #expect(back.map(\.action) == [.diaper, .dose(tylenol.id), .sleep, .note, .custom(tummy.id)])
    }

    @Test("Doses and Bottle feeds show the amount their editor starts from")
    func amounts() {
        let prefs = WatchFavoritesPreferences(defaults: freshDefaults())
        let tylenol = Medication(familyID: family, name: "Tylenol", unit: .milliliters)
        prefs.add(.dose(tylenol.id), for: mum, phoneArrangement: phone)
        prefs.add(.bottle, for: mum, phoneArrangement: phone)
        let baby = WatchBaby(
            id: BabyID(rawValue: "robin"), name: "Robin", defaultDoses: [tylenol.id: 2.5], latestBottleAmountML: 120, latestBottleContents: .formula
        )
        #expect(favorites(prefs, medications: [tylenol], baby: baby).map(\.previewDetail) == [nil, nil, nil, "2.5 mL", "120 mL · Formula"])
    }

    @Test("A Watch app from before Review first was the only way still reads a favorite, and opens its editor")
    func olderWatchReadsFavorite() throws {
        struct OlderItem: Decodable {
            var configuredTapBehavior: String
            var effectiveTapBehavior: String
            var requiresInput: Bool
        }
        let item = WatchFavoriteItem(action: .diaper, baby: nil, medicationUnit: nil, unitSystem: .metric)
        let older = try JSONDecoder().decode(OlderItem.self, from: JSONEncoder().encode(item))
        #expect(older.configuredTapBehavior == "openEditor")
        #expect(older.effectiveTapBehavior == "openEditor")
    }

    @MainActor
    @Test("A snapshot from an iPhone that still sends icon style and timer layout decodes the same")
    func retiredLookKeysDecode() throws {
        let home = try Household()
        let link = try WatchLink(phone: home.mums)
        let snapshot = try link.builder.build(from: home.mums.log)
        guard case .ready = snapshot.state else {
            Issue.record("Expected a ready snapshot, got \(snapshot.state)")
            return
        }

        func addingLook(_ value: Any) -> Any {
            if var dictionary = value as? [String: Any] {
                dictionary = dictionary.mapValues(addingLook)
                if dictionary["favorites"] != nil {
                    dictionary["iconStyle"] = "playful"
                    dictionary["timerLayout"] = "fullScreen"
                }
                return dictionary
            }
            if let array = value as? [Any] { return array.map(addingLook) }
            return value
        }
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot))
        let older = try JSONSerialization.data(withJSONObject: addingLook(json))
        #expect(String(decoding: older, as: UTF8.self).contains("timerLayout"))
        #expect(try JSONDecoder().decode(WatchSnapshot.self, from: older) == snapshot)
    }

    @Test("Payloads and wire messages survive encoding")
    func wireRoundTrip() throws {
        let at = utc(2026, 3, 10, 9)
        let payloads: [EntryPayload] = [
            .diaper(DiaperChange(at: at, contents: .both)),
            .breastfeed(Breastfeed(sides: [Side(breast: .left, start: at, end: at + 60), Side(breast: .right, start: at + 60)])),
            .breastfeed(Breastfeed(.moment(at: at, sides: [.right]))),
            .bottle(BottleFeed(at: at, amount: Volume(milliliters: 90), contents: .mixed)),
            .pumping(PumpingSession(.moment(at: at, sides: [.both]), amounts: [.both: Volume(milliliters: 40)])),
            .sleep(Sleep(start: at, end: at + 600, location: .crib)),
            .measurement(BabyMeasurement(at: at, kind: .height, value: 55.5)),
            .custom(CustomEntry(categoryID: CustomCategoryID(rawValue: "c"), timing: .timed(start: at, end: nil), value: 2)),
            .dose(Dose(medicationID: MedicationID(rawValue: "m"), at: at, amount: 1.25)),
            .note(Note(at: at)),
        ]
        let scope = WatchScope(channel: "dev", accountID: nil, familyID: family, memberID: mum)
        let actions = payloads.enumerated().map { index, payload in
            WatchPendingAction(
                sequence: UInt64(index), scope: scope, babyID: BabyID(rawValue: "b"), createdAt: at,
                command: .createEntry(entryID: EntryID(), payload: payload, notes: "n"), displayTitle: "t", canUndo: true
            )
        }
        let envelope = WatchWireEnvelope.actions(actions)
        #expect(try WatchWireEnvelope.decode(envelope.encoded()) == envelope)
    }

    @Test("Home starts with Last feed in place of Breastfeed and Bottle feed, and keeps exactly what the Member picks")
    func homeChoices() {
        let prefs = WatchFavoritesPreferences(defaults: freshDefaults())
        func choices(_ phone: QuickActionArrangement) -> [WatchHomeChoice] {
            prefs.homeChoices(for: mum, phoneArrangement: phone, categories: [], medications: [])
        }
        #expect(choices(QuickActionArrangement([.diaper, .bottle, .sleep, .breastfeed])) == [.action(.diaper), .lastFeed, .action(.sleep)])
        #expect(choices(QuickActionArrangement([.bottle, .diaper])) == [.action(.bottle), .action(.diaper)])

        let picked: [WatchHomeChoice] = [.action(.bottle), .action(.breastfeed), .lastFeed, .action(.dose(MedicationID(rawValue: "archived")))]
        prefs.setHomeChoices(picked, for: mum)
        #expect(choices(phone) == Array(picked.prefix(3)))
        prefs.setHomeChoices([picked[3]], for: mum)
        #expect(choices(phone) == [.lastFeed, .action(.diaper), .action(.sleep)])
        #expect(prefs.favoriteActions(for: mum, phoneArrangement: phone) == phone.actions)
    }

    @MainActor
    @Test("Home summary puts priority activities logged within 24 hours ahead of older ones")
    func homeSummaryRecencyPriorityFallback() throws {
        let home = try Household()
        let familyID = try home.mums.family.id
        let tylenol = try home.mums.log.createMedication(in: familyID, name: "Tylenol", unit: .milliliters)

        // Priority: Tylenol -> Bottle -> Pumping -> Sleep -> Diaper
        let link = try WatchLink(phone: home.mums)
        WatchFavoritesPreferences(defaults: link.defaults).setHomeChoices(
            [.dose(tylenol.id), .bottle, .pumping, .sleep, .diaper].map(WatchHomeChoice.action),
            for: mum
        )

        // Tylenol was logged 30h ago (outside 24h), Bottle 3h ago, Sleep ended 2h ago, Diaper 1h ago; Pumping never logged.
        home.mums.clock.set(utc(2026, 3, 10, 12, 0))
        _ = try home.mums.log.log(.dose(Dose(medicationID: tylenol.id, at: utc(2026, 3, 9, 6, 0), amount: 2.5)), for: home.baby.id)
        _ = try home.mums.log.log(.bottle(BottleFeed(at: utc(2026, 3, 10, 9, 0), amount: Volume(4, .fluidOunces))), for: home.baby.id)
        _ = try home.mums.log.log(.sleep(Sleep(start: utc(2026, 3, 10, 9, 30), end: utc(2026, 3, 10, 10, 0))), for: home.baby.id)
        _ = try home.mums.log.log(.diaper(DiaperChange(at: utc(2026, 3, 10, 11, 0), contents: .wet)), for: home.baby.id)

        try link.refresh()
        try link.watch.selectBaby(home.baby.id)

        let picked = link.resolved.homeSummaryItems(for: home.baby.id, now: utc(2026, 3, 10, 12, 0))
        #expect(picked.map(\.action) == [.bottle, .sleep, .diaper, .dose(tylenol.id)])

        // Once Tylenol is logged within 24h, it automatically takes slot #1 again.
        _ = try home.mums.log.log(.dose(Dose(medicationID: tylenol.id, at: utc(2026, 3, 10, 11, 30), amount: 2.5)), for: home.baby.id)
        try link.refresh()

        let pickedAfterDose = link.resolved.homeSummaryItems(for: home.baby.id, now: utc(2026, 3, 10, 12, 0))
        #expect(pickedAfterDose.map(\.action) == [.dose(tylenol.id), .bottle, .sleep, .diaper])
    }

    @MainActor
    @Test("Snapshot keeps the newest entry per Medication and Custom category for per-action Home summary readings")
    func snapshotRetainsLatestPerQuickAction() throws {
        let home = try Household()
        let familyID = try home.mums.family.id
        let tylenol = try home.mums.log.createMedication(in: familyID, name: "Tylenol", unit: .milliliters)
        let vitD = try home.mums.log.createMedication(in: familyID, name: "Vitamin D", unit: .drops)
        let tummy = try home.mums.log.createCustomCategory(in: familyID, name: "Tummy time", mode: .moment, tracksNumber: true, unit: "m")
        let bath = try home.mums.log.createCustomCategory(in: familyID, name: "Bath", mode: .moment)

        // Log older doses/custom entries, then 25 newer diapers so recentLimit alone would evict them.
        _ = try home.mums.log.log(.dose(Dose(medicationID: tylenol.id, at: utc(2026, 3, 10, 7, 0), amount: 2.5)), for: home.baby.id)
        _ = try home.mums.log.log(.dose(Dose(medicationID: vitD.id, at: utc(2026, 3, 10, 7, 10), amount: 1)), for: home.baby.id)
        _ = try home.mums.log.log(.custom(CustomEntry(categoryID: tummy.id, timing: .moment(at: utc(2026, 3, 10, 7, 20)), value: 12)), for: home.baby.id)
        _ = try home.mums.log.log(.custom(CustomEntry(categoryID: bath.id, timing: .moment(at: utc(2026, 3, 10, 7, 30)))), for: home.baby.id)
        for minute in 1...25 {
            _ = try home.mums.log.log(.diaper(DiaperChange(at: utc(2026, 3, 10, 8, minute), contents: .wet)), for: home.baby.id)
        }

        let link = try WatchLink(phone: home.mums)
        try link.refresh()
        try link.watch.selectBaby(home.baby.id)

        let resolved = link.resolved
        if case .since(_, let entry) = resolved.careReading(for: .dose(tylenol.id), babyID: home.baby.id) {
            #expect(entry.doseAmount == 2.5)
        } else {
            Issue.record("Expected Tylenol reading")
        }
        if case .since(_, let entry) = resolved.careReading(for: .dose(vitD.id), babyID: home.baby.id) {
            #expect(entry.doseAmount == 1)
        } else {
            Issue.record("Expected Vitamin D reading")
        }
        if case .since(_, let entry) = resolved.careReading(for: .custom(tummy.id), babyID: home.baby.id) {
            #expect(entry.customValue == 12)
        } else {
            Issue.record("Expected Tummy time reading")
        }
        if case .since(_, let entry) = resolved.careReading(for: .custom(bath.id), babyID: home.baby.id) {
            #expect(entry.customCategoryID == bath.id)
        } else {
            Issue.record("Expected Bath reading")
        }
    }
}
