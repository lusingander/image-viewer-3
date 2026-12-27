import Foundation
import Observation

@MainActor @Observable
final class TagLibrary {
    private let database: AppDatabase
    private(set) var revision = 0

    init(database: AppDatabase) {
        self.database = database
    }

    func tags(in folder: URL, recursive: Bool) async throws -> [String] {
        try await database.tags(in: folder, recursive: recursive)
    }

    func tags(for image: URL) async throws -> [String] {
        try await database.tags(for: image)
    }

    func paths(matchingAll names: Set<String>, in folder: URL, recursive: Bool) async throws -> Set<String> {
        try await database.paths(matchingAll: names, in: folder, recursive: recursive)
    }

    func attach(_ input: String, to image: URL) async throws {
        try await database.attach(input, to: image)
        revision += 1
    }

    func detach(_ name: String, from image: URL) async throws {
        try await database.detach(name, from: image)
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
    private(set) var names: [String]?
    private(set) var loadError: String?
    var retry = 0

    func load(_ request: Request, from library: TagLibrary) async {
        guard !Task.isCancelled else { return }
        if current?.folder != request.folder || current?.recursive != request.recursive {
            names = nil
        }
        current = request
        loadError = nil
        guard let folder = request.folder else {
            names = []
            return
        }
        do {
            let result = try await library.tags(in: folder, recursive: request.recursive)
            guard !Task.isCancelled, current == request else { return }
            names = result
        } catch {
            guard !Task.isCancelled, current == request else { return }
            names = nil
            loadError = error.localizedDescription
        }
    }
}
