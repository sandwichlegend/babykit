import BabylogCore
import BabylogWatchCore
import SwiftUI
import WatchKit

/// One timer's controls. Every button names this timer's Entry so a second tap or late command can never affect another timer.
struct WatchTimerControlsView: View {
    let model: WatchAppModel
    let entryID: EntryID

    var body: some View {
        if let timer = model.state.activeTimers(for: nil).first(where: { $0.entryID == entryID }) {
            WatchTimerDetailScroll(model: model, timer: timer)
                .navigationTitle(model.family?.baby(timer.babyID)?.name ?? "BabyKit")
                .containerBackground(for: .navigation) { WatchBackdrop(tint: timer.style(in: model.family).tint) }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.circle").font(.title2).foregroundStyle(.secondary)
                Text("This timer has ended.").font(.footnote)
                Button("Timers") { model.path = [.timers] }
            }
        }
    }
}

struct WatchTimerBottomBarButtons: View {
    let model: WatchAppModel
    let timer: WatchTimerSummary

    private var supportsPause: Bool {
        timer.kind == .breastfeed || timer.kind == .pumping
    }

    var body: some View {
        Spacer()
        if supportsPause {
            Button {
                model.endTimer(timer.entryID)
            } label: {
                Image(systemName: "pause.fill")
                    .foregroundStyle(.white)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .tint(timer.style(in: model.family).tint)
            .accessibilityLabel(Text("Pause"))
        } else {
            Button(role: .destructive) {
                model.endTimer(timer.entryID)
            } label: {
                Image(systemName: "stop.fill")
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .tint(.red)
            .accessibilityLabel(Text("End"))
        }
        Spacer()
    }
}

private struct WatchTimerDetailScroll: View {
    let model: WatchAppModel
    let timer: WatchTimerSummary
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @State private var confirmingDelete = false

    private var smallScreen: Bool { WKInterfaceDevice.current().screenBounds.height < 220 }
    private var narrowScreen: Bool { WKInterfaceDevice.current().screenBounds.width < 190 }
    private var style: KindStyle { timer.style(in: model.family) }
    private var entryID: EntryID { timer.entryID }
    private var supportsPause: Bool { timer.kind == .breastfeed || timer.kind == .pumping }
    private var canDelete: Bool { model.family?.canDelete(timer) ?? false }

    var body: some View {
        ScrollView {
            VStack(spacing: smallScreen ? 6 : 8) {
                timerHeader
                elapsedSection
                sideSelector
                primaryAction
                if canDelete {
                    deleteButton
                        .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 14)
            .padding(.vertical, 2)
        }
        .confirmationDialog("Delete this entry?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Entry", role: .destructive) {
                model.deleteTimer(entryID)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the entire entry and can't be undone.")
        }
    }

    private var timerHeader: some View {
        HStack(spacing: 6) {
            WatchAnimatedTimerGlyph(
                kind: timer.kind,
                style: style,
                size: smallScreen ? 18 : 20,
                animating: !isLuminanceReduced
            )
            Text(style.watchTitle)
                .font(.system(.footnote, design: .default, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            if timer.isPendingOnWatch {
                Image(systemName: "applewatch")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Saved on Watch")
            }
        }
    }

    private var elapsedSection: some View {
        WatchElapsedText(timer: timer)
            .font(.system(size: smallScreen ? 32 : 36, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
    }

    @ViewBuilder
    private var sideSelector: some View {
        switch timer.kind {
        case .breastfeed:
            sideButtons(
                Breast.allCases,
                active: timer.activeBreast,
                compactLabels: false,
                tint: style.tint,
                tapActive: { model.endTimer(entryID) },
                switchTo: { breast in
                    model.change { engine, now in try engine.switchBreastfeedSide(entryID, to: breast, now: now) }
                }
            )
        case .pumping:
            sideButtons(
                [PumpingBreast.left, .both, .right],
                active: timer.activePumpingBreast,
                compactLabels: narrowScreen,
                tint: style.tint,
                tapActive: nil,
                switchTo: { breast in
                    model.change { engine, now in try engine.switchPumpingSide(entryID, to: breast, now: now) }
                }
            )
        case .sleep, .custom, .diaper, .bottle, .measurement, .dose, .note:
            EmptyView()
        }
    }

    private var primaryAction: some View {
        Group {
            if supportsPause {
                Button {
                    model.endTimer(entryID)
                } label: {
                    Image(systemName: "pause.fill")
                        .font(.body.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.tint(style.tint).interactive(), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Pause"))
            } else {
                Button(role: .destructive) {
                    model.endTimer(entryID)
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.body.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.tint(.red).interactive(), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("End"))
            }
        }
        .padding(.top, smallScreen ? 0 : 2)
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            confirmingDelete = true
        } label: {
            Label("Delete", systemImage: "trash")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, minHeight: 42)
                .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Delete entry"))
    }

    private func sideButtons<Choice: TitledSideChoice & Hashable>(
        _ choices: [Choice],
        active: Choice?,
        compactLabels: Bool,
        tint: Color,
        tapActive: (() -> Void)?,
        switchTo: @escaping (Choice) -> Void
    ) -> some View {
        HStack(spacing: 6) {
            ForEach(choices, id: \.self) { choice in
                let isCurrent = choice == active
                let text = compactLabels ? shortLabel(for: choice) : choice.title
                let label = Text(text)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, minHeight: 36)
                if isCurrent {
                    if let tapActive {
                        Button(action: tapActive) {
                            label
                                .foregroundStyle(.white)
                                .glassEffect(.regular.tint(tint).interactive(), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Pause \(choice.title)"))
                        .accessibilityAddTraits(.isSelected)
                    } else {
                        label
                            .foregroundStyle(.white)
                            .glassEffect(.regular.tint(tint), in: .capsule)
                            .accessibilityLabel(choice.title)
                            .accessibilityAddTraits(.isSelected)
                    }
                } else {
                    Button {
                        switchTo(choice)
                    } label: {
                        label
                            .foregroundStyle(.white.opacity(0.88))
                            .glassEffect(.regular.interactive(), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.title)
                }
            }
        }
    }

    private func shortLabel<Choice: TitledSideChoice>(for choice: Choice) -> LocalizedStringResource {
        if let pumping = choice as? PumpingBreast {
            switch pumping {
            case .left: "L"
            case .right: "R"
            case .both: "Both"
            }
        } else {
            choice.title
        }
    }
}

struct WatchAnimatedTimerGlyph: View {
    let kind: EntryKind
    let style: KindStyle
    let size: CGFloat
    let animating: Bool

    var body: some View {
        Group {
            switch kind {
            case .breastfeed:
                BreastfeedingGlyph(size: size, animating: animating)
            case .pumping:
                PumpingGlyph(size: size, animating: animating)
            case .sleep:
                SleepingGlyph(size: size, animating: animating)
            default:
                KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: size)
            }
        }
        .foregroundStyle(style.tint)
        .accessibilityHidden(true)
    }
}
