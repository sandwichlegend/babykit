import BabylogCore
import Charts
import SwiftUI

struct DailyChartsSection: View {
    let charts: DailyCharts?
    @Binding var range: ChartRange
    let unitSystem: UnitSystem
    let open: (FeedingDetailKind) -> Void
    /// The Family's, so it's the same on every Baby's Data tab. `nil` when nothing pumped has an amount.
    let milkFlow: MilkFlow?
    let openMilkFlow: () -> Void
    /// The kind a designed layout already draws in its `FeaturedChartCard`, left out here along with the range
    /// picker that card's header carries.
    var featured: FeaturedChart?
    /// The Goals drawn on a chart of a subject, measured a way, over these days.
    var goalOverlays: (GoalSubject, DailyMeasure, [Date]) -> [GoalChartOverlay] = { _, _, _ in [] }

    var body: some View {
        if featured == nil {
            Section("Daily") {
                Picker("Days", selection: $range) {
                    ForEach(ChartRange.allCases, id: \.self) { range in
                        Text("\(range.rawValue) days").tag(range)
                    }
                }
                .pickerStyle(.segmented)
                if charts?.isEmpty ?? true {
                    Text("No Entries in the last \(range.rawValue) days.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        if let charts {
            ForEach(FeedingDetailKind.allCases.filter { $0 != featured?.kind }) { kind in
                if let card = FeedingChartCard(
                    kind: kind, charts: charts, unitSystem: unitSystem, placement: .dataTab(onOpen: { open(kind) }), goalOverlays: goalOverlays
                ) {
                    CardSection { card }.id(DataCard.scrollID(kind.rawValue))
                }
            }
        }
        if let milkFlow {
            CardSection { MilkFlowCard(flow: milkFlow, unitSystem: unitSystem, open: openMilkFlow) }
        }
        if let charts {
            if let series = charts.diaper {
                CardSection {
                    kindCard(.diaper, series, unitSystem: unitSystem, parts: .diaper, overlays: goalOverlays(.diaper(.any), series.measure, charts.days))
                }
                .id(DataCard.scrollID("diaper"))
            }
            if let series = charts.sleep {
                CardSection { kindCard(.sleep, series, unitSystem: unitSystem, overlays: goalOverlays(.sleep, series.measure, charts.days)) }
                    .id(DataCard.scrollID("sleep"))
            }
            ForEach(charts.custom) { custom in
                CardSection {
                    DailyChartCard(
                        id: "custom.\(custom.id.rawValue)",
                        title: Text(verbatim: custom.category.name),
                        symbol: custom.category.symbol,
                        iconAsset: custom.category.iconAsset,
                        tint: EntryKind.custom.style.tint,
                        series: custom.series,
                        parts: [],
                        scale: ChartScale(custom.series, unitSystem: unitSystem, category: custom.category),
                        overlays: goalOverlays(.custom(custom.id), custom.series.measure, charts.days),
                        category: custom.category
                    )
                }
                .id(DataCard.scrollID("custom.\(custom.id.rawValue)"))
            }
        }
    }
}

/// The featured daily chart: the Bottle chart, or the first other feeding kind that has
/// Entries when there's no Bottle feed in the range. `kind` is `nil` when no feeding kind has any.
struct FeaturedChart: Equatable {
    let kind: FeedingDetailKind?

    init(_ charts: DailyCharts?) {
        kind = [FeedingDetailKind.bottle, .breastfeed, .pumping].first { kind in
            switch kind {
            case .breastfeed: charts?.breastfeed != nil
            case .bottle: charts?.bottle != nil
            case .pumping: charts?.pumping != nil
            }
        }
    }
}

/// The lead chart: a feeding kind's daily average, large, over its bars. Tapping the title opens
/// the kind's detail page.
struct FeaturedChartCard: View {
    let featured: FeaturedChart
    let charts: DailyCharts?
    let range: ChartRange
    let unitSystem: UnitSystem
    let open: (FeedingDetailKind) -> Void
    let goalOverlays: (GoalSubject, DailyMeasure, [Date]) -> [GoalChartOverlay]
    @State private var scrubbed: Date?
    @ScaledMetric(relativeTo: .subheadline) private var tooltipClearance: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let charts, let kind = featured.kind {
                switch kind {
                case .breastfeed:
                    if let series = charts.breastfeed { content(kind, .breastfeed, series, parts: .breastfeed, perEntry: "Avg per feed") }
                case .bottle:
                    if let series = charts.bottle { content(kind, .bottle, series, perEntry: "Avg per feed") }
                case .pumping:
                    if let series = charts.pumping { content(kind, .pumping, series, perEntry: "Avg per session") }
                }
            } else {
                HStack {
                    Group {
                        if charts?.isEmpty ?? true {
                            Text("No Entries in the last \(range.rawValue) days.")
                        } else {
                            Text("No feeds in the last \(range.rawValue) days.")
                        }
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private func content<Part>(
        _ kind: FeedingDetailKind, _ entryKind: EntryKind, _ series: DailySeries<Part>, parts: [ChartPart<Part>] = [], perEntry: LocalizedStringResource
    ) -> some View {
        let style = entryKind.style
        let scale = ChartScale(series, unitSystem: unitSystem, perEntry: perEntry)
        let shownParts = series.points.contains { !$0.parts.isEmpty } ? parts : []
        HStack(spacing: 8) {
            Button {
                open(kind)
            } label: {
                HStack(spacing: 8) {
                    KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 23)
                        .accessibilityHidden(true)
                    Text(style.title)
                        .font(.body.weight(.semibold))
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("data.open.\(kind.rawValue)")
            Spacer(minLength: 8)
        }
        if let average = series.dailyAverage, average > 0 {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    dailyAverage(average, series: series, scale: scale)
                    Spacer(minLength: 8)
                    perEntryAverage(series, scale: scale, title: perEntry)
                }
                VStack(alignment: .leading, spacing: 2) {
                    dailyAverage(average, series: series, scale: scale)
                    perEntryAverage(series, scale: scale, title: perEntry)
                }
            }
            .padding(.top, 10)
        }
        VStack(alignment: .leading, spacing: 12) {
            Text("Daily average · Last \(range.rawValue) days")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let titles = scale.axisTitles {
                AxisTitles(titles: titles, swatch: swatch(shownParts, tint: style.tint))
            }
        }
        .frame(minHeight: tooltipClearance, alignment: .leading)
        .opacity(scrubbed == nil ? 1 : 0)
        let overlays = goalOverlays(kind.goalSubject, series.measure, series.points.map(\.day))
        DailyChartView(
            series: series, parts: shownParts, scale: scale, tint: style.tint, tooltipTint: entryKind.feedingTooltipTint,
            overlays: overlays, featured: scale.axisTitles == nil, scrubbed: $scrubbed
        )
        .frame(height: 150)
        .padding(.top, 8)
        .accessibilityIdentifier("data.chart.\(kind.rawValue)")
        GoalChartLegend(id: kind.rawValue, scale: scale, overlays: overlays)
            .padding(.top, overlays.isEmpty ? 0 : 8)
    }

    /// The number large and its unit beside it, as in "4.3 fl oz / day".
    private func dailyAverage<Part>(_ average: Double, series: DailySeries<Part>, scale: ChartScale) -> some View {
        let isVolume = series.measure == .volume
        let number = isVolume ? (average / scale.rawPerPlotted).formatted(.number.precision(.fractionLength(0...1))) : scale.average(average)
        let unit = isVolume ? String(localized: "\(unitSystem.volume.symbol) / day", comment: "A unit per day, such as fl oz / day") : String(localized: "/ day")
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(number)
                .font(.largeTitle.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(unit)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func perEntryAverage<Part>(_ series: DailySeries<Part>, scale: ChartScale, title: LocalizedStringResource) -> some View {
        if let average = series.perEntryAverage {
            Text("\(Text(title)) \(scale.average(average))")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

/// Where a daily chart sits: a card on the Data tab, or atop a detail page whose title already names it.
enum ChartPlacement {
    /// `onOpen` opens the kind's detail page from the card's header.
    case dataTab(onOpen: (() -> Void)?)
    case detailPage
}

/// A feeding kind's daily chart, on the Data tab or atop its detail page.
struct FeedingChartCard: View {
    let kind: FeedingDetailKind
    let charts: DailyCharts
    let unitSystem: UnitSystem
    let placement: ChartPlacement
    let overlays: [GoalChartOverlay]

    /// `nil` when the kind has no Entries in the range.
    init?(
        kind: FeedingDetailKind, charts: DailyCharts, unitSystem: UnitSystem, placement: ChartPlacement,
        goalOverlays: (GoalSubject, DailyMeasure, [Date]) -> [GoalChartOverlay] = { _, _, _ in [] }
    ) {
        let measure: DailyMeasure? =
            switch kind {
            case .breastfeed: charts.breastfeed?.measure
            case .bottle: charts.bottle?.measure
            case .pumping: charts.pumping?.measure
            }
        guard let measure else { return nil }
        self.kind = kind
        self.charts = charts
        self.unitSystem = unitSystem
        self.placement = placement
        overlays = goalOverlays(kind.goalSubject, measure, charts.days)
    }

    var body: some View {
        switch kind {
        case .breastfeed:
            if let series = charts.breastfeed {
                kindCard(
                    .breastfeed, series, unitSystem: unitSystem, parts: .breastfeed, perEntry: "Avg per feed", sides: sidesText(charts.breastfeedSides),
                    placement: placement, overlays: overlays)
            }
        case .bottle:
            if let series = charts.bottle {
                kindCard(.bottle, series, unitSystem: unitSystem, perEntry: "Avg per feed", placement: placement, overlays: overlays)
            }
        case .pumping:
            if let series = charts.pumping {
                kindCard(
                    .pumping, series, unitSystem: unitSystem, perEntry: "Avg per session", sides: sidesText(charts.pumpingSides),
                    placement: placement, overlays: overlays)
            }
        }
    }
}

@MainActor private func kindCard<Part>(
    _ kind: EntryKind, _ series: DailySeries<Part>, unitSystem: UnitSystem, parts: [ChartPart<Part>] = [], perEntry: LocalizedStringResource? = nil,
    sides: Text? = nil, placement: ChartPlacement = .dataTab(onOpen: nil), overlays: [GoalChartOverlay] = []
) -> DailyChartCard<Part> {
    DailyChartCard(
        id: kind.rawValue,
        title: Text(kind.style.title),
        symbol: kind.style.symbol,
        iconAsset: kind.style.iconAsset,
        tint: kind.style.tint,
        tooltipTint: kind.feedingTooltipTint,
        series: series,
        parts: series.points.contains { !$0.parts.isEmpty } ? parts : [],
        scale: ChartScale(series, unitSystem: unitSystem, perEntry: perEntry),
        perEntryTitle: perEntry,
        sides: sides,
        placement: placement,
        overlays: overlays
    )
}

private func sidesText<Choice: TitledSideChoice>(_ averages: [Choice: TimeInterval]) -> Text? {
    let parts = Choice.allCases.compactMap { side in
        averages[side].map { Text("\(Text(side.initial)) \($0.minutesText)") }
    }
    guard let first = parts.first else { return nil }
    return parts.dropFirst().reduce(first) { Text("\($0) · \($1)") }
}

private struct ChartPart<Part: Hashable & Sendable> {
    let part: Part
    let title: LocalizedStringResource
    let color: AnyShapeStyle

    init(_ part: Part, title: LocalizedStringResource, color: some ShapeStyle) {
        self.part = part
        self.title = title
        self.color = AnyShapeStyle(color)
    }
}

/// Only a bar's outer tip rounds, so a stack's seams and the zero line stay flat.
enum ChartBarCap: Equatable {
    case top, bottom, none

    static let cornerRadius: CGFloat = 5

    var cornerRadii: RectangleCornerRadii {
        let r = Self.cornerRadius
        switch self {
        case .top: return RectangleCornerRadii(topLeading: r, topTrailing: r)
        case .bottom: return RectangleCornerRadii(bottomLeading: r, bottomTrailing: r)
        case .none: return RectangleCornerRadii()
        }
    }

    var shape: UnevenRoundedRectangle { UnevenRoundedRectangle(cornerRadii: cornerRadii, style: .continuous) }

    /// The caps for one day's stacked parts, ordered bottom to top.
    static func stacked(_ values: [Double]) -> [ChartBarCap] {
        let top = values.lastIndex { $0 > 0 }
        return values.indices.map { $0 == top ? .top : .none }
    }
}

extension ChartContent {
    func barCap(_ cap: ChartBarCap) -> some ChartContent { clipShape(cap.shape) }
}

struct Stripes: ShapeStyle {
    let colors: [Color]

    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        guard colors.count > 1 else { return AnyShapeStyle(colors.first ?? .clear) }
        let band: CGFloat = 6
        let period = band * CGFloat(colors.count)
        let tile = UIGraphicsImageRenderer(size: CGSize(width: period, height: period)).image { renderer in
            let context = renderer.cgContext
            context.setLineWidth(band / 2.squareRoot())
            for (index, color) in colors.enumerated() {
                context.setStrokeColor(color.resolve(in: environment).cgColor)
                for cycle in -1...2 {
                    let sum = (CGFloat(index) + 0.5) * band + CGFloat(cycle) * period
                    context.move(to: CGPoint(x: sum + period, y: -period))
                    context.addLine(to: CGPoint(x: -period, y: sum + period))
                }
                context.strokePath()
            }
        }
        return AnyShapeStyle(ImagePaint(image: Image(uiImage: tile)))
    }
}

extension [ChartPart<Breast>] {
    fileprivate static var breastfeed: Self {
        [
            ChartPart(Breast.left, title: Breast.left.title, color: .pink),
            ChartPart(Breast.right, title: Breast.right.title, color: .pink.opacity(0.45)),
        ]
    }
}

extension [ChartPart<DiaperContents>] {
    fileprivate static var diaper: Self {
        [DiaperContents.wet, .both, .dirty].map { contents in
            ChartPart(contents, title: contents.title, color: Stripes(colors: contents.tints))
        }
    }
}

/// Evenly spaced ticks from zero on a 1-2-5 step, so gridlines land on round values.
struct NiceAxis {
    let step: Double
    let intervals: Int

    /// About four intervals reaching at least `maximum`.
    init(covering maximum: Double) {
        step = Self.step(atLeast: maximum / 4)
        intervals = max(1, Int((maximum / step - 1e-9).rounded(.up)))
    }

    /// Exactly `intervals` intervals reaching at least `maximum`, so its ticks share another axis's gridlines.
    init(covering maximum: Double, intervals: Int) {
        step = Self.step(atLeast: maximum / Double(intervals))
        self.intervals = intervals
    }

    var top: Double { step * Double(intervals) }

    var ticks: [Double] { (0...intervals).map { Double($0) * step } }

    private static func step(atLeast minimum: Double) -> Double {
        guard minimum > 1 else { return 1 }
        let magnitude = pow(10, floor(log10(minimum)))
        return [1, 2, 5, 10].map { $0 * magnitude }.first { $0 >= minimum * (1 - 1e-9) }!
    }
}

/// How a series' raw values (counts, seconds, milliliters, or numbers) are plotted and labeled.
struct ChartScale {
    /// Raw units per plotted unit, such as 3600 to plot seconds as hours.
    var rawPerPlotted: Double = 1
    var subtitle: String
    var axisLabel: (Double) -> String?
    var average: (Double) -> String
    /// One day's bar, as the scrub tooltip and VoiceOver read it.
    var value: (Double) -> String
    var perEntryRawPerPlotted: Double?
    /// The legend's names for the two axes of a series averaged per Entry, such as "Daily total (min)" over the bars
    /// and "Avg per feed (min)" over the dashed line, which leave the ticks bare numbers. `nil` with one axis.
    var axisTitles: (daily: String, perEntry: String)?

    init<Part>(_ series: DailySeries<Part>, unitSystem: UnitSystem, perEntry: LocalizedStringResource? = nil, category: CustomCategory? = nil) {
        let number = { (value: Double) in value.formatted(.number.precision(.fractionLength(0...2))) }
        var units: (daily: String, perEntry: String)?
        switch series.measure {
        case .count:
            subtitle = String(localized: "Count per day")
            axisLabel = { $0.rounded() == $0 ? Int($0).formatted() : nil }
            average = number
            value = number
        case .time:
            let largest = series.points.map(\.total).max() ?? 0
            let hours = largest >= 2 * 3600
            rawPerPlotted = hours ? 3600 : 60
            subtitle = String(localized: "Time per day")
            axisLabel = { value in
                Duration.seconds(value * (hours ? 3600 : 60)).formatted(.units(allowed: [hours ? .hours : .minutes], width: .narrow))
            }
            average = { $0.minutesText }
            value = { Duration.seconds($0).formatted(.units(allowed: [.hours, .minutes], width: .narrow)) }
            perEntryRawPerPlotted = series.perEntryAverage == nil ? nil : 60
            let minutes = String(localized: "min", comment: "Unit symbol for minutes")
            units = (hours ? String(localized: "hr", comment: "Unit symbol for hours") : minutes, minutes)
        case .volume:
            let unit = unitSystem.volume
            rawPerPlotted = unit.metric(from: 1)
            subtitle = String(localized: "\(unit.symbol) per day", comment: "A unit, such as ml, plotted per day")
            axisLabel = number
            average = { unitSystem.formatted(Volume(milliliters: $0)) }
            value = average
            perEntryRawPerPlotted = series.perEntryAverage == nil ? nil : rawPerPlotted
            units = (unit.symbol, unit.symbol)
        case .number:
            subtitle =
                category?.unit.map { String(localized: "\($0) per day", comment: "A unit, such as ml, plotted per day") }
                ?? String(localized: "Total per day")
            axisLabel = number
            average = { category?.formatted($0) ?? number($0) }
            value = average
        }
        if let perEntry, let units, series.perEntryAverage != nil {
            axisTitles = (
                String(localized: "Daily total (\(units.daily))", comment: "The bars' axis, such as Daily total (min)"),
                String(localized: "\(String(localized: perEntry)) (\(units.perEntry))", comment: "The dashed line's axis, such as Avg per feed (min)")
            )
        }
    }
}

private extension EntryKind {
    var feedingTooltipTint: Color? {
        switch self {
        case .breastfeed: Color(red: 214 / 255, green: 25 / 255, blue: 83 / 255)
        case .bottle: Color(red: 195 / 255, green: 75 / 255, blue: 0)
        case .pumping: Color(red: 157 / 255, green: 36 / 255, blue: 184 / 255)
        default: nil
        }
    }
}

private extension FeedingDetailKind {
    var goalSubject: GoalSubject {
        switch self {
        case .breastfeed: .breastfeed
        case .bottle: .bottle(.any)
        case .pumping: .pumping
        }
    }
}

private struct GoalChartLegend: View {
    let id: String
    let scale: ChartScale
    let overlays: [GoalChartOverlay]
    var category: CustomCategory?

    /// Each Goal drawn on the chart, keyed to its line by a matching dash, with its latest target.
    var body: some View {
        if !overlays.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(overlays) { overlay in
                    if let latest = overlay.points.last?.comparison {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            GoalDash()
                            Text(verbatim: "\(overlay.goal.displayName(customCategories: category.map { [$0] } ?? [])) \(targetText(latest))")
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(Text("Goal: \(overlay.goal.displayName(customCategories: category.map { [$0] } ?? [])) \(targetText(latest))"))
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("data.chart.\(id).goals")
        }
    }

    private func targetText(_ comparison: GoalComparison) -> String {
        switch comparison {
        case .atLeast(let minimum): "≥ \(scale.value(minimum))"
        case .atMost(let maximum): "≤ \(scale.value(maximum))"
        case .range(let minimum, let maximum): "\(scale.value(minimum))–\(scale.value(maximum))"
        }
    }
}

private struct DailyChartCard<Part: Hashable & Sendable>: View {
    let id: String
    let title: Text
    let symbol: String
    let iconAsset: String?
    let tint: Color
    var tooltipTint: Color?
    let series: DailySeries<Part>
    let parts: [ChartPart<Part>]
    let scale: ChartScale
    /// What the dashed line averages, such as "Avg per feed", for a kind averaged per Entry.
    var perEntryTitle: LocalizedStringResource?
    var sides: Text?
    var placement: ChartPlacement = .dataTab(onOpen: nil)
    var overlays: [GoalChartOverlay] = []
    /// Names a Custom category's Goals in the legend.
    var category: CustomCategory?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.outfitLook) private var look
    @State private var scrubbed: Date?
    @ScaledMetric(relativeTo: .subheadline) private var tooltipClearance: CGFloat = 56

    private var hasLegend: Bool { !parts.isEmpty || series.showsUnmeasured }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch placement {
            case .dataTab(let onOpen):
                headerRow(onOpen: onOpen)
                if tooltipTint != nil {
                    VStack(alignment: .leading) {
                        if let titles = scale.axisTitles {
                            axisLegend(titles)
                        } else if hasLegend {
                            legend
                        }
                    }
                    .frame(minHeight: tooltipClearance - 12)
                    .opacity(scrubbed == nil ? 1 : 0)
                } else if hasLegend {
                    legend
                }
                chart(height: 180)
                GoalChartLegend(id: id, scale: scale, overlays: overlays, category: category)
            case .detailPage:
                if let titles = scale.axisTitles { axisLegend(titles) } else { detailLegendRow }
                chart(height: 220)
                    .padding(.top, tooltipClearance)
                GoalChartLegend(id: id, scale: scale, overlays: overlays, category: category)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("data.card.\(id)")
    }

    private func axisLegend(_ titles: (daily: String, perEntry: String)) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            AxisTitles(titles: titles, swatch: swatch(parts, tint: tint))
            if hasLegend {
                HStack(spacing: 16) {
                    partsLegend
                    if series.showsUnmeasured {
                        HStack(spacing: 6) {
                            MomentDot(tint: tint, size: 8, halo: look.cardFill)
                            Text(series.measure == .time ? "Moment" : "No amount")
                        }
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func chart(height: CGFloat) -> some View {
        DailyChartView(
            series: series, parts: parts, scale: scale, tint: tint, tooltipTint: tooltipTint,
            overlays: overlays, dotHalo: look.cardFill, scrubbed: $scrubbed
        )
        .frame(height: height)
        .accessibilityIdentifier("data.chart.\(id)")
    }

    /// The page's title names the kind, so a detail page keeps only the legend and the average.
    private var detailLegendRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                if hasLegend {
                    HStack(spacing: 16) {
                        partsLegend
                        marksLegend
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .accessibilityElement(children: .combine)
                }
                Spacer(minLength: 0)
                averageLabel
            }
            VStack(alignment: .leading, spacing: 8) {
                if hasLegend { legend }
                averageLabel
            }
        }
    }

    @ViewBuilder private func headerRow(onOpen: (() -> Void)?) -> some View {
        if let onOpen {
            Button(action: onOpen) {
                HStack(spacing: 8) {
                    header
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("data.open.\(id)")
        } else {
            header
        }
    }

    /// The averages sit in the header, not on the chart, so they never cover the latest bars or Moment dots.
    private var header: some View {
        let stacked = dynamicTypeSize >= .xxxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            HStack(spacing: 12) {
                KindIcon(asset: iconAsset, symbol: symbol, tint: tint, size: 32, badge: true)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    title.font(.headline)
                    if scale.axisTitles == nil {
                        Text(scale.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if !stacked { Spacer(minLength: 8) }
            VStack(alignment: stacked ? .leading : .trailing, spacing: 4) {
                averageLabel
                if let sides {
                    sides
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("Average per Side: \(sides)"))
                }
            }
        }
    }

    /// The average the chart's dashed line draws, keyed to it by a matching dash.
    @ViewBuilder private var averageLabel: some View {
        if let perEntryTitle, let average = series.perEntryAverage {
            Text("\(Text(perEntryTitle)) \(scale.average(average))")
                .font(.caption.monospacedDigit())
        } else if let average = series.dailyAverage, average > 0 {
            AveragePill(text: Text(series.measure == .time && series.hasUnmeasured ? "Avg \(scale.average(average)) timed" : "Avg \(scale.average(average))"))
        }
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                partsLegend
                marksLegend
            }
            VStack(alignment: .leading, spacing: 6) {
                if !parts.isEmpty { HStack(spacing: 16) { partsLegend } }
                HStack(spacing: 16) { marksLegend }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var partsLegend: some View {
        ForEach(parts, id: \.part) { part in
            HStack(spacing: 6) {
                Circle().fill(part.color).frame(width: 10, height: 10)
                Text(part.title)
            }
        }
    }

    @ViewBuilder private var marksLegend: some View {
        if series.showsUnmeasured {
            if series.measure == .time {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(parts.first?.color ?? AnyShapeStyle(tint)).frame(width: 10, height: 10)
                    Text("Bar = timed")
                }
            }
            HStack(spacing: 6) {
                MomentDot(tint: tint, size: 8, halo: look.cardFill)
                Text(series.measure == .time ? "Dot = Moment" : "Dot = no amount")
            }
        }
    }
}

private func swatch<Part>(_ parts: [ChartPart<Part>], tint: Color) -> [AnyShapeStyle] {
    parts.isEmpty ? [AnyShapeStyle(tint)] : parts.map(\.color)
}

private struct AxisTitles: View {
    let titles: (daily: String, perEntry: String)
    let swatch: [AnyShapeStyle]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                daily
                Spacer(minLength: 8)
                perEntry
            }
            VStack(alignment: .leading, spacing: 6) {
                daily
                perEntry
            }
        }
        .font(.caption)
        .foregroundStyle(.primary.opacity(0.76))
        .accessibilityElement(children: .combine)
    }

    private var daily: some View {
        HStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(swatch.indices, id: \.self) { Rectangle().fill(swatch[$0]) }
            }
            .frame(width: 10, height: 10)
            .clipShape(.circle)
            .accessibilityHidden(true)
            Text(titles.daily)
        }
    }

    private var perEntry: some View {
        HStack(spacing: 6) {
            AverageDash()
            Text(titles.perEntry)
        }
    }
}

private struct AveragePill: View {
    let text: Text

    var body: some View {
        HStack(spacing: 5) {
            AverageDash()
            text
        }
        .font(.caption.weight(.semibold).monospacedDigit())
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color(.secondarySystemGroupedBackground), in: .capsule)
        .overlay(Capsule().strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
    }
}

/// Teal, apart from the muted average line, so a Goal reads as a target and not as data.
private enum GoalLine {
    static let tint = Color.teal.opacity(0.8)
    static let dash: [CGFloat] = [5, 4]
}

private struct GoalDash: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 1))
            path.addLine(to: CGPoint(x: 14, y: 1))
        }
        .stroke(GoalLine.tint, style: StrokeStyle(lineWidth: 1.5, dash: GoalLine.dash))
        .frame(width: 14, height: 2)
        .accessibilityHidden(true)
    }
}

private struct AverageDash: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 1))
            path.addLine(to: CGPoint(x: 14, y: 1))
        }
        .stroke(Color.primary.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
        .frame(width: 14, height: 2)
        .accessibilityHidden(true)
    }
}

extension DailySeries {
    /// Marks each day's unmeasured Entries with dots, since they add nothing to the bars: Moments on a time chart,
    /// feeds with no amount on a volume chart.
    fileprivate var showsUnmeasured: Bool {
        (measure == .time || measure == .volume) && hasUnmeasured
    }
}

private struct DailyChartView<Part: Hashable & Sendable>: View {
    let series: DailySeries<Part>
    let parts: [ChartPart<Part>]
    let scale: ChartScale
    let tint: Color
    let tooltipTint: Color?
    var overlays: [GoalChartOverlay] = []
    var dotHalo = Color(.secondarySystemGroupedBackground)
    /// The lead chart's look: past days softened with today's at full strength, labels on the right, no average line.
    var featured = false

    @Binding var scrubbed: Date?

    var body: some View {
        chart
            .dayScrub(series.points.map(\.day), scrubbed: $scrubbed, tint: tooltipTint) { tooltipText(series.points[$0]) }
            .accessibilityElement(children: .contain)
    }

    private func barOpacity(on day: Date) -> Double {
        if tooltipTint != nil, let scrubbed { return day == scrubbed ? 1 : 0.34 }
        return featured && day != series.points.last?.day ? 0.62 : 1
    }

    private var density: MomentDots.Density {
        switch series.points.count {
        case ...7: .roomy
        case ...14: .snug
        default: .tight
        }
    }

    /// The bars' axis, with headroom above the tallest for its stack of dots, reaching every Goal's target too.
    private var barAxis: NiceAxis {
        let tallest = (series.points.map(\.total).max() ?? 0) / scale.rawPerPlotted
        let highestGoal = (overlays.flatMap(\.points).map(\.comparison.upperBound).max() ?? 0) / scale.rawPerPlotted
        return NiceAxis(covering: max(tallest * (series.showsUnmeasured ? density.headroom : 1), highestGoal))
    }

    private var chartEnd: Date {
        Calendar.current.date(byAdding: .day, value: 1, to: series.points.last!.day)!
    }

    /// A target the same every day draws as a flat line or band. Partial or changing targets draw only over the days they cover.
    @ChartContentBuilder private func goalMarks(_ overlay: GoalChartOverlay) -> some ChartContent {
        let dash = StrokeStyle(lineWidth: 1.5, dash: GoalLine.dash)
        if overlay.points.count == series.points.count,
            Set(overlay.points.map(\.comparison)).count == 1,
            let comparison = overlay.points.first?.comparison
        {
            switch comparison {
            case .atLeast(let value), .atMost(let value):
                RuleMark(y: .value("Goal", value / scale.rawPerPlotted))
                    .foregroundStyle(GoalLine.tint)
                    .lineStyle(dash)
                    .accessibilityHidden(true)
            case .range(let minimum, let maximum):
                RectangleMark(
                    xStart: .value("Day", series.points.first!.day), xEnd: .value("Day", chartEnd),
                    yStart: .value("Goal", minimum / scale.rawPerPlotted), yEnd: .value("Goal", maximum / scale.rawPerPlotted)
                )
                .foregroundStyle(Color.teal.opacity(0.10))
                .accessibilityHidden(true)
                ForEach([minimum, maximum], id: \.self) { edge in
                    RuleMark(y: .value("Goal", edge / scale.rawPerPlotted))
                        .foregroundStyle(GoalLine.tint)
                        .lineStyle(dash)
                        .accessibilityHidden(true)
                }
            }
        } else {
            let runs = goalRuns(overlay.points)
            ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                switch run.comparison {
                case .atLeast(let value), .atMost(let value):
                    RuleMark(xStart: .value("Day", run.start), xEnd: .value("Day", run.end), y: .value("Goal", value / scale.rawPerPlotted))
                        .foregroundStyle(GoalLine.tint)
                        .lineStyle(dash)
                        .accessibilityHidden(true)
                case .range(let minimum, let maximum):
                    RectangleMark(
                        xStart: .value("Day", run.start), xEnd: .value("Day", run.end),
                        yStart: .value("Goal", minimum / scale.rawPerPlotted), yEnd: .value("Goal", maximum / scale.rawPerPlotted)
                    )
                    .foregroundStyle(Color.teal.opacity(0.10))
                    .accessibilityHidden(true)
                    RuleMark(xStart: .value("Day", run.start), xEnd: .value("Day", run.end), y: .value("Goal", minimum / scale.rawPerPlotted))
                        .foregroundStyle(GoalLine.tint)
                        .lineStyle(dash)
                        .accessibilityHidden(true)
                    RuleMark(xStart: .value("Day", run.start), xEnd: .value("Day", run.end), y: .value("Goal", maximum / scale.rawPerPlotted))
                        .foregroundStyle(GoalLine.tint)
                        .lineStyle(dash)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private func goalRuns(_ points: [GoalChartTargetPoint]) -> [(start: Date, end: Date, comparison: GoalComparison)] {
        let calendar = Calendar.current
        var runs: [(start: Date, end: Date, comparison: GoalComparison)] = []
        for point in points {
            let dayEnd = calendar.date(byAdding: .day, value: 1, to: point.day)!
            if let last = runs.last, last.comparison == point.comparison, last.end == point.day {
                runs[runs.count - 1].end = dayEnd
            } else {
                runs.append((start: point.day, end: dayEnd, comparison: point.comparison))
            }
        }
        return runs
    }

    /// The per-Entry axis, sharing the bars' gridlines.
    private var averageAxis: NiceAxis? {
        guard !featured, let rawPerPlotted = scale.perEntryRawPerPlotted, let highest = series.points.compactMap(\.perEntryAverage).max() else { return nil }
        return NiceAxis(covering: highest / rawPerPlotted, intervals: barAxis.intervals)
    }

    /// Where a per-Entry average sits on the bars' axis.
    private func plotted(average: Double, on axis: NiceAxis) -> Double {
        average / (scale.perEntryRawPerPlotted ?? 1) / axis.step * barAxis.step
    }

    /// Runs of days with an average, so a day without one leaves a gap in the line.
    private var averageRuns: [[DailyPoint<Part>]] {
        series.points.split { $0.perEntryAverage == nil }.map(Array.init)
    }

    private func tick(_ plotted: Double) -> String {
        plotted.formatted(.number.precision(.fractionLength(0...2)))
    }

    private var chart: some View {
        let barAxis = barAxis
        let averageAxis = averageAxis
        let bareTicks = averageAxis != nil && scale.axisTitles != nil
        return Chart {
            if let scrubbed, tooltipTint != nil {
                RuleMark(x: .value("Day", middle(of: scrubbed)))
                    .foregroundStyle(tint.opacity(0.65))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
            }
            ForEach(series.points, id: \.day) { point in
                if parts.isEmpty {
                    BarMark(x: .value("Day", point.day, unit: .day), y: .value("Total", point.total / scale.rawPerPlotted))
                        .foregroundStyle(tint)
                        .opacity(barOpacity(on: point.day))
                        .barCap(.top)
                        .accessibilityLabel(Text(point.day, format: .dateTime.weekday(.wide).month().day()))
                        .accessibilityValue(Text(scale.value(point.total)))
                } else {
                    let values = parts.map { point.parts[$0.part] ?? 0 }
                    let caps = ChartBarCap.stacked(values)
                    ForEach(parts.indices, id: \.self) { index in
                        let part = parts[index]
                        let value = values[index]
                        BarMark(x: .value("Day", point.day, unit: .day), y: .value("Total", value / scale.rawPerPlotted))
                            .foregroundStyle(part.color)
                            .opacity(barOpacity(on: point.day))
                            .barCap(caps[index])
                            .accessibilityLabel(Text(point.day, format: .dateTime.weekday(.wide).month().day()))
                            .accessibilityValue(Text("\(Text(part.title)) \(scale.value(value))"))
                    }
                }
            }
            // Drawn before the dots so they sit on top of the dashed line.
            if let averageAxis {
                ForEach(Array(averageRuns.enumerated()), id: \.offset) { run, points in
                    ForEach(points, id: \.day) { point in
                        let average = point.perEntryAverage ?? 0
                        if points.count == 1 {
                            PointMark(x: .value("Day", middle(of: point.day)), y: .value("Average", plotted(average: average, on: averageAxis)))
                                .symbolSize(24)
                                .foregroundStyle(Color.primary.opacity(0.7))
                                .accessibilityLabel(Text(point.day, format: .dateTime.weekday(.wide).month().day()))
                                .accessibilityValue(Text("Average \(scale.value(average))"))
                        } else {
                            LineMark(
                                x: .value("Day", middle(of: point.day)), y: .value("Average", plotted(average: average, on: averageAxis)), series: .value("Run", run)
                            )
                            .foregroundStyle(Color.primary.opacity(0.7))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .accessibilityLabel(Text(point.day, format: .dateTime.weekday(.wide).month().day()))
                            .accessibilityValue(Text("Average \(scale.value(average))"))
                        }
                    }
                }
            } else if !featured, let average = series.dailyAverage, average > 0 {
                RuleMark(y: .value("Average", average / scale.rawPerPlotted))
                    .foregroundStyle(Color.primary.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .accessibilityHidden(true)
            }
            ForEach(overlays) { overlay in
                goalMarks(overlay)
            }
            if series.showsUnmeasured {
                ForEach(series.points.filter { $0.unmeasured > 0 }, id: \.day) { point in
                    PointMark(x: .value("Day", point.day, unit: .day), y: .value("Total", point.total / scale.rawPerPlotted))
                        .opacity(0)
                        .annotation(position: .top, alignment: .center, spacing: 3) {
                            MomentDots(count: point.unmeasured, density: density, tint: tint, halo: dotHalo)
                                .opacity(barOpacity(on: point.day))
                        }
                        .accessibilityLabel(Text(point.day, format: .dateTime.weekday(.wide).month().day()))
                        .accessibilityValue(
                            series.measure == .time ? Text("^[\(point.unmeasured) Moment](inflect: true)") : Text("\(point.unmeasured) with no amount")
                        )
                }
            }
            if let scrubbed, tooltipTint == nil {
                RuleMark(x: .value("Day", middle(of: scrubbed)))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: series.points.first!.day...chartEnd)
        .chartYScale(domain: 0...barAxis.top)
        .chartXAxis { dayAxisMarks(series.points.map(\.day)) }
        .chartYAxis {
            AxisMarks(position: featured ? .trailing : .leading, values: barAxis.ticks) { value in
                AxisGridLine()
                if let plotted = value.as(Double.self), let label = bareTicks ? tick(plotted) : scale.axisLabel(plotted) {
                    AxisValueLabel { Text(label) }
                }
            }
        }
    }

    private func tooltipText(_ point: DailyPoint<Part>) -> Text {
        let total = scale.value(point.total)
        guard tooltipTint != nil else {
            let day = point.day.formatted(.dateTime.month(.defaultDigits).day())
            return Text(verbatim: "\(day) · \(total)")
        }

        let sessions = Text("^[\(point.sessionCount) session](inflect: true)")
        let summary: Text
        if series.measure == .count || point.total == 0 {
            summary = sessions
        } else if point.sessionCount == 0 {
            summary = Text(total)
        } else {
            summary = Text("\(total) · \(sessions)")
        }

        let date = point.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        let detail = point.perEntryAverage.map { Text("\(date) · avg \(scale.value($0))") } ?? Text(date)
        return Text("\(summary.font(.subheadline.bold()))\n\(detail.font(.caption.weight(.medium)))")
    }
}

extension View {
    /// Press and hold a day chart, then drag across it, to pick a day: `scrubbed` holds that day while the finger
    /// is down, and `text` for the day's index in `days` shows in a tooltip just above the plot. The pick is a day,
    /// not an index, so it can't point past the end of `days`, and a new set of days drops it.
    func dayScrub(_ days: [Date], scrubbed: Binding<Date?>, tint: Color? = nil, text: @escaping (Int) -> Text) -> some View {
        modifier(DayScrub(days: days, scrubbed: scrubbed, tint: tint, text: text))
    }
}

private struct DayScrub: ViewModifier {
    let days: [Date]
    @Binding var scrubbed: Date?
    let tint: Color?
    let text: (Int) -> Text

    /// The middle of the scrubbed day's bar across the chart.
    @State private var x: CGFloat = 0
    @State private var tooltipSize: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    ChartScrubGestureOverlay { location in
                        let scrub = location.flatMap { self.scrub(at: $0, proxy: proxy, geometry: geometry) }
                        if let scrub { x = scrub.x }
                        scrubbed = scrub?.day
                    }
                    .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .topLeading) { tooltip }
            .sensoryFeedback(.selection, trigger: scrubbed) { _, new in new != nil }
            .onChange(of: days) { scrubbed = nil }
    }

    /// Sits just above the plot, slid sideways so it never runs past either edge of the chart, and wraps when it's
    /// wider than the chart, as at the largest text sizes.
    @ViewBuilder private var tooltip: some View {
        if let scrubbed, let index = days.firstIndex(of: scrubbed) {
            GeometryReader { geometry in
                let offsetX = min(max(x - tooltipSize.width / 2, 0), max(geometry.size.width - tooltipSize.width, 0))
                tooltipLabel(text(index), pointerX: x - offsetX)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGSize.self, of: \.size) { tooltipSize = $0 }
                    .offset(x: offsetX, y: -tooltipSize.height - 4)
                    .accessibilityIdentifier("data.chart.tooltip")
            }
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder private func tooltipLabel(_ label: Text, pointerX: CGFloat) -> some View {
        if let tint {
            let bubble = TooltipBubbleShape(pointerX: pointerX)
            label
                .monospacedDigit()
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .padding(.bottom, TooltipBubbleShape.pointerHeight)
                .background {
                    bubble.fill(tint)
                        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                }
        } else {
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            label
                .font(.caption.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(.secondarySystemGroupedBackground), in: shape)
                .overlay(shape.strokeBorder(.separator, lineWidth: 0.5))
        }
    }

    private func scrub(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> (day: Date, x: CGFloat)? {
        guard let first = days.first, let last = days.last, let plotFrame = proxy.plotFrame else { return nil }
        let plot = geometry[plotFrame]
        let x = min(max(location.x, plot.minX), plot.maxX) - plot.minX
        guard let date: Date = proxy.value(atX: x) else { return nil }
        let day = Calendar.current.startOfDay(for: date)
        let scrubbed = days.contains(day) ? day : date < first ? first : last
        guard let middleX = proxy.position(forX: middle(of: scrubbed)) else { return nil }
        return (scrubbed, plot.minX + middleX)
    }

}

private struct TooltipBubbleShape: Shape {
    static let pointerHeight: CGFloat = 6
    let pointerX: CGFloat

    func path(in rect: CGRect) -> Path {
        let body = rect.divided(atDistance: Self.pointerHeight, from: .maxYEdge).remainder
        let radius = min(body.height / 2, 16)
        let x = min(max(pointerX, radius + 6), body.width - radius - 6)
        var path = Path(roundedRect: body, cornerRadius: radius)
        path.move(to: CGPoint(x: x - 6, y: body.maxY))
        path.addLine(to: CGPoint(x: x + 6, y: body.maxY))
        path.addLine(to: CGPoint(x: x, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

func middle(of day: Date) -> Date {
    let interval = Calendar.current.dateInterval(of: .day, for: day)!
    return interval.start.addingTimeInterval(interval.duration / 2)
}

/// A weekday under each day of a week, else a date every few days.
@AxisContentBuilder func dayAxisMarks(_ days: [Date]) -> some AxisContent {
    if days.count <= 7 {
        AxisMarks(values: .stride(by: .day)) { _ in
            AxisGridLine()
            AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true)
        }
    } else {
        AxisMarks(preset: .aligned, values: labeledDays(days)) { _ in
            AxisGridLine()
            AxisValueLabel(format: .dateTime.month(.defaultDigits).day(), collisionResolution: .disabled)
        }
    }
}

/// The middle of every third day (14 days) or every seventh day (30 days), counted back from today so today
/// always has a label. Marks sit mid-day so each label lands under its own bar, and the `.aligned` preset keeps
/// today's label inside the plot instead of letting Charts drop it.
private func labeledDays(_ days: [Date]) -> [Date] {
    let step = days.count <= 14 ? 3 : 7
    let last = days.count - 1
    return days.indices
        .filter { (last - $0) % step == 0 }
        .map { middle(of: days[$0]) }
}

/// A press-and-hold that turns into a drag, so a quick swipe over the chart still scrolls the list around it.
private struct ChartScrubGestureOverlay: UIViewRepresentable {
    /// Where the finger is while scrubbing, then `nil` once it lifts.
    let onScrub: (CGPoint?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onScrub: onScrub)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pressed(_:)))
        press.minimumPressDuration = 0.22
        press.allowableMovement = 12
        view.addGestureRecognizer(press)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onScrub = onScrub
    }

    @MainActor final class Coordinator: NSObject {
        var onScrub: (CGPoint?) -> Void

        init(onScrub: @escaping (CGPoint?) -> Void) {
            self.onScrub = onScrub
        }

        @objc func pressed(_ press: UILongPressGestureRecognizer) {
            switch press.state {
            case .began, .changed: onScrub(press.location(in: press.view))
            default: onScrub(nil)
            }
        }
    }
}

private struct MomentDot: View {
    let tint: Color
    let size: CGFloat
    var halo = Color(.secondarySystemGroupedBackground)

    var body: some View {
        Circle()
            .fill(tint)
            .frame(width: size, height: size)
            .padding(1.5)
            .background(halo, in: .circle)
    }
}

/// A day's Moments as a short stack of dots, or one dot and a count when they wouldn't fit above a bar this narrow.
private struct MomentDots: View {
    enum Density {
        case roomy, snug, tight

        var maxDots: Int {
            switch self {
            case .roomy: 3
            case .snug: 2
            case .tight: 1
            }
        }

        var dotSize: CGFloat {
            switch self {
            case .roomy: 8
            case .snug: 6
            case .tight: 5
            }
        }

        /// How far past the tallest bar the Y axis reaches, so the tallest stack of dots stays inside the chart.
        var headroom: Double {
            switch self {
            case .roomy: 1.35
            case .snug: 1.3
            case .tight: 1.1
            }
        }
    }

    let count: Int
    let density: Density
    let tint: Color
    var halo = Color(.secondarySystemGroupedBackground)

    var body: some View {
        VStack(spacing: 1) {
            if count > density.maxDots && density != .tight {
                Text("×\(count)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(tint)
                MomentDot(tint: tint, size: density.dotSize, halo: halo)
            } else {
                ForEach(0..<min(count, density.maxDots), id: \.self) { _ in
                    MomentDot(tint: tint, size: density.dotSize, halo: halo)
                }
            }
        }
    }
}
