import BabylogCore
import Testing
@testable import babylog

@MainActor
@Suite("WindowState")
struct WindowStateTests {
    @Test("Closing archived goals clears archivedGoalDetail")
    func closingArchivedGoalsClearsDetail() {
        let state = WindowState()
        state.showsArchivedGoals = true
        state.archivedGoalDetail = .single(GoalID(rawValue: "goal-1"))

        state.showsArchivedGoals = false
        #expect(state.archivedGoalDetail == nil)
    }

    @Test("touchInSplit updates navigation and resetScrollOffsets clears saved positions")
    func touchInSplitAndScrollOffsets() {
        let state = WindowState()
        state.scrollOffsets[.home] = 240
        state.scrollOffsets[.data] = 120

        state.touchInSplit(.growth)
        #expect(state.navigation.lastTouchedInSplit == .growth)

        state.resetScrollOffsets()
        #expect(state.scrollOffsets.isEmpty)
    }
}
