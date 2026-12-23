import SwiftUI
import WidgetKit

enum DesignLighting: String, CaseIterable {
    static let storageKey = "comparisonLighting"
    case system = "System"
    case day = "Day"
    case night = "Night"

    var title: String {
        switch self {
        case .system: "System"
        case .day: "Light"
        case .night: "Dark"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .day: .light
        case .night: .dark
        }
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}

/// An elliptical pool of color centered at a point of its container, with radii as fractions of the container.
struct Glow: View {
    let color: Color
    let center: UnitPoint
    let radius: CGSize

    init(_ color: Color, at center: UnitPoint, radius: CGSize) {
        self.color = color
        self.center = center
        self.radius = radius
    }

    var body: some View {
        GeometryReader { geometry in
            EllipticalGradient(colors: [color, color.opacity(0)], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                .frame(width: geometry.size.width * radius.width * 2, height: geometry.size.height * radius.height * 2)
                .position(x: geometry.size.width * center.x, y: geometry.size.height * center.y)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Surfaces

struct CompactQuickAction<Icon: View>: View {
    let tint: Color
    let isRunning: Bool
    let title: Text
    @ViewBuilder let icon: Icon

    var body: some View {
        VStack(spacing: 6) {
            icon
                .shadow(color: Color(rgb: 0x17384D).opacity(0.13), radius: 1, y: 2)
                .frame(width: 60, height: 60)
                .background {
                    // Keep the Menu label's glass confined to the icon.
                    Color.clear
                        .glassEffect(
                            isRunning ? .regular.tint(tint.opacity(0.3)) : .regular,
                            in: .rect(cornerRadius: 23, style: .continuous)
                        )
                }
            title
                .font(isRunning ? .caption.monospacedDigit() : .caption.weight(.semibold))
                .foregroundStyle(isRunning ? tint : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 82)
    }
}

extension View {
    func outfitEnvironment() -> some View {
        modifier(OutfitEnvironment())
    }
}

private struct OutfitEnvironment: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage(DesignLighting.storageKey) private var lighting = DesignLighting.system
    @AppStorage(OutfitCloset.storageKey) private var closet = OutfitCloset()

    func body(content: Content) -> some View {
        let look = closet.look(for: model.currentBaby?.id, reduceTransparency: reduceTransparency)
        content
            .modifier(OutfitMotionClock(surface: look.surface, enabled: closet.preferences.animateOutfits))
            .environment(\.outfitLook, look)
            .preferredColorScheme(lighting.scheme)
            .tint(look.brand)
            .task(id: closet) {
                if closet.share() { WidgetCenter.shared.reloadAllTimelines() }
            }
    }
}
