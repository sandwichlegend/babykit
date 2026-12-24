import BabylogCore
import Charts
import SwiftUI

struct GoalTrendChart: View {
    let results: [GoalWindowResult]
    let now: Date
    let tint: Color
    let format: GoalValueFormat
    @Binding var selection: Int

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var plotHeight: CGFloat = 175
    @State private var scrollPosition: Double
    @State private var scrubbed: (index: Int, x: CGFloat)?
    @ScaledMetric(relativeTo: .subheadline) private var tooltipClearance: CGFloat = 56

    private static let defaultVisibleSlots = 14
    private static let largeTypeVisibleSlots = 7

    init(results: [GoalWindowResult], now: Date, tint: Color, format: GoalValueFormat, selection: Binding<Int>) {
        self.results = results
        self.now = now
        self.tint = tint
        self.format = format
        _selection = selection
        _scrollPosition = State(
            initialValue: Self.scrollOrigin(for: selection.wrappedValue, count: results.count, visibleSlots: Self.defaultVisibleSlots)
        )
    }

    var body: some View {
        if !results.isEmpty {
            let selected = clampedSelection
            let scale = TrendScale(results: results, now: now, format: format)
            let visibleSlots = dynamicTypeSize >= .xxxLarge ? Self.largeTypeVisibleSlots : Self.defaultVisibleSlots
            let scrollable = results.count > visibleSlots
            let ticks = xTickIndices(selected: selected, visibleSlots: visibleSlots)

            VStack(alignment: .leading, spacing: 8) {
                legend
                    .frame(minHeight: tooltipClearance)
                    .opacity(scrubbed == nil ? 1 : 0)
                plot(selected: selected, scale: scale, ticks: ticks, visibleSlots: visibleSlots, scrollable: scrollable)
                    .frame(height: min(plotHeight, 240))
            }
            .onAppear { ensureSelectionVisible(visibleSlots: visibleSlots) }
            .onChange(of: selection) { ensureSelectionVisible(visibleSlots: visibleSlots) }
            .onChange(of: dynamicTypeSize) { ensureSelectionVisible(visibleSlots: visibleSlots) }
            .onDisappear { scrubbed = nil }
        }
    }

    private var clampedSelection: Int {
        min(max(selection, 0), max(0, results.count - 1))
    }

    private var dark: Bool { colorScheme == .dark }

    private var targetLineColor: Color {
        Color.primary.opacity(dark ? 0.82 : 0.72)
    }

    private var hasPartialWindow: Bool {
        results.contains { windowKind($0) == .partial }
    }

    private var legend: some View {
        let items = legendItems
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { items }
            VStack(alignment: .leading, spacing: 6) { items }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var legendItems: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(tint.opacity(0.85))
                .frame(width: 9, height: 9)
            Text("Logged")
        }
        if hasPartialWindow {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(tint.opacity(dark ? 0.36 : 0.28))
                    .overlay {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .stroke(tint, style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2]))
                    }
                    .frame(width: 9, height: 9)
                Text("In progress")
            }
        }
        HStack(spacing: 5) {
            targetLegendSwatch
            Text(targetLegendTitle)
        }
    }

    @ViewBuilder private var targetLegendSwatch: some View {
        if allTargetsAreRanges {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(tint.opacity(dark ? 0.26 : 0.16))
                .overlay(alignment: .top) { Rectangle().fill(targetLineColor).frame(height: 1.5) }
                .overlay(alignment: .bottom) { Rectangle().fill(targetLineColor).frame(height: 1.5) }
                .frame(width: 14, height: 9)
        } else {
            Capsule()
                .fill(targetLineColor)
                .frame(width: 16, height: 2)
        }
    }

    private var allTargetsAreRanges: Bool {
        results.allSatisfy {
            if case .range = $0.target { return true }
            return false
        }
    }

    private var targetLegendTitle: LocalizedStringResource {
        let kinds = Set(results.map { TargetLineKind($0.target) })
        if kinds.count == 1, let only = kinds.first {
            switch only {
            case .atMost: return "Max"
            case .atLeast: return "Minimum"
            case .range: return "Target range"
            }
        }
        return "Target"
    }

    private func plot(selected: Int, scale: TrendScale, ticks: [Int], visibleSlots: Int, scrollable: Bool) -> some View {
        scrollableChart(selected: selected, scale: scale, ticks: ticks, visibleSlots: visibleSlots, scrollable: scrollable)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Color.clear
                        .contentShape(.rect)
                        .onTapGesture { location in
                            if let index = index(at: location, proxy: proxy, geometry: geometry) {
                                selection = index
                            }
                        }
                        .gesture(ChartScrubGesture { location in
                            guard let location, let index = index(at: location, proxy: proxy, geometry: geometry, scrubbing: true),
                                  let frame = proxy.plotFrame, let x = proxy.position(forX: Double(index))
                            else {
                                scrubbed = nil
                                return
                            }
                            scrubbed = (index, geometry[frame].minX + x)
                        })
                }
            }
            .overlay(alignment: .topLeading) {
                if let scrubbed, results.indices.contains(scrubbed.index) {
                    let result = results[scrubbed.index]
                    ChartTooltip(x: scrubbed.x, tint: tint.mix(with: .black, by: 0.28), label: tooltipText(for: result))
                }
            }
            .sensoryFeedback(.selection, trigger: scrubbed?.index) { _, new in new != nil }
            .sensoryFeedback(.selection, trigger: selection)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("goal.detail.chart")
            .accessibilityLabel(Text("Goal trend"))
            .accessibilityValue(accessibilityValue(for: selected))
            .accessibilityHint(Text("Swipe up or down to select a window"))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: selection = min(results.count - 1, selected + 1)
                case .decrement: selection = max(0, selected - 1)
                @unknown default: break
                }
            }
    }

    private func tooltipText(for result: GoalWindowResult) -> Text {
        let summary: Text
        if windowKind(result) == .future {
            summary = Text("Scheduled · \(format.target(result.target))")
        } else {
            switch result.target {
            case .atLeast(let target), .atMost(let target):
                summary = Text("\(format.number(result.actual)) of \(format(target))")
            case .range:
                summary = Text("\(format(result.actual)) · Target \(format.target(result.target))")
            }
        }
        return ChartTooltip.text(summary, detail: Text(verbatim: result.label.title))
    }

    @ViewBuilder private func scrollableChart(selected: Int, scale: TrendScale, ticks: [Int], visibleSlots: Int, scrollable: Bool) -> some View {
        let chart = baseChart(selected: selected, scale: scale, ticks: ticks, visibleSlots: visibleSlots)
        if scrollable {
            chart
                .chartScrollableAxes(.horizontal)
                .chartXVisibleDomain(length: Double(visibleSlots))
                .chartScrollPosition(x: $scrollPosition)
        } else {
            chart
        }
    }

    private func baseChart(selected: Int, scale: TrendScale, ticks: [Int], visibleSlots: Int) -> some View {
        let labelSteps = results.count <= 7 && results.contains { $0.target != results.first?.target }
        let showAllTicks = min(results.count, visibleSlots) <= 7

        let focused = scrubbed?.index ?? selected
        return Chart {
            if let scrubbed {
                RuleMark(x: .value("Index", Double(scrubbed.index)))
                    .foregroundStyle(tint.opacity(0.65))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            RectangleMark(
                xStart: .value("Start", Double(focused) - 0.45),
                xEnd: .value("End", Double(focused) + 0.45)
            )
            .foregroundStyle(tint.opacity(dark ? 0.18 : 0.10))
            .cornerRadius(8)

            ForEach(Array(results.enumerated()), id: \.offset) { index, result in
                let start = Double(index) - 0.5
                let end = Double(index) + 0.5
                if case .range(let minValue, let maxValue) = result.target {
                    let lo = scale.plotted(minValue)
                    let hi = scale.plotted(maxValue)
                    RectangleMark(
                        xStart: .value("Start", start),
                        xEnd: .value("End", end),
                        yStart: .value("Min", lo),
                        yEnd: .value("Max", hi)
                    )
                    .foregroundStyle(tint.opacity(dark ? 0.22 : 0.14))
                } else if case .atMost(let maxValue) = result.target, maxValue > 0 {
                    RectangleMark(
                        xStart: .value("Start", start),
                        xEnd: .value("End", end),
                        yStart: .value("Zero", 0.0),
                        yEnd: .value("Max", scale.plotted(maxValue))
                    )
                    .foregroundStyle(tint.opacity(dark ? 0.08 : 0.05))
                }
            }

            ForEach(Array(results.enumerated()), id: \.offset) { index, result in
                let kind = windowKind(result)
                let height = scale.plotted(max(0, result.actual))
                if kind != .future, height > 0 {
                    let opacity = scrubbed == nil || index == focused ? 1.0 : 0.34
                    let barStart = Double(index) - 0.26
                    let barEnd = Double(index) + 0.26
                    RectangleMark(
                        xStart: .value("Start", barStart),
                        xEnd: .value("End", barEnd),
                        yStart: .value("Zero", 0.0),
                        yEnd: .value("Actual", height)
                    )
                    .foregroundStyle(
                        kind == .partial
                            ? tint.opacity(dark ? 0.36 : 0.28)
                            : tint.opacity(index == focused ? 0.95 : 0.78)
                    )
                    .opacity(opacity)
                    .barCap(.top)

                    if kind == .partial {
                        let outline: [StepPoint] = [
                            StepPoint(id: 0, x: barStart, y: 0),
                            StepPoint(id: 1, x: barStart, y: height),
                            StepPoint(id: 2, x: barEnd, y: height),
                            StepPoint(id: 3, x: barEnd, y: 0),
                        ]
                        ForEach(outline) { point in
                            LineMark(
                                x: .value("Index", point.x),
                                y: .value("Outline", point.y),
                                series: .value("Series", "partial.\(index)")
                            )
                            .foregroundStyle(tint)
                            .opacity(opacity)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: [4, 3]))
                        }
                    }
                }
            }

            ForEach(Array(results.enumerated()), id: \.offset) { index, result in
                let previous = index > 0 ? results[index - 1].target : nil
                let sameKind = previous.flatMap { TargetLineKind($0) == TargetLineKind(result.target) ? $0 : nil }
                let top = scale.plotted(result.target.upperBound)
                threshold(at: index, height: top, previous: sameKind.map { scale.plotted($0.upperBound) })
                if case .range(let minimum, _) = result.target {
                    threshold(at: index, height: scale.plotted(minimum), previous: sameKind.map { scale.plotted($0.lowerBound) })
                } else if labelSteps {
                    PointMark(x: .value("Index", Double(index)), y: .value("Target", top))
                        .symbolSize(0)
                        .annotation(position: .top, spacing: 3) {
                            Text(verbatim: format.number(result.target.upperBound))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                }
            }
        }
        .chartXScale(domain: -0.5...(Double(results.count) - 0.5))
        .chartYScale(domain: 0...scale.domainTop)
        .chartXAxis {
            AxisMarks(preset: .aligned, values: ticks.map(Double.init)) { value in
                if let raw = value.as(Double.self), results.indices.contains(Int(raw.rounded())) {
                    AxisValueLabel(anchor: .top) {
                        xAxisTickLabel(at: Int(raw.rounded()), selected: selected, compact: !showAllTicks)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: scale.ticks) { value in
                AxisGridLine()
                if let plotted = value.as(Double.self), let label = scale.axisLabel(plotted) {
                    AxisValueLabel {
                        Text(verbatim: label)
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    private func index(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy, scrubbing: Bool = false) -> Int? {
        guard let plotFrame = proxy.plotFrame else { return nil }
        let plot = geometry[plotFrame]
        let visible = proxy.plotContainerFrame.map { geometry[$0] } ?? plot
        let x = scrubbing ? min(max(location.x, visible.minX), visible.maxX) : location.x
        let relativeX = x - plot.minX
        guard relativeX >= 0, relativeX <= plot.width, let value: Double = proxy.value(atX: relativeX) else { return nil }
        return min(max(Int(value.rounded()), 0), results.count - 1)
    }

    private func ensureSelectionVisible(visibleSlots: Int) {
        guard results.count > visibleSlots else { return }
        let target = Double(clampedSelection)
        let visibleStart = scrollPosition + 0.5
        let visibleEnd = scrollPosition + Double(visibleSlots) - 0.5
        if target < visibleStart || target > visibleEnd {
            scrollPosition = Self.scrollOrigin(for: clampedSelection, count: results.count, visibleSlots: visibleSlots)
        }
    }

    private static func scrollOrigin(for selected: Int, count: Int, visibleSlots: Int) -> Double {
        let domainMin = -0.5
        let maxOrigin = max(domainMin, Double(count) - 0.5 - Double(visibleSlots))
        let clamped = min(max(selected, 0), max(0, count - 1))
        let preferred = Double(clamped) - Double(visibleSlots) * 0.65
        return min(max(preferred, domainMin), maxOrigin)
    }

    private func windowKind(_ result: GoalWindowResult) -> WindowKind {
        if result.interval.start > now { return .future }
        return result.isComplete ? .complete : .partial
    }

    @ChartContentBuilder private func threshold(at index: Int, height: Double, previous: Double?) -> some ChartContent {
        let left = Double(index) - 0.5
        let stroke = StrokeStyle(lineWidth: 2, lineCap: .round)
        RuleMark(xStart: .value("Start", left), xEnd: .value("End", left + 1), y: .value("Target", height))
            .foregroundStyle(targetLineColor)
            .lineStyle(stroke)
        if let previous, previous != height {
            RuleMark(x: .value("Step", left), yStart: .value("Previous", previous), yEnd: .value("Target", height))
                .foregroundStyle(targetLineColor)
                .lineStyle(stroke)
        }
    }

    private func xTickIndices(selected: Int, visibleSlots: Int) -> [Int] {
        let visibleCount = min(results.count, visibleSlots)
        let step = visibleCount <= 7 ? 1 : visibleCount <= 10 ? 2 : 3
        if step == 1 { return Array(results.indices) }
        let anchor = results.lastIndex { windowKind($0) != .future } ?? (results.count - 1)
        var ticks = results.indices.filter { abs($0 - anchor) % step == 0 }
        if !ticks.contains(selected) {
            ticks.removeAll { abs($0 - selected) < 2 }
            ticks.append(selected)
            ticks.sort()
        }
        return ticks
    }

    private func xAxisTickLabel(at index: Int, selected: Int, compact: Bool) -> some View {
        Text(verbatim: xAxisLabel(at: index, compact: compact))
            .font(.caption.weight(index == selected ? .semibold : .regular))
            .foregroundStyle(index == selected ? Color.primary : Color.secondary)
            .monospacedDigit()
    }

    private func xAxisLabel(at index: Int, compact: Bool) -> String {
        let result = results[index]
        let calendar = Calendar.current
        switch result.label {
        case .today, .rollingDays:
            return String(localized: "Today")
        case .last24Hours:
            return String(localized: "Now")
        case .overnight, .lastNight:
            return compact ? result.interval.start.formatted(.dateTime.month(.defaultDigits).day()) : result.interval.start.formatted(.dateTime.day())
        case .firstTwentyFourHours:
            return compact ? "D1" : String(localized: "Day 1")
        case .ageDay(let number):
            return compact ? "D\(number)" : String(localized: "Day \(number)")
        case .day(let day), .night(let day), .rollingDaysEnding(_, let day):
            if compact {
                return day.startOfDay(in: calendar).formatted(.dateTime.month(.defaultDigits).day())
            }
            let showMonth = index == 0 || monthDiffersFromPrevious(at: index, day: day, calendar: calendar)
            if showMonth {
                return day.startOfDay(in: calendar).formatted(.dateTime.month(.abbreviated).day())
            }
            return "\(day.day)"
        case .twentyFourHoursEnding(let end):
            return end.formatted(.dateTime.month(.defaultDigits).day())
        }
    }

    private func monthDiffersFromPrevious(at index: Int, day: CalendarDay, calendar: Calendar) -> Bool {
        guard index > 0 else { return true }
        let previousDay = CalendarDay(results[index - 1].interval.start, in: calendar)
        return previousDay.month != day.month || previousDay.year != day.year
    }

    private func accessibilityValue(for index: Int) -> Text {
        let result = results[index]
        let label = result.label.title
        let target = format.target(result.target)
        switch windowKind(result) {
        case .future:
            return Text("\(label), scheduled, \(target)")
        case .partial, .complete:
            return Text("\(label), \(format(result.actual)), \(result.state.title), \(target)")
        }
    }
}

private enum WindowKind {
    case complete
    case partial
    case future
}

private enum TargetLineKind: Hashable {
    case atMost
    case atLeast
    case range

    init(_ comparison: GoalComparison) {
        switch comparison {
        case .atMost: self = .atMost
        case .atLeast: self = .atLeast
        case .range: self = .range
        }
    }
}

private struct StepPoint: Identifiable {
    let id: Int
    let x: Double
    let y: Double
}

private struct TrendScale {
    let rawPerPlotted: Double
    let ticks: [Double]
    let domainTop: Double
    let format: GoalValueFormat

    init(results: [GoalWindowResult], now: Date, format: GoalValueFormat) {
        self.format = format
        var maxRaw = 0.0
        for result in results {
            if result.interval.start <= now {
                maxRaw = max(maxRaw, result.actual)
            }
            maxRaw = max(maxRaw, result.target.upperBound)
        }

        let unitScale: Double =
            switch format.unitKind {
            case .count, .customNumber: 1
            case .volume: format.unitSystem.volume.metric(from: 1)
            case .duration: maxRaw >= 2 * 3600 ? 3600 : 60
            }
        rawPerPlotted = unitScale

        let plottedMax = maxRaw / unitScale
        if plottedMax <= 0 {
            ticks = [0, 1]
            domainTop = 1.08
        } else if plottedMax < 1 {
            let step = Self.smallStep(covering: plottedMax)
            let intervals = max(1, Int((plottedMax / step - 1e-9).rounded(.up)))
            ticks = (0...intervals).map { Double($0) * step }
            domainTop = step * Double(intervals) * 1.08
        } else {
            let axis = NiceAxis(covering: plottedMax)
            ticks = axis.ticks
            domainTop = axis.top * 1.08
        }
    }

    func plotted(_ raw: Double) -> Double {
        raw / rawPerPlotted
    }

    func axisLabel(_ value: Double) -> String? {
        switch format.unitKind {
        case .count:
            value.rounded() == value ? Int(value).formatted() : nil
        case .duration:
            Duration.seconds(value * rawPerPlotted).formatted(
                .units(allowed: [rawPerPlotted == 3600 ? .hours : .minutes], width: .narrow)
            )
        case .volume, .customNumber:
            value.formatted(.number.precision(.fractionLength(0...2)))
        }
    }

    private static func smallStep(covering maximum: Double) -> Double {
        let minimum = maximum / 4
        let magnitude = pow(10, floor(log10(max(minimum, 1e-6))))
        return [1.0, 2.0, 5.0, 10.0].map { $0 * magnitude }.first { $0 >= minimum * (1 - 1e-9) } ?? 0.25
    }
}
