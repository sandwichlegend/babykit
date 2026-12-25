import Foundation

/// A one-tap button on the Home Screen for a kind of Entry.
public enum QuickAction: Hashable, Sendable {
    case breastfeed
    case bottle
    case diaper
    case pumping
    case sleep
    case measurement
    case note
    case custom(CustomCategoryID)
    case dose(MedicationID)

    public static let builtIn: [QuickAction] = [.breastfeed, .bottle, .diaper, .sleep, .pumping, .measurement, .note]

    /// What a Member who never arranged their Quick actions sees: the two that carry Side buttons first.
    public static let defaultSet: [QuickAction] = [.breastfeed, .pumping, .bottle, .diaper, .sleep, .measurement, .note]

    /// Every built-in kind, then one per Custom category in `categories` and one per Medication in `medications`,
    /// which the caller passes without deleted categories or Archived Medications.
    public static func all(categories: [CustomCategory], medications: [Medication]) -> [QuickAction] {
        builtIn + categories.map { .custom($0.id) } + medications.map { .dose($0.id) }
    }

    public init?(storageKey: String) {
        switch storageKey {
        case "breastfeed": self = .breastfeed
        case "bottle": self = .bottle
        case "diaper": self = .diaper
        case "pumping": self = .pumping
        case "sleep": self = .sleep
        case "measurement": self = .measurement
        case "note": self = .note
        default:
            if storageKey.hasPrefix("custom:") {
                self = .custom(CustomCategoryID(rawValue: String(storageKey.dropFirst("custom:".count))))
            } else if storageKey.hasPrefix("dose:") {
                self = .dose(MedicationID(rawValue: String(storageKey.dropFirst("dose:".count))))
            } else {
                return nil
            }
        }
    }

    public var storageKey: String {
        switch self {
        case .breastfeed: "breastfeed"
        case .bottle: "bottle"
        case .diaper: "diaper"
        case .pumping: "pumping"
        case .sleep: "sleep"
        case .measurement: "measurement"
        case .note: "note"
        case .custom(let id): "custom:\(id.rawValue)"
        case .dose(let id): "dose:\(id.rawValue)"
        }
    }

    public var kind: EntryKind {
        switch self {
        case .breastfeed: .breastfeed
        case .bottle: .bottle
        case .diaper: .diaper
        case .pumping: .pumping
        case .sleep: .sleep
        case .measurement: .measurement
        case .note: .note
        case .custom: .custom
        case .dose: .dose
        }
    }
}

/// Coded as its storage key, the same text a Member's arrangement is saved as.
extension QuickAction: Codable {
    public init(from decoder: any Decoder) throws {
        let key = try decoder.singleValueContainer().decode(String.self)
        guard let action = QuickAction(storageKey: key) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown Quick action \(key)"))
        }
        self = action
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(storageKey)
    }
}

extension EntryPayload {
    /// The Quick action that logs an Entry like this one.
    public var quickAction: QuickAction {
        switch self {
        case .breastfeed: .breastfeed
        case .bottle: .bottle
        case .diaper: .diaper
        case .pumping: .pumping
        case .sleep: .sleep
        case .measurement: .measurement
        case .note: .note
        case .custom(let custom): .custom(custom.categoryID)
        case .dose(let dose): .dose(dose.medicationID)
        }
    }
}

/// The Quick actions a Log widget shows. Each widget keeps its own list, set in Edit Widget.
public enum LogWidgetActions {
    /// What a Log widget shows until a parent chooses: every built-in kind, with Note last.
    public static let defaultSet: [QuickAction] = [.breastfeed, .bottle, .diaper, .sleep, .pumping, .measurement, .note]

    /// Keep the widget usable when the last chosen Custom category or Medication disappears.
    public static func shown(chosen: [QuickAction]?, categories: [CustomCategory], medications: [Medication], capacity: Int) -> [QuickAction] {
        let live = QuickActionArrangement(chosen ?? []).shown(categories: categories, medications: medications)
        return Array((live.isEmpty ? defaultSet : live).prefix(capacity))
    }
}

/// One Member's Quick actions, in their order. Custom categories the Family deleted and Medications it Archived
/// drop out when read against the live ones, so the stored order survives one that comes back.
public struct QuickActionArrangement: Hashable, Sendable {
    public private(set) var actions: [QuickAction]

    public init(_ actions: [QuickAction] = QuickAction.defaultSet) {
        var seen = Set<QuickAction>()
        self.actions = actions.filter { seen.insert($0).inserted }
    }

    /// The actions to show, given the Family's Custom categories that aren't deleted and Medications that aren't Archived.
    public func shown(categories: [CustomCategory], medications: [Medication]) -> [QuickAction] {
        let liveCategories = Set(categories.map(\.id))
        let liveMedications = Set(medications.map(\.id))
        return actions.filter {
            switch $0 {
            case .custom(let id): liveCategories.contains(id)
            case .dose(let id): liveMedications.contains(id)
            case .breastfeed, .bottle, .diaper, .pumping, .sleep, .measurement, .note: true
            }
        }
    }

    /// The actions a Member could still add: every built-in kind, live Custom category, and live Medication not shown yet.
    public func addable(categories: [CustomCategory], medications: [Medication]) -> [QuickAction] {
        QuickAction.all(categories: categories, medications: medications).filter { !actions.contains($0) }
    }

    public mutating func add(_ action: QuickAction) {
        guard !actions.contains(action) else { return }
        actions.append(action)
    }

    public mutating func remove(_ action: QuickAction) {
        actions.removeAll { $0 == action }
    }

    /// Moves `action` to just before `next`, or to the end when `next` is `nil`.
    public mutating func move(_ action: QuickAction, before next: QuickAction?) {
        guard actions.contains(action), action != next else { return }
        actions.removeAll { $0 == action }
        let index = next.flatMap { actions.firstIndex(of: $0) } ?? actions.endIndex
        actions.insert(action, at: index)
    }
}

/// One row of Quick actions on the Home Screen. A wide one spans the row; narrow ones pair up in order.
public enum QuickActionRow: Hashable, Sendable {
    case wide(QuickAction)
    /// A narrow Quick action and the one beside it, or `nil` when the next one is wide or there is none.
    case narrow(QuickAction, QuickAction?)

    /// Lays `actions` out in order, two narrow ones to a row and each wide one on a row of its own.
    public static func rows(_ actions: [QuickAction], isWide: (QuickAction) -> Bool) -> [QuickActionRow] {
        var rows: [QuickActionRow] = []
        var waiting: QuickAction?
        for action in actions {
            if isWide(action) {
                if let left = waiting { rows.append(.narrow(left, nil)) }
                waiting = nil
                rows.append(.wide(action))
            } else if let left = waiting {
                rows.append(.narrow(left, action))
                waiting = nil
            } else {
                waiting = action
            }
        }
        if let left = waiting { rows.append(.narrow(left, nil)) }
        return rows
    }
}

/// Each Member's Quick action arrangement, Logging style, Haptics switch, and whether a started timer opens its editor, on this device. Never synced.
public struct QuickActionPreferences: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public func arrangement(for member: MemberID) -> QuickActionArrangement {
        guard let stored = defaults.stringArray(forKey: key(member)) else { return QuickActionArrangement() }
        return QuickActionArrangement(stored.compactMap(QuickAction.init(storageKey:)))
    }

    public func setArrangement(_ arrangement: QuickActionArrangement, for member: MemberID) {
        defaults.set(arrangement.actions.map(\.storageKey), forKey: key(member))
    }

    /// Moments stay stored for a Custom category the Family deleted, so its style survives the category
    /// coming back through sync. ``LoggingStyle/Kind/all(categories:)`` leaves it out meanwhile.
    public func loggingStyle(for member: MemberID) -> LoggingStyle {
        let moments = defaults.stringArray(forKey: momentsKey(member)) ?? []
        return LoggingStyle(
            moments: Set(moments.compactMap(QuickAction.init(storageKey:)).compactMap(LoggingStyle.Kind.init(stored:)))
        )
    }

    public func setLoggingStyle(_ style: LoggingStyle, for member: MemberID) {
        defaults.set(style.moments.map(\.quickAction.storageKey).sorted(), forKey: momentsKey(member))
    }

    /// Whether the app plays haptics for this Member. On until they turn it off.
    public func haptics(for member: MemberID) -> Bool {
        defaults.object(forKey: hapticsKey(member)) as? Bool ?? true
    }

    public func setHaptics(_ on: Bool, for member: MemberID) {
        defaults.set(on, forKey: hapticsKey(member))
    }

    /// Whether starting a timer from a Quick action also opens its editor for this Member. On until they turn it off.
    public func opensEditorOnTimerStart(for member: MemberID) -> Bool {
        defaults.object(forKey: opensEditorOnTimerStartKey(member)) as? Bool ?? true
    }

    public func setOpensEditorOnTimerStart(_ on: Bool, for member: MemberID) {
        defaults.set(on, forKey: opensEditorOnTimerStartKey(member))
    }

    public func copy(from source: MemberID, to destination: MemberID) {
        guard source != destination else { return }
        for makeKey in [key, momentsKey, hapticsKey, opensEditorOnTimerStartKey] {
            let destinationKey = makeKey(destination)
            guard defaults.object(forKey: destinationKey) == nil, let value = defaults.object(forKey: makeKey(source)) else { continue }
            defaults.set(value, forKey: destinationKey)
        }
    }

    private func key(_ member: MemberID) -> String {
        "quickActions.\(member.rawValue)"
    }

    private func momentsKey(_ member: MemberID) -> String {
        "loggingStyle.\(member.rawValue).moments"
    }

    private func hapticsKey(_ member: MemberID) -> String {
        "haptics.\(member.rawValue)"
    }

    private func opensEditorOnTimerStartKey(_ member: MemberID) -> String {
        "opensEditorOnTimerStart.\(member.rawValue)"
    }
}

/// One Member's Logging style: for each kind that can be a Moment, whether a Quick action's long-press
/// starts a timer or logs a Moment.
public struct LoggingStyle: Hashable, Sendable {
    public enum Timing: Hashable, Sendable, CaseIterable {
        case timer
        case moment
    }

    /// A kind that can be logged as a Moment.
    public enum Kind: Hashable, Sendable {
        case breastfeed
        case pumping
        case custom(CustomCategoryID)

        /// The Logging style kind behind `action`, or `nil` when that kind can't be a Moment
        /// or its Custom category is deleted or a Moment category.
        public init?(_ action: QuickAction, categories: [CustomCategory]) {
            guard let kind = Kind(stored: action) else { return nil }
            if case .custom(let id) = kind,
               !categories.contains(where: { $0.id == id && $0.mode == .timed && $0.deletedAt == nil }) {
                return nil
            }
            self = kind
        }

        /// Every kind a Member can set a Logging style for, given the Family's live Custom categories.
        public static func all(categories: [CustomCategory]) -> [Kind] {
            let actions: [QuickAction] = [.breastfeed, .pumping] + categories.map { .custom($0.id) }
            return actions.compactMap { Kind($0, categories: categories) }
        }

        init?(stored action: QuickAction) {
            switch action {
            case .breastfeed: self = .breastfeed
            case .pumping: self = .pumping
            case .custom(let id): self = .custom(id)
            case .bottle, .diaper, .sleep, .measurement, .note, .dose: return nil
            }
        }

        public var quickAction: QuickAction {
            switch self {
            case .breastfeed: .breastfeed
            case .pumping: .pumping
            case .custom(let id): .custom(id)
            }
        }
    }

    private(set) var moments: Set<Kind>

    public init(moments: Set<Kind> = []) {
        self.moments = moments
    }

    public subscript(kind: Kind) -> Timing {
        get { moments.contains(kind) ? .moment : .timer }
        set {
            switch newValue {
            case .timer: moments.remove(kind)
            case .moment: moments.insert(kind)
            }
        }
    }
}
