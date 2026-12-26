import Foundation
import Observation

@MainActor @Observable
final class ImageNavigation {
    enum Direction: Int { case previous = -1, next = 1 }

    private(set) var position: ImageList.Position?
    var list = ImageList() {
        didSet {
            // A scan or sort can change the index without changing the displayed file.
            if let position { open(position.file.id) }
        }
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
