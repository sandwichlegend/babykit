import SwiftUI
import WidgetKit

@main
struct BabylogWidgets: WidgetBundle {
    var body: some Widget {
        GlanceWidget()
        LargeGlanceWidget()
        TimelineWidget()
        ActivityWidget()
        LogWidget()
        HistoryWidget()
        OpenAppWidget()
        TimerLiveActivity()
        BreastfeedControl()
        DiaperControl()
    }
}
