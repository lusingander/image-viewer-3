import Foundation
import Observation

struct ThumbnailGridLayout: Equatable {
    static let inset = 16.0
    static let spacing = 16.0
    let columns: Int

    init(width: Double, thumbnailSize: Double) {
        columns = max(1, Int((width + Self.spacing) / (thumbnailSize + Self.spacing)))
    }
}

@MainActor @Observable
final class ImageNavigation {
    enum Direction: Int { case previous = -1, next = 1 }
    enum GridDirection { case left, right, up, down }

    var selected: URL?
    @ObservationIgnored private var lastGridIndex = 0
    private(set) var position: ImageList.Position?
    var list = ImageList() {
        didSet {
            // A scan or sort can change the index without changing the displayed file.
            if let position { open(position.file.id) }
        }
    }

    func moveSelection(_ direction: GridDirection, in grid: ThumbnailGridLayout) {
        let files = list.files
        guard !files.isEmpty else { return }

        // Reuse the last index on key repeat, but recheck it after sorting, scanning or clicking.
        let index: Int?
        if files.indices.contains(lastGridIndex), files[lastGridIndex].id == selected {
            index = lastGridIndex
        } else {
            index = selected.flatMap { list.position(of: $0)?.index }
        }

        var target = 0
        if let index {
            switch direction {
            case .left: target = index - 1
            case .right: target = index + 1
            case .up: target = index - grid.columns
            case .down:
                let last = files.count - 1
                guard index / grid.columns < last / grid.columns else { return }
                target = min(index + grid.columns, last)
            }
        }
        guard files.indices.contains(target) else { return }
        lastGridIndex = target
        selected = files[target].id
    }

    func open(_ id: URL) {
        position = list.position(of: id)
    }

    func close() {
        position = nil
    }

    func move(_ direction: Direction) {
        // Consecutive key events may arrive before SwiftUI renders the new position.
        guard let index = position?.index,
              let target = list.position(at: index + direction.rawValue) else { return }
        position = target
    }
}
