import SwiftUI
import WidgetKit

@main
struct BabylogWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let model = WatchAppModel.shared

    init() {
        WatchAppModel.shared.bridge.activate()
    }

    var body: some Scene {
        WindowGroup {
            WatchHomeView(model: model)
                .onOpenURL { url in
                    if let route = WatchAppRoute(url: url) { model.open(route) }
                }
                // A Smart Stack tap on the iPhone's Live Activity may arrive without its link. Open the only
                // running timer, or the list when there are several.
                .onContinueUserActivity(NSUserActivityTypeLiveActivity) { _ in
                    let timers = model.state.activeTimers(for: nil)
                    model.open(timers.count == 1 ? .timer(timers[0].entryID) : .timers)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            model.refresh()
            model.bridge.flush()
        }
    }
}
