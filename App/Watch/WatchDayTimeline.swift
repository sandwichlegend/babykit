import BabylogCore
import BabylogWatchCore
import SwiftUI

/// Home's column for a day, grown to fill the screen. Swiping sideways changes the day and keeps the time of day.
struct WatchDayTimeline: View {
    let days: [WatchTimelineDay]
    let family: WatchFamilyState
    let onHome: Set<QuickAction>
    let nowHour: Double
    let size: CGSize
    /// Counts back from today.
    @Binding var day: Int
    let isClosing: Bool
    let onClosed: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 while it still sits in Home's chart, 1 once it fills the screen.
    @State private var growth = 0.0
    @State private var showsDetails = false
    @State private var position: ScrollPosition
    /// Captured at open and close so the column lines up with Home without rebuilding while scrolling.
    @State private var anchorOffset: CGFloat
    @State private var liveOffset: WatchTimelineScrollOffset

    nonisolated static let hour: CGFloat = 50
    nonisolated static let top: CGFloat = 64
    nonisolated static let bottom: CGFloat = 44

    init(
        days: [WatchTimelineDay], family: WatchFamilyState, onHome: Set<QuickAction>, nowHour: Double, size: CGSize, day: Binding<Int>,
        isClosing: Bool, onClosed: @escaping () -> Void
    ) {
        self.days = days
        self.family = family
        self.onHome = onHome
        self.nowHour = nowHour
        self.size = size
        _day = day
        self.isClosing = isClosing
        self.onClosed = onClosed
        let start = Self.maxOffset(back: 0, nowHour: nowHour, size: size)
        _position = State(initialValue: ScrollPosition(y: start))
        _anchorOffset = State(initialValue: start)
        _liveOffset = State(initialValue: WatchTimelineScrollOffset(y: start))
    }

    /// Today stops a little after now, so there is no empty future to scroll through.
    static func height(back: Int, nowHour: Double, size: CGSize) -> CGFloat {
        let full = top + 24 * hour + bottom
        guard back == 0 else { return full }
        return max(size.height, min(full, top + nowHour * hour + size.height * 0.26))
    }

    static func maxOffset(back: Int, nowHour: Double, size: CGSize) -> CGFloat {
        max(0, height(back: back, nowHour: nowHour, size: size) - size.height)
    }

    private var small: Bool { size.width < 190 }
    private var labelX: CGFloat { small ? 64 : 78 }

    var body: some View {
        let back = days.indices.contains(day) ? day : 0

        ZStack {
            WatchHomeWash().opacity(growth)
            if days.indices.contains(back) {
                let current = days[back]
                let rows = Self.rows(for: current.marks.map { Self.top + $0.start * Self.hour }, height: small ? 30 : 33)
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        WatchDayMarks(
                            categoryTints: family.categoryTints, marks: current.marks, rows: rows, day: current.start, nowHour: back == 0 ? nowHour : nil, onHome: onHome,
                            home: WatchHomeColumn(back: back, size: size), offset: anchorOffset, lane: small ? 33...53 : 41...65, labelX: labelX,
                            growth: growth
                        )
                        ForEach(Array(current.marks.enumerated()), id: \.element.id) { index, mark in
                            label(mark)
                                .offset(x: labelX + (showsDetails ? 0 : 14), y: rows[index] - 16)
                                .opacity(showsDetails ? 1 : 0)
                                .animation(
                                    showsDetails ? .easeOut(duration: 0.3).delay(0.2 + delay(rows[index])) : .easeOut(duration: 0.1),
                                    value: showsDetails
                                )
                        }
                    }
                    .frame(
                        width: size.width, height: Self.height(back: back, nowHour: nowHour, size: size), alignment: .topLeading
                    )
                    .contentShape(.rect)
                }
                .scrollPosition($position)
                .scrollIndicators(showsDetails ? .automatic : .hidden)
                .scrollEdgeEffectHidden(true, for: .all)
                .ignoresSafeArea()
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, value in
                    liveOffset.y = value
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 20).onEnded { gesture in
                        guard !isClosing else { return }
                        let movement = gesture.translation
                        guard abs(movement.width) > abs(movement.height), abs(movement.width) > 24 else { return }
                        let next = back + (movement.width > 0 ? 1 : -1)
                        if days.indices.contains(next) { day = next }
                    }
                )
                .overlay(alignment: .topLeading) {
                    if current.marks.isEmpty {
                        Text("Nothing logged")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .opacity(showsDetails ? 0.75 : 0)
                            .offset(x: labelX, y: size.height * 0.45)
                            .allowsHitTesting(false)
                    }
                }
                .mask {
                    // Entries fade out before they reach the X and the clock.
                    LinearGradient(
                        stops: [.init(color: .black.opacity(1 - growth), location: 0.2), .init(color: .black, location: 0.29)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .ignoresSafeArea()
                }
            }
        }
        .ignoresSafeArea()
        .task {
            // One frame in Home's place first, so the column grows from where it was.
            try? await Task.sleep(for: .milliseconds(40))
            guard !isClosing else { return }
            withAnimation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.12)) { growth = 1 }
            showsDetails = true
        }
        .onChange(of: day) { _, next in
            let maxY = Self.maxOffset(back: next, nowHour: nowHour, size: size)
            if liveOffset.y > maxY {
                liveOffset.y = maxY
                position.scrollTo(y: maxY)
            }
        }
        .onChange(of: isClosing) { _, closing in
            guard closing else { return }
            anchorOffset = liveOffset.y
            showsDetails = false
            withAnimation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0)) { growth = 0 } completion: { onClosed() }
        }
    }

    /// Details open outward from the middle of the screen.
    private func delay(_ y: CGFloat) -> Double {
        min(1, abs(y - anchorOffset - size.height / 2) / size.height) * 0.22
    }

    private func label(_ mark: WatchTimelineMark) -> some View {
        let style = family.style(for: mark.action)
        let name = String(localized: style.watchTitle)
        let time = mark.startedAt.formatted(date: .omitted, time: .shortened)
        return HStack(spacing: small ? 5 : 7) {
            KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: small ? 17 : 20)
            VStack(alignment: .leading, spacing: -1) {
                Text(verbatim: mark.detail.isEmpty ? name : mark.detail)
                    .font(.system(size: small ? 13 : 15, weight: .semibold, design: .rounded))
                Text(verbatim: time)
                    .font(.system(size: small ? 11 : 12, weight: .medium, design: .rounded))
                    .opacity(0.72)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(width: size.width - labelX - 8, height: 32, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([name, mark.detail, time].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    /// Moves crowded labels apart, keeping each crowd centered on its marks.
    private static func rows(for ideal: [CGFloat], height: CGFloat) -> [CGFloat] {
        var groups: [(sum: CGFloat, count: Int)] = []
        func top(_ group: (sum: CGFloat, count: Int)) -> CGFloat {
            max(WatchDayTimeline.top, group.sum / CGFloat(group.count) - CGFloat(group.count - 1) * height / 2)
        }
        for y in ideal {
            groups.append((y, 1))
            while groups.count > 1, let last = groups.last,
                top(groups[groups.count - 2]) + CGFloat(groups[groups.count - 2].count) * height > top(last)
            {
                groups.removeLast()
                groups[groups.count - 1].sum += last.sum
                groups[groups.count - 1].count += last.count
            }
        }
        return groups.flatMap { group in (0..<group.count).map { top(group) + CGFloat($0) * height } }
    }
}

/// Keeps the live scroll offset outside SwiftUI state so scrolling never invalidates the timeline body.
@MainActor
private final class WatchTimelineScrollOffset {
    var y: CGFloat

    init(y: CGFloat) {
        self.y = y
    }
}

/// The column and its marks, drawn anywhere between Home's chart and the full timeline.
private struct WatchDayMarks: View, Animatable {
    let categoryTints: [QuickAction: Color]
    let marks: [WatchTimelineMark]
    let rows: [CGFloat]
    let day: Date
    let nowHour: Double?
    let onHome: Set<QuickAction>
    let home: WatchHomeColumn
    let offset: CGFloat
    let lane: ClosedRange<CGFloat>
    let labelX: CGFloat
    var growth: Double

    nonisolated var animatableData: Double {
        get { growth }
        set { growth = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            let details = WatchHomeLook.ramp(growth, 0.6, 1)
            let mix = { (from: CGFloat, to: CGFloat) in from + (to - from) * growth }
            let left = mix(home.rect.minX, lane.lowerBound)
            let width = mix(home.rect.width, lane.upperBound - lane.lowerBound)
            let y = { (hours: Double) -> CGFloat in
                mix(offset + home.rect.minY + home.rect.height * hours / 24, WatchDayTimeline.top + hours * WatchDayTimeline.hour)
            }
            var column = context
            column.opacity = home.opacity + (1 - home.opacity) * min(1, max(0, growth))
            let shape = Path(roundedRect: CGRect(x: left, y: y(0), width: width, height: y(24) - y(0)), cornerRadius: 8)
            column.fill(shape, with: .color(.white.opacity(0.1)))

            var faint = context
            faint.opacity = details
            for hour in stride(from: 0, through: 24, by: 3) {
                guard let time = Calendar.current.date(bySettingHour: hour % 24, minute: 0, second: 0, of: day) else { continue }
                let text = Text(time.formatted(.dateTime.hour()))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
                faint.draw(text, at: CGPoint(x: lane.lowerBound - 4, y: WatchDayTimeline.top + CGFloat(hour) * WatchDayTimeline.hour), anchor: .trailing)
            }

            for (index, mark) in marks.enumerated() {
                let tint = categoryTints[mark.action] ?? mark.action.kind.style.tint
                let at = y(mark.start)
                let anchor = mark.end == nil ? at : at + 3
                var leader = context
                leader.opacity = 0.45 * details
                leader.stroke(
                    Path {
                        $0.move(to: CGPoint(x: lane.upperBound + 1, y: anchor))
                        $0.addCurve(
                            to: CGPoint(x: labelX - 3, y: rows[index]),
                            control1: CGPoint(x: lane.upperBound + 7, y: anchor),
                            control2: CGPoint(x: labelX - 9, y: rows[index])
                        )
                    },
                    with: .color(tint), lineWidth: 1.5
                )

                var drawn = column
                // Home leaves out what it isn't set to show, so those arrive as the column grows.
                if !onHome.contains(mark.action) { drawn.opacity *= WatchHomeLook.ramp(growth, 0.3, 1) }
                if let end = mark.end {
                    let isSleep = mark.action == .sleep
                    let inset = isSleep ? 0 : width * 0.2
                    let bar = CGRect(x: left + inset, y: at, width: width - inset * 2, height: max(4.5, y(end) - at))
                    drawn.clip(to: shape)
                    drawn.fill(Path(roundedRect: bar, cornerRadius: mix(2.5, 4)), with: .color(tint.opacity(isSleep ? 0.55 : 1)))
                } else {
                    let radius = mix(4, 5.5)
                    let dot = CGRect(x: left + width / 2 - radius, y: at - radius, width: radius * 2, height: radius * 2)
                    drawn.fill(Path(ellipseIn: dot.insetBy(dx: -1.5, dy: -1.5)), with: .color(WatchHomeLook.dotHalo))
                    drawn.fill(Path(ellipseIn: dot), with: .color(tint))
                }
            }
            if let nowHour {
                let line = CGRect(x: left - 5, y: y(nowHour) - 1.25, width: width + 10, height: 2.5)
                context.fill(Path(roundedRect: line, cornerRadius: 1.25), with: .color(.white))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
