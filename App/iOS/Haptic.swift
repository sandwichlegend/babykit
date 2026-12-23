import BabylogCore
import SwiftUI

/// A moment in logging the Member feels in their hand.
enum Haptic {
    case timerStarted
    case timerStopped
    case sideSwitched
    case logged
    case tapped
    case longPressed
    case deleted
    case undone
    case warning

    init(_ command: TimerCommand) {
        switch command {
        case .switchSide: self = .sideSwitched
        case .end: self = .timerStopped
        }
    }

    var feedback: SensoryFeedback {
        switch self {
        case .timerStarted: .start
        case .timerStopped: .stop
        case .sideSwitched: .impact(weight: .light)
        case .logged, .undone: .success
        case .tapped: .impact(weight: .light)
        case .longPressed: .impact(weight: .medium)
        case .deleted: .impact(weight: .heavy)
        case .warning: .warning
        }
    }
}

/// One play of a Haptic. Each play is a new cue, so the same Haptic twice in a row still plays twice.
struct HapticCue: Equatable {
    let haptic: Haptic
    private let id = UUID()

    init(_ haptic: Haptic) {
        self.haptic = haptic
    }
}

extension View {
    /// Plays the app's Haptics. Only the app's own screens apply this, so widgets, the Live Activity,
    /// and Shortcuts actions never play one.
    func playsHaptics(_ cue: HapticCue?) -> some View {
        sensoryFeedback(trigger: cue) { _, cue in cue?.haptic.feedback }
    }
}
