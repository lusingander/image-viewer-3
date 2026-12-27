import Combine
import Foundation
import Observation

enum TagChange {
    case renamed(Tag)
    case deleted(Tag.ID)

    var id: Tag.ID {
        switch self {
        case .renamed(let tag): tag.id
        case .deleted(let id): id
        }
    }
}

@MainActor @Observable
final class TagLibrary {
    let changes = PassthroughSubject<TagChange, Never>()
    private let database: AppDatabase
    private(set) var revision = 0

    init(database: AppDatabase) {
        self.database = database
    }

    func tags(in folder: URL, recursive: Bool) async throws -> [Tag] {
        try await database.tags(in: folder, recursive: recursive)
    }

    func tags(for image: URL) async throws -> [Tag] {
        try await database.tags(for: image)
    }

    func paths(matchingAll ids: Set<Tag.ID>, in folder: URL, recursive: Bool) async throws -> Set<String> {
        try await database.paths(matchingAll: ids, in: folder, recursive: recursive)
    }

    func rename(_ tag: Tag, to input: String) async throws {
        let updated = try await database.rename(tag, to: input)
        changes.send(.renamed(updated))
        revision += 1
    }

    func tagUsages() async throws -> [TagUsage] {
        try await database.tagUsages()
    }

    func imageCount(for tag: Tag) async throws -> Int64 {
        try await database.imageCount(for: tag)
    }

    func delete(_ tag: Tag, expectedCount: Int64) async throws {
        try await database.delete(tag, expectedCount: expectedCount)
        changes.send(.deleted(tag.id))
        revision += 1
    }

    func attach(_ input: String, to image: URL, existingID: Tag.ID? = nil) async throws {
        try await database.attach(input, to: image, existingID: existingID)
        revision += 1
    }

    func detach(_ tag: Tag, from image: URL) async throws {
        try await database.detach(tag, from: image)
        revision += 1
    }
}

// Each window shares one result between its sidebar and its tag pickers.
@MainActor @Observable
final class FolderTags {
    struct Request: Equatable {
        let folder: URL?
        let recursive: Bool
        let revision: Int
        let retry: Int
    }

    private var current: Request?
    private(set) var items: [Tag]?
    private(set) var loadError: String?
    var retry = 0

    func load(_ request: Request, from library: TagLibrary) async {
        guard !Task.isCancelled else { return }
        if current?.folder != request.folder || current?.recursive != request.recursive {
            items = nil
        }
        current = request
        loadError = nil
        guard let folder = request.folder else {
            items = []
            return
        }
        do {
            let result = try await library.tags(in: folder, recursive: request.recursive)
            guard !Task.isCancelled, current == request else { return }
            items = result
        } catch {
            guard !Task.isCancelled, current == request else { return }
            items = nil
            loadError = error.localizedDescription
        }
    }
}
