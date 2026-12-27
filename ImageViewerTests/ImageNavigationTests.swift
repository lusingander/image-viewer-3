import Foundation
import Testing

@MainActor
struct ImageNavigationTests {
    private let byName = ImageSort(field: .name)
    private let newest = ImageSort(field: .created, order: .reverse)

    @Test func removingMatchesClearsSelectionAndAdvancesWithinResults() async throws {
        let files = (1...6).map { testImage("\($0).png") }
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

    @Test func gridArrowsStartAtFirstImageAndRepeatAcrossRows() async throws {
        let files = (1...11).map { testImage("\($0).jpg") }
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

    @Test func verticalMovementRespectsShortLastRow() async throws {
        let files = (1...11).map { testImage("\($0).jpg") }
        let navigation = ImageNavigation()
        navigation.list = try await ImageList().updating(with: files, sort: byName)
        let four = ThumbnailGridLayout(width: 688, thumbnailSize: 160)
        navigation.selected = files[3].id
        navigation.moveSelection(.up, in: four)
        #expect(navigation.selected == files[3].id)
        navigation.moveSelection(.down, in: four)
        #expect(navigation.selected == files[7].id)
        navigation.moveSelection(.down, in: four)
        #expect(navigation.selected == files[10].id)
        navigation.moveSelection(.down, in: four)
        #expect(navigation.selected == files[10].id)
        navigation.moveSelection(.up, in: four)
        #expect(navigation.selected == files[6].id)
    }

    @Test func verticalMovesUseTheNewColumnCountImmediatelyAfterResizing() async throws {
        let files = (1...12).map { testImage("\($0).jpg") }
        let navigation = ImageNavigation()
        navigation.list = try await ImageList().updating(with: files, sort: byName)
        let four = ThumbnailGridLayout(width: 688, thumbnailSize: 160)
        let three = ThumbnailGridLayout(width: 687, thumbnailSize: 160)
        navigation.selected = files[1].id
        #expect(three.columns == 3)
        let move = navigation.moveSelection
        move(.down, four)
        #expect(navigation.selected == files[5].id)
        move(.up, three)
        #expect(navigation.selected == files[2].id)
        move(.down, four)
        #expect(navigation.selected == files[6].id)
        let one = ThumbnailGridLayout(width: 240, thumbnailSize: 288)
        #expect(one.columns == 1)
        move(.down, one)
        #expect(navigation.selected == files[7].id)
    }

    @Test func gridMovementTracksSelectionAcrossInsertionsAndSortChanges() async throws {
        let files = (1...6).map { testImage("\($0).jpg") }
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

    @Test func repeatedInputVisitsEveryImageInBothDirections() async throws {
        let files = (1...12).map { testImage("photos/\($0).png", Double($0)) }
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

    @Test func navigationTracksTheSameFileAcrossScanUpdates() async throws {
        let a = testImage("A/2.jpg", 1)
        let b = testImage("B/2.jpg", 2)
        let c = testImage("C/1.jpg", 3)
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
