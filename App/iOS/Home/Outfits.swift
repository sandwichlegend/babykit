import BabylogCore
import SwiftUI

extension OutfitCloset {
    func look(for baby: BabyID?, reduceTransparency: Bool) -> OutfitLook {
        let surface: OutfitLook.Surface
        switch preferences.style {
        case .standard:
            surface = .standard
        case .outfits:
            let child = self[baby]
            let material = reduceTransparency ? .opaque : preferences.material
            surface = .outfit(child.outfit, placement: child.placement, material: material, tint: preferences.tint)
        }
        return OutfitLook(
            surface: surface,
            quickActions: preferences.quickActions,
            entryColorGlow: preferences.entryColorGlow
        )
    }
}

struct OutfitLook: Equatable {
    enum Surface: Equatable {
        case standard
        case outfit(Outfit, placement: OutfitPlacement, material: OutfitMaterial, tint: OutfitTint)
    }

    var surface: Surface = .outfit(.duck, placement: .gradientPrint, material: .system, tint: .matchOutfit)
    var quickActions = QuickActionLayout.tiles
    var entryColorGlow: Bool?

    var isStandard: Bool { surface == .standard }

    var showsEntryGlow: Bool { entryColorGlow ?? !isStandard }

    var summaryTitle: String {
        switch surface {
        case .standard: AppearanceStyle.standard.title
        case .outfit(let outfit, _, _, _): outfit.title
        }
    }

    var activeOutfit: Outfit? {
        guard case .outfit(let outfit, _, _, _) = surface else { return nil }
        return outfit
    }

    func usesCompactActions(at size: DynamicTypeSize) -> Bool {
        size < .xxxLarge && quickActions == .compact
    }

    /// Links, the tab bar, and switches.
    var brand: Color {
        switch surface {
        case .standard: Color(day: 0x298DE1, night: 0x3FAED7)
        case .outfit(let outfit, _, _, let tint): tint == .ocean ? OutfitTint.oceanDye : outfit.colors.dye
        }
    }

    var cardFill: Color {
        switch surface {
        case .standard: Color(.secondarySystemGroupedBackground)
        case .outfit(let outfit, _, _, _): outfit.colors.paper
        }
    }

    var groundFill: Color {
        switch surface {
        case .standard: Color(.systemGroupedBackground)
        case .outfit(let outfit, _, _, _): outfit.colors.paper
        }
    }
}

extension EnvironmentValues {
    @Entry var outfitLook = OutfitLook()
}

// MARK: - Backdrop

/// The page an outfit is worn behind. Each fades the print differently, so it never sits under a chart's lines.
enum OutfitScene {
    case home, data, growth, settings, editor
}

/// One piece of fabric cut across the split's panes: the window's width, and the window edge this pane touches. Both
/// panes take the same scene, or the print and cloth would fade differently on each side of the seam.
struct OutfitCanvas: Equatable {
    let width: CGFloat
    let edge: HorizontalEdge
    let scene: OutfitScene
}

extension EnvironmentValues {
    @Entry var outfitCanvas: OutfitCanvas? = nil
}

/// The outfit's dyed wash with its print laid over it, fixed to the screen while the page scrolls.
struct OutfitBackdrop: View {
    @Environment(\.outfitLook) private var look
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.editorTint) private var tint
    @Environment(\.outfitCanvas) private var canvas
    private let requestedScene: OutfitScene
    private let covers: [Anchor<CGRect>]?

    init(scene: OutfitScene, covers: [Anchor<CGRect>]? = nil) {
        self.covers = covers
        requestedScene = scene
    }

    private var scene: OutfitScene { canvas?.scene ?? requestedScene }

    var body: some View {
        art
            .modifier(CanvasSlice(canvas: canvas))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var art: some View {
        ZStack {
            switch look.surface {
            case .standard:
                Color(.systemGroupedBackground)
                entryGlow
            case .outfit(let outfit, let placement, _, _):
                outfit.colors.base
                dyedWash(outfit.colors, placement: placement)
                entryGlow
                if placement == .fullPrint {
                    ClothLayer(fabric: outfit.fabric, scene: scene)
                }
                if placement != .gradientColor {
                    OutfitPrint(outfit: outfit, placement: placement, scene: scene, compact: look.quickActions == .compact, covers: covers)
                }
            }
        }
    }

    @ViewBuilder
    private var entryGlow: some View {
        if scene == .editor, look.showsEntryGlow {
            Glow(tint.opacity(colorScheme == .dark ? 0.4 : 0.35), at: UnitPoint(x: 0.18, y: 0.02), radius: CGSize(width: 0.84, height: 0.54))
        }
    }

    @ViewBuilder
    private func dyedWash(_ colors: OutfitColors, placement: OutfitPlacement) -> some View {
        switch placement {
        case .gradientPrint:
            LinearGradient(
                stops: [.init(color: colors.sky, location: 0), .init(color: colors.ground, location: 0.32), .init(color: colors.base, location: 0.62)],
                startPoint: UnitPoint(x: 0.34, y: 0), endPoint: UnitPoint(x: 0.66, y: 1)
            )
            Glow(colors.sun, at: UnitPoint(x: 0.95, y: 0.04), radius: CGSize(width: 0.84, height: 0.42))
        case .gradientColor, .fullPrint:
            LinearGradient(
                stops: [.init(color: colors.sky, location: 0), .init(color: colors.ground, location: 0.65), .init(color: colors.base, location: 1)],
                startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1)
            )
            Glow(colors.sun, at: UnitPoint(x: 1, y: 0.06), radius: CGSize(width: 0.95, height: 0.51))
        }
    }
}

/// Lays the art out across the whole canvas and shows this pane's part. Pinning it to the pane's window edge keeps
/// the seam lined up without measuring offsets, even while the panes resize.
private struct CanvasSlice: ViewModifier {
    let canvas: OutfitCanvas?

    func body(content: Content) -> some View {
        if let canvas {
            content
                .frame(width: canvas.width)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: canvas.edge == .leading ? .leading : .trailing)
                .clipped()
        } else {
            content
        }
    }
}

/// The outfit's fabric over the dyed wash and under the print, softening down the page on its own fade.
private struct ClothLayer: View {
    @Environment(\.colorScheme) private var colorScheme
    let fabric: OutfitFabric
    let scene: OutfitScene

    var body: some View {
        let night = colorScheme == .dark
        Image(decorative: fabric.texture)
            .resizable(resizingMode: .tile)
            .opacity(fabric.isPlush ? (night ? 0.22 : 0.45) : (night ? 0.17 : 0.39))
            .mask {
                LinearGradient(stops: fade.map { .init(color: .black.opacity($0.1), location: $0.0) }, startPoint: .top, endPoint: .bottom)
            }
    }

    /// Like the print, gone before Growth's chart.
    private var fade: [(CGFloat, Double)] {
        scene == .growth ? [(0, 0.67), (0.11, 0.82), (0.19, 0)] : [(0, 0.67), (0.24, 1), (0.6, 0.67), (0.9, 0.4)]
    }
}

/// The header's crown of motifs and the repeating print, faded down the page.
private struct OutfitPrint: View {
    @Environment(AppModel.self) private var model: AppModel?
    @Environment(\.windowLayout) private var window
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.outfitStage) private var stage
    @Environment(\.outfitCanvas) private var canvas
    @Environment(TimerBarLayout.self) private var timerBar: TimerBarLayout?
    @State private var id = UUID()
    let outfit: Outfit
    let placement: OutfitPlacement
    let scene: OutfitScene
    let compact: Bool
    let covers: [Anchor<CGRect>]?

    private func covered(in geometry: GeometryProxy) -> [CGRect] {
        let bounds = CGRect(origin: .zero, size: geometry.size)
        guard let covers else { return [bounds] }
        var frames = covers.map { geometry[$0] }
        if scene != .settings, scene != .editor, let timerBar {
            let timerHeight = timerBar.expandedHeight > 0 ? timerBar.expandedHeight + TimerBarLayout.gap : timerBar.reservedHeight
            let bottom = (timerBar.tabBarClearance ?? 0) + timerHeight
            if bottom > 0 { frames.append(bounds.divided(atDistance: bottom, from: .maxYEdge).slice) }
        }
        if let rail = window.sideRail {
            frames.append(bounds.divided(atDistance: rail.width, from: rail.edge == .leading ? .minXEdge : .maxXEdge).slice)
        }
        return frames
    }

    var body: some View {
        GeometryReader { geometry in
            let layout = OutfitPrintLayout(
                size: geometry.size, outfit: outfit, placement: placement, scene: scene,
                babyCount: model?.babies.count ?? 1, window: window,
                covered: covered(in: geometry), sharedCanvas: canvas != nil
            )
            let playback = stage?.playback.flatMap { $0.screens.contains(id) ? $0 : nil }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: playback == nil)) { tick in
                Canvas { context, _ in
                    render(layout, playback: playback, at: tick.date, in: context)
                }
                .mask(alignment: .top) {
                    LinearGradient(stops: fade.map { .init(color: .black.opacity($0.1), location: $0.0) }, startPoint: .top, endPoint: .bottom)
                        .frame(height: layout.fadeHeight)
                    if let playback, playback.targets.contains(where: { !$0.isHeader }) {
                        Canvas { context, _ in
                            context.clip(to: Path { $0.addRects(layout.covered) }, options: .inverse)
                            for (index, target) in playback.targets.enumerated() where !target.isHeader {
                                let progress = playback.motion.progress(at: tick.date, index: index)
                                let center = CGPoint(x: target.body.midX, y: target.body.midY)
                                let strength = 0.8 * min(1, progress * 6, (1 - progress) * 6)
                                context.fill(
                                    Path(target.body.insetBy(dx: -48, dy: -48)),
                                    with: .radialGradient(Gradient(colors: [.black.opacity(strength), .clear]), center: center, startRadius: 22, endRadius: 54)
                                )
                            }
                        }
                    }
                }
            }
            .onAppear { stage?.show(id, layout: layout) }
            .onChange(of: layout) { stage?.update(id, layout: layout) }
            .onDisappear { stage?.hide(id) }
            .opacity(colorScheme == .dark ? 0.59 : printStrength)
            .clipped()
        }
        .opacity(scene == .editor ? 0.46 : scene == .home && compact ? 0.77 : 1)
    }

    private func render(_ layout: OutfitPrintLayout, playback: OutfitStage.Playback?, at date: Date, in context: GraphicsContext) {
        let header = Image(decorative: "outfit-\(outfit.rawValue)-header")
        let tile = Image(decorative: "outfit-\(outfit.rawValue)-tile")
        var print = context
        if let playback {
            print.clip(to: Path { $0.addRects(playback.targets.map(\.body)) }, options: .inverse)
        }
        for half in layout.headers {
            var slice = print
            slice.clip(to: Path(half.clip))
            slice.draw(header, in: half.frame)
        }
        let tileTop = layout.tileTop
        if tileTop < layout.size.height {
            let origin = CGPoint(x: 0, y: tileTop)
            let rect = CGRect(origin: origin, size: CGSize(width: layout.size.width, height: layout.size.height - tileTop))
            print.fill(Path(rect), with: .tiledImage(tile, origin: origin))
        }
        guard let playback else { return }
        var animation = context
        animation.clip(to: Path { $0.addRects(layout.covered) }, options: .inverse)
        for (index, target) in playback.targets.enumerated() {
            OutfitEffects(
                effect: playback.motion.effect, progress: playback.motion.progress(at: date, index: index),
                facingRight: target.facingRight, body: target.body, art: context.resolve(target.isHeader ? header : tile),
                frame: target.frame, avatarBand: target.avatarBand
            ).draw(in: animation)
        }
    }

    private var printStrength: Double { placement == .gradientPrint ? 1 : 0.86 }

    /// The print's strength down the screen, after the design study: full behind the header, then out of the way of
    /// the cards, and gone before Growth's chart.
    private var fade: [(CGFloat, Double)] {
        if scene == .growth { return [(0.11, 1), (0.19, 0)] }
        if placement == .gradientPrint { return [(0.12, 1), (0.16, 0.07), (0.22, 0)] }
        switch scene {
        case .home where compact:
            return [(0.11, 1), (0.16, 0.13), (0.23, 0.53), (0.29, 0.07), (0.31, 0.13), (0.34, 0.53), (0.4, 0.13), (0.47, 0.07), (0.54, 0.4)]
        case .home:
            return [(0.12, 1), (0.16, 0.2), (0.18, 0.2), (0.24, 0.67), (0.5, 0.53), (0.55, 0.13), (0.58, 0.13), (0.64, 0.33), (0.99, 0.13)]
        case .data, .settings:
            return [(0.11, 1), (0.16, 0.13), (0.25, 0.27), (0.9, 0.2)]
        case .growth, .editor:
            return [(0, 1), (0.23, 1), (0.56, 0.67), (0.92, 0.6)]
        }
    }
}

// MARK: - Surfaces

struct OutfitPanel: View {
    @Environment(\.outfitLook) private var look
    var cornerRadius: CGFloat = 0
    var rimmed = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            switch look.surface {
            case .standard:
                shape.fill(Color(.secondarySystemGroupedBackground))
            case .outfit(let outfit, _, let material, _):
                switch material {
                case .opaque:
                    shape.fill(outfit.colors.paper)
                case .system, .frosted:
                    shape.fill(.ultraThinMaterial)
                    shape.fill(outfit.colors.paper.opacity(0.6))
                case .clear:
                    shape.fill(outfit.colors.paper.opacity(0.4))
                }
            }
            if rimmed {
                shape.strokeBorder(Color.gray.opacity(0.08), lineWidth: 1)
            }
        }
        .coversPrint()
        .allowsHitTesting(false)
    }
}

extension View {
    func outfitList(_ scene: OutfitScene) -> some View {
        scrollContentBackground(.hidden)
            .backgroundPreferenceValue(OutfitRowBounds.self) { anchors in
                if !anchors.isEmpty {
                    GeometryReader { proxy in
                        let cards = OutfitRowBounds.cards(anchors.map { proxy[$0] })
                        ForEach(cards.indices, id: \.self) { index in
                            let card = cards[index]
                            Color.clear.homeCard()
                                .frame(width: card.width, height: card.height)
                                .position(x: card.midX, y: card.midY)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .outfitBackground(scene)
    }

    func outfitGround(_ page: OutfitScene?) -> some View {
        modifier(OutfitGround(page: page))
    }
}

private struct OutfitGround: ViewModifier {
    @Environment(\.outfitLook) private var look
    let page: OutfitScene?

    func body(content: Content) -> some View {
        content.background {
            ZStack {
                if look.isStandard {
                    Color(.systemGroupedBackground)
                } else {
                    if let page { OutfitBackdrop(scene: page) }
                    OutfitPanel()
                }
            }
            .ignoresSafeArea()
        }
    }
}

private struct OutfitRowBounds: PreferenceKey {
    static let defaultValue: [Anchor<CGRect>] = []

    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) {
        value += nextValue()
    }

    static func cards(_ rows: [CGRect]) -> [CGRect] {
        var cards: [CGRect] = []
        for row in rows.filter({ !$0.isEmpty }).sorted(by: { $0.minY < $1.minY }) {
            if let last = cards.last, row.minY <= last.maxY + 1 {
                cards[cards.count - 1] = last.union(row)
            } else {
                cards.append(row)
            }
        }
        return cards
    }
}

struct OutfitRowBackground: View {
    var tint: Color = .clear

    var body: some View {
        tint.anchorPreference(key: OutfitRowBounds.self, value: .bounds) { [$0] }
    }
}

struct OutfitRows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Group { content }.listRowBackground(OutfitRowBackground())
    }
}

/// The bodysuit an outfit is cut from.
struct GarmentImage: View {
    let outfit: Outfit
    var size: CGFloat = 66

    var body: some View {
        Image(decorative: "outfit-\(outfit.rawValue)-suit")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct OutfitCovers: PreferenceKey {
    static let defaultValue: [Anchor<CGRect>] = []

    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) {
        value += nextValue()
    }
}

extension View {
    func coversPrint() -> some View {
        anchorPreference(key: OutfitCovers.self, value: .bounds) { [$0] }
    }

    func outfitBackground(_ scene: OutfitScene) -> some View {
        backgroundPreferenceValue(OutfitCovers.self) { anchors in
            OutfitBackdrop(scene: scene, covers: anchors)
        }
    }
}
