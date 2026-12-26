import Foundation
import ImageIO

// Each worker decodes one image at a time and skips requests canceled while waiting.
private actor ThumbnailWorker {
    func decode(_ url: URL, pixels: Int) throws -> CGImage {
        try Task.checkCancellation()
        return try autoreleasepool {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels
            ]
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                // Surface missing-file and permission errors before reporting corrupt data.
                try FileHandle(forReadingFrom: url).close()
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: url])
            }
            guard CGImageSourceGetCount(source) > 0,
                  let image = CGImageSourceCreateThumbnailAtIndex(
                    source, CGImageSourceGetPrimaryImageIndex(source), options as CFDictionary
                  ) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: url])
            }
            return image
        }
    }
}

@MainActor
final class ThumbnailLoader {
    private let workers = (0..<4).map { _ in ThumbnailWorker() }
    private var nextWorker = 0
    private let cache = NSCache<NSString, CGImage>()

    init() {
        cache.totalCostLimit = 128 * 1024 * 1024
    }

    func thumbnail(for url: URL, pixels: Int) async throws -> CGImage {
        try Task.checkCancellation()
        let key = "\(pixels):\(url.path)" as NSString
        if let image = cache.object(forKey: key) { return image }

        let worker = workers[nextWorker]
        nextWorker = (nextWorker + 1) % workers.count
        let image = try await worker.decode(url, pixels: pixels)
        try Task.checkCancellation()
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}
