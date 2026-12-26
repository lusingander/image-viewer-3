import Foundation
import Observation

@MainActor @Observable
final class TagLibrary {
    private let store: TagStore
    private(set) var names: [String]?
    private(set) var loadError: String?
    private(set) var revision = 0
    private var loading = false

    init(url: URL) {
        store = TagStore(url: url)
    }

    func load() async {
        guard names == nil, !loading else { return }
        loading = true
        defer { loading = false }
        loadError = nil
        do {
            names = try await store.allTags()
            revision += 1
        } catch {
            loadError = error.localizedDescription
        }
    }

    func tags(for image: URL) async throws -> [String] {
        try await store.tags(for: image)
    }

    func attach(_ input: String, to image: URL) async throws {
        let name = try await store.attach(input, to: image)
        if var updated = names, !updated.contains(name) {
            updated.append(name)
            names = updated.sorted(by: TagStore.byName)
        }
        revision += 1
    }

    func detach(_ name: String, from image: URL) async throws {
        try await store.detach(name, from: image)
        revision += 1
    }
}
