import Foundation
import Observation

struct ThumbnailGridLayout: Equatable {
    static let inset = 16.0
    static let spacing = 16.0
    static let rowSpacing = 18.0
    static let cellPadding = 5.0
    static let captionSpacing = 6.0
    let columns: Int
    let thumbnailSize: Double
    let captionHeight: Double

    init(width: Double, thumbnailSize: Double, captionHeight: Double = 18) {
        columns = max(1, Int((width + Self.spacing) / (thumbnailSize + Self.spacing)))
        self.thumbnailSize = thumbnailSize
        self.captionHeight = captionHeight.rounded(.up)
    }

    func scrollOffset(for index: Int, visible: CGRect) -> Double? {
        guard visible.height > 0 else { return nil }
        // All rows have the same height, including the filename and the selection border.
        let height = thumbnailSize + Self.captionSpacing + captionHeight + 2 * Self.cellPadding
        let top = Self.inset + Double(index / columns) * (height + Self.rowSpacing)
        let bottom = top + height
        // Keep the filename visible even if the viewport is shorter than a single row.
        if height > visible.height || bottom > visible.maxY {
            let y = bottom - visible.height
            return y == visible.minY ? nil : y
        }
        return top < visible.minY ? top : nil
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
            if selected != nil, selectedIndex == nil { selected = nil }
            guard let current = position else { return }
            if let updated = list.position(of: current.file.id) {
                position = updated
            } else {
                // A filter change can remove multiple files before and after the current one.
                let next = list.files.firstIndex { list.sort.compare(current.file, $0) == .orderedAscending }
                position = list.position(at: next ?? (list.files.count - 1))
            }
        }
    }

    var selectedIndex: Int? {
        // Reuse the last index on key repeat, but recheck it after sorting, scanning or clicking.
        if list.files.indices.contains(lastGridIndex), list.files[lastGridIndex].id == selected {
            return lastGridIndex
        }
        return selected.flatMap { list.position(of: $0)?.index }
    }

    func moveSelection(_ direction: GridDirection, in grid: ThumbnailGridLayout) {
        let files = list.files
        guard !files.isEmpty else { return }

        var target = 0
        if let index = selectedIndex {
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
