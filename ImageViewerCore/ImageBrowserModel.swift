import Foundation
import Observation

struct BrowserSettings {
    enum Mode { case grid, list }

    static let thumbnailRange = 96.0...288.0
    static let thumbnailStep = 16.0

    var mode = Mode.grid
    var sort = ImageSort(field: .name)
    var recursive = true
    var thumbnailSize = 160.0
}

@MainActor @Observable
final class ImageBrowserModel {
    let navigation = ImageNavigation()
    let matches = TagMatches()
    private(set) var allImages = ImageList()
    private(set) var applied: Search?
    private(set) var scanning = true
    private(set) var scanError: String?
    private(set) var failureCount = 0
    private(set) var firstFailure: String?
    @ObservationIgnored private var nextGridUpdate = ContinuousClock.now

    struct Search: Equatable {
        let filename: String
        let query: TagMatches.Query?
        let count: Int
        let sort: ImageSort
    }

    func search(filename: String, query: TagMatches.Query?) -> Search? {
        guard matches.ready(for: query) else { return nil }
        return Search(filename: filename, query: query, count: allImages.files.count, sort: allImages.sort)
    }

    func loadTags(_ query: TagMatches.Query?, in folder: URL, recursive: Bool, from library: TagLibrary,
                  current: () -> TagMatches.Query?) async {
        guard query == current() else { return }
        await matches.load(query, in: folder, recursive: recursive, from: library)
        if !Task.isCancelled, matches.loadError != nil, query == current() {
            navigation.list = ImageList()
            applied = nil
        }
    }

    // Read the live inputs again after suspending. The view owns the window's settings and filter.
    func apply(_ request: Search, current: () -> Search?) async {
        guard request == current() else { return }
        do {
            let paths = request.query == nil ? nil : matches.paths
            let result = try await allImages.filtered(filename: request.filename, paths: paths)
            guard !Task.isCancelled, request == current() else { return }
            navigation.list = result
            applied = request
        } catch is CancellationError {
            return
        } catch {
            scanError = error.localizedDescription
        }
    }

    func reorder(sort: () -> ImageSort) async {
        let requested = sort()
        guard allImages.sort != requested else { return }
        do {
            let sorted = try await allImages.updating(sort: requested)
            acceptReorder(sorted, requested: sort())
        } catch is CancellationError {
            return
        } catch {
            scanError = error.localizedDescription
        }
    }

    func acceptReorder(_ sorted: ImageList, requested: ImageSort) {
        // A newer batch already includes the requested order.
        guard !Task.isCancelled, sorted.sort == requested, sorted.files.count == allImages.files.count else { return }
        allImages = sorted
    }

    func scan(in folder: URL, recursive: Bool, settings: @MainActor () -> BrowserSettings) async {
        guard scanning, !Task.isCancelled else { return }
        // Discard partial results if SwiftUI restarts an interrupted scan.
        allImages = ImageList()
        failureCount = 0
        firstFailure = nil
        var scanned = ImageList()
        do {
            try await FolderScanner.scan(in: folder, recursive: recursive) { batch in
                try Task.checkCancellation()
                self.failureCount += batch.failureCount
                if self.firstFailure == nil { self.firstFailure = batch.firstFailure }
                scanned = try await self.merging(batch.images, into: scanned, settings: settings)
                self.publish(scanned, mode: settings().mode)
            }
            if scanned.files.count > allImages.files.count {
                let final = try await merging([], into: scanned, settings: settings)
                publish(final, mode: settings().mode, finished: true)
            }
        } catch {
            guard !Task.isCancelled else { return }
            scanError = error.localizedDescription
        }
        if !Task.isCancelled { scanning = false }
    }

    func merging(_ images: [ImageFile], into scanned: ImageList,
                 settings: () -> BrowserSettings) async throws -> ImageList {
        // Retry the same batch if the user changed the order while sorting.
        while true {
            let updated = try await scanned.updating(with: images, sort: settings().sort)
            try Task.checkCancellation()
            if updated.sort == settings().sort { return updated }
        }
    }

    func publish(_ scanned: ImageList, mode: BrowserSettings.Mode, finished: Bool = false,
                 now: ContinuousClock.Instant = .now) {
        // A slow directory enumeration can yield just one file in the first batch.
        guard finished || mode == .list || allImages.files.count < FolderScanner.initialBatchSize ||
              scanned.sort != allImages.sort || now >= nextGridUpdate else { return }
        allImages = scanned
        nextGridUpdate = now.advanced(by: .milliseconds(200))
    }
}
