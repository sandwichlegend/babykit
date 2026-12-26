import BabylogCore
import Foundation

/// Whether a Member's Watch favorites follow their iPhone Quick actions or a list of their own.
public enum WatchFavoritesOrderMode: Codable, Equatable, Sendable {
    case followingPhone
    /// Stored unfiltered, so a Custom category or Medication that comes back takes its old slot again.
    case custom([QuickAction])
}

/// One thing a Member can put on the Watch's Home.
public enum WatchHomeChoice: Codable, Hashable, Sendable {
    /// The newest Breastfeed or Bottle feed.
    case lastFeed
    case action(QuickAction)

    public var storageKey: String {
        switch self {
        case .lastFeed: "lastFeed"
        case .action(let action): action.storageKey
        }
    }

    public init?(storageKey: String) {
        if storageKey == "lastFeed" {
            self = .lastFeed
        } else if let action = QuickAction(storageKey: storageKey) {
            self = .action(action)
        } else {
            return nil
        }
    }

    public var actions: [QuickAction] {
        switch self {
        case .lastFeed: [.breastfeed, .bottle]
        case .action(let action): [action]
        }
    }

    /// Home before the Member picks anything: their favorites, with Last feed standing in for Breastfeed and Bottle feed.
    public static func defaults(for favorites: [QuickAction]) -> [WatchHomeChoice] {
        guard favorites.contains(.breastfeed), favorites.contains(.bottle) else { return favorites.map(WatchHomeChoice.action) }
        var seen = Set<WatchHomeChoice>()
        return favorites.map { $0 == .breastfeed || $0 == .bottle ? .lastFeed : .action($0) }.filter { seen.insert($0).inserted }
    }
}

/// One Watch favorite as the Watch shows it.
public struct WatchFavoriteItem: Codable, Equatable, Sendable, Identifiable {
    public var action: QuickAction
    /// The amount the editor starts from, such as "2.5 mL".
    public var previewDetail: String?

    public var id: QuickAction { action }

    public init(action: QuickAction, baby: WatchBaby?, medicationUnit: MedicationUnit?, unitSystem: UnitSystem) {
        self.action = action
        switch action {
        case .dose(let id):
            previewDetail =
                if let amount = baby?.defaultDoses[id], let medicationUnit { WatchText.dose(amount, medicationUnit) } else { nil }
        case .bottle:
            previewDetail = baby.flatMap { baby in
                baby.latestBottleAmountML.map { WatchText.bottle(milliliters: $0, contents: baby.latestBottleContents, units: unitSystem) }
            }
        case .breastfeed, .diaper, .pumping, .sleep, .custom, .measurement, .note:
            previewDetail = nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case action, previewDetail, configuredTapBehavior, effectiveTapBehavior, requiresInput
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        action = try container.decode(QuickAction.self, forKey: .action)
        previewDetail = try container.decodeIfPresent(String.self, forKey: .previewDetail)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(action, forKey: .action)
        try container.encodeIfPresent(previewDetail, forKey: .previewDetail)
        // A Watch app that hasn't updated yet can't read a favorite without these.
        try container.encode("openEditor", forKey: .configuredTapBehavior)
        try container.encode("openEditor", forKey: .effectiveTapBehavior)
        try container.encode(false, forKey: .requiresInput)
    }
}

/// Each Member's Watch favorites on the paired iPhone: their order, and what Home shows. Never synced, and never
/// written to the Member's iPhone Quick actions.
public struct WatchFavoritesPreferences: @unchecked Sendable {
    public static let homeSummarySlotCount = 4
    public static let homeSummaryRecencyWindow: TimeInterval = 24 * 60 * 60

    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public func orderMode(for member: MemberID) -> WatchFavoritesOrderMode {
        guard let stored = defaults.stringArray(forKey: orderKey(member)) else { return .followingPhone }
        return .custom(stored.compactMap(QuickAction.init(storageKey:)))
    }

    /// The favorites in order, unfiltered.
    public func favoriteActions(for member: MemberID, phoneArrangement: QuickActionArrangement) -> [QuickAction] {
        switch orderMode(for: member) {
        case .followingPhone: phoneArrangement.actions
        case .custom(let actions): actions
        }
    }

    public func add(_ action: QuickAction, for member: MemberID, phoneArrangement: QuickActionArrangement) {
        customize(member, phoneArrangement) { $0.add(action) }
    }

    public func remove(_ action: QuickAction, for member: MemberID, phoneArrangement: QuickActionArrangement) {
        customize(member, phoneArrangement) { $0.remove(action) }
    }

    /// Moves `action` to just before `next`, or to the end when `next` is `nil`.
    public func move(_ action: QuickAction, before next: QuickAction?, for member: MemberID, phoneArrangement: QuickActionArrangement) {
        customize(member, phoneArrangement) { $0.move(action, before: next) }
    }

    /// The favorites the Watch shows: Custom categories that aren't deleted and Medications that aren't Archived,
    /// in order, each with its amount worked out for `baby`.
    public func effectiveFavorites(
        for member: MemberID,
        phoneArrangement: QuickActionArrangement,
        categories: [CustomCategory],
        medications: [Medication],
        baby: WatchBaby? = nil,
        unitSystem: UnitSystem
    ) -> [WatchFavoriteItem] {
        let live = categories.filter { $0.deletedAt == nil }
        let current = medications.filter { !$0.isArchived }
        let units = Dictionary(current.map { ($0.id, $0.unit) }, uniquingKeysWith: { $1 })
        return QuickActionArrangement(favoriteActions(for: member, phoneArrangement: phoneArrangement))
            .shown(categories: live, medications: current)
            .map { action in
                let unit: MedicationUnit? = if case .dose(let id) = action { units[id] } else { nil }
                return WatchFavoriteItem(
                    action: action,
                    baby: baby,
                    medicationUnit: unit,
                    unitSystem: unitSystem
                )
            }
    }

    /// What the Member picked for Home, unfiltered. `nil` until they change it.
    public func pickedHomeChoices(for member: MemberID) -> [WatchHomeChoice]? {
        defaults.stringArray(forKey: homeSummaryKey(member))?.compactMap(WatchHomeChoice.init(storageKey:))
    }

    public func setHomeChoices(_ choices: [WatchHomeChoice], for member: MemberID) {
        defaults.set(choices.map(\.storageKey), forKey: homeSummaryKey(member))
    }

    public func copy(from source: MemberID, to destination: MemberID) {
        guard source != destination else { return }
        for makeKey in [orderKey, homeSummaryKey] {
            let destinationKey = makeKey(destination)
            guard defaults.object(forKey: destinationKey) == nil, let value = defaults.object(forKey: makeKey(source)) else { continue }
            defaults.set(value, forKey: destinationKey)
        }
    }

    /// What Home can show, in order, without deleted Custom categories and Archived Medications. Never empty, so Home
    /// isn't blank once the last one picked is gone.
    public func homeChoices(
        for member: MemberID,
        phoneArrangement: QuickActionArrangement,
        categories: [CustomCategory],
        medications: [Medication]
    ) -> [WatchHomeChoice] {
        let available = Set(QuickAction.all(categories: categories.filter { $0.deletedAt == nil }, medications: medications.filter { !$0.isArchived }))
        let choices = pickedHomeChoices(for: member) ?? WatchHomeChoice.defaults(for: favoriteActions(for: member, phoneArrangement: phoneArrangement))
        let live = choices.filter { $0 == .lastFeed || available.isSuperset(of: $0.actions) }
        return live.isEmpty ? [.lastFeed, .action(.diaper), .action(.sleep)] : live
    }

    private func customize(_ member: MemberID, _ phoneArrangement: QuickActionArrangement, _ change: (inout QuickActionArrangement) -> Void) {
        var arrangement = QuickActionArrangement(favoriteActions(for: member, phoneArrangement: phoneArrangement))
        change(&arrangement)
        defaults.set(arrangement.actions.map(\.storageKey), forKey: orderKey(member))
    }

    private func orderKey(_ member: MemberID) -> String {
        "watchFavorites.\(member.rawValue).order"
    }

    private func homeSummaryKey(_ member: MemberID) -> String {
        "watchFavorites.\(member.rawValue).homeSummary"
    }

}
