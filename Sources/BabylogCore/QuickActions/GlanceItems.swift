import Foundation

/// One row of the At a glance widget on the Home Screen, in the order a parent chose.
public enum GlanceItem: Hashable, Sendable {
    /// The newest Breastfeed or Bottle feed.
    case lastFeed
    /// The Side the next Breastfeed starts on.
    case nextSide
    /// The newest Entry of one Quick action. Measurements and Notes have no row.
    case action(QuickAction)

    public static let defaultItems: [GlanceItem] = [.lastFeed, .action(.diaper), .action(.sleep)]

    public static let builtIn: [GlanceItem] = [
        .lastFeed, .action(.breastfeed), .action(.bottle), .action(.diaper), .action(.sleep), .action(.pumping), .nextSide,
    ]

    public var storageKey: String {
        switch self {
        case .lastFeed: "lastFeed"
        case .nextSide: "nextSide"
        case .action(let action): action.storageKey
        }
    }

    public init?(storageKey: String) {
        switch storageKey {
        case "lastFeed": self = .lastFeed
        case "nextSide": self = .nextSide
        default:
            switch QuickAction(storageKey: storageKey) {
            case nil, .measurement?, .note?: return nil
            case let action?: self = .action(action)
            }
        }
    }

    /// The first `capacity` chosen items, each once, leaving out deleted Custom categories and Archived Medications.
    /// With none chosen, or none left, the defaults.
    public static func shown(_ chosen: [GlanceItem]?, categories: [CustomCategory], medications: [Medication], capacity: Int) -> [GlanceItem] {
        let liveCategories = Set(categories.map(\.id))
        let liveMedications = Set(medications.map(\.id))
        var seen = Set<GlanceItem>()
        let live = (chosen ?? []).filter { item in
            guard seen.insert(item).inserted else { return false }
            switch item {
            case .action(.custom(let id)): return liveCategories.contains(id)
            case .action(.dose(let id)): return liveMedications.contains(id)
            case .action(.measurement), .action(.note): return false
            case .lastFeed, .nextSide, .action: return true
            }
        }
        return Array((live.isEmpty ? defaultItems : live).prefix(capacity))
    }
}

public enum GlanceMark: Hashable, Sendable {
    case moment(Date)
    case span(Date, Date)
}

public struct GlanceWindow: Hashable, Sendable {
    public var start: Date
    public var end: Date

    public init(ending end: Date, hours: Double = 6) {
        self.start = end.addingTimeInterval(-hours * 60 * 60)
        self.end = end
    }

    /// Where `date` falls across the window, from 0 at its start to 1 at its end.
    public func position(_ date: Date) -> Double {
        let length = end.timeIntervalSince(start)
        guard length > 0 else { return 0 }
        return min(max(date.timeIntervalSince(start) / length, 0), 1)
    }

    /// The sleep lane shows intervals. Other lanes mark when each entry began.
    public func mark(_ entry: Entry) -> GlanceMark? {
        let start = entry.startedAt
        if case .sleep(let sleep) = entry.payload {
            let finish = sleep.end ?? end
            guard finish > self.start, start < end else { return nil }
            return .span(max(start, self.start), min(finish, end))
        }
        guard (self.start...end).contains(start) else { return nil }
        return .moment(start)
    }

    /// Only draw wake periods after a recorded wake-up. Overlapping sleeps share the later end.
    public func awakeMarks(_ sleeps: [Entry], lastWake: Date) -> [GlanceMark] {
        var result: [GlanceMark] = []
        var awakeSince: Date? = lastWake <= start ? start : nil
        for entry in sleeps.sorted(by: { $0.startedAt < $1.startedAt }) {
            guard case .sleep(let sleep) = entry.payload, let wake = sleep.end, sleep.start < end else { continue }
            if let awakeSince, awakeSince < sleep.start {
                result.append(.span(awakeSince, sleep.start))
            }
            awakeSince = max(awakeSince ?? start, wake)
        }
        if let awakeSince, awakeSince < end { result.append(.span(awakeSince, end)) }
        return result
    }

    /// Anchor the scale to the displayed window, even when it ends between clock hours.
    public func hours(everyOther: Bool = false) -> [Date] {
        Array(stride(from: start, through: end, by: (everyOther ? 2.0 : 1.0) * 60 * 60))
    }
}
