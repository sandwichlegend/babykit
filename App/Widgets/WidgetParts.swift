import BabylogCore
import SwiftUI
import UIKit
import WidgetKit

extension View {
    func widgetSurface(_ surface: WidgetSurface, art: Bool) -> some View {
        containerBackground(for: .widget) {
            WidgetSurfaceBackground(surface: surface, art: art)
        }
    }
}

private struct WidgetSurfaceBackground: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let surface: WidgetSurface
    let art: Bool

    var body: some View {
        switch (surface, colorScheme) {
        case (.standard, .dark):
            Color.widgetInk
        case (.standard, _):
            Color(.secondarySystemGroupedBackground)
        case (.outfit(let outfit, let placement), .dark):
            ZStack {
                Color.widgetInk
                LinearGradient(colors: [outfit.colors.sky.opacity(0.32), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.7))
                if placement == .fullPrint {
                    Image(decorative: "outfit-\(outfit.rawValue)-tile")
                        .resizable(resizingMode: .tile)
                        .opacity(0.05)
                }
                if art, placement != .gradientColor {
                    header(outfit)
                }
            }
        case (.outfit(let outfit, let placement), _):
            let colors = outfit.colors
            ZStack {
                colors.base
                LinearGradient(
                    stops: [.init(color: colors.sky, location: 0), .init(color: colors.ground, location: 0.58), .init(color: colors.base, location: 1)],
                    startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1)
                )
                EllipticalGradient(colors: [colors.sun, colors.sun.opacity(0)], center: UnitPoint(x: 0.96, y: 0.04), endRadiusFraction: 0.9)
                if placement == .fullPrint {
                    Image(decorative: outfit.fabric.texture)
                        .resizable(resizingMode: .tile)
                        .opacity(0.13)
                    Image(decorative: "outfit-\(outfit.rawValue)-tile")
                        .resizable(resizingMode: .tile)
                        .opacity(0.14)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0.12), .init(color: .black, location: 0.46)], startPoint: .top, endPoint: .bottom))
                }
                if art, placement != .gradientColor {
                    header(outfit)
                }
            }
        }
    }

    // WidgetKit archives the original pixels even when a SwiftUI frame scales them down.
    @ViewBuilder
    private func header(_ outfit: Outfit) -> some View {
        let small = family == .systemSmall
        let width: CGFloat = small ? 224 : 256
        if let source = UIImage(named: "outfit-\(outfit.rawValue)-header"),
           let thumbnail = source.preparingThumbnail(of: CGSize(width: width * 2, height: width * 2)) {
            GeometryReader { proxy in
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .frame(width: width)
                    .offset(x: proxy.size.width - width + (small ? 32 : 13), y: small ? -29 : -32)
            }
            .mask(LinearGradient(colors: [.clear, .black], startPoint: UnitPoint(x: small ? 0.65 : 0.6, y: 0), endPoint: UnitPoint(x: 0.78, y: 0)))
            .opacity(colorScheme == .dark ? 0.45 : 0.9)
        }
    }
}

extension Color {
    static let widgetInk = Color(red: 0.047, green: 0.051, blue: 0.063)
}

struct WidgetGlyph: View {
    let style: KindStyle
    var size: CGFloat = 18
    var tint: Color?

    var body: some View {
        KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: tint ?? style.tint, size: size)
            .accessibilityHidden(true)
    }
}

struct WidgetStopButton: View {
    private let intent: WidgetCommandIntent
    private let style: KindStyle
    private let targetSize: CGFloat
    private let pausesOnStop: Bool

    init?(entry: Entry?, status: BabyStatus, targetSize: CGFloat = 28) {
        guard let entry, entry.payload.isRunning, let kind = entry.payload.timerKind else { return nil }
        intent = WidgetCommandIntent(.end(kind), latestEntryID: entry.id, baby: status.baby)
        style = status.style(of: entry.payload.quickAction)
        self.targetSize = targetSize
        pausesOnStop = kind.keepsStoppedControls
    }

    var body: some View {
        Button(intent: intent) {
            Group {
                if pausesOnStop {
                    AppIcon("ui-pause", size: 11)
                        .foregroundStyle(.white)
                } else {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(.white)
                        .frame(width: 10, height: 10)
                }
            }
            .frame(width: 22, height: 22)
            .widgetPad(style.tint, solid: true, cornerRadius: 11)
            .frame(width: targetSize, height: targetSize)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pausesOnStop ? Text("Pause \(Text(style.title))") : Text("Stop \(Text(style.title))"))
    }
}

struct WidgetPad: ViewModifier {
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var colorScheme
    let tint: Color
    var solid: Bool
    var cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fill: Color = if renderingMode == .fullColor {
            solid ? tint : .primary.opacity(colorScheme == .dark ? 0.085 : 0.065)
        } else {
            .primary.opacity(solid ? 0.32 : 0.14)
        }
        content.background(fill, in: shape)
    }
}

extension View {
    func widgetPad(_ tint: Color, solid: Bool, cornerRadius: CGFloat = 14) -> some View {
        modifier(WidgetPad(tint: tint, solid: solid, cornerRadius: cornerRadius))
    }
}

struct NoBabyText: View {
    var hasSelection = false

    var body: some View {
        Text(hasSelection ? "Baby unavailable" : "Add a Baby in BabyKit")
            .font(.caption)
            .multilineTextAlignment(.center)
    }
}

func compactElapsed(since date: Date, now: Date = .now) -> Text {
    let fields: Set<Date.ComponentsFormatStyle.Field> = now < WidgetClock.dayBoundary(since: date) ? [.hour, .minute] : [.day, .hour]
    return Text(.dateRange(startingAt: date), format: .components(style: .narrow, fields: fields))
}

/// A time that ticks on its own, laid out as wide as `widest`. A ticking Text otherwise claims every point it is offered,
/// which pushes it away from the edge it belongs on.
struct TickingText: View {
    let text: Text
    let widest: Text
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        widest
            .hidden()
            .overlay(alignment: Alignment(horizontal: alignment, vertical: .center)) {
                text.multilineTextAlignment(alignment == .trailing ? .trailing : .leading)
            }
    }
}

func dayAndTime(_ date: Date) -> Text {
    let time = Text(date, format: .dateTime.hour().minute())
    if Calendar.current.isDateInToday(date) { return Text("Today at \(time)") }
    if Calendar.current.isDateInYesterday(date) { return Text("Yesterday at \(time)") }
    return Text("\(Text(date, format: .dateTime.weekday(.wide))) at \(time)")
}

extension View {
    func flashesLog(_ loggedEntryID: EntryID?, saying: Bool = false) -> some View {
        opacity(loggedEntryID == nil ? 1 : 0)
            .overlay {
                if loggedEntryID != nil {
                    HStack(spacing: 4) {
                        AppIcon("ui-check-circle", size: 20)
                        if saying {
                            Text("Saved")
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .transition(.opacity)
                }
            }
    }
}
