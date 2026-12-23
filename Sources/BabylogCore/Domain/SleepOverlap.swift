import Foundation

/// Sleeps of one Baby that overlap, directly or through a chain of overlaps, such as two Members each starting one
/// while out of touch. Both stay until a Member corrects or deletes one: nothing here merges, ends, or deletes a Sleep.
public struct SleepOverlapGroup: Hashable, Sendable, Identifiable {
    public let babyID: BabyID
    /// Earliest start first, then by ID, so every device lists them the same way.
    public let entries: [Entry]

    public var id: EntryID { entries[0].id }

    public var entryIDs: [EntryID] { entries.map(\.id) }

    /// Two Sleeps overlap when they share a moment of time. A running Sleep reaches into the future, so two running for
    /// one Baby always overlap. Touching ends and Sleeps of no length overlap nothing.
    public static func overlap(_ a: Entry, _ b: Entry) -> Bool {
        guard a.id != b.id, a.babyID == b.babyID, let first = a.sleepSpan, let second = b.sleepSpan else { return false }
        return max(first.start, second.start) < min(first.end, second.end)
    }

    /// The overlap groups among `entries`. Entries that aren't Sleeps, and deleted ones, take no part.
    public static func groups(in entries: [Entry]) -> [SleepOverlapGroup] {
        let sleeps = entries.filter { $0.sleepSpan != nil }
        return Dictionary(grouping: sleeps, by: \.babyID).flatMap { babyID, sleeps in
            components(of: sleeps).map { SleepOverlapGroup(babyID: babyID, entries: $0) }
        }
        .sorted { ($0.entries[0].startedAt, $0.id.rawValue) < ($1.entries[0].startedAt, $1.id.rawValue) }
    }

    /// Sweeps the Sleeps by start: one joins the current group when it starts before the latest end seen in it.
    private static func components(of sleeps: [Entry]) -> [[Entry]] {
        let sorted = sleeps.sorted { ($0.startedAt, $0.id.rawValue) < ($1.startedAt, $1.id.rawValue) }
        var groups: [[Entry]] = []
        var current: [Entry] = []
        var reach = Date.distantPast
        for sleep in sorted {
            guard let span = sleep.sleepSpan else { continue }
            if !current.isEmpty, span.start < reach {
                current.append(sleep)
                reach = max(reach, span.end)
            } else {
                if current.count > 1 { groups.append(current) }
                current = [sleep]
                reach = span.end
            }
        }
        if current.count > 1 { groups.append(current) }
        return groups
    }
}

extension Entry {
    /// The time a Sleep covers, running ones up to the far future. `nil` for a deleted Sleep, one of no length,
    /// and every other kind.
    fileprivate var sleepSpan: (start: Date, end: Date)? {
        guard deletedAt == nil, case .sleep(let sleep) = payload else { return nil }
        let end = sleep.end ?? .distantFuture
        guard sleep.start < end else { return nil }
        return (sleep.start, end)
    }
}
