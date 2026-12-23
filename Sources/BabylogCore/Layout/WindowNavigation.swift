/// The three places a Member moves between: tabs in a column, panes in the split.
public enum AppSection: String, CaseIterable, Hashable, Sendable {
    case home, data, growth
}

/// What the split's detail pane shows beside Home.
public enum DetailPane: String, CaseIterable, Hashable, Sendable {
    case data, growth

    public var section: AppSection {
        switch self {
        case .data: .data
        case .growth: .growth
        }
    }

    public init?(section: AppSection) {
        switch section {
        case .home: return nil
        case .data: self = .data
        case .growth: self = .growth
        }
    }
}

/// Where the Member is, kept above the layout switch so folding, unfolding and rotating never lose it.
public struct NavigationState: Equatable, Hashable, Sendable {
    public private(set) var selectedTab: AppSection
    public private(set) var splitDetail: DetailPane
    /// The pane the Member last used in the split. Leaving the split selects its tab.
    public private(set) var lastTouchedInSplit: AppSection
    /// Data or Growth has the whole split and Home is folded away. Never saved: each launch starts on Home.
    public private(set) var isDetailFullScreen: Bool

    public init(
        selectedTab: AppSection = .home,
        splitDetail: DetailPane = .data,
        lastTouchedInSplit: AppSection = .home,
        isDetailFullScreen: Bool = false
    ) {
        self.selectedTab = selectedTab
        self.splitDetail = splitDetail
        self.lastTouchedInSplit = lastTouchedInSplit
        self.isDetailFullScreen = isDetailFullScreen
    }

    public mutating func selectTab(_ section: AppSection) {
        selectedTab = section
    }

    public mutating func selectSplitDetail(_ pane: DetailPane) {
        splitDetail = pane
        lastTouchedInSplit = pane.section
    }

    /// The pane is then all the Member sees, so leaving the split lands on it.
    public mutating func expandDetail() {
        isDetailFullScreen = true
        lastTouchedInSplit = splitDetail.section
    }

    public mutating func collapseDetail() {
        isDetailFullScreen = false
    }

    public mutating func touchInSplit(_ section: AppSection) {
        lastTouchedInSplit = section
    }

    /// Shows `pane`, as a tab in a column or beside Home in the split.
    public mutating func show(_ pane: DetailPane, in mode: WindowLayoutMode) {
        if mode.isSplit {
            selectSplitDetail(pane)
        } else {
            selectTab(pane.section)
        }
    }

    public mutating func transition(from old: WindowLayoutMode, to new: WindowLayoutMode) {
        switch (old.isSplit, new.isSplit) {
        case (false, true):
            if let pane = DetailPane(section: selectedTab) {
                splitDetail = pane
            } else {
                // The Member was on Home, so Home must be in view when the split opens.
                isDetailFullScreen = false
            }
            lastTouchedInSplit = selectedTab
        case (true, false):
            selectedTab = lastTouchedInSplit
        case (false, false), (true, true):
            break
        }
    }
}
