import BabylogCore
import BabylogWatchCore
import SwiftUI

/// The Watch Home Screen's look, which Settings → Watch on the iPhone draws with too.
enum WatchHomeLook {
    static let amber = Color(red: 1.0, green: 0.76, blue: 0.32)
    /// Sits behind the chart's dots, so one over a bar still reads.
    static let dotHalo = color(0x1D3537)
    static let shade = color(0x101D22)

    static func color(_ value: UInt32) -> Color {
        Color(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    /// 0 before `from`, 1 after `to`, easing in and out between.
    nonisolated static func ramp(_ value: Double, _ from: Double, _ to: Double) -> Double {
        let t = min(1, max(0, (value - from) / (to - from)))
        return t * t * (3 - 2 * t)
    }
}

/// The Duck pond Outfit's dark colors, which the app wears by default.
struct WatchHomeWash: View {
    var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: WatchHomeLook.color(0x184A41), location: 0),
                    .init(color: WatchHomeLook.color(0x182F34), location: 0.6),
                    .init(color: WatchHomeLook.shade, location: 1),
                ],
                startPoint: UnitPoint(x: 0.3, y: 0),
                endPoint: UnitPoint(x: 0.7, y: 1)
            )
            EllipticalGradient(
                colors: [WatchHomeLook.color(0x584E37), WatchHomeLook.color(0x584E37).opacity(0)],
                center: UnitPoint(x: 1, y: 0.04),
                endRadiusFraction: 0.8
            )
        }
    }
}

/// Where Home draws a day's column.
struct WatchHomeColumn: Equatable {
    let rect: CGRect
    let opacity: Double

    init(back: Int, size: CGSize) {
        let scale = size.width / 208
        let width = (back == 0 ? 30 : 23) * scale
        let middle = (back == 0 ? 181 : 179 - Double(back) * 27) * scale
        rect = CGRect(x: middle - width / 2, y: size.height * 0.185, width: width, height: size.height * 0.735)
        opacity = [1, 0.4, 0.26, 0.16, 0.1, 0.06][min(back, 5)]
    }
}

/// The Data tab's Patterns behind Home: today on the right, earlier days fading out to the left.
struct WatchHomePatterns: View {
    let categoryTints: [QuickAction: Color]
    let days: [WatchTimelineDay]
    /// Only the kinds Home shows, so every color has its icon beside it.
    let shown: Set<QuickAction>
    /// The time now, in hours on today's clock.
    let nowHour: Double
    let size: CGSize
    /// How far Home is scrolled away, in pages.
    var away: Double = 0
    /// The day whose column has grown into the timeline.
    var openDay: Int?

    var body: some View {
        ForEach(days.indices, id: \.self) { back in
            let spot = WatchHomeColumn(back: back, size: size)
            WatchHomePatternsColumn(categoryTints: categoryTints, marks: days[back].marks.filter { shown.contains($0.action) }, nowHour: back == 0 ? nowHour : nil)
                .equatable()
                .frame(width: spot.rect.width + 10, height: spot.rect.height)
                .position(x: spot.rect.midX, y: spot.rect.midY - away * Double(back + 2) * 26)
                .opacity(openDay == back ? 0 : spot.opacity * (1 - WatchHomeLook.ramp(abs(away), 0.05, 0.6)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Equatable so scrolling moves a column without drawing it again.
private struct WatchHomePatternsColumn: View, Equatable {
    let categoryTints: [QuickAction: Color]
    let marks: [WatchTimelineMark]
    let nowHour: Double?

    var body: some View {
        Canvas { context, size in
            let column = CGRect(x: 5, y: 0, width: size.width - 10, height: size.height)
            let shape = Path(roundedRect: column, cornerRadius: 8)
            context.fill(shape, with: .color(.white.opacity(0.1)))
            var inside = context
            inside.clip(to: shape)
            for mark in marks {
                let tint = categoryTints[mark.action] ?? mark.action.kind.style.tint
                let y = size.height * mark.start / 24
                if let end = mark.end {
                    let isSleep = mark.action == .sleep
                    let inset = isSleep ? 0 : column.width * 0.2
                    let bar = CGRect(
                        x: column.minX + inset, y: y, width: column.width - inset * 2, height: max(4.5, size.height * end / 24 - y)
                    )
                    inside.fill(Path(roundedRect: bar, cornerRadius: 2.5), with: .color(tint.opacity(isSleep ? 0.55 : 1)))
                } else {
                    let radius = nowHour == nil ? 3.2 : 4.0
                    let dot = CGRect(x: column.midX - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    inside.fill(Path(ellipseIn: dot.insetBy(dx: -1.5, dy: -1.5)), with: .color(WatchHomeLook.dotHalo))
                    inside.fill(Path(ellipseIn: dot), with: .color(tint))
                }
            }
            if let nowHour {
                let line = CGRect(x: 0, y: size.height * nowHour / 24 - 1.25, width: size.width, height: 2.5)
                context.fill(Path(roundedRect: line, cornerRadius: 1.25), with: .color(.white))
            }
        }
    }
}

/// Home's text: the first item as the big number, the others in a short list under it.
struct WatchHomePage: View {
    let items: [WatchHomeSummaryItem]
    let family: WatchFamilyState
    let now: Date
    /// When the iPhone last sent something, once that is too long ago to trust.
    var staleSince: Date?
    /// Screen width against a 46mm Watch's.
    let scale: CGFloat
    let open: (WatchHomeSummaryItem) -> Void
    var openTimeline: (() -> Void)?

    var body: some View {
        Group {
            if items.allSatisfy({ $0.reading == .none }) {
                empty
            } else {
                places
            }
        }
        .shadow(color: WatchHomeLook.shade.opacity(0.8), radius: 4)
        .contentShape(.rect)
        .overlay(alignment: .topTrailing) {
            if let openTimeline {
                Button(action: openTimeline) { Color.clear.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .frame(width: 58 * scale, height: 184 * scale)
                    .padding(.top, 44 * scale)
                    .accessibilityLabel("Today's timeline")
            }
        }
    }

    private var places: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let lead = items.first {
                Button { open(lead) } label: { hero(lead) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(spokenLabel(lead))
            }
            if let staleSince {
                Label("Updated \(WatchCompactElapsed.text(from: staleSince, to: now)) ago", systemImage: "exclamationmark.arrow.circlepath")
                    .labelStyle(WatchStaleLabelStyle())
                    .font(.system(size: 12 * scale, weight: .medium, design: .rounded))
                    .foregroundStyle(WatchHomeLook.amber)
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 6 * scale) {
                ForEach(items.dropFirst()) { item in
                    Button { open(item) } label: { row(item) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(spokenLabel(item))
                }
            }
        }
        .padding(.top, 50 * scale)
        .padding(.bottom, 25 * scale)
        .padding(.leading, 16 * scale)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.spring(duration: 0.5), value: items.first?.id)
    }

    @ViewBuilder
    private var empty: some View {
        VStack(alignment: .leading, spacing: 8 * scale) {
            if staleSince != nil {
                Image(systemName: "exclamationmark.arrow.circlepath")
                    .font(.system(size: 24 * scale, weight: .semibold))
                    .foregroundStyle(WatchHomeLook.amber)
                Text("Waiting for iPhone")
            } else {
                HStack(spacing: 10 * scale) {
                    ForEach(items) { glyph($0, size: 22 * scale) }
                }
                .accessibilityHidden(true)
                Text("No logs yet")
            }
        }
        .font(.system(size: 16 * scale, weight: .semibold, design: .rounded))
        .padding(.leading, 16 * scale)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func hero(_ item: WatchHomeSummaryItem) -> some View {
        VStack(alignment: .leading, spacing: -2 * scale) {
            HStack(spacing: 5 * scale) {
                glyph(item, size: 17 * scale)
                Text(verbatim: title(item))
                    .font(.system(size: 15 * scale, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Group {
                if case .timer(let timer) = item.reading { timer.elapsedText } else { Text(verbatim: value(item)) }
            }
            .font(.system(size: 40 * scale, weight: .bold, design: .rounded).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .contentTransition(.numericText())
        }
        .frame(width: 146 * scale, alignment: .leading)
        .contentShape(.rect)
    }

    private func row(_ item: WatchHomeSummaryItem) -> some View {
        HStack(spacing: 8 * scale) {
            glyph(item, size: 19 * scale)
            Text(verbatim: value(item))
                .font(.system(size: 18 * scale, weight: .bold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                .layoutPriority(1)
            if sharesIcon(item) {
                Text(family.style(for: item.action).watchTitle)
                    .font(.system(size: 13 * scale, weight: .medium, design: .rounded))
                    .minimumScaleFactor(0.7)
                    .opacity(0.75)
            }
        }
        .lineLimit(1)
        .frame(width: 144 * scale, alignment: .leading)
        .contentShape(.rect)
    }

    /// Two Custom categories, or two Medications, look the same without a name.
    private func sharesIcon(_ item: WatchHomeSummaryItem) -> Bool {
        guard item.action.kind == .custom || item.action.kind == .dose else { return false }
        return items.count { $0.action.kind == item.action.kind } > 1
    }

    private func glyph(_ item: WatchHomeSummaryItem, size: CGFloat) -> some View {
        let style = family.style(for: item.action)
        let isFeed = item.isFeed && item.reading.timer == nil
        return KindIcon(
            asset: isFeed ? "glyph-feeds" : style.iconAsset,
            symbol: isFeed ? "fork.knife" : style.symbol,
            tint: isFeed ? EntryKind.breastfeed.style.tint : style.tint,
            size: size
        )
    }

    private func title(_ item: WatchHomeSummaryItem) -> String {
        let name = String(localized: family.style(for: item.action).watchTitle)
        switch item.reading {
        case .timer(let timer):
            if item.action == .sleep { return String(localized: "Asleep for") }
            return timer.sideTitle.map { "\(name) · \(String(localized: $0))" } ?? name
        case .awake: return String(localized: "Awake for")
        case .since(_, let entry):
            if item.isFeed { return String(localized: "Last feed") }
            switch item.action {
            case .custom, .dose: return String(localized: "Last \(name)")
            case .measurement:
                let kind = entry.measurementKind.map { String(localized: $0.shortTitle) } ?? name
                return String(localized: "Last \(kind.localizedLowercase)")
            case .breastfeed, .bottle, .diaper, .pumping, .sleep, .note: return String(localized: "Last \(name.localizedLowercase)")
            }
        case .none: return item.isFeed ? String(localized: "Last feed") : name
        }
    }

    private func value(_ item: WatchHomeSummaryItem) -> String {
        switch item.reading {
        case .timer(let timer): WatchCompactElapsed.text(for: timer.elapsed(at: now))
        case .since(let start, _), .awake(let start, _): WatchCompactElapsed.text(from: start, to: now)
        case .none: "—"
        }
    }

    private func spokenLabel(_ item: WatchHomeSummaryItem) -> String {
        let name = String(localized: family.style(for: item.action).watchTitle)
        switch item.reading {
        case .timer(let timer):
            let elapsed = Self.spoken(timer.elapsed(at: now))
            if item.action == .sleep { return "Asleep for \(elapsed)" }
            return "\(name) running for \(elapsed)"
        case .awake(let since, _): return "Awake for \(Self.spoken(now.timeIntervalSince(since)))"
        case .since(let start, _):
            let interval = now.timeIntervalSince(start)
            return interval < 60 ? "\(title(item)), just now" : "\(title(item)), \(Self.spoken(interval)) ago"
        case .none: return "\(title(item)), no logs yet"
        }
    }

    private static func spoken(_ interval: TimeInterval) -> String {
        let minutes = max(1, Int(interval / 60))
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.days, .hours, .minutes], width: .wide))
    }
}

private struct WatchStaleLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}
