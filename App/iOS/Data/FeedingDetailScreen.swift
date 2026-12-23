import BabylogCore
import SwiftUI

/// A feeding kind's daily chart, stats over the range, and every Entry of it ever logged, drawn as a timeline.
struct FeedingDetailScreen: View {
    @Environment(AppModel.self) private var model
    let baby: Baby
    let kind: FeedingDetailKind

    @State private var expandedNotes: Set<EntryID> = []

    var body: some View {
        @Bindable var model = model
        TimelineView(.everyMinute) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker("Days", selection: $model.dataChartRange) {
                            ForEach(ChartRange.allCases, id: \.self) { range in
                                Text("\(range.rawValue) days").tag(range)
                            }
                        }
                        .pickerStyle(.segmented)
                        if let charts = model.read(nil, { try model.store.dailyCharts(for: baby.id, range: model.dataChartRange) }),
                            let card = FeedingChartCard(
                                kind: kind, charts: charts, unitSystem: model.unitSystem, placement: .detailPage,
                                goalOverlays: { subject, measure, days in
                                    model.read([]) { try model.store.goalChartOverlays(for: baby.id, subject: subject, measure: measure, days: days) }
                                }
                            )
                        {
                            card
                        }
                    }
                    .padding(.horizontal)
                    content
                }
                .padding(.bottom)
            }
            .outfitGround(.data)
        }
        .navigationTitle(Text(kind.entryKind.style.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
    }

    @ViewBuilder private var content: some View {
        switch kind {
        case .breastfeed:
            if let log = model.read(nil, { try model.store.breastfeedLog(for: baby.id, range: model.dataChartRange) }) {
                summary(
                    stats: [
                        Stat(id: "feeds", title: "Feeds", value: log.stats.feeds.formatted()),
                        Stat(id: "average", title: "Avg / feed", value: log.stats.averageDuration.map(durationText) ?? "—"),
                        Stat(id: "longest", title: "Longest", value: log.stats.longestDuration.map(durationText) ?? "—"),
                        sidesStat(left: log.stats.leftTotal, right: log.stats.rightTotal),
                    ])
                feedTimeline(log.days, axis: .duration(log.scaleMax), widestValues: [durationText(widestDuration)]) { row in
                    BreastfeedLines(content: row.content, scaleMax: log.scaleMax)
                }
            }
        case .bottle:
            if let log = model.read(nil, { try model.store.bottleLog(for: baby.id, range: model.dataChartRange) }) {
                let contents = Set(log.days.flatMap(\.rows).map(\.contents))
                summary(
                    stats: [
                        Stat(id: "feeds", title: "Feeds", value: log.stats.feeds.formatted()),
                        Stat(id: "average", title: "Avg / feed", value: log.stats.averageVolume.map { model.unitSystem.formatted($0) } ?? "—"),
                        Stat(id: "largest", title: "Largest", value: log.stats.largestVolume.map { model.unitSystem.formatted($0) } ?? "—"),
                    ],
                    legend: contents.contains(where: { $0 != nil })
                        ? (BottleContents.allCases.map(Optional.some) + [nil]).filter(contents.contains).map { (AnyShapeStyle($0.color), $0.title) } : []
                )
                feedTimeline(
                    log.days, axis: .volume(log.scaleMaxMilliliters, unit: model.unitSystem.volume),
                    widestValues: [model.unitSystem.formatted(widestVolume)]
                ) { row in
                    BottleLine(row: row, scaleMax: log.scaleMaxMilliliters, unitSystem: model.unitSystem)
                }
            }
        case .pumping:
            if let log = model.read(nil, { try model.store.pumpingLog(for: baby.id, range: model.dataChartRange) }) {
                summary(
                    stats: [
                        Stat(id: "sessions", title: "Sessions", value: log.stats.sessions.formatted()),
                        Stat(id: "average", title: "Avg \(model.unitSystem.volume.symbol)", value: log.stats.averageVolume.map { model.unitSystem.formatted($0) } ?? "—"),
                        Stat(id: "time", title: "Avg time", value: log.stats.averageDuration.map(durationText) ?? "—"),
                        Stat(
                            id: "largest", title: "Largest",
                            value: log.stats.largestVolume.map { model.unitSystem.formatted($0) } ?? log.stats.longestDuration.map(durationText) ?? "—"
                        ),
                    ],
                    legend: PumpingBreast.allCases.map { (AnyShapeStyle($0.color), $0.title) }
                )
                feedTimeline(
                    log.days,
                    axis: log.volumeScaleMaxMilliliters > 0
                        ? .volume(log.volumeScaleMaxMilliliters, unit: model.unitSystem.volume) : .duration(log.durationScaleMax),
                    widestValues: [model.unitSystem.formatted(widestVolume), durationText(widestDuration)]
                ) { row in
                    PumpingLines(
                        row: row, volumeScaleMax: log.volumeScaleMaxMilliliters, durationScaleMax: log.durationScaleMax, unitSystem: model.unitSystem)
                }
            }
        }
    }

    private func summary(stats: [Stat], legend: [(color: AnyShapeStyle, title: LocalizedStringResource)] = []) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            StatsStrip(stats: stats)
            if !legend.isEmpty { ColorLegend(items: legend) }
        }
        .padding(.horizontal)
        .padding(.vertical, 16)
    }

    private func sidesStat(left: TimeInterval, right: TimeInterval) -> Stat {
        guard left + right > 0 else { return Stat(id: "sides", title: "L vs R", value: "—") }
        let leftPercent = Int((left / (left + right) * 100).rounded())
        let percent = { (value: Int) in (Double(value) / 100).formatted(.percent.precision(.fractionLength(0))) }
        return Stat(
            id: "sides", title: "L vs R",
            value: "\(percent(leftPercent)) · \(percent(100 - leftPercent))",
            detail: String(localized: "L \(durationText(left)) · R \(durationText(right))", comment: "Each Side's total time, such as L 4h 20m · R 3h 10m"),
            accessibilityValue: String(localized: "Left \(durationText(left)), Right \(durationText(right))")
        )
    }

    private func feedTimeline<Row: FeedLogRow, Lines: View>(
        _ days: [FeedLogDay<Row>], axis: TimelineAxis, widestValues: [String], @ViewBuilder lines: @escaping (Row) -> Lines
    ) -> some View {
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
            ForEach(days) { day in
                Section {
                    ForEach(day.rows) { row in
                        TimelineRow(
                            startedAt: row.startedAt,
                            notes: row.notes,
                            isExpanded: expandedNotes.contains(row.id),
                            toggle: { expandedNotes.formSymmetricDifference([row.id]) },
                            lines: lines(row)
                        )
                    }
                } header: {
                    DayHeader(title: dayTitle(day.day))
                }
            }
        }
        .environment(\.timeline, TimelineColumns(axis: axis, widestValues: widestValues))
    }

    private func dayTitle(_ day: Date) -> String {
        let now = model.store.now
        let calendar = Calendar.current
        if calendar.isDate(day, inSameDayAs: now) { return String(localized: "Today") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
            return String(localized: "Yesterday")
        }
        if calendar.isDate(day, equalTo: now, toGranularity: .year) {
            return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }
        return day.formatted(.dateTime.month(.abbreviated).day().year())
    }
}

protocol FeedLogRow: Hashable, Sendable, Identifiable where ID == EntryID {
    var startedAt: Date { get }
    var notes: String { get }
}

extension BreastfeedLog.Row: FeedLogRow {}
extension BottleLog.Row: FeedLogRow {}
extension PumpingLog.Row: FeedLogRow {}

/// Size the time column and the value column, so every row's bars start and end at the same place.
private let widestTime = Calendar.current.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: 22, minute: 58))!
private let widestDay = Calendar.current.date(from: DateComponents(year: 2001, month: 9, day: 26))!
private let widestDuration: TimeInterval = 2 * 3600 - 60
private let widestVolume = Volume(milliliters: 888)

private func durationText(_ time: TimeInterval) -> String {
    Duration.seconds(time).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
}

private func timeLabel(_ total: TimeInterval, isRunning: Bool) -> String {
    isRunning ? String(localized: "\(durationText(total)) so far", comment: "A running feed's time, such as 12m so far") : durationText(total)
}

struct Stat: Identifiable {
    let id: String
    let title: LocalizedStringResource
    let value: String
    var detail: String?
    /// Read instead of `value` and `detail` when they abbreviate.
    var accessibilityValue: String?
}

/// One row of equal columns when it fits, else two columns, else one stat per line at the largest text sizes.
struct StatsStrip: View {
    let stats: [Stat]

    var body: some View {
        VStack(spacing: 12) {
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(stats) { stat in
                        cell(stat).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                    ForEach(Array(stride(from: 0, to: stats.count, by: 2)), id: \.self) { index in
                        GridRow {
                            cell(stats[index])
                            if index + 1 < stats.count { cell(stats[index + 1]) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(stats) { cell($0) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
        }
    }

    @ViewBuilder private func cell(_ stat: Stat) -> some View {
        let cell = VStack(alignment: .leading, spacing: 2) {
            Text(stat.title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(stat.value)
                .font(.headline.monospacedDigit())
            if let detail = stat.detail {
                Text(detail)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("feeding.stat.\(stat.id)")
        if let accessibilityValue = stat.accessibilityValue {
            cell.accessibilityLabel(Text("\(Text(stat.title)), \(accessibilityValue)"))
        } else {
            cell
        }
    }
}

struct ColorLegend: View {
    let items: [(color: AnyShapeStyle, title: LocalizedStringResource)]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { swatches }
            VStack(alignment: .leading, spacing: 6) { swatches }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var swatches: some View {
        ForEach(items.indices, id: \.self) { index in
            HStack(spacing: 6) {
                Circle().fill(items[index].color).frame(width: 10, height: 10)
                Text(items[index].title)
            }
        }
    }
}

/// The scale every row's bar shares, with a round tick every step across it.
private struct TimelineAxis: Sendable {
    /// The value that fills the bar track.
    let scaleMax: Double
    /// From 0, at most 3 steps past it, none past `scaleMax`.
    let ticks: [Double]
    let label: @Sendable (Double) -> String

    static func duration(_ scaleMax: TimeInterval) -> Self {
        let step = [1, 2, 5, 10, 15, 20, 30, 60, 90, 120, 180, 240, 360, 480, 720].map { $0 * 60.0 }.first { scaleMax / $0 <= 3 } ?? scaleMax
        return TimelineAxis(scaleMax: scaleMax, ticks: ticks(step: step, upTo: scaleMax)) { $0 == 0 ? "0" : durationText($0) }
    }

    /// Ticks fall on round numbers of `unit`, the last one with its symbol.
    static func volume(_ scaleMaxMilliliters: Double, unit: DisplayUnit) -> Self {
        let millilitersPerUnit = unit.metric(from: 1)
        let scaleMax = scaleMaxMilliliters / millilitersPerUnit
        let magnitude = scaleMax > 0 ? pow(10, floor(log10(scaleMax / 3))) : 1
        let step = [1.0, 2, 5, 10].map { $0 * magnitude }.first { scaleMax / $0 <= 3 } ?? scaleMax
        let ticks = ticks(step: step, upTo: scaleMax)
        return TimelineAxis(scaleMax: scaleMaxMilliliters, ticks: ticks.map { $0 * millilitersPerUnit }) { milliliters in
            let value = unit.number(milliliters / millilitersPerUnit)
            guard milliliters > 0, milliliters == ticks.last.map({ $0 * millilitersPerUnit }) else { return value }
            return String(localized: "\(value) \(unit.symbol)", comment: "A value and its unit symbol")
        }
    }

    private static func ticks(step: Double, upTo scaleMax: Double) -> [Double] {
        guard step > 0, scaleMax > 0 else { return [0] }
        return (0...Int((scaleMax / step + 1e-9).rounded(.down))).map { Double($0) * step }
    }

    func fraction(_ value: Double) -> Double {
        scaleMax > 0 ? min(value / scaleMax, 1) : 1
    }
}

/// The columns every timeline row lines up on: a time, the spine, the bar track, and a value.
private struct TimelineColumns: Sendable {
    var axis = TimelineAxis(scaleMax: 0, ticks: [0], label: { _ in "" })
    /// The widest value a row's label can show, so every bar track ends at the same place.
    var widestValues: [String] = []
}

extension EnvironmentValues {
    @Entry fileprivate var timeline = TimelineColumns()
}

private enum Spine {
    static let width: CGFloat = 1.5
    static let barHeight: CGFloat = 12
    static let tickWidth: CGFloat = 5
    static let timeGap: CGFloat = 6
    static let valueGap: CGFloat = 8
    static let color = Color(.separator).opacity(0.75)
    static let gridColor = Color(.separator).opacity(0.42)
}

/// As wide as the widest time or day title, so the spine sits at the same place in every row and header.
private struct TimeColumn<Content: View>: View {
    var alignment: Alignment = .trailing
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Text(widestTime, format: .dateTime.hour().minute()).font(.subheadline.monospacedDigit())
            Text(widestDay, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day()).font(.subheadline.weight(.semibold))
        }
        .hidden()
        .overlay(alignment: alignment) { content }
        .padding(.trailing, Spine.timeGap)
    }
}

/// As wide as the widest value, so the bar track ends at the same place in every row.
private struct ValueColumn<Content: View>: View {
    @Environment(\.timeline) private var timeline
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            ForEach(timeline.widestValues, id: \.self) { Text($0) }
        }
        .hidden()
        .overlay(alignment: .leading) { content }
        .font(.caption.monospacedDigit())
        .padding(.leading, Spine.valueGap)
    }
}

/// The spine and the track's gridlines, drawn behind every row so they run unbroken down a day.
private struct TimelineGuides: View {
    @Environment(\.timeline) private var timeline
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 0) {
            if !dynamicTypeSize.isAccessibilitySize { TimeColumn {} }
            Color.clear.frame(width: Spine.tickWidth)
            Spine.color.frame(width: Spine.width)
            HStack(spacing: 0) {
                Canvas { context, size in
                    for tick in timeline.axis.ticks where tick > 0 {
                        let x = size.width * timeline.axis.fraction(tick)
                        context.stroke(
                            Path { $0.addLines([CGPoint(x: x, y: 0), CGPoint(x: x, y: size.height)]) }, with: .color(Spine.gridColor), lineWidth: 0.75)
                    }
                }
                if !dynamicTypeSize.isAccessibilitySize { ValueColumn {} }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A day's title over the time column and the scale's tick labels over the bar track, pinned while its rows scroll beneath.
private struct DayHeader: View {
    let title: String

    @Environment(\.timeline) private var timeline
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    titleText
                    HStack(spacing: 0) {
                        Color.clear.frame(width: Spine.tickWidth + Spine.width)
                        tickLabels
                    }
                }
            } else {
                HStack(spacing: 0) {
                    TimeColumn(alignment: .leading) { titleText.lineLimit(1).minimumScaleFactor(0.7) }
                    Color.clear.frame(width: Spine.tickWidth + Spine.width)
                    tickLabels
                    ValueColumn {}
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .outfitGround(nil)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var titleText: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
    }

    /// Drops any label that would run into the one before it, as large text does.
    private var tickLabels: some View {
        Text(verbatim: "0")
            .font(.caption2)
            .hidden()
            .frame(maxWidth: .infinity)
            .overlay {
                Canvas { context, size in
                    var end = -CGFloat.infinity
                    for tick in timeline.axis.ticks {
                        let text = context.resolve(Text(timeline.axis.label(tick)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary))
                        let width = text.measure(in: size).width
                        let x = min(max(size.width * timeline.axis.fraction(tick) - width / 2, 0), max(size.width - width, 0))
                        guard x >= end + 4 else { continue }
                        context.draw(text, at: CGPoint(x: x, y: size.height / 2), anchor: .leading)
                        end = x + width
                    }
                }
            }
            .accessibilityHidden(true)
    }
}

/// A row's start time, its bars off the spine, and its notes, which a tap expands.
private struct TimelineRow<Lines: View>: View {
    let startedAt: Date
    let notes: String
    let isExpanded: Bool
    let toggle: () -> Void
    let lines: Lines

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .caption) private var lineHeight: CGFloat = 16

    var body: some View {
        if notes.isEmpty {
            row.accessibilityElement(children: .combine)
        } else {
            Button(action: toggle) { row.contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
        }
    }

    private var row: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 0) {
                    Color.clear.frame(width: Spine.tickWidth + Spine.width)
                    VStack(alignment: .leading, spacing: 6) {
                        time.padding(.leading, 8)
                        lines
                        notesText.padding(.leading, 8)
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    TimeColumn { time }.frame(height: max(Spine.barHeight, lineHeight))
                    Spine.color
                        .frame(width: Spine.tickWidth, height: Spine.width)
                        .frame(height: max(Spine.barHeight, lineHeight))
                    Color.clear.frame(width: Spine.width)
                    VStack(alignment: .leading, spacing: 6) {
                        lines
                        notesText
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .background { TimelineGuides() }
        .padding(.horizontal)
    }

    private var time: some View {
        Text(startedAt, format: .dateTime.hour().minute())
            .font(.subheadline.monospacedDigit())
    }

    @ViewBuilder private var notesText: some View {
        if !notes.isEmpty {
            Text(notes)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(isExpanded ? nil : 1)
                .truncationMode(.tail)
                .multilineTextAlignment(.leading)
        }
    }
}

/// One bar off the spine with its value in the value column, or at the largest text sizes, under it.
private struct TimelineLine<Mark: View>: View {
    var height: CGFloat = Spine.barHeight
    var label: String?
    var labelFont: Font = .caption
    @ViewBuilder let mark: Mark

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .caption) private var primaryLineHeight: CGFloat = 16
    @ScaledMetric(relativeTo: .caption2) private var secondaryLineHeight: CGFloat = 14

    var body: some View {
        let rowHeight = max(height, height >= Spine.barHeight ? primaryLineHeight : secondaryLineHeight)
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                mark.frame(height: height)
                if let label { valueText(label).padding(.leading, 8) }
            }
        } else {
            HStack(alignment: .center, spacing: 0) {
                mark.frame(maxWidth: .infinity, alignment: .leading)
                ValueColumn {
                    if let label { valueText(label).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .frame(minHeight: rowHeight)
        }
    }

    private func valueText(_ label: String) -> some View {
        Text(label)
            .font(labelFont.monospacedDigit())
            .foregroundStyle(.secondary)
    }
}

/// A flat-left, round-right bar on the shared scale, its parts in order. A value past the scale fills the track and ends in a ›.
private struct TimelineBar: View {
    struct Segment {
        let color: Color
        let value: Double
    }

    let segments: [Segment]
    let scaleMax: Double
    var height: CGFloat = Spine.barHeight

    var body: some View {
        GeometryReader { geometry in
            let total = segments.reduce(0) { $0 + $1.value }
            let width = geometry.size.width * (scaleMax > 0 ? min(total / scaleMax, 1) : 1)
            let radius: CGFloat = height >= 9 ? 5 : 3
            HStack(spacing: 0) {
                ForEach(segments.indices, id: \.self) { index in
                    segments[index].color.frame(width: total > 0 ? width * segments[index].value / total : 0)
                }
            }
            .frame(height: height)
            .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: radius, topTrailingRadius: radius))
            .overlay(alignment: .trailing) {
                if scaleMax > 0, total > scaleMax {
                    Text(verbatim: "›")
                        .font(.system(size: max(height, 9), weight: .heavy))
                        .foregroundStyle(height >= 9 ? AnyShapeStyle(Color.white) : AnyShapeStyle(HierarchicalShapeStyle.secondary))
                        .padding(.trailing, height >= 9 ? height / 3 : 0)
                        .offset(x: height >= 9 ? 0 : 7)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A row with nothing to measure: a dot on the spine, and what it does say.
private struct SpineMark: View {
    @Environment(\.outfitLook) private var look
    let tint: Color
    let text: Text

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)
                .padding(1.5)
                .background(look.groundFill, in: .circle)
                .padding(.leading, -(Spine.width / 2 + 5.5))
                .accessibilityHidden(true)
            text.font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

private struct BreastfeedLines: View {
    let content: BreastfeedLog.Content
    let scaleMax: TimeInterval

    var body: some View {
        switch content {
        case .timed(let segments, let total, let isRunning):
            TimelineLine(label: timeLabel(total, isRunning: isRunning)) {
                TimelineBar(segments: segments.map { TimelineBar.Segment(color: $0.breast.color, value: $0.duration) }, scaleMax: scaleMax)
            }
        case .moment(let sides):
            TimelineLine {
                SpineMark(tint: EntryKind.breastfeed.style.tint, text: sides.map { Text($0.title) }.joined(separator: " · "))
            }
        }
    }
}

private struct BottleLine: View {
    let row: BottleLog.Row
    let scaleMax: Double
    let unitSystem: UnitSystem

    var body: some View {
        if let amount = row.amount {
            TimelineLine(label: unitSystem.formatted(amount)) {
                TimelineBar(segments: [TimelineBar.Segment(color: row.contents.color, value: amount.milliliters)], scaleMax: scaleMax)
            }
        } else {
            TimelineLine {
                SpineMark(tint: row.contents.color, text: row.contents.map { Text("no amount · \(Text($0.title))") } ?? Text("no amount"))
            }
        }
    }
}

/// A thick amount bar over a thin time bar, each on its own scale. A Moment has no time, so only its amount shows.
private struct PumpingLines: View {
    let row: PumpingLog.Row
    let volumeScaleMax: Double
    let durationScaleMax: TimeInterval
    let unitSystem: UnitSystem

    @ScaledMetric(relativeTo: .caption2) private var barGap: CGFloat = 3

    var body: some View {
        VStack(alignment: .leading, spacing: barGap) {
            if let total = row.totalAmount {
                TimelineLine(label: unitSystem.formatted(total)) {
                    TimelineBar(
                        segments: row.amounts.map { TimelineBar.Segment(color: $0.breast.color, value: $0.volume.milliliters) }, scaleMax: volumeScaleMax)
                }
            } else {
                TimelineLine {
                    SpineMark(tint: EntryKind.pumping.style.tint, text: Text("no amount"))
                }
            }
            if case .timed(let segments, let total, let isRunning) = row.timing {
                TimelineLine(height: 5.5, label: timeLabel(total, isRunning: isRunning), labelFont: .caption2) {
                    TimelineBar(
                        segments: segments.map { TimelineBar.Segment(color: $0.breast.color, value: $0.duration) }, scaleMax: durationScaleMax, height: 5.5)
                }
            }
        }
    }
}

extension PumpingBreast {
    fileprivate var color: Color {
        switch self {
        case .left: .purple
        case .right: .purple.opacity(0.55)
        case .both: .indigo
        }
    }
}

extension Breast {
    fileprivate var color: Color {
        switch self {
        case .left: .pink
        case .right: .pink.opacity(0.45)
        }
    }
}

extension BottleContents? {
    fileprivate var color: Color {
        switch self {
        case .breastMilk: .orange
        case .formula: .blue
        case .mixed: .teal
        case nil: .orange.opacity(0.55)
        }
    }

    fileprivate var title: LocalizedStringResource {
        self?.title ?? "Not set"
    }
}

extension [Text] {
    fileprivate func joined(separator: String) -> Text {
        dropFirst().reduce(first ?? Text(verbatim: "")) { Text("\($0)\(separator)\($1)") }
    }
}
