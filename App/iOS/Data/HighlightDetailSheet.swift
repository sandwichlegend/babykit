import BabylogCore
import Charts
import SwiftUI

enum DataSheetFollowUp: Hashable {
    case feedingDetail(FeedingDetailKind)
    case chart(String)
    case ask(seed: Highlight?)

    init?(_ destination: InsightDestination) {
        switch destination {
        case .feedingDetail(let kind):
            guard let kind = FeedingDetailKind(rawValue: kind.rawValue) else { return nil }
            self = .feedingDetail(kind)
        case .chart(let kind):
            self = .chart(DataCard.scrollID(kind.rawValue))
        }
    }
}

enum DataCard {
    static func scrollID(_ cardID: String) -> String { "data.card.\(cardID)" }
}

struct HighlightDetailSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let highlight: Highlight
    let baby: Baby
    let then: (DataSheetFollowUp) -> Void

    var body: some View {
        let style = highlight.routine.style
        NavigationStack {
            List {
                OutfitRows {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label {
                                Text(style.title)
                            } icon: {
                                Image(systemName: style.symbol)
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(style.tint)
                            Text(highlight.headline)
                                .font(.title3.weight(.semibold))
                                .accessibilityIdentifier("highlight.detail.headline")
                            Text(highlight.windowLabel)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("highlight.detail.summary")
                        }
                        .padding(.vertical, 4)
                    }

                    ForEach(highlight.observations) { observation in
                        Section {
                            EvidenceChart(observation: observation, tint: observation.measure.routine.style.tint)
                                .accessibilityIdentifier("highlight.detail.chart.\(observation.measure.rawValue)")
                            Text(observation.detail)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            DisclosureGroup("Dates and values") {
                                ForEach(observation.samples, id: \.day) { sample in
                                    LabeledContent {
                                        Text(sample.label ?? "No data")
                                            .monospacedDigit()
                                    } label: {
                                        Text(sample.day, format: .dateTime.month(.abbreviated).day())
                                    }
                                }
                            }
                            .accessibilityIdentifier("highlight.detail.values.\(observation.measure.rawValue)")
                            if let jump = DataSheetFollowUp(observation.destination) {
                                Button { follow(jump) } label: { jumpTitle(jump) }
                                    .accessibilityIdentifier("highlight.detail.jump.\(observation.measure.rawValue)")
                            }
                        } header: {
                            Text(verbatim: observation.title)
                        }
                    }

                    Section {
                        if model.insights.availability.route != nil {
                            Button("Ask about this") { follow(.ask(seed: highlight)) }
                                .accessibilityIdentifier("highlight.detail.ask")
                        }
                        Button("Dismiss") {
                            model.attempt { try model.insights.dismissAndReload(highlight, for: baby, unitSystem: model.unitSystem) }
                            dismiss()
                        }
                        .accessibilityIdentifier("highlight.detail.dismiss")
                    } footer: {
                        Text(
                            "Dismiss hides this change on this iPhone only, and a further change or a reversal can still show. Highlights describe what was logged and aren't medical advice."
                        )
                    }
                }
            }
            .outfitList(.data)
            .navigationTitle("Highlight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func jumpTitle(_ jump: DataSheetFollowUp) -> Text {
        switch jump {
        case .feedingDetail(let kind): Text("Open \(Text(kind.entryKind.style.title)) details")
        case .chart: Text("Show the chart")
        case .ask: Text("Ask about this")
        }
    }

    private func follow(_ followUp: DataSheetFollowUp) {
        then(followUp)
        dismiss()
    }
}

private struct EvidenceChart: View {
    let observation: HighlightObservation
    let tint: Color

    @State private var scrubbed: Date?
    @ScaledMetric(relativeTo: .subheadline) private var tooltipClearance: CGFloat = 56

    private var isClockTime: Bool {
        observation.measure == .breastfeedTime || observation.measure == .bottleTime
    }

    var body: some View {
        let days = observation.samples.map(\.day)
        VStack(alignment: .leading) {
            HStack {
                Label("Prior 7", systemImage: "square.fill").foregroundStyle(.secondary)
                Label("Last 4", systemImage: "square.fill").foregroundStyle(tint)
            }
            .font(.caption)
            .frame(minHeight: tooltipClearance)
            .opacity(scrubbed == nil ? 1 : 0)
            if let first = days.first, let last = days.last, let end = Calendar.current.date(byAdding: .day, value: 1, to: last) {
                chart
                    .chartXScale(domain: first...end)
                    .dayScrub(days, scrubbed: $scrubbed, tint: tint.mix(with: .black, by: 0.28)) { tooltipText(for: observation.samples[$0]) }
                    .frame(height: 112)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: observation.title))
        .accessibilityValue(Text(verbatim: observation.samples.map { sample in
            let date = sample.day.formatted(.dateTime.month(.abbreviated).day())
            return "\(date), \(sample.label ?? String(localized: "No data"))"
        }.joined(separator: ". ")))
    }

    private var chart: some View {
        Chart {
            if observation.usualLow == observation.usualHigh {
                RuleMark(y: .value("Usual", observation.usualLow))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(dash: [4, 4]))
            } else {
                RectangleMark(yStart: .value("Usual low", observation.usualLow), yEnd: .value("Usual high", observation.usualHigh))
                    .foregroundStyle(.secondary.opacity(0.15))
            }
            ForEach(observation.samples, id: \.day) { sample in
                if let value = sample.value {
                    let color = sample.isRecent ? tint : Color.secondary.opacity(0.5)
                    if isClockTime {
                        PointMark(x: .value("Day", sample.day, unit: .day), y: .value("Time", value))
                            .foregroundStyle(color)
                            .opacity(scrubbed == nil || scrubbed == sample.day ? 1 : 0.34)
                    } else {
                        BarMark(x: .value("Day", sample.day, unit: .day), y: .value(observation.title, value))
                            .foregroundStyle(color)
                            .opacity(scrubbed == nil || scrubbed == sample.day ? 1 : 0.34)
                            .barCap(.top)
                    }
                }
            }
            if let scrubbed {
                RuleMark(x: .value("Day", middle(of: scrubbed)))
                    .foregroundStyle(tint.opacity(0.65))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
            }
        }
        .chartYScale(domain: .automatic(includesZero: !isClockTime))
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 3)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        }
        .chartYAxis(.hidden)
    }

    private func tooltipText(for sample: HighlightSample) -> Text {
        let date = Text(sample.day, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
        guard let value = sample.value else { return ChartTooltip.text(Text("No data"), detail: date) }
        let summary: Text = switch observation.measure {
        case .wetDiapers: Text("^[\(Int(value)) wet diaper](inflect: true)")
        case .dirtyDiapers: Text("^[\(Int(value)) dirty diaper](inflect: true)")
        case .totalDiapers: Text("^[\(Int(value)) diaper change](inflect: true)")
        case .totalFeeds: Text("^[\(Int(value)) feed](inflect: true)")
        case .breastfeeds: Text("^[\(Int(value)) breastfeed](inflect: true)")
        case .bottleFeeds: Text("^[\(Int(value)) bottle feed](inflect: true)")
        default: Text(verbatim: sample.label ?? String(localized: "No data"))
        }
        return ChartTooltip.text(summary, detail: date)
    }
}
