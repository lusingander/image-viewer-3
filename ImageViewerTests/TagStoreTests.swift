import Foundation
import Testing

@MainActor
struct TagStoreTests {
    @Test func browsingDoesNotRegisterImages() async throws {
        try await withTestDatabase { store, url in
            let image = url.appendingPathExtension("png")
            #expect(try await store.tags(for: image).isEmpty)
            #expect(try await store.allTags().isEmpty)
            let db = try SQLiteConnection(url: url)
            #expect(try db.strings("SELECT path FROM images").isEmpty)
            #expect(try db.strings("PRAGMA foreign_keys") == ["1"])
        }
    }

    @Test func sharedTagsSurviveReopeningAndRemovingOneLink() async throws {
        try await withTestDatabase { store, url in
            let root = url.deletingLastPathComponent()
            let a = root.appending(path: "旅の写真/100% #1.jpg")
            let b = root.appending(path: "別/100% #1.jpg")
            try await store.attach("風景", to: a)
            try await store.attach("A's", to: a)
            try await store.attach("風景", to: b)
            let db = try SQLiteConnection(url: url)
            #expect(try db.strings("SELECT path FROM images ORDER BY id") == [a.path, b.path])
            let reopened = AppDatabase(url: url)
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
        try await withTestDatabase { store, url in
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

    @Test func equivalentTagNamesShareOneNFCRecord() async throws {
        try await withTestDatabase { store, url in
            let image = url.appendingPathExtension("jpg")
            try await store.attach("カ\u{3099}ラス", to: image)
            try await store.attach("ガラス", to: image)
            let tags = try await store.tags(for: image)
            // Swift strings compare equal across canonical forms. Check the stored bytes too.
            #expect(tags.map { Array($0.utf8) } == [Array("ガラス".utf8)])
        }
    }

    @Test func failedAttachmentRollsBackImageAndTag() async throws {
        try await withTestDatabase { store, url in
            _ = try await store.allTags()
            let db = try SQLiteConnection(url: url)
            try db.execute("""
                CREATE TRIGGER fail BEFORE INSERT ON image_tags
                BEGIN SELECT RAISE(ABORT, 'save failed'); END
                """)
            let library = TagLibrary(database: store)
            let revision = library.revision
            await #expect(throws: SQLiteConnection.Failure.self) {
                try await library.attach("test", to: url.appendingPathExtension("jpg"))
            }
            #expect(library.revision == revision)
            #expect(try db.strings("SELECT path FROM images").isEmpty)
            #expect(try await store.allTags().isEmpty)
        }
    }

    @Test func folderScopeUsesLiteralPathsAndDirectoryBoundaries() async throws {
        try await withTestDatabase { store, url in
            let root = url.deletingLastPathComponent()
            let folder = root.appending(path: "旅_A%[1]'")
            let direct = folder.appending(path: "夜 景.png")
            let nested = folder.appending(path: "春/京都/朝.png")
            try await store.attach("A", to: direct)
            try await store.attach("A", to: nested)
            try await store.attach("B", to: nested)
            for neighbor in ["旅_A%[1]'集", "旅_A%[1]'0", "旅-A2[1]'", "旅_a%[1]'"] {
                try await store.attach("C", to: root.appending(path: neighbor + "/夜 景.png"))
            }

            // None of the tagged files exist on disk. The database alone defines the scope.
            #expect(try await store.tags(in: folder, recursive: false) == ["A"])
            #expect(try await store.tags(in: folder, recursive: true) == ["A", "B"])
            #expect(try await store.tags(in: root, recursive: false).isEmpty)
            #expect(try await store.tags(in: root, recursive: true) == ["A", "B", "C"])
            try await store.detach("A", from: direct)
            #expect(try await store.tags(in: folder, recursive: false).isEmpty)
            #expect(try await store.tags(in: folder, recursive: true) == ["A", "B"])
        }
    }

    @Test func matchingPathsRequireEveryTagAndRespectScope() async throws {
        try await withTestDatabase { store, url in
            let root = url.deletingLastPathComponent()
            let folder = root.appending(path: "100%_旅")
            let direct = folder.appending(path: "1.jpg")
            let nested = folder.appending(path: "春/1.jpg")
            let neighbor = root.appending(path: "100%_旅行/1.jpg")
            for image in [direct, nested, neighbor] {
                try await store.attach("A's", to: image)
                try await store.attach("風景", to: image)
            }
            try await store.attach("春", to: nested)
            let names: Set<String> = ["A's", "風景"]
            #expect(try await store.paths(matchingAll: names, in: folder, recursive: true) == [direct.path, nested.path])
            #expect(try await store.paths(matchingAll: names, in: folder, recursive: false) == [direct.path])
            #expect(try await store.paths(matchingAll: ["a's"], in: folder, recursive: true).isEmpty)
            try await store.detach("風景", from: direct)
            #expect(try await store.paths(matchingAll: names, in: folder, recursive: true) == [nested.path])
            try await store.detach("風景", from: nested)
            #expect(try await store.paths(matchingAll: names, in: folder, recursive: true).isEmpty)
        }
    }

    @Test func failedTagSearchCanRetryAndDistinguishesAnEmptyResult() async throws {
        try await withTestDatabase { _, url in
            let folder = url.deletingLastPathComponent()
            let image = folder.appending(path: "春.jpg")
            let library = TagLibrary(database: AppDatabase(url: url))
            let matches = TagMatches()
            try await library.attach("風景", to: image)
            let query = TagMatches.Query(tags: ["風景"], revision: library.revision, retry: 0)
            let db = try SQLiteConnection(url: url)
            try db.execute("BEGIN EXCLUSIVE")
            await matches.load(query, in: folder, recursive: true, from: library)
            #expect(matches.loadError != nil)
            #expect(!matches.ready(for: query))
            #expect(matches.ready(for: nil))
            try db.execute("ROLLBACK")

            let retry = TagMatches.Query(tags: query.tags, revision: library.revision, retry: 1)
            await matches.load(retry, in: folder, recursive: true, from: library)
            #expect(matches.loadError == nil)
            #expect(matches.ready(for: retry))
            #expect(matches.paths == [image.path])
            try await library.detach("風景", from: image)
            let updated = TagMatches.Query(tags: query.tags, revision: library.revision, retry: 1)
            #expect(!matches.ready(for: updated))
            await matches.load(updated, in: folder, recursive: true, from: library)
            #expect(matches.ready(for: updated))
            #expect(matches.paths == [])
            #expect(matches.loadError == nil)
        }
    }

    @Test func rootScopeDoesNotDuplicateTheSeparator() async throws {
        try await withTestDatabase { store, _ in
            let root = URL(filePath: "/", directoryHint: .isDirectory)
            try await store.attach("A", to: root.appending(path: "a.jpg"))
            try await store.attach("B", to: root.appending(path: "folder/b.jpg"))
            #expect(try await store.tags(in: root, recursive: false) == ["A"])
            #expect(try await store.tags(in: root, recursive: true) == ["A", "B"])
        }
    }

    @Test func windowsUseIndependentScopesAndShareCommittedUpdates() async throws {
        try await withTestDatabase { _, url in
            let library = TagLibrary(database: AppDatabase(url: url))
            let first = FolderTags()
            let second = FolderTags()
            let root = url.deletingLastPathComponent()
            let child = root.appending(path: "旅行")
            let image = child.appending(path: "a.jpg")
            @MainActor func request(_ folder: URL?, recursive: Bool = false) -> FolderTags.Request {
                FolderTags.Request(folder: folder, recursive: recursive, revision: library.revision, retry: 0)
            }
            try await library.attach("A", to: root.appending(path: "b.jpg"))
            try await library.attach("B", to: image)
            await first.load(request(root), from: library)
            await second.load(request(child), from: library)
            #expect(first.names == ["A"])
            #expect(second.names == ["B"])
            await first.load(request(root, recursive: true), from: library)
            #expect(first.names == ["A", "B"])
            #expect(second.names == ["B"])
            try await library.detach("B", from: image)
            await first.load(request(root, recursive: true), from: library)
            await second.load(request(child), from: library)
            #expect(first.names == ["A"])
            #expect(second.names == [])
            await first.load(request(nil), from: library)
            #expect(first.names == [])
        }
    }

    @Test func folderTagsCanRetryAfterDatabaseLockIsReleased() async throws {
        try await withTestDatabase { store, url in
            try await store.attach("旅行", to: url.appendingPathExtension("jpg"))
            let db = try SQLiteConnection(url: url)
            try db.execute("BEGIN EXCLUSIVE")
            let library = TagLibrary(database: AppDatabase(url: url))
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
        try await withTestDatabase { store, url in
            let folder = url.deletingLastPathComponent()
            let image = folder.appending(path: "a.jpg")
            let library = TagLibrary(database: AppDatabase(url: url))
            try #require(try await library.tags(in: folder, recursive: true).isEmpty)
            let beforeAttach = library.revision
            try await library.attach(" 旅行 ", to: image)
            let revision = library.revision
            #expect(revision > beforeAttach)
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
        try await withTestDatabase { store, url in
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
            #expect(try await store.tags(for: old.appending(path: "a.jpg")) == ["A"])
            #expect(try await store.tags(for: old.appending(path: "b.jpg")) == ["B"])
            #expect(try await store.tags(for: new.appending(path: "a.jpg")).isEmpty)
            #expect(try await store.tags(for: new.appending(path: "b.jpg")) == ["C"])
        }
    }
}
