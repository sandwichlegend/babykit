import Foundation

/// A running or recently stopped Timed entry as the Timer bar shows it.
public struct RunningTimer: Hashable, Sendable, Identifiable {
    public let entry: Entry
    public let reading: TimerReading
    /// The Baby to name beside the timer. `nil` in a Family with one Baby, where the name tells the Member nothing.
    public let baby: Baby?
    /// The Custom category of a timed Custom entry, deleted or not. `nil` for every other kind.
    public let customCategory: CustomCategory?

    /// `nil` unless the Entry is a Timed entry that still runs.
    public init?(_ entry: Entry, baby: Baby? = nil, customCategory: CustomCategory? = nil) {
        guard let reading = TimerReading(entry.payload) else { return nil }
        self.entry = entry
        self.reading = reading
        self.baby = baby
        self.customCategory = customCategory
    }

    /// `nil` unless the Entry is a stopped Breastfeed or Pumping session.
    public init?(stopped entry: Entry, baby: Baby? = nil) {
        guard let kind = entry.payload.timerKind, kind.keepsStoppedControls,
              let reading = TimerReading.ended(entry.payload)
        else { return nil }
        self.entry = entry
        self.reading = reading
        self.baby = baby
        self.customCategory = nil
    }

    public var id: EntryID { entry.id }

    /// Whether this timer sits above `other` on the Timer bar: a timer that is counting comes before a stopped one,
    /// then the one started most recently. Equal starts fall back to the ID, so two timers never swap places.
    public func stacksAbove(_ other: RunningTimer) -> Bool {
        if reading.isEnded != other.reading.isEnded { return other.reading.isEnded }
        if entry.startedAt != other.entry.startedAt { return entry.startedAt > other.entry.startedAt }
        return entry.id.rawValue < other.entry.id.rawValue
    }
}

extension BabyLog {
    /// The Family's running Timed entries and recently stopped Breastfeed/Pumping controls, top first.
    public func timerBar(in familyID: FamilyID) throws -> [RunningTimer] {
        let running = try runningEntries(in: familyID)
        let shelf = currentStoppedTimers
        let babies = try values(of: Baby.self, in: familyID)
        let babySet = Set(babies.map(\.id))
        let runningKeys = Set(running.compactMap { entry in
            entry.payload.timerKind.map { TimerSlot(babyID: entry.babyID, kind: $0) }
        })
        let stopped: [Entry] = shelf.items.compactMap { item in
            guard babySet.contains(item.babyID),
                  !runningKeys.contains(TimerSlot(babyID: item.babyID, kind: item.kind)),
                  let entry = try? self.entry(item.entryID),
                  entry.deletedAt == nil,
                  !entry.payload.isRunning,
                  entry.payload.timerKind == item.kind,
                  item.expiresAt > now
            else { return nil }
            return entry
        }
        guard !running.isEmpty || !stopped.isEmpty else { return [] }
        let named = babies.count > 1 ? Dictionary(babies.map { ($0.id, $0) }) { $1 } : [:]
        var categories: [CustomCategoryID: CustomCategory] = [:]
        if running.contains(where: { $0.kind == .custom }) {
            categories = Dictionary(try values(of: CustomCategory.self, in: familyID).map { ($0.id, $0) }) { $1 }
        }
        let activeItems = running.compactMap { entry -> RunningTimer? in
            let category: CustomCategory? = if case .custom(let custom) = entry.payload { categories[custom.categoryID] } else { nil }
            return RunningTimer(entry, baby: named[entry.babyID], customCategory: category)
        }
        let stoppedItems = stopped.compactMap { RunningTimer(stopped: $0, baby: named[$0.babyID]) }
        return (activeItems + stoppedItems).sorted { $0.stacksAbove($1) }
    }
}

private struct TimerSlot: Hashable {
    let babyID: BabyID
    let kind: TimerKind
}
