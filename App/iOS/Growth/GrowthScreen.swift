import BabylogCore
import Charts
import SwiftUI

struct GrowthPoint: Identifiable {
    let id: EntryID
    let measurement: BabyMeasurement
    let age: GrowthAge
    let percentile: Percentile?

    var months: Double { Double(age.chartedDays) / GrowthReferences.daysPerMonth }
    var isCharted: Bool { age.chartedDays >= 0 }
}

struct GrowthScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openEntryEditor) private var openEntryEditor
    @Environment(\.colorScheme) private var colorScheme
    @Environment(WindowState.self) private var window
    let baby: Baby

    @State private var selectedID: EntryID?

    private var kind: MeasurementKind { window.growthKind }

    var body: some View {
        let points = growthPoints
        let selected = points.first { $0.id == selectedID }
        NavigationStack {
            List {
                growthSections(points, selected: selected)
            }
            .outfitList(.growth)
            .preservesScrollOffset(for: .growth, babyID: baby.id)
            .babyHeaderBar(baby) {
                BabyHeaderActionButton(icon: "ui-plus", iconSize: 22, accessibilityLabel: "Add Measurement", action: addMeasurement)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                TimerBarSpacer()
            }
            .centeredColumn()
            .onChange(of: kind) { selectedID = nil }
            .onChange(of: baby.id) { selectedID = nil }
        }
    }

    private var picker: some View {
        @Bindable var window = window
        return Picker("Measurement", selection: $window.growthKind) {
            ForEach(MeasurementKind.allCases, id: \.self) { kind in
                Text(kind.shortTitle).tag(kind)
            }
        }
        .pickerStyle(.segmented)
    }

    private func chart(_ points: [GrowthPoint], tint: Color = .accentColor) -> some View {
        GrowthChart(
            points: points.filter(\.isCharted),
            curves: curves(through: points),
            unit: model.unitSystem.chartUnit(for: kind),
            tint: tint,
            selectedID: $selectedID
        )
    }

    private var footnotes: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Gray lines show percentiles. WHO curves to 24 months, CDC after.")
            if baby.daysBornEarly() != nil {
                Text("\(baby.name) was born more than 3 weeks early, so growth is charted by Corrected age until 24 months.")
            }
        }
    }

    private func addMeasurement() {
        openEntryEditor(.logging(.measurement(BabyMeasurement(at: model.store.now, kind: kind, value: 0)), for: baby.id))
    }

    @ViewBuilder private func growthSections(_ points: [GrowthPoint], selected: GrowthPoint?) -> some View {
        DesignListRow(containsCard: false) {
            picker
                .coversPrint()
                .padding(.top, 6)
                .padding(.bottom, 12)
        }
        DesignListRow(containsCard: false) {
            GrowthCard(
                baby: baby,
                shown: selected ?? points.max { $0.measurement.at < $1.measurement.at },
                isSelected: selected != nil,
                unit: model.unitSystem.chartUnit(for: kind),
                chart: chart(points, tint: .growthGreen(colorScheme)),
                footnotes: footnotes
            )
            .coversPrint()
            .padding(EdgeInsets(top: 7, leading: 5, bottom: 16, trailing: 5))
        }
        DesignListRow {
            VStack(alignment: .leading, spacing: 0) {
                DesignSectionHeader("Measurements") {
                    Button("Add", action: addMeasurement)
                        .foregroundStyle(.tint)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                measurementRows(points)
            }
            .padding(.bottom, 6)
            .homeCard()
            .padding(.top, 6)
        }
    }

    private func measurementRows(_ points: [GrowthPoint]) -> some View {
        VStack(spacing: 0) {
            ForEach(points) { point in
                if point.id != points.first?.id {
                    Divider().padding(.leading, 16)
                }
                Button {
                    selectedID = point.id
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.unitSystem.formatted(point.measurement))
                                .font(.subheadline.weight(.medium))
                            Text(point.measurement.at, format: .dateTime.year().month().day())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Text(point.percentile?.formatted ?? "")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(point.id == selectedID ? .isSelected : [])
            }
        }
    }

    private var growthPoints: [GrowthPoint] {
        model.read([]) { try model.store.entries(for: baby.id, kind: .measurement) }.compactMap { entry in
            guard case .measurement(let measurement) = entry.payload, measurement.kind == kind else { return nil }
            return GrowthPoint(
                id: entry.id,
                measurement: measurement,
                age: baby.growthAge(at: measurement.at),
                percentile: baby.percentile(of: measurement)
            )
        }
    }

    private func curves(through points: [GrowthPoint]) -> [ReferenceCurve] {
        let today = baby.growthAge(at: model.store.now).chartedDays
        let oldest = Double(([today] + points.map(\.age.chartedDays)).max() ?? 0)
        let tableEnd = (kind == .headCircumference ? 36 : 240) * GrowthReferences.daysPerMonth
        let end = min(max(oldest + GrowthReferences.daysPerMonth, 3 * GrowthReferences.daysPerMonth), tableEnd)
        return GrowthReferences.bundled.curves(for: kind, sex: baby.sex, ageInDays: 0...end, step: max(1, (end / 150).rounded()))
    }
}

private struct GrowthChart: View {
    let points: [GrowthPoint]
    let curves: [ReferenceCurve]
    let unit: DisplayUnit
    var tint = Color.accentColor
    @Binding var selectedID: EntryID?

    @ScaledMetric(relativeTo: .caption2) private var labelSpacing: CGFloat = 18
    @ScaledMetric(relativeTo: .caption2) private var labelWidth: CGFloat = 31
    private let leaderLength: CGFloat = 16

    var body: some View {
        let byAge = points.sorted { $0.age.chartedDays < $1.age.chartedDays }
        Chart {
            ForEach(curves) { curve in
                ForEach(curve.points, id: \.ageInDays) { point in
                    LineMark(
                        x: .value("Age", point.ageInDays / GrowthReferences.daysPerMonth),
                        y: .value("Value", plotted(point.value)),
                        series: .value("Line", "P\(curve.percentile)")
                    )
                    .foregroundStyle(.gray.opacity(curve.percentile == 50 ? 0.8 : 0.45))
                    .lineStyle(StrokeStyle(lineWidth: curve.percentile == 50 ? 1.5 : 1, dash: [3, 97].contains(curve.percentile) ? [4, 3] : []))
                }
            }
            ForEach(byAge) { point in
                LineMark(
                    x: .value("Age", point.months),
                    y: .value("Value", plotted(point.measurement.value)),
                    series: .value("Line", "Baby")
                )
                .foregroundStyle(tint)
                PointMark(
                    x: .value("Age", point.months),
                    y: .value("Value", plotted(point.measurement.value))
                )
                .foregroundStyle(tint)
                .symbolSize(point.id == selectedID ? 160 : 50)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxisLabel(String(localized: "Age in months"))
        .chartYAxis { AxisMarks(position: .leading) }
        .chartYAxisLabel(position: .leading) { Text(unit.symbol) }
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let frame = proxy.plotFrame {
                    curveLabels(plot: geometry[frame], proxy: proxy)
                }
                Rectangle()
                    .fill(.clear)
                    .contentShape(.rect)
                    .onTapGesture { location in
                        select(at: location, proxy: proxy, geometry: geometry)
                    }
            }
        }
        .padding(.trailing, leaderLength + labelWidth + 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("growth.chart")
        .accessibilityValue(curves.filter { !$0.points.isEmpty }.map { "\($0.percentile)" }.formatted(.list(type: .and)))
    }

    private func curveLabels(plot: CGRect, proxy: ChartProxy) -> some View {
        let ends = curves.compactMap { curve in
            curve.points.last.flatMap { proxy.position(forY: plotted($0.value)) }.map { (percentile: curve.percentile, y: plot.minY + $0) }
        }
        let labels = CurveLabels.positions(for: ends.map { Double($0.y) }, spacing: labelSpacing, within: Double(plot.minY)...Double(plot.maxY))
        return ForEach(Array(zip(ends, labels)), id: \.0.percentile) { end, label in
            Path { line in
                line.move(to: CGPoint(x: plot.maxX + 2, y: end.y))
                line.addLine(to: CGPoint(x: plot.maxX + leaderLength, y: label))
            }
            .stroke(Color.secondary.opacity(0.7), lineWidth: 0.8)
            Text(NumberFormatter.localizedString(from: NSNumber(value: end.percentile), number: .ordinal))
                .font(.caption2.weight(end.percentile == 50 ? .semibold : .regular))
                .foregroundStyle(.primary.opacity(end.percentile == 50 ? 0.95 : 0.72))
                .fixedSize()
                .frame(width: labelWidth, alignment: .leading)
                .position(x: plot.maxX + leaderLength + 4 + labelWidth / 2, y: label)
        }
        .accessibilityHidden(true)
    }

    private func plotted(_ metric: Double) -> Double {
        metric / unit.metric(from: 1)
    }

    private func select(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
        guard let plotFrame = proxy.plotFrame else { return }
        let origin = geometry[plotFrame].origin
        let tap = CGPoint(x: location.x - origin.x, y: location.y - origin.y)
        let nearest = points.compactMap { point -> (EntryID, CGFloat)? in
            guard let position = proxy.position(for: (point.months, plotted(point.measurement.value))) else { return nil }
            return (point.id, hypot(position.x - tap.x, position.y - tap.y))
        }.min { $0.1 < $1.1 }
        selectedID = nearest.flatMap { $0.1 < 44 ? $0.0 : nil }
    }
}

private struct GrowthAges: View {
    let baby: Baby
    let point: GrowthPoint

    var body: some View {
        LabeledContent("Age", value: baby.age(at: point.measurement.at).formatted)
            .accessibilityIdentifier("growth.detail.age")
        if let corrected = baby.correctedAge(at: point.measurement.at) {
            LabeledContent("Corrected age", value: corrected.formatted)
                .accessibilityIdentifier("growth.detail.correctedAge")
        }
    }
}

/// Growth summary: the shown Measurement large with its Percentile, then the chart, then the
/// tapped Measurement's ages or a hint to tap one, then what the lines mean.
private struct GrowthCard<ChartView: View, Footnotes: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let baby: Baby
    /// The tapped Measurement, else the latest. `nil` with no Measurements of this kind.
    let shown: GrowthPoint?
    let isSelected: Bool
    let unit: DisplayUnit
    let chart: ChartView
    let footnotes: Footnotes

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let shown {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        value(shown)
                        Spacer(minLength: 8)
                        percentile(shown)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        value(shown)
                        percentile(shown)
                    }
                }
                Text("\(Text(shown.measurement.at, format: .dateTime.month(.wide).day())) · \(unit.symbol) by age")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("growth.detail.date")
                    .padding(.top, 2)
            } else {
                Text("No Measurements yet.")
                    .foregroundStyle(.secondary)
            }
            chart
                .frame(height: 235)
                .padding(.top, 10)
            Group {
                if let shown, isSelected {
                    VStack(alignment: .leading, spacing: 4) {
                        GrowthAges(baby: baby, point: shown)
                    }
                    .font(.subheadline)
                } else if shown != nil {
                    Text("Tap a point to see its Percentile.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 10)
            footnotes
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
    }

    private func value(_ point: GrowthPoint) -> some View {
        Text(model.unitSystem.formatted(point.measurement))
            .font(.largeTitle.weight(.semibold).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityIdentifier("growth.detail.value")
    }

    private func percentile(_ point: GrowthPoint) -> some View {
        Text(point.percentile?.formatted ?? String(localized: "No Percentile at this age"))
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.growthGreen(colorScheme))
            .accessibilityIdentifier("growth.detail.percentile")
    }
}

extension Color {
    /// Growth line and Percentile.
    fileprivate static func growthGreen(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(rgb: 0x75DFD3) : Color(rgb: 0x118884)
    }
}
