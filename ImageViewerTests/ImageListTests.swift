import Foundation
import Testing

struct ImageListTests {
    private let byName = ImageSort(field: .name)
    private let newest = ImageSort(field: .created, order: .reverse)

    private func file(_ path: String, _ seconds: Double? = nil) -> ImageFile {
        ImageFile(url: URL(filePath: path), created: seconds.map(Date.init(timeIntervalSince1970:)))
    }

    @Test func sortedBatchesAndDuplicateNames() async throws {
        let a = file("A/2.jpg", 1)
        let b = file("B/2.jpg", 1)
        let ten = file("10.jpg", 2)
        let undated = file("1.jpg")
        let initial = try await ImageList().updating(with: [ten, b], sort: byName)
        let merged = try await initial.updating(with: [a, undated], sort: byName)
        #expect(merged.files.map(\.id) == [undated.id, a.id, b.id, ten.id])
        let sorted = try await merged.updating(sort: newest)
        #expect(sorted.files.map(\.id) == [ten.id, b.id, a.id, undated.id])
        #expect(sorted.position(of: b.id)?.number == 2)
        #expect(sorted.position(of: b.id)?.previous == ten.id)
        #expect(sorted.position(of: b.id)?.next == a.id)
        #expect(sorted.position(of: ten.id)?.previous == nil)
        #expect(sorted.position(of: undated.id)?.next == nil)
    }

    @Test func selectionSurvivesInsertionsAndSortChanges() async throws {
        let item = file("1.png", 1)
        let other = file("2.png", 2)
        let list = try await ImageList().updating(with: [item], sort: byName)
        let only = try #require(list.position(of: item.id))
        #expect(only.previous == nil && only.next == nil)
        #expect(list.position(of: other.id) == nil)
        let updated = try await list.updating(with: [other], sort: newest)
        #expect(updated.position(of: item.id)?.number == 2)
        #expect(updated.position(of: item.id)?.previous == other.id)
    }
}
