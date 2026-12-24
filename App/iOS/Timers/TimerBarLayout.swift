import SwiftUI

/// What the Timer bar and the tabs beneath it tell each other about the bottom of the screen. Each value has one small
/// reader, so a change redraws that reader and never a whole tab.
@MainActor
@Observable
final class TimerBarLayout {
    static let gap: CGFloat = 8

    /// From the bottom of the screen up to the top of the tab bar. `nil` until a tab has measured it.
    private(set) var tabBarClearance: CGFloat?
    var expandedHeight: CGFloat = 0
    var activeHeader: BabyHeaderScroll?
    var canFold = false
    var folded: Bool { canFold && activeHeader?.controlsHidden == true }
    private var collapsedHeight: CGFloat = 0
    private var showsBar = false

    /// The room each tab keeps free above the tab bar, so its last row scrolls clear of the Timer bar.
    var reservedHeight: CGFloat {
        showsBar && collapsedHeight > 0 ? collapsedHeight + Self.gap * 2 : 0
    }

    func measured(tabBarClearance clearance: CGFloat) {
        if Self.moved(from: tabBarClearance, to: clearance) { tabBarClearance = clearance }
    }

    func measured(collapsedHeight height: CGFloat) {
        if Self.moved(from: collapsedHeight, to: height) { collapsedHeight = height }
    }

    func shows(_ shown: Bool) {
        if showsBar != shown { showsBar = shown }
    }

    /// Layout reports the same length a fraction of a point apart from one pass to the next. Following those would
    /// redraw the bar and every tab's inset for a move nobody can see.
    private static func moved(from old: CGFloat?, to new: CGFloat) -> Bool {
        guard let old else { return true }
        return abs(new - old) > 0.5
    }
}

extension View {
    /// Measures where the tab bar starts above a tab's content, so the Timer bar can sit just over it.
    func measuresTabBarClearance() -> some View {
        modifier(TabBarProbe())
    }
}

/// Room for the Timer bar at the bottom of a tab's scrolling content. It goes in a bottom `safeAreaInset` inside the
/// tab's `NavigationStack`: one applied outside the stack never reaches the list.
struct TimerBarSpacer: View {
    /// `nil` when a screen is shown on its own, outside the tabs.
    @Environment(TimerBarLayout.self) private var layout: TimerBarLayout?

    var body: some View {
        if let height = layout?.reservedHeight, height > 0 {
            Color.clear
                .frame(height: height)
                .allowsHitTesting(false)
        }
    }
}

private struct TabBarProbe: ViewModifier {
    @Environment(TimerBarLayout.self) private var layout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .toolbarVisibility(layout.folded ? .hidden : .automatic, for: .tabBar)
            .animation(reduceMotion ? nil : BabyHeaderMetrics.collapse, value: layout.folded)
            .background {
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.safeAreaInsets.bottom
                    } action: { clearance in
                        // Keep the expanded destination while the system tab bar is hidden.
                        if !layout.folded { layout.measured(tabBarClearance: clearance) }
                    }
                    .ignoresSafeArea(.keyboard)
            }
    }
}
