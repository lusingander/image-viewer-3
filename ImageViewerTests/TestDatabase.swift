import Foundation
import Testing

@MainActor
func withTestDatabase(_ test: (AppDatabase, URL) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let url = directory.appending(path: "data.sqlite3")
    defer {
        do { try FileManager.default.removeItem(at: directory) }
        catch { Issue.record("一時 DB の削除失敗: \(error)") }
    }
    try await test(AppDatabase(url: url), url)
}
