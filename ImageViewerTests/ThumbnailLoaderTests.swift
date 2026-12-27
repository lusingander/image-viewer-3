import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@MainActor
struct ThumbnailLoaderTests {
    @Test func decodingContinuesAfterCorruptFile() async throws {
        try await withFolder { root in
            let broken = root.appending(path: "broken.png")
            try Data("broken".utf8).write(to: broken)
            let loader = ThumbnailLoader()
            await #expect(throws: CocoaError.self) {
                _ = try await loader.load(broken, pixels: 40)
            }
            let valid = root.appending(path: "valid.png")
            try writeImage(to: valid, type: .png)
            let preview = try await loader.load(valid, pixels: 40)
            #expect(preview.bitmap.width == 40)
            #expect(preview.bitmap.height == 20)
            #expect(preview.pixelSize == CGSize(width: 200, height: 100))
        }
    }

    @Test func exifRotationAppliesToPreviewAndOriginalDimensions() async throws {
        try await withFolder { root in
            let url = root.appending(path: "rotated.jpg")
            try writeImage(to: url, type: .jpeg, orientation: .right)
            let preview = try await ThumbnailLoader().load(url, pixels: 40)
            #expect(preview.bitmap.width == 20)
            #expect(preview.bitmap.height == 40)
            #expect(preview.pixelSize == CGSize(width: 100, height: 200))
        }
    }

    private func writeImage(to url: URL, type: UTType, orientation: CGImagePropertyOrientation = .up) throws {
        let context = try #require(CGContext(
            data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let source = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(
            url as CFURL, type.identifier as CFString, 1, nil
        ))
        let properties = [kCGImagePropertyOrientation: orientation.rawValue] as CFDictionary
        CGImageDestinationAddImage(destination, source, properties)
        try #require(CGImageDestinationFinalize(destination))
    }
}
