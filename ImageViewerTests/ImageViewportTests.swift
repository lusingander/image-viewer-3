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

    @Test func zoomPreservesTheCenterUntilTheImageFits() {
        let view = ImageViewport(pixels: CGSize(width: 2000, height: 1000),
                                 bounds: CGSize(width: 500, height: 400), displayScale: 2)
        #expect(view.scale(from: nil, by: 1.5) == 0.75)
        let offset = CGSize(width: 200, height: -50)
        let enlarged = view.zoomed(from: 1, by: 2, offset: offset)
        #expect(enlarged.zoom == 2)
        #expect(enlarged.offset == CGSize(width: 400, height: -100))
        let reduced = view.zoomed(from: 1, by: 0.75, offset: offset)
        #expect(reduced.offset == CGSize(width: 125, height: 0))
        #expect(view.zoomed(from: 1, by: 0.5, offset: offset).offset == .zero)
    }

    @Test func zoomLimitAlsoLimitsOffsetScaling() {
        let view = ImageViewport(pixels: CGSize(width: 2000, height: 1000),
                                 bounds: CGSize(width: 500, height: 400), displayScale: 2)
        let result = view.zoomed(from: 4, by: 3, offset: CGSize(width: 50, height: 100))
        #expect(result.zoom == 8)
        #expect(result.offset == CGSize(width: 100, height: 200))
    }

    @Test func higherResolutionIsRequestedInStepsUpToOriginalSize() {
        let view = ImageViewport(pixels: CGSize(width: 3000, height: 5000),
                                 bounds: CGSize(width: 500, height: 400), displayScale: 2)
        #expect(view.requestedPixels(at: 0.5, current: 2048) == 2560)
        #expect(view.requestedPixels(at: 0.5, current: 2499) == nil)
        #expect(view.requestedPixels(at: 0.5, current: 2560) == nil)
        #expect(view.requestedPixels(at: 2, current: 2560) == 5000)
        #expect(view.requestedPixels(at: 2, current: 5000) == nil)
    }
}
