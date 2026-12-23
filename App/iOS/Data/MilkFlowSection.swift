import BabylogCore
import Charts
import SwiftUI

/// Pumping against breast milk fed by bottle, on the Data tab. The header opens the day-by-day statement.
struct MilkFlowCard: View {
    let flow: MilkFlow
    let unitSystem: UnitSystem
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: open) {
                HStack(spacing: 8) {
                    header.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("data.open.milkFlow")
            StatsStrip(stats: [
                Stat(id: "pumpedPerDay", title: "Pumped / day", value: flow.runRate.map { unitSystem.formatted(Volume(milliliters: $0.pumped)) } ?? "—"),
                Stat(id: "usedPerDay", title: "Used / day", value: flow.runRate.map { unitSystem.formatted(Volume(milliliters: $0.used)) } ?? "—"),
                netStat(id: "netPerDay", title: "Net / day", flow.runRate?.net, unitSystem: unitSystem),
            ])
            MilkFlowLegend(flow: flow)
            MilkFlowChart(flow: flow, unitSystem: unitSystem)
                .frame(height: 180)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("data.card.milkFlow")
    }

    private var header: some View {
        HStack(spacing: 12) {
            KindIcon(asset: nil, symbol: "chart.line.uptrend.xyaxis", tint: MilkFlowChart.pumpedColor, size: 32, badge: true)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Milk flow").font(.headline)
                Text("Whole family · \(unitSystem.volume.symbol) per day", comment: "Milk flow card subtitle, such as Whole family · ml per day")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// A Stat for a net amount, signed and labeled as a surplus or a deficit. A dash when there's no amount yet.
func netStat(id: String, title: LocalizedStringResource, _ milliliters: Double?, unitSystem: UnitSystem) -> Stat {
    guard let milliliters else { return Stat(id: id, title: title, value: "—") }
    let detail: String? =
        switch netSign(milliliters, unitSystem: unitSystem) {
        case .plus: String(localized: "surplus", comment: "More milk pumped than fed")
        case .minus: String(localized: "deficit", comment: "More milk fed than pumped")
        case nil: nil
        }
    return Stat(id: id, title: title, value: signedVolume(milliliters, unitSystem: unitSystem), detail: detail)
}

func signedVolume(_ milliliters: Double, unitSystem: UnitSystem) -> String {
    withSign(unitSystem.formatted(Volume(milliliters: abs(milliliters))), for: milliliters, unitSystem: unitSystem)
}

/// `magnitude` with `+` for more pumped than used, `−` for less, and no sign when `milliliters` rounds to zero.
func withSign(_ magnitude: String, for milliliters: Double, unitSystem: UnitSystem) -> String {
    switch netSign(milliliters, unitSystem: unitSystem) {
    case .plus: "+\(magnitude)"
    case .minus: "−\(magnitude)"
    case nil: magnitude
    }
}

func netSign(_ milliliters: Double, unitSystem: UnitSystem) -> FloatingPointSign? {
    let unit = unitSystem.volume
    guard unit.number(unit.value(fromMetric: abs(milliliters))) != unit.number(0) else { return nil }
    return milliliters.sign
}

struct MilkFlowLegend: View {
    let flow: MilkFlow

    private var items: [(color: AnyShapeStyle, title: LocalizedStringResource)] {
        var items: [(color: AnyShapeStyle, title: LocalizedStringResource)] = [
            (AnyShapeStyle(MilkFlowChart.pumpedColor), "Pumped"), (AnyShapeStyle(MilkFlowChart.breastMilkColor), "Fed by bottle"),
        ]
        if flow.hasMixed { items.append((AnyShapeStyle(MilkFlowChart.mixedStyle), "Mixed")) }
        return items
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                ColorLegend(items: items).fixedSize()
                dailyNet
            }
            VStack(alignment: .leading, spacing: 6) {
                ColorLegend(items: items)
                dailyNet
            }
        }
    }

    private var dailyNet: some View {
        HStack(spacing: 6) {
            Capsule().fill(Color.primary).frame(width: 14, height: 2.5)
            Text("Daily net")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}

struct MilkFlowChart: View {
    static let pumpedColor = Color.purple
    static let breastMilkColor = Color.orange
    static let mixedStyle = Stripes(colors: [.orange, .blue])

    let flow: MilkFlow
    let unitSystem: UnitSystem

    @State private var scrubbed: Date?

    private var perUnit: Double { unitSystem.volume.metric(from: 1) }

    struct Scale {
        let axis: NiceAxis
        let below: Int
        let above: Int

        init(flow: MilkFlow, perUnit: Double) {
            let pumped = (flow.days.map(\.pumped).max() ?? 0) / perUnit
            let used = (flow.days.map(\.used).max() ?? 0) / perUnit
            let dailyNets = flow.dailyNet.compactMap { $0.map { $0 / perUnit } }
            let top = max(pumped, dailyNets.max() ?? 0)
            let bottom = max(used, -(dailyNets.min() ?? 0))
            let axis = NiceAxis(covering: max(top, bottom), intervals: 2)
            self.axis = axis
            let intervals = { (extent: Double) in Int((extent / axis.step - 1e-9).rounded(.up)) }
            above = max(1, intervals(top))
            below = max(0, intervals(bottom))
        }

        var ticks: [Double] { (-below...above).map { Double($0) * axis.step } }
    }

    var body: some View {
        let scale = Scale(flow: flow, perUnit: perUnit)
        Chart {
            ForEach(flow.days, id: \.day) { day in
                let label = Text(day.day, format: .dateTime.weekday(.wide).month().day())
                BarMark(x: .value("Day", day.day, unit: .day), yStart: .value("Volume", 0), yEnd: .value("Volume", day.pumped / perUnit))
                    .foregroundStyle(Self.pumpedColor)
                    .barCap(.top)
                    .accessibilityLabel(label)
                    .accessibilityValue(Text("Pumped \(unitSystem.formatted(Volume(milliliters: day.pumped)))"))
                BarMark(x: .value("Day", day.day, unit: .day), yStart: .value("Volume", 0), yEnd: .value("Volume", -day.breastMilk / perUnit))
                    .foregroundStyle(Self.breastMilkColor)
                    .barCap(day.mixed > 0 ? .none : .bottom)
                    .accessibilityLabel(label)
                    .accessibilityValue(Text("Fed by bottle \(unitSystem.formatted(Volume(milliliters: day.breastMilk)))"))
                if day.mixed > 0 {
                    BarMark(
                        x: .value("Day", day.day, unit: .day), yStart: .value("Volume", -day.breastMilk / perUnit),
                        yEnd: .value("Volume", -day.used / perUnit)
                    )
                    .foregroundStyle(Self.mixedStyle)
                    .barCap(.bottom)
                    .accessibilityLabel(label)
                    .accessibilityValue(Text("Mixed \(unitSystem.formatted(Volume(milliliters: day.mixed)))"))
                }
            }
            RuleMark(y: .value("Zero", 0))
                .foregroundStyle(Color.primary.opacity(0.85))
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .accessibilityHidden(true)
            ForEach(dailyNetDays, id: \.day.day) { day, net in
                let label = Text(day.day, format: .dateTime.weekday(.wide).month().day())
                let value = Text("Daily net \(signedVolume(net, unitSystem: unitSystem))")
                if dailyNetDays.count > 1 {
                    LineMark(x: .value("Day", middle(of: day.day)), y: .value("Volume", net / perUnit), series: .value("Line", "dailyNet"))
                        .foregroundStyle(Color.primary)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .accessibilityLabel(label)
                        .accessibilityValue(value)
                }
                PointMark(x: .value("Day", middle(of: day.day)), y: .value("Volume", net / perUnit))
                    .symbolSize(16)
                    .foregroundStyle(Color.primary)
                    .accessibilityLabel(label)
                    .accessibilityValue(value)
                    .accessibilityHidden(dailyNetDays.count > 1)
            }
            if let scrubbed {
                RuleMark(x: .value("Day", middle(of: scrubbed)))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: flow.days.first!.day...Calendar.current.date(byAdding: .day, value: 1, to: flow.days.last!.day)!)
        .chartXAxis { dayAxisMarks(flow.days.map(\.day)) }
        .chartYScale(domain: scale.ticks.first!...scale.ticks.last!)
        .chartYAxis {
            AxisMarks(position: .leading, values: scale.ticks) { value in
                AxisGridLine()
                if let plotted = value.as(Double.self) {
                    AxisValueLabel { Text(unitSystem.volume.number(plotted)) }
                }
            }
        }
        .dayScrub(flow.days.map(\.day), scrubbed: $scrubbed) { Text(tooltipText(at: $0)) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("data.chart.milkFlow")
    }

    var dailyNetDays: [(day: MilkFlowDay, net: Double)] {
        zip(flow.days, flow.dailyNet).compactMap { day, net in net.map { (day, $0) } }
    }

    func tooltipText(at index: Int) -> String {
        let day = flow.days[index]
        let number = { (milliliters: Double) in unitSystem.volume.number(unitSystem.volume.value(fromMetric: milliliters)) }
        let date = day.day.formatted(.dateTime.month(.defaultDigits).day())
        guard let net = flow.dailyNet[index] else {
            return String(
                localized: "\(date) · in \(number(day.pumped)) · out \(number(day.used))",
                comment: "A day's milk pumped in and fed out, such as 12/9 · in 7.8 · out 4.1")
        }
        return String(
            localized: "\(date) · in \(number(day.pumped)) · out \(number(day.used)) · net \(withSign(number(abs(net)), for: net, unitSystem: unitSystem))",
            comment: "A day's milk pumped in, fed out, and net, such as 12/9 · in 7.8 · out 4.1 · net +3.7")
    }
}
