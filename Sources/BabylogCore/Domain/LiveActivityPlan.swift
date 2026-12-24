import Foundation

/// A Live Activity as this phone shows it, in the terms the plan needs. Mirrors ActivityKit's `ActivityState`,
/// which BabylogCore can't import.
public struct LiveActivitySnapshot: Sendable {
    public enum Phase: Sendable {
        case pending, active, stale, ended, dismissed
    }

    public var phase: Phase
    public var state: TimerReading
    public var staleDate: Date?

    public init(phase: Phase, state: TimerReading, staleDate: Date? = nil) {
        self.phase = phase
        self.state = state
        self.staleDate = staleDate
    }
}

/// What to do with one Live Activity so it matches its Timed entry.
public enum LiveActivityDirective: Equatable, Sendable {
    /// Update the activity in place. Stopped Breastfeed and Pumping activities pass `staleDate` for their 5-minute window.
    case update(TimerReading, staleDate: Date? = nil)
    /// Leave the activity as it is.
    case keep
    /// The entry ended without stopped controls: end the activity on its final reading and let iOS dismiss it at `dismissAt`.
    case end(TimerReading, dismissAt: Date)
    /// The entry runs again but its activity already ended: dismiss it now and start a fresh one.
    case replace
    /// Remove the activity now.
    case dismiss

    /// Whether the entry keeps this activity, so it needs no new one.
    public var keepsActivity: Bool {
        switch self {
        case .update, .keep, .end: true
        case .replace, .dismiss: false
        }
    }
}

public enum LiveActivityPlan {
    /// How long stopped Breastfeed/Pumping controls or an ended Sleep/Custom Live Activity stays on the Lock Screen.
    /// Shorter than `BabyLog.continueWindow`, which still offers Continue in the app.
    public static let dismissalDelay: Duration = .seconds(5 * 60)

    /// The directive for a Live Activity showing `entry`, given every Timed entry running now and whether this device
    /// still shows stopped controls for `entry`.
    public static func directive(
        for activity: LiveActivitySnapshot,
        entry: Entry?,
        running: [Entry],
        categoryAppearance: TimerReading.CategoryAppearance? = nil,
        stoppedControlsUntil: Date?,
        now: Date
    ) -> LiveActivityDirective {
        guard let entry, entry.deletedAt == nil else { return .dismiss }
        if entry.payload.isRunning {
            guard var reading = TimerReading(entry.payload) else { return .dismiss }
            reading.categoryAppearance = categoryAppearance
            switch activity.phase {
            case .pending, .active, .stale:
                return activity.state == reading && activity.staleDate == nil ? .keep : .update(reading, staleDate: nil)
            case .ended, .dismissed:
                return .replace
            }
        }
        guard let kind = entry.payload.timerKind,
              !running.contains(where: { $0.babyID == entry.babyID && $0.payload.timerKind == kind }),
              let endedAt = entry.payload.endedAt,
              var reading = TimerReading.ended(entry.payload)
        else { return .dismiss }
        reading.categoryAppearance = activity.state.categoryAppearance
        if kind.keepsStoppedControls {
            guard let dismissAt = stoppedControlsUntil, now < dismissAt else { return .dismiss }
            switch activity.phase {
            case .pending, .active, .stale:
                return activity.state == reading && activity.staleDate == dismissAt ? .keep : .update(reading, staleDate: dismissAt)
            case .ended, .dismissed:
                return .dismiss
            }
        }
        let dismissAt = endedAt.addingTimeInterval(dismissalDelay.timeInterval)
        guard now < dismissAt else { return .dismiss }
        switch activity.phase {
        case .pending, .active, .stale:
            return .end(reading, dismissAt: dismissAt)
        case .ended:
            return activity.state == reading ? .keep : .dismiss
        case .dismissed:
            return .dismiss
        }
    }
}
