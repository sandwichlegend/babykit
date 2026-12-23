import BabylogCore
import Foundation

/// Sample Watch states for Settings → Watch on iPhone, built from the Member's real favorites with sample times.
/// Nothing here reads or writes the store, so previewing never creates an Entry.
public enum WatchPreviewFixtures {
    public enum Mode: String, Hashable, Sendable, CaseIterable {
        case noTimer
        case timerRunning
    }

    static let scope = WatchScope(
        channel: "preview",
        accountID: nil,
        familyID: FamilyID(rawValue: "preview-family"),
        memberID: MemberID(rawValue: "preview-member")
    )
    static let babyID = BabyID(rawValue: "preview-baby")

    /// In Timer running, the first timed favorite runs (Sleep when there is none), started 25 minutes before `now`.
    public static func makePreviewState(
        favorites: [WatchFavoriteItem],
        units: UnitSystem,
        loggingStyle: LoggingStyle,
        mode: Mode,
        now: Date,
        babyName: String = "Baby",
        categories: [CustomCategory] = [],
        homeChoices: [WatchHomeChoice]? = nil,
        medications: [Medication] = []
    ) -> WatchResolvedState {
        let liveMedications = medications.filter { !$0.isArchived }
        let defaultDoses = Dictionary(uniqueKeysWithValues: liveMedications.map { ($0.id, $0.unit == .milliliters ? 2.5 : 1.0) })
        let baby = WatchBaby(
            id: babyID,
            name: babyName,
            defaultDoses: defaultDoses,
            latestBottleAmountML: 120,
            latestBottleContents: .breastMilk,
            suggestedBreastSide: .right,
            suggestedDiaperContents: .wet
        )
        let liveCategories = categories.filter { $0.deletedAt == nil }
        var family = WatchFamilyState(
            scope: scope,
            familyName: "",
            memberName: "",
            role: .parent,
            babies: [baby],
            favorites: favorites,
            homeChoices: homeChoices,
            allActions: QuickAction.all(categories: liveCategories, medications: liveMedications),
            momentActions: LoggingStyle.Kind.all(categories: liveCategories).filter { loggingStyle[$0] == .moment }.map(\.quickAction),
            unitSystem: units,
            categories: liveCategories.map(WatchCustomCategory.init),
            medications: liveMedications.map { WatchMedication(id: $0.id, name: $0.name, unit: $0.unit) },
            activeTimers: [],
            continuable: [],
            recentEntries: []
        )
        let breastStart = now - 135 * 60
        let pumpStart = now - 190 * 60
        var samples: [(id: String, payload: EntryPayload, notes: String)] = [
            (
                "preview-breastfeed",
                .breastfeed(Breastfeed(sides: [Side(breast: .left, start: breastStart, end: breastStart + 15 * 60)], endedAt: breastStart + 15 * 60)),
                ""
            ),
            (
                "preview-pumping",
                .pumping(PumpingSession(sides: [Side(breast: .both, start: pumpStart, end: pumpStart + 18 * 60)], endedAt: pumpStart + 18 * 60)),
                ""
            ),
            ("preview-bottle", .bottle(BottleFeed(at: now - 105 * 60, amount: Volume(milliliters: 120), contents: .breastMilk)), ""),
            ("preview-diaper", .diaper(DiaperChange(at: now - 50 * 60, contents: .wet)), ""),
            ("preview-sleep", .sleep(Sleep(start: now - 160 * 60, end: now - 100 * 60)), ""),
            ("preview-measurement", .measurement(BabyMeasurement(at: now - 240 * 60, kind: .weight, value: 4.5)), ""),
            ("preview-note", .note(Note(at: now - 80 * 60)), "Smiled after nap"),
        ]
        for (index, med) in liveMedications.enumerated() {
            let amount = defaultDoses[med.id] ?? 1
            samples.append(
                (
                    "preview-dose-\(med.id.rawValue)",
                    .dose(Dose(medicationID: med.id, at: now - Double(260 + index * 10) * 60, amount: amount)),
                    ""
                )
            )
        }
        for (index, category) in liveCategories.enumerated() {
            let at = now - Double(35 + index * 10) * 60
            let timing: CustomTiming = category.mode == .timed ? .timed(start: at - 15 * 60, end: at) : .moment(at: at)
            let value: Double? = category.tracksNumber ? 10 : nil
            samples.append(
                (
                    "preview-custom-\(category.id.rawValue)",
                    .custom(CustomEntry(categoryID: category.id, timing: timing, value: value)),
                    ""
                )
            )
        }
        for sample in samples {
            family.recentEntries.append(
                WatchRecentEntry(
                    entryID: EntryID(rawValue: sample.id),
                    babyID: babyID,
                    payload: sample.payload,
                    summary: family.summary(of: sample.payload, notes: sample.notes),
                    loggedBy: scope.memberID
                )
            )
        }
        family.history = samples.flatMap { sampleWeek(of: $0.payload, id: $0.id, notes: $0.notes, now: now, family: family) }
        if mode == .timerRunning {
            let action = favorites.map(\.action).first { action in
                if case .custom(let id) = action { return family.category(id)?.mode == .timed }
                return action.timerKind != nil
            }
            let start = now - 25 * 60
            let payload: EntryPayload =
                switch action {
                case .breastfeed: .breastfeed(Breastfeed(sides: [Side(breast: baby.suggestedBreastSide, start: start)]))
                case .pumping: .pumping(PumpingSession(sides: [Side(breast: .both, start: start)]))
                case .custom(let id): .custom(CustomEntry(categoryID: id, timing: .timed(start: start, end: nil)))
                default: .sleep(Sleep(start: start))
                }
            let entry = Entry(
                id: EntryID(rawValue: "preview-timer"), babyID: babyID, payload: payload, loggedBy: scope.memberID,
                lastEditedBy: scope.memberID, createdAt: start
            )
            let categoryName: String? = if case .custom(let id) = action { family.category(id)?.name } else { nil }
            if let timer = WatchTimerSummary(entry, categoryName: categoryName, loggedByName: "") {
                family.activeTimers.append(timer)
                family.recentEntries.append(
                    WatchRecentEntry(
                        entryID: entry.id, babyID: babyID, payload: payload, summary: family.summary(of: payload, notes: ""), loggedBy: scope.memberID
                    )
                )
                let running = family.historyEntry(entry.id, payload: payload, notes: "", babyID: babyID)
                family.history?.append(running)
            }
        }
        family.recentEntries.sort { $0.startedAt > $1.startedAt }
        return WatchResolvedState(
            setup: .ready,
            family: family,
            selectedBabyID: babyID,
            lastUpdated: now,
            isStale: false,
            awaitingPhone: [],
            rejectedActions: [],
            undo: nil
        )
    }

    /// `payload` and the same kind of Entry every few hours before it, a little off each time, back to a week ago.
    private static func sampleWeek(of payload: EntryPayload, id: String, notes: String, now: Date, family: WatchFamilyState) -> [WatchHistoryEntry] {
        let latest = family.historyEntry(EntryID(rawValue: id), payload: payload, notes: notes, babyID: babyID)
        let hours: Double =
            switch payload.kind {
            case .breastfeed: 3.2
            case .diaper: 2.6
            case .sleep: 3.4
            case .bottle: 4.7
            case .pumping: 5.3
            case .dose, .custom, .note: 24
            case .measurement: 72
            }
        return (0..<Int(7 * 24 / hours)).map { index in
            var entry = latest
            guard index > 0 else { return entry }
            entry.entryID = EntryID(rawValue: "\(id)-\(index)")
            let shift = -Double(index) * hours * 3600 + sin(Double(index) * 2.4) * hours * 360
            entry.startedAt += shift
            entry.endedAt? += shift
            return entry
        }
    }
}
