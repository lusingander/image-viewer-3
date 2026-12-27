import Foundation
import Testing

@MainActor
struct FolderMoveTests {
    // Keep this statement in sync with the manual maintenance instructions.
    private func move(_ db: SQLiteConnection, from old: URL, to new: URL) throws {
        try db.execute("BEGIN IMMEDIATE")
        try db.execute("""
            UPDATE OR ROLLBACK images
            SET path = :new_prefix || substr(path, length(:old_prefix) + 1)
            WHERE substr(path, 1, length(:old_prefix)) = :old_prefix
            """, [new.path + "/", old.path + "/"])
        try db.execute("COMMIT")
    }

    @Test func movingFolderKeepsLinksAndSkipsNeighboringFolders() async throws {
        try await withTestDatabase { store, url in
            let old = url.appending(path: "写真")
            let new = url.appending(path: "移動先")
            let neighbor = url.appending(path: "写真集/a.jpg")
            try await store.attach("A", to: old.appending(path: "a.jpg"))
            try await store.attach("B", to: old.appending(path: "夜/写真/b.jpg"))
            try await store.attach("C", to: neighbor)
            try move(SQLiteConnection(url: url), from: old, to: new)
            #expect(try await store.tags(for: old.appending(path: "a.jpg")).isEmpty)
            #expect(try await store.tags(for: new.appending(path: "a.jpg")).map(\.name) == ["A"])
            #expect(try await store.tags(for: new.appending(path: "夜/写真/b.jpg")).map(\.name) == ["B"])
            #expect(try await store.tags(for: neighbor).map(\.name) == ["C"])
        }
    }

    @Test func conflictingPathRollsBackEntireMove() async throws {
        try await withTestDatabase { store, url in
            let old = url.appending(path: "old")
            let new = url.appending(path: "new")
            try await store.attach("A", to: old.appending(path: "a.jpg"))
            try await store.attach("B", to: old.appending(path: "b.jpg"))
            try await store.attach("C", to: new.appending(path: "b.jpg"))
            let db = try SQLiteConnection(url: url)
            #expect(throws: SQLiteConnection.Failure.self) {
                try move(db, from: old, to: new)
            }
            // A new transaction must be possible on the same connection.
            try db.transaction {}
            #expect(try await store.tags(for: old.appending(path: "a.jpg")).map(\.name) == ["A"])
            #expect(try await store.tags(for: old.appending(path: "b.jpg")).map(\.name) == ["B"])
            #expect(try await store.tags(for: new.appending(path: "a.jpg")).isEmpty)
            #expect(try await store.tags(for: new.appending(path: "b.jpg")).map(\.name) == ["C"])
        }
    }
}
