import BabylogCore
import SwiftUI

/// One running timer on the Timer bar: its Kind icon, title, time, and the buttons its Live Activity shows.
struct TimerBarCard: View, Equatable {
    /// Where the card sits, which decides what a tap outside its buttons does.
    enum Placement: Equatable {
        /// The only running timer. A tap opens its editor.
        case alone
        /// On top of the collapsed stack. The Kind icon opens its editor and the rest expands the stack.
        case topOfStack(count: Int)
        /// A row of the expanded stack. A tap opens its editor.
        case expandedRow
    }

    nonisolated static let minHeight: CGFloat = 54
    /// Half the card's height at default text sizes, so a rounded rectangle traces its capsule for the editor's zoom.
    static let capsuleRadius = minHeight / 2

    @Environment(\.tabViewBottomAccessoryPlacement) private var accessoryPlacement
    @Environment(AppModel.self) private var model
    @Environment(\.openEntryEditor) private var openEntryEditor
    let timer: RunningTimer
    let placement: Placement
    /// The timer is a Sleep that shares time with another of the same Baby's.
    let hasSleepOverlap: Bool
    @Binding var isExpanded: Bool

    /// Leaves out the binding, which always points at the bar's one expansion state. Comparing the rest lets SwiftUI
    /// skip the body when a store write leaves this timer as it was.
    nonisolated static func == (lhs: TimerBarCard, rhs: TimerBarCard) -> Bool {
        lhs.timer == rhs.timer && lhs.placement == rhs.placement && lhs.hasSleepOverlap == rhs.hasSleepOverlap
    }

    private var kind: EntryKind { timer.entry.kind }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: edit) {
                TimerBarArtwork(descriptor: kind.descriptor, baby: timer.baby)
                    .frame(width: TimerBarArtwork.hitSize, height: TimerBarArtwork.hitSize)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Edit \(title)"))
            .accessibilityIdentifier("timerBar.edit.\(kind.rawValue)")

            Button(action: tapOutsideButtons) {
                labels
            }
            .buttonStyle(.plain)
            .accessibilityHint(expandsStack ? Text("Shows every running timer") : Text("Opens the editor"))
            .accessibilityIdentifier(expandsStack ? "timerBar.expand" : "timerBar.open.\(kind.rawValue)")

            TimerBarButtons(timer: timer, title: title)
        }
        .padding(.horizontal, TimerBarArtwork.inset)
        .padding(.vertical, 5)
        .frame(minHeight: Self.minHeight)
        .animation(.smooth(duration: 0.35), value: timer.reading.breast)
        .animation(.smooth(duration: 0.35), value: timer.reading.isEnded)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("timerBar.card.\(kind.rawValue)")
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 1) {
            // At the largest text sizes a long title and its time no longer share a line, so the time drops below
            // instead of squeezing the title down to an ellipsis.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    titleLine
                    elapsed
                }
                if accessoryPlacement != nil {
                    // The system accessory has a fixed height. Keep the time and status on two lines.
                    elapsed
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        titleLine
                        elapsed
                    }
                }
            }
            HStack(spacing: 6) {
                subtitle
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if hasSleepOverlap {
                    overlapPill
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
        .contentShape(.rect)
    }

    private var overlapPill: some View {
        Text("Overlap")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.orange)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.orange.opacity(0.15), in: .capsule)
            .accessibilityLabel("Overlaps another Sleep")
            .accessibilityIdentifier("timerBar.sleepOverlap")
    }

    private var titleLine: some View {
        title
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .lineLimit(1)
    }

    private var elapsed: some View {
        StoreSideTimeText(time: timer.reading.current)
            .font(.subheadline.monospacedDigit().weight(.bold))
            .contentTransition(.numericText())
            .foregroundStyle(timer.reading.isEnded ? Color.secondary : kind.descriptor.tint)
            .lineLimit(1)
            .fixedSize()
    }

    private var title: Text {
        switch timer.entry.payload {
        case .sleep(let sleep): Text(sleep.period(overnight: model.familyOvernight).title)
        case .custom: timer.customCategory.map { Text(verbatim: $0.name) } ?? Text(kind.descriptor.title)
        default: Text(kind.descriptor.title)
        }
    }

    private var subtitle: Text {
        guard let baby = timer.baby else { return status }
        return Text("\(baby.name) · \(status)")
    }

    private var status: Text {
        if case .sleep(let sleep) = timer.entry.payload, let location = sleep.location { return Text(location.title) }
        guard let breast = timer.reading.breast else { return Text("Running") }
        if timer.reading.isEnded {
            return breast == .both ? Text("Paused") : Text("Paused on \(Text(breast.title))")
        }
        return breast == .both ? Text(breast.title) : Text("\(Text(breast.title)) Side")
    }

    private var expandsStack: Bool {
        if case .topOfStack = placement { true } else { false }
    }

    private func edit() {
        model.play(.tapped)
        openEntryEditor(.editing(timer.entry), zoomingFrom: .timer(timer.entry.id))
    }

    private func tapOutsideButtons() {
        guard expandsStack else { return edit() }
        model.play(.tapped)
        isExpanded = true
    }
}

private struct TimerBarButtons: View {
    @Environment(AppModel.self) private var model
    let timer: RunningTimer
    let title: Text

    private var pausesOnStop: Bool {
        timer.entry.payload.timerKind?.keepsStoppedControls ?? false
    }

    var body: some View {
        let rows = timer.reading.rows
        let tint = timer.entry.kind.descriptor.tint
        HStack(spacing: 0) {
            ForEach(rows.filter { !$0.time.isRunning }.compactMap(\.side), id: \.self) { side in
                Button {
                    model.attempt {
                        if try model.store.play(timer.entry.id, on: side) != nil {
                            model.play(timer.reading.isEnded ? .timerStarted : .sideSwitched)
                        }
                    }
                } label: {
                    disc(tint) {
                        if side == .both {
                            AppIcon("ui-play", size: 14)
                        } else {
                            HStack(spacing: 1.5) {
                                Text(side.initial)
                                    .font(.caption2.weight(.bold))
                                    // Past this size the initial no longer fits the disc beside its Play glyph.
                                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                AppIcon("ui-play", size: 10)
                            }
                        }
                    }
                }
                // Named for its timer, as Pause and End are: two rows of the expanded bar can each offer the same Side.
                .accessibilityLabel(Text("Play \(Text(side.title)), \(title)"))
                .accessibilityIdentifier("timerBar.play.\(side.rawValue)")
            }

            if rows.contains(where: { $0.time.isRunning }) {
                Button {
                    model.attempt { try model.perform(.end, on: timer.entry.id) }
                } label: {
                    disc(tint) { AppIcon(pausesOnStop ? "ui-pause" : "ui-stop", size: 12) }
                }
                .accessibilityLabel(pausesOnStop ? Text("Pause \(title)") : Text("End \(title)"))
                .accessibilityIdentifier(
                    pausesOnStop ? "timerBar.pause.\(timer.entry.kind.rawValue)" : "timerBar.end.\(timer.entry.kind.rawValue)"
                )
            }
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.92, pressedOpacity: 0.85))
    }

    /// A 34-point disc inside a 40 by 44 point tap target, so two buttons sit close without being hard to hit.
    private func disc(_ tint: Color, @ViewBuilder glyph: () -> some View) -> some View {
        glyph()
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(tint, in: .circle)
            .frame(width: 40, height: 44)
            .contentShape(.rect)
    }
}

struct TimerBarArtwork: View {
    static let diameter: CGFloat = 38
    static let hitSize: CGFloat = 44
    static let inset: CGFloat = 7
    static let centerInset = inset + hitSize / 2

    @Environment(\.colorScheme) private var colorScheme
    let descriptor: EntryKindDescriptor
    let baby: Baby?

    var body: some View {
        KindIcon(asset: descriptor.iconAsset, symbol: descriptor.symbol, tint: descriptor.tint, size: 22)
            .frame(width: Self.diameter, height: Self.diameter)
            .background(descriptor.tint.opacity(colorScheme == .dark ? 0.22 : 0.15), in: .circle)
            .overlay(alignment: .bottomTrailing) {
                if let baby {
                    BabyPhotoBadge(baby: baby)
                        .offset(x: 4, y: 3)
                }
            }
    }
}

/// The Baby a timer belongs to, in the corner of its Kind icon. Every Baby gets the placeholder until Babies have photos (#112).
struct BabyPhotoBadge: View {
    let baby: Baby

    var body: some View {
        Image(systemName: "person.fill")
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 19, height: 19)
            .background(Color(.systemGray5), in: .circle)
            .overlay {
                Circle().strokeBorder(.background, lineWidth: 1.5)
            }
            .accessibilityHidden(true)
    }
}
