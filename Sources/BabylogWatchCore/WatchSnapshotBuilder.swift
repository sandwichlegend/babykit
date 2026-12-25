import BabylogCore
import Foundation

/// Builds what the paired iPhone sends the Watch, from its store and the Member's preferences on that iPhone.
@MainActor
public struct WatchSnapshotBuilder {
    public var channel: String
    public var accountID: String?
    public var quickActions: QuickActionPreferences
    public var favorites: WatchFavoritesPreferences
    public var units: UnitPreferences
    /// How many of each Baby's newest Entries go to the Watch, besides the latest of each kind it summarizes.
    public var recentLimit: Int
    /// The most Entries the timeline gets, every Baby's together, newest first. WatchConnectivity refuses a message
    /// over about 65 KB, and a receipt carries the whole snapshot.
    static let historyLimit = 350

    public init(
        channel: String,
        accountID: String?,
        quickActions: QuickActionPreferences,
        favorites: WatchFavoritesPreferences,
        units: UnitPreferences,
        recentLimit: Int = 20
    ) {
        self.channel = channel
        self.accountID = accountID
        self.quickActions = quickActions
        self.favorites = favorites
        self.units = units
        self.recentLimit = recentLimit
    }

    /// The snapshot for the store's current Member in `familyID`, or in its first Family when `nil`.
    public func build(from store: BabyLog, familyID: FamilyID? = nil) throws -> WatchSnapshot {
        WatchSnapshot(generatedAt: store.now, state: try state(from: store, familyID: familyID))
    }

    private func state(from store: BabyLog, familyID: FamilyID?) throws -> WatchPairingState {
        let memberID = store.currentMemberID
        guard let family = try familyID.flatMap(store.family) ?? store.families().first,
            try store.hasAccess(memberID, to: family)
        else { return .needsPhoneSetup }
        let scope = WatchScope(channel: channel, accountID: accountID, familyID: family.id, memberID: memberID)
        let members = try store.members(in: family.id)
        let memberName = members.first { $0.id == memberID }?.displayName ?? ""
        let role = try store.role(of: memberID, in: family.id)
        let babies = try store.babies(in: family.id)
        guard !babies.isEmpty else { return .noBabies(scope: scope, familyName: family.name, memberName: memberName, role: role) }

        let categories = try store.customCategories(in: family.id)
        let medications = try store.medications(in: family.id)
        let unitSystem = units.unitSystem(for: memberID)
        let style = quickActions.loggingStyle(for: memberID)
        let names = Dictionary(members.map { ($0.id, $0.displayName) }, uniquingKeysWith: { $1 })
        let allMedications = Dictionary(try store.medications(in: family.id, includeArchived: true).map { ($0.id, $0) }, uniquingKeysWith: { $1 })

        var watchBabies: [WatchBaby] = []
        var continuable: [WatchContinuableSummary] = []
        var recent: [Entry] = []
        var history: [Entry] = []
        let weekAgo = store.now - Double(WatchResolvedState.timelineDays) * 86400
        for baby in babies {
            watchBabies.append(try watchBaby(baby, medications: medications, store: store))
            for kind in [EntryKind.breastfeed, .pumping] {
                if let newest = try store.entries(for: baby.id, kind: kind).first(where: { !$0.payload.isRunning }),
                    let summary = WatchContinuableSummary(newest, loggedByName: names[newest.loggedBy])
                {
                    continuable.append(summary)
                }
            }
            let entries = try store.entries(for: baby.id)
            var seenActions = Set<QuickAction>()
            let latestOfEachAction = entries.filter { seenActions.insert($0.payload.quickAction).inserted }
            let latestEndedSleep = entries.filter { $0.kind == .sleep }.max {
                ($0.payload.endedAt ?? .distantPast, $0.startedAt, $0.id.rawValue)
                    < ($1.payload.endedAt ?? .distantPast, $1.startedAt, $1.id.rawValue)
            }
            var seen = Set<EntryID>()
            history += entries.filter { $0.startedAt >= weekAgo || $0.payload.isRunning || ($0.payload.endedAt ?? .distantPast) > weekAgo }
            recent += (entries.prefix(recentLimit) + latestOfEachAction + [latestEndedSleep].compactMap(\.self)).filter { seen.insert($0.id).inserted }
        }

        history = Array(history.sorted { ($0.startedAt, $0.id.rawValue) > ($1.startedAt, $1.id.rawValue) }.prefix(Self.historyLimit))

        let running = try store.runningEntries(in: family.id)
        var categoryNamesIncludingDeleted: [CustomCategoryID: String] = [:]
        for entry in recent + running + history {
            guard case .custom(let custom) = entry.payload, categoryNamesIncludingDeleted[custom.categoryID] == nil else { continue }
            categoryNamesIncludingDeleted[custom.categoryID] = try store.customCategory(custom.categoryID)?.name
        }
        func categoryName(_ entry: Entry) -> String? {
            if case .custom(let custom) = entry.payload { categoryNamesIncludingDeleted[custom.categoryID] } else { nil }
        }

        func medication(_ entry: Entry) -> (name: String, unit: MedicationUnit)? {
            entry.payload.medicationID.flatMap { allMedications[$0] }.map { ($0.name, $0.unit) }
        }

        func summary(_ entry: Entry) -> WatchRecentEntry {
            WatchRecentEntry(
                entryID: entry.id,
                babyID: entry.babyID,
                payload: entry.payload,
                summary: WatchText.summary(
                    of: entry.payload,
                    notes: entry.notes,
                    categoryName: categoryName(entry),
                    medication: medication(entry),
                    units: unitSystem
                ),
                loggedBy: entry.loggedBy
            )
        }

        let timers = running.compactMap { WatchTimerSummary($0, categoryName: categoryName($0), loggedByName: names[$0.loggedBy] ?? "") }

        return .ready(
            WatchFamilyState(
                scope: scope,
                familyName: family.name,
                memberName: memberName,
                role: role,
                babies: watchBabies,
                favorites: favorites.effectiveFavorites(
                    for: memberID,
                    phoneArrangement: quickActions.arrangement(for: memberID),
                    categories: categories,
                    medications: medications,
                    unitSystem: unitSystem
                ),
                homeChoices: favorites.homeChoices(
                    for: memberID,
                    phoneArrangement: quickActions.arrangement(for: memberID),
                    categories: categories,
                    medications: medications
                ),
                allActions: QuickAction.all(categories: categories, medications: medications),
                momentActions: LoggingStyle.Kind.all(categories: categories).filter { style[$0] == .moment }.map(\.quickAction),
                unitSystem: unitSystem,
                categories: categories.map(WatchCustomCategory.init),
                medications: medications.map { WatchMedication(id: $0.id, name: $0.name, unit: $0.unit) },
                archivedMedications: allMedications.values.filter(\.isArchived).sorted { $0.name < $1.name }
                    .map { WatchMedication(id: $0.id, name: $0.name, unit: $0.unit) },
                activeTimers: timers.sorted { $0.stacksAbove($1) },
                continuable: continuable,
                recentEntries: recent.sorted { ($0.startedAt, $0.id.rawValue) > ($1.startedAt, $1.id.rawValue) }.map(summary),
                history: history.map {
                    WatchHistoryEntry(
                        entryID: $0.id, babyID: $0.babyID, payload: $0.payload, notes: $0.notes, categoryName: categoryName($0),
                        medication: medication($0), units: unitSystem
                    )
                }
            )
        )
    }

    private func watchBaby(_ baby: Baby, medications: [Medication], store: BabyLog) throws -> WatchBaby {
        var doses: [MedicationID: Double] = [:]
        for medication in medications {
            doses[medication.id] = try store.defaultDose(of: medication.id, for: baby.id)
        }
        let bottle = try store.newBottleFeed(for: baby.id)
        let emoji: String? = if case .emoji(let emoji, _) = baby.avatar { emoji } else { nil }
        return WatchBaby(
            id: baby.id,
            name: baby.name,
            avatarEmoji: emoji,
            defaultDoses: doses,
            latestBottleAmountML: bottle.amount?.milliliters,
            latestBottleContents: bottle.contents,
            suggestedBreastSide: try store.nextSide(for: baby.id) ?? .start,
            suggestedDiaperContents: try store.newDiaperChange(for: baby.id).contents
        )
    }
}

extension BabyLog {
    /// Whether `memberID` still belongs to the Family: its owner, or a Member with a record there.
    public func hasAccess(_ memberID: MemberID, to family: Family) throws -> Bool {
        if family.ownerID == memberID { return true }
        return try member(memberID, in: family.id) != nil
    }
}
