import Foundation
import Observation

struct ImageFilter: Equatable {
    var filename = ""
    var tags: [Tag.ID: Tag] = [:]

    mutating func apply(_ change: TagChange) {
        switch change {
        case .renamed(let tag):
            if tags[tag.id] != nil { tags[tag.id] = tag }
        case .deleted(let id):
            tags.removeValue(forKey: id)
        }
    }

    var isActive: Bool { !filename.isEmpty || !tags.isEmpty }
}

// A single browser has a fixed folder and recursion setting. Only tag changes
// require another query, independent of typing, sorting and incoming scan batches.
@MainActor @Observable
final class TagMatches {
    struct Query: Equatable {
        let tags: Set<Tag.ID>
        let revision: Int
        let retry: Int
    }

    private(set) var paths: Set<String>?
    private(set) var loadError: String?
    private var current: Query?

    func ready(for query: Query?) -> Bool {
        query == nil || (current == query && paths != nil)
    }

    func load(_ query: Query?, in folder: URL, recursive: Bool, from library: TagLibrary) async {
        guard !Task.isCancelled else { return }
        current = query
        loadError = nil
        paths = nil
        guard let query else { return }
        do {
            let result = try await library.paths(matchingAll: query.tags, in: folder, recursive: recursive)
            guard !Task.isCancelled, current == query else { return }
            paths = result
        } catch {
            guard !Task.isCancelled, current == query else { return }
            loadError = error.localizedDescription
        }
    }
}
