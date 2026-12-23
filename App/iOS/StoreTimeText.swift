import BabylogCore
import SwiftUI

/// A Side's time on the store's clock. While it runs, a `TimelineView` redraws it on each second counted from its
/// start, so it ticks live in the app and holds still under a fixed clock in tests. The Live Activity keeps
/// `SideTimeText`, which the system ticks while the app isn't running.
struct StoreSideTimeText: View {
    @Environment(AppModel.self) private var model
    let time: TimerReading.SideTime

    var body: some View {
        // One Text whether or not it ticks, so starting a timer animates the clock in place.
        let start = time.totalStart
        TimelineView(.periodic(from: start ?? .distantPast, by: start == nil ? 3600 : 1)) { _ in
            Text((start.map { model.store.now.timeIntervalSince($0) } ?? time.finished).timerText)
        }
    }
}

extension TimeInterval {
    /// Matches the system timer text in the Live Activity: minutes and seconds, with hours once there are any.
    var timerText: String {
        let seconds = Swift.max(0, rounded(.down))
        return Duration.seconds(seconds).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    }
}
