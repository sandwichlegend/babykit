import BabylogCore
import Foundation

/// One Entry of the last seven days, cut down to what the Watch's timeline draws, because a week of
/// ``WatchRecentEntry`` wouldn't fit in what the iPhone can send at once.
public struct WatchHistoryEntry: Codable, Equatable, Sendable, Identifiable {
    public var entryID: EntryID
    public var babyID: BabyID
    public var action: QuickAction
    public var startedAt: Date
    /// `nil` for something that happened at one time, and while a timer runs.
    public var endedAt: Date?
    /// Time the session ran, when breaks make that shorter than start to end.
    public var elapsed: TimeInterval?
    /// What was logged, without its length: "Left", "4 fl oz", "Wet".
    public var detail: String

    public var id: EntryID { entryID }

    static let detailLimit = 40

    init(
        entryID: EntryID, babyID: BabyID, payload: EntryPayload, notes: String, categoryName: String?,
        medication: (name: String, unit: MedicationUnit)?, units: UnitSystem
    ) {
        self.entryID = entryID
        self.babyID = babyID
        action = payload.quickAction
        startedAt = payload.startedAt ?? .distantPast
        endedAt = payload.endedAt.flatMap { [startedAt] in $0 > startedAt ? $0 : nil }
        if let endedAt, let finished = TimerReading.ended(payload)?.finished, finished < endedAt.timeIntervalSince(startedAt) - 1 {
            elapsed = finished
        }
        detail = String(WatchText.detail(of: payload, notes: notes, categoryName: categoryName, medication: medication, units: units).prefix(Self.detailLimit))
    }

    /// Stands in for the week an older iPhone app doesn't send.
    init(_ recent: WatchRecentEntry) {
        entryID = recent.entryID
        babyID = recent.babyID
        action = recent.quickAction
        startedAt = recent.startedAt
        endedAt = recent.endedAt.flatMap { $0 > recent.startedAt ? $0 : nil }
        detail = recent.summary
    }
}

/// An Entry's part of one day. One that crosses midnight has a mark on both days.
public struct WatchTimelineMark: Equatable, Sendable, Identifiable {
    public var entryID: EntryID
    public var action: QuickAction
    /// Hours on that day's clock, 0 to 24, so a day that changes the clocks still lines up with the others.
    public var start: Double
    /// `nil` for something that happened at one time.
    public var end: Double?
    /// When the Entry itself started, which may be the day before.
    public var startedAt: Date
    public var detail: String
    public var isRunning: Bool

    public var id: EntryID { entryID }
}

public struct WatchTimelineDay: Equatable, Sendable, Identifiable {
    public var start: Date
    /// Oldest first.
    public var marks: [WatchTimelineMark]

    public var id: Date { start }
}

extension WatchResolvedState {
    /// Today and the days before it, newest first, as many as the iPhone sends.
    public static let timelineDays = 7

    /// What was logged for the Baby on each of the last seven days, today first. A running timer reaches up to `now`.
    public func timeline(for babyID: BabyID, now: Date, calendar: Calendar = .current) -> [WatchTimelineDay] {
        let today = calendar.startOfDay(for: now)
        let starts = (0..<Self.timelineDays).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        var days = starts.map { WatchTimelineDay(start: $0, marks: []) }
        guard let family else { return days }
        let timers = Dictionary(family.activeTimers.map { ($0.entryID, $0) }, uniquingKeysWith: { first, _ in first })
        let entries = (family.history ?? family.recentEntries.map(WatchHistoryEntry.init)).filter { $0.babyID == babyID && $0.startedAt <= now }
        for entry in entries.sorted(by: { ($0.startedAt, $0.entryID.rawValue) < ($1.startedAt, $1.entryID.rawValue) }) {
            let timer = timers[entry.entryID]
            let end = timer != nil ? max(entry.startedAt, now) : entry.endedAt
            let length = timer?.elapsed(at: now) ?? entry.elapsed ?? end.map { $0.timeIntervalSince(entry.startedAt) }
            let detail = [entry.detail, length.map(WatchCompactElapsed.text(for:)) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            for index in days.indices {
                let start = days[index].start
                let next = index == 0 ? calendar.date(byAdding: .day, value: 1, to: today) ?? .distantFuture : days[index - 1].start
                // One that ends exactly at midnight leaves nothing to draw on the day after.
                guard entry.startedAt < next, entry.startedAt >= start || (end ?? entry.startedAt) > start else { continue }
                let from = entry.startedAt < start ? 0 : calendar.clockHours(entry.startedAt)
                let to = end.map { $0 >= next ? 24 : max(from, calendar.clockHours($0)) }
                days[index].marks.append(
                    WatchTimelineMark(
                        entryID: entry.entryID, action: entry.action, start: from, end: to, startedAt: entry.startedAt,
                        detail: detail, isRunning: timer != nil
                    )
                )
            }
        }
        for index in days.indices {
            days[index].marks.sort { ($0.start, $0.startedAt) < ($1.start, $1.startedAt) }
        }
        return days
    }
}

extension Calendar {
    /// The time of day as hours on the clock: 13.5 at half past one.
    public func clockHours(_ date: Date) -> Double {
        let parts = dateComponents([.hour, .minute, .second], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60 + Double(parts.second ?? 0) / 3600
    }
}
