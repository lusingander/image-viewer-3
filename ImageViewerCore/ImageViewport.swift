import Foundation

struct ImageViewport: Equatable {
    let pixels: CGSize
    let bounds: CGSize
    let displayScale: CGFloat

    static let maximumZoom: CGFloat = 8
    var minimumZoom: CGFloat { min(0.1, fit) }

    var fit: CGFloat {
        let factor = min(bounds.width / pixels.width, bounds.height / pixels.height) * displayScale
        return min(max(factor, 0.001), Self.maximumZoom)
    }

    func limited(_ zoom: CGFloat) -> CGFloat {
        min(Self.maximumZoom, max(minimumZoom, zoom))
    }

    func scale(from zoom: CGFloat?, by factor: CGFloat) -> CGFloat {
        limited((zoom ?? fit) * factor)
    }

    func zoomed(from zoom: CGFloat?, by factor: CGFloat, offset: CGSize) -> (zoom: CGFloat, offset: CGSize) {
        let current = zoom ?? fit
        let next = scale(from: current, by: factor)
        let scaled = CGSize(width: offset.width * next / current, height: offset.height * next / current)
        return (next, clamped(scaled, at: next))
    }

    func requestedPixels(at zoom: CGFloat, current: Int) -> Int? {
        let longest = max(pixels.width, pixels.height)
        let needed = Int(ceil(longest * min(1, zoom)))
        // Allow for rounding in Image I/O and reuse decoded images across small zoom steps.
        guard needed > current + 1 else { return nil }
        return min(Int(longest), ((needed + 511) / 512) * 512)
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
