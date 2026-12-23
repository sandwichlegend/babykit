import BabylogCore
import SwiftUI

struct HomeRowContext: Equatable {
    var baby: Baby?
    var customCategories: [CustomCategoryID: CustomCategory] = [:]
    var unitSystem: UnitSystem?
}

extension EnvironmentValues {
    @Entry var entryRowStyle: LogListStyle = .comfortable
    @Entry var homeRowContext = HomeRowContext()
    @Entry var overlappingSleepIDs: Set<EntryID> = []
}

struct EntryRow: View {
    let entry: Entry

    var body: some View {
        switch entry.payload {
        case .diaper(let diaper): DiaperRow(entry: entry, diaper: diaper)
        case .breastfeed(let breastfeed): BreastfeedRow(entry: entry, breastfeed: breastfeed)
        case .bottle(let bottle): BottleRow(entry: entry, bottle: bottle)
        case .pumping(let pumping): PumpingRow(entry: entry, pumping: pumping)
        case .sleep(let sleep): SleepRow(entry: entry, sleep: sleep)
        case .measurement(let measurement): MeasurementRow(entry: entry, measurement: measurement)
        case .custom(let custom): CustomRow(entry: entry, custom: custom)
        case .dose(let dose): DoseRow(entry: entry, dose: dose)
        case .note: NoteRow(entry: entry)
        }
    }
}

struct EntryRowLayout<Detail: View>: View {
    @Environment(\.entryRowStyle) private var rowStyle
    @Environment(\.overlappingSleepIDs) private var overlappingSleepIDs

    let entry: Entry
    var title: Text?
    var style: KindStyle?
    @ViewBuilder var detail: Detail

    private var descriptor: EntryKindDescriptor {
        var descriptor = entry.kind.descriptor
        if let style {
            descriptor.symbol = style.symbol
            descriptor.iconAsset = style.iconAsset
        }
        return descriptor
    }

    var body: some View {
        switch rowStyle {
        case .compact:
            singleLineRow(descriptor: descriptor)
        case .comfortable:
            twoLineRow(descriptor: descriptor)
        }
    }

    // Compact (1-line first)
    private func singleLineRow(descriptor: EntryKindDescriptor) -> some View {
        HStack(spacing: rowStyle.iconSpacing) {
            KindIcon(asset: descriptor.iconAsset, symbol: descriptor.symbol, tint: descriptor.tint, size: rowStyle.iconSize, badge: true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    (title ?? Text(descriptor.title))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    detail
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !entry.notes.isEmpty {
                    Text(entry.notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                EntryCredit(entry: entry)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if overlappingSleepIDs.contains(entry.id) {
                    SleepOverlapBadge()
                        .font(.caption)
                }
            }
            Spacer(minLength: 6)
            Text(entry.startedAt, style: .time)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
    }

    // Comfortable (matches default iOS inset-grouped list density)
    private func twoLineRow(descriptor: EntryKindDescriptor) -> some View {
        HStack(spacing: rowStyle.iconSpacing) {
            KindIcon(asset: descriptor.iconAsset, symbol: descriptor.symbol, tint: descriptor.tint, size: rowStyle.iconSize, badge: true)
            VStack(alignment: .leading, spacing: 2) {
                title ?? Text(descriptor.title)
                Group {
                    detail
                    if !entry.notes.isEmpty {
                        Text(entry.notes)
                            .lineLimit(entry.kind == .note ? 3 : 2)
                    }
                    EntryCredit(entry: entry)
                    if overlappingSleepIDs.contains(entry.id) {
                        SleepOverlapBadge()
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Text(entry.startedAt, style: .time)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

extension EntryRowLayout where Detail == EmptyView {
    init(entry: Entry, title: Text? = nil) {
        self.init(entry: entry, title: title) { EmptyView() }
    }
}

/// Marks a Sleep that shares time with another of the same Baby's, so a Member opens it and fixes the times.
struct SleepOverlapBadge: View {
    var body: some View {
        // An HStack keeps the row's separator aligned with the title instead of indenting like a Label.
        HStack(spacing: 4) {
            AppIcon("ui-alert-triangle", size: 15)
            Text("Overlaps another Sleep")
        }
        .foregroundStyle(.orange)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Overlaps another Sleep. Review its times.")
        .accessibilityIdentifier("entry.sleepOverlap")
    }
}
