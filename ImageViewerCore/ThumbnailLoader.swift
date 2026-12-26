import Foundation
import ImageIO

// 各ワーカーは一度に 1 枚だけデコードする。待機中に画面外に出た画像は読み込まない。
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
                // ファイルが移動された場合や、読み取り権限がない場合の原因を伝える。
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
