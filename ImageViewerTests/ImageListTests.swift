import Foundation
import Testing

struct ImageListTests {
    private let byName = ImageSort(field: .name)
    private let newest = ImageSort(field: .created, order: .reverse)

    @Test func filteringCombinesFilenameAndExactPathsWithoutChangingOrder() async throws {
        let a = testImage("A/川.PNG")
        let b = testImage("B/川.PNG")
        let c = testImage("A/山.png")
        let d = testImage("川.png/夜.jpg")
        let sort = ImageSort(field: .name, order: .reverse)
        let all = try await ImageList().updating(with: [a, b, c, d], sort: sort)
        let results = try await all.filtered(filename: ".pNg", paths: [a.url.path, c.url.path, d.url.path])
        #expect(results.sort == sort)
        #expect(results.files.map(\.id) == all.files.map(\.id).filter { $0 == a.id || $0 == c.id })
        #expect(try await all.filtered(filename: "川", paths: nil).files.count == 2)
        #expect(try await all.filtered(filename: "", paths: []).files.isEmpty)
        #expect(try await all.filtered(filename: "", paths: nil).files.count == 4)
    }

    @Test(arguments: [ImageSort.Field.name, .folder, .created], [SortOrder.forward, .reverse])
    func mergingBatchesMatchesFullSort(field: ImageSort.Field, order: SortOrder) async throws {
        let sort = ImageSort(field: field, order: order)
        let files = [
            testImage("B/10.jpg", 2), testImage("A/2.jpg", 1), testImage("A/10.jpg"),
            testImage("B/2.jpg", 1), testImage("C/1.jpg", 3), testImage("A/1.jpg"),
            testImage("B/1.jpg", 2), testImage("A/20.jpg", 3)
        ]
        for size in [1, 2, 3] {
            var list = ImageList()
            for start in stride(from: 0, to: files.count, by: size) {
                let end = min(start + size, files.count)
                list = try await list.updating(with: Array(files[start..<end]), sort: sort)
                let expected = files[..<end].sorted(using: sort)
                #expect(list.files.map(\.id) == expected.map(\.id))
            }
        }
    }

    @Test func sortedBatchesAndDuplicateNames() async throws {
        let a = testImage("A/2.jpg", 1)
        let b = testImage("B/2.jpg", 1)
        let ten = testImage("10.jpg", 2)
        let undated = testImage("1.jpg")
        let initial = try await ImageList().updating(with: [ten, b], sort: byName)
        let merged = try await initial.updating(with: [a, undated], sort: byName)
        #expect(merged.files.map(\.id) == [undated.id, a.id, b.id, ten.id])
        let sorted = try await initial.updating(with: [a, undated], sort: newest)
        #expect(sorted.files.map(\.id) == [ten.id, b.id, a.id, undated.id])
        #expect(sorted.position(of: b.id)?.number == 2)
        #expect(sorted.position(of: b.id)?.previous == ten.id)
        #expect(sorted.position(of: b.id)?.next == a.id)
        #expect(sorted.position(of: ten.id)?.previous == nil)
        #expect(sorted.position(of: undated.id)?.next == nil)
    }

    @Test func folderOrderGroupsNestedFilesAndBreaksTiesByName() async throws {
        let a = testImage("写真/旅行 2/夜/2.png")
        let b = testImage("写真/旅行 2/夜/10.png")
        let c = testImage("写真/旅行 10/夜/2.png")
        let asc = ImageSort(field: .folder)
        let first = try await ImageList().updating(with: [c, a], sort: asc)
        let merged = try await first.updating(with: [b], sort: asc)
        #expect(merged.files.map(\.id) == [a.id, b.id, c.id])
        let reversed = try await merged.updating(sort: ImageSort(field: .folder, order: .reverse))
        #expect(reversed.files.map(\.id) == [c.id, b.id, a.id])
    }

    @Test func singleImageHasNoNeighbors() async throws {
        let item = testImage("1.png", 1)
        let other = testImage("2.png", 2)
        let list = try await ImageList().updating(with: [item], sort: byName)
        let only = try #require(list.position(of: item.id))
        #expect(only.previous == nil && only.next == nil)
        #expect(list.position(of: other.id) == nil)
    }
}
