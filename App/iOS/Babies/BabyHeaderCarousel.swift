import BabylogCore
import SwiftUI

enum BabyHeaderLayout {
    case single(Baby)
    case track([Baby], activeIndex: Int)

    init(babies: [Baby], active: Baby) {
        if babies.count > 1, let index = babies.firstIndex(where: { $0.id == active.id }) {
            self = .track(babies, activeIndex: index)
        } else {
            self = .single(active)
        }
    }

    var babies: [Baby] {
        switch self {
        case .single(let baby): [baby]
        case .track(let babies, _): babies
        }
    }

    var activeIndex: Int {
        switch self {
        case .single: 0
        case .track(_, let index): index
        }
    }

    func index(at centerIndex: Double) -> Int {
        min(max(Int(centerIndex.rounded()), 0), babies.count - 1)
    }

    func displayedCenter(_ centerIndex: Double, dragged: CGFloat) -> Double {
        let raw = centerIndex - Double(dragged / BabyHeaderMetrics.swipeStride)
        let last = Double(babies.count - 1)
        if raw < 0 { return raw / 4 }
        if raw > last { return last + (raw - last) / 4 }
        return raw
    }

    func settledIndex(from centerIndex: Double, predictedDrag: CGFloat) -> Int {
        let predicted = centerIndex - Double(predictedDrag / BabyHeaderMetrics.swipeStride)
        let step = Int(min(max(predicted.rounded() - centerIndex, -1), 1))
        return min(max(index(at: centerIndex) + step, 0), babies.count - 1)
    }
}

enum BabyHeaderMetrics {
    static let barControlSize: CGFloat = 44
    static let peekScale: CGFloat = 0.86
    static let peekOpacity = 0.35
    static let outerScale: CGFloat = 0.70
    static let farScale: CGFloat = 0.58
    static let outerOpacity = 0.20
    static let outerStep: CGFloat = 19.5
    static let hiddenFraction: CGFloat = 1.0 / 3.0
    static let siblingSpacing: CGFloat = {
        let peekDiameter = barControlSize * peekScale
        return barControlSize / 2 + peekDiameter * (0.5 - hiddenFraction)
    }()
    /// Past this distance a Baby has faded out entirely.
    static let fadeOutDistance = 2.6
    static let swipeStride: CGFloat = 72
    static let trackOverhang: CGFloat = siblingSpacing + outerStep + barControlSize * (outerScale - 1) / 2
    static func trackOverhang(for babyCount: Int) -> CGFloat {
        switch babyCount {
        case ...1: 0
        case 2: siblingSpacing + barControlSize * (peekScale - 1) / 2
        default: trackOverhang
        }
    }

    static let settle = Animation.spring(duration: 0.4, bounce: 0.16)
    static let collapseDuration = 0.32
    static let collapse = Animation.spring(duration: collapseDuration, bounce: 0.1)
    static let collapseOffset: CGFloat = 24
    static let tuckedControlsScale: CGFloat = 0.15
}

private extension ScrollGeometry {
    var clampedOffset: CGFloat {
        let end = contentSize.height + contentInsets.top + contentInsets.bottom - containerSize.height
        return min(max(contentOffset.y + contentInsets.top, 0), max(end, 0))
    }
}

@MainActor
@Observable
final class BabyHeaderScroll {
    private enum Phase {
        case expanded
        case avatarOnly
        case returning
    }

    private var phase = Phase.expanded
    @ObservationIgnored private var turnPoint: CGFloat = 0

    var controlsHidden: Bool { phase == .avatarOnly }
    var siblingsHidden: Bool { phase != .expanded }

    func update(offset: CGFloat) {
        let reversal: CGFloat = 6
        if offset <= 0 {
            phase = .expanded
            return
        }
        switch phase {
        case .expanded:
            guard offset >= BabyHeaderMetrics.collapseOffset else { return }
            phase = .avatarOnly
        case .avatarOnly:
            turnPoint = max(turnPoint, offset)
            guard turnPoint - offset >= reversal else { return }
            phase = .returning
        case .returning:
            turnPoint = min(turnPoint, offset)
            guard offset >= BabyHeaderMetrics.collapseOffset, offset - turnPoint >= reversal else { return }
            phase = .avatarOnly
        }
        turnPoint = offset
    }
}

struct BabyHeaderBar<Trailing: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let baby: Baby
    let isScrolled: Bool
    let controlsHidden: Bool
    @ViewBuilder let trailing: () -> Trailing

    @State private var centerIndex: Double?
    @State private var dragWidth: CGFloat = 0
    @State private var dragAxis: Axis?
    @State private var revealedWhileScrolled = false
    @State private var hideTask: Task<Void, Never>?

    private var controlsTucked: Bool {
        controlsHidden && !voiceOverEnabled
    }

    private var siblingsExpanded: Bool {
        !isScrolled || revealedWhileScrolled || dragAxis == .horizontal
    }

    var body: some View {
        let layout = BabyHeaderLayout(babies: model.babies, active: baby)
        let age = baby.age(at: model.store.now).formatted

        ZStack {
            HStack(spacing: 8) {
                nameMenu(age: age)
                Spacer(minLength: 0)
                trailing()
            }
            .padding(.horizontal, 16)
            .scaleEffect(controlsTucked && !reduceMotion ? BabyHeaderMetrics.tuckedControlsScale : 1)
            .opacity(controlsTucked ? 0 : 1)
            .allowsHitTesting(!controlsTucked)
            .accessibilityHidden(controlsTucked)
            .animation(BabyHeaderMetrics.collapse, value: controlsTucked)

            avatarCluster(layout: layout)
        }
        .frame(minHeight: BabyHeaderMetrics.barControlSize)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .simultaneousGesture(layout.babies.count > 1 ? drag(layout) : nil)
        .animation(BabyHeaderMetrics.settle, value: baby.id)
        .animation(BabyHeaderMetrics.collapse, value: siblingsExpanded)
        .onChange(of: isScrolled) {
            if !isScrolled {
                hideTask?.cancel()
                revealedWhileScrolled = false
            }
        }
        .onChange(of: layout.activeIndex, initial: true) {
            syncCenterIndex(to: layout.activeIndex)
        }
        .onChange(of: layout.babies.count) {
            syncCenterIndex(to: layout.activeIndex)
        }
    }

    private func syncCenterIndex(to index: Int) {
        let target = Double(index)
        guard let centerIndex else {
            centerIndex = target
            return
        }
        guard centerIndex != target else { return }
        withAnimation(BabyHeaderMetrics.settle) { self.centerIndex = target }
    }

    private func nameMenu(age: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(baby.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Text(age)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .minimumScaleFactor(0.8)
        .frame(maxWidth: 124, minHeight: BabyHeaderMetrics.barControlSize - 8, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .glassEffect(.regular.interactive(), in: .capsule)
        .id(baby.id)
        .transition(.opacity)
        .babyMenu(baby: baby, age: age, window: window)
    }

    private func avatarCluster(layout: BabyHeaderLayout) -> some View {
        ZStack {
            if layout.babies.count > 1 {
                BabyHeaderTrack(
                    babies: layout.babies,
                    axis: .horizontal,
                    centerIndex: layout.displayedCenter(centerIndex ?? Double(layout.activeIndex), dragged: dragWidth),
                    expansion: siblingsExpanded ? 1 : 0,
                    onSelect: { index in move(to: index, in: layout) }
                )
                .frame(height: BabyHeaderMetrics.barControlSize)
                .zIndex(1)
            } else {
                BabyAvatarView(baby: baby, size: BabyHeaderMetrics.barControlSize)
                    .zIndex(1)
            }

            Menu {
                BabyMenuItems(baby: baby) { window.addingBaby = true }
            } label: {
                Color.clear
                    .frame(width: BabyHeaderMetrics.barControlSize, height: BabyHeaderMetrics.barControlSize)
                    .contentShape(Circle())
            }
            .accessibilityHidden(true)
            .zIndex(2)
        }
    }

    private func drag(_ layout: BabyHeaderLayout) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                if dragAxis == nil {
                    dragAxis = abs(value.translation.width) > abs(value.translation.height) ? .horizontal : .vertical
                }
                if dragAxis == .horizontal {
                    if isScrolled {
                        hideTask?.cancel()
                        revealedWhileScrolled = true
                    }
                    dragWidth = value.translation.width
                }
            }
            .onEnded { value in
                defer { dragAxis = nil }
                guard dragAxis == .horizontal, let centerIndex else { return }
                move(to: layout.settledIndex(from: centerIndex, predictedDrag: value.predictedEndTranslation.width), in: layout)
                scheduleCollapseIfScrolled()
            }
    }

    private func move(to index: Int, in layout: BabyHeaderLayout) {
        let target = min(max(index, 0), layout.babies.count - 1)
        withAnimation(BabyHeaderMetrics.settle) {
            centerIndex = Double(target)
            dragWidth = 0
        }
        let selected = layout.babies[target]
        if selected.id != baby.id { model.select(selected.id) }
    }

    private func scheduleCollapseIfScrolled() {
        hideTask?.cancel()
        guard isScrolled else { return }
        hideTask = Task {
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            withAnimation(BabyHeaderMetrics.collapse) {
                revealedWhileScrolled = false
            }
        }
    }
}

struct BabyHeaderTrack: View, Animatable {
    let babies: [Baby]
    let axis: Axis
    var centerIndex: Double
    var expansion: Double
    let onSelect: (Int) -> Void

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(centerIndex, expansion) }
        set {
            centerIndex = newValue.first
            expansion = newValue.second
        }
    }

    var body: some View {
        ZStack {
            ForEach(Array(babies.enumerated()), id: \.element.id) { index, baby in
                let distance = Double(index) - centerIndex
                let placement = Placement(distance: distance, expansion: expansion)
                let isFocused = abs(distance) < 0.5
                Button {
                    onSelect(index)
                } label: {
                    BabyAvatarView(baby: baby, size: BabyHeaderMetrics.barControlSize)
                }
                .buttonStyle(.plain)
                .scaleEffect(placement.scale)
                .opacity(placement.opacity)
                .offset(x: axis == .horizontal ? placement.offset : 0, y: axis == .vertical ? placement.offset : 0)
                .zIndex(-abs(distance))
                .allowsHitTesting(!isFocused && expansion > 0.5 && placement.opacity > 0.1)
                .accessibilityHidden(isFocused || expansion < 0.5 || placement.opacity < 0.1)
                .accessibilityLabel(baby.name)
                .accessibilityIdentifier("baby.header.peek")
            }
        }
    }

    private struct Placement {
        var offset: CGFloat
        var scale: CGFloat
        var opacity: Double

        init(distance: Double, expansion: Double) {
            let away = abs(distance)
            let rest = Self.resting(away: away)
            let collapsing = min(away, 1) * (1 - expansion)
            let collapsedScale: CGFloat = 0.72
            scale = rest.scale * (1 - collapsing) + collapsedScale * collapsing
            opacity = away < 0.01 ? 1 : rest.opacity * (1 - collapsing)
            offset = (distance < 0 ? -1 : 1) * rest.offset * expansion
        }

        private static func resting(away: Double) -> (offset: Double, scale: Double, opacity: Double) {
            let spacing = BabyHeaderMetrics.siblingSpacing
            let peekScale = BabyHeaderMetrics.peekScale
            let peekOpacity = BabyHeaderMetrics.peekOpacity
            if away <= 1 {
                return (away * spacing, lerp(1, peekScale, away), lerp(1, peekOpacity, away))
            }
            let offset = spacing + (away - 1) * BabyHeaderMetrics.outerStep
            if away <= 2 {
                return (offset, lerp(peekScale, BabyHeaderMetrics.outerScale, away - 1), lerp(peekOpacity, BabyHeaderMetrics.outerOpacity, away - 1))
            }
            let fade = min((away - 2) / (BabyHeaderMetrics.fadeOutDistance - 2), 1)
            return (offset, lerp(BabyHeaderMetrics.outerScale, BabyHeaderMetrics.farScale, min(away - 2, 1)), BabyHeaderMetrics.outerOpacity * (1 - fade))
        }

        private static func lerp(_ from: Double, _ to: Double, _ t: Double) -> Double {
            from + (to - from) * t
        }
    }
}

struct BabyHeaderActionButton: View {
    let icon: String
    let iconSize: CGFloat
    let accessibilityLabel: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            AppIcon(icon, size: iconSize)
                .foregroundStyle(.primary)
                .frame(width: BabyHeaderMetrics.barControlSize, height: BabyHeaderMetrics.barControlSize)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(accessibilityLabel)
    }
}

struct BabyMenuItems: View {
    @Environment(AppModel.self) private var model
    @Environment(\.iconStyle) private var iconStyle
    let baby: Baby
    let addBaby: () -> Void

    var body: some View {
        // A toggle per Baby rather than a Picker, because a menu shows a toggle's second Text as a subtitle and
        // drops a Picker option's.
        Section {
            ForEach(model.babies) { other in
                Toggle(isOn: Binding(get: { other.id == baby.id }, set: { if $0 { model.select(other.id) } })) {
                    Text(other.name)
                    Text(other.age(at: model.store.now).formatted)
                }
            }
        }
        if model.permissions.canEditFamilySetup {
            Button(action: addBaby) {
                Label("Add Baby", image: iconStyle.assetName(for: "ui-plus"))
            }
        }
    }
}

private struct BabyHeaderBarModifier<Trailing: View>: ViewModifier {
    @Environment(\.screenHeader) private var header
    let baby: Baby
    @ViewBuilder let trailing: () -> Trailing
    @State private var scroll = BabyHeaderScroll()
    @Environment(TimerBarLayout.self) private var timerBar: TimerBarLayout?

    func body(content: Content) -> some View {
        if case .wideTabs = header {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { WideTabsHeader(baby: baby, trailing: trailing) }
        } else {
            content
                .toolbarVisibility(.hidden, for: .navigationBar)
                .contentMargins(.top, topMargin, for: .scrollContent)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.clampedOffset
                } action: { _, offset in
                    let wasHidden = scroll.controlsHidden
                    scroll.update(offset: offset)
                    if wasHidden != scroll.controlsHidden {
                        timerBar?.revealingHeader = !scroll.controlsHidden
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    switch header {
                    case .babyHeader:
                        BabyHeaderBar(baby: baby, isScrolled: scroll.siblingsHidden, controlsHidden: scroll.controlsHidden, trailing: trailing)
                    case .detailSwitcher(let selection, let rowWidth):
                        SplitDetailSwitcher(selection: selection, rowWidth: rowWidth)
                    case .wideTabs, .none:
                        EmptyView()
                    }
                }
                // Restore native folding after the reveal, even if this tab never reports an idle scroll phase.
                .task(id: timerBar?.revealingHeader) {
                    guard timerBar?.revealingHeader == true else { return }
                    try? await Task.sleep(for: .seconds(BabyHeaderMetrics.collapseDuration))
                    if !Task.isCancelled { timerBar?.revealingHeader = false }
                }
                .onDisappear { timerBar?.revealingHeader = false }
        }
    }

    private var topMargin: CGFloat {
        if case .none = header { 12 } else { 4 }
    }
}

extension View {
    @MainActor
    func babyMenu(baby: Baby, age: String, window: WindowState) -> some View {
        // The Menu's label is clear and laid over the pill, because a Menu exposes its label's text to
        // accessibility as extra elements no matter what the label says.
        self
            .accessibilityHidden(true)
            .overlay {
                Menu {
                    BabyMenuItems(baby: baby) { window.addingBaby = true }
                } label: {
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Capsule())
                }
                .accessibilityIdentifier("baby.header.menu")
                .accessibilityLabel(baby.name)
                .accessibilityValue(age)
                .accessibilityHint("Shows your Babies")
            }
    }

    func babyHeaderBar<Trailing: View>(_ baby: Baby, @ViewBuilder trailing: @escaping () -> Trailing) -> some View {
        modifier(BabyHeaderBarModifier(baby: baby, trailing: trailing))
    }

    func babyHeaderBar(_ baby: Baby) -> some View {
        babyHeaderBar(baby) { EmptyView() }
    }
}
