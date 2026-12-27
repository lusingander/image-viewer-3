import Foundation
import Testing

@MainActor
struct TagStoreTests {
    private func withStore(_ test: (TagStore, URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let url = directory.appending(path: "data.sqlite3")
        defer {
            do { try FileManager.default.removeItem(at: directory) }
            catch { Issue.record("一時 DB の削除失敗: \(error)") }
        }
        try await test(TagStore(url: url), url)
    }

    @Test func browsingDoesNotRegisterImages() async throws {
        try await withStore { store, url in
            let image = url.appendingPathExtension("png")
            #expect(try await store.tags(for: image).isEmpty)
            #expect(try await store.allTags().isEmpty)
            let db = try SQLiteConnection(url: url)
            #expect(try db.strings("SELECT path FROM images").isEmpty)
            #expect(try db.strings("PRAGMA foreign_keys") == ["1"])
        }
    }

    @Test func sharedTagsSurviveReopeningAndRemovingOneLink() async throws {
        try await withStore { store, url in
            let root = url.deletingLastPathComponent()
            let a = root.appending(path: "旅の写真/100% #1.jpg")
            let b = root.appending(path: "別/100% #1.jpg")
            try await store.attach("風景", to: a)
            try await store.attach("A's", to: a)
            try await store.attach("風景", to: b)
            let db = try SQLiteConnection(url: url)
            #expect(try db.strings("SELECT path FROM images ORDER BY id") == [a.path, b.path])
            let reopened = TagStore(url: url)
            #expect(try await reopened.tags(for: a) == ["A's", "風景"])
            #expect(try await reopened.tags(for: b) == ["風景"])
            try await reopened.detach("風景", from: a)
            #expect(try await store.tags(for: a) == ["A's"])
            #expect(try await store.tags(for: b) == ["風景"])
            try await reopened.detach("風景", from: b)
            #expect(try await store.tags(for: b).isEmpty)
            #expect(try await store.allTags() == ["A's", "風景"])
        }
    }

    @Test func trimsNamesRejectsBlanksAndPreservesCase() async throws {
        try await withStore { store, url in
            let image = url.appendingPathExtension("jpg")
            await #expect(throws: SQLiteConnection.Failure.self) {
                try await store.attach(" \t　\n", to: image)
            }
            try await store.attach("　Photo\n", to: image)
            try await store.attach("Photo", to: image)
            try await store.attach("photo", to: image)
            let tags = try await store.tags(for: image)
            #expect(tags.sorted() == ["Photo", "photo"])
            #expect(try await store.allTags() == tags)
        }
    }

    @Test func failedAttachmentRollsBackImageAndTag() async throws {
        try await withStore { store, url in
            _ = try await store.allTags()
            let db = try SQLiteConnection(url: url)
            try db.execute("""
                CREATE TRIGGER fail BEFORE INSERT ON image_tags
                BEGIN SELECT RAISE(ABORT, 'save failed'); END
                """)
            await #expect(throws: SQLiteConnection.Failure.self) {
                try await store.attach("test", to: url.appendingPathExtension("jpg"))
            }
            #expect(try db.strings("SELECT path FROM images").isEmpty)
            #expect(try await store.allTags().isEmpty)
        }
    }

    @Test func folderTagsCanRetryAfterDatabaseLockIsReleased() async throws {
        try await withStore { store, url in
            try await store.attach("旅行", to: url.appendingPathExtension("jpg"))
            let db = try SQLiteConnection(url: url)
            try db.execute("BEGIN EXCLUSIVE")
            let library = TagLibrary(url: url)
            let tags = FolderTags()
            let request = FolderTags.Request(folder: url.deletingLastPathComponent(), recursive: true,
                                             revision: library.revision, retry: 0)
            await tags.load(request, from: library)
            #expect(tags.names == nil)
            #expect(tags.loadError != nil)
            try db.execute("ROLLBACK")
            await tags.load(request, from: library)
            #expect(tags.loadError == nil)
            #expect(tags.names == ["旅行"])
        }
    }

    @Test func libraryPublishesOnlyCommittedChanges() async throws {
        try await withStore { store, url in
            let folder = url.deletingLastPathComponent()
            let image = folder.appending(path: "a.jpg")
            let library = TagLibrary(url: url)
            try #require(try await library.tags(in: folder, recursive: true).isEmpty)
            try await library.attach(" 旅行 ", to: image)
            let revision = library.revision
            let db = try SQLiteConnection(url: url)
            try db.execute("""
                CREATE TRIGGER fail BEFORE DELETE ON image_tags
                BEGIN SELECT RAISE(ABORT, 'delete failed'); END
                """)
            await #expect(throws: SQLiteConnection.Failure.self) {
                try await library.detach("旅行", from: image)
            }
            #expect(library.revision == revision)
            #expect(try await library.tags(for: image) == ["旅行"])
            try db.execute("DROP TRIGGER fail")
            try await library.detach("旅行", from: image)
            #expect(library.revision > revision)
            #expect(try await library.tags(for: image).isEmpty)
            #expect(try await library.tags(in: folder, recursive: true).isEmpty)
            #expect(try await store.allTags() == ["旅行"])
        }
    }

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
        try await withStore { store, url in
            let old = url.appending(path: "写真")
            let new = url.appending(path: "移動先")
            let neighbor = url.appending(path: "写真集/a.jpg")
            try await store.attach("A", to: old.appending(path: "a.jpg"))
            try await store.attach("B", to: old.appending(path: "夜/写真/b.jpg"))
            try await store.attach("C", to: neighbor)
            try move(SQLiteConnection(url: url), from: old, to: new)
            #expect(try await store.tags(for: old.appending(path: "a.jpg")).isEmpty)
            #expect(try await store.tags(for: new.appending(path: "a.jpg")) == ["A"])
            #expect(try await store.tags(for: new.appending(path: "夜/写真/b.jpg")) == ["B"])
            #expect(try await store.tags(for: neighbor) == ["C"])
        }
    }

    @Test func conflictingPathRollsBackEntireMove() async throws {
        try await withStore { store, url in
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
            #expect(try await store.tags(for: old.appending(path: "a.jpg")) == ["A"])
            #expect(try await store.tags(for: old.appending(path: "b.jpg")) == ["B"])
            #expect(try await store.tags(for: new.appending(path: "a.jpg")).isEmpty)
            #expect(try await store.tags(for: new.appending(path: "b.jpg")) == ["C"])
        }
    }
}
