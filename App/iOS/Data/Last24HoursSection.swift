import BabylogCore
import SwiftUI

struct Last24HoursCard: View {
    let summary: RollingSummary
    let unitSystem: UnitSystem

    var body: some View {
        let header = DesignSectionHeader("Last 24 hours") {
            Text("Today, \(Text(summary.window.end, format: .dateTime.hour().minute()))")
        }
        VStack(alignment: .leading, spacing: 0) {
            header
            if summary.isEmpty {
                Text("No Entries in the last 24 hours.")
                    .foregroundStyle(.secondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .homeCard()
            } else {
                rows.homeCard()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("data.last24Hours")
    }

    private var rows: some View {
        VStack(spacing: 0) {
            Group(subviews: Last24HoursRows(summary: summary, unitSystem: unitSystem)) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id {
                        Divider().padding(.leading, 52)
                    }
                    row
                }
            }
        }
    }
}

private struct Last24HoursRows: View {
    let summary: RollingSummary
    let unitSystem: UnitSystem

    var body: some View {
        Group {
            if summary.feeds > 0 {
                TotalRow(title: "Feeds", symbol: "fork.knife", iconAsset: "glyph-feeds", tint: .pink, value: summary.feeds.formatted()) {
                    Text("\(Text("\(summary.breastfeeds) Breastfeeds")) · \(Text("^[\(summary.bottleFeeds) Bottle feed](inflect: true)"))")
                }
            }
            if summary.breastfeeds > 0 {
                TotalRow(kind: .breastfeed, value: summary.breastfeedTotal.minutesText) {
                    if !summary.breastfeedTime.isEmpty { breastfeedSides }
                }
            }
            if summary.bottleFeeds > 0 {
                TotalRow(kind: .bottle, value: volume(summary.bottleVolume))
            }
            if summary.diaperChanges > 0 {
                TotalRow(kind: .diaper, value: summary.diaperChanges.formatted()) {
                    Text("\(summary.wetDiapers) wet · \(summary.dirtyDiapers) dirty · \(summary.bothDiapers) mixed")
                }
            }
            if summary.sleeps > 0 {
                TotalRow(kind: .sleep, value: summary.sleep.minutesText)
            }
            if summary.pumpingSessions > 0 {
                TotalRow(kind: .pumping, value: volume(summary.pumpedVolume)) {
                    Text("^[\(summary.pumpingSessions) time](inflect: true)")
                }
            }
            ForEach(summary.custom) { custom in
                CustomCategoryRow(summary: custom)
            }
        }
    }

    private var breastfeedSides: Text {
        let parts = Breast.allCases.compactMap { breast in
            summary.breastfeedTime[breast].map { Text("\(Text(breast.initial)) \($0.minutesText)") }
        }
        return parts.dropFirst().reduce(parts.first ?? Text("")) { Text("\($0) · \($1)") }
    }

    private func volume(_ volume: Volume?) -> String {
        unitSystem.formatted(volume ?? Volume(milliliters: 0))
    }
}

private struct CustomCategoryRow: View {
    let summary: CustomCategorySummary

    var body: some View {
        let category = summary.category
        let times = Text("^[\(summary.count) time](inflect: true)")
        if category.tracksNumber, let total = summary.totalValue {
            TotalRow(title: category.name, symbol: category.symbol, value: category.formatted(total)) {
                if category.mode == .timed { Text("\(times) · \(summary.duration.minutesText)") } else { times }
            }
        } else if category.mode == .timed {
            TotalRow(title: category.name, symbol: category.symbol, value: summary.duration.minutesText) { times }
        } else {
            TotalRow(title: category.name, symbol: category.symbol, value: summary.count.formatted())
        }
    }
}

private struct TotalRow<Detail: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: Text
    let symbol: String
    let iconAsset: String?
    let tint: Color
    let value: String
    let detail: Detail

    init(
        title: LocalizedStringResource,
        symbol: String,
        iconAsset: String? = nil,
        tint: Color,
        value: String,
        @ViewBuilder detail: () -> Detail = { EmptyView() }
    ) {
        self.title = Text(title)
        self.symbol = symbol
        self.iconAsset = iconAsset
        self.tint = tint
        self.value = value
        self.detail = detail()
    }

    init(kind: EntryKind, value: String, @ViewBuilder detail: () -> Detail = { EmptyView() }) {
        self.init(
            title: kind.style.title,
            symbol: kind.style.symbol,
            iconAsset: kind.style.iconAsset,
            tint: kind.style.tint,
            value: value,
            detail: detail
        )
    }

    init(title: String, symbol: String, value: String, @ViewBuilder detail: () -> Detail = { EmptyView() }) {
        self.title = Text(verbatim: title)
        self.symbol = symbol
        iconAsset = EntryKind.custom.style.iconAsset
        tint = EntryKind.custom.style.tint
        self.value = value
        self.detail = detail()
    }

    var body: some View {
        let stacked = dynamicTypeSize >= .xxxLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 13) {
                KindIcon(asset: iconAsset, symbol: symbol, tint: tint, size: 23, badge: false)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    title
                        .font(.subheadline.weight(.medium))
                    detail
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !stacked { Spacer(minLength: 0) }
            Text(value)
                .font(.subheadline.monospacedDigit().weight(.semibold))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 45, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
