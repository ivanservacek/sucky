import CoreGraphics
import Testing
@testable import DesignSystem

@Suite struct SurfaceArrangementTests {
    @Test func narrowPortraitShowsOneSurfaceWithDisplayOnTop() {
        let result = SurfaceArrangement.resolve(size: CGSize(width: 370, height: 760), fold: nil)
        #expect(result.axis == .vertical)
        #expect(!result.showsPanel)
        #expect(result.seam == nil)
        #expect(result.displayFrame.maxY < result.surfaceFrame.minY)
        #expect(result.surfaceFrame.maxY == 760)
    }

    @Test func narrowPortraitMakesRoomForThePanelOnRequestAndKeepsKeysTappable() {
        // Seven rows of keys must still be at least 44 points tall.
        let needed: CGFloat = 7 * 44 + 6 * 6
        let result = SurfaceArrangement.resolve(size: CGSize(width: 342, height: 610), fold: nil, expandsDisplay: true, minimumSurfaceHeight: needed)
        #expect(result.showsPanel)
        #expect(result.surfaceFrame.height >= needed)
        #expect(result.surfaceFrame.maxY == 610)
    }

    @Test func widePortraitAddsThePanel() {
        let result = SurfaceArrangement.resolve(size: CGSize(width: 800, height: 1100), fold: nil)
        #expect(result.axis == .vertical)
        #expect(result.showsPanel)
    }

    @Test func landscapePlacesDisplayAndSurfaceSideBySide() {
        let result = SurfaceArrangement.resolve(size: CGSize(width: 1000, height: 700), fold: nil)
        #expect(result.axis == .horizontal)
        #expect(result.showsPanel)
        #expect(result.displayFrame.maxX < result.surfaceFrame.minX)
        #expect(result.displayFrame.width == result.surfaceFrame.width)
    }

    @Test func verticalFoldKeepsBothHalvesClearOfTheHinge() {
        let fold = CGRect(x: 390, y: 0, width: 20, height: 600)
        let result = SurfaceArrangement.resolve(size: CGSize(width: 800, height: 600), fold: fold)
        #expect(result.axis == .horizontal)
        #expect(result.seam == fold)
        #expect(result.displayFrame.maxX <= fold.minX)
        #expect(result.surfaceFrame.minX >= fold.maxX)
    }

    @Test func halfFoldedPutsThePlayingSurfaceBelowTheHinge() {
        let fold = CGRect(x: 0, y: 395, width: 600, height: 10)
        let result = SurfaceArrangement.resolve(size: CGSize(width: 600, height: 800), fold: fold)
        #expect(result.axis == .vertical)
        #expect(result.displayFrame.maxY <= fold.minY)
        #expect(result.surfaceFrame.minY >= fold.maxY)
        #expect(result.showsPanel)
    }

    @Test func foldOutsideTheViewIsIgnored() {
        let fold = CGRect(x: 2000, y: 0, width: 20, height: 600)
        let result = SurfaceArrangement.resolve(size: CGSize(width: 370, height: 760), fold: fold)
        #expect(result.seam == nil)
    }

    @Test func segmentsCoverEveryDigit() {
        for digit in "0123456789" {
            #expect(!SegmentShape.segments(for: digit).isEmpty)
        }
        #expect(SegmentShape.segments(for: "8").count == 7)
        #expect(SegmentShape.segments(for: " ").isEmpty)
    }
}
