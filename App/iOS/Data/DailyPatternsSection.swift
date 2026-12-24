import BabylogCore
import SwiftUI

struct DailyPatternsSection: View {
    static let defaultHourHeight: CGFloat = 24

    let patterns: DailyPatterns?
    let unitSystem: UnitSystem
    var hourHeight = DailyPatternsSection.defaultHourHeight
    var showsDateRange = false
    @State private var hidden: Set<PatternKind> = []
    @State private var expanded: Date?

    var body: some View {
        CardSection {
            if let patterns, !patterns.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    FlowLayout(spacing: 6) {
                        ForEach(kinds(in: patterns), id: \.self) { kind in
                            KindChip(kind: kind, isOn: !hidden.contains(kind)) {
                                if !hidden.insert(kind).inserted { hidden.remove(kind) }
                            }
                        }
                    }
                    PatternsLegend()
                }
                PatternsChart(patterns: patterns, hidden: hidden, unitSystem: unitSystem, hourHeight: hourHeight, expanded: $expanded)
                    .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 8, trailing: 0))
            } else {
                Text("No Entries in the last \(patterns?.days.count ?? 7) days.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text("Patterns")
                    .coversPrint()
                if showsDateRange, let first = patterns?.days.first?.day, let last = patterns?.days.last?.day, first <= last {
                    Spacer()
                    Text(first..<last, format: .interval.month(.wide).day())
                        .coversPrint()
                        .textCase(nil)
                }
            }
        } footer: {
            if !(patterns?.isEmpty ?? true) {
                if expanded == nil {
                    Text("Tap a day to see its Entries.")
                        .coversPrint()
                } else {
                    Text("Tap the day again to go back to the week.")
                        .coversPrint()
                }
            }
        }
    }

    /// Custom only appears once a Custom category was logged.
    private func kinds(in patterns: DailyPatterns) -> [PatternKind] {
        let hasCustom = patterns.days.contains { $0.events.contains { $0.kind == .custom } }
        return PatternKind.allCases.filter { $0 != .custom || hasCustom }
    }
}

extension PatternKind {
    var style: KindStyle { EntryKind(rawValue: rawValue)!.style }
}

private struct KindChip: View {
    let kind: PatternKind
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        let tint = kind.style.tint
        Button(action: toggle) {
            HStack(spacing: 5) {
                KindIcon(asset: kind.style.iconAsset, symbol: kind.style.symbol, tint: isOn ? tint : .secondary, size: 14)
                    .opacity(isOn ? 1 : 0.6)
                Text(kind.style.shortTitle)
                    .foregroundStyle(isOn ? Color.primary : Color.secondary)
            }
            .font(.footnote.weight(.semibold))
            .padding(.vertical, 5)
            .padding(.horizontal, 10)
            .background(isOn ? tint.opacity(0.15) : .clear, in: .capsule)
            .overlay { if !isOn { Capsule().strokeBorder(.separator) } }
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.94, pressedOpacity: 0.75))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct PatternsLegend: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.outfitLook) private var look

    var body: some View {
        FlowLayout(spacing: 12) {
            item("Timed") { context, _ in
                context.fill(Path(roundedRect: CGRect(x: 4, y: 1, width: 6, height: 12), cornerRadius: 2.5), with: .color(.secondary))
            }
            item("Moment") { context, ink in
                ink.dot(in: &context, at: CGPoint(x: 7, y: 7), radius: 4, colors: [.secondary])
            }
            HStack(spacing: 8) {
                Text(EntryKind.diaper.style.shortTitle)
                ForEach(DiaperContents.allCases, id: \.self) { contents in
                    item(contents.title) { context, ink in
                        ink.dot(in: &context, at: CGPoint(x: 7, y: 7), radius: 4.3, colors: contents.tints)
                    }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private func item(_ title: LocalizedStringResource, glyph: @escaping (inout GraphicsContext, PatternInk) -> Void) -> some View {
        HStack(spacing: 4) {
            Canvas { context, _ in glyph(&context, PatternInk(colorScheme: colorScheme, halo: look.cardFill)) }
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
            Text(title)
        }
    }
}

private struct PatternsChart: View {
    let patterns: DailyPatterns
    let hidden: Set<PatternKind>
    let unitSystem: UnitSystem
    let hourHeight: CGFloat
    @Binding var expanded: Date?

    var body: some View {
        GeometryReader { proxy in
            let grid = PatternGrid(width: proxy.size.width, days: patterns.days.count, hour: hourHeight)
            let index = patterns.days.firstIndex { $0.day == expanded }
            let weights = ColumnWeights(expanded: index, count: patterns.days.count)
            ZStack(alignment: .topLeading) {
                PatternsCanvas(patterns: patterns, hidden: hidden, grid: grid, weights: weights)
                    .contentShape(.rect)
                    .onTapGesture { location in
                        if let day = grid.column(at: location.x, weights: weights) { toggle(patterns.days[day].day) }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityChildren {
                        ForEach(patterns.days) { day in
                            Button { toggle(day.day) } label: {
                                Text(day.day, format: .dateTime.weekday(.wide).month(.wide).day())
                            }
                        }
                    }
                if let index {
                    ExpandedDay(day: patterns.days[index], hidden: hidden, unitSystem: unitSystem, grid: grid, column: grid.columns(weights)[index]) {
                        toggle(patterns.days[index].day)
                    }
                    .id(patterns.days[index].day)
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.22)),
                        removal: .opacity.animation(.easeOut(duration: 0.1))
                    ))
                }
            }
        }
        .frame(height: PatternGrid.height(hour: hourHeight))
    }

    private func toggle(_ day: Date) {
        withAnimation(.easeOut(duration: 0.28)) {
            expanded = expanded == day ? nil : day
        }
    }
}

/// Where the chart's columns and hours sit for a given width.
private struct PatternGrid {
    static let axis: CGFloat = 34
    static let trailing: CGFloat = 6
    static let gap: CGFloat = 3
    static let top: CGFloat = 30

    let width: CGFloat
    let days: Int
    let hour: CGFloat

    var plotHeight: CGFloat { 24 * hour }

    static func height(hour: CGFloat) -> CGFloat {
        top + 24 * hour + 8
    }

    var plotWidth: CGFloat { width - Self.axis - Self.trailing }
    var gaps: CGFloat { CGFloat(days - 1) * Self.gap }
    var overviewWidth: CGFloat { (plotWidth - gaps) / CGFloat(days) }
    var narrowWidth: CGFloat { max(13, min(22, plotWidth * 0.05)) }
    var wideWidth: CGFloat { plotWidth - CGFloat(days - 1) * narrowWidth - gaps }

    func y(_ minute: Double) -> CGFloat {
        Self.top + minute / 60 * hour
    }

    /// Every column is the overview width until one is expanded, which widens it and narrows the rest.
    func columns(_ weights: ColumnWeights) -> [Column] {
        let expansion = min(1, max(0, weights.values.reduce(0, +)))
        var x = Self.axis
        return weights.values.map { weight in
            let width = overviewWidth + (narrowWidth - overviewWidth) * expansion + weight * (wideWidth - narrowWidth)
            defer { x += width + Self.gap }
            return Column(x: x, width: width, markWidth: min(width, overviewWidth))
        }
    }

    func column(at x: CGFloat, weights: ColumnWeights) -> Int? {
        columns(weights).firstIndex { x >= $0.x - Self.gap / 2 && x <= $0.x + $0.width + Self.gap / 2 }
    }

    /// How far a column has narrowed, from 0 at the overview width to 1 at its narrowest.
    func squash(_ column: Column) -> Double {
        min(1, max(0, (overviewWidth - column.width) / (overviewWidth - narrowWidth)))
    }
}

private struct Column {
    var x: CGFloat
    var width: CGFloat
    /// The strip the marks draw in. An expanded column keeps it at the overview width and labels the rest.
    var markWidth: CGFloat
}

/// How expanded each column is, from 0 to 1, so widening one column animates smoothly.
private struct ColumnWeights: VectorArithmetic {
    var values: [Double]

    init(values: [Double]) {
        self.values = values
    }

    init(expanded: Int?, count: Int) {
        values = (0..<count).map { $0 == expanded ? 1 : 0 }
    }

    static var zero: Self { Self(values: []) }

    static func + (lhs: Self, rhs: Self) -> Self { combine(lhs, rhs, +) }

    static func - (lhs: Self, rhs: Self) -> Self { combine(lhs, rhs, -) }

    mutating func scale(by rhs: Double) {
        values = values.map { $0 * rhs }
    }

    var magnitudeSquared: Double {
        values.reduce(0) { $0 + $1 * $1 }
    }

    private static func combine(_ lhs: Self, _ rhs: Self, _ operation: (Double, Double) -> Double) -> Self {
        let count = max(lhs.values.count, rhs.values.count)
        return Self(values: (0..<count).map { index in
            operation(index < lhs.values.count ? lhs.values[index] : 0, index < rhs.values.count ? rhs.values[index] : 0)
        })
    }
}

private struct PatternsCanvas: View, Animatable {
    let patterns: DailyPatterns
    let hidden: Set<PatternKind>
    let grid: PatternGrid
    var weights: ColumnWeights
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.outfitLook) private var look

    nonisolated var animatableData: ColumnWeights {
        get { weights }
        set { weights = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            let ink = PatternInk(colorScheme: colorScheme, halo: halo)
            let columns = grid.columns(weights)
            let opacities = columns.map { 1 - 0.66 * grid.squash($0) }
            for (index, column) in columns.enumerated() {
                drawHeader(patterns.days[index].day, column: column, isToday: index == columns.count - 1, isExpanded: weights.values[index] > 0.5, in: &context)
                var dimmed = context
                dimmed.opacity = opacities[index]
                dimmed.fill(
                    Path(roundedRect: CGRect(x: column.x, y: PatternGrid.top, width: column.width, height: grid.plotHeight), cornerRadius: 4),
                    with: .color(Color(.quaternarySystemFill))
                )
            }
            let nowY = grid.y(patterns.nowMinute)
            drawHours(nowY: nowY, in: &context)

            let marks = patterns.days.indices.flatMap { day in
                patterns.days[day].events.filter { !hidden.contains($0.kind) }.map { (day: day, event: $0) }
            }
            for (day, event) in marks.sorted(by: { $0.event.layer < $1.event.layer }) {
                var dimmed = context
                dimmed.opacity = opacities[day]
                ink.draw(event, in: &dimmed, column: columns[day], grid: grid)
            }

            drawNow(y: nowY, today: columns[columns.count - 1], in: &context)
        }
    }

    private var halo: Color { look.cardFill }

    private func drawHeader(_ day: Date, column: Column, isToday: Bool, isExpanded: Bool, in context: inout GraphicsContext) {
        let center = CGPoint(x: column.x + column.width / 2, y: 15)
        if isExpanded && column.width > 120 {
            let date = Text(day, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
            let title = isToday ? Text("\(date) · \(Text("Today"))") : date
            context.draw(title.font(.system(size: 13, weight: .bold)).foregroundStyle(.primary), at: CGPoint(x: column.x + 4, y: 15), anchor: .leading)
        } else if column.width < 30 {
            context.draw(Text(day, format: .dateTime.day()).font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary), at: center)
        } else {
            if isToday {
                context.fill(Path(roundedRect: CGRect(x: column.x + 2, y: 4, width: column.width - 4, height: 21), cornerRadius: 10.5), with: .color(.primary))
            }
            let label = Text(day, format: .dateTime.weekday(.short).day()).font(.system(size: 11.5, weight: .semibold))
            context.draw(label.foregroundStyle(isToday ? halo : Color.secondary), at: center)
        }
    }

    private func drawHours(nowY: CGFloat, in context: inout GraphicsContext) {
        let start = patterns.days[0].day
        for hour in stride(from: 0, through: 24, by: 3) {
            let y = grid.y(Double(hour * 60))
            var line = Path()
            line.move(to: CGPoint(x: PatternGrid.axis - 3, y: y))
            line.addLine(to: CGPoint(x: grid.width - PatternGrid.trailing, y: y))
            context.stroke(line, with: .color(.primary.opacity(0.1)), lineWidth: hour % 12 == 0 ? 1 : 0.7)
            guard abs(y - nowY) > 11, let time = Calendar.current.date(bySettingHour: hour % 24, minute: 0, second: 0, of: start) else { continue }
            let label = context.resolve(Text(time, format: .dateTime.hour()).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary))
            let size = label.measure(in: CGSize(width: 100, height: 20))
            let scale = min(1, (PatternGrid.axis - 7) / max(size.width, 1))
            var scaled = context
            scaled.translateBy(x: PatternGrid.axis - 6, y: y)
            scaled.scaleBy(x: scale, y: scale)
            scaled.draw(label, at: .zero, anchor: .trailing)
        }
    }

    private func drawNow(y: CGFloat, today: Column, in context: inout GraphicsContext) {
        var across = Path()
        across.move(to: CGPoint(x: PatternGrid.axis, y: y))
        across.addLine(to: CGPoint(x: grid.width - PatternGrid.trailing, y: y))
        context.stroke(across, with: .color(.primary.opacity(0.4)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
        var solid = Path()
        solid.move(to: CGPoint(x: today.x - 1, y: y))
        solid.addLine(to: CGPoint(x: today.x + today.width + 1, y: y))
        context.stroke(solid, with: .color(.primary), lineWidth: 2.2)
        context.fill(Path(ellipseIn: CGRect(x: today.x - 3.5, y: y - 3.5, width: 7, height: 7)), with: .color(.primary))
        context.fill(Path(roundedRect: CGRect(x: 1, y: y - 8, width: PatternGrid.axis - 5, height: 16), cornerRadius: 8), with: .color(.primary))
        context.draw(
            Text("Now").font(.system(size: 10, weight: .bold)).foregroundStyle(halo),
            at: CGPoint(x: (PatternGrid.axis - 4) / 2 + 1, y: y)
        )
    }
}

private extension PatternEvent {
    var tint: Color {
        if case .custom(let category, _, _) = detail { return category.style.tint }
        return kind.style.tint
    }
}

/// Bars for Timed entries, dots for Moments, and bands for Sleep. Every mark is ringed in the card's color so it stands out over the ones below.
private struct PatternInk {

    let colorScheme: ColorScheme
    let halo: Color

    func draw(_ event: PatternEvent, in context: inout GraphicsContext, column: Column, grid: PatternGrid) {
        let tint = event.tint
        let x = column.x
        let width = column.markWidth
        switch (event.kind, event.mark) {
        case (.diaper, .moment(let minute)):
            guard case .diaper(let contents) = event.detail else { return }
            dot(in: &context, at: CGPoint(x: x + width / 2, y: grid.y(minute)), radius: 4.3, colors: contents.tints)
        case (_, .moment(let minute)):
            dot(in: &context, at: CGPoint(x: x + width / 2, y: grid.y(minute)), radius: 4, colors: [tint])
        case (.sleep, .timed(let start, let end, let continued, let isRunning)):
            let (top, bottom) = (grid.y(start), grid.y(end))
            let height = max(2, bottom - top)
            let dark = colorScheme == .dark
            context.fill(Path(roundedRect: CGRect(x: x, y: top, width: width, height: height), cornerRadius: 3), with: .color(tint.opacity(dark ? 0.36 : 0.28)))
            if column.width > width + 1 {
                context.fill(Path(CGRect(x: x + width, y: top, width: column.width - width, height: height)), with: .color(tint.opacity(dark ? 0.16 : 0.1)))
            }
            if !continued {
                context.fill(Path(roundedRect: CGRect(x: x, y: top, width: width, height: 1.6), cornerRadius: 0.5), with: .color(tint))
            }
            if isRunning {
                var edge = Path()
                edge.move(to: CGPoint(x: x, y: top + height - 1))
                edge.addLine(to: CGPoint(x: x + width, y: top + height - 1))
                context.stroke(edge, with: .color(tint), style: StrokeStyle(lineWidth: 2, dash: [3, 2]))
            } else if end < 1440 {
                context.fill(Path(roundedRect: CGRect(x: x, y: top + height - 1.6, width: width, height: 1.6), cornerRadius: 0.5), with: .color(tint))
            }
        case (_, .timed(let start, let end, _, _)):
            let (offset, fraction) = event.kind.lane
            let top = grid.y(start)
            let height = max(5, grid.y(end) - top)
            let rect = CGRect(x: x + width * offset, y: top, width: width * fraction, height: height)
            let bar = Path(roundedRect: rect, cornerRadius: min(3, height / 2))
            if event.kind == .pumping {
                drawStripes(in: &context, bar: bar, rect: rect, tint: tint)
            } else {
                context.fill(bar, with: .color(tint))
                context.stroke(bar, with: .color(halo), lineWidth: 1.2)
            }
        }
    }

    func dot(in context: inout GraphicsContext, at center: CGPoint, radius: CGFloat, colors: [Color]) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: rect.insetBy(dx: -2, dy: -2)), with: .color(halo))
        context.fill(Path(ellipseIn: rect), with: .color(colors.first ?? .clear))
        if colors.count > 1 {
            var inside = context
            inside.clip(to: Path(ellipseIn: rect))
            inside.fill(Path { $0.addLines([CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]) }, with: .color(colors[1]))
        }
    }

    private func drawStripes(in context: inout GraphicsContext, bar: Path, rect: CGRect, tint: Color) {
        var inside = context
        inside.clip(to: bar)
        inside.fill(bar, with: .color(halo))
        var stripes = Path()
        for offset in stride(from: -rect.height, to: rect.width + rect.height, by: 5) {
            stripes.move(to: CGPoint(x: rect.minX + offset, y: rect.maxY))
            stripes.addLine(to: CGPoint(x: rect.minX + offset + rect.height, y: rect.minY))
        }
        inside.stroke(stripes, with: .color(tint.opacity(0.6)), lineWidth: 2.2)
        context.stroke(bar, with: .color(tint), lineWidth: 1.5)
    }
}

extension PatternKind {
    /// Where a Timed entry's bar sits across its column, as an offset and a width, so overlapping kinds stay visible.
    fileprivate var lane: (offset: CGFloat, fraction: CGFloat) {
        switch self {
        case .sleep, .diaper: (0, 1)
        case .pumping: (0.12, 0.76)
        case .custom: (0.3, 0.4)
        case .breastfeed: (0.2, 0.6)
        case .bottle: (0.24, 0.52)
        }
    }
}

extension PatternEvent {
    /// Lower layers draw first: Sleep bands at the back, then bars, then Moments, then Diaper changes on top.
    fileprivate var layer: Int {
        switch (kind, mark) {
        case (.sleep, _): 0
        case (.diaper, _): 6
        case (_, .moment): 5
        case (.pumping, _): 1
        case (.custom, _): 2
        case (.breastfeed, _): 3
        case (.bottle, _): 4
        }
    }
}

/// The labels beside an expanded day's marks, one line each, pushed apart so none overlap and linked back to their marks.
private struct ExpandedDay: View {
    let day: PatternDay
    let hidden: Set<PatternKind>
    let unitSystem: UnitSystem
    let grid: PatternGrid
    let column: Column
    let close: () -> Void

    private static let lineHeight: CGFloat = 13

    var body: some View {
        let labels = placedLabels
        let markEdge = column.x + column.markWidth
        let leading = markEdge + 16
        let room = max(0, column.x + column.width - leading - 3)
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for label in labels {
                    var leader = Path()
                    leader.move(to: CGPoint(x: markEdge + 1, y: label.markY))
                    leader.addLine(to: CGPoint(x: markEdge + 6, y: label.markY))
                    leader.addLine(to: CGPoint(x: leading - 5, y: label.y))
                    leader.addLine(to: CGPoint(x: leading - 2, y: label.y))
                    context.stroke(leader, with: .color(label.event.tint.opacity(0.7)), lineWidth: 1)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            ForEach(labels, id: \.event.id) { label in
                EventLabel(event: label.event, unitSystem: unitSystem)
                    .frame(width: room, height: Self.lineHeight, alignment: .leading)
                    .position(x: leading + room / 2, y: label.y)
                    .allowsHitTesting(false)
            }
            Button(action: close) {
                AppIcon("ui-x", size: 14)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(Color(.tertiarySystemFill), in: .circle)
                    .frame(width: 44, height: 30)
                    .contentShape(.rect)
            }
            .buttonStyle(TactileButtonStyle(pressedScale: 0.90, pressedOpacity: 0.70))
            .accessibilityLabel("Show the week")
            .position(x: column.x + column.width - 14, y: 15)
        }
    }

    private struct Placed {
        var event: PatternEvent
        var markY: CGFloat
        var y: CGFloat
    }

    /// Stacks labels top-down at least a line apart, then pushes them back up from the bottom so the last ones stay inside the chart.
    private var placedLabels: [Placed] {
        var labels = day.events
            .filter { !hidden.contains($0.kind) }
            .map { event in
                let y = grid.y(event.mark.startMinute) + (event.kind == .sleep ? 7 : 0)
                return Placed(event: event, markY: y, y: y)
            }
            .sorted { ($0.markY, $0.event.layer) < ($1.markY, $1.event.layer) }
        var previous = PatternGrid.top - Self.lineHeight + 4
        for index in labels.indices {
            labels[index].y = max(labels[index].markY, previous + Self.lineHeight)
            previous = labels[index].y
        }
        var limit = PatternGrid.top + grid.plotHeight - 2
        for index in labels.indices.reversed() {
            labels[index].y = min(labels[index].y, limit)
            limit = labels[index].y - Self.lineHeight
        }
        return labels
    }
}

private struct EventLabel: View {
    @Environment(AppModel.self) private var model
    let event: PatternEvent
    let unitSystem: UnitSystem

    var body: some View {
        HStack(spacing: 5) {
            Text(time)
                .fontWeight(.semibold)
                .monospacedDigit()
                .layoutPriority(2)
            title
                .fontWeight(.bold)
                .foregroundStyle(event.tint)
                .layoutPriority(1)
            Text(verbatim: details.joined(separator: " · "))
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 10.5))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private var isCarried: Bool {
        if case .timed(_, _, true, _) = event.mark { true } else { false }
    }

    /// A stretch carried over from the day before shows when it began, as "↑Thu 21:15".
    private var time: String {
        isCarried
            ? "↑" + event.startedAt.formatted(.dateTime.weekday(.abbreviated).hour().minute())
            : event.startedAt.formatted(.dateTime.hour().minute())
    }

    private var title: Text {
        switch event.detail {
        case .sleep:
            Sleep(start: event.startedAt).period(overnight: model.familyOvernight) == .nap ? Text(SleepPeriod.nap.title) : Text(event.kind.style.title)
        case .custom(let category, _, _):
            Text(verbatim: category.name)
        default:
            Text(event.kind.style.shortTitle)
        }
    }

    private var details: [String] {
        switch event.detail {
        case .sleep(let duration, let location):
            [short(duration)] + [location.map { String(localized: $0.title) }].compactMap { $0 }
        case .breastfeed(let duration, let left, let right, let sides):
            if let duration {
                [short(duration)] + sides.compactMap { breast in
                    let time = breast == .left ? left : right
                    return time > 0 ? String(localized: "\(String(localized: breast.initial)) \(short(time))") : nil
                }
            } else {
                [String(localized: "Moment")] + sides.map { String(localized: $0.title) }
            }
        case .bottle(let duration, let amount, let contents):
            [timing(duration), amount.map { unitSystem.formatted($0) }, contents.map { String(localized: $0.title) }].compactMap { $0 }
        case .diaper(let contents):
            [String(localized: contents.summary)]
        case .pumping(let duration, let amount, let sides):
            [timing(duration), amount.map { unitSystem.formatted($0) }].compactMap { $0 } + (duration == nil ? sides.map { String(localized: $0.title) } : [])
        case .custom(let category, let duration, let value):
            [timing(duration), category.tracksNumber ? value.map(category.formatted) : nil].compactMap { $0 }
        }
    }

    /// As "2h 45m", to leave room for details.
    private func short(_ duration: TimeInterval) -> String {
        Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    private func timing(_ duration: TimeInterval?) -> String {
        duration.map(short) ?? String(localized: "Moment")
    }
}
