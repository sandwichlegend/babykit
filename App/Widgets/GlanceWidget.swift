import AppIntents
import BabylogCore
import SwiftUI
import WidgetKit

// Already-placed At a glance and Recent log widgets both store their Baby under ChooseBabyIntent.
// Only Recent log used Large. Give the new Large At a glance its own intent to keep the settings separate.
struct ChooseBabyIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a Baby"
    static let description = IntentDescription("The Baby this widget shows.")

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    @Parameter(title: "Shows", default: .lastFeed)
    var inline: InlineMetric

    @Parameter(title: "First row", default: .lastFeed)
    var first: GlanceRow

    @Parameter(title: "Second row", default: .diaper)
    var second: GlanceRow?

    @Parameter(title: "Third row", default: .sleep)
    var third: GlanceRow?

    @Parameter(title: "Use Quick actions", description: "Follow the order in BabyKit, skipping Measurement and Note.", default: false)
    var useQuickActions: Bool

    @Parameter(title: "Activities", description: "Choose up to three activities in order.", default: GlanceItemEntity.defaults, size: [.systemSmall: .init(min: 0, max: 3), .systemMedium: .init(min: 0, max: 3)])
    var items: [GlanceItemEntity]?

    @Parameter(title: "Times", description: "How the Recent log shows today's times.", default: .clock)
    var times: LogTimes

    init() {}

    static var parameterSummary: some ParameterSummary {
        When(widgetFamily: .equalTo, .accessoryInline) {
            Summary("\(\.$baby)") { \.$inline }
        } otherwise: {
            When(widgetFamily: .equalTo, .accessoryRectangular) {
                Summary("\(\.$baby)") {
                    \.$first
                    \.$second
                    \.$third
                }
            } otherwise: {
                When(widgetFamily: .oneOf, [.systemSmall, .systemMedium]) {
                    When(\.$useQuickActions, .equalTo, true) {
                        Summary("\(\.$baby)") { \.$useQuickActions }
                    } otherwise: {
                        Summary("\(\.$baby)") {
                            \.$useQuickActions
                            \.$items
                        }
                    }
                } otherwise: {
                    Summary("\(\.$baby)") { \.$times }
                }
            }
        }
    }
}

struct LargeGlanceIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "At a glance"

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    @Parameter(title: "Use Quick actions", description: "Follow the order in BabyKit, skipping Measurement and Note.", default: false)
    var useQuickActions: Bool

    @Parameter(title: "Activities", description: "Choose up to six activities in order.", default: GlanceItemEntity.defaults, size: [.systemLarge: .init(min: 0, max: 6)])
    var items: [GlanceItemEntity]?

    static var parameterSummary: some ParameterSummary {
        When(\.$useQuickActions, .equalTo, true) {
            Summary("\(\.$baby)") { \.$useQuickActions }
        } otherwise: {
            Summary("\(\.$baby)") {
                \.$useQuickActions
                \.$items
            }
        }
    }
}

struct TimelineIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Timeline"
    static let description = IntentDescription("The Baby this widget shows, and its activities in order. Medium shows the first 3, Large the first 6.")
    static let showsTimeline = true

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    @Parameter(title: "Use Quick actions", description: "Follow the order in BabyKit, skipping Measurement and Note.", default: false)
    var useQuickActions: Bool

    @Parameter(title: "Activities", description: "Choose activities in order.", default: GlanceItemEntity.defaults, size: [.systemMedium: .init(min: 0, max: 3), .systemLarge: .init(min: 0, max: 6)])
    var items: [GlanceItemEntity]?

    static var parameterSummary: some ParameterSummary {
        When(\.$useQuickActions, .equalTo, true) {
            Summary("\(\.$baby)") { \.$useQuickActions }
        } otherwise: {
            Summary("\(\.$baby)") {
                \.$useQuickActions
                \.$items
            }
        }
    }
}

enum LogTimes: String, AppEnum {
    case clock
    case relative

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Times"
    static let caseDisplayRepresentations: [LogTimes: DisplayRepresentation] = [
        .clock: "Clock time",
        .relative: "Time ago",
    ]
}

enum InlineMetric: String, AppEnum {
    case lastFeed, breastfeed, diaper, sleep, bottle, pumping

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Activity"
    static let caseDisplayRepresentations: [InlineMetric: DisplayRepresentation] = [
        .lastFeed: "Last feed",
        .breastfeed: "Breastfeed",
        .diaper: "Diaper",
        .sleep: "Sleep",
        .bottle: "Bottle",
        .pumping: "Pumping",
    ]

    var row: GlanceRow {
        switch self {
        case .lastFeed: .lastFeed
        case .breastfeed: .breastfeed
        case .diaper: .diaper
        case .sleep: .sleep
        case .bottle: .bottle
        case .pumping: .pumping
        }
    }
}

/// One line of the Lock Screen At a glance widget.
enum GlanceRow: String, AppEnum {
    case lastFeed
    case breastfeed
    case diaper
    case sleep
    case bottle
    case pumping
    case babyName

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Row"
    static let caseDisplayRepresentations: [GlanceRow: DisplayRepresentation] = [
        .lastFeed: "Last feed",
        .breastfeed: "Breastfeed",
        .diaper: "Diaper",
        .sleep: "Sleep",
        .bottle: "Bottle",
        .pumping: "Pumping",
        .babyName: "Baby name",
    ]

    static let defaultRows: [GlanceRow] = [.lastFeed, .diaper, .sleep]

    /// One to three rows in the parent's order, each once.
    static func shown(_ chosen: [GlanceRow]) -> [GlanceRow] {
        var seen = Set<GlanceRow>()
        let rows = chosen.filter { seen.insert($0).inserted }.prefix(3)
        return rows.isEmpty ? defaultRows : Array(rows)
    }
}

struct GlanceEntry: TimelineEntry {
    let date: Date
    let babyName: String?
    let glance: Glance
    var inline: GlanceRow = .lastFeed
    var missingSelection = false
    var rows: [GlanceRow] = GlanceRow.defaultRows
    var status: BabyStatus?
    var items: [GlanceItem] = GlanceItem.defaultItems
    var timeline = false

    func showing(_ configuration: some GlanceSettings, family: WidgetFamily) -> GlanceEntry {
        var entry = self
        if let accessory = configuration as? ChooseBabyIntent {
            entry.inline = accessory.inline.row
            entry.rows = GlanceRow.shown([accessory.first, accessory.second, accessory.third].compactMap { $0 })
        }
        entry.timeline = type(of: configuration).showsTimeline
        if ![.systemSmall, .systemMedium, .systemLarge].contains(family) { entry.status = nil }
        if let status = entry.status {
            entry.items = GlanceItem.shown(
                configuration.useQuickActions ? status.quickActions.map(GlanceItem.action) : configuration.items?.map(\.item),
                categories: status.liveCategories,
                medications: status.liveMedications,
                capacity: family == .systemLarge ? 6 : 3
            )
        }
        return entry
    }

    func at(_ date: Date) -> GlanceEntry {
        GlanceEntry(
            date: date, babyName: babyName, glance: glance, inline: inline, missingSelection: missingSelection,
            rows: rows, status: status, items: items, timeline: timeline
        )
    }

    static let preview = GlanceEntry(
        date: .now,
        babyName: "Robin",
        glance: Glance(
            lastFeed: Entry(
                babyID: BabyID(),
                payload: .bottle(BottleFeed(at: .now.addingTimeInterval(-95 * 60))),
                loggedBy: MemberID(),
                lastEditedBy: MemberID(),
                createdAt: .now
            ),
            nextSide: .left,
            lastDiaperChange: Entry(
                babyID: BabyID(),
                payload: .diaper(DiaperChange(at: .now.addingTimeInterval(-40 * 60), contents: .wet)),
                loggedBy: MemberID(),
                lastEditedBy: MemberID(),
                createdAt: .now
            ),
            lastSleep: Entry(
                babyID: BabyID(),
                payload: .sleep(Sleep(start: .now.addingTimeInterval(-25 * 60))),
                loggedBy: MemberID(),
                lastEditedBy: MemberID(),
                createdAt: .now
            )
        ),
        status: .preview
    )
}

protocol GlanceSettings: WidgetConfigurationIntent {
    static var showsTimeline: Bool { get }
    var baby: BabyEntity? { get }
    var useQuickActions: Bool { get }
    var items: [GlanceItemEntity]? { get }
}

extension GlanceSettings {
    static var showsTimeline: Bool { false }
}

extension ChooseBabyIntent: GlanceSettings {}
extension LargeGlanceIntent: GlanceSettings {}
extension TimelineIntent: GlanceSettings {}

struct GlanceProvider<Intent: GlanceSettings>: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry {
        .preview
    }

    func snapshot(for configuration: Intent, in context: Context) async -> GlanceEntry {
        (context.isPreview ? .preview : await Self.entry(for: configuration.baby, family: context.family)).showing(configuration, family: context.family)
    }

    func timeline(for configuration: Intent, in context: Context) async -> Timeline<GlanceEntry> {
        let entry = await Self.entry(for: configuration.baby, family: context.family).showing(configuration, family: context.family)
        guard let status = entry.status else {
            let rows = context.family == .accessoryInline ? [entry.inline] : entry.rows
            let dates = rows.compactMap { GlanceRowValue(row: $0, entry: entry).since }
            let refresh = WidgetClock.nextDayBoundary(after: entry.date, for: dates)
            return Timeline(entries: [entry], policy: refresh.map { .after($0) } ?? .never)
        }
        let dates = entry.items.compactMap { item -> Date? in
            let fact = GlanceFact(item, status: status)
            switch fact.value {
            case .ago(let date), .awake(let date): return date
            case .text: return fact.entry?.startedAt
            case .running, .none: return nil
            }
        }
        let midnight = BabyStatusEntry.midnight(after: entry.date)
        let refresh = min(midnight, WidgetClock.nextDayBoundary(after: entry.date, for: dates) ?? midnight)
        guard entry.timeline else { return Timeline(entries: [entry], policy: .after(refresh)) }
        let steps = stride(from: 0.0, to: 6 * 60 * 60, by: 15 * 60).map { entry.date.addingTimeInterval($0) }.filter { $0 < refresh }
        return Timeline(entries: steps.map(entry.at), policy: .after(min(refresh, entry.date.addingTimeInterval(6 * 60 * 60))))
    }

    @MainActor
    private static func entry(for chosen: BabyEntity?, family: WidgetFamily) -> GlanceEntry {
        do {
            let store = try BabyLog.forReading()
            guard let baby = try store.widgetBaby(chosen) else {
                return GlanceEntry(date: .now, babyName: nil, glance: Glance(), missingSelection: chosen != nil)
            }
            let home: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
            return GlanceEntry(
                date: .now,
                babyName: baby.name,
                glance: try store.glance(for: baby.id),
                status: home.contains(family) ? try BabyStatus.load(baby, from: store) : nil
            )
        } catch {
            return GlanceEntry(date: .now, babyName: nil, glance: Glance())
        }
    }
}

struct GlanceWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "glance", intent: ChooseBabyIntent.self, provider: GlanceProvider<ChooseBabyIntent>()) { entry in
            GlanceView(entry: entry)
                .environment(\.iconStyle, IconStyle.current())
        }
        .configurationDisplayName("At a glance")
        .description("Time since the last Feed, the next Side, the last Diaper change, and more.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct LargeGlanceWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "glanceLarge", intent: LargeGlanceIntent.self, provider: GlanceProvider<LargeGlanceIntent>()) { entry in
            GlanceView(entry: entry)
                .environment(\.iconStyle, IconStyle.current())
        }
        .configurationDisplayName("At a glance")
        .description("Time since up to six activities, in rows.")
        .supportedFamilies([.systemLarge])
    }
}

struct TimelineWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "timeline", intent: TimelineIntent.self, provider: GlanceProvider<TimelineIntent>()) { entry in
            GlanceView(entry: entry)
                .environment(\.iconStyle, IconStyle.current())
        }
        .configurationDisplayName("Timeline")
        .description("The last six hours of each activity you choose, with the time since each.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

private struct GlanceView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.iconStyle) private var iconStyle
    let entry: GlanceEntry

    var body: some View {
        if let status = entry.status {
            HomeGlanceView(status: status, items: entry.items, timeline: entry.timeline, date: entry.date)
                .widgetSurface(status.surface, art: status.showsName || family == .systemSmall)
        } else if entry.babyName == nil {
            Text(entry.missingSelection ? "Baby unavailable" : "Add a Baby in BabyKit")
                .font(.caption)
                .multilineTextAlignment(.center)
                .containerBackground(Color(.secondarySystemGroupedBackground), for: .widget)
        } else {
            Group {
                switch family {
                case .accessoryInline: inline
                default: rectangular
                }
            }
            .containerBackground(.clear, for: .widget)
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(entry.rows.enumerated()), id: \.element) { index, row in
                GlanceRowLine(row: row, entry: entry)
                    .font(entry.rows.count == 1 ? .headline : .footnote)
                    .fontWeight(index == 0 ? .semibold : .regular)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetAccentable()
    }

    private var inline: some View {
        let row = GlanceRowValue(row: entry.inline, entry: entry)
        return Label {
            row.inlineText
        } icon: {
            if let symbol = row.style?.symbol { Image(systemName: iconStyle.symbolName(for: symbol)) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
    }
}

/// What one At a glance row says: the newest Entry of its kind and how long ago it was.
private struct GlanceRowValue {
    let row: GlanceRow
    let entry: GlanceEntry

    private var glance: Glance { entry.glance }

    var latest: Entry? {
        switch row {
        case .lastFeed: glance.lastFeed
        case .breastfeed: glance.lastBreastfeed
        case .diaper: glance.lastDiaperChange
        case .sleep: glance.lastSleep
        case .bottle: glance.lastBottle
        case .pumping: glance.lastPumping
        case .babyName: nil
        }
    }

    var clock: WidgetClock { WidgetClock(latest) }

    var since: Date? {
        if case .since(let date) = clock { date } else { nil }
    }

    var time: Text {
        switch (clock, row) {
        case (.since(let date), .sleep): Text("Woke \(compactElapsed(since: date, now: entry.date)) ago")
        case (.since(let date), _): Text("\(compactElapsed(since: date, now: entry.date)) ago")
        case (.running, .sleep): Text("Asleep \(clock.text)")
        default: clock.text
        }
    }

    var style: KindStyle? {
        switch row {
        case .lastFeed: latest.map { $0.kind.style } ?? EntryKind.breastfeed.style
        case .breastfeed: EntryKind.breastfeed.style
        case .diaper: EntryKind.diaper.style
        case .sleep: EntryKind.sleep.style
        case .bottle: EntryKind.bottle.style
        case .pumping: EntryKind.pumping.style
        case .babyName: nil
        }
    }

    var side: Text? {
        guard row == .lastFeed || row == .breastfeed else { return nil }
        if clock.isRunning { return latest?.payload.runningBreast.map { Text($0.initial) } }
        return glance.nextSide.map { Text("Next \(Text($0.initial))") }
    }

    var contents: DiaperContents? {
        if row == .diaper, case .diaper(let diaper)? = latest?.payload { diaper.contents } else { nil }
    }

    var text: Text {
        side.map { Text("\(time) \(Text("(\($0))").fontWeight(.regular))") } ?? time
    }

    var inlineText: Text {
        guard row != .babyName else { return Text(entry.babyName ?? "") }
        return contents.map { Text("\(text) (\(Text($0.title)))") } ?? text
    }
}

private struct GlanceRowLine: View {
    @Environment(\.displayScale) private var displayScale
    let row: GlanceRow
    let entry: GlanceEntry

    var body: some View {
        let value = GlanceRowValue(row: row, entry: entry)
        if row == .babyName {
            Text(entry.babyName ?? "")
                .foregroundStyle(.secondary)
        } else {
            HStack(spacing: 4) {
                if let style = value.style {
                    KindIcon(asset: style.iconAsset, symbol: style.symbol, size: 14)
                }
                rowText(for: value)
            }
            .monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(Text(GlanceRow.caseDisplayRepresentations[row]?.title ?? "")), \(value.inlineText)"))
        }
    }

    // A ticking Text takes the full row. Asking for its ideal width can blank the widget.
    private func rowText(for value: GlanceRowValue) -> Text {
        guard let contents = value.contents else { return value.text }
        let renderer = ImageRenderer(
            content: DiaperGlyph(state: .init(contents), monochrome: .white)
                .backgroundStyle(.clear)
                .frame(width: 13, height: 13)
        )
        renderer.scale = displayScale
        guard let image = renderer.uiImage else { return value.inlineText }
        let glyph = Text(Image(uiImage: image)).baselineOffset(entry.rows.count == 1 ? -0.5 : -2)
        return Text("\(value.text) \(glyph)")
    }
}

#Preview(as: .systemSmall) {
    GlanceWidget()
} timeline: {
    GlanceEntry.preview
}
