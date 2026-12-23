import BabylogCore
import SwiftUI

struct HighlightSection: View {
    let highlight: Highlight
    let open: () -> Void

    var body: some View {
        CardSection {
            Button(action: open) {
                HighlightCard(highlight: highlight)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("highlight.card")
        } header: {
            Text("Highlight")
        }
    }
}

private struct HighlightCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let highlight: Highlight

    var body: some View {
        let style = highlight.routine.style
        let stacked = dynamicTypeSize >= .xxxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        HStack(spacing: 8) {
            layout {
                KindIcon(asset: style.asset, symbol: style.symbol, tint: style.tint, size: 32, badge: true)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(style.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(style.tint)
                    Text(highlight.headline)
                        .font(.headline)
                    Text(highlight.lead.detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct HighlightRoutineStyle {
    let title: LocalizedStringResource
    let asset: String?
    let symbol: String
    let tint: Color
}

extension HighlightRoutine {
    var style: HighlightRoutineStyle {
        let kind: EntryKind = switch self {
        case .diapers: .diaper
        case .feeding: .breastfeed
        case .pumping: .pumping
        case .sleep: .sleep
        }
        let title: LocalizedStringResource = switch self {
        case .diapers: "Diaper changes"
        case .feeding: "Feeding"
        case .pumping: "Pumping"
        case .sleep: "Sleep"
        }
        return HighlightRoutineStyle(title: title, asset: kind.style.iconAsset, symbol: kind.style.symbol, tint: kind.style.tint)
    }
}
