import BabylogCore
import Testing

@Suite("Window layout")
struct WindowLayoutTests {
    struct Window: CustomTestStringConvertible, Sendable {
        let name: String
        let width: Double
        let height: Double
        var rail: Double = 0
        let mode: WindowLayoutMode
        var railEdge: SideRailEdge?

        var testDescription: String { "\(name) \(Int(width))×\(Int(height)) rail \(Int(rail))" }
    }

    static let duo: [Window] = [
        Window(name: "Duo outer", width: 466, height: 678, rail: 84, mode: .phoneColumn, railEdge: .trailing),
        Window(name: "Duo inner upright", width: 669, height: 951, mode: .centeredColumn(maxWidth: 640)),
        Window(name: "Duo inner sideways", width: 951, height: 669, rail: 84, mode: .split(homeWidth: 391.5, detailWidth: 475.5), railEdge: .trailing),
    ]

    static let iPhones: [Window] = [
        Window(name: "iPhone SE", width: 375, height: 667, mode: .phoneColumn),
        Window(name: "iPhone 13 mini", width: 375, height: 812, mode: .phoneColumn),
        Window(name: "iPhone 17", width: 393, height: 852, mode: .phoneColumn),
        Window(name: "iPhone 16 Pro Max", width: 430, height: 932, mode: .phoneColumn),
        Window(name: "iPhone 17 Pro Max", width: 440, height: 956, mode: .phoneColumn),
        Window(name: "Pro Max landscape", width: 932, height: 430, mode: .centeredColumn(maxWidth: 640)),
        Window(name: "Pro Max landscape, notch inset", width: 932, height: 430, rail: 59, mode: .centeredColumn(maxWidth: 640)),
    ]

    static let iPads: [Window] = [
        Window(name: "iPad mini portrait", width: 744, height: 1133, mode: .wideTabs),
        Window(name: "iPad mini landscape", width: 1133, height: 744, mode: .wideTabs),
        Window(name: "iPad A16 portrait", width: 820, height: 1180, mode: .wideTabs),
        Window(name: "iPad A16 landscape", width: 1180, height: 820, mode: .wideTabs),
        Window(name: "iPad 11\" portrait", width: 834, height: 1194, mode: .wideTabs),
        Window(name: "iPad 11\" landscape", width: 1194, height: 834, mode: .wideTabs),
        Window(name: "iPad Air 11\" M2+ portrait", width: 834, height: 1210, mode: .wideTabs),
        Window(name: "iPad Air 11\" M2+ landscape", width: 1210, height: 834, mode: .wideTabs),
        Window(name: "iPad 12.9\" portrait", width: 1024, height: 1366, mode: .wideTabs),
        Window(name: "iPad 12.9\" landscape", width: 1366, height: 1024, mode: .wideTabs),
        Window(name: "iPad 13\" portrait", width: 1032, height: 1376, mode: .wideTabs),
        Window(name: "iPad 13\" landscape", width: 1376, height: 1032, mode: .wideTabs),
    ]

    static let splitView: [Window] = [
        Window(name: "Split View mini slim", width: 320, height: 744, mode: .phoneColumn),
        Window(name: "Split View 11\" slim", width: 375, height: 834, mode: .phoneColumn),
        Window(name: "Split View 12.9\" slim", width: 375, height: 1024, mode: .phoneColumn),
        Window(name: "Split View 11\" half", width: 412, height: 1194, mode: .phoneColumn),
        Window(name: "Split View 12.9\" half", width: 507, height: 1366, mode: .phoneColumn),
        Window(name: "Split View 11\" two thirds", width: 592, height: 834, mode: .phoneColumn),
        Window(name: "Split View 12.9\" half landscape", width: 678, height: 1024, mode: .centeredColumn(maxWidth: 640)),
        Window(name: "Split View 11\" wide", width: 782, height: 834, mode: .wideTabs),
        Window(name: "Split View 12.9\" wide", width: 898, height: 1024, mode: .wideTabs),
    ]

    static let stageManager: [Window] = [
        Window(name: "Stage Manager narrow", width: 480, height: 760, mode: .phoneColumn),
        Window(name: "Stage Manager upright", width: 700, height: 900, mode: .centeredColumn(maxWidth: 640)),
        Window(name: "Stage Manager short", width: 860, height: 560, mode: .centeredColumn(maxWidth: 640)),
        Window(name: "Stage Manager wide", width: 860, height: 640, mode: .wideTabs),
        Window(name: "Stage Manager at both floors", width: 744, height: 600, mode: .wideTabs),
        Window(name: "Stage Manager a point too short", width: 744, height: 599, mode: .centeredColumn(maxWidth: 640)),
        Window(name: "Stage Manager a point too narrow", width: 743, height: 600, mode: .centeredColumn(maxWidth: 640)),
    ]

    @Test("Each window gets its layout and side rail", arguments: duo + iPhones + iPads + splitView + stageManager)
    func resolves(_ window: Window) {
        let layout = WindowLayout.resolve(width: window.width, height: window.height, sideRailWidth: window.rail)
        #expect(layout.mode == window.mode)
        #expect(layout.sideRail?.edge == window.railEdge)
        #expect(layout.sideRail.map(\.width) == (window.railEdge == nil ? nil : window.rail))
        #expect(layout.usesSideRail == (window.railEdge != nil))
    }

    @Test("Only the centered column caps its width")
    func centeredMaxWidth() {
        #expect(WindowLayout.resolve(width: 669, height: 951).centeredMaxWidth == 640)
        #expect(WindowLayout.resolve(width: 393, height: 852).centeredMaxWidth == nil)
        #expect(WindowLayout.resolve(width: 1133, height: 744).centeredMaxWidth == nil)
        #expect(WindowLayout.resolve(width: 951, height: 669, sideRailWidth: 84).mode.isSplit)
        #expect(!WindowLayout.resolve(width: 1133, height: 744).mode.isSplit)
    }

    @Test("A rail on the leading side is used there, and the wider inset wins")
    func railEdge() {
        let leading = WindowLayout.resolve(width: 951, height: 669, leadingInset: 84)
        #expect(leading.sideRail == SideRailPlacement(edge: .leading, width: 84))
        #expect(leading.mode == .split(homeWidth: 391.5, detailWidth: 475.5))

        let both = WindowLayout.resolve(width: 951, height: 669, leadingInset: 90, trailingInset: 84)
        #expect(both.sideRail == SideRailPlacement(edge: .leading, width: 90))

        let tie = WindowLayout.resolve(width: 951, height: 669, leadingInset: 84, trailingInset: 84)
        #expect(tie.sideRail == SideRailPlacement(edge: .trailing, width: 84))
    }

    @Test("Home sits beside the side rail, so it stays put when the iPhone Duo unfolds, and leads without one")
    func homeEdge() {
        #expect(WindowLayout.resolve(width: 951, height: 669, trailingInset: 84).homeEdge == .trailing)
        #expect(WindowLayout.resolve(width: 951, height: 669, leadingInset: 84).homeEdge == .leading)
        #expect(WindowLayout.resolve(width: 1210, height: 834).homeEdge == .leading)
    }

    @Test("A rail wide enough to push the content under the split width keeps the column")
    func railNarrowsContent() {
        #expect(WindowLayout.resolve(width: 880, height: 669, sideRailWidth: 84).mode == .centeredColumn(maxWidth: 640))
        #expect(WindowLayout.resolve(width: 720, height: 900, sideRailWidth: 84).mode == .phoneColumn)
    }

    @Test(
        "A degenerate window falls back to the phone column with no rail",
        arguments: [
            (0.0, 0.0, 0.0), (-10, 600, 84), (951, -669, 84), (.nan, 669, 84), (951, .infinity, 84), (0, 669, 84),
        ] as [(Double, Double, Double)]
    )
    func degenerate(width: Double, height: Double, rail: Double) {
        #expect(WindowLayout.resolve(width: width, height: height, sideRailWidth: rail) == .phone)
    }

    @Test("A non-finite or negative inset is no rail")
    func badInsets() {
        #expect(WindowLayout.resolve(width: 466, height: 678, sideRailWidth: .nan).sideRail == nil)
        #expect(WindowLayout.resolve(width: 466, height: 678, leadingInset: -84, trailingInset: .infinity).sideRail == nil)
        #expect(WindowLayout.resolve(width: 466, height: 678, sideRailWidth: 2000).mode == .phoneColumn)
    }
}

@Suite("Window navigation")
struct WindowNavigationTests {
    let column = WindowLayoutMode.phoneColumn
    let centered = WindowLayoutMode.centeredColumn(maxWidth: 640)
    let split = WindowLayoutMode.split(homeWidth: 420, detailWidth: 447)

    @Test("First launch lands on Home, with Data waiting beside it")
    func firstLaunch() {
        let state = NavigationState()
        #expect(state.selectedTab == .home)
        #expect(state.splitDetail == .data)
        #expect(state.lastTouchedInSplit == .home)
    }

    @Test("Last used Growth in the split, leaving it selects the Growth tab")
    func leaveSplitOnGrowth() {
        var state = NavigationState()
        state.transition(from: column, to: split)
        state.selectSplitDetail(.growth)
        state.transition(from: split, to: centered)
        #expect(state.selectedTab == .growth)
    }

    @Test("Last touched Home in the split, leaving it selects Home even with Growth beside it")
    func leaveSplitOnHome() {
        var state = NavigationState(selectedTab: .growth)
        state.transition(from: centered, to: split)
        state.touchInSplit(.home)
        state.transition(from: split, to: centered)
        #expect(state.selectedTab == .home)
        #expect(state.splitDetail == .growth)
    }

    @Test("Touching the detail pane counts as using it")
    func touchDetail() {
        var state = NavigationState()
        state.transition(from: column, to: split)
        state.touchInSplit(.data)
        state.transition(from: split, to: column)
        #expect(state.selectedTab == .data)
    }

    @Test("Entering the split from Growth shows Growth beside Home")
    func enterSplitFromGrowth() {
        var state = NavigationState()
        state.selectTab(.growth)
        state.transition(from: centered, to: split)
        #expect(state.splitDetail == .growth)
        #expect(state.lastTouchedInSplit == .growth)
    }

    @Test("Entering the split from Home keeps the detail pane as it was")
    func enterSplitFromHome() {
        var state = NavigationState(splitDetail: .growth)
        state.transition(from: column, to: split)
        #expect(state.splitDetail == .growth)
        #expect(state.lastTouchedInSplit == .home)
    }

    @Test("Moving between columns and wide tabs, or resizing the split, changes nothing")
    func sameKind() {
        var state = NavigationState(selectedTab: .data)
        state.transition(from: column, to: centered)
        state.transition(from: centered, to: .wideTabs)
        #expect(state == NavigationState(selectedTab: .data))
        state.transition(from: column, to: split)
        state.touchInSplit(.growth)
        let before = state
        state.transition(from: split, to: .split(homeWidth: 420, detailWidth: 713))
        #expect(state == before)
    }

    @Test("Showing a pane picks the tab in a column and the detail pane in the split")
    func show() {
        var state = NavigationState()
        state.show(.growth, in: column)
        #expect(state.selectedTab == .growth)
        #expect(state.splitDetail == .data)

        var splitState = NavigationState()
        splitState.show(.growth, in: split)
        #expect(splitState.selectedTab == .home)
        #expect(splitState.splitDetail == .growth)
        #expect(splitState.lastTouchedInSplit == .growth)
    }

    @Test("Full screen hands the split to the detail pane, so leaving it lands there")
    func expandDetail() {
        var state = NavigationState(splitDetail: .growth)
        state.transition(from: column, to: split)
        state.expandDetail()
        #expect(state.isDetailFullScreen)
        #expect(state.lastTouchedInSplit == .growth)
        state.transition(from: split, to: column)
        #expect(state.selectedTab == .growth)
    }

    @Test("Leaving full screen brings Home back beside the same pane")
    func collapseDetail() {
        var state = NavigationState(splitDetail: .growth, isDetailFullScreen: true)
        state.collapseDetail()
        #expect(!state.isDetailFullScreen)
        #expect(state.splitDetail == .growth)
    }

    @Test("Switching panes in full screen stays in full screen")
    func switchInFullScreen() {
        var state = NavigationState()
        state.transition(from: column, to: split)
        state.expandDetail()
        state.selectSplitDetail(.growth)
        #expect(state.isDetailFullScreen)
        #expect(state.lastTouchedInSplit == .growth)
    }

    @Test("Rotating from Data keeps full screen, and rotating from Home turns it off")
    func fullScreenAcrossRotation() {
        var state = NavigationState()
        state.transition(from: column, to: split)
        state.expandDetail()
        state.transition(from: split, to: column)
        #expect(state.selectedTab == .data)
        state.transition(from: column, to: split)
        #expect(state.isDetailFullScreen)

        state.transition(from: split, to: column)
        state.selectTab(.home)
        state.transition(from: column, to: split)
        #expect(!state.isDetailFullScreen)
        #expect(state.lastTouchedInSplit == .home)
    }

    @Test("Each detail pane maps to its section, and Home has none")
    func detailSections() {
        #expect(DetailPane.allCases.map(\.section) == [.data, .growth])
        #expect(DetailPane(section: .home) == nil)
        #expect(DetailPane(section: .growth) == .growth)
    }
}
