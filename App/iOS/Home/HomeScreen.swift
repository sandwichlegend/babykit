import BabylogCore
import SwiftUI

struct HomeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.iconStyle) private var iconStyle
    @Environment(\.outfitLook) private var look
    @Environment(WindowState.self) private var window
    @Environment(\.windowLayout) private var layout
    @Environment(\.scenePhase) private var scenePhase
    let baby: Baby

    @State private var currentDay: Date?
    @State private var swipeCoordinator = SwipeCoordinator<EntryID>()

    var body: some View {
        let today = currentDay ?? Calendar.current.startOfDay(for: model.store.now)
        let snapshot = model.read(.empty) { try model.store.homeLog(for: baby.id) }
        if layout.mode == .wideTabs {
            wideHome(snapshot, today: today)
        } else {
            NavigationStack {
                log(snapshot, today: today)
                    .outfitBackground(.home)
                    .babyHeaderBar(baby) {
                        BabyHeaderActionButton(icon: "ui-settings", iconSize: 24, accessibilityLabel: "Settings", action: window.openSettings)
                    }
                    .centeredColumn()
            }
        }
    }

    private func wideHome(_ snapshot: HomeLogSnapshot, today: Date) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                HomeTopSlot(baby: baby, categories: activeCategories(snapshot)) {
                    window.arrangingQuickActions = true
                }
                .padding(.top, 12)
                HStack(alignment: .top, spacing: 0) {
                    log(snapshot, today: today)
                        .overlay(alignment: .bottom) { TimerBarOverlay() }
                        .containerRelativeFrame(.horizontal) { width, _ in width * (width < 1000 ? 0.52 : 0.565) }
                    WideHomeSummary(baby: baby)
                }
            }
            .outfitBackground(.home)
            .babyHeaderBar(baby)
            .goalDestinations(for: baby, in: window)
        }
    }

    private func activeCategories(_ snapshot: HomeLogSnapshot) -> [CustomCategory] {
        snapshot.categories
            .filter { $0.deletedAt == nil }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func log(_ snapshot: HomeLogSnapshot, today: Date) -> some View {
        let overlaps = model.read([]) { try model.store.overlappingSleepGroups(for: baby.id) }
        let hasContinuedRunning = model.read(false) {
            try model.store.runningEntries(for: baby.id).contains { $0.payload.isContinuedSideTimer }
        }
        let days = snapshot.days
        let summaries = snapshot.summaries
        let unitSystem = model.unitSystem
        let rowContext = HomeRowContext(
            baby: baby,
            customCategories: Dictionary(uniqueKeysWithValues: snapshot.categories.map { ($0.id, $0) }),
            unitSystem: unitSystem
        )
        return List {
            if layout.mode != .wideTabs {
                HomeTopSlot(baby: baby, categories: activeCategories(snapshot)) {
                    window.arrangingQuickActions = true
                }
            }

            if !overlaps.isEmpty {
                SleepOverlapReviewCard(groups: overlaps)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if days.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("No Entries yet")
                    } icon: {
                        AppIcon("ui-clipboard-list", size: 58)
                            .foregroundStyle(.secondary)
                    }
                } description: {
                    Text("Entries from the last 7 days show up here.")
                }
                .coversPrint()
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            ForEach(days) { day in
                let isToday = Calendar.current.isDate(day.day, inSameDayAs: today)
                let summary = summaries[day.day] ?? DaySummary()
                let summaryRows = DailySummaryRows.build(from: summary, unitSystem: unitSystem)
                let lastID = day.entries.last?.id
                Section {
                    VStack(spacing: 0) {
                        if !summaryRows.isEmpty {
                            if isToday, hasContinuedRunning {
                                TimelineView(.everyMinute) { _ in
                                    let liveSummary = model.read(summary) {
                                        try model.store.homeLog(for: baby.id).summaries[day.day] ?? summary
                                    }
                                    summaryList(day: day, summaryRows: DailySummaryRows.build(from: liveSummary, unitSystem: unitSystem))
                                }
                            } else {
                                summaryList(day: day, summaryRows: summaryRows)
                            }
                            if !day.entries.isEmpty {
                                HomeCardDivider(emphasized: true)
                            }
                        }

                        if let anchor = model.homeChapterAnchor {
                            HomeChapters(
                                day: day,
                                anchor: anchor,
                                opensStretchInProgress: isToday,
                                coordinator: swipeCoordinator
                            )
                            .id(ChaptersScope(baby: baby.id, anchor: anchor))
                        } else {
                            ForEach(day.entries) { entry in
                                HomeEntryRow(entry: entry, dayKey: day.day.dayKey, coordinator: swipeCoordinator)
                                if entry.id != lastID {
                                    HomeCardDivider()
                                        .padding(.leading, model.logListStyle.titleInset)
                                }
                            }
                        }
                    }
                    .homeCard()
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                    .padding(.bottom, 14)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    DaySectionHeader(day: day.day, today: today)
                        .padding(.horizontal, layout.mode == .wideTabs ? 0 : 20)
                }
                .listSectionMargins(.horizontal, 0)
            }
        }
        .id(model.logListStyle)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            currentDay = Calendar.current.startOfDay(for: model.store.now)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { currentDay = Calendar.current.startOfDay(for: model.store.now) }
        }
        #if targetEnvironment(simulator)
        .accessibilityIdentifier("home.seed.\(SampleSeeding.launchSeed ?? "none")")
        #endif
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .preservesScrollOffset(for: .home, babyID: baby.id)
        .onScrollPhaseChange { _, phase in
            if phase == .interacting, swipeCoordinator.openRowID != nil {
                swipeCoordinator.openRowID = nil
            }
        }
        .onChange(of: model.logListStyle) { swipeCoordinator.openRowID = nil }
        .onChange(of: model.homeChapterAnchor) { swipeCoordinator.openRowID = nil }
        .onChange(of: baby.id) { swipeCoordinator.openRowID = nil }
        .scrollContentBackground(.hidden)
        .tint(look.brand)
        .environment(\.entryRowStyle, model.logListStyle)
        .environment(\.entryMarks, model.entryMarks(for: days))
        .environment(\.homeRowContext, rowContext)
        .environment(\.overlappingSleepIDs, Set(overlaps.flatMap(\.entryIDs)))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                UndoDeleteBanner()
                    .animation(.default, value: model.recentDeletion)
                TimerBarSpacer()
            }
        }
    }

    private func summaryList(day: DayEntries, summaryRows: [SummaryLine]) -> some View {
        VStack(spacing: 0) {
            ForEach(summaryRows) { row in
                HStack(spacing: 8) {
                    KindIcon(asset: row.iconAsset, symbol: row.symbol, tint: row.tint, size: 22, badge: true)
                    Text(row.label)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    row.value
                        .font(.subheadline.monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .accessibilityIdentifier("home.summary.\(day.day.dayKey).\(row.id)")
                }
                .padding(.vertical, 4)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }
}

private struct WideHomeSummary: View {
    @Environment(AppModel.self) private var model
    let baby: Baby

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let summary = model.read(nil) { try model.store.last24Hours(for: baby.id) }
            List {
                DataGoalsSection(baby: baby)
                if let summary {
                    DesignListRow { Last24HoursCard(summary: summary, unitSystem: model.unitSystem) }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }
}

/// The Baby's overlapping Sleeps, each a button into its editor. Nothing here changes a Sleep: the card leaves once a
/// Member's edit or delete removes the overlap.
private struct SleepOverlapReviewCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openEntryEditor) private var openEntryEditor
    let groups: [SleepOverlapGroup]

    var body: some View {
        let count = groups.reduce(0) { $0 + $1.entries.count }
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                AppIcon("ui-alert-triangle", size: 20)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Overlapping Sleeps to review")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("\(count) Sleeps share time. Open one to fix its times or delete it.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            ForEach(groups) { group in
                HomeCardDivider(emphasized: true)
                ForEach(group.entries) { entry in
                    if entry.id != group.entries.first?.id {
                        HomeCardDivider()
                            .padding(.leading, 16)
                    }
                    row(entry)
                }
            }
        }
        .homeCard()
        .accessibilityIdentifier("home.sleepOverlaps")
    }

    private func row(_ entry: Entry) -> some View {
        Button {
            openEntryEditor(.editing(entry))
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    span(of: entry)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                    Text("Logged by \(model.name(of: entry.loggedBy))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens this Sleep to fix its times or delete it")
        .accessibilityIdentifier("home.sleepOverlap.\(entry.id.rawValue)")
    }

    private func span(of entry: Entry) -> Text {
        let format = Date.FormatStyle.dateTime.weekday(.abbreviated).hour().minute()
        guard case .sleep(let sleep) = entry.payload else { return Text(entry.startedAt, format: format) }
        let start = Text(sleep.start, format: format)
        guard let end = sleep.end else { return Text("\(start) – Running") }
        return Text("\(start) – \(Text(end, format: format))")
    }
}

/// Whose day and which split a `HomeChapters` shows. Its open stretches start fresh when either changes.
private struct ChaptersScope: Hashable {
    let baby: BabyID
    let anchor: ChapterAnchor
}

/// One Entry on Home in the Member's Log list style: tap to edit, swipe to delete.
struct HomeEntryRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openEntryEditor) private var openEntryEditor
    @Environment(\.entryRowStyle) private var rowStyle

    let entry: Entry
    let dayKey: String
    let coordinator: SwipeCoordinator<EntryID>
    var indent: CGFloat = 0
    var band: Color = .clear

    var body: some View {
        SwipeToDeleteRow(
            id: entry.id,
            coordinator: coordinator,
            accessibilityID: "home.entry.\(dayKey)",
            onTap: { openEntryEditor(.editing(entry)) },
            onDelete: model.permissions.canDelete(entry) ? { model.delete(entry) } : nil,
            content: {
                EntryRow(entry: entry)
                    .padding(insets)
                    .background(band)
            }
        )
    }

    private var insets: EdgeInsets {
        var insets = rowStyle.rowInsets
        insets.leading += indent
        return insets
    }
}

extension Date {
    var dayKey: String {
        formatted(Date.ISO8601FormatStyle(timeZone: Calendar.current.timeZone).year().month().day())
    }
}

private struct DaySectionHeader: View {
    @Environment(\.windowLayout) private var layout
    let day: Date
    let today: Date

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            title
                .font(layout.mode == .wideTabs ? .title2.bold() : .headline)
                .coversPrint()
                .foregroundStyle(Color.primary)
            Spacer()
            if recentTitle != nil {
                Text(day, format: .dateTime.weekday(.wide).month(layout.mode == .wideTabs ? .wide : .abbreviated).day())
                    .font(layout.mode == .wideTabs ? .subheadline : .caption)
                    .coversPrint()
                    .foregroundStyle(Color.primary.opacity(0.68))
            }
        }
        .textCase(nil)
    }

    private var title: Text {
        recentTitle ?? Text(day, format: .dateTime.weekday(.wide).month().day())
    }

    private var recentTitle: Text? {
        let calendar = Calendar.current
        if calendar.isDate(day, inSameDayAs: today) { return Text("Today") }
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return nil }
        return calendar.isDate(day, inSameDayAs: yesterday) ? Text("Yesterday") : nil
    }
}

private enum DailySummaryRows {
    static func build(from summary: DaySummary, unitSystem: UnitSystem) -> [SummaryLine] {
        var rows: [SummaryLine] = []

        if summary.breastfeeds > 0 {
            let value: Text = if summary.breastfeedDuration > 0 {
                Text("\(Text(summary.breastfeeds.formatted()).fontWeight(.semibold)) \(Text("· \(summary.breastfeedDuration.minutesText)").foregroundStyle(.secondary))")
            } else {
                Text(summary.breastfeeds.formatted()).fontWeight(.semibold)
            }
            rows.append(SummaryLine(id: "breastfeed", kind: .breastfeed, value: value))
        }

        if summary.bottleFeeds > 0 {
            let value: Text = if let volume = summary.bottleVolume {
                Text("\(Text(summary.bottleFeeds.formatted()).fontWeight(.semibold)) \(Text("· \(unitSystem.formatted(volume))").foregroundStyle(.secondary))")
            } else {
                Text(summary.bottleFeeds.formatted()).fontWeight(.semibold)
            }
            rows.append(SummaryLine(id: "bottle", kind: .bottle, value: value))
        }

        if summary.diaperChanges > 0 {
            let value = Text(
                "\(Text(summary.wetDiapers.formatted()).fontWeight(.semibold)) \(Text("wet ·").foregroundStyle(.secondary)) \(Text(summary.dirtyDiapers.formatted()).fontWeight(.semibold)) \(Text("dirty ·").foregroundStyle(.secondary)) \(Text(summary.bothDiapers.formatted()).fontWeight(.semibold)) \(Text("mixed").foregroundStyle(.secondary))"
            )
            rows.append(SummaryLine(id: "diaper", kind: .diaper, value: value))
        }

        if summary.sleep > 0 {
            let value: Text = if summary.sleepCount > 0 {
                Text("\(Text(summary.sleepCount.formatted()).fontWeight(.semibold)) \(Text("· \(summary.sleep.minutesText)").foregroundStyle(.secondary))")
            } else {
                Text(summary.sleep.minutesText).fontWeight(.semibold)
            }
            rows.append(SummaryLine(id: "sleep", kind: .sleep, value: value))
        }

        if summary.pumpingSessions > 0 {
            let value: Text = if let volume = summary.pumpedVolume {
                Text("\(Text(summary.pumpingSessions.formatted()).fontWeight(.semibold)) \(Text("· \(unitSystem.formatted(volume))").foregroundStyle(.secondary))")
            } else {
                Text(summary.pumpingSessions.formatted()).fontWeight(.semibold)
            }
            rows.append(SummaryLine(id: "pumping", kind: .pumping, value: value))
        }

        if summary.measurements > 0 {
            rows.append(SummaryLine(id: "measurement", kind: .measurement, value: Text(summary.measurements.formatted()).fontWeight(.semibold)))
        }

        for custom in summary.custom where custom.count > 0 {
            let category = custom.category
            let style = category.style
            let detail: String? = if category.tracksNumber, let total = custom.totalValue {
                category.formatted(total)
            } else if category.mode == .timed, custom.duration > 0 {
                custom.duration.minutesText
            } else {
                nil
            }
            let value: Text = if let detail {
                Text("\(Text(custom.count.formatted()).fontWeight(.semibold)) \(Text("· \(detail)").foregroundStyle(.secondary))")
            } else {
                Text(custom.count.formatted()).fontWeight(.semibold)
            }
            rows.append(
                SummaryLine(
                    id: "custom-\(category.id.rawValue)",
                    label: category.name,
                    symbol: style.symbol,
                    iconAsset: style.iconAsset,
                    tint: style.tint,
                    value: value
                )
            )
        }

        return rows
    }
}

private struct SummaryLine: Identifiable {
    let id: String
    let label: String
    let symbol: String
    let iconAsset: String?
    let tint: Color
    let value: Text

    init(id: String, kind: EntryKind, value: Text) {
        self.id = id
        self.label = String(localized: kind.style.shortTitle)
        self.symbol = kind.style.symbol
        self.iconAsset = kind.style.iconAsset
        self.tint = kind.style.tint
        self.value = value
    }

    init(id: String, label: String, symbol: String, iconAsset: String?, tint: Color, value: Text) {
        self.id = id
        self.label = label
        self.symbol = symbol
        self.iconAsset = iconAsset
        self.tint = tint
        self.value = value
    }
}
