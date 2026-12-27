import Foundation
import Testing

struct ImageListTests {
    private let byName = ImageSort(field: .name)
    private let newest = ImageSort(field: .created, order: .reverse)

    private func file(_ path: String, _ seconds: Double? = nil) -> ImageFile {
        ImageFile(url: URL(filePath: path), folderPath: (path as NSString).deletingLastPathComponent,
                  created: seconds.map(Date.init(timeIntervalSince1970:)))
    }

    @Test func filteringCombinesFilenameAndExactPathsWithoutChangingOrder() async throws {
        let a = file("A/川.PNG")
        let b = file("B/川.PNG")
        let c = file("A/山.png")
        let d = file("川.png/夜.jpg")
        let sort = ImageSort(field: .name, order: .reverse)
        let all = try await ImageList().updating(with: [a, b, c, d], sort: sort)
        let results = try await all.filtered(filename: ".pNg", paths: [a.url.path, c.url.path, d.url.path])
        #expect(results.sort == sort)
        #expect(results.files.map(\.id) == all.files.map(\.id).filter { $0 == a.id || $0 == c.id })
        #expect(try await all.filtered(filename: "川", paths: nil).files.count == 2)
        #expect(try await all.filtered(filename: "", paths: []).files.isEmpty)
        #expect(try await all.filtered(filename: "", paths: nil).files.count == 4)
    }

    @MainActor @Test func removingMatchesClearsSelectionAndAdvancesWithinResults() async throws {
        let files = (1...6).map { file("\($0).png") }
        let all = try await ImageList().updating(with: files, sort: ImageSort(field: .name, order: .reverse))
        let navigation = ImageNavigation()
        navigation.list = all
        navigation.selected = files[3].id
        navigation.open(files[3].id)
        navigation.list = try await all.filtered(filename: "", paths: [files[4].url.path, files[1].url.path])
        #expect(navigation.selected == nil)
        #expect(navigation.position?.file.id == files[1].id)
        #expect(navigation.position?.number == 2)
        #expect(navigation.position?.next == nil)
        navigation.list = try await all.filtered(filename: "5", paths: nil)
        #expect(navigation.position?.file.id == files[4].id)
        navigation.list = try await all.filtered(filename: "", paths: [])
        #expect(navigation.position == nil)
        navigation.list = all
        #expect(navigation.position == nil)
        #expect(navigation.selected == nil)
    }

    @Test(arguments: [ImageSort.Field.name, .folder, .created], [SortOrder.forward, .reverse])
    func mergingBatchesMatchesFullSort(field: ImageSort.Field, order: SortOrder) async throws {
        let sort = ImageSort(field: field, order: order)
        let files = [
            file("B/10.jpg", 2), file("A/2.jpg", 1), file("A/10.jpg"),
            file("B/2.jpg", 1), file("C/1.jpg", 3), file("A/1.jpg"),
            file("B/1.jpg", 2), file("A/20.jpg", 3)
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

    @MainActor @Test func gridArrowsStartAtFirstImageAndRepeatAcrossRows() async throws {
        let files = (1...11).map { file("\($0).jpg") }
        let grid = ThumbnailGridLayout(width: 688, thumbnailSize: 160)
        #expect(grid.columns == 4)
        let navigation = ImageNavigation()
        let move = navigation.moveSelection
        move(.right, grid)
        #expect(navigation.selected == nil)
        navigation.list = try await ImageList().updating(with: files, sort: byName)
        for direction in [ImageNavigation.GridDirection.left, .right, .up, .down] {
            navigation.selected = nil
            move(direction, grid)
            #expect(navigation.selected == files.first?.id)
        }
        for expected in files.dropFirst() {
            move(.right, grid)
            #expect(navigation.selected == expected.id)
        }
        move(.right, grid)
        #expect(navigation.selected == files.last?.id)
        for expected in files.reversed().dropFirst() {
            move(.left, grid)
            #expect(navigation.selected == expected.id)
        }
        move(.left, grid)
        #expect(navigation.selected == files.first?.id)
        #expect(navigation.position == nil)
    }

    @MainActor @Test func verticalMovementRespectsShortLastRowAndResizing() async throws {
        let files = (1...11).map { file("\($0).jpg") }
        let navigation = ImageNavigation()
        navigation.list = try await ImageList().updating(with: files, sort: byName)
        let four = ThumbnailGridLayout(width: 688, thumbnailSize: 160)
        let three = ThumbnailGridLayout(width: 687, thumbnailSize: 160)
        let one = ThumbnailGridLayout(width: 240, thumbnailSize: 288)
        #expect(three.columns == 3)
        #expect(one.columns == 1)
        navigation.selected = files[3].id
        navigation.moveSelection(.up, in: four)
        #expect(navigation.selected == files[3].id)
        navigation.moveSelection(.down, in: four)
        #expect(navigation.selected == files[7].id)
        navigation.moveSelection(.down, in: four)
        #expect(navigation.selected == files[10].id)
        navigation.moveSelection(.up, in: four)
        #expect(navigation.selected == files[6].id)
        navigation.moveSelection(.down, in: three)
        #expect(navigation.selected == files[9].id)
        navigation.moveSelection(.down, in: three)
        #expect(navigation.selected == files[9].id)
        navigation.moveSelection(.down, in: one)
        #expect(navigation.selected == files[10].id)
    }

    @MainActor @Test func verticalMovesUseTheNewColumnCountImmediatelyAfterResizing() async throws {
        let files = (1...12).map { file("\($0).jpg") }
        let navigation = ImageNavigation()
        navigation.list = try await ImageList().updating(with: files, sort: byName)
        let four = ThumbnailGridLayout(width: 688, thumbnailSize: 160)
        let three = ThumbnailGridLayout(width: 687, thumbnailSize: 160)
        navigation.selected = files[1].id
        let move = navigation.moveSelection
        move(.down, four)
        #expect(navigation.selected == files[5].id)
        move(.up, three)
        #expect(navigation.selected == files[2].id)
        move(.down, four)
        #expect(navigation.selected == files[6].id)
    }

    @MainActor @Test func gridMovementTracksSelectionAcrossInsertionsAndSortChanges() async throws {
        let files = (1...6).map { file("\($0).jpg") }
        let grid = ThumbnailGridLayout(width: 336, thumbnailSize: 160)
        let navigation = ImageNavigation()
        navigation.list = try await ImageList().updating(with: Array(files.dropFirst()), sort: byName)
        navigation.moveSelection(.right, in: grid)
        navigation.moveSelection(.right, in: grid)
        #expect(navigation.selected == files[2].id)
        navigation.list = try await navigation.list.updating(with: [files[0]], sort: byName)
        navigation.moveSelection(.down, in: grid)
        #expect(navigation.selected == files[4].id)
        navigation.list = try await navigation.list.updating(sort: ImageSort(field: .name, order: .reverse))
        navigation.moveSelection(.right, in: grid)
        #expect(navigation.selected == files[3].id)
        navigation.selected = files[5].id
        navigation.moveSelection(.right, in: grid)
        #expect(navigation.selected == files[4].id)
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
