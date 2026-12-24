import ActivityKit
import AppIntents
import BabylogCore
import Foundation
import OSLog
import SwiftUI

struct TimerActivityAttributes: ActivityAttributes {
    typealias ContentState = TimerReading

    var entryID: String
    var babyName: String
    var kind: EntryKind
    /// The Custom category's name for a Custom timer. Empty for the built-in kinds, which take their title from the kind.
    var customTitle: String
}

/// Keeps one Live Activity per running Timed entry on this phone. Stopped Breastfeed and Pumping
/// activities stay active with a stale date while their 5-minute Continue window is open; Sleep and
/// Custom end on their final reading for iOS to dismiss later. Each phone runs its own from the synced
/// store, since there is no push server to update another phone's (ADR 0001). Syncs run one at a time,
/// and an extra Live Activity for an entry is ended, so repeated or overlapping refreshes never leave two.
@MainActor
enum TimerActivities {
    private static let logger = Logger(subsystem: AppConfig.logSubsystem, category: "live-activity")
    private static var lastSync: Task<Void, Never>?

    static func endAll() async {
        for activity in Activity<TimerActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    static func sync(with store: BabyLog) async {
        let previous = lastSync
        let task = Task {
            await previous?.value
            await syncNow(with: store)
        }
        lastSync = task
        await task.value
    }

    private static func syncNow(with store: BabyLog) async {
        var runningEntries: [Entry] = []
        var unshown: [String: (attributes: TimerActivityAttributes, state: TimerReading)] = [:]
        do {
            for family in try store.families() {
                for baby in try store.babies(in: family.id) {
                    for entry in try store.runningEntries(for: baby.id) {
                        runningEntries.append(entry)
                        guard var state = TimerReading(entry.payload) else { continue }
                        var category: CustomCategory?
                        if case .custom(let custom) = entry.payload {
                            category = try store.customCategory(custom.categoryID)
                        }
                        state.categoryAppearance = category.map(TimerReading.CategoryAppearance.init)
                        let attributes = TimerActivityAttributes(
                            entryID: entry.id.rawValue,
                            babyName: baby.name,
                            kind: entry.kind,
                            customTitle: category?.name ?? ""
                        )
                        unshown[entry.id.rawValue] = (attributes, state)
                    }
                }
            }
        } catch {
            logger.error("Could not read running timers: \(error)")
            return
        }

        var shown: Set<String> = []
        for activity in Activity<TimerActivityAttributes>.activities {
            let entryID = activity.attributes.entryID
            let snapshot = LiveActivitySnapshot(
                phase: LiveActivitySnapshot.Phase(activity.activityState),
                state: activity.content.state,
                staleDate: activity.content.staleDate
            )
            let id = EntryID(rawValue: entryID)
            let entry = try? store.entry(id)
            var directive = LiveActivityPlan.directive(
                for: snapshot,
                entry: entry,
                running: runningEntries,
                categoryAppearance: unshown[entryID]?.state.categoryAppearance,
                stoppedControlsUntil: store.stoppedTimerExpiry(for: id),
                now: store.now
            )
            if directive.keepsActivity, !shown.insert(entryID).inserted {
                directive = .dismiss
            }
            switch directive {
            case .keep:
                break
            case .update(let state, let staleDate):
                await activity.update(ActivityContent(state: state, staleDate: staleDate))
            case .end(let state, let dismissAt):
                await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(dismissAt))
            case .replace, .dismiss:
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        for entryID in shown {
            unshown.removeValue(forKey: entryID)
        }

        // iOS only starts a Live Activity while the app is in the foreground. A timer that arrives in the background
        // (an iCloud push, another Member's phone) is still running in the store, so the refresh when the app
        // next opens starts it. Updates and ends above work in the background.
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        for current in unshown.values {
            do {
                _ = try Activity.request(attributes: current.attributes, content: ActivityContent(state: current.state, staleDate: nil))
            } catch ActivityAuthorizationError.visibility {
                logger.notice("New Live Activities wait for the app to open")
                return
            } catch {
                logger.error("Could not start a Live Activity: \(error)")
            }
        }
    }
}

private extension LiveActivitySnapshot.Phase {
    init(_ state: ActivityState) {
        switch state {
        case .active: self = .active
        case .stale: self = .stale
        case .ended: self = .ended
        case .dismissed: self = .dismissed
        case .pending: self = .pending
        @unknown default: self = .dismissed
        }
    }
}

enum TimerAction: String, AppEnum {
    case end
    case play
    case putLeft
    case putRight
    case putBoth

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Timer action"
    static let caseDisplayRepresentations: [TimerAction: DisplayRepresentation] = [
        .end: "End",
        .play: "Continue",
        .putLeft: "Left Side",
        .putRight: "Right Side",
        .putBoth: "Both Sides",
    ]

    init(playing side: PumpingBreast?) {
        switch side {
        case .left: self = .putLeft
        case .right: self = .putRight
        case .both: self = .putBoth
        case nil: self = .play
        }
    }

    var side: PumpingBreast? {
        switch self {
        case .end, .play: nil
        case .putLeft: .left
        case .putRight: .right
        case .putBoth: .both
        }
    }
}

extension BabyLog {
    @discardableResult
    func play(_ id: EntryID, on side: PumpingBreast? = nil) throws -> Entry? {
        guard let entry = try entry(id), entry.deletedAt == nil else { throw TimerError.notATimer }
        if entry.payload.isRunning {
            guard let side else { return entry }
            switch entry.payload {
            case .breastfeed:
                switch side {
                case .left: return try switchSide(id, to: .breastfeed(.left))
                case .right: return try switchSide(id, to: .breastfeed(.right))
                case .both: throw TimerError.noOtherSide
                }
            default:
                return try switchSide(id, to: .pumping(side))
            }
        }
        let outcome: TimerStart
        switch entry.payload {
        case .breastfeed:
            guard let side, let breast = Breast(rawValue: side.rawValue) else { throw TimerError.hasNoSides }
            outcome = try continueTimer(id, on: .breastfeed(breast))
        case .pumping:
            guard let side else { throw TimerError.hasNoSides }
            outcome = try continueTimer(id, on: .pumping(side))
        case .sleep, .custom:
            outcome = try continueTimer(id)
        case .diaper, .bottle, .measurement, .dose, .note:
            throw TimerError.notATimer
        }
        if case .started(let continued) = outcome { return continued }
        return nil
    }
}

/// The Live Activity's buttons. The system runs a LiveActivityIntent in the app's process,
/// so it acts on the same store the app shows.
struct TimerActionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Control a timer"
    static let isDiscoverable = false

    @Parameter(title: "Entry")
    var entryID: String

    @Parameter(title: "Action")
    var action: TimerAction

    init() {}

    init(entryID: String, action: TimerAction) {
        self.entryID = entryID
        self.action = action
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await BackgroundSync.prepareHandler?()
        let store = BabyLog.shared
        let id = EntryID(rawValue: entryID)
        do {
            if action == .end {
                try store.perform(.end, on: id)
            } else {
                try store.play(id, on: action.side)
            }
        } catch is TimerError {
        }
        await TimerCoordinator.shared.refresh()
        await BackgroundSync.flush()
        return .result()
    }
}

/// A Side's time, ticking while it runs and still while it doesn't.
struct SideTimeText: View {
    let time: TimerReading.SideTime

    var body: some View {
        if let start = time.totalStart {
            Text(timerInterval: start...Date.distantFuture, countsDown: false)
        } else {
            Text(Duration.seconds(time.finished).formatted(.time(pattern: .minuteSecond)))
        }
    }
}
