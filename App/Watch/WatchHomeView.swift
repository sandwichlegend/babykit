import BabylogCore
import BabylogWatchCore
import SwiftUI
import WatchKit

struct WatchHomeView: View {
    @Bindable var model: WatchAppModel

    var body: some View {
        NavigationStack(path: $model.path) {
            content
                .navigationDestination(for: WatchDestination.self) { destination in
                    switch destination {
                    case .timers: WatchTimersListView(model: model)
                    case .timer(let id): WatchTimerControlsView(model: model, entryID: id)
                    case .editor(let action, let initialBreast):
                        WatchEntryEditorView(model: model, action: action, initialBreast: initialBreast)
                    case .allActions: WatchAllActionsView(model: model)
                    }
                }
        }
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .babyPicker: WatchBabyPicker(model: model)
            case .chooseTimer(let timers): WatchChooseTimerSheet(model: model, timers: timers)
            case .continueOrStartNew(let ended, let startNew, let initialBreast):
                WatchContinueSheet(model: model, ended: ended, startNew: startNew, initialBreast: initialBreast)
            }
        }
        .alert(
            "Not saved",
            isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }),
            actions: { Button("OK", role: .cancel) {} },
            message: { Text(model.errorMessage ?? "") }
        )
    }

    @ViewBuilder
    private var content: some View {
        switch model.state.setup {
        case .needsPhoneSetup:
            WatchSetupMessage(
                symbol: "iphone",
                title: "Set up on iPhone",
                message: "Open BabyKit on your iPhone and set up your Family."
            )
        case .noBabies(let familyName):
            WatchSetupMessage(
                symbol: "person.badge.plus",
                title: "Add a Baby",
                message: "Add a Baby to \(familyName) on your iPhone."
            )
        case .ready:
            WatchPages(model: model)
        }
    }
}

private struct WatchSetupMessage: View {
    let symbol: String
    let title: LocalizedStringResource
    let message: String

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular, in: .circle)
                Text(title)
                    .font(.headline)
                Text(message)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 4)
        }
    }
}

private struct WatchPages: View {
    @Bindable var model: WatchAppModel
    @State private var bar = WatchBarReveal()
    /// The day the timeline is open on, counting back from today. `nil` while Home shows.
    @State private var openDay: Int?
    @State private var isTimelineClosing = false

    private var babies: [WatchBaby] { model.family?.babies ?? [] }

    var body: some View {
        ZStack {
            pager
                .allowsHitTesting(openDay == nil)
            if let openDay, let baby = model.selectedBaby, let family = model.family {
                timeline(for: baby, family: family, day: openDay)
            }
        }
        .navigationTitle("")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if let openDay, !isTimelineClosing {
                    WatchTimelineHeader(back: openDay) { isTimelineClosing = true }
                } else {
                    WatchBabyHeaderButton(babies: babies, selectedBaby: model.selectedBaby) {
                        if babies.count > 1 { model.sheet = .babyPicker }
                    }
                }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                bottomBarContent
                    .modifier(WatchBarRevealEffect(bar: bar, isSettled: barPage == model.page))
            }
        }
        .onChange(of: model.page) { closeTimeline() }
        .onChange(of: model.selectedBaby?.id) { closeTimeline() }
        .onChange(of: model.path) { closeTimeline() }
    }

    @ViewBuilder
    private var pager: some View {
        if babies.count > 1, let selectedID = model.selectedBaby?.id {
            let selection = Binding(
                get: { model.selectedBaby?.id ?? selectedID },
                set: { model.selectBaby($0) }
            )
            TabView(selection: selection) {
                ForEach(babies) { baby in
                    page(for: baby, isSelected: baby.id == selectedID)
                        .tag(baby.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
        } else {
            page(for: model.selectedBaby, isSelected: true)
        }
    }

    private func page(for baby: WatchBaby?, isSelected: Bool) -> some View {
        WatchBabyVerticalScroll(
            model: model,
            baby: baby,
            isSelected: isSelected,
            openDay: isSelected ? openDay : nil,
            openTimeline: { openDay = 0 },
            bar: bar
        )
    }

    private func timeline(for baby: WatchBaby, family: WatchFamilyState, day: Int) -> some View {
        GeometryReader { proxy in
            TimelineView(.periodic(from: .now, by: 60)) { context in
                WatchDayTimeline(
                    days: model.state.timeline(for: baby.id, now: context.date),
                    family: family,
                    onHome: model.state.homeSummaryItems(for: baby.id, now: context.date).reduce(into: []) { $0.formUnion($1.actions) },
                    nowHour: Calendar.current.clockHours(context.date),
                    size: proxy.size,
                    day: Binding(get: { openDay ?? day }, set: { openDay = $0 }),
                    isClosing: isTimelineClosing,
                    onClosed: closeTimeline
                )
            }
        }
        .ignoresSafeArea()
    }

    private func closeTimeline() {
        openDay = nil
        isTimelineClosing = false
    }

    /// The page whose buttons show: the nearest one while scrolling, which the model only follows once it lands.
    private var barPage: WatchPage { bar.page ?? model.page }

    @ViewBuilder
    private var bottomBarContent: some View {
        switch barPage {
        case .timer(let entryID):
            if let timer = model.state.activeTimers(for: model.selectedBaby?.id).first(where: { $0.entryID == entryID }) {
                WatchTimerBottomBarButtons(model: model, timer: timer)
            }
        case .action(let action):
            if let baby = model.selectedBaby, let family = model.family,
                let item = family.favorites(for: baby.id).first(where: { $0.action == action })
            {
                WatchActivityBottomBar(
                    model: model,
                    family: family,
                    baby: baby,
                    item: item,
                    style: family.style(for: action)
                )
            }
        case .summary, .allActions:
            EmptyView()
        }
    }
}

private struct WatchBabyVerticalScroll: View {
    @Bindable var model: WatchAppModel
    let baby: WatchBaby?
    let isSelected: Bool
    let openDay: Int?
    let openTimeline: () -> Void
    let bar: WatchBarReveal

    @State private var scrollPosition = ScrollPosition()
    /// The page nearest the middle of the screen. `nil` until the first layout.
    @State private var visiblePage: WatchPage?
    @State private var isScrolling = false
    /// A finger or the crown moves it, rather than a jump to a page the model already chose.
    @State private var isScrolledByHand = false
    @State private var progress = WatchScrollProgress()

    private var pages: [WatchPage] { model.verticalPages(for: baby) }

    /// Each page's scroll offset when it rests centered.
    private var stops: [CGFloat] {
        Self.pageCenters(heights: pages.map { Self.rowHeight(for: $0, canvasHeight: Self.screenHeight) }, gap: Self.gap)
    }

    private static let gap: CGFloat = 6
    private static var screenHeight: CGFloat { WKInterfaceDevice.current().screenBounds.height }

    private var currentActivePage: WatchPage {
        if let visiblePage, pages.contains(visiblePage) { return visiblePage }
        if isSelected, pages.contains(model.page) { return model.page }
        return pages.first ?? .allActions
    }

    private var isActivelySwitching: Bool {
        isScrolling
    }

    var body: some View {
        GeometryReader { proxy in
            let height = Self.screenHeight
            let heights = pages.map { Self.rowHeight(for: $0, canvasHeight: height) }
            let stops = self.stops
            let home = pages.firstIndex(of: .summary)
            let topMargin = max(0, (height - (heights.first ?? 89)) / 2)
            let bottomMargin = max(0, (height - (heights.last ?? 89)) / 2)

            ZStack {
                WatchPagesBackdrop(
                    model: model, baby: baby, progress: progress, tints: pages.map(tint), home: home, size: proxy.size, openDay: openDay
                )

                ScrollView(.vertical) {
                    // Not lazy: a lazy stack guesses the heights it hasn't built, so a jump from Home would miss its page.
                    VStack(spacing: Self.gap) {
                        ForEach(Array(pages.enumerated()), id: \.element) { index, page in
                            rowContent(for: page, scale: proxy.size.width / 208)
                                .frame(maxWidth: .infinity)
                                .frame(height: heights[index])
                                .modifier(WatchPageTransition(isHome: page == .summary, screenHeight: height))
                                .opacity(page == currentActivePage || isActivelySwitching ? 1 : 0)
                                .animation(.easeOut(duration: isActivelySwitching ? 0.08 : 0.18), value: isActivelySwitching)
                        }
                    }
                    .padding(.top, topMargin)
                    .padding(.bottom, bottomMargin)
                }
                .scrollTargetBehavior(WatchPageStops(stops: stops, home: home))
                .scrollPosition($scrollPosition)
                .scrollIndicators(openDay == nil ? .automatic : .hidden, axes: .vertical)
                .scrollDisabled(openDay != nil)
                // The system's blur under the Baby's name would smudge Home's top line.
                .scrollEdgeEffectHidden(true, for: .all)
                .accessibilityHidden(openDay != nil)
                .ignoresSafeArea()
                .onScrollPhaseChange { _, newPhase in
                    let moving = newPhase != .idle
                    isScrolledByHand = moving && newPhase != .animating
                    if isScrolling != moving {
                        isScrolling = moving
                    }
                    if !moving, isSelected, let visiblePage, pages.contains(visiblePage), model.page != visiblePage {
                        commitPage(visiblePage)
                    }
                }
                .onScrollGeometryChange(for: CGFloat.self) { geo in
                    let offset = geo.contentOffset.y + geo.contentInsets.top
                    return Self.fractionalProgress(for: offset, centers: stops)
                } action: { _, value in
                    progress.value = value
                    let nearest = Int(value.rounded())
                    guard pages.indices.contains(nearest) else { return }
                    if visiblePage != pages[nearest] { visiblePage = pages[nearest] }
                    guard isSelected else { return }
                    let distance = abs(Double(value) - Double(nearest))
                    bar.show(pages[nearest], distance: distance)
                    // The buttons work from here on, so the model has to be on their page before one is tapped.
                    if isScrolledByHand, distance < WatchBarReveal.landed { commitPage(pages[nearest]) }
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            syncFromModel()
        }
        .onChange(of: visiblePage) { _, next in
            guard isSelected, let next, pages.contains(next) else { return }
            if !isScrolling { commitPage(next) }
        }
        .onChange(of: pages) { _, _ in
            syncFromModel()
        }
        .onChange(of: model.page) { _, next in
            guard isSelected, pages.contains(next), visiblePage != next else { return }
            withAnimation(.easeInOut(duration: 0.45)) {
                scroll(to: next)
            }
        }
        .onChange(of: isSelected) { _, selected in
            if selected {
                syncFromModel()
            }
        }
    }

    private static func rowHeight(for page: WatchPage, canvasHeight: CGFloat) -> CGFloat {
        page == .summary ? canvasHeight : max(78, (canvasHeight * 0.40).rounded())
    }

    private static func pageCenters(heights: [CGFloat], gap: CGFloat) -> [CGFloat] {
        var centers: [CGFloat] = []
        centers.reserveCapacity(heights.count)
        var y: CGFloat = 0
        for index in heights.indices {
            if index > 0 {
                y += (heights[index - 1] + heights[index]) / 2 + gap
            }
            centers.append(y)
        }
        return centers
    }

    private static func fractionalProgress(for offset: CGFloat, centers: [CGFloat]) -> CGFloat {
        guard centers.count > 1 else { return 0 }
        if offset <= centers[0] { return 0 }
        if offset >= centers[centers.count - 1] { return CGFloat(centers.count - 1) }
        for index in 0..<(centers.count - 1) {
            let lower = centers[index]
            let upper = centers[index + 1]
            if offset <= upper {
                let span = max(1, upper - lower)
                return CGFloat(index) + (offset - lower) / span
            }
        }
        return CGFloat(centers.count - 1)
    }

    private func scroll(to page: WatchPage) {
        guard let index = pages.firstIndex(of: page) else { return }
        scrollPosition.scrollTo(y: stops[index])
    }

    private func commitPage(_ next: WatchPage) {
        if model.page != next {
            model.page = next
        }
    }

    private func syncFromModel() {
        let target: WatchPage =
            if isSelected, pages.contains(model.page) {
                model.page
            } else {
                pages.first ?? .allActions
            }
        let targetIndex = CGFloat(pages.firstIndex(of: target) ?? 0)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            scroll(to: target)
            progress.value = targetIndex
            visiblePage = target
        }
        if isSelected { bar.show(target, distance: 0) }
    }

    private static let summaryTint = Color(red: 107 / 255, green: 124 / 255, blue: 177 / 255)

    private func tint(for page: WatchPage) -> Color {
        switch page {
        case .timer(let entryID):
            model.state.activeTimers(for: baby?.id).first(where: { $0.entryID == entryID })?.style(in: model.family).tint ?? .teal
        case .summary:
            Self.summaryTint
        case .action(let action):
            model.family?.style(for: action).tint ?? .teal
        case .allActions:
            .teal
        }
    }

    @ViewBuilder
    private func rowContent(for page: WatchPage, scale: CGFloat) -> some View {
        switch page {
        case .timer(let entryID):
            if let timer = model.state.activeTimers(for: baby?.id).first(where: { $0.entryID == entryID }) {
                WatchTimerSummaryRow(timer: timer, style: timer.style(in: model.family)) {
                    model.openTimerDetails(timer.entryID)
                }
            } else {
                WatchAllActionsSummaryRow(rejectedCount: model.state.rejectedActions.count) {
                    model.path.append(.allActions)
                }
            }
        case .summary:
            if let baby, let family = model.family {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    WatchHomePage(
                        items: model.state.homeSummaryItems(for: baby.id, now: context.date),
                        family: family,
                        now: context.date,
                        staleSince: model.isStale(at: context.date) ? model.state.lastUpdated : nil,
                        scale: scale,
                        open: { model.openFromSummary(action: $0.action, reading: $0.reading) },
                        openTimeline: openTimeline
                    )
                }
            } else {
                WatchAllActionsSummaryRow(rejectedCount: model.state.rejectedActions.count) {
                    model.path.append(.allActions)
                }
            }
        case .action(let action):
            if let baby, let family = model.family,
                let item = family.favorites(for: baby.id).first(where: { $0.action == action })
            {
                WatchActivitySummaryRow(
                    family: family,
                    baby: baby,
                    item: item,
                    style: family.style(for: action),
                    onTap: { model.tap(action) }
                )
            } else {
                WatchAllActionsSummaryRow(rejectedCount: model.state.rejectedActions.count) {
                    model.path.append(.allActions)
                }
            }
        case .allActions:
            WatchAllActionsSummaryRow(rejectedCount: model.state.rejectedActions.count) {
                model.path.append(.allActions)
            }
        }
    }
}

/// Rests the scroll with a page centered. Home is taller than the other pages, which view-aligned scrolling rests off center.
private struct WatchPageStops: ScrollTargetBehavior {
    let stops: [CGFloat]
    let home: Int?

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let from = nearest(to: context.originalTarget.rect.minY)
        var to = nearest(to: target.rect.minY)
        // A light flick still turns the page.
        if to == from, abs(context.velocity.dy) > 60 { to += context.velocity.dy > 0 ? 1 : -1 }
        to = min(max(to, from - 3), from + 3)
        // A long fling stops at Home rather than flying past it.
        if let home, (from < home && to > home) || (from > home && to < home) { to = home }
        target.rect.origin.y = stops[min(max(to, 0), stops.count - 1)]
    }

    private func nearest(to offset: CGFloat) -> Int {
        stops.indices.min { abs(stops[$0] - offset) < abs(stops[$1] - offset) } ?? 0
    }
}

/// Where the scroll is, counted in pages. Only the backdrop reads it, so the pages don't rebuild on every frame.
@MainActor @Observable
private final class WatchScrollProgress {
    var value: CGFloat = 0
}

/// Which page's buttons the bottom bar shows, and how much of them, following the scroll instead of waiting for it to stop.
@MainActor @Observable
private final class WatchBarReveal {
    /// Pages from rest at which the buttons are fully shown and take taps.
    static let landed = 0.12

    private(set) var page: WatchPage?
    /// 0 hidden, 1 fully shown.
    private(set) var amount = 1.0

    func show(_ next: WatchPage, distance: Double) {
        // Hidden before the halfway point, where the next page's buttons take over.
        let shown = 1 - WatchHomeLook.ramp(distance, Self.landed, 0.36)
        if page != next { page = next }
        if amount != shown { amount = shown }
    }
}

private struct WatchBarRevealEffect: ViewModifier {
    let bar: WatchBarReveal
    let isSettled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(reduceMotion ? 1 : 0.6 + 0.4 * bar.amount)
            .offset(y: reduceMotion ? 0 : (1 - bar.amount) * 16)
            .opacity(bar.amount)
            .allowsHitTesting(isSettled && bar.amount == 1)
    }
}

/// Home's chart and colors while Home shows, turning into the glow of whichever page it scrolls to.
private struct WatchPagesBackdrop: View {
    let model: WatchAppModel
    let baby: WatchBaby?
    let progress: WatchScrollProgress
    let tints: [Color]
    let home: Int?
    let size: CGSize
    let openDay: Int?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            WatchPagesBackdropLayers(
                categoryTints: model.family?.categoryTints ?? [:],
                days: baby.map { model.state.timeline(for: $0.id, now: context.date) } ?? [],
                shown: baby.map { model.state.homeSummaryItems(for: $0.id, now: context.date) }?.reduce(into: []) { $0.formUnion($1.actions) } ?? [],
                nowHour: Calendar.current.clockHours(context.date),
                progress: progress, tints: tints, home: home, size: size, openDay: openDay
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct WatchPagesBackdropLayers: View {
    let categoryTints: [QuickAction: Color]
    let days: [WatchTimelineDay]
    let shown: Set<QuickAction>
    let nowHour: Double
    let progress: WatchScrollProgress
    let tints: [Color]
    let home: Int?
    let size: CGSize
    let openDay: Int?
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let away = home.map { Double(progress.value) - Double($0) } ?? 1
        ZStack {
            glows
            WatchHomeWash()
                .opacity((1 - WatchHomeLook.ramp(abs(away), 0.1, 0.8)) * (isLuminanceReduced ? 0.35 : 1))
            WatchHomePatterns(categoryTints: categoryTints, days: days, shown: shown, nowHour: nowHour, size: size, away: away, openDay: openDay)
        }
    }

    /// The page's glow lifts off as the next one's rises under it, instead of one color blending through gray to the other.
    private var glows: some View {
        let place = min(max(Double(progress.value), 0), Double(max(0, tints.count - 1)))
        let lower = Int(place)
        let part = place - Double(lower)
        return ZStack {
            Color.black
            if tints.indices.contains(lower) {
                WatchGlow(tint: tints[lower], swell: part, lift: reduceMotion ? 0 : part * 0.6)
                    .opacity(1 - WatchHomeLook.ramp(part, 0.1, 0.85))
            }
            if part > 0, tints.indices.contains(lower + 1) {
                WatchGlow(tint: tints[lower + 1], swell: 1 - part, lift: reduceMotion ? 0 : (part - 1) * 0.35)
                    .opacity(WatchHomeLook.ramp(part, 0.05, 0.7))
            }
        }
    }
}

private struct WatchPageTransition: ViewModifier {
    let isHome: Bool
    let screenHeight: CGFloat

    func body(content: Content) -> some View {
        if isHome {
            // Home fills the screen, so it drifts at half speed and clears early rather than sliding under the Baby's name.
            content.visualEffect { [screenHeight] view, proxy in
                let away = (proxy.frame(in: .scrollView).midY - screenHeight / 2) / max(1, screenHeight)
                return view.opacity(1 - WatchHomeLook.ramp(abs(away), 0.03, 0.3)).offset(y: -away * screenHeight * 0.55)
            }
        } else {
            // The page's own parts move and fade, each in its turn. See `WatchPagePart`.
            content.coordinateSpace(.named(WatchPagePart.page))
        }
    }
}

/// One line of an activity or timer page. While the page scrolls the lines spread apart, the one in front going first,
/// like the days of Home's chart do, and they close up again as the page lands.
private struct WatchPagePart: ViewModifier {
    enum Place {
        /// The big icon, which also turns and grows into place.
        case glyph
        case top, middle, bottom
    }

    nonisolated static let page = "watchPage"
    let place: Place
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let screenHeight = WKInterfaceDevice.current().screenBounds.height
        content.visualEffect { [place, reduceMotion] view, proxy in
            // The page's place, not this line's: 0 at rest, 1 a page below, -1 a page above.
            let top = proxy.frame(in: .scrollView).midY - proxy.frame(in: .named(Self.page)).midY
            let height = proxy.bounds(of: .named(Self.page))?.height ?? screenHeight * 0.4
            let away = Double((top + height / 2 - screenHeight / 2) / max(1, height))
            let motion = Self.motion(of: place)
            // Lines only ever move away from each other: on the way up the first leads, on the way down the last trails.
            let drift = away < 0 ? away * motion.above : away * motion.below
            let arrived = 1 - WatchHomeLook.ramp(abs(away), 0.02, 0.8)
            let isGlyph = place == .glyph && !reduceMotion
            return view
                .scaleEffect(isGlyph ? 0.55 + 0.45 * arrived : 1)
                .rotationEffect(.degrees(isGlyph ? max(-1, min(1, away)) * 24 : 0))
                .offset(y: reduceMotion ? 0 : drift)
                .opacity(1 - WatchHomeLook.ramp(abs(away), motion.fade.lowerBound, motion.fade.upperBound))
        }
    }

    nonisolated private static func motion(of place: Place) -> (above: Double, below: Double, fade: ClosedRange<Double>) {
        switch place {
        case .glyph, .top: (58, 6, 0.2...1.1)
        case .middle: (30, 30, 0.12...0.85)
        case .bottom: (6, 58, 0.05...0.6)
        }
    }
}

extension View {
    fileprivate func pagePart(_ place: WatchPagePart.Place) -> some View {
        modifier(WatchPagePart(place: place))
    }
}

private struct WatchTimelineHeader: View {
    /// Days before today.
    let back: Int
    let close: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .contentShape(.circle.inset(by: -7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close timeline")
            Text(verbatim: title)
                .font(.headline.weight(.semibold))
                .contentTransition(.numericText())
                .fixedSize()
        }
        .foregroundStyle(.white)
        .animation(.snappy, value: back)
    }

    private var title: String {
        guard back > 0, let day = Calendar.current.date(byAdding: .day, value: -back, to: .now) else { return String(localized: "Today") }
        return day.formatted(.dateTime.weekday(.abbreviated).day())
    }
}

private struct WatchBabyHeaderButton: View {
    let babies: [WatchBaby]
    let selectedBaby: WatchBaby?
    let action: () -> Void

    private var index: Int? {
        guard let selectedBaby else { return nil }
        return babies.firstIndex { $0.id == selectedBaby.id }
    }

    private var hasPrevious: Bool {
        guard let index else { return false }
        return index > 0
    }

    private var hasNext: Bool {
        guard let index else { return false }
        return index < babies.count - 1
    }

    var body: some View {
        if babies.count > 1 {
            Button(action: action) {
                headerLabel
                    .padding(.vertical, 4)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityText)
        } else {
            headerLabel
                .accessibilityLabel(accessibilityText)
        }
    }

    private var headerLabel: some View {
        HStack(spacing: 4) {
            if hasPrevious {
                Image(systemName: "chevron.left")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(selectedBaby?.name ?? "BabyKit")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            if hasNext {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var accessibilityText: String {
        let name = selectedBaby?.name ?? "BabyKit"
        guard babies.count > 1, let index else { return name }
        return "\(name), \(index + 1) of \(babies.count). Swipe left or right or tap to switch."
    }
}

/// Restrained bottom-up glow matching Apple's watchOS 27 Workout screen (~24% accent luminance at the bottom edge),
/// keeping the top pure black so the glyph and primary glass control carry the visual weight.
struct WatchBackdrop: View {
    let tint: Color

    var body: some View {
        ZStack {
            Color.black
            WatchGlow(tint: tint)
        }
        .ignoresSafeArea()
    }
}

private struct WatchGlow: View {
    let tint: Color
    /// 0 at rest. Brightens toward 1 while its page scrolls by.
    var swell = 0.0
    /// How far up the screen the light has risen, in screen heights. Moving the light rather than the view leaves no edge.
    var lift = 0.0

    var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: tint.opacity(0.04), location: 0.44),
                    .init(color: tint.opacity(0.14), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .opacity(1 - min(1, abs(lift)))
            RadialGradient(
                colors: [tint.opacity(0.16 + 0.3 * swell), .clear],
                center: UnitPoint(x: 0.5, y: 1 - lift),
                startRadius: 4,
                endRadius: 160 + 60 * swell
            )
        }
    }
}

private struct WatchTimerSummaryRow: View {
    let timer: WatchTimerSummary
    let style: KindStyle
    let onTap: () -> Void
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    private var smallScreen: Bool { WKInterfaceDevice.current().screenBounds.height < 220 }

    private var statusLabel: LocalizedStringResource {
        timer.sideTitle ?? "Options"
    }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 2) {
                HStack(spacing: 5) {
                    WatchAnimatedTimerGlyph(
                        kind: timer.kind,
                        style: style,
                        size: smallScreen ? 16 : 18,
                        animating: !isLuminanceReduced
                    )
                    Text(style.watchTitle)
                        .font(.system(.footnote, design: .default, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if timer.isPendingOnWatch {
                        Image(systemName: "applewatch")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Saved on Watch")
                    }
                }
                .pagePart(.top)
                WatchElapsedText(timer: timer)
                    .font(.system(size: smallScreen ? 30 : 34, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .pagePart(.middle)
                HStack(spacing: 3) {
                    Text(statusLabel)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .pagePart(.bottom)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Open timer options"))
    }
}

private struct WatchActivitySummaryRow: View {
    let family: WatchFamilyState
    let baby: WatchBaby
    let item: WatchFavoriteItem
    let style: KindStyle
    let onTap: () -> Void

    private var smallScreen: Bool { WKInterfaceDevice.current().screenBounds.height < 220 }

    private var subtitle: String? {
        switch item.action {
        case .breastfeed:
            return String(localized: "Next: \(baby.suggestedBreastSide.title)")
        case .pumping:
            return family.loggingStyle[.pumping] == .moment ? String(localized: "Log Both") : String(localized: "Both")
        case .bottle:
            return item.previewDetail
        case .dose:
            guard let amount = item.previewDetail else { return nil }
            return "\(baby.name) · \(amount)"
        case .diaper, .sleep, .custom, .measurement, .note:
            return nil
        }
    }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 3) {
                KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: smallScreen ? 38 : 44)
                    .accessibilityHidden(true)
                    .pagePart(.glyph)
                Text(style.watchTitle)
                    .font(.system(.headline, design: .default, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .pagePart(.middle)
                Group {
                    if let subtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    } else {
                        Text(" ")
                            .font(.footnote)
                            .hidden()
                    }
                }
                .padding(.top, -1)
                .pagePart(.bottom)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Edit \(style.watchTitle)"))
    }
}

private struct WatchAllActionsSummaryRow: View {
    var rejectedCount: Int = 0
    let onTap: () -> Void
    private var smallScreen: Bool { WKInterfaceDevice.current().screenBounds.height < 220 }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 4) {
                Image(systemName: rejectedCount > 0 ? "exclamationmark.triangle.fill" : "square.grid.2x2")
                    .font(.system(size: smallScreen ? 30 : 34, weight: .semibold))
                    .foregroundStyle(rejectedCount > 0 ? .orange : .teal)
                    .accessibilityHidden(true)
                    .pagePart(.glyph)
                Text("All actions")
                    .font(.system(.headline, design: .default, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .pagePart(.middle)
                Text(rejectedCount > 0 ? "\(rejectedCount) not saved" : "Tap to browse")
                    .font(.footnote)
                    .foregroundStyle(rejectedCount > 0 ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .pagePart(.bottom)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct WatchActivityBottomBar: View {
    let model: WatchAppModel
    let family: WatchFamilyState
    let baby: WatchBaby
    let item: WatchFavoriteItem
    let style: KindStyle

    var body: some View {
        switch item.action {
        case .breastfeed:
            sideBarButton(.left)
            Spacer()
            sideBarButton(.right)
        case .pumping:
            let isMoment = family.loggingStyle[.pumping] == .moment
            centeredPrimary(
                symbol: isMoment ? "plus" : "play.fill",
                darkGlyph: false,
                accessibilityLabel: isMoment ? Text("Log Pumping") : Text("Start Pumping")
            ) {
                model.tap(.pumping)
            }
        case .sleep:
            centeredPrimary(
                symbol: "play.fill",
                darkGlyph: false,
                accessibilityLabel: Text("Start Sleep")
            ) {
                model.tap(.sleep)
            }
        case .custom(let id):
            let isTimed = family.category(id)?.mode == .timed && family.loggingStyle[.custom(id)] == .timer
            centeredPrimary(
                symbol: isTimed ? "play.fill" : "plus",
                darkGlyph: false,
                accessibilityLabel: isTimed ? Text("Start") : Text("Log")
            ) {
                model.tap(item.action)
            }
        case .bottle:
            centeredPrimary(
                symbol: "plus",
                darkGlyph: true,
                accessibilityLabel: Text("Log Bottle feed")
            ) {
                model.tap(.bottle)
            }
        case .diaper:
            centeredPrimary(
                symbol: "plus",
                darkGlyph: true,
                accessibilityLabel: Text("Log Diaper change")
            ) {
                model.tap(.diaper)
            }
        case .dose, .measurement, .note:
            centeredPrimary(
                symbol: "plus",
                darkGlyph: false,
                accessibilityLabel: Text("Log \(style.watchTitle)")
            ) {
                model.tap(item.action)
            }
        }
    }

    @ViewBuilder
    private func centeredPrimary(
        symbol: String,
        darkGlyph: Bool,
        accessibilityLabel: Text,
        action: @escaping () -> Void
    ) -> some View {
        Spacer()
        Button(action: action) {
            Image(systemName: symbol)
                .font(symbol == "plus" ? .title3.weight(.bold) : .body.weight(.semibold))
                .foregroundStyle(darkGlyph ? .black : .white)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .tint(style.tint)
        .accessibilityLabel(accessibilityLabel)
        Spacer()
    }

    @ViewBuilder
    private func sideBarButton(_ side: Breast) -> some View {
        let isSuggested = baby.suggestedBreastSide == side
        Button {
            model.tap(.breastfeed, initialBreast: side)
        } label: {
            Text(side.title)
                .font(.footnote.weight(isSuggested ? .bold : .semibold))
                .foregroundStyle(.white)
                .frame(width: 76, height: 38)
                .glassEffect(
                    isSuggested ? .regular.tint(style.tint).interactive() : .regular.interactive(),
                    in: .capsule
                )
        }
        .buttonStyle(.plain)
    }
}

private struct WatchGlyph: View {
    let asset: String?
    let symbol: String
    let tint: Color
    var size: CGFloat = 22

    var body: some View {
        KindIcon(asset: asset, symbol: symbol, tint: tint, size: size)
            .frame(width: max(size, 26), height: max(size, 26))
            .accessibilityHidden(true)
    }
}

private struct WatchTimerRow: View {
    let timer: WatchTimerSummary
    let style: KindStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 14)
                Text(style.watchTitle)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(style.tint)
                    .lineLimit(1)
            }
            WatchElapsedText(timer: timer)
                .font(.system(.title2, design: .rounded, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            WatchTimerStatus(timer: timer)
                .font(.caption2)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct WatchTimerStatus: View {
    let timer: WatchTimerSummary

    var body: some View {
        if timer.sideTitle != nil || timer.isPendingOnWatch {
            HStack(spacing: 4) {
                if let side = timer.sideTitle {
                    Text(side).foregroundStyle(.secondary)
                }
                if timer.isPendingOnWatch {
                    Image(systemName: "applewatch").foregroundStyle(.orange)
                        .accessibilityLabel("Saved on Watch")
                }
            }
            .lineLimit(1)
        }
    }
}

private struct WatchRejectedRow: View {
    let model: WatchAppModel
    let action: WatchPendingAction

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(action.displayTitle).font(.headline)
            if case .rejected(let reason) = action.deliveryState {
                Text(reason.explanation).font(.footnote).foregroundStyle(.secondary)
            }
            Button("Dismiss") { model.dismissRejected(action.actionID) }
        }
    }
}

private struct WatchAllActionsListContent: View {
    let model: WatchAppModel

    var body: some View {
        let state = model.state
        List {
            if model.selectedBaby == nil {
                Button {
                    model.sheet = .babyPicker
                } label: {
                    Label("Choose a Baby", systemImage: "person.crop.circle.badge.questionmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            }
            if !state.rejectedActions.isEmpty {
                Section("Not saved") {
                    ForEach(state.rejectedActions) { action in
                        WatchRejectedRow(model: model, action: action)
                    }
                }
            }
            if let family = model.family {
                ForEach(family.allActions, id: \.self) { action in
                    let style = family.style(for: action)
                    Button {
                        model.tap(action)
                    } label: {
                        HStack(spacing: 10) {
                            WatchGlyph(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 22)
                            Text(style.watchTitle)
                                .font(.system(.body, design: .default, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                        }
                    }
                }
            }
            if !state.awaitingPhone.isEmpty || (state.isStale && state.lastUpdated != nil) {
                Section {} footer: {
                    if !state.awaitingPhone.isEmpty {
                        Label("Saved on Watch · \(state.awaitingPhone.count)", systemImage: "applewatch")
                            .foregroundStyle(.orange)
                    }
                    if state.isStale, let lastUpdated = state.lastUpdated {
                        Text("Last update from iPhone \(Text(lastUpdated, style: .relative)) ago")
                    }
                }
            }
        }
    }
}

struct WatchAllActionsView: View {
    let model: WatchAppModel

    var body: some View {
        WatchAllActionsListContent(model: model)
            .navigationTitle("All actions")
    }
}

struct WatchTimersListView: View {
    let model: WatchAppModel

    var body: some View {
        let timers = model.state.activeTimers(for: model.state.selectedBabyID)
        List {
            if timers.isEmpty {
                Text("No timers running.").foregroundStyle(.secondary)
            }
            ForEach(timers) { timer in
                Button { model.openTimerDetails(timer.entryID) } label: {
                    WatchTimerRow(timer: timer, style: timer.style(in: model.family))
                }
            }
        }
        .navigationTitle("Timers")
    }
}

private struct WatchBabyPicker: View {
    let model: WatchAppModel

    var body: some View {
        List {
            Section {
                ForEach(model.family?.babies ?? []) { baby in
                    Button {
                        model.selectBaby(baby.id)
                    } label: {
                        HStack {
                            Text(baby.avatarEmoji ?? "👶")
                            Text(baby.name)
                            Spacer()
                            if baby.id == model.state.selectedBabyID {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                }
            } header: {
                Text("Log for")
            }
        }
    }
}

private struct WatchChooseTimerSheet: View {
    let model: WatchAppModel
    let timers: [WatchTimerSummary]

    var body: some View {
        List {
            Section("Which timer?") {
                ForEach(timers.sorted { $0.startedAt < $1.startedAt }) { timer in
                    Button {
                        model.sheet = nil
                        model.openTimerDetails(timer.entryID)
                    } label: {
                        VStack(alignment: .leading) {
                            WatchTimerRow(timer: timer, style: timer.style(in: model.family))
                            Text("Started \(timer.startedAt.formatted(date: .omitted, time: .shortened)) by \(timer.loggedByName)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

/// Offered for 30 minutes after a timed Breastfeed or Pumping session ends. Continue adds a Side to that same Entry
/// and leaves the break out of its time. Start new leaves it alone.
private struct WatchContinueSheet: View {
    let model: WatchAppModel
    let ended: WatchContinuableSummary
    let startNew: WatchTapOutcome
    var initialBreast: Breast? = nil

    var body: some View {
        List {
            Section {
                Text("\(Text(ended.kind.style.title)) ended \(Text(ended.endedAt, style: .relative)) ago.")
                    .font(.footnote)
            }
            Section("Continue on") {
                if ended.kind == .breastfeed {
                    ForEach(Breast.allCases, id: \.self) { breast in
                        Button(breast.title) { model.continueBreastfeed(ended, on: breast) }
                    }
                } else {
                    ForEach([PumpingBreast.left, .both, .right], id: \.self) { breast in
                        Button(breast.title) { model.continuePumping(ended, on: breast) }
                    }
                }
            }
            Section {
                Button("Start new") { model.startNew(startNew, initialBreast: initialBreast) }
            }
        }
    }
}
