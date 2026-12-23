import BabylogCore
import SwiftUI

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.iconStyle) private var iconStyle
    @Environment(\.colorScheme) private var colorScheme
    let baby: Baby

    @State private var window: WindowState
    @State private var measuredLayout: WindowLayout?
    @State private var timerBarLayout = TimerBarLayout()

    init(baby: Baby, initialNavigation: NavigationState = NavigationState()) {
        self.baby = baby
        _window = State(initialValue: WindowState(navigation: initialNavigation))
    }

    private var layout: WindowLayout { measuredLayout ?? .phone }

    var body: some View {
        @Bindable var window = window
        Group {
            switch measuredLayout?.mode {
            case nil:
                Color.clear
            case .phoneColumn, .centeredColumn:
                tabs(header: layout.usesSideRail ? .none : .babyHeader)
            case .wideTabs:
                tabs(header: .wideTabs)
            case .split(let homeWidth, let detailWidth):
                split(homeWidth: homeWidth, detailWidth: detailWidth)
            }
        }
        .background { WindowProbe { measuredLayout = $0 } }
        .overlay { sideRail }
        .environment(\.windowLayout, layout)
        .environment(window)
        .onChange(of: measuredLayout?.mode) { old, new in
            guard let old, let new else { return }
            window.navigation.transition(from: old, to: new)
            window.followOpenGoal(from: old, to: new)
        }
        .onChange(of: baby.id) {
            window.resetScrollOffsets()
        }
        .sheet(isPresented: $window.arrangingQuickActions) {
            QuickActionsEditor()
        }
        .sheet(item: $window.settingsSheet) { sheet in
            SettingsScreen(initialDestination: sheet.destination)
                .preferredColorScheme(colorScheme)
        }
        .sheet(isPresented: $window.addingBaby) {
            BabyEditorScreen(now: model.store.now)
        }
        .sheet(item: $window.goalEditor) { mode in
            GoalEditorSheet(mode: mode, now: model.store.now)
        }
        .sheet(item: $window.dataSheet, onDismiss: runDataSheetFollowUp) { sheet in
            switch sheet {
            case .highlight(let highlight):
                HighlightDetailSheet(highlight: highlight, baby: baby) { window.dataSheetFollowUp = $0 }
            case .acknowledgment(let then):
                IntelligenceAcknowledgmentSheet(baby: baby) { acknowledgeAI(then: then) }
            case .ask(let controller):
                AskSheet(baby: baby, controller: controller)
            }
        }
    }

    private func tabs(header: ScreenHeader) -> some View {
        let sharedTimer = layout.mode == .wideTabs ? nil : timerBarLayout
        return ZStack(alignment: .bottom) {
            TabView(selection: Binding(get: { window.navigation.selectedTab }, set: { window.navigation.selectTab($0) })) {
                Tab("Home", image: iconStyle.assetName(for: "ui-home"), value: AppSection.home) {
                    HomeScreen(baby: baby)
                        .measuresTabBarClearance()
                }
                Tab("Data", image: iconStyle.assetName(for: "ui-data"), value: AppSection.data) {
                    DataScreen(baby: baby)
                        .environment(sharedTimer)
                        .measuresTabBarClearance()
                }
                Tab("Growth", image: iconStyle.assetName(for: "ui-growth"), value: AppSection.growth) {
                    GrowthScreen(baby: baby)
                        .environment(sharedTimer)
                        .measuresTabBarClearance()
                }
            }

            if sharedTimer != nil {
                TimerBarOverlay()
                    .centeredColumn()
            }
        }
        .environment(\.screenHeader, header)
        .environment(timerBarLayout)
    }

    private func split(homeWidth: Double, detailWidth: Double) -> some View {
        let isFullScreen = window.navigation.isDetailFullScreen
        let homeEdge: HorizontalEdge = layout.homeEdge == .trailing ? .trailing : .leading
        let detailEdge: HorizontalEdge = homeEdge == .leading ? .trailing : .leading
        let windowWidth = homeWidth + detailWidth + (layout.sideRail?.width ?? 0)
        let scene: OutfitScene = window.navigation.splitDetail == .growth ? .growth : .data
        return HStack(spacing: 0) {
            if homeEdge == .leading && !isFullScreen {
                homePane(width: homeWidth, edge: homeEdge, windowWidth: windowWidth, scene: scene)
            }
            Group {
                switch window.navigation.splitDetail {
                case .data: DataScreen(baby: baby)
                case .growth: GrowthScreen(baby: baby)
                }
            }
            .measuresTabBarClearance()
            .environment(\.screenHeader, .detailSwitcher(Binding(get: { window.navigation.splitDetail }, set: { window.navigation.selectSplitDetail($0) }), rowWidth: detailWidth))
            .environment(\.outfitCanvas, OutfitCanvas(width: windowWidth, edge: detailEdge, scene: scene))
            .frame(maxWidth: .infinity)
            .gesture(PaneTouchObserver { window.touchInSplit(window.navigation.splitDetail.section) })
            if homeEdge == .trailing && !isFullScreen {
                homePane(width: homeWidth, edge: homeEdge, windowWidth: windowWidth, scene: scene)
            }
        }
        .overlay(alignment: .bottom) {
            TimerBarOverlay()
                .safeAreaPadding(detailEdge == .leading ? .leading : .trailing, detailWidth)
        }
        .environment(timerBarLayout)
    }

    private func homePane(width: Double, edge: HorizontalEdge, windowWidth: Double, scene: OutfitScene) -> some View {
        HomeScreen(baby: baby)
            .measuresTabBarClearance()
            .environment(\.screenHeader, .none)
            .environment(\.outfitCanvas, OutfitCanvas(width: windowWidth, edge: edge, scene: scene))
            .frame(width: width)
            .overlay(alignment: edge == .leading ? .trailing : .leading) {
                Rectangle()
                    .fill(Color(.separator))
                    .frame(width: 1)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            .gesture(PaneTouchObserver { window.touchInSplit(.home) })
            .transition(.move(edge: edge == .leading ? .leading : .trailing))
    }

    @ViewBuilder private var sideRail: some View {
        if let rail = measuredLayout?.sideRail {
            BabySideRail(baby: baby, edge: rail.edge)
                .frame(width: rail.width)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: rail.edge == .trailing ? .topTrailing : .topLeading)
                .ignoresSafeArea()
        }
    }

    private func acknowledgeAI(then next: DataSheetFollowUp?) {
        model.insights.recordAcknowledgment()
        window.dataSheetFollowUp = next
    }

    private func runDataSheetFollowUp() {
        guard let next = window.dataSheetFollowUp else { return }
        window.dataSheetFollowUp = nil
        switch next {
        case .feedingDetail(let kind): window.dataDetail = kind
        case .chart(let id): window.dataScrollTarget = id
        case .ask(let seed):
            window.dataSheet = model.insights.hasAcknowledgedAI
                ? .ask(model.makeAskController(for: baby, seedHighlight: seed))
                : .acknowledgment(then: .ask(seed: seed))
        }
    }
}

private struct WindowProbe: View {
    let onChange: (WindowLayout) -> Void

    var body: some View {
        Color.clear
            .onGeometryChange(for: WindowLayout.self) { proxy in
                let insets = proxy.safeAreaInsets
                return WindowLayout.resolve(
                    width: proxy.size.width + insets.leading + insets.trailing,
                    height: proxy.size.height + insets.top + insets.bottom,
                    leadingInset: insets.leading,
                    trailingInset: insets.trailing
                )
            } action: { layout in
                onChange(layout)
            }
            // The keyboard insets the bottom, even from behind a sheet, and must never change the layout.
            .ignoresSafeArea(.keyboard)
    }
}
