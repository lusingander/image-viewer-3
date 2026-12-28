import Foundation
import Observation

@MainActor @Observable
final class RecentFolders {
    private let database: AppDatabase
    private(set) var revision = 0

    init(database: AppDatabase) {
        self.database = database
    }

    func entries() async throws -> [RecentFolder] {
        let folders = try await database.recentFolders()
        return folders.map { RecentFolder(url: $0, among: folders) }
    }

    func record(_ folder: URL) async throws {
        try await database.recordRecentFolder(folder)
        revision += 1
    }

    func remove(_ folder: URL) async throws {
        try await database.removeRecentFolder(folder)
        revision += 1
    }

    func clear() async throws {
        try await database.clearRecentFolders()
        revision += 1
    }
}

struct RecentFolder: Identifiable {
    let url: URL
    let parent: String?
    var id: URL { url }

    init(url: URL, among folders: [URL]) {
        self.url = url
        let others = folders.filter { $0 != url && $0.lastPathComponent == url.lastPathComponent }
            .map { $0.deletingLastPathComponent().pathComponents }
        guard !others.isEmpty else {
            parent = nil
            return
        }
        let components = url.deletingLastPathComponent().pathComponents
        // Only show as many trailing parent components as needed to distinguish names.
        for index in components.indices.reversed() {
            let suffix = components[index...]
            if !others.contains(where: { $0.suffix(suffix.count).elementsEqual(suffix) }) {
                parent = NSString.path(withComponents: Array(suffix))
                return
            }
        }
        parent = url.deletingLastPathComponent().path
    }
}
