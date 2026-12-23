import BabylogCore
import Testing

@Suite("Curve labels")
struct CurveLabelsTests {
    @Test func labelsWithRoomSitLevelWithTheirCurves() {
        #expect(CurveLabels.positions(for: [100, 20, 60], spacing: 18, within: 0...200) == [100, 20, 60])
    }

    @Test func crowdedLabelsCenterOnTheirCurves() {
        #expect(CurveLabels.positions(for: [52, 48], spacing: 18, within: 0...200) == [59, 41])
    }

    @Test func curvesThatMeetSpreadTheirLabelsApart() {
        let positions = CurveLabels.positions(for: [100, 100, 100, 100, 100], spacing: 18, within: 0...200)
        #expect(positions == [64, 82, 100, 118, 136])
    }

    @Test func aCrowdNearAnEdgeStaysInBounds() {
        #expect(CurveLabels.positions(for: [195, 5, 198, 2], spacing: 18, within: 0...200) == [182, 18, 200, 0])
    }

    @Test func aCrowdPushedIntoItsNeighborMergesWithIt() {
        #expect(CurveLabels.positions(for: [10, 32, 36], spacing: 18, within: 0...200) == [8, 26, 44])
    }

    @Test func labelsShareTooShortABoundsEvenly() {
        #expect(CurveLabels.positions(for: [10, 10, 10], spacing: 18, within: 0...20) == [0, 10, 20])
    }

    @Test func aLoneLabelStaysInBounds() {
        #expect(CurveLabels.positions(for: [250], spacing: 18, within: 0...200) == [200])
        #expect(CurveLabels.positions(for: [], spacing: 18, within: 0...200) == [])
    }
}
