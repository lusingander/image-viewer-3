import Foundation
import Testing

func testImage(_ path: String, _ seconds: Double? = nil) -> ImageFile {
    ImageFile(url: URL(filePath: path), folderPath: (path as NSString).deletingLastPathComponent,
              created: seconds.map(Date.init(timeIntervalSince1970:)))
}

@MainActor
func withFolder(_ test: (URL) async throws -> Void) async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer {
        do { try FileManager.default.removeItem(at: root) }
        catch { Issue.record("一時フォルダの削除失敗: \(error)") }
    }
    try await test(root)
}

@MainActor
func withTestDatabase(_ test: (AppDatabase, URL) async throws -> Void) async throws {
    try await withFolder { directory in
        let url = directory.appending(path: "data.sqlite3")
        try await test(AppDatabase(url: url), url)
    }
}

extension AppDatabase {
    func allTags() throws -> [String] {
        try connection().strings("SELECT name FROM tags").sorted()
    }
}
