import SwiftUI
import WidgetKit

struct OpenAppEntry: TimelineEntry {
    let date: Date
}

struct OpenAppProvider: TimelineProvider {
    func placeholder(in context: Context) -> OpenAppEntry {
        OpenAppEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (OpenAppEntry) -> Void) {
        completion(OpenAppEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<OpenAppEntry>) -> Void) {
        completion(Timeline(entries: [OpenAppEntry(date: .now)], policy: .never))
    }
}

struct OpenAppWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "open-app", provider: OpenAppProvider()) { _ in
            let glyph = Image(decorative: "glyph-onesie")
                .renderingMode(.template)
                .resizable()
                .aspectRatio(contentMode: .fit)
            #if os(watchOS)
                ZStack {
                    AccessoryWidgetBackground()
                    glyph
                        .padding(8)
                        .widgetAccentable()
                }
                .widgetURL(WatchAppRoute.home.url)
                .containerBackground(.clear, for: .widget)
                .accessibilityLabel("Open BabyKit")
            #else
                glyph
                    .frame(width: 36, height: 36)
                    .widgetAccentable()
                    .containerBackground(.clear, for: .widget)
                    .accessibilityLabel("Open BabyKit")
            #endif
        }
        .configurationDisplayName("Open BabyKit")
        .description(Self.widgetDescription)
        .supportedFamilies([.accessoryCircular])
    }

    private static var widgetDescription: LocalizedStringKey {
        #if os(watchOS)
            "Opens BabyKit from the watch face."
        #else
            "Opens BabyKit from the Lock Screen."
        #endif
    }
}
