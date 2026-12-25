import BabylogCore
import Foundation

/// The recent care a Member checks on the wrist and asks Siri about.
public enum WatchCareQueryTopic: String, Codable, Hashable, Sendable, CaseIterable {
    /// A Breastfeed or Bottle feed.
    case feed
    case sleep
    case diaper

    func matches(_ kind: EntryKind) -> Bool {
        switch self {
        case .feed: kind == .breastfeed || kind == .bottle
        case .sleep: kind == .sleep
        case .diaper: kind == .diaper
        }
    }
}

extension WatchResolvedState {
    /// The Baby's newest Entry for `topic`, running or not, the Watch's own saves included.
    /// For Sleep, a running Sleep wins, otherwise the one that ended last.
    public func latest(_ topic: WatchCareQueryTopic, for babyID: BabyID) -> WatchRecentEntry? {
        let matching = recentEntries(for: babyID).filter { topic.matches($0.kind) }
        if topic == .sleep {
            return matching.max {
                ($0.isRunning ? 1 : 0, $0.endedAt ?? $0.startedAt, $0.startedAt, $0.entryID.rawValue)
                    < ($1.isRunning ? 1 : 0, $1.endedAt ?? $1.startedAt, $1.startedAt, $1.entryID.rawValue)
            }
        }
        return matching.max {
            ($0.startedAt, $0.entryID.rawValue) < ($1.startedAt, $1.entryID.rawValue)
        }
    }
}

/// Where tapping a widget goes. A timer is named by its Entry, so a timer that ended can't send the tap to a newer one.
public enum WatchWidgetTapTarget: Equatable, Sendable {
    case app
    case timerControls(EntryID)
    case timerList
    /// The editor for a kind, or its timer when one runs by the time the app opens. Opening it never saves.
    case editor(QuickAction)
}

/// The watch face complication.
public struct WatchComplicationState: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case needsSetup
        /// The Family has no Baby yet, or the Member hasn't picked one.
        case noBaby
        /// The top timer, and how many run or are paused for the Baby in all.
        case timer(WatchTimerSummary, runningCount: Int)
        /// No timer runs. The view counts up from the Feed's start.
        case lastFeed(WatchRecentEntry)
        case noFeedYet
    }

    public var content: Content
    public var babyName: String?
    public var isStale: Bool
    public var lastUpdated: Date?
    public var tapTarget: WatchWidgetTapTarget
}

public enum WatchComplicationModel {
    public static func build(from resolved: WatchResolvedState, now: Date) -> WatchComplicationState {
        guard resolved.setup != .needsPhoneSetup else {
            return WatchComplicationState(content: .needsSetup, isStale: false, lastUpdated: resolved.lastUpdated, tapTarget: .app)
        }
        guard resolved.setup == .ready, let baby = resolved.selectedBaby else {
            return WatchComplicationState(content: .noBaby, isStale: resolved.isStale, lastUpdated: resolved.lastUpdated, tapTarget: .app)
        }
        let running = resolved.activeTimers(for: baby.id)
        if let newest = running.first {
            return WatchComplicationState(
                content: .timer(newest, runningCount: running.count),
                babyName: baby.name,
                isStale: resolved.isStale,
                lastUpdated: resolved.lastUpdated,
                tapTarget: running.count > 1 ? .timerList : .timerControls(newest.entryID)
            )
        }
        let content: WatchComplicationState.Content = resolved.latest(.feed, for: baby.id).map { .lastFeed($0) } ?? .noFeedYet
        return WatchComplicationState(content: content, babyName: baby.name, isStale: resolved.isStale, lastUpdated: resolved.lastUpdated, tapTarget: .app)
    }
}

/// The Smart Stack widget: the latest Feed, Sleep, and Diaper change.
public struct WatchSmartStackState: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public var topic: WatchCareQueryTopic
        /// `nil` when the Watch knows of none.
        public var entry: WatchRecentEntry?

        public var isRunning: Bool { entry?.isRunning ?? false }
    }

    public enum Content: Equatable, Sendable {
        case needsSetup
        case noBaby
        /// Feed, Sleep, and Diaper change, in that order.
        case care([Row])
    }

    public var content: Content
    public var babyName: String?
    public var isStale: Bool
    public var lastUpdated: Date?

    /// Whether every row is empty, which reads as "nothing logged yet" only while the data isn't stale.
    public var isEmpty: Bool {
        if case .care(let rows) = content { rows.allSatisfy { $0.entry == nil } } else { false }
    }
}

public enum WatchSmartStackModel {
    public static func build(from resolved: WatchResolvedState, now: Date) -> WatchSmartStackState {
        guard resolved.setup != .needsPhoneSetup else {
            return WatchSmartStackState(content: .needsSetup, isStale: false, lastUpdated: resolved.lastUpdated)
        }
        guard resolved.setup == .ready, let baby = resolved.selectedBaby else {
            return WatchSmartStackState(content: .noBaby, isStale: resolved.isStale, lastUpdated: resolved.lastUpdated)
        }
        let rows = WatchCareQueryTopic.allCases.map { WatchSmartStackState.Row(topic: $0, entry: resolved.latest($0, for: baby.id)) }
        return WatchSmartStackState(content: .care(rows), babyName: baby.name, isStale: resolved.isStale, lastUpdated: resolved.lastUpdated)
    }
}
