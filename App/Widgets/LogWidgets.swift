import AppIntents
import BabylogCore
import SwiftUI
import WidgetKit

/// The Log widget's configuration. It keeps the name every widget used before, because a placed widget
/// saves its configuration under its intent's name and Edit Widget shows only that intent's parameters.
struct SelectBabyIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a Baby and buttons"
    static let description = IntentDescription("The Baby this widget logs for, and its Quick actions in order. Medium shows the first 6, Large the first 9.")

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    @Parameter(title: "Use Quick actions", description: "Follow the order in BabyKit.", default: false)
    var useQuickActions: Bool

    @Parameter(title: "Activities", default: QuickActionEntity.defaults, size: [.systemMedium: .init(min: 0, max: 6), .systemLarge: .init(min: 0, max: 9)])
    var actions: [QuickActionEntity]?

    @Parameter(title: "Tap", default: .logNow)
    var tap: LogWidgetTap?

    @Parameter(title: "Diaper", description: "What the Diaper change button logs.", default: .wet)
    var diaper: DiaperTypeOption

    @Parameter(title: "Bottle amount", description: "Leave empty to log the last Bottle feed's amount.")
    var bottle: BottleAmountEntity?

    /// Saved by widgets placed while Bottle amount offered every volume unit. Read, never shown.
    @Parameter(title: "Bottle amount")
    var bottleAmount: Measurement<UnitVolume>?

    /// Saved by widgets placed while Edit Widget offered one amount for every counted Custom activity. Read, never shown,
    /// so a counted activity without one opens the editor.
    @Parameter(title: "Custom amount")
    var customAmount: Double?

    @Parameter(title: "Today’s times", default: .clock)
    var times: LogTimes

    init() {}

    /// Glance widgets placed before the Log widget had its own Quick actions still use this intent, and come in sizes the Log widget doesn't.
    static var parameterSummary: some ParameterSummary {
        When(widgetFamily: .oneOf, [.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline]) {
            Summary("\(\.$baby)")
        } otherwise: {
            When(widgetFamily: .equalTo, .systemLarge) {
                When(\.$useQuickActions, .equalTo, true) {
                    Summary("\(\.$baby)") {
                        \.$useQuickActions
                        \.$tap
                        \.$diaper
                        \.$bottle
                        \.$times
                    }
                } otherwise: {
                    Summary("\(\.$baby)") {
                        \.$useQuickActions
                        \.$actions
                        \.$tap
                        \.$diaper
                        \.$bottle
                        \.$times
                    }
                }
            } otherwise: {
                When(\.$useQuickActions, .equalTo, true) {
                    Summary("\(\.$baby)") {
                        \.$useQuickActions
                        \.$tap
                        \.$diaper
                        \.$bottle
                    }
                } otherwise: {
                    Summary("\(\.$baby)") {
                        \.$useQuickActions
                        \.$actions
                        \.$tap
                        \.$diaper
                        \.$bottle
                    }
                }
            }
        }
    }

    func settings(for actions: [QuickAction]) -> [QuickAction: ActivityWidgetSetting] {
        var settings: [QuickAction: ActivityWidgetSetting] = [:]
        for action in actions {
            switch action {
            case .breastfeed: settings[action] = .breastfeed
            case .pumping: settings[action] = .pumping
            case .sleep: settings[action] = .sleep
            case .diaper: settings[action] = .diaper(diaper.setting)
            case .bottle: settings[action] = .bottle(amount: BottleAmountEntity.amount(chosen: bottle, saved: bottleAmount))
            case .custom(let id): settings[action] = .custom(id, quantity: customAmount)
            case .dose(let id): settings[action] = .dose(id)
            case .measurement, .note: break
            }
        }
        return settings
    }
}

enum LogWidgetTap: String, AppEnum {
    case logNow
    case openEditor

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Tap"
    static let caseDisplayRepresentations: [LogWidgetTap: DisplayRepresentation] = [
        .logNow: "Logs now",
        .openEditor: "Opens editor",
    ]
}

struct QuickActionEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Quick action"
    static let defaultQuery = QuickActionQuery()
    static let defaults = LogWidgetActions.defaultSet.map { QuickActionEntity($0, choices: .builtIn) }

    let action: QuickAction
    let title: LocalizedStringResource
    let symbol: String

    var id: String { action.storageKey }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: title, image: .init(systemName: symbol))
    }

    init(_ action: QuickAction, choices: QuickActionChoices) {
        let style = action.kind.style
        self.action = action
        if case .custom(let id) = action, let category = choices.categories[id] {
            title = "\(category.name)"
            symbol = category.style.symbol
        } else if case .dose(let id) = action, let medication = choices.medications[id] {
            title = "\(medication.name)"
            symbol = medication.style.symbol
        } else {
            title = style.title
            symbol = style.symbol
        }
    }
}

struct QuickActionChoices {
    static let builtIn = QuickActionChoices(categories: [:], medications: [:])

    let categories: [CustomCategoryID: CustomCategory]
    let medications: [MedicationID: Medication]

    @MainActor
    static func load() throws -> QuickActionChoices {
        let store = try BabyLog.forReading()
        return try load(from: store, families: store.families().map(\.id))
    }

    @MainActor
    static func forWidget(_ chosen: BabyEntity?) throws -> QuickActionChoices {
        let store = try BabyLog.forReading()
        let family = try store.widgetBaby(chosen)?.familyID
        return try load(from: store, families: family.map { [$0] } ?? [])
    }

    @MainActor
    private static func load(from store: BabyLog, families: [FamilyID]) throws -> QuickActionChoices {
        let categories = try families.flatMap { try store.customCategories(in: $0) }
        let medications = try families.flatMap { try store.medications(in: $0, includeArchived: true) }
        return QuickActionChoices(
            categories: Dictionary(categories.map { ($0.id, $0) }) { first, _ in first },
            medications: Dictionary(medications.map { ($0.id, $0) }) { first, _ in first }
        )
    }

    var customAndDoses: [QuickAction] {
        let custom = categories.values
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { QuickAction.custom($0.id) }
        let doses = medications.values
            .filter { !$0.isArchived }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { QuickAction.dose($0.id) }
        return custom + doses
    }
}

struct QuickActionQuery: EntityQuery {
    @IntentParameterDependency<SelectBabyIntent>(\.$baby)
    var widget

    @MainActor
    func entities(for identifiers: [String]) async throws -> [QuickActionEntity] {
        let choices = try QuickActionChoices.load()
        return identifiers.compactMap(QuickAction.init(storageKey:)).map { QuickActionEntity($0, choices: choices) }
    }

    @MainActor
    func suggestedEntities() async throws -> [QuickActionEntity] {
        let choices = try QuickActionChoices.forWidget(widget?.baby)
        return (LogWidgetActions.defaultSet + choices.customAndDoses).map { QuickActionEntity($0, choices: choices) }
    }
}

struct LogWidgetEntry: TimelineEntry {
    let date: Date
    let status: BabyStatus?
    let actions: [QuickAction]
    var hasSelection = false
    var tap: LogWidgetTap = .logNow
    var times: LogTimes = .clock
}

struct LogWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LogWidgetEntry {
        LogWidgetEntry(date: .now, status: .preview, actions: Array(LogWidgetActions.defaultSet.prefix(6)))
    }

    func snapshot(for configuration: SelectBabyIntent, in context: Context) async -> LogWidgetEntry {
        context.isPreview ? placeholder(in: context) : await entry(for: configuration, family: context.family)
    }

    func timeline(for configuration: SelectBabyIntent, in context: Context) async -> Timeline<LogWidgetEntry> {
        let entry = await entry(for: configuration, family: context.family)
        var entries = [entry]
        if var status = entry.status, let logged = status.logged, status.activities.values.contains(where: { $0.latestEntryID == logged.entry }) {
            status.logged = nil
            entries.append(LogWidgetEntry(date: logged.hideCheckmark(after: entry.date), status: status, actions: entry.actions, tap: entry.tap, times: entry.times))
        }
        return Timeline(entries: entries, policy: .after(BabyStatusEntry.midnight(after: entry.date)))
    }

    @MainActor
    private func entry(for configuration: SelectBabyIntent, family: WidgetFamily) -> LogWidgetEntry {
        do {
            let store = try BabyLog.forReading()
            guard let baby = try store.widgetBaby(configuration.baby) else {
                return LogWidgetEntry(date: .now, status: nil, actions: [], hasSelection: configuration.baby != nil)
            }
            var status = try BabyStatus.load(baby, from: store)
            let actions = LogWidgetActions.shown(
                chosen: configuration.useQuickActions ? status.quickActions : configuration.actions?.map(\.action),
                categories: status.liveCategories,
                medications: status.liveMedications,
                capacity: family == .systemLarge ? 9 : 6
            )
            for (action, setting) in configuration.settings(for: actions) {
                status.activities[action] = try store.activityWidget(setting, for: baby.id)
            }
            return LogWidgetEntry(date: .now, status: status, actions: actions, tap: configuration.tap ?? .logNow, times: configuration.times)
        } catch {
            return LogWidgetEntry(date: .now, status: nil, actions: [], hasSelection: configuration.baby != nil)
        }
    }
}

struct LogWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "log", intent: SelectBabyIntent.self, provider: LogWidgetProvider()) { entry in
            LogWidgetView(entry: entry)
                .environment(\.iconStyle, IconStyle.current())
        }
        .configurationDisplayName("Log anything")
        .description("Buttons for the Quick actions you choose. The large size adds the recent log.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct HistoryWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "history", intent: ChooseBabyIntent.self, provider: BabyStatusProvider()) { entry in
            HistoryWidgetView(entry: entry)
                .environment(\.iconStyle, IconStyle.current())
        }
        .configurationDisplayName("Recent log")
        .description("The Baby's latest Entries, by day, with any timer running.")
        .supportedFamilies([.systemLarge])
    }
}

private struct LogWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LogWidgetEntry

    var body: some View {
        if let status = entry.status {
            let columns = entry.actions.count == 4 ? 2 : min(max(entry.actions.count, 1), 3)
            let rows = entry.actions.chunks(of: columns)
            VStack(alignment: .leading, spacing: 8) {
                if status.showsName {
                    BabyName(status: status)
                }
                tiles(rows, columns: columns, status: status, font: columns == 3 ? .caption : .footnote)
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    .frame(maxHeight: family == .systemLarge ? CGFloat(rows.count) * 58 : .infinity)
                if family == .systemLarge {
                    Divider()
                    LogList(status: status, times: entry.times, adds: false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetSurface(status.surface, art: status.showsName)
        } else {
            NoBabyText(hasSelection: entry.hasSelection)
                .containerBackground(Color(.secondarySystemGroupedBackground), for: .widget)
        }
    }
}

private extension LogWidgetView {
    func tiles(_ rows: [[QuickAction]], columns: Int, status: BabyStatus, font: Font) -> some View {
        Grid(horizontalSpacing: 7, verticalSpacing: 7) {
            ForEach(rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { action in
                        ActionTile(action: action, status: status, tap: entry.tap, font: font)
                    }
                    ForEach(row.count..<columns, id: \.self) { _ in
                        Color.clear
                    }
                }
            }
        }
    }
}

private struct HistoryWidgetView: View {
    let entry: BabyStatusEntry

    var body: some View {
        if let status = entry.status {
            VStack(alignment: .leading, spacing: 8) {
                if status.showsName {
                    BabyName(status: status)
                }
                if !status.running.isEmpty {
                    RunningHeader(status: status)
                }
                LogList(status: status, times: entry.times, adds: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetSurface(status.surface, art: true)
        } else {
            NoBabyText(hasSelection: entry.hasSelection)
                .containerBackground(Color(.secondarySystemGroupedBackground), for: .widget)
        }
    }
}

private struct BabyName: View {
    let status: BabyStatus

    var body: some View {
        Text(status.baby.name)
            .font(.headline)
            .foregroundStyle(status.surface.nameColor)
            .lineLimit(1)
    }
}

private struct ActionTile: View {
    let action: QuickAction
    let status: BabyStatus
    let tap: LogWidgetTap
    let font: Font

    private enum Tap {
        case command(ActivityWidgetState)
        case editor
    }

    private var resolved: Tap {
        guard let state = status.activities[action] else { return .editor }
        switch state.command {
        case .start, .startSide, .switchSide, .end: return .command(state)
        case .log: return tap == .logNow ? .command(state) : .editor
        case .openEditor: return .editor
        }
    }

    var body: some View {
        let style = status.style(of: action)
        switch resolved {
        case .command(let state):
            let running = state.clock.isRunning
            Button(intent: WidgetCommandIntent(state.command, latestEntryID: state.latestEntryID, baby: status.baby)) {
                label(style, running: running, verb: verb(state))
                    .flashesLog(status.flash(state, command: state.command), saying: true)
                    .widgetPad(style.tint, solid: running)
            }
            .buttonStyle(.plain)
        case .editor:
            Link(destination: AppLink.newEntry(action, status.babyID).url) {
                label(style, running: false, verb: ("ui-plus", Text("Add")))
                    .widgetPad(style.tint, solid: false)
            }
        }
    }

    private func label(_ style: KindStyle, running: Bool, verb: (icon: String, text: Text)) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                WidgetGlyph(style: style, size: 16, tint: running ? .white : nil)
                    .frame(width: 16)
                Text(action == .measurement ? "Measure" : style.shortTitle)
                    .fontWeight(.semibold)
            }
            HStack(spacing: 4) {
                AppIcon(verb.icon, size: 16)
                    .frame(width: 16)
                if running {
                    TickingText(text: verb.text, widest: Text(verbatim: "0:00:00"))
                        .opacity(0.88)
                } else {
                    verb.text
                        .opacity(0.88)
                }
            }
        }
        .font(font)
        .monospacedDigit()
        .lineLimit(1)
        .foregroundStyle(running ? Color.white : Color.primary)
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private func verb(_ state: ActivityWidgetState) -> (icon: String, text: Text) {
        switch state.command {
        case .end(let kind):
            let icon = kind.keepsStoppedControls ? "ui-pause" : "ui-stop"
            if case .running(let reading) = state.clock { return (icon, WidgetClock.running(reading).text) }
            return (icon, kind.keepsStoppedControls ? Text("Pause") : Text("Stop"))
        case .start, .switchSide:
            return ("ui-play", Text("Start"))
        case .startSide(let breast):
            return ("ui-play", Text("Start \(Text(breast.initial))"))
        case .log(let log):
            switch log {
            case .diaper(let contents): return ("ui-plus", Text(contents.title))
            case .bottle(let amount): return ("ui-plus", Text(status.units.formatted(amount)))
            case .custom(let id, let value):
                if let value, let category = status.categories[id] { return ("ui-plus", Text(category.formatted(value))) }
                return ("ui-plus", Text("Log"))
            case .dose(let id, let amount):
                if let medication = status.medications[id] { return ("ui-plus", Text(medication.unit.formatted(amount))) }
                return ("ui-plus", Text("Log"))
            }
        case .openEditor:
            return ("ui-plus", Text("Add"))
        }
    }
}

private struct RunningHeader: View {
    let status: BabyStatus

    var body: some View {
        ViewThatFits(in: .horizontal) {
            pills(titled: true)
            pills(titled: false)
        }
    }

    private func pills(titled: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(status.running) { entry in
                let style = status.style(of: entry.payload.quickAction)
                HStack(spacing: 0) {
                    Link(destination: AppLink.editEntry(entry.id, status.babyID).url) {
                        HStack(spacing: 4) {
                            WidgetGlyph(style: style, size: 13)
                            if titled {
                                status.summary(of: entry).title.fixedSize()
                            }
                            if let reading = TimerReading(entry.payload) {
                                let elapsed = WidgetClock.running(reading).text
                                TickingText(text: elapsed, widest: Text(verbatim: "00:00:00"))
                                    .monospacedDigit()
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                        .padding(.leading, 9)
                        .frame(minHeight: 28)
                        .contentShape(.rect)
                    }
                    WidgetStopButton(entry: entry, status: status)
                }
                .background(style.tint.opacity(0.15), in: .capsule)
            }
        }
    }
}

private struct LogList: View {
    static let lineBudget = 16

    let status: BabyStatus
    let times: LogTimes
    let adds: Bool

    private var shown: [DayEntries] {
        var lines = 0
        var result: [DayEntries] = []
        for day in status.days {
            let room = Self.lineBudget - lines - 1
            guard room > 0 else { break }
            let entries = Array(day.entries.prefix(room))
            result.append(DayEntries(day: day.day, entries: entries))
            lines += 1 + entries.count
        }
        return result
    }

    var body: some View {
        if status.days.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                header(Calendar.current.startOfDay(for: .now), first: true)
                Text("Nothing logged in the last 7 days")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            FittingLines(spacing: 4) {
                ForEach(shown) { day in
                    header(day.day, first: day.id == shown.first?.id)
                        .layoutValue(key: DayTitleLine.self, value: true)
                    ForEach(day.entries) { entry in
                        Link(destination: AppLink.editEntry(entry.id, status.babyID).url) {
                            LogRow(entry: entry, status: status, relative: times == .relative && Calendar.current.isDateInToday(day.day))
                        }
                    }
                }
            }
        }
    }

    private func header(_ day: Date, first: Bool) -> some View {
        HStack {
            DayTitle(day: day)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if adds, first {
                Link(destination: AppLink.chooseNewEntry(status.babyID).url) {
                    AppIcon("ui-plus", size: 20)
                        .foregroundStyle(status.surface == .standard ? Color.accentColor : status.surface.nameColor)
                        .frame(width: 28, height: 22)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Add an Entry")
            }
        }
    }
}

private struct DayTitleLine: LayoutValueKey {
    static let defaultValue = false
}

private struct FittingLines: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let heights = fitting(subviews, width: proposal.width, height: proposal.height ?? .infinity)
        return CGSize(width: proposal.replacingUnspecifiedDimensions().width, height: heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = fitting(subviews, width: bounds.width, height: bounds.height)
        var y = bounds.minY
        for (index, subview) in subviews.enumerated() {
            guard index < heights.count else {
                subview.place(at: CGPoint(x: bounds.minX, y: bounds.maxY + 10_000), proposal: .zero)
                continue
            }
            subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: heights[index]))
            y += heights[index] + spacing
        }
    }

    private func fitting(_ subviews: Subviews, width: CGFloat?, height: CGFloat) -> [CGFloat] {
        var heights: [CGFloat] = []
        var used: CGFloat = 0
        for subview in subviews {
            let line = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            let next = used + (heights.isEmpty ? 0 : spacing) + line
            guard next <= height + 0.5 else { break }
            heights.append(line)
            used = next
        }
        if let last = heights.indices.last, subviews[last][DayTitleLine.self] {
            heights.removeLast()
        }
        return heights
    }
}

private struct DayTitle: View {
    let day: Date

    var body: some View {
        if Calendar.current.isDateInToday(day) {
            Text("Today")
        } else if Calendar.current.isDateInYesterday(day) {
            Text("Yesterday")
        } else {
            Text(day, format: .dateTime.weekday(.wide).month().day())
        }
    }
}

private struct LogRow: View {
    let entry: Entry
    let status: BabyStatus
    let relative: Bool

    var body: some View {
        let style = status.style(of: entry.payload.quickAction)
        let summary = status.summary(of: entry)
        HStack(spacing: 8) {
            WidgetGlyph(style: style, size: 14)
                .frame(width: 18)
            if let detail = summary.detail {
                Text("\(summary.title.fontWeight(.semibold)) \(detail.foregroundStyle(.secondary))")
            } else {
                summary.title.fontWeight(.semibold)
            }
            Spacer(minLength: 4)
            Group {
                if relative {
                    TickingText(text: Text("\(compactElapsed(since: entry.startedAt)) ago"), widest: Text("\(Text(verbatim: "00h 00m")) ago"), alignment: .trailing)
                } else {
                    Text(entry.startedAt, format: .dateTime.hour().minute())
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .layoutPriority(1)
        }
        .font(.footnote)
        .monospacedDigit()
        .lineLimit(1)
        .foregroundStyle(Color.primary)
    }
}

#Preview(as: .systemMedium) {
    LogWidget()
} timeline: {
    LogWidgetEntry(date: .now, status: .preview, actions: Array(LogWidgetActions.defaultSet.prefix(6)))
}

#Preview(as: .systemLarge) {
    HistoryWidget()
} timeline: {
    BabyStatusEntry(date: .now, status: .preview)
}

private extension Array {
    func chunks(of size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
