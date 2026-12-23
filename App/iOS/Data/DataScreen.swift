import BabylogCore
import SwiftUI

struct DataScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.windowLayout) private var layout
    let baby: Baby

    @State private var isLandscape = false

    private var isWide: Bool { layout.mode == .wideTabs }

    var body: some View {
        @Bindable var window = window
        NavigationStack {
            ScrollViewReader { proxy in
                TimelineView(.everyMinute) { _ in
                    let summary: RollingSummary? = isWide ? nil : model.read(nil) { try model.store.last24Hours(for: baby.id) }
                    let charts = model.read(nil) { try model.store.dailyCharts(for: baby.id, range: model.dataChartRange) }
                    let featured = FeaturedChart(charts)
                    List {
                        if isWide { patterns }
                        if model.insights.report?.babyID == baby.id, let highlight = model.insights.highlight {
                            HighlightSection(highlight: highlight) { window.dataSheet = .highlight(highlight) }
                        }
                        if !isWide {
                            DataGoalsSection(baby: baby)
                        }
                        if let summary {
                            DesignListRow { Last24HoursCard(summary: summary, unitSystem: model.unitSystem) }
                        }
                        if !isWide { patterns }
                        daily(featured, charts)
                        dailyCharts(charts, featured: featured)
                    }
                    .outfitList(.data)
                    .preservesScrollOffset(for: .data, babyID: baby.id)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        TimerBarSpacer()
                    }
                    .task(id: InsightsKey(baby: baby.id, units: model.unitSystem, log: model.read("") { try model.store.insightFingerprint(for: baby.id) })) {
                        model.attempt { try model.insights.load(for: baby, unitSystem: model.unitSystem) }
                    }
                }
                .onChange(of: window.dataScrollTarget) { _, target in
                    guard let target else { return }
                    window.dataScrollTarget = nil
                    withAnimation { proxy.scrollTo(target, anchor: .top) }
                }
            }
            .navigationDestination(item: $window.dataDetail) { kind in
                FeedingDetailScreen(baby: baby, kind: kind)
            }
            .navigationDestination(isPresented: $window.showsMilkFlow) {
                MilkFlowScreen(familyID: baby.familyID)
            }
            .goalDestinations(for: baby, in: isWide ? nil : window)
            .babyHeaderBar(baby) {
                if model.insights.availability.route != nil {
                    Button { ask(about: nil) } label: {
                        Image(systemName: "bubble.left.and.text.bubble.right")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(width: BabyHeaderMetrics.barControlSize, height: BabyHeaderMetrics.barControlSize)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel("Ask")
                    .accessibilityIdentifier("data.ask")
                }
            }
            .centeredColumn()
        }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width > proxy.size.height
        } action: { landscape in
            isLandscape = landscape
        }
    }

    private func goalOverlays(subject: GoalSubject, measure: DailyMeasure, days: [Date]) -> [GoalChartOverlay] {
        model.read([]) { try model.store.goalChartOverlays(for: baby.id, subject: subject, measure: measure, days: days) }
    }

    private var patterns: some View {
        DailyPatternsSection(
            patterns: model.read(nil) { try model.store.dailyPatterns(for: baby.id) },
            unitSystem: model.unitSystem,
            hourHeight: isWide ? (isLandscape ? 19 : 27) : DailyPatternsSection.defaultHourHeight,
            showsDateRange: isWide
        )
    }

    private func dailyCharts(_ charts: DailyCharts?, featured: FeaturedChart?) -> some View {
        @Bindable var model = model
        return DailyChartsSection(
            charts: charts,
            range: $model.dataChartRange,
            unitSystem: model.unitSystem,
            open: { window.dataDetail = $0 },
            milkFlow: model.read(nil) { try model.store.milkFlow(in: baby.familyID, range: model.dataChartRange) },
            openMilkFlow: { window.showsMilkFlow = true },
            featured: featured,
            goalOverlays: goalOverlays
        )
    }

    /// The Daily header over the featured chart's card.
    private func daily(_ featured: FeaturedChart, _ charts: DailyCharts?) -> some View {
        DesignListRow {
            VStack(alignment: .leading, spacing: 0) {
                DesignSectionHeader("Daily") { rangeMenu }
                FeaturedChartCard(
                    featured: featured,
                    charts: charts,
                    range: model.dataChartRange,
                    unitSystem: model.unitSystem,
                    open: { window.dataDetail = $0 },
                    goalOverlays: goalOverlays
                )
                .padding(17)
                .homeCard()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("data.card.\(featured.kind?.rawValue ?? "featured")")
            }
        }
        .id(DataCard.scrollID(featured.kind?.rawValue ?? "featured"))
    }

    /// "7 days ⌄", choosing the range every chart on the tab covers.
    private var rangeMenu: some View {
        @Bindable var model = model
        return Menu {
            Picker("Days", selection: $model.dataChartRange) {
                ForEach(ChartRange.allCases, id: \.self) { range in
                    Text("\(range.rawValue) days").tag(range)
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text("\(model.dataChartRange.rawValue) days")
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .font(.subheadline)
        }
        .tint(.secondary)
        .accessibilityIdentifier("data.range")
    }

    private func ask(about seed: Highlight?) {
        window.dataSheet = model.insights.hasAcknowledgedAI ? .ask(model.makeAskController(for: baby, seedHighlight: seed)) : .acknowledgment(then: .ask(seed: seed))
    }
}

private struct InsightsKey: Hashable {
    let baby: BabyID
    let units: UnitSystem
    let log: String
}

enum DataSheet: Identifiable {
    case highlight(Highlight)
    case acknowledgment(then: DataSheetFollowUp?)
    case ask(AskSessionController)

    var id: String {
        switch self {
        case .highlight(let highlight): "highlight.\(highlight.id)"
        case .acknowledgment: "acknowledgment"
        case .ask(let controller): "ask.\(ObjectIdentifier(controller).hashValue)"
        }
    }
}
