import BabylogCore
import SwiftUI

/// The Family's Milk flow over the range: its chart, totals, who drank it, and a statement of each day's milk in and out.
struct MilkFlowScreen: View {
    @Environment(AppModel.self) private var model
    let familyID: FamilyID
    /// Room above the plot for the scrub tooltip, so it never covers the legend.
    @ScaledMetric(relativeTo: .caption) private var tooltipClearance: CGFloat = 30

    var body: some View {
        @Bindable var model = model
        TimelineView(.everyMinute) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Days", selection: $model.dataChartRange) {
                        ForEach(ChartRange.allCases, id: \.self) { range in
                            Text("\(range.rawValue) days").tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                    if let flow = model.read(nil, { try model.store.milkFlow(in: familyID, range: model.dataChartRange) }) {
                        content(flow)
                    } else {
                        Text("No pumped amounts in the last \(model.dataChartRange.rawValue) days.")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .outfitGround(.data)
        }
        .navigationTitle(Text("Milk flow"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
    }

    @ViewBuilder private func content(_ flow: MilkFlow) -> some View {
        let unitSystem = model.unitSystem
        Text("Breast milk · \(unitSystem.volume.symbol) per day", comment: "Milk flow chart title, such as Breast milk · ml per day")
            .font(.subheadline.weight(.medium))
        MilkFlowLegend(flow: flow)
        MilkFlowChart(flow: flow, unitSystem: unitSystem)
            .frame(height: 220)
            .padding(.top, tooltipClearance)
        StatsStrip(stats: [
            Stat(id: "pumped", title: "Pumped", value: unitSystem.formatted(Volume(milliliters: flow.pumped))),
            Stat(id: "used", title: "Used", value: unitSystem.formatted(Volume(milliliters: flow.used))),
            netStat(id: "net", title: "Net", flow.net, unitSystem: unitSystem),
            netStat(id: "runRate", title: "Run rate / day", flow.runRate?.net, unitSystem: unitSystem),
        ])
        usedBy(flow)
        MilkFlowStatement(flow: flow, unitSystem: unitSystem, today: model.store.now)
        footnotes(flow)
    }

    @ViewBuilder private func usedBy(_ flow: MilkFlow) -> some View {
        let babies = (model.read(nil) { try model.store.babies(in: familyID) } ?? []).filter { (flow.usedByBaby[$0.id] ?? 0) > 0 }
        if babies.count > 1 {
            VStack(alignment: .leading, spacing: 8) {
                Text("Used by")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                ForEach(babies) { baby in
                    HStack {
                        Text(verbatim: baby.name)
                        Spacer()
                        Text(model.unitSystem.formatted(Volume(milliliters: flow.usedByBaby[baby.id] ?? 0)))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                }
            }
            .accessibilityIdentifier("milkFlow.usedBy")
        }
    }

    @ViewBuilder private func footnotes(_ flow: MilkFlow) -> some View {
        if flow.hasMixed || flow.unlabeledBottles > 0 {
            VStack(alignment: .leading, spacing: 4) {
                if flow.hasMixed { Text("Mixed bottles count in full.") }
                if flow.unlabeledBottles > 0 {
                    Text("Not counted: ^[\(flow.unlabeledBottles) bottle](inflect: true) with no contents set.")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
}

/// One row per active day, newest first: milk pumped in, bottles fed out, the day's net, and the 7-day average of net.
private struct MilkFlowStatement: View {
    let flow: MilkFlow
    let unitSystem: UnitSystem
    let today: Date

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var rows: [(day: MilkFlowDay, average: Double?)] {
        zip(flow.days, flow.rollingNet).suffix(flow.activeDays.count).reversed().map { ($0, $1) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Statement, \(unitSystem.volume.symbol)", comment: "Heading over each day's milk in and out, such as Statement, ml")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(rows, id: \.day.day) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dayTitle(row.day.day)).font(.subheadline.weight(.semibold))
                            Text("In \(number(row.day.pumped)) · Out \(number(row.day.used))")
                            Text("Net \(signed(row.day.net)) · 7d avg \(average(row.average))")
                        }
                        .font(.subheadline.monospacedDigit())
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        Text("Day").gridColumnAlignment(.leading)
                        Text("In")
                        Text("Out")
                        Text("Net")
                        Text("7d avg")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    Divider()
                    ForEach(rows, id: \.day.day) { row in
                        GridRow {
                            Text(dayTitle(row.day.day))
                            Text(number(row.day.pumped))
                            Text(number(row.day.used))
                            Text(signed(row.day.net)).foregroundStyle(netSign(row.day.net, unitSystem: unitSystem) == .minus ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                            Text(average(row.average)).fontWeight(.semibold)
                        }
                        .font(.subheadline.monospacedDigit())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(
                            Text(
                                "\(dayTitle(row.day.day)): in \(number(row.day.pumped)), out \(number(row.day.used)), net \(signed(row.day.net)), 7-day average \(average(row.average))"
                            ))
                    }
                }
            }
        }
        .accessibilityIdentifier("milkFlow.statement")
    }

    private func number(_ milliliters: Double) -> String {
        unitSystem.volume.number(unitSystem.volume.value(fromMetric: milliliters))
    }

    private func signed(_ milliliters: Double) -> String {
        withSign(number(abs(milliliters)), for: milliliters, unitSystem: unitSystem)
    }

    private func average(_ milliliters: Double?) -> String {
        milliliters.map(signed) ?? "—"
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(day, inSameDayAs: today) { return String(localized: "Today") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today), calendar.isDate(day, inSameDayAs: yesterday) {
            return String(localized: "Yesterday")
        }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.defaultDigits).day())
    }
}
