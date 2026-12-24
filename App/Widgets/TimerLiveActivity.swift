import ActivityKit
import AppIntents
import BabylogCore
import SwiftUI
import WidgetKit

struct TimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerActivityAttributes.self) { context in
            TimerActivityContent(context: context)
                .environment(\.colorScheme, .dark)
                .environment(\.iconStyle, IconStyle.current())
                .activityBackgroundTint(Color.black.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let style = context.style
            let iconStyle = IconStyle.current()
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        StatusText(context: context)
                    } icon: {
                        KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 17)
                    }
                    .environment(\.iconStyle, iconStyle)
                    .font(.headline)
                    .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    TimerRows(context: context, showsSideTitle: true)
                        .environment(\.iconStyle, iconStyle)
                }
            } compactLeading: {
                HStack(spacing: 2) {
                    KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 14)
                    if !context.state.isEnded, let breast = context.state.breast {
                        Text(breast.initial)
                    }
                }
                .environment(\.iconStyle, iconStyle)
            } compactTrailing: {
                SideTimeText(time: context.state.current)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(maxWidth: 52)
            } minimal: {
                Group {
                    if context.state.isEnded, context.attributes.hasSides, !context.isStale {
                        AppIcon("ui-pause", size: 16)
                            .foregroundStyle(style.tint)
                    } else {
                        KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 14)
                    }
                }
                .environment(\.iconStyle, iconStyle)
            }
            .keylineTint(style.tint)
        }
        .supplementalActivityFamilies([.small])
    }
}

private extension ActivityViewContext where Attributes == TimerActivityAttributes {
    var style: KindStyle {
        guard attributes.kind == .custom else { return attributes.kind.style }
        let appearance = state.categoryAppearance
        return .custom(attributes.customTitle, mode: .timed, iconSymbol: appearance?.iconSymbol, colorName: appearance?.colorName)
    }
}

extension TimerActivityAttributes {
    var title: Text {
        kind == .custom && !customTitle.isEmpty ? Text(customTitle) : Text(kind.style.shortTitle)
    }

    var hasSides: Bool {
        kind == .breastfeed || kind == .pumping
    }

    /// The Watch app's link to this timer, which `WatchAppRoute` reads. The iPhone app ignores it.
    var watchTimerURL: URL? {
        URL(string: "\(AppConfig.urlScheme)://timer/\(entryID)")
    }
}

/// The Lock Screen banner, or the small view the Smart Stack on a paired Apple Watch shows.
private struct TimerActivityContent: View {
    @Environment(\.activityFamily) private var family
    let context: ActivityViewContext<TimerActivityAttributes>

    var body: some View {
        if family == .small {
            TimerSmartStackView(context: context)
                .widgetURL(context.attributes.watchTimerURL)
        } else {
            TimerLockScreenView(context: context)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
    }
}

/// Shows the timer only, with no buttons, so a tap anywhere opens it in the Watch app.
private struct TimerSmartStackView: View {
    let context: ActivityViewContext<TimerActivityAttributes>

    var body: some View {
        let style = context.style
        let tint = style.tint
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: tint, size: 18)
                Text("\(context.attributes.babyName) · \(context.attributes.title)")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            SideTimeText(time: context.state.current)
                .font(.title2.monospacedDigit().weight(.semibold))
                .foregroundStyle(context.state.current.isRunning ? tint : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            StatusText(context: context)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TimerLockScreenView: View {
    let context: ActivityViewContext<TimerActivityAttributes>

    var body: some View {
        let style = context.style
        let tint = style.tint
        HStack(alignment: .center, spacing: 12) {
            KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: tint, size: 44, badge: true)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(context.attributes.babyName) · \(context.attributes.title)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                StatusText(context: context)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            TimerRows(context: context, showsSideTitle: false)
        }
    }
}

private struct StatusText: View {
    let context: ActivityViewContext<TimerActivityAttributes>

    var body: some View {
        let state = context.state
        if state.isEnded {
            if context.attributes.hasSides, !context.isStale {
                if let breast = state.breast, breast != .both {
                    Text("Paused on \(Text(breast.title))")
                } else {
                    Text("Paused")
                }
            } else {
                Text("Ended")
            }
        } else if let breast = state.breast {
            if breast == .both {
                Text("Both")
            } else {
                Text("\(Text(breast.title)) Side")
            }
        } else if let start = state.totalStart {
            Text("Since \(Text(start, style: .time))")
        } else {
            Text("Running")
        }
    }
}

private struct TimerRows: View {
    let context: ActivityViewContext<TimerActivityAttributes>
    let showsSideTitle: Bool

    private var showsButtons: Bool {
        !context.state.isEnded || (context.attributes.hasSides && !context.isStale)
    }

    var body: some View {
        let tint = context.style.tint
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(context.state.rows, id: \.side) { row in
                HStack(spacing: 8) {
                    if showsSideTitle, let side = row.side {
                        Text(side.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(row.time.isRunning ? tint : Color.secondary)
                        Spacer(minLength: 4)
                    }
                    SideTimeText(time: row.time)
                        .font(.title3.monospacedDigit().weight(.semibold))
                        .foregroundStyle(row.time.isRunning ? tint : Color.secondary)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: 78, alignment: .trailing)
                    if showsButtons {
                        buttons(for: row)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func buttons(for row: TimerReading.Row) -> some View {
        let entryID = context.attributes.entryID
        let style = context.style
        let tint = style.tint
        HStack(spacing: 8) {
            if row.time.isRunning {
                Button(intent: TimerActionIntent(entryID: entryID, action: .end)) {
                    AppIcon(context.attributes.hasSides ? "ui-pause" : "ui-stop", size: context.attributes.hasSides ? 16 : 18)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(tint, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(context.attributes.hasSides ? Text("Pause") : Text("End"))
            } else {
                Button(intent: TimerActionIntent(entryID: entryID, action: TimerAction(playing: row.side))) {
                    Group {
                        if let side = row.side, side != .both {
                            HStack(spacing: 2) {
                                Text(side.initial)
                                    .font(.footnote.weight(.bold))
                                AppIcon("ui-play", size: 14)
                            }
                        } else {
                            AppIcon("ui-play", size: 19)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(tint, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(row.side.map { Text("Play \(Text($0.title))") } ?? Text("Continue"))
            }
        }
    }
}
