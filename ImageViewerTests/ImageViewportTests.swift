import Foundation
import Testing

struct ImageViewportTests {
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
