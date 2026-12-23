import SwiftUI
import UIKit

enum LogListStyle: String, CaseIterable, Identifiable, Sendable {
    case comfortable
    case compact

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .comfortable: "Comfortable"
        case .compact: "Compact"
        }
    }

    var rowInsets: EdgeInsets {
        switch self {
        case .comfortable: EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
        case .compact: EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14)
        }
    }

    var iconSize: CGFloat {
        switch self {
        case .comfortable: 36
        case .compact: 26
        }
    }

    var iconSpacing: CGFloat {
        switch self {
        case .comfortable: 12
        case .compact: 10
        }
    }

    /// Where a row's title starts, so dividers and indented rows line up with it.
    var titleInset: CGFloat {
        rowInsets.leading + iconSize + iconSpacing
    }
}

struct HomeCardDivider: View {
    @Environment(\.displayScale) private var displayScale
    var emphasized: Bool = false

    // Whole device pixels: a fractional height (0.5pt is 1.5px at 3x) shifts every row below it by half a pixel,
    // so successive dividers round to alternating thicknesses.
    var body: some View {
        Rectangle()
            .fill(Color(.separator).opacity(emphasized ? 0.65 : 0.4))
            .frame(height: (emphasized ? 4 : 2) / displayScale)
    }
}

struct HomeCardModifier: ViewModifier {
    static let radius: CGFloat = 26

    @Environment(\.outfitLook) private var look
    @Environment(\.colorScheme) private var colorScheme

    private var shadowOpacity: Double {
        if look.isStandard {
            colorScheme == .dark ? 0 : 0.06
        } else {
            colorScheme == .dark ? 0.12 : 0.09
        }
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        content
            .clipShape(shape)
            .background {
                OutfitPanel(cornerRadius: Self.radius)
                    .compositingGroup()
                    .shadow(color: .black.opacity(shadowOpacity), radius: 4, y: 2)
                    .shadow(color: .black.opacity(shadowOpacity / 2), radius: 1, y: 0.5)
            }
    }
}

struct QuickActionPadModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.outfitLook) private var look
    let tint: Color
    let isRunning: Bool
    let isPressed: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if look.usesCompactActions(at: dynamicTypeSize) {
            pressable(content)
        } else {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            pressable(
                content
                    .glassEffect(isRunning ? .regular.tint(tint.opacity(0.24)) : .regular, in: shape)
                    .overlay {
                        if isRunning { shape.strokeBorder(tint.opacity(0.65), lineWidth: 1) }
                    }
            )
        }
    }

    private func pressable(_ content: some View) -> some View {
        content
            .scaleEffect(isPressed ? 0.968 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.76), value: isPressed)
    }
}

extension View {
    func homeCard() -> some View {
        modifier(HomeCardModifier())
    }

    func quickActionPad(
        tint: Color,
        isRunning: Bool = false,
        isPressed: Bool = false
    ) -> some View {
        modifier(
            QuickActionPadModifier(tint: tint, isRunning: isRunning, isPressed: isPressed)
        )
    }
}

/// Subtle native-feeling press response for custom buttons that can't use stock `.bordered`.
struct TactileButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.965
    var pressedOpacity: Double = 0.82

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .opacity(configuration.isPressed ? pressedOpacity : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

@MainActor
@Observable
final class SwipeCoordinator<ID: Hashable> {
    var openRowID: ID?
}

/// Uses UIKit's pan gesture because SwiftUI's `DragGesture` can't decline a vertical start without stealing the List's scroll.
struct SwipeToDeleteRow<ID: Hashable, Content: View>: View {
    @Environment(\.iconStyle) private var iconStyle

    let id: ID
    let coordinator: SwipeCoordinator<ID>
    let accessibilityID: String
    let onTap: () -> Void
    /// `nil` when the current Member may not delete this row's Entry: the row then only opens.
    let onDelete: (() -> Void)?
    @ViewBuilder var content: Content

    @State private var offsetX: CGFloat = 0
    @State private var dragStartOffset: CGFloat = 0
    @State private var rowWidth: CGFloat = 0
    @State private var crossedFullSwipe = false

    private let revealWidth: CGFloat = 86
    private var isOpen: Bool { coordinator.openRowID == id }
    private var effectiveWidth: CGFloat { max(rowWidth, revealWidth) }
    private var fullSwipeThreshold: CGFloat { max(175, effectiveWidth * 0.56) }

    var body: some View {
        let trayVisible = offsetX < -0.5 && rowWidth > 0
        Button {
            if coordinator.openRowID != nil {
                coordinator.openRowID = nil
                close()
            } else {
                onTap()
            }
        } label: {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(SwipeRowPressStyle())
        .accessibilityIdentifier(accessibilityID)
        .modifier(DeleteAction(delete: onDelete))
        .offset(x: offsetX)
        .overlay(alignment: .leading) {
            if onDelete != nil {
                deleteTray
                    .offset(x: effectiveWidth + offsetX)
                    .opacity(trayVisible ? 1 : 0)
                    .onTapGesture { triggerDelete() }
                    .allowsHitTesting(offsetX < -10)
                    .modifier(DeleteTrayAccessibility(isExposed: trayVisible, delete: triggerDelete))
            }
        }
        .clipped()
        .gesture(
            HorizontalSwipePanGesture(
                isEnabled: onDelete != nil,
                isOpen: isOpen,
                onBegan: {
                    if coordinator.openRowID != nil && coordinator.openRowID != id {
                        coordinator.openRowID = nil
                    }
                    dragStartOffset = offsetX
                    crossedFullSwipe = (-offsetX) >= fullSwipeThreshold
                },
                onChanged: { translationX in
                    let clamped = min(0, max(-effectiveWidth, dragStartOffset + translationX))
                    offsetX = clamped
                    let pastThreshold = (-clamped) >= fullSwipeThreshold
                    if pastThreshold != crossedFullSwipe {
                        crossedFullSwipe = pastThreshold
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                },
                onEnded: { velocityX in
                    let current = -offsetX
                    if current >= fullSwipeThreshold || (current >= revealWidth * 0.9 && velocityX < -1400) {
                        triggerDelete()
                    } else if current >= revealWidth * 0.45 || (velocityX < -450 && current > 16) {
                        open()
                    } else {
                        close()
                    }
                }
            )
        )
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            if width > 0 { rowWidth = width }
        }
        .onChange(of: coordinator.openRowID) { _, newValue in
            if newValue != id && offsetX != 0 {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                    offsetX = 0
                }
            }
        }
        .onDisappear {
            if coordinator.openRowID == id {
                coordinator.openRowID = nil
            }
        }
    }

    // A plain view, not a Button: a Button in the overlay stays in the accessibility tree even when hidden,
    // so `app.buttons["Delete"]` would match every closed row.
    private var deleteTray: some View {
        HStack(spacing: 0) {
            VStack(spacing: 2) {
                Image(iconStyle.assetName(for: "ui-trash"))
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                Text("Delete")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(width: revealWidth)
            Spacer(minLength: 0)
        }
        .frame(width: effectiveWidth)
        .frame(maxHeight: .infinity)
        .background(Color.red)
        .contentShape(.rect)
    }

    private func open() {
        coordinator.openRowID = id
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            offsetX = -revealWidth
        }
    }

    private func close() {
        if coordinator.openRowID == id { coordinator.openRowID = nil }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            offsetX = 0
        }
    }

    private func triggerDelete() {
        if coordinator.openRowID == id { coordinator.openRowID = nil }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.9)) {
            offsetX = -effectiveWidth
        }
        onDelete?()
    }
}

private struct DeleteAction: ViewModifier {
    let delete: (() -> Void)?

    func body(content: Content) -> some View {
        if let delete {
            content.accessibilityAction(named: "Delete", delete)
        } else {
            content
        }
    }
}

private struct DeleteTrayAccessibility: ViewModifier {
    let isExposed: Bool
    let delete: () -> Void

    func body(content: Content) -> some View {
        if isExposed {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Delete")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { delete() }
        } else {
            content.accessibilityHidden(true)
        }
    }
}

private struct SwipeRowPressStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                if configuration.isPressed {
                    Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05)
                }
            }
    }
}

struct HorizontalSwipePanGesture: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let isOpen: Bool
    let onBegan: () -> Void
    let onChanged: (CGFloat) -> Void
    let onEnded: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(isOpen: isOpen)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.maximumNumberOfTouches = 1
        recognizer.isEnabled = isEnabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
        context.coordinator.isOpen = isOpen
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began:
            onBegan()
        case .changed:
            onChanged(recognizer.translation(in: recognizer.view).x)
        case .ended, .cancelled, .failed:
            onEnded(recognizer.velocity(in: recognizer.view).x)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isOpen: Bool

        init(isOpen: Bool) {
            self.isOpen = isOpen
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            return allowsHorizontalStart(velocity: pan.velocity(in: pan.view))
        }

        private func allowsHorizontalStart(velocity: CGPoint) -> Bool {
            abs(velocity.x) > abs(velocity.y) * 1.25 && (isOpen || velocity.x < 0)
        }
    }
}
