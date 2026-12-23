import BabylogCore
import SwiftUI

struct BabySideRail: View {
    /// The system clock and status ring take the rail's top, down to about here on the iPhone Duo.
    static let systemStatusClearance: CGFloat = 165
    /// The region iOS reports ends well below the ring. Going this far into it leaves the photo where it was on a
    /// folded iPhone Duo with no Live Activity (174pt reported), and still clears the ring with one (264pt).
    private static let systemStatusSlack: CGFloat = 10
    /// iOS centers the Duo's clock, camera ring and tab bar 48pt from the screen edge inside the 84pt rail, leaving a 12pt outer margin.
    static let outerEdgeMargin: CGFloat = 12

    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let baby: Baby
    let edge: SideRailEdge

    @State private var centerIndex: Double?
    @State private var dragHeight: CGFloat = 0
    @State private var dragAxis: Axis?
    @State private var statusBottom: CGFloat = 0

    var body: some View {
        let layout = BabyHeaderLayout(babies: model.babies, active: baby)
        VStack(spacing: 16) {
            photo(layout: layout)
                .padding(.vertical, layout.babies.count > 1 ? BabyHeaderMetrics.trackOverhang : 0)
            BabyHeaderActionButton(icon: "ui-settings", iconSize: 24, accessibilityLabel: "Settings", action: window.openSettings)
        }
        .padding(.top, max(Self.systemStatusClearance, statusBottom - Self.systemStatusSlack))
        .padding(edge == .trailing ? .trailing : .leading, Self.outerEdgeMargin)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self, of: Self.systemStatusBottom) { statusBottom = $0 }
        .animation(BabyHeaderMetrics.settle, value: baby.id)
        .onChange(of: layout.activeIndex, initial: true) {
            settle(on: layout.activeIndex)
        }
        .onChange(of: layout.babies.count) {
            settle(on: layout.activeIndex)
        }
    }

    /// Another app's Live Activity grows the system's strip under the clock, by about 90pt on the folded iPhone Duo,
    /// and would cover the photo. iOS reports the strip as an occlusion region from 27.1; before that only the fixed
    /// clearance applies.
    nonisolated private static func systemStatusBottom(_ proxy: GeometryProxy) -> CGFloat {
        guard #available(iOS 27.1, *) else { return 0 }
        return proxy.reservedRegions(kind: .occlusion)
            .filter { $0.frame.minY < systemStatusClearance }
            .map(\.frame.maxY)
            .max() ?? 0
    }

    private func photo(layout: BabyHeaderLayout) -> some View {
        let age = baby.age(at: model.store.now).formatted
        return ZStack {
            if layout.babies.count > 1 {
                BabyHeaderTrack(
                    babies: layout.babies,
                    axis: .vertical,
                    centerIndex: layout.displayedCenter(centerIndex ?? Double(layout.activeIndex), dragged: dragHeight),
                    expansion: 1,
                    onSelect: { index in move(to: index, in: layout) }
                )
                .frame(width: BabyHeaderMetrics.barControlSize, height: BabyHeaderMetrics.barControlSize)
            } else {
                BabyAvatarView(baby: baby, size: BabyHeaderMetrics.barControlSize)
            }

            Menu {
                BabyMenuItems(baby: baby) { window.addingBaby = true }
            } label: {
                Color.clear
                    .frame(width: BabyHeaderMetrics.barControlSize, height: BabyHeaderMetrics.barControlSize)
                    .contentShape(Circle())
            }
            .accessibilityIdentifier("baby.header.menu")
            .accessibilityLabel(baby.name)
            .accessibilityValue(age)
            .accessibilityHint("Shows your Babies")
        }
        .contentShape(Rectangle())
        .simultaneousGesture(layout.babies.count > 1 ? drag(layout) : nil)
    }

    private func drag(_ layout: BabyHeaderLayout) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                if dragAxis == nil {
                    dragAxis = abs(value.translation.height) > abs(value.translation.width) ? .vertical : .horizontal
                }
                if dragAxis == .vertical {
                    dragHeight = value.translation.height
                }
            }
            .onEnded { value in
                defer { dragAxis = nil }
                guard dragAxis == .vertical, let centerIndex else { return }
                move(to: layout.settledIndex(from: centerIndex, predictedDrag: value.predictedEndTranslation.height), in: layout)
            }
    }

    private func settle(on index: Int) {
        let target = Double(index)
        guard let centerIndex else {
            centerIndex = target
            return
        }
        guard centerIndex != target else { return }
        withAnimation(BabyHeaderMetrics.settle) { self.centerIndex = target }
    }

    private func move(to index: Int, in layout: BabyHeaderLayout) {
        let target = min(max(index, 0), layout.babies.count - 1)
        withAnimation(BabyHeaderMetrics.settle) {
            centerIndex = Double(target)
            dragHeight = 0
        }
        let selected = layout.babies[target]
        if selected.id != baby.id { model.select(selected.id) }
    }
}
