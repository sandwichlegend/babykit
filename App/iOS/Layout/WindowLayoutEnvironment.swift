import BabylogCore
import SwiftUI
import UIKit

extension EnvironmentValues {
    @Entry var windowLayout = WindowLayout.phone
    @Entry var screenHeader = ScreenHeader.babyHeader
}

enum ScreenHeader {
    case babyHeader
    case none
    case wideTabs
    case detailSwitcher(Binding<DetailPane>, rowWidth: CGFloat)
}

@MainActor
@Observable
final class WindowState {
    var navigation: NavigationState
    var settingsSheet: SettingsSheet?
    var arrangingQuickActions = false
    var addingBaby = false
    var goalEditor: GoalEditorMode?
    var dataSheet: DataSheet?
    var dataSheetFollowUp: DataSheetFollowUp?
    var dataDetail: FeedingDetailKind?
    var showsMilkFlow = false
    var dataGoalDetail: GoalDetailDestination?
    var showsArchivedGoals = false {
        didSet { if !showsArchivedGoals { archivedGoalDetail = nil } }
    }
    var archivedGoalDetail: GoalDetailDestination?
    var dataScrollTarget: String?
    var growthKind = MeasurementKind.weight
    @ObservationIgnored var scrollOffsets: [AppSection: CGFloat] = [:]

    init(navigation: NavigationState = NavigationState()) {
        self.navigation = navigation
    }

    func openSettings() {
        settingsSheet = SettingsSheet(destination: nil)
    }

    func touchInSplit(_ section: AppSection) {
        if navigation.lastTouchedInSplit != section { navigation.touchInSplit(section) }
    }

    func followOpenGoal(from old: WindowLayoutMode, to new: WindowLayoutMode) {
        guard (old == .wideTabs) != (new == .wideTabs), dataGoalDetail != nil || showsArchivedGoals else { return }
        let (from, to): (AppSection, AppSection) = new == .wideTabs ? (.data, .home) : (.home, .data)
        if navigation.selectedTab == from { navigation.selectTab(to) }
    }

    func resetScrollOffsets() {
        scrollOffsets.removeAll()
    }
}

extension View {
    /// A safe area set outside `NavigationStack` never reaches its `List`, so each screen applies this inside its stack.
    func centeredColumn() -> some View {
        modifier(CenteredColumn())
    }

    func preservesScrollOffset(for section: AppSection, babyID: BabyID) -> some View {
        modifier(PreservesScrollOffset(section: section, babyID: babyID))
    }
}

private struct PreservesScrollOffset: ViewModifier {
    @Environment(WindowState.self) private var window
    let section: AppSection
    let babyID: BabyID

    @State private var restored = false

    func body(content: Content) -> some View {
        let target = window.scrollOffsets[section] ?? 0
        content
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, geometry.contentOffset.y + geometry.contentInsets.top)
            } action: { _, offset in
                guard restored else { return }
                window.scrollOffsets[section] = offset
            }
            .overlay {
                if !restored {
                    // SwiftUI's ScrollPosition.scrollTo(y:) is a no-op on List, so restoration sets the backing UIScrollView offset once on mount.
                    ScrollOffsetRestorer(target: target) {
                        restored = true
                    }
                    .allowsHitTesting(false)
                }
            }
            .onChange(of: babyID) {
                restored = true
            }
    }
}

private struct ScrollOffsetRestorer: UIViewRepresentable {
    let target: CGFloat
    let onDone: () -> Void

    func makeUIView(context: Context) -> ScrollOffsetAnchorView {
        let view = ScrollOffsetAnchorView()
        view.configure(target: target, onDone: onDone)
        return view
    }

    func updateUIView(_ uiView: ScrollOffsetAnchorView, context: Context) {
        uiView.configure(target: target, onDone: onDone)
    }

    final class ScrollOffsetAnchorView: UIView {
        private var target: CGFloat = 0
        private var onDone: (() -> Void)?
        private var finished = false
        private var contentSizeObservation: NSKeyValueObservation?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isHidden = true
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        func configure(target: CGFloat, onDone: @escaping () -> Void) {
            self.target = target
            self.onDone = onDone
            attemptRestore()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attemptRestore()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            attemptRestore()
        }

        private func attemptRestore() {
            guard !finished else { return }
            guard target > 0 else {
                complete()
                return
            }
            guard window != nil, let scrollView = Self.enclosingScrollView(near: self) else { return }
            if apply(to: scrollView) {
                complete()
            } else if contentSizeObservation == nil {
                contentSizeObservation = scrollView.observe(\.contentSize, options: [.new]) { [weak self] scrollView, _ in
                    Task { @MainActor [weak self] in
                        guard let self, !self.finished, self.apply(to: scrollView) else { return }
                        self.complete()
                    }
                }
            }
        }

        private func apply(to scrollView: UIScrollView) -> Bool {
            guard scrollView.bounds.height > 0, scrollView.contentSize.height > 0 else { return false }
            let insets = scrollView.adjustedContentInset
            let maxOffset = max(0, scrollView.contentSize.height + insets.top + insets.bottom - scrollView.bounds.height)
            let clamped = min(target, maxOffset)
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: clamped - insets.top), animated: false)
            return true
        }

        private func complete() {
            guard !finished else { return }
            finished = true
            contentSizeObservation = nil
            let done = onDone
            onDone = nil
            Task { @MainActor in done?() }
        }

        private static func enclosingScrollView(near view: UIView) -> UIScrollView? {
            var ancestor = view.superview
            for _ in 0..<6 {
                guard let current = ancestor else { return nil }
                if let found = firstScrollView(in: current) { return found }
                ancestor = current.superview
            }
            return nil
        }

        private static func firstScrollView(in root: UIView) -> UIScrollView? {
            if let scrollView = root as? UIScrollView { return scrollView }
            for child in root.subviews {
                if let found = firstScrollView(in: child) { return found }
            }
            return nil
        }
    }
}

private struct CenteredColumn: ViewModifier {
    @Environment(\.windowLayout) private var layout
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        let margin = layout.centeredMaxWidth.map { max(0, (width - CGFloat($0)) / 2) } ?? 0
        content
            .safeAreaPadding(.horizontal, margin)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { measured in
                width = measured
            }
    }
}

struct PaneTouchObserver: UIGestureRecognizerRepresentable {
    let onTouch: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> TouchDownRecognizer {
        let recognizer = TouchDownRecognizer()
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = context.coordinator
        recognizer.onTouch = onTouch
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: TouchDownRecognizer, context: Context) {
        recognizer.onTouch = onTouch
    }

    final class TouchDownRecognizer: UIGestureRecognizer {
        var onTouch: (() -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            onTouch?()
            state = .failed
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}

enum SplitDetailSwitcherStyle: String, CaseIterable, Identifiable {
    case segmented, tabBar

    static let storageKey = "BabylogSplitSwitcher"

    var id: Self { self }

    var title: String {
        switch self {
        case .segmented: "Segmented control"
        case .tabBar: "Tab bar"
        }
    }
}

extension DetailPane {
    var title: LocalizedStringKey {
        switch self {
        case .data: "Data"
        case .growth: "Growth"
        }
    }

    var icon: String {
        switch self {
        case .data: "ui-data"
        case .growth: "ui-growth"
        }
    }
}

/// Gives Data or Growth the whole split, and brings Home back.
struct SplitFullScreenToggle: View {
    static let inset = CGSize(width: 16, height: 4)

    @Environment(WindowState.self) private var window
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isFullScreen = window.navigation.isDetailFullScreen
        Button {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0)) {
                if isFullScreen { window.navigation.collapseDetail() } else { window.navigation.expandDetail() }
            }
        } label: {
            Image(systemName: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: BabyHeaderMetrics.barControlSize, height: BabyHeaderMetrics.barControlSize)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(isFullScreen ? Text("Show Home") : Text("Full Screen"))
        .accessibilityIdentifier("split.fullScreen")
        .padding(.horizontal, Self.inset.width)
        .padding(.vertical, Self.inset.height)
    }
}

struct SplitDetailSwitcher: View {
    @AppStorage(SplitDetailSwitcherStyle.storageKey) private var storedStyle = SplitDetailSwitcherStyle.segmented
    @Binding var selection: DetailPane
    /// Keeps the row on its own half of an iPhone Duo in full screen, so it never moves or crosses the crease.
    var rowWidth: CGFloat

    var body: some View {
        Group {
            switch AppConfig.isDevChannel ? storedStyle : .segmented {
            case .segmented:
                Picker("Show", selection: $selection) {
                    ForEach(DetailPane.allCases, id: \.self) { pane in
                        Text(pane.title).tag(pane)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 360)
            case .tabBar:
                tabBar
            }
        }
        .frame(minHeight: BabyHeaderMetrics.barControlSize)
        // Room for the toggle on both sides keeps the switcher centered in the row and clear of it.
        .padding(.horizontal, BabyHeaderMetrics.barControlSize + 8)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, SplitFullScreenToggle.inset.width)
        .padding(.vertical, SplitFullScreenToggle.inset.height)
        .overlay(alignment: .topLeading) {
            SplitFullScreenToggle()
        }
        .frame(maxWidth: rowWidth)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(DetailPane.allCases, id: \.self) { pane in
                let isSelected = pane == selection
                Button {
                    selection = pane
                } label: {
                    VStack(spacing: 2) {
                        AppIcon(pane.icon, size: 24)
                        Text(pane.title)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .padding(.horizontal, 12)
                    .background {
                        if isSelected { Capsule().fill(.primary.opacity(0.08)) }
                    }
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .frame(maxWidth: 280)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}
