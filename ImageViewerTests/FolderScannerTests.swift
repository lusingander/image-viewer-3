import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@MainActor
struct FolderScannerTests {
    private func withFolder(_ test: (URL) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            do { try FileManager.default.removeItem(at: root) }
            catch { Issue.record("一時フォルダの削除失敗: \(error)") }
        }
        try await test(root)
    }

    private func images(in folder: URL, recursive: Bool) async throws -> [URL] {
        var result: [URL] = []
        try await FolderScanner.scan(in: folder, recursive: recursive) { batch in
            #expect(batch.failureCount == 0)
            result += batch.images.map(\.url)
        }
        return result
    }

    @Test func onlyVisibleFoldersAndSupportedFiles() async throws {
        try await withFolder { root in
            let child = root.appending(path: "旅行 2")
            let nested = child.appending(path: "春")
            let other = root.appending(path: "旅行 10")
            let hidden = root.appending(path: ".hidden")
            let package = root.appending(path: "Sample.app")
            for directory in [nested, other, hidden, package] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try FileManager.default.createSymbolicLink(at: child.appending(path: "loop"), withDestinationURL: root)
            let direct = ["写真.JPG", "10.png"].map { root.appending(path: $0) }
            let descendants = [child.appending(path: "写真.JPG"), child.appending(path: "a.Gif"),
                               nested.appending(path: "b.webp"), other.appending(path: "c.heic"),
                               other.appending(path: "d.tiff")]
            let ignored = [root.appending(path: "note.txt"), root.appending(path: ".secret.jpg"),
                           hidden.appending(path: "e.png"), package.appending(path: "f.jpg")]
            for file in direct + descendants + ignored { try Data().write(to: file) }

            let folders = try await FolderScanner.subfolders(in: root)
            #expect(folders.map(\.lastPathComponent) == ["旅行 2", "旅行 10"])
            let children = try await FolderScanner.subfolders(in: child)
            #expect(children.map(\.lastPathComponent) == ["春"])
            let top = try await images(in: root, recursive: false)
            let all = try await images(in: root, recursive: true)
            #expect(Set(top.map(\.standardizedFileURL.path)) == Set(direct.map(\.standardizedFileURL.path)))
            #expect(all.count == 7)
            #expect(Set(all.map(\.standardizedFileURL.path)) == Set((direct + descendants).map(\.standardizedFileURL.path)))
        }
    }

    @Test func displayedFoldersStartAtTheSelectedRoot() async throws {
        try await withFolder { root in
            let selected = root.appending(path: "写真")
            let nested = selected.appending(path: "旅行 2/夜")
            try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
            for folder in [selected, nested] {
                try Data().write(to: folder.appending(path: "同名.jpg"))
            }
            var folders: [String] = []
            try await FolderScanner.scan(in: selected, recursive: true) { batch in
                folders += batch.images.map(\.folderPath)
            }
            #expect(folders.sorted() == ["写真", "写真/旅行 2/夜"])
        }
    }

    @Test func tagSearchMatchesScannedPathsWithUnicodeAndLiteralEscapes() async throws {
        try await withFolder { temporary in
            let store = AppDatabase(url: temporary.appending(path: "tags.sqlite3"))
            // Select the folder by its enumerated URL, as in the sidebar.
            try FileManager.default.createDirectory(at: temporary.appending(path: "旅 #1"),
                                                    withIntermediateDirectories: true)
            let folders = try await FolderScanner.subfolders(in: temporary)
            let root = try #require(folders.first)
            let child = root.appending(path: "春")
            try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
            let name = "星🌟%20空.png"
            let tagged = child.appending(path: name)
            let sameName = root.appending(path: name)
            let space = child.appending(path: "星🌟 空.png")
            for file in [tagged, sameName, space] {
                try Data().write(to: file)
                try await store.attach("夜", to: file)
            }
            try await store.attach("空", to: tagged)

            var list = ImageList()
            let sort = ImageSort(field: .name, order: .reverse)
            try await FolderScanner.scan(in: root, recursive: true) { batch in
                #expect(batch.failureCount == 0)
                list = try await list.updating(with: batch.images, sort: sort)
            }
            #expect(list.files.count == 3)
            let paths = try await store.paths(matchingAll: ["夜", "空"], in: root, recursive: true)
            let result = try await list.filtered(filename: ".PNG", paths: paths)
            #expect(result.files.map(\.url.path) == [tagged.path])
            #expect(result.sort == sort)

            try await store.detach("空", from: tagged)
            let empty = try await store.paths(matchingAll: ["夜", "空"], in: root, recursive: true)
            let cleared = try await list.filtered(filename: "", paths: empty)
            #expect(cleared.files.isEmpty)
            #expect(cleared.sort == sort)
        }
    }

    @Test func missingFolderIsNotEmpty() async throws {
        try await withFolder { root in
            try await FolderScanner.checkAccess(to: root)
            let empty = try await images(in: root, recursive: true)
            #expect(empty.isEmpty)
            let missing = root.appending(path: "missing")
            await #expect(throws: POSIXError.self) {
                try await FolderScanner.checkAccess(to: missing)
            }
            await #expect(throws: CocoaError.self) {
                _ = try await images(in: missing, recursive: true)
            }
            try Data().write(to: missing)
            await #expect(throws: POSIXError.self) {
                try await FolderScanner.checkAccess(to: missing)
            }
        }
    }

    @Test func cancelledScanStopsAfterFirstBatch() async throws {
        try await withFolder { root in
            for index in 0..<100 {
                try Data().write(to: root.appending(path: "\(index).png"))
            }
            var batches = 0
            let scan = Task {
                try await FolderScanner.scan(in: root, recursive: true) { _ in
                    batches += 1
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }
            await #expect(throws: CancellationError.self) { try await scan.value }
            #expect(batches == 1)
        }
    }

    @Test func decodingContinuesAfterCorruptFile() async throws {
        try await withFolder { root in
            let broken = root.appending(path: "broken.png")
            try Data("broken".utf8).write(to: broken)
            let loader = ThumbnailLoader()
            await #expect(throws: CocoaError.self) {
                _ = try await loader.thumbnail(for: broken, pixels: 40)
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
