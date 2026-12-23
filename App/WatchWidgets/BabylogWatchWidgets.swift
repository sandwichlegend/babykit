import AppIntents
import BabylogCore
import BabylogWatchCore
import SwiftUI
import WidgetKit

@main
struct BabylogWatchWidgets: WidgetBundle {
    var body: some Widget {
        BabylogCareComplication()
        BabylogSmartComplication()
        OpenAppWidget()
    }
}

// MARK: - Configuration

/// The built-in kinds a care complication can follow, one per ``QuickAction/builtIn``.
enum CareComplicationKind: String, AppEnum {
    case breastfeed, bottle, diaper, sleep, pumping, measurement, note

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Kind"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .breastfeed: "Breastfeed", .bottle: "Bottle", .diaper: "Diaper", .sleep: "Sleep",
        .pumping: "Pumping", .measurement: "Measurement", .note: "Note",
    ]

    var action: QuickAction {
        switch self {
        case .breastfeed: .breastfeed
        case .bottle: .bottle
        case .diaper: .diaper
        case .sleep: .sleep
        case .pumping: .pumping
        case .measurement: .measurement
        case .note: .note
        }
    }
}

struct CareComplicationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Care"
    static let description = IntentDescription("Time since a kind was last logged, or its running timer.")

    @Parameter(title: "Kind", default: .bottle)
    var kind: CareComplicationKind

    init() {}

    init(_ kind: CareComplicationKind) {
        self.kind = kind
    }
}

struct SmartComplicationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Smart Complication"
    static let description = IntentDescription("Diaper, Sleep, and Feed side by side.")

    @Parameter(title: "Diaper", default: true)
    var showsDiaper: Bool

    @Parameter(title: "Sleep", default: true)
    var showsSleep: Bool

    @Parameter(title: "Feed", default: true)
    var showsFeed: Bool

    @Parameter(title: "Running timer fills it", default: true)
    var timerTakesOver: Bool

    init() {}

    init(_ topics: Set<WatchCareQueryTopic>, timerTakesOver: Bool) {
        showsDiaper = topics.contains(.diaper)
        showsSleep = topics.contains(.sleep)
        showsFeed = topics.contains(.feed)
        self.timerTakesOver = timerTakesOver
    }

    var options: WatchSmartComplicationOptions {
        let shown: [(WatchCareQueryTopic, Bool)] = [(.diaper, showsDiaper), (.sleep, showsSleep), (.feed, showsFeed)]
        return WatchSmartComplicationOptions(topics: Set(shown.filter(\.1).map(\.0)), timerTakesOver: timerTakesOver)
    }
}

// MARK: - Timeline

struct WatchWidgetEntry<Intent: WidgetConfigurationIntent>: TimelineEntry {
    let date: Date
    let resolved: WatchResolvedState
    let intent: Intent
}

/// Reads the state the Watch app saves, the Watch's own unconfirmed saves included. Widgets only read it.
/// watchOS lists each recommendation as its own choice in the face editor, which is how a Member picks per placement.
struct WatchWidgetProvider<Intent: WidgetConfigurationIntent>: AppIntentTimelineProvider {
    typealias Entry = WatchWidgetEntry<Intent>

    let recommended: [AppIntentRecommendation<Intent>]

    func recommendations() -> [AppIntentRecommendation<Intent>] {
        recommended
    }

    func placeholder(in context: Context) -> Entry {
        Self.sample(Intent(), at: .now)
    }

    func snapshot(for configuration: Intent, in context: Context) async -> Entry {
        let now = Date.now
        return context.isPreview ? Self.sample(configuration, at: now) : Entry(date: now, resolved: Self.load().resolved(now: now), intent: configuration)
    }

    /// One entry a minute for the next hour so the elapsed times stay current, plus one when the iPhone's snapshot goes
    /// stale so the stale mark appears without the app running.
    func timeline(for configuration: Intent, in context: Context) async -> Timeline<Entry> {
        let now = Date.now
        let state = Self.load()
        let minute = Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now
        var dates = [now] + (1...60).map { minute.addingTimeInterval(Double($0) * 60) }
        if let snapshot = state.lastSnapshot {
            let staleAt = snapshot.generatedAt.addingTimeInterval(snapshot.staleAfter + 1)
            if staleAt > now { dates.append(staleAt) }
        }
        let entries = dates.sorted().map { Entry(date: $0, resolved: state.resolved(now: $0), intent: configuration) }
        return Timeline(entries: entries, policy: .after(minute.addingTimeInterval(60 * 60)))
    }

    private static func load() -> WatchPersistedState {
        (try? FileWatchStateStore(url: WatchStorage.stateURL).load()) ?? WatchPersistedState()
    }

    private static func sample(_ intent: Intent, at now: Date) -> Entry {
        let resolved = WatchPreviewFixtures.makePreviewState(favorites: [], units: .metric, loggingStyle: LoggingStyle(), mode: .noTimer, now: now)
        return Entry(date: now, resolved: resolved, intent: intent)
    }
}

// MARK: - Care complication

/// One built-in kind, chosen per placement. Keeps the original complication's kind so faces that have it keep it.
struct BabylogCareComplication: Widget {
    private static let recommendations = CareComplicationKind.allCases.map { kind in
        AppIntentRecommendation(intent: CareComplicationIntent(kind), description: Text(CareComplicationKind.caseDisplayRepresentations[kind]?.title ?? "Care"))
    }

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: "BabylogWatchComplication",
            intent: CareComplicationIntent.self,
            provider: WatchWidgetProvider(recommended: Self.recommendations)
        ) { entry in
            WatchCareComplicationView(state: WatchCareComplicationModel.build(for: entry.intent.kind.action, from: entry.resolved), now: entry.date)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Care")
        .description("Time since a kind was last logged, or its running timer.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct WatchCareComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let state: WatchCareComplicationState
    let now: Date

    var body: some View {
        content.widgetURL(WatchAppRoute(state.tapTarget).url)
    }

    private var look: WatchCareLook {
        WatchCareLook(kind: state.action.kind, reading: state.reading)
    }

    private var value: Text {
        switch state.subject {
        case .needsSetup: Text("Set up")
        case .noBaby: Text("Choose")
        case .baby: look.value(now: now)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    look.icon(size: 14)
                    value.font(.system(size: 12, weight: .semibold).monospacedDigit()).minimumScaleFactor(0.5).lineLimit(1)
                }
                .padding(4)
            }
        case .accessoryCorner:
            look.icon(size: 20)
                .widgetLabel { value }
        case .accessoryInline:
            HStack {
                if state.isStale { Image(systemName: "exclamationmark.arrow.circlepath") } else { look.icon(size: 12) }
                Text("\(Text(look.title)) \(value)")
            }
        default:
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    look.icon(size: 14)
                    Text(look.title).font(.headline).lineLimit(1)
                    if state.isStale { Image(systemName: "exclamationmark.arrow.circlepath") }
                }
                value.font(.title3.monospacedDigit()).lineLimit(1)
                switch state.subject {
                case .needsSetup: Text("Set up BabyKit on iPhone").font(.caption2).foregroundStyle(.secondary)
                case .noBaby: Text("Open BabyKit to choose a Baby").font(.caption2).foregroundStyle(.secondary)
                case .baby(let name): Text(name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Smart Complication

/// Diaper, Sleep, and Feed side by side, or the running timer across it. Keeps the old Recent care kind.
struct BabylogSmartComplication: Widget {
    private static let recommendations: [AppIntentRecommendation<SmartComplicationIntent>] = {
        let sets: [Set<WatchCareQueryTopic>] = [[.diaper, .sleep, .feed], [.diaper, .sleep], [.diaper, .feed], [.sleep, .feed], [.diaper], [.sleep], [.feed]]
        return [true, false].flatMap { takesOver in
            sets.map { topics in
                let names = WatchSmartComplicationOptions(topics: topics, timerTakesOver: takesOver).topics.map(\.columnTitle).joined(separator: ", ")
                return AppIntentRecommendation(
                    intent: SmartComplicationIntent(topics, timerTakesOver: takesOver),
                    description: takesOver ? names : "\(names) · timer in its column"
                )
            }
        }
    }()

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: "BabylogWatchSmartStack",
            intent: SmartComplicationIntent.self,
            provider: WatchWidgetProvider(recommended: Self.recommendations)
        ) { entry in
            WatchSmartComplicationView(state: WatchSmartComplicationModel.build(entry.intent.options, from: entry.resolved), now: entry.date)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Smart Complication")
        .description("Diaper, Sleep, and Feed side by side. A running timer fills it or takes its column.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct WatchSmartComplicationView: View {
    let state: WatchSmartComplicationState
    let now: Date

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .widgetURL(WatchAppRoute(state.tapTarget).url)
    }

    @ViewBuilder
    private var content: some View {
        switch state.content {
        case .needsSetup:
            VStack(alignment: .leading, spacing: 1) {
                Text("BabyKit").font(.headline)
                Text("Set up your Family on iPhone.").font(.caption2)
            }
        case .noBaby:
            VStack(alignment: .leading, spacing: 1) {
                Text("BabyKit").font(.headline)
                Text("Open BabyKit to choose a Baby.").font(.caption2)
            }
        case .timer(let timer, let count):
            let look = WatchCareLook(kind: timer.kind, reading: .timer(timer))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    look.icon(size: 14)
                    (timer.customCategoryName.map { Text($0) } ?? Text(look.title)).font(.headline).lineLimit(1)
                    Spacer(minLength: 2)
                    if count > 1 { Text("+\(count - 1)").font(.caption2).foregroundStyle(.secondary) }
                    staleMark
                }
                timer.elapsedText.font(.title2.monospacedDigit()).lineLimit(1)
            }
        case .columns(let columns):
            HStack(spacing: 2) {
                ForEach(columns, id: \.topic) { column in
                    let look = WatchCareLook(kind: column.topic.kind(for: column.reading), reading: column.reading)
                    VStack(spacing: 1) {
                        look.icon(size: 16)
                        look.value(now: now).font(.system(.headline, design: .rounded).monospacedDigit()).minimumScaleFactor(0.6).lineLimit(1)
                        Text(column.topic == .feed ? "Feed" : look.title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .overlay(alignment: .topTrailing) { staleMark }
        }
    }

    @ViewBuilder
    private var staleMark: some View {
        if state.isStale { Image(systemName: "exclamationmark.arrow.circlepath").font(.caption2) }
    }
}

// MARK: - Shared look

/// How a reading looks: Sleep reads "Asleep" while its timer runs and "Awake" after it ends.
struct WatchCareLook {
    let kind: EntryKind
    let reading: WatchCareReading

    var title: LocalizedStringResource {
        switch (kind, reading) {
        case (.sleep, .timer): "Asleep"
        case (.sleep, .awake): "Awake"
        default: kind.style.watchTitle
        }
    }

    @ViewBuilder
    func icon(size: CGFloat) -> some View {
        if case .awake = reading {
            Image(systemName: "sun.max.fill").font(.system(size: size * 0.85)).frame(width: size, height: size)
        } else {
            KindIcon(asset: kind.style.iconAsset, symbol: kind.style.symbol, size: size)
        }
    }

    func value(now: Date) -> Text {
        switch reading {
        case .timer(let timer): timer.elapsedText
        case .since(let start, _), .awake(let start, _): Text(WatchCompactElapsed.text(from: start, to: now))
        case .none: Text("--")
        }
    }
}

extension WatchCareQueryTopic {
    var columnTitle: String {
        switch self {
        case .diaper: String(localized: "Diaper")
        case .sleep: String(localized: "Sleep")
        case .feed: String(localized: "Feed")
        }
    }

    /// The kind a column's icon shows: for a Feed, whichever was given last.
    func kind(for reading: WatchCareReading) -> EntryKind {
        switch (self, reading) {
        case (_, .timer(let timer)): timer.kind
        case (.feed, .since(_, let entry)): entry.kind
        case (.feed, _): .bottle
        case (.sleep, _): .sleep
        case (.diaper, _): .diaper
        }
    }
}
