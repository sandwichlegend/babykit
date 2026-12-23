/// Which side of the window the system's side rail sits on.
public enum SideRailEdge: Equatable, Hashable, Sendable {
    case leading, trailing
}

/// The strip iOS keeps for its clock and tabs beside the app's content, as on the iPhone Duo's outer screen.
public struct SideRailPlacement: Equatable, Hashable, Sendable {
    public let edge: SideRailEdge
    public let width: Double

    public init(edge: SideRailEdge, width: Double) {
        self.edge = edge
        self.width = width
    }
}

/// How Home, Data and Growth share the window.
public enum WindowLayoutMode: Equatable, Hashable, Sendable {
    /// Today's phone layout: three tabs, full width.
    case phoneColumn
    /// Three tabs, with each screen's content capped and centered.
    case centeredColumn(maxWidth: Double)
    /// Three tabs picked at the top of a wide window, each screen using its whole width.
    case wideTabs
    /// Home in a pane beside Data or Growth, one per half of a window with a side rail. `WindowLayout.homeEdge` says which side.
    case split(homeWidth: Double, detailWidth: Double)

    public var isSplit: Bool {
        if case .split = self { true } else { false }
    }
}

/// The layout every screen follows, picked from the window's size and the system's side rail. Never from the device.
public struct WindowLayout: Equatable, Hashable, Sendable {
    public static let splitMinWidth = 800.0
    /// Keeps short landscape windows, like a Pro Max iPhone on its side, from splitting or taking wide tabs.
    public static let splitMinHeight = 600.0
    /// The narrowest iPad, upright.
    public static let wideTabsMinWidth = 744.0
    public static let centeredColumnMaxWidth = 640.0
    /// Below this, a horizontal safe-area inset is a notch or rounded corner, not a rail to draw in.
    public static let sideRailMinInset = 70.0

    public static let phone = WindowLayout(mode: .phoneColumn, sideRail: nil)

    public let mode: WindowLayoutMode
    /// Where the baby photo and Settings go instead of the header. `nil` keeps the header.
    public let sideRail: SideRailPlacement?

    public init(mode: WindowLayoutMode, sideRail: SideRailPlacement?) {
        self.mode = mode
        self.sideRail = sideRail
    }

    public var usesSideRail: Bool { sideRail != nil }

    /// Home sits next to the side rail, so it stays put when the iPhone Duo unfolds. Without a rail it leads.
    public var homeEdge: SideRailEdge { sideRail?.edge ?? .leading }

    public var centeredMaxWidth: Double? {
        if case .centeredColumn(let maxWidth) = mode { maxWidth } else { nil }
    }

    /// `width` and `height` are the whole window, side rail included.
    public static func resolve(width: Double, height: Double, leadingInset: Double = 0, trailingInset: Double = 0) -> WindowLayout {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return .phone }
        let leading = leadingInset.isFinite ? leadingInset : 0
        let trailing = trailingInset.isFinite ? trailingInset : 0
        let sideRail: SideRailPlacement? =
            if trailing >= sideRailMinInset && trailing >= leading {
                SideRailPlacement(edge: .trailing, width: trailing)
            } else if leading >= sideRailMinInset {
                SideRailPlacement(edge: .leading, width: leading)
            } else {
                nil
            }
        let contentWidth = max(0, width - (sideRail?.width ?? 0))
        let mode: WindowLayoutMode =
            if let sideRail, width > height && contentWidth >= splitMinWidth && height >= splitMinHeight {
                // Each half of the window gets one pane, so the seam falls on the iPhone Duo's crease.
                .split(homeWidth: width / 2 - sideRail.width, detailWidth: width / 2)
            } else if sideRail == nil && width >= wideTabsMinWidth && height >= splitMinHeight {
                .wideTabs
            } else if contentWidth > centeredColumnMaxWidth {
                .centeredColumn(maxWidth: centeredColumnMaxWidth)
            } else {
                .phoneColumn
            }
        return WindowLayout(mode: mode, sideRail: sideRail)
    }

    public static func resolve(width: Double, height: Double, sideRailWidth: Double) -> WindowLayout {
        resolve(width: width, height: height, trailingInset: sideRailWidth)
    }
}
