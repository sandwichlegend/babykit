import BabylogCore
import Foundation

/// What the paired iPhone tells the Watch about the Family. The Watch keeps the newest one it got and lays its own
/// unconfirmed saves over it.
public struct WatchSnapshot: Codable, Equatable, Sendable {
    public var snapshotID: UUID
    /// On the iPhone's clock, like every time in a receipt, so the two compare.
    public var generatedAt: Date
    public var state: WatchPairingState
    /// How long after `generatedAt` the Watch stops presenting this as the Family's current state.
    public var staleAfter: TimeInterval

    public init(snapshotID: UUID = UUID(), generatedAt: Date, state: WatchPairingState, staleAfter: TimeInterval = 900) {
        self.snapshotID = snapshotID
        self.generatedAt = generatedAt
        self.state = state
        self.staleAfter = staleAfter
    }

    public var scope: WatchScope? {
        switch state {
        case .needsPhoneSetup: nil
        case .noBabies(let scope, _, _, _): scope
        case .ready(let family): family.scope
        }
    }

    public func isStale(at now: Date) -> Bool {
        now.timeIntervalSince(generatedAt) > staleAfter
    }
}

public enum WatchPairingState: Codable, Equatable, Sendable {
    /// No Family on the iPhone yet, or this Member has no access to it.
    case needsPhoneSetup
    case noBabies(scope: WatchScope, familyName: String, memberName: String, role: MemberRole)
    case ready(WatchFamilyState)
}

public struct WatchFamilyState: Codable, Equatable, Sendable {
    public var scope: WatchScope
    public var familyName: String
    public var memberName: String
    public var role: MemberRole
    /// Oldest first, as the iPhone lists them.
    public var babies: [WatchBaby]
    /// Resolved for no particular Baby. ``favorites(for:)`` resolves them for one.
    public var favorites: [WatchFavoriteItem]
    /// What Home can show, in the Member's order. `nil` from an iPhone app that predates Last feed.
    public var homeChoices: [WatchHomeChoice]?
    /// The same for a Watch app that predates Last feed.
    private var homeSummaryActions: [QuickAction]?
    /// Every kind the Family can log: built-in, live Custom categories, and Medications that aren't Archived.
    public var allActions: [QuickAction]
    /// The kinds the Member's Logging style logs as a Moment.
    public var momentActions: [QuickAction]
    public var unitSystem: UnitSystem
    /// Live ones only, so a deleted category can't be picked.
    public var categories: [WatchCustomCategory]
    /// Ones that aren't Archived.
    public var medications: [WatchMedication]
    /// Archived ones, so Siri can say why it won't log one rather than offer another.
    public var archivedMedications: [WatchMedication]
    /// Every Baby's running timers.
    public var activeTimers: [WatchTimerSummary]
    /// Per Baby, the newest ended timed Breastfeed and Pumping session, when it is the newest of its kind.
    public var continuable: [WatchContinuableSummary]
    /// Newest first, every Baby.
    public var recentEntries: [WatchRecentEntry]
    /// Every Baby's Entries of the last seven days. `nil` from an iPhone app that predates the Watch's timeline.
    public var history: [WatchHistoryEntry]?

    public init(
        scope: WatchScope,
        familyName: String,
        memberName: String,
        role: MemberRole,
        babies: [WatchBaby],
        favorites: [WatchFavoriteItem],
        homeChoices: [WatchHomeChoice]? = nil,
        allActions: [QuickAction],
        momentActions: [QuickAction],
        unitSystem: UnitSystem,
        categories: [WatchCustomCategory],
        medications: [WatchMedication],
        archivedMedications: [WatchMedication] = [],
        activeTimers: [WatchTimerSummary],
        continuable: [WatchContinuableSummary],
        recentEntries: [WatchRecentEntry],
        history: [WatchHistoryEntry]? = nil
    ) {
        self.scope = scope
        self.familyName = familyName
        self.memberName = memberName
        self.role = role
        self.babies = babies
        self.favorites = favorites
        self.homeChoices = homeChoices
        // Last feed covers Breastfeed and Bottle feed, which can be picked as well.
        homeSummaryActions = homeChoices?.flatMap(\.actions).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        self.allActions = allActions
        self.momentActions = momentActions
        self.unitSystem = unitSystem
        self.categories = categories
        self.medications = medications
        self.archivedMedications = archivedMedications
        self.activeTimers = activeTimers
        self.continuable = continuable
        self.recentEntries = recentEntries
        self.history = history
    }

    public func baby(_ id: BabyID) -> WatchBaby? {
        babies.first { $0.id == id }
    }

    public func category(_ id: CustomCategoryID) -> WatchCustomCategory? {
        categories.first { $0.id == id }
    }

    public func medication(_ id: MedicationID) -> WatchMedication? {
        medications.first { $0.id == id }
    }

    public func canDelete(_ timer: WatchTimerSummary) -> Bool {
        role == .parent || timer.loggedBy == scope.memberID
    }

    public var effectiveHomeChoices: [WatchHomeChoice] {
        homeChoices ?? homeSummaryActions?.map(WatchHomeChoice.action) ?? WatchHomeChoice.defaults(for: favorites.map(\.action))
    }

    /// The favorites with each one's amount worked out for `babyID`.
    public func favorites(for babyID: BabyID?) -> [WatchFavoriteItem] {
        let baby = babyID.flatMap(baby)
        return favorites.map { item in
            let unit: MedicationUnit? = if case .dose(let id) = item.action { medication(id)?.unit } else { nil }
            return WatchFavoriteItem(
                action: item.action,
                baby: baby,
                medicationUnit: unit,
                unitSystem: unitSystem
            )
        }
    }

    public var loggingStyle: LoggingStyle {
        let live = categories.map(\.customCategory)
        return LoggingStyle(moments: Set(momentActions.compactMap { LoggingStyle.Kind($0, categories: live) }))
    }
}

public struct WatchBaby: Codable, Equatable, Sendable, Identifiable {
    public var id: BabyID
    public var name: String
    public var avatarEmoji: String?
    /// The Baby's Default dose of each Medication that has one.
    public var defaultDoses: [MedicationID: Double]
    /// The amount of the Baby's last Bottle feed that recorded one.
    public var latestBottleAmountML: Double?
    /// The contents a new Bottle feed starts from: the Family default, else the last Bottle feed's.
    public var latestBottleContents: BottleContents?
    public var suggestedBreastSide: Breast
    public var suggestedDiaperContents: DiaperContents

    public init(
        id: BabyID,
        name: String,
        avatarEmoji: String? = nil,
        defaultDoses: [MedicationID: Double] = [:],
        latestBottleAmountML: Double? = nil,
        latestBottleContents: BottleContents? = nil,
        suggestedBreastSide: Breast = .left,
        suggestedDiaperContents: DiaperContents = .wet
    ) {
        self.id = id
        self.name = name
        self.avatarEmoji = avatarEmoji
        self.defaultDoses = defaultDoses
        self.latestBottleAmountML = latestBottleAmountML
        self.latestBottleContents = latestBottleContents
        self.suggestedBreastSide = suggestedBreastSide
        self.suggestedDiaperContents = suggestedDiaperContents
    }
}

public struct WatchCustomCategory: Codable, Equatable, Sendable, Identifiable {
    public var id: CustomCategoryID
    public var familyID: FamilyID
    public var name: String
    public var mode: CustomCategoryMode
    public var unit: String?
    public var tracksNumber: Bool
    public var iconSymbol: String?
    public var colorName: String?

    public init(_ category: CustomCategory) {
        id = category.id
        familyID = category.familyID
        name = category.name
        mode = category.mode
        unit = category.unit
        tracksNumber = category.tracksNumber
        iconSymbol = category.iconSymbol
        colorName = category.colorName
    }

    var customCategory: CustomCategory {
        CustomCategory(
            id: id,
            familyID: familyID,
            name: name,
            mode: mode,
            unit: unit,
            tracksNumber: tracksNumber,
            iconSymbol: iconSymbol,
            colorName: colorName
        )
    }
}

public struct WatchMedication: Codable, Equatable, Sendable, Identifiable {
    public var id: MedicationID
    public var name: String
    public var unit: MedicationUnit

    public init(id: MedicationID, name: String, unit: MedicationUnit) {
        self.id = id
        self.name = name
        self.unit = unit
    }
}

/// A running Timed entry as the Watch shows it. The elapsed time keeps counting from these timestamps
/// without the iPhone.
public struct WatchTimerSummary: Codable, Equatable, Sendable, Identifiable {
    public var entryID: EntryID
    public var babyID: BabyID
    public var kind: EntryKind
    public var timerKind: TimerKind
    public var startedAt: Date
    /// Time from Sides that already ended.
    public var elapsedBeforeCurrentRun: TimeInterval
    /// When the running stretch started. `nil` only for a pre-upgrade paused record loaded from disk.
    public var currentRunStartedAt: Date?
    public var activeBreast: Breast?
    public var activePumpingBreast: PumpingBreast?
    public var customCategoryID: CustomCategoryID?
    public var customCategoryName: String?
    public var loggedBy: MemberID
    public var loggedByName: String
    /// Started or changed on the Watch, and the iPhone hasn't confirmed it yet.
    public var isPendingOnWatch: Bool
    /// Emitted as `false` so paired Watches still on the previous build decode snapshots without error.
    private var isPaused: Bool? = false
    var pausedAt: Date?
    var breastfeedSides: [Side<Breast>]?

    public init(
        entryID: EntryID,
        babyID: BabyID,
        kind: EntryKind,
        timerKind: TimerKind,
        startedAt: Date,
        elapsedBeforeCurrentRun: TimeInterval = 0,
        currentRunStartedAt: Date?,
        activeBreast: Breast? = nil,
        activePumpingBreast: PumpingBreast? = nil,
        customCategoryID: CustomCategoryID? = nil,
        customCategoryName: String? = nil,
        loggedBy: MemberID,
        loggedByName: String,
        isPendingOnWatch: Bool = false
    ) {
        self.entryID = entryID
        self.babyID = babyID
        self.kind = kind
        self.timerKind = timerKind
        self.startedAt = startedAt
        self.elapsedBeforeCurrentRun = elapsedBeforeCurrentRun
        self.currentRunStartedAt = currentRunStartedAt
        self.activeBreast = activeBreast
        self.activePumpingBreast = activePumpingBreast
        self.customCategoryID = customCategoryID
        self.customCategoryName = customCategoryName
        self.loggedBy = loggedBy
        self.loggedByName = loggedByName
        self.isPendingOnWatch = isPendingOnWatch
    }

    /// `nil` unless `entry` is a Timed entry that still runs.
    public init?(_ entry: Entry, categoryName: String?, loggedByName: String, isPendingOnWatch: Bool = false) {
        guard entry.payload.isRunning, let timerKind = entry.payload.timerKind, let reading = TimerReading(entry.payload) else { return nil }
        var breast: Breast?
        var pumpingBreast: PumpingBreast?
        var breastfeedSides: [Side<Breast>]?
        switch entry.payload {
        case .breastfeed(let breastfeed):
            breast = breastfeed.timing.timer?.sides.last?.breast
            breastfeedSides = breastfeed.timing.timer?.sides
        case .pumping(let pumping):
            pumpingBreast = pumping.timing.timer?.sides.last?.breast
        case .diaper, .bottle, .sleep, .measurement, .custom, .dose, .note:
            break
        }
        let categoryID: CustomCategoryID? = if case .custom(let custom) = entry.payload { custom.categoryID } else { nil }
        self.init(
            entryID: entry.id,
            babyID: entry.babyID,
            kind: entry.kind,
            timerKind: timerKind,
            startedAt: entry.startedAt,
            elapsedBeforeCurrentRun: reading.finished,
            currentRunStartedAt: reading.stretchStart,
            activeBreast: breast,
            activePumpingBreast: pumpingBreast,
            customCategoryID: categoryID,
            customCategoryName: categoryID == nil ? nil : categoryName,
            loggedBy: entry.loggedBy,
            loggedByName: loggedByName,
            isPendingOnWatch: isPendingOnWatch
        )
        self.breastfeedSides = breastfeedSides
    }

    public var id: EntryID { entryID }

    public var currentSegmentStart: Date? { currentRunStartedAt }

    public func elapsed(at now: Date) -> TimeInterval {
        elapsedBeforeCurrentRun + (currentRunStartedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    func stacksAbove(_ other: WatchTimerSummary) -> Bool {
        if startedAt != other.startedAt { return startedAt > other.startedAt }
        return entryID.rawValue < other.entryID.rawValue
    }
}

/// An ended timed Breastfeed or Pumping session the Watch can offer to Continue for 30 minutes after it ended.
public struct WatchContinuableSummary: Codable, Equatable, Sendable, Identifiable {
    public var entryID: EntryID
    public var babyID: BabyID
    public var kind: EntryKind
    public var startedAt: Date
    public var endedAt: Date
    /// Time the session ran, breaks left out, so Continue keeps counting from it.
    public var elapsed: TimeInterval
    public var lastBreast: Breast?
    public var lastPumpingBreast: PumpingBreast?
    public var loggedBy: MemberID?
    public var loggedByName: String?
    var breastfeedSides: [Side<Breast>]?

    public init(
        entryID: EntryID,
        babyID: BabyID,
        kind: EntryKind,
        startedAt: Date,
        endedAt: Date,
        elapsed: TimeInterval,
        lastBreast: Breast? = nil,
        lastPumpingBreast: PumpingBreast? = nil,
        loggedBy: MemberID? = nil,
        loggedByName: String? = nil
    ) {
        self.entryID = entryID
        self.babyID = babyID
        self.kind = kind
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.elapsed = elapsed
        self.lastBreast = lastBreast
        self.lastPumpingBreast = lastPumpingBreast
        self.loggedBy = loggedBy
        self.loggedByName = loggedByName
    }

    /// `nil` unless `entry` is an ended timed Breastfeed or Pumping session.
    public init?(_ entry: Entry, loggedByName: String? = nil) {
        guard entry.deletedAt == nil, !entry.payload.isRunning, entry.payload.timerKind != nil, let end = entry.payload.endedAt,
              let reading = TimerReading.ended(entry.payload)
        else { return nil }
        switch entry.payload {
        case .breastfeed(let breastfeed):
            self.init(
                entryID: entry.id, babyID: entry.babyID, kind: .breastfeed, startedAt: entry.startedAt, endedAt: end,
                elapsed: reading.finished, lastBreast: breastfeed.timing.breasts.last,
                loggedBy: entry.loggedBy, loggedByName: loggedByName
            )
            self.breastfeedSides = breastfeed.timing.timer?.sides
        case .pumping(let pumping):
            self.init(
                entryID: entry.id, babyID: entry.babyID, kind: .pumping, startedAt: entry.startedAt, endedAt: end,
                elapsed: reading.finished, lastPumpingBreast: pumping.timing.breasts.last,
                loggedBy: entry.loggedBy, loggedByName: loggedByName
            )
        case .diaper, .bottle, .sleep, .measurement, .custom, .dose, .note:
            return nil
        }
    }

    public var id: EntryID { entryID }

    public func isContinuable(at now: Date) -> Bool {
        now >= endedAt && now.timeIntervalSince(endedAt) <= BabyLog.continueWindow.timeInterval
    }
}

/// One recent Entry as the Watch, its widgets, and Siri read it.
public struct WatchRecentEntry: Codable, Equatable, Sendable, Identifiable {
    public var entryID: EntryID
    public var babyID: BabyID
    public var kind: EntryKind
    public var startedAt: Date
    public var endedAt: Date?
    public var isRunning: Bool
    public var isMoment: Bool
    public var summary: String
    public var diaperContents: DiaperContents?
    public var bottleAmountML: Double?
    public var bottleContents: BottleContents?
    public var lastBreastSide: Breast?
    public var lastPumpingSide: PumpingBreast?
    public var doseAmount: Double?
    public var customValue: Double?
    public var measurementKind: MeasurementKind?
    public var measurementValue: Double?
    public var medicationID: MedicationID?
    public var customCategoryID: CustomCategoryID?
    public var loggedBy: MemberID
    /// Saved on the Watch, and the iPhone hasn't confirmed it yet.
    public var isPendingOnWatch: Bool

    public init(
        entryID: EntryID,
        babyID: BabyID,
        payload: EntryPayload,
        summary: String,
        loggedBy: MemberID,
        isPendingOnWatch: Bool = false
    ) {
        self.entryID = entryID
        self.babyID = babyID
        kind = payload.kind
        startedAt = payload.startedAt ?? .distantPast
        endedAt = payload.endedAt
        isRunning = payload.isRunning
        isMoment = payload.isMomentKind
        self.summary = summary
        switch payload {
        case .diaper(let diaper):
            diaperContents = diaper.contents
        case .bottle(let bottle):
            bottleAmountML = bottle.amount?.milliliters
            bottleContents = bottle.contents
        case .breastfeed(let feed):
            lastBreastSide = feed.timing.breasts.last
        case .pumping(let pumping):
            lastPumpingSide = pumping.timing.breasts.last
        case .dose(let dose):
            doseAmount = dose.amount
        case .custom(let custom):
            customValue = custom.value
        case .measurement(let measurement):
            measurementKind = measurement.kind
            measurementValue = measurement.value
        case .sleep, .note:
            break
        }
        medicationID = payload.medicationID
        if case .custom(let custom) = payload { customCategoryID = custom.categoryID }
        self.loggedBy = loggedBy
        self.isPendingOnWatch = isPendingOnWatch
    }

    public var id: EntryID { entryID }

    public var isFeed: Bool { kind == .breastfeed || kind == .bottle }

    public var quickAction: QuickAction {
        switch kind {
        case .breastfeed: .breastfeed
        case .bottle: .bottle
        case .diaper: .diaper
        case .pumping: .pumping
        case .sleep: .sleep
        case .measurement: .measurement
        case .note: .note
        case .dose: medicationID.map(QuickAction.dose) ?? .note
        case .custom: customCategoryID.map(QuickAction.custom) ?? .note
        }
    }
}

extension EntryPayload {
    /// A Moment of a kind that can also be timed.
    fileprivate var isMomentKind: Bool {
        switch self {
        case .breastfeed(let breastfeed): breastfeed.timing.timer == nil
        case .pumping(let pumping): pumping.timing.timer == nil
        case .custom(let custom): if case .moment = custom.timing { true } else { false }
        case .diaper, .bottle, .sleep, .measurement, .dose, .note: false
        }
    }
}
