import Darwin
import Foundation

enum FolderScanner {
    static let initialBatchSize = 48

    struct Batch: Sendable {
        var images: [ImageFile] = []
        var failureCount = 0
        var firstFailure: String?

        mutating func record(_ error: Error, at url: URL) {
            failureCount += 1
            if firstFailure == nil {
                firstFailure = "\(url.lastPathComponent)  —  \(error.localizedDescription)"
            }
        }
    }

    private static let extensions: Set<String> = [
        "jpg", "jpeg", "jpe", "png", "gif", "webp", "heic", "tif", "tiff"
    ]
    private static let folderKeys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
    private static let keys = folderKeys.union([.isRegularFileKey, .creationDateKey])

    private static func isFolder(_ url: URL) throws -> Bool {
        let values = try url.resourceValues(forKeys: folderKeys)
        return values.isDirectory == true && values.isSymbolicLink != true && values.isPackage != true
    }

    @concurrent
    static func acceptsDroppedFolder(_ url: URL) async throws -> Bool {
        guard url.isFileURL else { return false }
        return try isFolder(url)
    }

    // Open the directory without enumerating a potentially large folder an extra time.
    @concurrent
    static func checkAccess(to folder: URL) async throws {
        guard let directory = opendir(folder.path) else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard closedir(directory) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private static func entries(in folder: URL) throws -> [URL] {
        try Task.checkCancellation()
        return try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )
    }

    @concurrent
    static func subfolders(in folder: URL) async throws -> [URL] {
        var folders: [URL] = []
        for url in try entries(in: folder) {
            try Task.checkCancellation()
            if try isFolder(url) {
                folders.append(url)
            }
        }
        return folders.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }

    @concurrent
    static func scan(
        in root: URL, recursive: Bool,
        receive: @MainActor @Sendable (Batch) async throws -> Void
    ) async throws {
        // Build display paths during traversal, independent of absolute path aliases.
        var pending = [(root, root.lastPathComponent)]
        var batch = Batch()
        // Show the first images quickly, then send larger batches to reduce UI updates.
        var batchSize = initialBatchSize
        var lastUpdate = ContinuousClock.now
        while let (folder, folderPath) = pending.popLast() {
            let contents: [URL]
            do {
                contents = try entries(in: folder)
            } catch {
                if folder == root || error is CancellationError { throw error }
                batch.record(error, at: folder)
                continue
            }
            for url in contents {
                try Task.checkCancellation()
                do {
                    let values = try url.resourceValues(forKeys: keys)
                    guard values.isSymbolicLink != true, values.isPackage != true else { continue }
                    if values.isDirectory == true {
                        if recursive {
                            let path = (folderPath as NSString).appendingPathComponent(url.lastPathComponent)
                            pending.append((url, path))
                        }
                    } else if values.isRegularFile == true, extensions.contains(url.pathExtension.lowercased()) {
                        batch.images.append(ImageFile(url: url, folderPath: folderPath, created: values.creationDate))
                    }
                } catch {
                    batch.record(error, at: url)
                }

                if batch.images.count >= batchSize || lastUpdate.duration(to: .now) >= .milliseconds(100) {
                    if !batch.images.isEmpty || batch.failureCount > 0 {
                        try await receive(batch)
                        batch = Batch()
                        batchSize = 512
                    }
                    lastUpdate = .now
                }
            }
        }
        try Task.checkCancellation()
        if !batch.images.isEmpty || batch.failureCount > 0 {
            try await receive(batch)
        }
    }
}
