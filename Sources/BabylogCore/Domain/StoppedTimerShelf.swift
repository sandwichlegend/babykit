import Foundation

extension TimerKind {
    public var keepsStoppedControls: Bool {
        switch self {
        case .side, .pumping: true
        case .sleep, .custom: false
        }
    }
}

/// Per-device record of Breastfeed and Pumping timers that paused recently, and any stopped cards dismissed on this
/// device. Kept out of iCloud so dismissing a stopped card only clears this device's Timer bar and Lock Screen.
public struct StoppedTimerShelf: Codable, Hashable, Sendable {
    public static let window: Duration = LiveActivityPlan.dismissalDelay
    public static let storageKey = "stoppedTimerShelf"

    public struct Item: Codable, Hashable, Sendable {
        public var entryID: EntryID
        public var babyID: BabyID
        public var kind: TimerKind
        public var pausedAt: Date

        public init(entryID: EntryID, babyID: BabyID, kind: TimerKind, pausedAt: Date) {
            self.entryID = entryID
            self.babyID = babyID
            self.kind = kind
            self.pausedAt = pausedAt
        }

        public var expiresAt: Date {
            pausedAt.addingTimeInterval(StoppedTimerShelf.window.timeInterval)
        }
    }

    public var items: [Item]
    public var dismissed: [EntryID: Date]

    public init(items: [Item] = [], dismissed: [EntryID: Date] = [:]) {
        self.items = items
        self.dismissed = dismissed
    }

    public mutating func recordPaused(entryID: EntryID, babyID: BabyID, kind: TimerKind, at pausedAt: Date) {
        guard kind.keepsStoppedControls else { return }
        items.removeAll { $0.entryID == entryID || ($0.babyID == babyID && $0.kind == kind) }
        if dismissed[entryID] == pausedAt { return }
        dismissed.removeValue(forKey: entryID)
        items.append(Item(entryID: entryID, babyID: babyID, kind: kind, pausedAt: pausedAt))
    }

    public mutating func clearSameKind(babyID: BabyID, kind: TimerKind) {
        guard kind.keepsStoppedControls else { return }
        items.removeAll { $0.babyID == babyID && $0.kind == kind }
    }

    public mutating func remove(entryID: EntryID) {
        items.removeAll { $0.entryID == entryID }
        dismissed.removeValue(forKey: entryID)
    }

    public mutating func dismiss(entryID: EntryID, pausedAt: Date) {
        items.removeAll { $0.entryID == entryID }
        dismissed[entryID] = pausedAt
    }

    @discardableResult
    public mutating func prune(at now: Date) -> Bool {
        let before = self
        let window = Self.window.timeInterval
        items.removeAll { now >= $0.expiresAt }
        dismissed = dismissed.filter { now < $0.value.addingTimeInterval(window) }
        return self != before
    }

    public static func load(from defaults: UserDefaults, now: Date) -> StoppedTimerShelf {
        guard let data = defaults.data(forKey: storageKey),
              var shelf = try? PropertyListDecoder().decode(StoppedTimerShelf.self, from: data)
        else { return StoppedTimerShelf() }
        if shelf.prune(at: now) { shelf.save(to: defaults) }
        return shelf
    }

    public func save(to defaults: UserDefaults) {
        if items.isEmpty && dismissed.isEmpty {
            defaults.removeObject(forKey: Self.storageKey)
        } else if let data = try? PropertyListEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
