import Foundation
import Testing

struct ImageListTests {
    private let byName = ImageSort(field: .name)
    private let newest = ImageSort(field: .created, order: .reverse)

    private func file(_ path: String, _ seconds: Double? = nil) -> ImageFile {
        ImageFile(url: URL(filePath: path), folderPath: (path as NSString).deletingLastPathComponent,
                  created: seconds.map(Date.init(timeIntervalSince1970:)))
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

    @Test func folderOrderGroupsNestedFilesAndBreaksTiesByName() async throws {
        let a = file("写真/旅行 2/夜/2.png")
        let b = file("写真/旅行 2/夜/10.png")
        let c = file("写真/旅行 10/夜/2.png")
        let asc = ImageSort(field: .folder)
        let first = try await ImageList().updating(with: [c, a], sort: asc)
        let merged = try await first.updating(with: [b], sort: asc)
        #expect(merged.files.map(\.id) == [a.id, b.id, c.id])
        let reversed = try await merged.updating(sort: ImageSort(field: .folder, order: .reverse))
        #expect(reversed.files.map(\.id) == [c.id, b.id, a.id])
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

    @MainActor @Test func repeatedInputVisitsEveryImageInBothDirections() async throws {
        let files = (1...12).map { file("photos/\($0).png", Double($0)) }
        let navigation = ImageNavigation()
        navigation.list = try await ImageList().updating(with: files.reversed(), sort: byName)
        navigation.open(files[0].id)
        // Reuse the same handler without yielding to a render pass.
        let move = navigation.move
        for expected in files.dropFirst() {
            move(.next)
            #expect(navigation.position?.file.id == expected.id)
        }
        move(.next)
        #expect(navigation.position?.number == files.count)
        for expected in files.reversed().dropFirst() {
            move(.previous)
            #expect(navigation.position?.file.id == expected.id)
        }
        move(.previous)
        #expect(navigation.position?.number == 1)
    }

    @MainActor @Test func navigationTracksTheSameFileAcrossScanUpdates() async throws {
        let a = file("A/2.jpg", 1)
        let b = file("B/2.jpg", 2)
        let c = file("C/1.jpg", 3)
        let navigation = ImageNavigation()
        navigation.list = try await ImageList().updating(with: [b, a], sort: byName)
        navigation.open(b.id)
        let move = navigation.move
        navigation.list = try await navigation.list.updating(with: [c], sort: byName)
        #expect(navigation.position?.number == 3)
        move(.previous)
        #expect(navigation.position?.file.id == a.id)
        navigation.list = try await navigation.list.updating(sort: newest)
        #expect(navigation.position?.number == 3)
        move(.previous)
        #expect(navigation.position?.file.id == b.id)
        move(.previous)
        #expect(navigation.position?.file.id == c.id)
        navigation.close()
        move(.next)
        #expect(navigation.position == nil)
    }
}
