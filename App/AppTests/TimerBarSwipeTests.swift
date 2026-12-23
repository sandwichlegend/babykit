import BabylogCore
import CoreGraphics
import Foundation
import Testing
@testable import babylog

@Suite("TimerBarState")
struct TimerBarStateTests {
    private let now = Date(timeIntervalSince1970: 1_781_704_800)

    private func runningSleep(_ id: String) throws -> RunningTimer {
        let entry = Entry(
            id: EntryID(rawValue: id),
            babyID: BabyID(rawValue: "wren"),
            payload: .sleep(Sleep(start: now.addingTimeInterval(-42 * 60))),
            loggedBy: MemberID(rawValue: "member-1"),
            lastEditedBy: MemberID(rawValue: "member-1"),
            createdAt: now
        )
        return try #require(RunningTimer(entry))
    }

    private func pausedBreastfeed(_ id: String) throws -> RunningTimer {
        let start = now.addingTimeInterval(-5 * 60)
        let end = now.addingTimeInterval(-60)
        let entry = Entry(
            id: EntryID(rawValue: id),
            babyID: BabyID(rawValue: "robin"),
            payload: .breastfeed(Breastfeed(sides: [Side(breast: .left, start: start, end: end)], endedAt: end)),
            loggedBy: MemberID(rawValue: "member-1"),
            lastEditedBy: MemberID(rawValue: "member-1"),
            createdAt: now
        )
        return try #require(RunningTimer(stopped: entry))
    }

    @Test("Expanded stack collapsing to one keeps the surviving card whether upper or lower remains")
    func expandedShrinkToOne() throws {
        let nap = try runningSleep("nap")
        let feed = try pausedBreastfeed("feed")

        let expanded = TimerBarState(timers: [nap, feed], isExpanded: true)
        #expect(expanded.expanded)
        #expect(!expanded.stacked)
        #expect(expanded.placement == .expandedRow)
        #expect(expanded.cards.map(\.id) == [nap.id, feed.id])
        #expect(!expanded.allowsSwipeDismiss(for: nap))
        #expect(expanded.allowsSwipeDismiss(for: feed))

        let upperSurvives = TimerBarState(timers: [nap], isExpanded: true)
        #expect(!upperSurvives.expanded)
        #expect(!upperSurvives.stacked)
        #expect(upperSurvives.placement == .alone)
        #expect(upperSurvives.cards.map(\.id) == [nap.id])
        #expect(!upperSurvives.allowsSwipeDismiss(for: nap))

        let lowerSurvives = TimerBarState(timers: [feed], isExpanded: true)
        #expect(!lowerSurvives.expanded)
        #expect(!lowerSurvives.stacked)
        #expect(lowerSurvives.placement == .alone)
        #expect(lowerSurvives.cards.map(\.id) == [feed.id])
        #expect(lowerSurvives.allowsSwipeDismiss(for: feed))
    }

    @Test("Collapsing a two-timer stack shows only the top card and blocks swipe dismissal even if paused")
    func collapsedStackRules() throws {
        let topPaused = try pausedBreastfeed("feed-1")
        let lowerPaused = try pausedBreastfeed("feed-2")

        let collapsed = TimerBarState(timers: [topPaused, lowerPaused], isExpanded: false)
        #expect(!collapsed.expanded)
        #expect(collapsed.stacked)
        #expect(collapsed.placement == .topOfStack(count: 2))
        #expect(collapsed.cards.map(\.id) == [topPaused.id])
        #expect(!collapsed.allowsSwipeDismiss(for: topPaused))

        let empty = TimerBarState(timers: [], isExpanded: true)
        #expect(!empty.expanded)
        #expect(!empty.stacked)
        #expect(empty.cards.isEmpty)
    }
}

@Suite("TimerCardSwipe")
struct TimerCardSwipeTests {
    @Test("Axis detection accepts left, right, and downward pans and declines upward or shallow diagonals")
    func axisDetection() {
        #expect(TimerCardSwipe.axis(for: CGPoint(x: -120, y: 10)) == .horizontal)
        #expect(TimerCardSwipe.axis(for: CGPoint(x: 120, y: -15)) == .horizontal)
        #expect(TimerCardSwipe.axis(for: CGPoint(x: 10, y: 120)) == .vertical)
        #expect(TimerCardSwipe.axis(for: CGPoint(x: 0, y: -120)) == nil)
        #expect(TimerCardSwipe.axis(for: CGPoint(x: 50, y: 50)) == nil)
        #expect(TimerCardSwipe.axis(for: .zero) == nil)
    }

    @Test("Drag offset follows left and right horizontally and clamps upward vertical travel")
    func dragOffsetFollowsFinger() {
        #expect(TimerCardSwipe.dragOffset(for: CGSize(width: -48, height: 18), axis: .horizontal) == CGSize(width: -48, height: 0))
        #expect(TimerCardSwipe.dragOffset(for: CGSize(width: 72, height: -20), axis: .horizontal) == CGSize(width: 72, height: 0))
        #expect(TimerCardSwipe.dragOffset(for: CGSize(width: 14, height: 36), axis: .vertical) == CGSize(width: 0, height: 36))
        #expect(TimerCardSwipe.dragOffset(for: CGSize(width: 14, height: -22), axis: .vertical) == .zero)
        #expect(TimerCardSwipe.dragOffset(for: CGSize(width: 40, height: 40), axis: nil) == .zero)
    }

    @Test("Dismiss direction triggers on left, right, or downward threshold and cancels on reversal or short drag")
    func dismissDirectionRules() {
        #expect(TimerCardSwipe.dismissDirection(translation: CGSize(width: -80, height: 0), velocity: .zero, axis: .horizontal) == .left)
        #expect(TimerCardSwipe.dismissDirection(translation: CGSize(width: -30, height: 0), velocity: CGPoint(x: -500, y: 0), axis: .horizontal) == .left)
        #expect(TimerCardSwipe.dismissDirection(translation: CGSize(width: 80, height: 0), velocity: .zero, axis: .horizontal) == .right)
        #expect(TimerCardSwipe.dismissDirection(translation: CGSize(width: 30, height: 0), velocity: CGPoint(x: 500, y: 0), axis: .horizontal) == .right)
        #expect(TimerCardSwipe.dismissDirection(translation: CGSize(width: 0, height: 32), velocity: .zero, axis: .vertical) == .down)
        #expect(TimerCardSwipe.dismissDirection(translation: CGSize(width: 0, height: 14), velocity: CGPoint(x: 0, y: 300), axis: .vertical) == .down)

        #expect(TimerCardSwipe.dismissDirection(translation: CGSize(width: 40, height: 0), velocity: CGPoint(x: 100, y: 0), axis: .horizontal) == nil)
        #expect(TimerCardSwipe.dismissDirection(translation: CGSize(width: -40, height: 0), velocity: CGPoint(x: -100, y: 0), axis: .horizontal) == nil)
        #expect(TimerCardSwipe.dismissDirection(translation: CGSize(width: 80, height: 0), velocity: CGPoint(x: -350, y: 0), axis: .horizontal) == nil)
        #expect(TimerCardSwipe.dismissDirection(translation: CGSize(width: -80, height: 0), velocity: CGPoint(x: 350, y: 0), axis: .horizontal) == nil)
        #expect(TimerCardSwipe.dismissDirection(translation: CGSize(width: 0, height: 32), velocity: CGPoint(x: 0, y: -250), axis: .vertical) == nil)
        #expect(TimerCardSwipe.dismissDirection(translation: CGSize(width: 0, height: 12), velocity: .zero, axis: .vertical) == nil)
    }

    @Test("Exit offset continues beyond card bounds without snapping backward")
    func exitOffsetContinuesOut() {
        let cardSize = CGSize(width: 370, height: 54)
        let left = TimerCardSwipe.exitOffset(from: CGSize(width: -90, height: 0), direction: .left, cardSize: cardSize)
        #expect(left == CGSize(width: -418, height: 0))

        let right = TimerCardSwipe.exitOffset(from: CGSize(width: 90, height: 0), direction: .right, cardSize: cardSize)
        #expect(right == CGSize(width: 418, height: 0))

        let farRight = TimerCardSwipe.exitOffset(from: CGSize(width: 500, height: 0), direction: .right, cardSize: cardSize)
        #expect(farRight == CGSize(width: 500, height: 0))

        let down = TimerCardSwipe.exitOffset(from: CGSize(width: 0, height: 40), direction: .down, cardSize: cardSize)
        #expect(down == CGSize(width: 0, height: 174))
    }

    @Test("Opacity fades during drag and drops to zero when dismissing")
    func opacityCurve() {
        #expect(TimerCardSwipe.opacity(for: .zero, isDismissing: false) == 1)
        let midRight = TimerCardSwipe.opacity(for: CGSize(width: 80, height: 0), isDismissing: false)
        #expect(midRight > 0.35 && midRight < 1)
        let midLeft = TimerCardSwipe.opacity(for: CGSize(width: -80, height: 0), isDismissing: false)
        #expect(midLeft == midRight)
        #expect(TimerCardSwipe.opacity(for: CGSize(width: 300, height: 0), isDismissing: false) == 0.35)
        #expect(TimerCardSwipe.opacity(for: CGSize(width: 80, height: 0), isDismissing: true) == 0)
    }
}
