import Testing
@testable import babylog

@MainActor
@Suite("Baby header")
struct BabyHeaderScrollTests {
    @Test("The controls return on reversal, but the other Babies wait for the top")
    func returnToTop() {
        let header = BabyHeaderScroll()
        header.update(offset: 24)
        #expect(header.controlsHidden)
        #expect(header.siblingsHidden)

        header.update(offset: 320)
        header.update(offset: 310)
        #expect(!header.controlsHidden)
        #expect(header.siblingsHidden)

        header.update(offset: 1)
        #expect(header.siblingsHidden)
        header.update(offset: 0)
        #expect(!header.controlsHidden)
        #expect(!header.siblingsHidden)
    }

    @Test("A shorter scroll range at the bottom does not reveal the controls")
    func foldingTabs() {
        let header = BabyHeaderScroll()
        header.update(offset: 180, end: 180)
        header.update(offset: 130, end: 130)
        #expect(header.controlsHidden)
        header.update(offset: 124, end: 130)
        #expect(!header.controlsHidden)
    }

    @Test("Small changes do not flicker the controls and a slow reversal still reveals them")
    func changeDirection() {
        let header = BabyHeaderScroll()
        header.update(offset: 120)
        header.update(offset: 119)
        #expect(header.controlsHidden)

        for offset in (108...118).reversed() {
            header.update(offset: .init(offset))
        }
        #expect(!header.controlsHidden)
        header.update(offset: 109)
        #expect(!header.controlsHidden)
        header.update(offset: 124)
        #expect(header.controlsHidden)
        #expect(header.siblingsHidden)
    }
}
