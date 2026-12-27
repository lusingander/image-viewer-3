import Foundation
import Testing

struct ImageViewportTests {
    @Test func gridRevealsOnlyTheClippedPartOfTheWholeCell() {
        let grid = ThumbnailGridLayout(width: 512, thumbnailSize: 160)
        // The second row spans y = 228...422, including the filename and both borders.
        let entireRow = CGRect(x: 0, y: 228, width: 544, height: 194)
        #expect(grid.scrollOffset(for: 3, visible: entireRow) == nil)
        #expect(grid.scrollOffset(for: 4, visible: entireRow.offsetBy(dx: 0, dy: 1)) == 228)
        #expect(grid.scrollOffset(for: 5, visible: entireRow.offsetBy(dx: 0, dy: -1)) == 228)
        let shorter = CGRect(x: 0, y: 0, width: 544, height: 404)
        #expect(grid.scrollOffset(for: 4, visible: shorter) == 18)
        #expect(grid.scrollOffset(for: 4, visible: shorter.offsetBy(dx: 0, dy: 18)) == nil)
    }

    @Test func gridRechecksVisibilityAfterHeightAndColumnChanges() {
        let four = ThumbnailGridLayout(width: 688, thumbnailSize: 160)
        let three = ThumbnailGridLayout(width: 687, thumbnailSize: 160)
        var visible = CGRect(x: 0, y: 0, width: 720, height: 450)
        #expect(four.scrollOffset(for: 7, visible: visible) == nil)
        visible.size.height = 400
        #expect(four.scrollOffset(for: 7, visible: visible) == 22)
        visible.size.width -= 1
        #expect(three.scrollOffset(for: 7, visible: visible) == 234)
        visible.origin.y = 2000
        #expect(three.scrollOffset(for: 7, visible: visible) == 440)
    }

    @Test func oversizedRowKeepsFilenameVisibleWithoutOscillating() {
        let grid = ThumbnailGridLayout(width: 320, thumbnailSize: 288, captionHeight: 20)
        let visible = CGRect(x: 0, y: 0, width: 352, height: 200)
        #expect(grid.scrollOffset(for: 0, visible: .zero) == nil)
        #expect(grid.scrollOffset(for: 0, visible: visible) == 140)
        #expect(grid.scrollOffset(for: 0, visible: visible.offsetBy(dx: 0, dy: 140)) == nil)
        #expect(grid.scrollOffset(for: 2, visible: visible) == 824)
    }

    @Test func zoomLimitsAllowFittingLargeImagesBelowTenPercent() {
        let view = ImageViewport(pixels: CGSize(width: 20000, height: 10000),
                                 bounds: CGSize(width: 500, height: 400), displayScale: 2)
        #expect(view.fit == 0.05)
        #expect(view.limited(0.01) == view.fit)
        #expect(view.limited(0.08) == 0.08)
        #expect(view.limited(10) == 8)
    }

    @Test func fitAndPixelScaleOnRetina() {
        let view = ImageViewport(pixels: CGSize(width: 3000, height: 1500),
                                 bounds: CGSize(width: 750, height: 600), displayScale: 2)
        #expect(view.fit == 0.5)
        #expect(view.limited(0.05) == 0.1)
        #expect(view.size(at: 1) == CGSize(width: 1500, height: 750))
        let drag = CGSize(width: 800, height: -600)
        #expect(view.clamped(drag, at: view.fit) == .zero)
        #expect(view.clamped(drag, at: 1) == CGSize(width: 375, height: -75))
        #expect(view.clamped(drag, at: 0.6) == CGSize(width: 75, height: 0))
    }
}
