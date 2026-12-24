import BabylogCore
import SwiftUI

@MainActor
@Observable
final class TimerSheet {
    enum Position: Equatable {
        case collapsed
        case pullingUp(CGFloat)
        case cancelling
        case expanded
        case pullingDown(CGFloat)
        case closing
    }

    static let releaseDistance: CGFloat = 180
    static let spring = Animation.spring(duration: 0.5, bounce: 0)
    static var isSupported: Bool {
        isSupported(reduceMotion: UIAccessibility.isReduceMotionEnabled)
    }

    static func isSupported(reduceMotion: Bool) -> Bool {
        UIDevice.current.userInterfaceIdiom == .phone && !reduceMotion
    }

    let kind: EntryKind
    let categoryID: CustomCategoryID?
    var position: Position = .collapsed
    @ObservationIgnored var atTop = true

    init?(payload: EntryPayload?) {
        guard Self.isSupported, let payload, payload.timerKind != nil else { return nil }
        kind = payload.kind
        categoryID = if case .custom(let custom) = payload { custom.categoryID } else { nil }
    }

    var isOpening: Bool {
        switch position {
        case .collapsed, .pullingUp: true
        default: false
        }
    }

    var isDismissing: Bool {
        switch position {
        case .cancelling, .closing: true
        default: false
        }
    }

    func progress(travel: CGFloat) -> CGFloat {
        switch position {
        case .collapsed, .cancelling, .closing: 0
        case .expanded: 1
        case .pullingUp(let distance): min(1, max(0, distance / travel))
        case .pullingDown(let distance): min(1, max(0, 1 - distance / travel))
        }
    }

    func expand() {
        withAnimation(Self.spring) { position = .expanded }
    }
}

/// A recognized pan cancels the button under the finger, even when the sheet moves with the touch.
struct TimerSheetPan: UIGestureRecognizerRepresentable {
    enum Direction: CGFloat {
        case up = -1
        case down = 1
    }

    let direction: Direction
    let canStart: (CGFloat) -> Bool
    let changed: (CGFloat) -> Void
    let ended: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(self)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.gesture = self
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let window = pan.view?.window
        let distance = direction.rawValue * pan.translation(in: window).y
        switch pan.state {
        case .began, .changed:
            changed(distance)
        case .ended:
            ended(distance + direction.rawValue * pan.velocity(in: window).y * 0.2)
        case .failed, .cancelled:
            ended(0)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var gesture: TimerSheetPan

        init(_ gesture: TimerSheetPan) {
            self.gesture = gesture
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            gesture.direction == .down && other === (other.view as? UIScrollView)?.panGestureRecognizer
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let window = pan.view?.window
            let delta = pan.translation(in: window)
            return delta.y * gesture.direction.rawValue > abs(delta.x)
                && gesture.canStart(pan.location(in: window).y - delta.y)
        }
    }
}

struct TimerSheetView<Editor: View>: View {
    @Environment(AppModel.self) private var model
    let sheet: TimerSheet
    let presentation: EntryEditorPresentation
    let target: CGRect?
    @ViewBuilder let editor: Editor

    var body: some View {
        let style = sheet.categoryID.flatMap { model.customCategory($0) }?.style ?? sheet.kind.style
        GeometryReader { proxy in
            let top = proxy.frame(in: .global).minY
            let bounds = CGRect(origin: .zero, size: proxy.size)
            let card = target?.offsetBy(dx: 0, dy: -top)
                ?? CGRect(x: 0, y: bounds.maxY, width: bounds.width, height: 0)
            TimerSheetMotion(progress: sheet.progress(travel: max(bounds.height / 2, card.minY)), card: card, sheet: bounds, style: presentation.zoomed == nil ? nil : style) {
                editor
                    .padding(.top, 6)
                    .background {
                        OutfitBackdrop(scene: .editor)
                            .environment(\.editorTint, style.tint)
                    }
                    .gesture(
                        TimerSheetPan(
                            direction: .down,
                            canStart: { y in sheet.position == .expanded && (y < top + 90 || sheet.atTop) },
                            changed: { sheet.position = .pullingDown($0) },
                            ended: { projectedDistance in
                                guard case .pullingDown = sheet.position else { return }
                                if projectedDistance > TimerSheet.releaseDistance {
                                    presentation.closeTimerSheet()
                                } else {
                                    sheet.expand()
                                }
                            }
                        )
                    )
            }
            .onAppear {
                if sheet.position == .collapsed { sheet.expand() }
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .accessibilityAction(.escape, presentation.closeTimerSheet)
    }
}

/// Keep the form at its final size. Only the visible bounds change, so fields never reflow under a moving finger.
private struct TimerSheetMotion<Editor: View>: View, Animatable {
    @Environment(\.layoutDirection) private var direction
    nonisolated var progress: CGFloat
    let card: CGRect
    let sheet: CGRect
    let style: KindStyle?
    @ViewBuilder var editor: Editor

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = min(1, max(0, progress))
        let width = card.width + (sheet.width - card.width) * p
        let height = card.height + (sheet.height - card.height) * p
        let radius = card.height / 2 + (36 - card.height / 2) * p
        let handoff: CGFloat = 0.07
        let aligned: CGFloat = style == nil ? 0 : 0.23
        let reveal = min(1, max(0, (p - aligned) / 0.28))
        let scale = width / sheet.width
        editor
            .frame(width: sheet.width, height: sheet.height)
            .opacity(reveal)
            .overlayPreferenceValue(TimerGlyphBounds.self) { anchor in
                if let style, let anchor, reveal < 1 {
                    GeometryReader { proxy in
                        let glyph = proxy[anchor]
                        let travel = min(1, max(0, (p - handoff) / (aligned - handoff)))
                        let inset = TimerBarArtwork.centerInset
                        let start = CGPoint(
                            x: (direction == .rightToLeft ? width - inset : inset) / scale,
                            y: (card.height / 2 + min(p, handoff) * card.minY) / scale
                        )
                        TimerBarArtwork(descriptor: style, baby: nil)
                            .scaleEffect((1 - travel) / scale + travel * glyph.width / TimerBarArtwork.diameter)
                            .position(
                                x: start.x + (glyph.midX - start.x) * travel,
                                y: start.y + (glyph.midY - start.y) * travel
                            )
                            .opacity(glyph.midY > 0 ? 1 - reveal : 0)
                            .accessibilityHidden(true)
                    }
                }
            }
            .scaleEffect(scale, anchor: .top)
            .frame(width: width, height: height, alignment: .top)
            .background(.regularMaterial)
            .clipShape(.rect(cornerRadius: radius))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .opacity(min(1, p / handoff))
            .position(x: card.midX + (sheet.midX - card.midX) * p, y: card.midY + (sheet.midY - card.midY) * p)
            .background(Color.black.opacity(0.24 * p).ignoresSafeArea())
    }
}

struct TimerGlyphBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}
