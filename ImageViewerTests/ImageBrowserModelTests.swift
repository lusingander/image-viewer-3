import Foundation
import Testing

@MainActor
struct ImageBrowserModelTests {
    private let byName = ImageSort(field: .name)
    private let reversed = ImageSort(field: .name, order: .reverse)

    @Test func changedSearchCannotReplaceDisplayedResults() async throws {
        let model = ImageBrowserModel()
        let files = [testImage("a.jpg"), testImage("b.jpg")]
        model.publish(try await ImageList().updating(with: files, sort: byName), mode: .list)
        let original = try #require(model.search(filename: "", query: nil))
        await model.apply(original) { original }

        let request = try #require(model.search(filename: "a", query: nil))
        var filename = "a"
        await model.apply(request) {
            defer { filename = "b" }
            return model.search(filename: filename, query: nil)
        }
        #expect(model.applied == original)
        #expect(model.navigation.list.files.map(\.id) == files.map(\.id))

        let latest = try #require(model.search(filename: filename, query: nil))
        await model.apply(latest) { latest }
        #expect(model.navigation.list.files.map(\.name) == ["b.jpg"])
    }

    @Test func scanProgressAndSortInvalidateEarlierSearches() async throws {
        let model = ImageBrowserModel()
        let first = try await ImageList().updating(with: [testImage("a.png")], sort: byName)
        model.publish(first, mode: .list)
        let old = try #require(model.search(filename: "png", query: nil))
        let next = try await first.updating(with: [testImage("b.png")], sort: byName)
        model.publish(next, mode: .list)
        let updated = try #require(model.search(filename: "png", query: nil))
        await model.apply(old) { updated }
        #expect(model.applied == nil)
        await model.reorder { reversed }
        await model.apply(updated) { model.search(filename: "png", query: nil) }
        #expect(model.applied == nil)
        #expect(model.allImages.files.map(\.name) == ["b.png", "a.png"])
    }

    @Test func staleReorderCannotUndoNewerBatchesOrOrderChanges() async throws {
        let model = ImageBrowserModel()
        let first = try await ImageList().updating(with: [testImage("a.jpg")], sort: byName)
        let sorted = try await first.updating(sort: reversed)
        model.publish(first, mode: .list)
        model.acceptReorder(sorted, requested: byName)
        #expect(model.allImages.sort == byName)

        let next = try await first.updating(with: [testImage("b.jpg")], sort: reversed)
        model.publish(next, mode: .list)
        model.acceptReorder(sorted, requested: reversed)
        #expect(model.allImages.files.map(\.name) == ["b.jpg", "a.jpg"])
    }

    @Test func orderChangeDuringMergeRetriesTheSameBatch() async throws {
        let model = ImageBrowserModel()
        let first = try await ImageList().updating(with: [testImage("a.jpg")], sort: byName)
        var settings = BrowserSettings()
        let result = try await model.merging([testImage("b.jpg")], into: first) {
            defer { settings.sort = reversed }
            return settings
        }
        #expect(result.sort == reversed)
        #expect(result.files.map(\.name) == ["b.jpg", "a.jpg"])
    }

    @Test func gridDefersUpdatesExceptForStartupSortChangesAndCompletion() async throws {
        let model = ImageBrowserModel()
        let now = ContinuousClock.now
        let files = (1...50).map { testImage("\($0).jpg") }
        let first = try await ImageList().updating(with: [files[0]], sort: byName)
        model.publish(first, mode: .grid, now: now)
        let full = try await first.updating(with: Array(files[1..<48]), sort: byName)
        model.publish(full, mode: .grid, now: now)
        #expect(model.allImages.files.count == 48)
        let next = try await full.updating(with: [files[48]], sort: byName)
        model.publish(next, mode: .grid, now: now.advanced(by: .milliseconds(199)))
        #expect(model.allImages.files.count == 48)
        let deadline = now.advanced(by: .milliseconds(200))
        model.publish(next, mode: .grid, now: deadline)
        #expect(model.allImages.files.count == 49)
        let sorted = try await next.updating(sort: reversed)
        model.publish(sorted, mode: .grid, now: deadline)
        #expect(model.allImages.sort == reversed)
        let last = try await sorted.updating(with: [files[49]], sort: reversed)
        model.publish(last, mode: .grid, finished: true, now: deadline)
        #expect(model.allImages.files.count == 50)
    }

    @Test func completedScanIncludesEveryFileInTheRequestedOrder() async throws {
        try await withFolder { folder in
            for index in 1...60 {
                try Data().write(to: folder.appending(path: "\(index).png"))
            }
            let model = ImageBrowserModel()
            await model.scan(in: folder, recursive: false) { BrowserSettings(sort: reversed) }
            #expect(!model.scanning)
            #expect(model.scanError == nil)
            #expect(model.allImages.files.map(\.name) == (1...60).reversed().map { "\($0).png" })
        }
    }
}
