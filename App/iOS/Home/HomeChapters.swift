import BabylogCore
import SwiftUI

extension ChapterAnchor {
    var title: LocalizedStringResource {
        switch self {
        case .sleep: "Sleep"
        case .feeds: "Feeds"
        case .pumping: "Pumping"
        }
    }

    var betweenTitle: LocalizedStringResource {
        switch self {
        case .sleep: "Awake"
        case .feeds: "Between feeds"
        case .pumping: "Between sessions"
        }
    }
}

/// A day's Entries split at every anchor. Each stretch between anchors folds under one line.
struct HomeChapters: View {
    @Environment(\.entryRowStyle) private var rowStyle

    let day: DayEntries
    let anchor: ChapterAnchor
    /// Today's newest stretch, when no anchor has closed it yet, starts open so a fresh Entry shows.
    let opensStretchInProgress: Bool
    let coordinator: SwipeCoordinator<EntryID>

    @State private var isOpen: [Chapter.ID: Bool] = [:]

    var body: some View {
        let dayKey = day.day.dayKey
        let chapters = day.chapters(anchoredBy: anchor)
        ForEach(Array(chapters.enumerated()), id: \.element.id) { index, chapter in
            switch chapter {
            case .anchor(let entry):
                if index > 0, case .anchor = chapters[index - 1] {
                    HomeCardDivider()
                }
                HomeEntryRow(entry: entry, dayKey: dayKey, coordinator: coordinator, band: entry.kind.descriptor.tint.opacity(0.13))
            case .between(let entries, _, let gap):
                let open = isOpen[chapter.id] ?? (opensStretchInProgress && index == 0)
                ChapterStretchHeader(anchor: anchor, entries: entries, gap: gap, isOpen: open, dayKey: dayKey) {
                    withAnimation(.snappy) { isOpen[chapter.id] = !open }
                }
                if open {
                    ForEach(entries) { entry in
                        HomeEntryRow(
                            entry: entry,
                            dayKey: dayKey,
                            coordinator: coordinator,
                            indent: anchor == .sleep ? rowStyle.iconSize + rowStyle.iconSpacing : 0
                        )
                    }
                }
            }
        }
    }
}

private struct ChapterStretchHeader: View {
    @Environment(\.entryRowStyle) private var rowStyle

    let anchor: ChapterAnchor
    let entries: [Entry]
    let gap: TimeInterval?
    let isOpen: Bool
    let dayKey: String
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .top, spacing: rowStyle.iconSpacing) {
                if anchor == .sleep {
                    Image(systemName: "sun.max.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.orange)
                        .frame(width: rowStyle.iconSize, height: 22)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(Text(anchor.betweenTitle).fontWeight(.semibold).foregroundStyle(.primary)) \(span.monospacedDigit().foregroundStyle(.secondary))")
                        .font(titleFont)
                        .fixedSize(horizontal: false, vertical: true)
                    if !isOpen {
                        kindCounts
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .padding(.top, 4)
            }
            .padding(.horizontal, rowStyle.rowInsets.leading)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(Text(anchor.betweenTitle)), \(span), ^[\(entries.count) Entry](inflect: true)"))
        .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
        .accessibilityIdentifier("home.chapter.\(dayKey)")
    }

    private var titleFont: Font {
        rowStyle == .comfortable ? .body : .subheadline
    }

    /// How long the stretch lasted, or when its Entries happened when no anchor closes it on both sides.
    private var span: Text {
        if let gap { return Text(gap.minutesText) }
        guard let newest = entries.first?.startedAt, let oldest = entries.last?.startedAt else { return Text("") }
        if entries.count == 1 { return Text(newest, style: .time) }
        return Text("\(Text(oldest, style: .time)) – \(Text(newest, style: .time))")
    }

    private var kindCounts: some View {
        var counts: [(kind: EntryKind, count: Int)] = []
        for entry in entries {
            if let index = counts.firstIndex(where: { $0.kind == entry.kind }) {
                counts[index].count += 1
            } else {
                counts.append((entry.kind, 1))
            }
        }
        return FlowLayout(spacing: 10) {
            ForEach(counts, id: \.kind) { item in
                let descriptor = item.kind.descriptor
                HStack(spacing: 3) {
                    KindIcon(asset: descriptor.iconAsset, symbol: descriptor.symbol, tint: descriptor.tint, size: 20, badge: true)
                    Text("×\(item.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
