import BabylogCore
import BabylogWatchCore
import Observation
import OSLog
import SwiftUI
import WidgetKit

@MainActor
@Observable
final class AppModel {
    enum LaunchStage {
        case intro, terms, ready
    }

    let store: BabyLog
    let insights: InsightsCoordinator
    private(set) var logID = UUID()
    private(set) var familyID: FamilyID
    private(set) var failure: String?
    var recentDeletion: Deletion?
    private(set) var hapticCue: HapticCue?
    private(set) var launchStage: LaunchStage

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let intelligenceBackend: any IntelligenceBackend
    @ObservationIgnored private let intelligencePreferences: IntelligencePreferences
    @ObservationIgnored private let logger = Logger(subsystem: AppConfig.logSubsystem, category: "store")
    @ObservationIgnored private var cachedUnitSystem: (MemberID, UnitSystem)?
    @ObservationIgnored private var cachedQuickActions: (MemberID, QuickActionArrangement)?
    @ObservationIgnored private var cachedLoggingStyle: (MemberID, LoggingStyle)?
    private var selectedBabyID: BabyID?
    private var unitsRevision = 0
    private var quickActionsRevision = 0
    private(set) var watchFavoritesRevision = 0

    init(store: BabyLog, defaults: UserDefaults = AppGroup.defaults, backend: any IntelligenceBackend = makeIntelligenceBackend()) throws {
        self.store = store
        self.defaults = defaults
        intelligenceBackend = backend
        intelligencePreferences = IntelligencePreferences(defaults: defaults)
        insights = InsightsCoordinator(store: store, backend: backend, preferences: intelligencePreferences)
        let chosen = defaults.string(forKey: Self.selectedFamilyKey).map(FamilyID.init(rawValue:))
        let existingFamily = try chosen.flatMap(store.family) ?? store.families().first
        familyID = try existingFamily?.id ?? Self.ensureFamily(in: store).id
        if let version = defaults.string(forKey: Self.acceptedTermsKey) {
            launchStage = version == LegalDocument.termsVersion ? .ready : .terms
        } else if existingFamily == nil || defaults.bool(forKey: Self.tourInProgressKey) {
            defaults.set(true, forKey: Self.tourInProgressKey)
            launchStage = .intro
        } else {
            launchStage = .terms
        }
        selectedBabyID = defaults.string(forKey: AppGroup.selectedBabyKey).map(BabyID.init(rawValue:))
        dataChartRange = ChartRange(rawValue: defaults.integer(forKey: Self.dataChartRangeKey)) ?? .sevenDays
        logListStyle = defaults.string(forKey: Self.logListStyleKey).flatMap(LogListStyle.init(rawValue:)) ?? .comfortable
        homeChapterAnchor = defaults.string(forKey: Self.homeChapterAnchorKey).flatMap(ChapterAnchor.init(rawValue:))
        iconStyle = IconStyle.current(in: defaults)
        attempt { try store.purgeTrash() }
        attempt { try store.purgeEditHistory() }
    }

    private static let tourInProgressKey = "onboarding.tourInProgress"
    private static let acceptedTermsKey = "terms.acceptedVersion"
    private static let selectedFamilyKey = "selectedFamilyID"
    private static let dataChartRangeKey = "dataChartRange"
    private static let logListStyleKey = "logListStyle"
    private static let homeChapterAnchorKey = "homeChapterAnchor"

    private static func ensureFamily(in store: BabyLog) throws -> Family {
        try store.ensureFamily(named: String(localized: "My Family"), memberDisplayName: String(localized: "Parent"))
    }

    var families: [Family] {
        read([]) { try store.families() }
    }

    func showTerms() {
        defaults.removeObject(forKey: Self.tourInProgressKey)
        launchStage = .terms
    }

    func agreeToTerms() {
        defaults.set(LegalDocument.termsVersion, forKey: Self.acceptedTermsKey)
        launchStage = .ready
    }

    func select(_ family: FamilyID) {
        familyID = family
        defaults.set(family.rawValue, forKey: Self.selectedFamilyKey)
    }

    func didSwitchAccounts() {
        logID = UUID()
        recentDeletion = nil
        failure = nil
        selectedBabyID = nil
        defaults.removeObject(forKey: AppGroup.selectedBabyKey)
        defaults.removeObject(forKey: AppGroup.widgetLoggedEntryKey)
        insights.clearReport()
    }

    func reselectFamily() {
        attempt {
            if try store.family(familyID) == nil { select(try Self.ensureFamily(in: store).id) }
        }
    }

    /// A store that can't be read leaves every control in place, as in a Family made before roles existed.
    var permissions: FamilyPermissions {
        read(FamilyPermissions(role: .parent, isFamilyOwner: true, currentMemberID: store.currentMemberID, familyOwnerID: nil)) {
            try store.permissions(in: familyID)
        }
    }

    var babies: [Baby] {
        read([]) { try store.babies(in: familyID) }
    }

    var currentBaby: Baby? {
        let babies = babies
        return babies.first { $0.id == selectedBabyID } ?? babies.first
    }

    func select(_ baby: BabyID) {
        guard selectedBabyID != baby else { return }
        selectedBabyID = baby
        defaults.set(baby.rawValue, forKey: AppGroup.selectedBabyKey)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// How many days the Data tab charts. Kept per device, never synced.
    var dataChartRange: ChartRange {
        didSet { defaults.set(dataChartRange.rawValue, forKey: Self.dataChartRangeKey) }
    }

    /// How entries appear inside each day's card on the Home Screen. Kept per device, never synced.
    var logListStyle: LogListStyle {
        didSet { defaults.set(logListStyle.rawValue, forKey: Self.logListStyleKey) }
    }

    /// Which Entries split each day on the Home Screen into Chapters. `nil` is Off. Kept per device, never synced.
    var homeChapterAnchor: ChapterAnchor? {
        didSet { defaults.set(homeChapterAnchor?.rawValue, forKey: Self.homeChapterAnchorKey) }
    }

    /// Which LunIcons variant renders across the app and its widgets. Kept per device.
    var iconStyle: IconStyle {
        didSet {
            defaults.set(iconStyle.rawValue, forKey: AppGroup.iconStyleKey)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    var unitSystem: UnitSystem {
        get {
            _ = unitsRevision
            let member = store.currentMemberID
            if let cached = cachedUnitSystem, cached.0 == member { return cached.1 }
            let value = UnitPreferences(defaults: defaults).unitSystem(for: member)
            cachedUnitSystem = (member, value)
            return value
        }
        set {
            let member = store.currentMemberID
            UnitPreferences(defaults: defaults).setUnitSystem(newValue, for: member)
            cachedUnitSystem = (member, newValue)
            unitsRevision += 1
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    var quickActions: QuickActionArrangement {
        get {
            _ = quickActionsRevision
            let member = store.currentMemberID
            if let cached = cachedQuickActions, cached.0 == member { return cached.1 }
            let value = QuickActionPreferences(defaults: defaults).arrangement(for: member)
            cachedQuickActions = (member, value)
            return value
        }
        set {
            let member = store.currentMemberID
            QuickActionPreferences(defaults: defaults).setArrangement(newValue, for: member)
            cachedQuickActions = (member, newValue)
            quickActionsRevision += 1
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    var loggingStyle: LoggingStyle {
        get {
            _ = quickActionsRevision
            let member = store.currentMemberID
            if let cached = cachedLoggingStyle, cached.0 == member { return cached.1 }
            let value = QuickActionPreferences(defaults: defaults).loggingStyle(for: member)
            cachedLoggingStyle = (member, value)
            return value
        }
        set {
            let member = store.currentMemberID
            QuickActionPreferences(defaults: defaults).setLoggingStyle(newValue, for: member)
            cachedLoggingStyle = (member, newValue)
            quickActionsRevision += 1
        }
    }

    var haptics: Bool {
        get {
            _ = quickActionsRevision
            return QuickActionPreferences(defaults: defaults).haptics(for: store.currentMemberID)
        }
        set {
            QuickActionPreferences(defaults: defaults).setHaptics(newValue, for: store.currentMemberID)
            quickActionsRevision += 1
        }
    }

    var opensEditorOnTimerStart: Bool {
        get {
            _ = quickActionsRevision
            return QuickActionPreferences(defaults: defaults).opensEditorOnTimerStart(for: store.currentMemberID)
        }
        set {
            QuickActionPreferences(defaults: defaults).setOpensEditorOnTimerStart(newValue, for: store.currentMemberID)
            quickActionsRevision += 1
        }
    }

    /// A store that can't be read falls back to the default hours, so Sleep labels still read sensibly.
    var familyOvernight: OvernightWindow {
        read(nil) { try store.family(familyID) }?.settings.overnight ?? .default
    }

    var onDeviceOnlyIntelligence: Bool {
        get { insights.onDeviceOnly }
        set { insights.setOnDeviceOnly(newValue) }
    }

    func makeAskController(for baby: Baby, seedHighlight: Highlight? = nil) -> AskSessionController {
        AskSessionController(
            store: store,
            backend: intelligenceBackend,
            preferences: intelligencePreferences,
            baby: baby,
            unitSystem: unitSystem,
            seedHighlight: seedHighlight
        )
    }

    func play(_ haptic: Haptic) {
        if haptics { hapticCue = HapticCue(haptic) }
    }

    func dismissStoppedTimer(_ entryID: EntryID) {
        store.dismissStoppedTimer(entryID)
        play(.tapped)
        Task { await TimerCoordinator.shared.refresh() }
    }

    /// `fallback` is the name the Member had when the record was made, so someone who has left the Family is still named.
    func name(of member: MemberID, fallback: String? = nil) -> String {
        if member == store.currentMemberID { return String(localized: "You") }
        if let current = read(nil, { try store.member(member, in: familyID) }) { return current.displayName }
        if let fallback, !fallback.isEmpty { return fallback }
        return String(localized: "A former Member")
    }

    func read<Value>(_ fallback: Value, _ query: () throws -> Value) -> Value {
        do {
            return try query()
        } catch {
            logger.error("Query failed: \(error)")
            return fallback
        }
    }

    @discardableResult
    func attempt(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            return true
        } catch {
            logger.error("Change failed: \(error)")
            failure = error.localizedDescription
            return false
        }
    }

    func fail(_ error: any Error) {
        failure = error.localizedDescription
    }

    var hasFailure: Bool {
        get { failure != nil }
        set { if !newValue { failure = nil } }
    }
}

extension AppModel {
    static var watchChannel: String { AppConfig.urlScheme }

    /// Kept beside the iPhone Quick actions on this iPhone, and never written to them.
    var watchFavorites: WatchFavoritesPreferences { WatchFavoritesPreferences(defaults: defaults) }

    var watchFavoritesOrderMode: WatchFavoritesOrderMode {
        _ = watchFavoritesRevision
        return watchFavorites.orderMode(for: store.currentMemberID)
    }

    /// Bumps whenever anything the Watch snapshot reads from this iPhone's preferences changes, or the Family does.
    var watchSnapshotInputs: [String] {
        [watchFavoritesRevision, quickActionsRevision, unitsRevision].map(String.init) + [familyID.rawValue]
    }

    /// The current Member's Watch favorites as the Watch shows them for `babyID`, with each amount worked out.
    func watchFavoriteItems(for babyID: BabyID?) -> [WatchFavoriteItem] {
        _ = watchFavoritesRevision
        _ = quickActionsRevision
        _ = unitsRevision
        if case .ready(let family)? = read(nil, { try watchSnapshot(accountID: nil) })?.state {
            return family.favorites(for: babyID)
        }
        return watchFavorites.effectiveFavorites(
            for: store.currentMemberID,
            phoneArrangement: quickActions,
            categories: customCategories,
            medications: medications,
            unitSystem: unitSystem
        )
    }

    /// Actions the Member can add to their Watch favorites: built-in kinds, live Custom categories, current Medications.
    var addableWatchFavorites: [QuickAction] {
        _ = watchFavoritesRevision
        _ = quickActionsRevision
        let current = Set(watchFavorites.favoriteActions(for: store.currentMemberID, phoneArrangement: quickActions))
        return QuickAction.all(categories: customCategories, medications: medications).filter { !current.contains($0) }
    }

    func addWatchFavorite(_ action: QuickAction) {
        keepWatchHomeChoices()
        watchFavorites.add(action, for: store.currentMemberID, phoneArrangement: quickActions)
        watchFavoritesRevision += 1
    }

    func removeWatchFavorite(_ action: QuickAction) {
        keepWatchHomeChoices()
        watchFavorites.remove(action, for: store.currentMemberID, phoneArrangement: quickActions)
        watchFavoritesRevision += 1
    }

    func moveWatchFavorite(_ action: QuickAction, before next: QuickAction?) {
        keepWatchHomeChoices()
        watchFavorites.move(action, before: next, for: store.currentMemberID, phoneArrangement: quickActions)
        watchFavoritesRevision += 1
    }

    /// What the Watch's Home can show, in order.
    var watchHomeChoices: [WatchHomeChoice] {
        _ = watchFavoritesRevision
        _ = quickActionsRevision
        return watchFavorites.homeChoices(
            for: store.currentMemberID, phoneArrangement: quickActions, categories: customCategories, medications: medications
        )
    }

    var addableWatchHomeChoices: [WatchHomeChoice] {
        let chosen = Set(watchHomeChoices)
        let all = [.lastFeed] + QuickAction.all(categories: customCategories, medications: medications).map(WatchHomeChoice.action)
        return all.filter { !chosen.contains($0) }
    }

    func addWatchHomeChoice(_ choice: WatchHomeChoice) {
        setWatchHomeChoices(watchHomeChoices + [choice])
    }

    func removeWatchHomeChoice(_ choice: WatchHomeChoice) {
        setWatchHomeChoices(watchHomeChoices.filter { $0 != choice })
    }

    /// Moves `choice` to just before `next`, or to the end when `next` is `nil`.
    func moveWatchHomeChoice(_ choice: WatchHomeChoice, before next: WatchHomeChoice?) {
        guard choice != next else { return }
        var choices = watchHomeChoices.filter { $0 != choice }
        choices.insert(choice, at: next.flatMap(choices.firstIndex) ?? choices.endIndex)
        setWatchHomeChoices(choices)
    }

    private func setWatchHomeChoices(_ choices: [WatchHomeChoice]) {
        watchFavorites.setHomeChoices(choices, for: store.currentMemberID)
        watchFavoritesRevision += 1
    }

    /// Home starts out matching the favorites. Settings shows them as two lists, so changing one must not change the other.
    private func keepWatchHomeChoices() {
        guard watchFavorites.pickedHomeChoices(for: store.currentMemberID) == nil else { return }
        watchFavorites.setHomeChoices(watchHomeChoices, for: store.currentMemberID)
    }

    /// What this iPhone sends the paired Watch for the selected Family.
    func watchSnapshot(accountID: String?) throws -> WatchSnapshot {
        try WatchSnapshotBuilder(
            channel: Self.watchChannel,
            accountID: accountID,
            quickActions: QuickActionPreferences(defaults: defaults),
            favorites: watchFavorites,
            units: UnitPreferences(defaults: defaults)
        )
        .build(from: store, familyID: familyID)
    }
}

extension EditHistoryError: @retroactive LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .changedSince: String(localized: "A detail in this change was edited again since, so it can't be undone.")
        case .targetInTrash: String(localized: "This Entry is in Trash. Restore it before undoing changes to it.")
        }
    }
}

extension PermissionError: @retroactive LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .parentOnly: String(localized: "Only a Parent can change this.")
        case .notYoursToDelete: String(localized: "You can only delete Entries you logged.")
        case .notYoursToRestore: String(localized: "You can only restore Entries you deleted.")
        case .notYoursToUndo: String(localized: "You can only undo your own changes.")
        case .cannotDemoteFamilyOwner: String(localized: "The Family owner can't be demoted.")
        case .cannotRemoveFamilyOwner: String(localized: "The Family owner can't be removed.")
        }
    }
}
