import BabylogCore
import SwiftUI

struct TimerBarState: Equatable {
    let timers: [RunningTimer]
    let isExpanded: Bool

    var expanded: Bool { isExpanded && timers.count > 1 }
    var stacked: Bool { !expanded && timers.count > 1 }
    var cards: [RunningTimer] { expanded ? timers : Array(timers.prefix(1)) }

    var placement: TimerBarCard.Placement {
        if expanded { return .expandedRow }
        return stacked ? .topOfStack(count: timers.count) : .alone
    }

    func allowsSwipeDismiss(for timer: RunningTimer) -> Bool {
        !stacked && timer.reading.isEnded
    }
}

struct TabTimerBar: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var headerReturning = false
    let isShared: Bool
    let canFold: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            let timers = isShared ? model.read([]) { try model.store.timerBar(in: model.familyID) } : []
            // Stacks and larger text need the variable height of the overlay.
            let accessory = canFold && typeSize <= .xLarge && timers.count == 1
            content
                .onPreferenceChange(BabyHeaderReturningKey.self) { headerReturning = $0 }
                .tabBarMinimizeBehavior(accessory && !headerReturning ? .onScrollDown : .never)
                .tabViewBottomAccessory(isEnabled: accessory) {
                    if accessory, let timer = timers.first {
                        TimerAccessory(timer: timer)
                    }
                }
                .overlay(alignment: .bottom) {
                    if isShared {
                        TimerBarOverlay(tabTimers: timers, usesAccessory: accessory)
                            .centeredColumn()
                    }
                }
        } else {
            content.overlay(alignment: .bottom) {
                if isShared { TimerBarOverlay().centeredColumn() }
            }
        }
    }
}

private struct TimerAccessory: View {
    @Environment(AppModel.self) private var model
    @Environment(EntryEditorPresentation.self) private var editor
    let timer: RunningTimer

    var body: some View {
        let overlap = timer.entry.kind == .sleep && model.read(false) {
            try model.store.overlappingSleepIDs(for: timer.entry.babyID).contains(timer.entry.id)
        }
        TimerBarCard(
            timer: timer, placement: .alone, hasSleepOverlap: overlap,
            isExpanded: .constant(false)
        )
        .equatable()
        .background { TimerBarZoomAnchor(sourceID: editor.timerZoomSourceID(for: timer.entry.id)) }
        .modifier(TimerCardGestures(timer: timer, allowsDismiss: timer.reading.isEnded))
    }
}

struct TimerBarOverlay: View {
    private static let spring = Animation.spring(response: 0.36, dampingFraction: 0.84)

    @Environment(AppModel.self) private var model
    @Environment(TimerBarLayout.self) private var layout
    @Environment(EntryEditorPresentation.self) private var editorPresentation
    @State private var isExpanded = false
    var tabTimers: [RunningTimer]?
    var usesAccessory = false

    var body: some View {
        let timers = tabTimers ?? model.read([]) { try model.store.timerBar(in: model.familyID) }
        let overlaps = usesAccessory || timers.isEmpty ? [] : model.read([]) { try model.store.overlappingSleepIDs(in: model.familyID) }
        let state = TimerBarState(timers: timers, isExpanded: isExpanded)
        ZStack(alignment: .bottom) {
            if state.expanded {
                TimerBarScrim(isExpanded: $isExpanded)
            }
            if !usesAccessory, !state.cards.isEmpty, let clearance = layout.tabBarClearance {
                TimerBarCards(state: state, overlaps: overlaps, isExpanded: $isExpanded)
                    .placedAboveTabBar(clearance: clearance)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let zoomed = editorPresentation.zoomed, let clearance = layout.tabBarClearance,
               !state.cards.contains(where: { $0.entry.id == zoomed.entry }) {
                // The editor's timer has no card to shrink back into: it ended while the editor was open, or it sits
                // under the top of the collapsed stack. The editor closes into the bar's place instead.
                TimerBarZoomAnchor(sourceID: zoomed.sourceID)
                    .frame(height: TimerBarCard.minHeight)
                    .placedAboveTabBar(clearance: clearance)
            }
        }
        .animation(Self.spring, value: state.expanded)
        .animation(Self.spring, value: timers.map(\.id))
        .onChange(of: timers.count) { _, count in
            if count <= 1 { isExpanded = false }
        }
        .onChange(of: editorPresentation.zoomed) { previous, editor in
            guard editor?.phase == .closing || (editor == nil && previous?.phase != .cancelling) else { return }
            // The stack stays expanded under an editor opened from a row, so the row is there to zoom out of. It
            // collapses in one step as the editor starts to close, while the editor still covers it.
            var collapse = Transaction()
            collapse.disablesAnimations = editor != nil
            withTransaction(collapse) { isExpanded = false }
        }
        .onChange(of: !usesAccessory && !timers.isEmpty, initial: true) { _, shown in
            layout.shows(shown)
        }
    }
}

/// One `ForEach` for every placement, so a surviving card keeps its identity across expand and collapse.
private struct TimerBarCards: View {
    private static let spacing: CGFloat = 10
    private static let peek: CGFloat = 11

    private struct MeasuredHeight: Equatable {
        let height: CGFloat
        let expanded: Bool
    }

    @Environment(AppModel.self) private var model
    @Environment(TimerBarLayout.self) private var layout
    @Environment(EntryEditorPresentation.self) private var editorPresentation
    let state: TimerBarState
    let overlaps: Set<EntryID>
    @Binding var isExpanded: Bool
    @Namespace private var glass

    var body: some View {
        // Half the gap between rows, so rows blend only while they move apart and stay separate at rest.
        GlassEffectContainer(spacing: Self.spacing / 2) {
            VStack(spacing: Self.spacing) {
                ForEach(state.cards) { timer in
                    TimerBarCard(
                        timer: timer,
                        placement: state.placement,
                        hasSleepOverlap: overlaps.contains(timer.entry.id),
                        isExpanded: $isExpanded
                    )
                        .equatable()
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .glassEffectID(timer.id, in: glass)
                        .modifier(TimerCardGestures(timer: timer, allowsDismiss: state.allowsSwipeDismiss(for: timer)))
                        .anchorPreference(key: RowBounds.self, value: .bounds) { [timer.entry.id: $0] }
                        .zIndex(timer.id == state.cards.first?.id ? 1 : 0)
                        .transition(CardRowTransition())
                }
            }
            // Keep each card its own accessibility container instead of letting SwiftUI hoist the lone collapsed
            // card's identifier onto the container when it expands to multiple rows.
            .accessibilityElement(children: .contain)
        }
        .padding(.bottom, state.stacked ? Self.peek : 0)
        // The zoom never finds a source inside a `GlassEffectContainer`, so each card's source sits behind the
        // container, in the card's place.
        .backgroundPreferenceValue(RowBounds.self) { rows in
            GeometryReader { proxy in
                ForEach(state.cards) { timer in
                    if let bounds = rows[timer.entry.id].map({ proxy[$0] }) {
                        TimerBarZoomAnchor(sourceID: editorPresentation.timerZoomSourceID(for: timer.entry.id))
                            .frame(width: bounds.width, height: bounds.height)
                            .position(x: bounds.midX, y: bounds.midY)
                    }
                }
                if state.stacked, let top = state.cards.first, let bounds = rows[top.entry.id].map({ proxy[$0] }) {
                    peekingCard
                        .frame(width: bounds.width, height: bounds.height)
                        .position(x: bounds.midX, y: bounds.midY)
                }
            }
        }
        .onGeometryChange(for: MeasuredHeight.self) { proxy in
            MeasuredHeight(height: proxy.size.height, expanded: state.expanded)
        } action: { measured in
            if measured.expanded {
                layout.expandedHeight = measured.height
            } else {
                layout.expandedHeight = 0
                layout.measured(collapsedHeight: measured.height)
            }
        }
        .onDisappear { layout.expandedHeight = 0 }
    }

    /// Glass of its own, outside any `GlassEffectContainer`, which would melt it into the top card. It takes no shadow
    /// and no opacity: each is an offscreen pass over glass that redraws whenever the list behind it scrolls.
    private var peekingCard: some View {
        Color.clear
            .contentShape(.capsule)
            .onTapGesture {
                model.play(.tapped)
                isExpanded = true
            }
            .glassEffect(.regular, in: .capsule)
            .scaleEffect(x: 0.935, y: 0.96, anchor: .bottom)
            .offset(y: Self.peek)
            .accessibilityHidden(true)
    }

    private struct RowBounds: PreferenceKey {
        static var defaultValue: [Entry.ID: Anchor<CGRect>] { [:] }

        static func reduce(value: inout [Entry.ID: Anchor<CGRect>], nextValue: () -> [Entry.ID: Anchor<CGRect>]) {
            value.merge(nextValue()) { $1 }
        }
    }

    /// Disables hit-testing the moment a row starts leaving the stack, so a swipe on the collapsed top card cannot hit
    /// a departing paused row behind it.
    private struct CardRowTransition: Transition {
        func body(content: Content, phase: TransitionPhase) -> some View {
            content
                .opacity(phase.isIdentity ? 1 : 0)
                .allowsHitTesting(phase.isIdentity)
        }
    }
}

/// Somewhere for the editor's zoom to start and end where no card can be its source.
private struct TimerBarZoomAnchor: View {
    let sourceID: EntryEditorZoomID

    var body: some View {
        // The zoom ignores a source that draws nothing, so this draws next to nothing.
        Color.white.opacity(0.001)
            .entryEditorZoomSource(sourceID, cornerRadius: TimerBarCard.capsuleRadius)
            .allowsHitTesting(false)
    }
}

private struct TimerCardGestures: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(EntryEditorPresentation.self) private var editorPresentation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let timer: RunningTimer
    let allowsDismiss: Bool

    func body(content: Content) -> some View {
        content
            .timerCardDismissible(entryID: timer.entry.id, enabled: allowsDismiss) {
                model.dismissStoppedTimer(timer.entry.id)
            }
            .gesture(
                TimerSheetPan(
                    direction: .up,
                    canStart: { _ in TimerSheet.isSupported(reduceMotion: reduceMotion) },
                    changed: { editorPresentation.pullUp(timer.entry, distance: $0) },
                    ended: { editorPresentation.releaseBar(projectedDistance: $0) }
                )
            )
    }
}

extension View {
    fileprivate func placedAboveTabBar(clearance: CGFloat) -> some View {
        padding(.horizontal, 16)
            .padding(.bottom, clearance + TimerBarLayout.gap)
            .ignoresSafeArea(edges: .bottom)
    }

    fileprivate func timerCardDismissible(entryID: EntryID, enabled: Bool, onDismiss: @escaping () -> Void) -> some View {
        modifier(TimerCardDismissModifier(entryID: entryID, enabled: enabled, onDismiss: onDismiss))
    }
}

enum TimerCardSwipe {
    enum Axis: Equatable {
        case horizontal
        case vertical
    }

    enum Direction: Equatable {
        case left
        case right
        case down
    }

    static func axis(for delta: CGPoint) -> Axis? {
        if delta.x != 0, abs(delta.x) > abs(delta.y) * 1.1 {
            return .horizontal
        }
        if delta.y > 0, abs(delta.y) > abs(delta.x) * 1.1 {
            return .vertical
        }
        return nil
    }

    static func dragOffset(for translation: CGSize, axis: Axis?) -> CGSize {
        switch axis {
        case .horizontal?: CGSize(width: translation.width, height: 0)
        case .vertical?: CGSize(width: 0, height: max(0, translation.height))
        case nil: .zero
        }
    }

    static func dismissDirection(translation: CGSize, velocity: CGPoint, axis: Axis?) -> Direction? {
        switch axis {
        case .horizontal?:
            if (translation.width < -64 && velocity.x <= 200) || (translation.width < -24 && velocity.x < -400) {
                return .left
            }
            if (translation.width > 64 && velocity.x >= -200) || (translation.width > 24 && velocity.x > 400) {
                return .right
            }
            return nil
        case .vertical?:
            if (translation.height > 24 && velocity.y >= -150) || (translation.height > 10 && velocity.y > 220) {
                return .down
            }
            return nil
        case nil:
            return nil
        }
    }

    static func exitOffset(from current: CGSize, direction: Direction, cardSize: CGSize) -> CGSize {
        let horizontalDistance = max(cardSize.width, 360) + 48
        let verticalDistance = max(cardSize.height, TimerBarCard.minHeight) + 120
        switch direction {
        case .left:
            return CGSize(width: min(current.width, -horizontalDistance), height: 0)
        case .right:
            return CGSize(width: max(current.width, horizontalDistance), height: 0)
        case .down:
            return CGSize(width: 0, height: max(current.height, verticalDistance))
        }
    }

    static func exitDuration(from current: CGSize, to target: CGSize, velocity: CGPoint, direction: Direction) -> TimeInterval {
        let remaining: CGFloat
        let speed: CGFloat
        switch direction {
        case .left, .right:
            remaining = abs(target.width - current.width)
            speed = abs(velocity.x)
        case .down:
            remaining = abs(target.height - current.height)
            speed = abs(velocity.y)
        }
        guard remaining > 0 else { return 0.14 }
        return min(0.24, max(0.14, Double(remaining / max(speed, 1_400))))
    }

    static func opacity(for offset: CGSize, isDismissing: Bool) -> Double {
        if isDismissing { return 0 }
        let progress = max(abs(offset.width) / 160, max(0, offset.height) / 80)
        return max(0.35, 1 - Double(progress) * 0.65)
    }
}

private struct TimerCardDismissModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entryID: EntryID
    let enabled: Bool
    let onDismiss: () -> Void
    @State private var dragOffset: CGSize = .zero
    @State private var cardSize: CGSize = .zero
    @State private var isDismissing = false

    func body(content: Content) -> some View {
        content
            .offset(enabled ? dragOffset : .zero)
            .opacity(enabled ? TimerCardSwipe.opacity(for: dragOffset, isDismissing: isDismissing) : 1)
            .allowsHitTesting(!isDismissing)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { cardSize = $0 }
            .gesture(
                // Keep the pan recognizer active while the card is interactive so swiping a running card or collapsed
                // stack cancels the underlying button touch instead of expanding the stack or opening the editor.
                TimerCardDismissGesture(
                    isEnabled: !isDismissing,
                    onChanged: { offset in
                        guard enabled, !isDismissing else { return }
                        dragOffset = offset
                    },
                    onEnded: { direction, velocity in
                        guard enabled, !isDismissing else { return }
                        if let direction {
                            finishDismiss(in: direction, velocity: velocity)
                        } else {
                            withAnimation(reduceMotion ? .easeOut(duration: 0.18) : .spring(response: 0.32, dampingFraction: 0.84)) {
                                dragOffset = .zero
                            }
                        }
                    }
                )
            )
            .onChange(of: enabled) { _, isEnabled in
                if !isEnabled { reset() }
            }
            .onChange(of: entryID) {
                reset()
            }
            .accessibilityActions {
                if enabled, !isDismissing {
                    Button("Dismiss", action: onDismiss)
                }
            }
    }

    private func finishDismiss(in direction: TimerCardSwipe.Direction, velocity: CGPoint) {
        let dismissedEntry = entryID
        let target = TimerCardSwipe.exitOffset(from: dragOffset, direction: direction, cardSize: cardSize)
        let duration = reduceMotion
            ? 0.16
            : TimerCardSwipe.exitDuration(from: dragOffset, to: target, velocity: velocity, direction: direction)
        withAnimation(.easeOut(duration: duration), completionCriteria: .logicallyComplete) {
            isDismissing = true
            if !reduceMotion {
                dragOffset = target
            }
        } completion: {
            guard isDismissing, enabled, entryID == dismissedEntry else { return }
            onDismiss()
        }
    }

    private func reset() {
        isDismissing = false
        dragOffset = .zero
    }
}

private struct TimerCardDismissGesture: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let onChanged: (CGSize) -> Void
    let onEnded: (TimerCardSwipe.Direction?, CGPoint) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.maximumNumberOfTouches = 1
        recognizer.isEnabled = isEnabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        if recognizer.isEnabled != isEnabled {
            recognizer.isEnabled = isEnabled
        }
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let host = recognizer.view?.superview ?? recognizer.view
        let translation = recognizer.translation(in: host)
        let velocity = recognizer.velocity(in: host)
        switch recognizer.state {
        case .began, .changed:
            let offset = TimerCardSwipe.dragOffset(
                for: CGSize(width: translation.x, height: translation.y),
                axis: context.coordinator.axis
            )
            onChanged(offset)
        case .ended:
            let direction = TimerCardSwipe.dismissDirection(
                translation: CGSize(width: translation.x, height: translation.y),
                velocity: velocity,
                axis: context.coordinator.axis
            )
            context.coordinator.axis = nil
            onEnded(direction, velocity)
        case .cancelled, .failed:
            context.coordinator.axis = nil
            onEnded(nil, .zero)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var axis: TimerCardSwipe.Axis?

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else {
                axis = nil
                return false
            }
            let host = pan.view?.superview ?? pan.view
            let velocity = pan.velocity(in: host)
            let delta = velocity == .zero ? pan.translation(in: host) : velocity
            axis = TimerCardSwipe.axis(for: delta)
            return axis != nil
        }
    }
}

private struct TimerBarScrim: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var isExpanded: Bool

    var body: some View {
        Color.black
            .opacity(colorScheme == .dark ? 0.42 : 0.20)
            .ignoresSafeArea()
            .onTapGesture { isExpanded = false }
            .accessibilityLabel("Collapse running timers")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("timerBar.scrim")
            .transition(.opacity)
    }
}
