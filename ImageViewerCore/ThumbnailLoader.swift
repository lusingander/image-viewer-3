import Foundation
import ImageIO

final class DecodedImage: Sendable {
    let bitmap: CGImage
    let pixelSize: CGSize

    init(bitmap: CGImage, properties: [CFString: Any]?) {
        self.bitmap = bitmap
        let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? bitmap.width
        let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? bitmap.height
        // Image I/O rotates the bitmap for EXIF orientations 5 through 8.
        let orientation = properties?[kCGImagePropertyOrientation] as? Int ?? 1
        pixelSize = (5...8).contains(orientation)
            ? CGSize(width: height, height: width)
            : CGSize(width: width, height: height)
    }
}

// Each worker decodes one image at a time and skips requests canceled while waiting.
private actor ThumbnailWorker {
    func decode(_ url: URL, pixels: Int) throws -> DecodedImage {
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
            let properties = CGImageSourceCopyPropertiesAtIndex(
                source, CGImageSourceGetPrimaryImageIndex(source), nil
            ) as? [CFString: Any]
            return DecodedImage(bitmap: image, properties: properties)
        }
    }
}

@MainActor
final class ThumbnailLoader {
    private let workers = (0..<4).map { _ in ThumbnailWorker() }
    private var nextWorker = 0
    private let cache = NSCache<NSString, DecodedImage>()

    init() {
        cache.totalCostLimit = 128 * 1024 * 1024
    }

    func thumbnail(for url: URL, pixels: Int) async throws -> CGImage {
        try await load(url, pixels: pixels).bitmap
    }

    func load(_ url: URL, pixels: Int) async throws -> DecodedImage {
        try Task.checkCancellation()
        let key = "\(pixels):\(url.path)" as NSString
        if let image = cache.object(forKey: key) { return image }

        let worker = workers[nextWorker]
        nextWorker = (nextWorker + 1) % workers.count
        let image = try await worker.decode(url, pixels: pixels)
        try Task.checkCancellation()
        let cost = image.bitmap.bytesPerRow * image.bitmap.height
        if cost <= cache.totalCostLimit {
            cache.setObject(image, forKey: key, cost: cost)
        }
        return image
    }
}
