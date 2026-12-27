import Foundation
import Testing

@MainActor
struct TagLibraryTests {
    @Test func failedTagSearchCanRetryAndDistinguishesAnEmptyResult() async throws {
        try await withTestDatabase { _, url in
            let folder = url.deletingLastPathComponent()
            let image = folder.appending(path: "春.jpg")
            let library = TagLibrary(database: AppDatabase(url: url))
            let matches = TagMatches()
            try await library.attach("風景", to: image)
            let tag = try #require(try await library.tags(for: image).first)
            let query = TagMatches.Query(tags: [tag.id], revision: library.revision, retry: 0)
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
            try await library.detach(tag, from: image)
            let updated = TagMatches.Query(tags: query.tags, revision: library.revision, retry: 1)
            #expect(!matches.ready(for: updated))
            await matches.load(updated, in: folder, recursive: true, from: library)
            #expect(matches.ready(for: updated))
            #expect(matches.paths == [])
            #expect(matches.loadError == nil)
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
            #expect(first.items?.map(\.name) == ["A"])
            #expect(second.items?.map(\.name) == ["B"])
            await first.load(request(root, recursive: true), from: library)
            #expect(first.items?.map(\.name) == ["A", "B"])
            #expect(second.items?.map(\.name) == ["B"])
            try await library.detach(try #require(second.items?.first), from: image)
            await first.load(request(root, recursive: true), from: library)
            await second.load(request(child), from: library)
            #expect(first.items?.map(\.name) == ["A"])
            #expect(second.items?.map(\.name) == [])
            await first.load(request(nil), from: library)
            #expect(first.items?.map(\.name) == [])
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
            #expect(tags.items == nil)
            #expect(tags.loadError != nil)
            try db.execute("ROLLBACK")
            await tags.load(request, from: library)
            #expect(tags.loadError == nil)
            #expect(tags.items?.map(\.name) == ["旅行"])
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
            let tag = try #require(try await library.tags(for: image).first)
            #expect(revision > beforeAttach)
            let db = try SQLiteConnection(url: url)
            try db.execute("""
                CREATE TRIGGER fail BEFORE DELETE ON image_tags
                BEGIN SELECT RAISE(ABORT, 'delete failed'); END
                """)
            await #expect(throws: SQLiteConnection.Failure.self) {
                try await library.detach(tag, from: image)
            }
            #expect(library.revision == revision)
            #expect(try await library.tags(for: image).map(\.name) == ["旅行"])
            try db.execute("DROP TRIGGER fail")
            try await library.detach(tag, from: image)
            #expect(library.revision > revision)
            #expect(try await library.tags(for: image).isEmpty)
            #expect(try await library.tags(in: folder, recursive: true).isEmpty)
            #expect(try await store.allTags() == ["旅行"])
        }
    }
}
