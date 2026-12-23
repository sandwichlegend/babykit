import BabylogCore
import SwiftUI

struct BabyKitTour: View {
    let onFinish: () -> Void

    @State private var showingFeatures = false

    var body: some View {
        Group {
            if showingFeatures {
                TourPages(onBack: { showingFeatures = false }, onFinish: onFinish)
            } else {
                VStack(spacing: 0) {
                    TourWelcome()
                    OnboardingAction("Continue") { showingFeatures = true }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .outfitBackground(.settings)
    }
}

private struct TourPages: View {
    let onBack: () -> Void
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var feature = TourFeature.logging
    @AccessibilityFocusState private var focusedTitle: TourFeature?

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $feature) {
                ForEach(TourFeature.allCases) { item in
                    TourFeaturePage(feature: item, focusedTitle: $focusedTitle)
                        .tag(item)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            TourPageDots(current: feature, select: move)
                .padding(.top, 12)
            OnboardingAction("Continue") {
                if let next = feature.next { move(to: next) } else { onFinish() }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Back", systemImage: "chevron.backward") {
                    if let previous = feature.previous { move(to: previous) } else { onBack() }
                }
            }
        }
        .onChange(of: feature, initial: true) { _, shown in focusedTitle = shown }
    }

    private func move(to target: TourFeature) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { feature = target }
    }
}

private enum TourFeature: Int, CaseIterable, Identifiable {
    case logging, widgets, data, watch

    var id: Self { self }
    var next: Self? { Self(rawValue: rawValue + 1) }
    var previous: Self? { Self(rawValue: rawValue - 1) }

    var title: LocalizedStringKey {
        switch self {
        case .logging: "Log in a tap"
        case .widgets: "Keep widgets close"
        case .data: "Spot patterns in Data"
        case .watch: "Log from Apple Watch"
        }
    }

    var tip: LocalizedStringKey {
        switch self {
        case .logging: "Tap a Quick action to add details. Press and hold to log right away or start a timer."
        case .widgets: "Check the last feed on your Lock Screen or log a bottle from your Home Screen."
        case .data: "Track daily diaper goals and compare feeds across the week."
        case .watch: "Start a feed on your wrist and switch sides without reaching for your phone."
        }
    }
}

private struct TourWelcome: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    private static let logoSize: CGFloat = 220

    private static let peekers: [(kind: EntryKind, angle: Double, tilt: Double)] = [
        (.breastfeed, -145, -14),
        (.sleep, -35, 12),
        (.bottle, 180, -9),
        (.diaper, 0, 10),
        (.pumping, 145, 12),
        (.measurement, 35, -10),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                logo
                Text("Welcome to BabyKit")
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared || reduceMotion ? 0 : 10)
                    .animation(entrance(delay: 0.25), value: appeared)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .onAppear { appeared = true }
    }

    private var logo: some View {
        ZStack {
            ForEach(Array(Self.peekers.enumerated()), id: \.offset) { index, peeker in
                let radians = peeker.angle * .pi / 180
                let out = appeared || reduceMotion
                let style = peeker.kind.style
                KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 34)
                    .rotationEffect(.degrees(out ? peeker.tilt : 0))
                    .scaleEffect(out ? 1 : 0.5)
                    .offset(x: out ? cos(radians) * 110 : 0, y: out ? sin(radians) * 108 : 0)
                    .opacity(appeared ? 1 : 0)
                    .animation(reduceMotion ? .easeOut(duration: 0.4) : .spring(response: 0.5, dampingFraction: 0.6).delay(0.35 + Double(index) * 0.06), value: appeared)
            }
            Image("BabyKitLogo")
                .resizable()
                .scaledToFit()
                .frame(width: Self.logoSize, height: Self.logoSize)
                .shadow(color: .black.opacity(0.14), radius: 12, y: 7)
                .opacity(appeared ? 1 : 0)
                .scaleEffect(appeared || reduceMotion ? 1 : 0.92)
                .animation(entrance(delay: 0), value: appeared)
        }
        .frame(width: 260, height: 206)
        .accessibilityHidden(true)
    }

    private func entrance(delay: Double) -> Animation {
        reduceMotion ? .easeOut(duration: 0.4) : .easeOut(duration: 0.6).delay(delay)
    }
}

private struct TourFeaturePage: View {
    let feature: TourFeature
    var focusedTitle: AccessibilityFocusState<TourFeature?>.Binding

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                preview
                    .frame(maxWidth: 360)
                    .dynamicTypeSize(.large)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                VStack(spacing: 10) {
                    Text(feature.title)
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused(focusedTitle, equals: feature)
                    Text(feature.tip)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: 540)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment)
    }

    @ViewBuilder
    private var preview: some View {
        switch feature {
        case .logging: TourQuickActions(fullGrid: true)
        case .widgets: WidgetsPreview()
        case .data: ScaledPreview(scale: 0.9) { DataPreview() }
        case .watch: WatchPreview()
        }
    }
}

private struct TourPageDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let current: TourFeature
    let select: (TourFeature) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(TourFeature.allCases) { item in
                Capsule()
                    .fill(item == current ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    .frame(width: item == current ? 20 : 8, height: 8)
                    .contentShape(.rect.inset(by: -4))
                    .onTapGesture { select(item) }
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: current)
        .accessibilityElement()
        .accessibilityLabel(Text("Page"))
        .accessibilityValue(Text("\(current.rawValue + 1) of \(TourFeature.allCases.count)"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: current.next.map(select)
            case .decrement: current.previous.map(select)
            @unknown default: break
            }
        }
    }
}

private func elapsed(minutes: Int) -> Text {
    Text(Duration.seconds(minutes * 60), format: .units(allowed: [.hours, .minutes], width: .narrow))
}

private func ago(minutes: Int) -> Text {
    Text("\(elapsed(minutes: minutes)) ago")
}

struct TourQuickActions: View {
    var fullGrid = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Quick actions").font(.headline)
                Spacer()
                Text("Edit").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
            }
            .padding(.horizontal, 4)
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    SampleTile(kind: .breastfeed, status: ago(minutes: 130))
                    SampleTile(kind: .pumping, status: ago(minutes: 215))
                }
                GridRow {
                    SampleTile(kind: .bottle, status: ago(minutes: 185))
                    SampleTile(kind: .diaper, status: ago(minutes: 45))
                }
                if fullGrid {
                    GridRow {
                        SampleTile(kind: .sleep, status: Text(verbatim: "42:10"), running: true)
                        SampleTile(kind: .measurement)
                    }
                    GridRow {
                        SampleTile(kind: .note)
                        HStack(spacing: 6) {
                            AppIcon("ui-grid", size: 26)
                                .foregroundStyle(.secondary)
                                .frame(width: 32)
                            Text("All actions").font(.subheadline.weight(.semibold))
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
                        .quickActionPad(tint: .secondary)
                    }
                }
            }
        }
    }
}

private struct SampleTile: View {
    let kind: EntryKind
    var status: Text?
    var running = false

    var body: some View {
        let style = kind.style
        HStack(spacing: 6) {
            KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 32, badge: true)
            VStack(alignment: .leading, spacing: 1) {
                Text(style.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                status
                    .font(running ? .caption.monospacedDigit() : .caption)
                    .foregroundStyle(running ? style.tint : Color.primary.opacity(0.72))
                    .lineLimit(2)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
        .quickActionPad(tint: style.tint, isRunning: running)
    }
}

private struct WidgetsPreview: View {
    @Environment(AppModel.self) private var model

    private let sleepTime = Text(verbatim: "42:10")

    var body: some View {
        let units = model.unitSystem
        let amount = units.volume.formatted(metric: units == .metric ? 120 : units.volume.metric(from: 4))
        let bottle = Text("\(amount) · \(Text(BottleContents.formula.title))")
        VStack(spacing: 14) {
            LockScreenPreview(date: model.store.now, sleepTime: sleepTime)
            HStack(spacing: 14) {
                activity(.bottle, elapsed: ago(minutes: 185), detail: bottle,
                         icon: "ui-plus", action: Text("Log \(amount)"))
                activity(.sleep, elapsed: sleepTime, detail: Text("Asleep since \(timeAgo(42))"),
                         icon: "ui-stop", action: Text("Stop"))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private func timeAgo(_ minutes: Int) -> Text {
        Text(model.store.now.addingTimeInterval(-Double(minutes * 60)), format: .dateTime.hour().minute())
    }

    private func activity(_ kind: EntryKind, elapsed: Text, detail: Text, icon: String, action: Text) -> some View {
        let style = kind.style
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 20)
                Text(style.shortTitle).font(.callout.weight(.semibold))
            }
            VStack(alignment: .leading, spacing: 1) {
                elapsed.font(kind == .sleep ? .title3.weight(.semibold) : .callout).monospacedDigit()
                detail.font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 5) {
                AppIcon(icon, size: 14)
                action.font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 6)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 41)
            .background(style.tint, in: .capsule)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .aspectRatio(1, contentMode: .fit)
        .homeCard()
    }
}

private struct LockScreenPreview: View {
    @Environment(\.colorScheme) private var colorScheme
    let date: Date
    let sleepTime: Text
    private let lastFeedMinutes = 130
    private let nextSide = Text("Next \(Text(Breast.right.initial))")

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: HomeCardModifier.radius, style: .continuous)
        VStack(spacing: 0) {
            Text(date, format: .dateTime.weekday(.wide).month(.wide).day())
                .font(.system(size: 15.5, weight: .medium))
                .tracking(-0.3)
                .foregroundStyle(.white.opacity(0.94))
            Text(date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                .font(.system(size: 74, weight: .semibold))
                .monospacedDigit()
                .tracking(-2.5)
                .foregroundStyle(Color(rgb: 0xF0EDFF))
                .padding(.top, -8)
                .padding(.bottom, 2)
            HStack(spacing: 10) {
                atAGlance
                    .frame(maxWidth: .infinity, alignment: .leading)
                nextFeed
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.footnote)
            .monospacedDigit()
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 16)
            .shadow(color: .black.opacity(0.14), radius: 1.5, y: 1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .frame(height: 200)
        .background { wallpaper }
        .clipShape(shape)
        .overlay {
            if colorScheme == .dark {
                shape.strokeBorder(.white.opacity(0.12), lineWidth: 1)
            }
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.125), radius: 6, y: 3)
    }

    private var wallpaper: some View {
        ZStack {
            LinearGradient(colors: [Color(rgb: 0x242C50), Color(rgb: 0x353854), Color(rgb: 0x242E50)], startPoint: .topLeading, endPoint: .bottomTrailing)
            EllipticalGradient(colors: [Color(rgb: 0x7479A4), .clear], center: UnitPoint(x: 0.87, y: 0.28), endRadiusFraction: 0.65)
            EllipticalGradient(colors: [Color(rgb: 0x675674), .clear], center: UnitPoint(x: 0.13, y: 1), endRadiusFraction: 0.65)
            Canvas { context, size in
                context.scaleBy(x: size.width / 354, y: size.height / 202)
                let star = Image(systemName: "sparkle")
                context.draw(star, in: CGRect(x: 45, y: 51, width: 14, height: 14))
                context.draw(star, in: CGRect(x: 275, y: 82, width: 11, height: 11))
                for point in [CGPoint(x: 87, y: 24), CGPoint(x: 31, y: 102), CGPoint(x: 313, y: 57),
                              CGPoint(x: 254, y: 32), CGPoint(x: 92, y: 85), CGPoint(x: 297, y: 23)] {
                    context.fill(Path(ellipseIn: CGRect(origin: point, size: CGSize(width: 2, height: 2))), with: .foreground)
                }
            }
            .foregroundStyle(Color(rgb: 0xFFF0CB).opacity(0.65))
        }
    }

    private var atAGlance: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                kindGlyph(.breastfeed)
                Text("\(ago(minutes: lastFeedMinutes).fontWeight(.semibold)) (\(nextSide))")
            }
            HStack(spacing: 4) {
                kindGlyph(.diaper)
                ago(minutes: 45)
                DiaperGlyph(state: .wet, monochrome: .white)
                    .frame(width: 13, height: 13)
            }
            HStack(spacing: 4) {
                kindGlyph(.sleep)
                Text("Asleep \(sleepTime)")
            }
        }
    }

    private var nextFeed: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 3) {
                    kindGlyph(.breastfeed)
                    nextSide.fontWeight(.semibold)
                }
                elapsed(minutes: lastFeedMinutes)
                Text(verbatim: "Robin")
                    .foregroundStyle(.white.opacity(0.69))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                sideControl(.left)
                sideControl(.right)
            }
        }
    }

    private func kindGlyph(_ kind: EntryKind) -> some View {
        let style = kind.style
        return KindIcon(asset: style.iconAsset, symbol: style.symbol, size: 14)
    }

    private func sideControl(_ breast: Breast) -> some View {
        HStack(spacing: 1) {
            Text(breast.initial)
                .font(.footnote.bold())
            AppIcon("ui-play", size: 11.5)
        }
        .frame(width: 38, height: 38)
        .background(.white.opacity(0.17), in: .circle)
    }
}

private struct DataPreview: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sample = DailyCharts.sampleNewbornWeek(ending: model.store.now, calendar: .current)
        VStack(spacing: 12) {
            ForEach(GoalDisplayItem.grouped(from: sample.goals)) { item in
                HStack(spacing: 8) {
                    GoalItemView(item: item, categories: [], unitSystem: model.unitSystem)
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
                .padding(16)
                .homeCard()
            }
            FeaturedChartCard(
                featured: FeaturedChart(sample.charts), charts: sample.charts,
                range: sample.charts.range, unitSystem: model.unitSystem,
                open: { _ in }, goalOverlays: { _, _, _ in [] }
            )
            .padding(16)
            .homeCard()
        }
    }
}

private struct WatchPreview: View {
    var body: some View {
        let style = EntryKind.breastfeed.style
        WatchDevice {
            VStack(spacing: 3) {
                Text(verbatim: "9:41")
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Spacer(minLength: 4)
                KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 44)
                Text(style.title)
                    .font(.headline.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text("Next: \(Text(Breast.right.title))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                HStack {
                    side(.left, tint: style.tint)
                    Spacer()
                    side(.right, tint: style.tint)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
        }
    }

    private func side(_ breast: Breast, tint: Color) -> some View {
        Text(breast.title)
            .font(.footnote.bold())
            .frame(width: 76, height: 38)
            .glassEffect(breast == .right ? .regular.tint(tint) : .regular, in: .capsule)
    }
}
