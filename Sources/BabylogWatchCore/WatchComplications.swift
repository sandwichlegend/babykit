import BabylogCore
import Foundation

/// What a complication counts for one kind of care, for the selected Baby.
public enum WatchCareReading: Equatable, Sendable {
    /// A timer of the kind runs or is paused. The view shows its elapsed time.
    case timer(WatchTimerSummary)
    /// Time since the newest Entry of the kind started.
    case since(Date, WatchRecentEntry)
    /// No Sleep runs: time awake since the newest Sleep ended.
    case awake(since: Date, WatchRecentEntry)
    /// The Watch knows of none.
    case none

    public var timer: WatchTimerSummary? {
        if case .timer(let timer) = self { timer } else { nil }
    }
}

/// One item chosen for the Watch Home Screen.
public struct WatchHomeSummaryItem: Equatable, Sendable, Identifiable {
    public var choice: WatchHomeChoice
    /// The kind it shows. For Last feed, whichever was newest.
    public var action: QuickAction
    public var reading: WatchCareReading

    public var id: WatchHomeChoice { choice }
    public var isFeed: Bool { choice == .lastFeed }
    public var actions: [QuickAction] { choice.actions }
}

extension WatchResolvedState {
    /// Up to `limit` items, the first one for the big number: running timers, then what was logged within `recencyWindow`,
    /// then older ones, each in the Member's order. Kinds never logged
    /// show only when none was.
    public func homeSummaryItems(
        for babyID: BabyID,
        now: Date,
        limit: Int = WatchFavoritesPreferences.homeSummarySlotCount,
        recencyWindow: TimeInterval = WatchFavoritesPreferences.homeSummaryRecencyWindow
    ) -> [WatchHomeSummaryItem] {
        guard limit > 0, let family else { return [] }
        let picked = family.effectiveHomeChoices
        // A timer always shows, even of a kind the Member didn't pick. Overlapping Sleeps share one place.
        var covered = Set(picked.flatMap(\.actions))
        let unpicked = activeTimers(for: babyID).map(\.quickAction).filter { covered.insert($0).inserted }
        var timers: [WatchHomeSummaryItem] = []
        var recent: [WatchHomeSummaryItem] = []
        var older: [WatchHomeSummaryItem] = []
        var empty: [WatchHomeSummaryItem] = []
        for choice in picked + unpicked.map(WatchHomeChoice.action) {
            let item = homeSummaryItem(choice, babyID: babyID)
            switch item.reading {
            case .timer: timers.append(item)
            case .since(let date, _), .awake(let date, _):
                if now.timeIntervalSince(date) <= recencyWindow { recent.append(item) } else { older.append(item) }
            case .none: empty.append(item)
            }
        }
        let logged = timers + recent + older
        return Array((logged.isEmpty ? empty : logged).prefix(limit))
    }

    private func homeSummaryItem(_ choice: WatchHomeChoice, babyID: BabyID) -> WatchHomeSummaryItem {
        switch choice {
        case .action(let action):
            return WatchHomeSummaryItem(choice: choice, action: action, reading: careReading(for: action, babyID: babyID))
        case .lastFeed:
            let reading = careReading(.feed, for: babyID)
            let newest: QuickAction =
                switch reading {
                case .timer(let timer): timer.quickAction
                case .since(_, let entry), .awake(_, let entry): entry.quickAction
                case .none: .breastfeed
                }
            return WatchHomeSummaryItem(choice: choice, action: newest, reading: reading)
        }
    }

    /// The Baby's timer of `topic`, else the time since its newest such Entry. A Sleep counts from its end.
    public func careReading(_ topic: WatchCareQueryTopic, for babyID: BabyID) -> WatchCareReading {
        careReading(topic.kinds, for: babyID)
    }

    /// The Baby's timer or newest Entry for one specific `QuickAction` (matching Medication and Custom category IDs).
    public func careReading(for action: QuickAction, babyID: BabyID) -> WatchCareReading {
        if let timer = activeTimers(for: babyID).first(where: { $0.matches(action) }) {
            return .timer(timer)
        }
        let newest = recentEntries(for: babyID).filter { $0.matches(action) }.max {
            ($0.startedAt, $0.entryID.rawValue) < ($1.startedAt, $1.entryID.rawValue)
        }
        guard let entry = newest else { return .none }
        if entry.kind == .sleep, !entry.isRunning, let end = entry.endedAt { return .awake(since: end, entry) }
        return .since(entry.startedAt, entry)
    }
}

extension WatchTimerSummary {
    public var quickAction: QuickAction {
        switch kind {
        case .breastfeed: .breastfeed
        case .pumping: .pumping
        case .custom: customCategoryID.map(QuickAction.custom) ?? .sleep
        case .sleep, .bottle, .diaper, .measurement, .note, .dose: .sleep
        }
    }

    fileprivate func matches(_ action: QuickAction) -> Bool {
        switch action {
        case .custom(let id): kind == .custom && customCategoryID == id
        case .breastfeed: kind == .breastfeed
        case .pumping: kind == .pumping
        case .sleep: kind == .sleep
        case .bottle, .diaper, .measurement, .note, .dose: false
        }
    }
}

private extension WatchRecentEntry {
    func matches(_ action: QuickAction) -> Bool {
        switch action {
        case .dose(let id): kind == .dose && medicationID == id
        case .custom(let id): kind == .custom && customCategoryID == id
        default: kind == action.kind
        }
    }
}

extension WatchResolvedState {
    /// The Baby's timer of one of `kinds`, else the time since its newest such Entry. A Sleep counts from its end.
    func careReading(_ kinds: Set<EntryKind>, for babyID: BabyID) -> WatchCareReading {
        if let timer = activeTimers(for: babyID).first(where: { kinds.contains($0.kind) }) { return .timer(timer) }
        let newest = recentEntries(for: babyID).filter { kinds.contains($0.kind) }.max {
            ($0.startedAt, $0.entryID.rawValue) < ($1.startedAt, $1.entryID.rawValue)
        }
        guard let entry = newest else { return .none }
        if entry.kind == .sleep, !entry.isRunning, let end = entry.endedAt { return .awake(since: end, entry) }
        return .since(entry.startedAt, entry)
    }
}

extension WatchCareQueryTopic {
    var kinds: Set<EntryKind> {
        switch self {
        case .feed: [.breastfeed, .bottle]
        case .sleep: [.sleep]
        case .diaper: [.diaper]
        }
    }

    /// The editor a tap on this topic opens when no timer runs: for a Feed, the kind last given.
    func editor(after reading: WatchCareReading) -> QuickAction {
        switch self {
        case .feed: if case .since(_, let entry) = reading, entry.kind == .breastfeed { .breastfeed } else { .bottle }
        case .sleep: .sleep
        case .diaper: .diaper
        }
    }
}

/// Who a complication is about, or why it can't say yet.
public enum WatchComplicationSubject: Equatable, Sendable {
    case needsSetup
    /// The Family has no Baby yet, or the Member hasn't picked one.
    case noBaby
    case baby(name: String)
}

/// A complication for one built-in kind: its timer, or the time since it was last logged.
public struct WatchCareComplicationState: Equatable, Sendable {
    /// One of ``QuickAction/builtIn``.
    public var action: QuickAction
    public var subject: WatchComplicationSubject
    public var reading: WatchCareReading
    public var isStale: Bool
    public var lastUpdated: Date?
    public var tapTarget: WatchWidgetTapTarget
}

public enum WatchCareComplicationModel {
    /// `action` other than a built-in reads as ``WatchCareReading/none``.
    public static func build(for action: QuickAction, from resolved: WatchResolvedState) -> WatchCareComplicationState {
        guard resolved.setup != .needsPhoneSetup else {
            return WatchCareComplicationState(
                action: action, subject: .needsSetup, reading: .none, isStale: false, lastUpdated: resolved.lastUpdated, tapTarget: .app
            )
        }
        guard resolved.setup == .ready, let baby = resolved.selectedBaby else {
            return WatchCareComplicationState(
                action: action, subject: .noBaby, reading: .none, isStale: resolved.isStale, lastUpdated: resolved.lastUpdated, tapTarget: .app
            )
        }
        let reading = QuickAction.builtIn.contains(action) ? resolved.careReading([action.kind], for: baby.id) : .none
        return WatchCareComplicationState(
            action: action,
            subject: .baby(name: baby.name),
            reading: reading,
            isStale: resolved.isStale,
            lastUpdated: resolved.lastUpdated,
            tapTarget: reading.timer.map { .timerControls($0.entryID) } ?? .editor(action)
        )
    }
}

/// What a Member picks for one Smart Complication: which of Diaper, Sleep, and Feed it shows, and what a timer does.
public struct WatchSmartComplicationOptions: Equatable, Sendable {
    /// Never empty, in the order the columns show: Diaper, Sleep, Feed.
    public let topics: [WatchCareQueryTopic]
    /// A running timer fills the whole complication. Otherwise a timer shows only in its own column.
    public let timerTakesOver: Bool

    public static let columnOrder: [WatchCareQueryTopic] = [.diaper, .sleep, .feed]

    /// An empty `topics` shows all three.
    public init(topics: Set<WatchCareQueryTopic>, timerTakesOver: Bool) {
        let chosen = Self.columnOrder.filter(topics.contains)
        self.topics = chosen.isEmpty ? Self.columnOrder : chosen
        self.timerTakesOver = timerTakesOver
    }
}

/// The rectangular Smart Complication: one to three columns side by side, or the running timer across the whole width.
public struct WatchSmartComplicationState: Equatable, Sendable {
    public struct Column: Equatable, Sendable {
        public var topic: WatchCareQueryTopic
        public var reading: WatchCareReading
    }

    public enum Content: Equatable, Sendable {
        case needsSetup
        case noBaby
        /// The top timer, and how many run or are paused for the Baby in all.
        case timer(WatchTimerSummary, runningCount: Int)
        case columns([Column])
    }

    public var content: Content
    public var babyName: String?
    public var isStale: Bool
    public var lastUpdated: Date?
    public var tapTarget: WatchWidgetTapTarget
}

public enum WatchSmartComplicationModel {
    public static func build(_ options: WatchSmartComplicationOptions, from resolved: WatchResolvedState) -> WatchSmartComplicationState {
        guard resolved.setup != .needsPhoneSetup else {
            return WatchSmartComplicationState(content: .needsSetup, isStale: false, lastUpdated: resolved.lastUpdated, tapTarget: .app)
        }
        guard resolved.setup == .ready, let baby = resolved.selectedBaby else {
            return WatchSmartComplicationState(content: .noBaby, isStale: resolved.isStale, lastUpdated: resolved.lastUpdated, tapTarget: .app)
        }
        let running = resolved.activeTimers(for: baby.id)
        // Any running timer wins the tap, even one no column shows, so every timer stays one tap away.
        let timerTap: WatchWidgetTapTarget? =
            switch running.count {
            case 0: nil
            case 1: .timerControls(running[0].entryID)
            default: .timerList
            }
        let columns = options.topics.map { WatchSmartComplicationState.Column(topic: $0, reading: resolved.careReading($0.kinds, for: baby.id)) }
        let content: WatchSmartComplicationState.Content =
            if options.timerTakesOver, let top = running.first { .timer(top, runningCount: running.count) } else { .columns(columns) }
        let soleEditor: WatchWidgetTapTarget? = columns.count == 1 ? .editor(columns[0].topic.editor(after: columns[0].reading)) : nil
        return WatchSmartComplicationState(
            content: content,
            babyName: baby.name,
            isStale: resolved.isStale,
            lastUpdated: resolved.lastUpdated,
            tapTarget: timerTap ?? soleEditor ?? .app
        )
    }
}

/// Elapsed time short enough for a complication: "Now", "38m", "1h 12m", "2d 3h".
public enum WatchCompactElapsed {
    public static func text(from start: Date, to now: Date) -> String {
        text(for: now.timeIntervalSince(start))
    }

    public static func text(for interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval / 60))
        if minutes < 1 { return "Now" }
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return minutes % 60 == 0 ? "\(hours)h" : "\(hours)h \(minutes % 60)m" }
        return hours % 24 == 0 ? "\(hours / 24)d" : "\(hours / 24)d \(hours % 24)h"
    }
}
