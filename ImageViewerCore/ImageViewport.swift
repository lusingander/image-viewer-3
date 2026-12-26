import Foundation

struct ImageViewport: Equatable {
    let pixels: CGSize
    let bounds: CGSize
    let displayScale: CGFloat

    var fit: CGFloat {
        let factor = min(bounds.width / pixels.width, bounds.height / pixels.height) * displayScale
        return min(max(factor, 0.001), 8)
    }

    func limited(_ zoom: CGFloat) -> CGFloat {
        min(8, max(min(0.1, fit), zoom))
    }

    func size(at zoom: CGFloat) -> CGSize {
        CGSize(width: pixels.width * zoom / displayScale, height: pixels.height * zoom / displayScale)
    }

    func clamped(_ offset: CGSize, at zoom: CGFloat) -> CGSize {
        let image = size(at: zoom)
        let dx = max(0, (image.width - bounds.width) / 2)
        let dy = max(0, (image.height - bounds.height) / 2)
        return CGSize(width: min(dx, max(-dx, offset.width)), height: min(dy, max(-dy, offset.height)))
    }
}
