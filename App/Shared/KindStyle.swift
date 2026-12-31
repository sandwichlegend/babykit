import BabylogCore
import SwiftUI
import UIKit

/// How a kind of Entry looks everywhere babylog shows it: the app, its widgets, and its Live Activities.
struct KindStyle: Sendable {
    let title: LocalizedStringResource
    /// For a widget button too narrow for the title.
    let shortTitle: LocalizedStringResource
    let symbol: String
    /// Custom template vector glyph name in `KindIcons.xcassets`, when available.
    let iconAsset: String?
    let tint: Color

    init(
        title: LocalizedStringResource,
        shortTitle: LocalizedStringResource? = nil,
        symbol: String,
        iconAsset: String? = nil,
        tint: Color
    ) {
        self.title = title
        self.shortTitle = shortTitle ?? title
        self.symbol = symbol
        self.iconAsset = iconAsset
        self.tint = tint
    }
}

/// Visual style of bundled LunIcons assets across the app and its widgets. Kept per device.
enum IconStyle: String, CaseIterable, Identifiable, Sendable {
    case solid
    case outline

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .solid: "Solid"
        case .outline: "Outline"
        }
    }

    /// Resolves a base icon asset name (`glyph-*` or `ui-*`) to the active style variant.
    func assetName(for base: String) -> String {
        guard base != "glyph-inhaler" else { return base }
        switch self {
        case .solid: return base
        case .outline: return "\(base)-outline"
        }
    }

    func symbolName(for symbol: String) -> String {
        let unfilled = String(symbol.dropLast(".fill".count))
        let outline = symbol.hasSuffix(".fill") && UIImage(systemName: unfilled) != nil ? unfilled : symbol
        switch self {
        case .solid: return UIImage(systemName: "\(outline).fill") != nil ? "\(outline).fill" : outline
        case .outline: return outline
        }
    }

    static func current(in defaults: UserDefaults = AppGroup.defaults) -> IconStyle {
        defaults.string(forKey: AppGroup.iconStyleKey).flatMap(IconStyle.init(rawValue:)) ?? .solid
    }
}

extension EnvironmentValues {
    @Entry var iconStyle: IconStyle = .solid
}

/// Renders an Entry kind's custom flat template glyph (falling back to its SF Symbol),
/// optionally centered inside a fixed-size alignment slot (`badge: true`).
struct KindIcon: View {
    @Environment(\.iconStyle) private var iconStyle
    let asset: String?
    let symbol: String
    var tint: Color? = nil
    var size: CGFloat = 32
    var badge: Bool = false

    private var glyphSize: CGFloat {
        badge ? round(size * 0.8) : size
    }

    var body: some View {
        if badge {
            tintedGlyph
                .frame(width: size, height: size)
        } else {
            tintedGlyph
        }
    }

    @ViewBuilder
    private var tintedGlyph: some View {
        if let tint {
            glyph.foregroundStyle(tint)
        } else {
            glyph
        }
    }

    @ViewBuilder
    private var glyph: some View {
        if let asset {
            Image(iconStyle.assetName(for: asset))
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: glyphSize, height: glyphSize)
        } else {
            Image(systemName: iconStyle.symbolName(for: symbol))
                .resizable()
                .scaledToFit()
                .frame(width: glyphSize, height: glyphSize)
        }
    }
}

/// Renders a bundled LunIcons template SVG at an explicit point size.
struct AppIcon: View {
    @Environment(\.iconStyle) private var iconStyle
    let name: String
    var size: CGFloat = 24

    init(_ name: String, size: CGFloat = 24) {
        self.name = name
        self.size = size
    }

    var body: some View {
        Image(iconStyle.assetName(for: name))
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
    }
}

extension EntryKind {
    var style: KindStyle {
        switch self {
        case .diaper: KindStyle(title: "Diaper change", shortTitle: "Diaper", symbol: "drop.fill", iconAsset: "glyph-diaper", tint: .teal)
        case .breastfeed: KindStyle(title: "Breastfeed", symbol: "heart.fill", iconAsset: "glyph-breastfeed", tint: .pink)
        case .bottle: KindStyle(title: "Bottle feed", shortTitle: "Bottle", symbol: "waterbottle.fill", iconAsset: "glyph-bottle", tint: .orange)
        case .pumping: KindStyle(title: "Pumping", shortTitle: "Pumping", symbol: "humidity.fill", iconAsset: "glyph-pumping", tint: .purple)
        case .sleep: KindStyle(title: "Sleep", symbol: "moon.zzz.fill", iconAsset: "glyph-sleep", tint: .indigo)
        case .measurement: KindStyle(title: "Measurement", symbol: "ruler.fill", iconAsset: "glyph-measurement", tint: .green)
        case .custom: KindStyle(title: "Custom", symbol: "star.fill", iconAsset: "glyph-custom", tint: .brown)
        case .dose: KindStyle(title: "Dose", symbol: "pills.fill", iconAsset: "glyph-medicine", tint: .red)
        case .note: KindStyle(title: "Note", symbol: "note.text", iconAsset: "glyph-note", tint: .yellow)
        }
    }
}

enum CategoryColor: String, CaseIterable {
    case brown, red, orange, pink, purple, indigo, blue, cyan, teal, mint, green, gray

    var tint: Color {
        switch self {
        case .brown: .brown
        case .red: .red
        case .orange: .orange
        case .pink: .pink
        case .purple: .purple
        case .indigo: .indigo
        case .blue: .blue
        case .cyan: .cyan
        case .teal: .teal
        case .mint: .mint
        case .green: .green
        case .gray: .gray
        }
    }

    var label: LocalizedStringResource {
        switch self {
        case .brown: "Brown"
        case .red: "Red"
        case .orange: "Orange"
        case .pink: "Pink"
        case .purple: "Purple"
        case .indigo: "Indigo"
        case .blue: "Blue"
        case .cyan: "Cyan"
        case .teal: "Teal"
        case .mint: "Mint"
        case .green: "Green"
        case .gray: "Gray"
        }
    }
}

extension KindStyle {
    static func custom(_ name: String, mode: CustomCategoryMode, iconSymbol: String?, colorName: String?) -> KindStyle {
        let fallback = EntryKind.custom.style
        return KindStyle(
            title: "\(name)",
            symbol: iconSymbol ?? (mode == .timed ? "timer" : fallback.symbol),
            iconAsset: iconSymbol == nil ? fallback.iconAsset : nil,
            tint: colorName.flatMap(CategoryColor.init(rawValue:))?.tint ?? fallback.tint
        )
    }
}

extension CustomCategory {
    var style: KindStyle {
        .custom(name, mode: mode, iconSymbol: iconSymbol, colorName: colorName)
    }

    /// The decimal places a Custom number keeps, in its row and in the editor.
    static let fractionDigits = 6

    func formatted(_ value: Double) -> String {
        let number = value.formatted(.number.precision(.fractionLength(0...Self.fractionDigits)))
        guard let unit else { return number }
        return "\(number) \(unit)"
    }
}

extension KindStyle {
    static func dose(_ name: String, symbol: String?, unit: MedicationUnit) -> KindStyle {
        let dose = EntryKind.dose.style
        return KindStyle(title: "\(name)", symbol: symbol ?? dose.symbol, iconAsset: symbol == nil ? unit.iconAsset : nil, tint: dose.tint)
    }
}

extension Medication {
    var style: KindStyle { .dose(name, symbol: symbol, unit: unit) }
}

extension MedicationUnit {
    var iconAsset: String {
        switch self {
        case .drops: "glyph-dropper"
        case .milliliters: "glyph-syringe"
        case .tablets: "glyph-pill"
        case .puffs: "glyph-inhaler"
        case .milligrams, .sachets, .sprays, .units, .other: "glyph-medicine"
        }
    }

    var label: String { name(plural: true) }

    func name(for amount: Double) -> String { name(plural: amount != 1) }

    private func name(plural: Bool) -> String {
        switch self {
        case .milliliters: String(localized: "mL")
        case .milligrams: String(localized: "mg")
        case .drops: plural ? String(localized: "drops") : String(localized: "drop")
        case .tablets: plural ? String(localized: "tablets") : String(localized: "tablet")
        case .sachets: plural ? String(localized: "sachets") : String(localized: "sachet")
        case .puffs: plural ? String(localized: "puffs") : String(localized: "puff")
        case .sprays: plural ? String(localized: "sprays") : String(localized: "spray")
        case .units: plural ? String(localized: "units") : String(localized: "unit")
        case .other(let name): name
        }
    }

    func formatted(_ amount: Double, fractionDigits: Int = 2) -> String {
        let number = amount.formatted(.number.precision(.fractionLength(0...fractionDigits)))
        let name = name(for: amount)
        return name.isEmpty ? number : "\(number) \(name)"
    }
}

/// A Side choice babylog can name, so one view shows a Breastfeed's Sides and a Pumping session's alike.
protocol TitledSideChoice: SideChoice {
    var title: LocalizedStringResource { get }
    var initial: LocalizedStringResource { get }
}

extension Breast: TitledSideChoice {
    var title: LocalizedStringResource { PumpingBreast(self).title }
    var initial: LocalizedStringResource { PumpingBreast(self).initial }
}

extension PumpingBreast: TitledSideChoice {
    var title: LocalizedStringResource {
        switch self {
        case .left: "Left"
        case .right: "Right"
        case .both: "Both"
        }
    }

    var initial: LocalizedStringResource {
        switch self {
        case .left: "L"
        case .right: "R"
        case .both: "Both"
        }
    }
}

extension DiaperContents {
    var title: LocalizedStringResource {
        switch self {
        case .wet: "Wet"
        case .dirty: "Dirty"
        case .both: "Mixed"
        }
    }

    var summary: LocalizedStringResource {
        switch self {
        case .wet: "Wet"
        case .dirty: "Dirty"
        case .both: "Mixed"
        }
    }

    var tints: [Color] {
        switch self {
        case .wet: [.blue]
        case .dirty: [.brown]
        case .both: [.blue, .brown]
        }
    }
}

extension BottleContents {
    var title: LocalizedStringResource {
        switch self {
        case .breastMilk: "Breast milk"
        case .formula: "Formula"
        case .mixed: "Mixed"
        }
    }
}

extension SleepPeriod {
    var title: LocalizedStringResource {
        switch self {
        case .nap: "Nap"
        case .night: "Night sleep"
        }
    }
}

extension SleepLocation {
    var title: LocalizedStringResource {
        switch self {
        case .crib: "Crib"
        case .contact: "Contact"
        case .stroller: "Stroller"
        }
    }
}

extension TimeInterval {
    var minutesText: String {
        Duration.seconds(self).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

/// Minutes per breast, as "L 10m · R 5m". A Moment has no minutes, so it names its Sides in order, as "Left · Right".
func sidesSummary<Choice: TitledSideChoice>(_ timing: SideTiming<Choice>) -> Text {
    let parts: [Text]
    switch timing {
    case .moment(_, let sides):
        parts = sides.map { Text($0.title) }
    case .timed(let timer):
        var breasts: [Choice] = []
        for side in timer.sides where !breasts.contains(side.breast) {
            breasts.append(side.breast)
        }
        let now = timer.endedAt ?? .now
        parts = breasts.map { breast in
            Text("\(Text(breast.initial)) \(timer.elapsed(on: breast, at: now).minutesText)")
        }
    }
    return parts.dropFirst().reduce(parts.first ?? Text("")) { Text("\($0) · \($1)") }
}

extension KindStyle {
    var watchTitle: LocalizedStringResource {
        shortTitle
    }
}

struct WatchTimerIcon: View {
    let style: KindStyle

    var body: some View {
        KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: .white, size: 18)
            .accessibilityHidden(true)
    }
}

/// Diaper contents drawn from parts: a drop for Wet, a swirl for Dirty, both for Mixed.
struct DiaperGlyph: View {
    enum State {
        case wet, dirty, mixed
        init(_ contents: DiaperContents) {
            switch contents {
            case .wet: self = .wet
            case .dirty: self = .dirty
            case .both: self = .mixed
            }
        }
    }

    let state: State
    /// Draws every part in one color, for a selected tile.
    var monochrome: Color?

    private var wet: Color { monochrome ?? DiaperContents.wet.tints[0] }
    private var dirty: Color { monochrome ?? DiaperContents.dirty.tints[0] }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            ZStack {
                switch state {
                case .wet:
                    Image(systemName: "drop.fill").resizable().scaledToFit()
                        .foregroundStyle(wet)
                        .frame(width: size * 0.7, height: size * 0.9)
                case .dirty:
                    Swirl().fill(dirty).frame(width: size * 0.95, height: size * 0.85)
                case .mixed:
                    Swirl().fill(dirty)
                        .frame(width: size * 0.8, height: size * 0.72)
                        .offset(x: -size * 0.1, y: size * 0.12)
                    Image(systemName: "drop.fill").resizable().scaledToFit()
                        .foregroundStyle(wet)
                        .frame(width: size * 0.36, height: size * 0.48)
                        .padding(size * 0.035)
                        .background(Image(systemName: "drop.fill").resizable().scaledToFit().foregroundStyle(.background))
                        .offset(x: size * 0.3, y: -size * 0.22)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityHidden(true)
    }

    /// Three stacked, narrowing rounded tiers with a curl on top.
    private struct Swirl: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            let w = rect.width, h = rect.height
            let tiers: [(width: CGFloat, top: CGFloat, height: CGFloat)] = [
                (1.0, 0.62, 0.38), (0.76, 0.36, 0.32), (0.5, 0.14, 0.28),
            ]
            for tier in tiers {
                let tierRect = CGRect(
                    x: rect.minX + (w - w * tier.width) / 2, y: rect.minY + h * tier.top,
                    width: w * tier.width, height: h * tier.height
                )
                path.addRoundedRect(in: tierRect, cornerSize: CGSize(width: tierRect.height / 2, height: tierRect.height / 2))
            }
            path.move(to: CGPoint(x: rect.minX + w * 0.42, y: rect.minY + h * 0.2))
            path.addQuadCurve(to: CGPoint(x: rect.minX + w * 0.6, y: rect.minY), control: CGPoint(x: rect.minX + w * 0.4, y: rect.minY + h * 0.02))
            path.addQuadCurve(to: CGPoint(x: rect.minX + w * 0.62, y: rect.minY + h * 0.2), control: CGPoint(x: rect.minX + w * 0.66, y: rect.minY + h * 0.1))
            path.closeSubpath()
            return path
        }
    }
}
