import Foundation
import Testing

@MainActor
struct TagManagementTests {
    @Test func renamePreservesLinksAndSelectedFiltersAcrossFolders() async throws {
        try await withTestDatabase { store, url in
            let library = TagLibrary(database: store)
            let root = url.deletingLastPathComponent()
            let a = root.appending(path: "a.jpg")
            let b = root.appending(path: "旅行/b.jpg")
            try await library.attach("風景", to: a)
            try await library.attach("風景", to: b)
            let tag = try #require(try await library.tags(for: a).first)
            var selected = ImageFilter(filename: "a", tags: [tag.id: tag])
            var other = ImageFilter()
            let subscription = library.changes.sink {
                selected.apply($0)
                other.apply($0)
            }
            defer { subscription.cancel() }

            try await library.rename(tag, to: "　カ\u{3099}ラス\n")
            let updated = Tag(id: tag.id, name: "ガラス")
            let reopened = AppDatabase(url: url)
            let stored = try #require(try await reopened.tags(for: a).first)
            #expect(stored == updated)
            #expect(Array(stored.name.utf8) == Array(updated.name.utf8))
            #expect(try await reopened.tags(for: b) == [updated])
            #expect(selected == ImageFilter(filename: "a", tags: [tag.id: updated]))
            #expect(!other.isActive)
            let paths = try await library.paths(matchingAll: Set(selected.tags.keys), in: root, recursive: true)
            #expect(paths == [a.path, b.path])
        }
    }

    @Test func deleteRemovesOnlyTargetLinksAndConditions() async throws {
        try await withTestDatabase { store, url in
            let library = TagLibrary(database: store)
            let root = url.deletingLastPathComponent()
            let a = root.appending(path: "a.jpg")
            let b = root.appending(path: "旅行/b.jpg")
            try await library.attach("旅行", to: a)
            try await library.attach("旅行", to: b)
            let tag = try #require(try await library.tags(for: b).first)
            try await library.attach("夜景", to: a)
            let other = try #require(try await library.tags(for: a).first { $0 != tag })
            var filter = ImageFilter(filename: "a", tags: [tag.id: tag, other.id: other])
            let subscription = library.changes.sink { filter.apply($0) }
            defer { subscription.cancel() }

            let count = try await library.imageCount(for: tag)
            #expect(count == 2)
            try await library.delete(tag, expectedCount: count)
            #expect(filter == ImageFilter(filename: "a", tags: [other.id: other]))
            #expect(try await store.allTags() == ["夜景"])
            #expect(try await store.tags(for: a) == [other])
            #expect(try await store.tags(for: b).isEmpty)
            let db = try SQLiteConnection(url: url)
            #expect(try db.strings("SELECT path FROM images ORDER BY id") == [a.path, b.path])
            #expect(try db.strings("SELECT COUNT(*) FROM image_tags") == ["1"])
            try await library.attach("旅行", to: a)
            #expect(try await store.tags(for: b).isEmpty)
        }
    }

    @Test func staleConfirmationAndFailedCascadePreserveDataAndFilters() async throws {
        try await withTestDatabase { store, url in
            let library = TagLibrary(database: store)
            let a = url.appendingPathExtension("jpg")
            let b = url.appendingPathExtension("png")
            try await library.attach("旅行", to: a)
            let tag = try #require(try await library.tags(for: a).first)
            let count = try await library.imageCount(for: tag)
            try await library.attach("旅行", to: b)
            let before = library.revision
            var filter = ImageFilter(tags: [tag.id: tag])
            let subscription = library.changes.sink { filter.apply($0) }
            defer { subscription.cancel() }
            await #expect(throws: SQLiteConnection.Failure.self) {
                try await library.delete(tag, expectedCount: count)
            }
            let db = try SQLiteConnection(url: url)
            try db.execute("""
                CREATE TRIGGER fail BEFORE DELETE ON image_tags
                BEGIN SELECT RAISE(ABORT, 'delete failed'); END
                """)
            await #expect(throws: SQLiteConnection.Failure.self) {
                try await library.delete(tag, expectedCount: 2)
            }
            #expect(try await library.imageCount(for: tag) == 2)
            #expect(library.revision == before)
            #expect(filter.tags[tag.id] == tag)
            try db.execute("DROP TRIGGER fail")
            try await library.rename(tag, to: "旅行先")
            await #expect(throws: SQLiteConnection.Failure.self) {
                try await library.delete(tag, expectedCount: 2)
            }
            #expect(try await store.allTags() == ["旅行先"])
        }
    }

    @Test func managementIncludesUnusedTagsAndCountsAcrossAllFolders() async throws {
        try await withTestDatabase { store, url in
            let library = TagLibrary(database: store)
            let root = url.deletingLastPathComponent()
            let a = root.appending(path: "a.jpg")
            let b = root.appending(path: "別/b.jpg")
            try await library.attach("Tag 10", to: a)
            try await library.attach("Tag 10", to: b)
            try await library.attach("Tag 10", to: b)
            let shared = try #require(try await library.tags(for: a).first)
            try await library.attach("Tag 2", to: a)
            let unused = try #require(try await library.tags(for: a).first { $0 != shared })
            try await library.detach(unused, from: a)
            #expect(try await library.tags(in: root, recursive: true) == [shared])
            #expect(try await library.tagUsages() == [
                TagUsage(tag: unused, imageCount: 0),
                TagUsage(tag: shared, imageCount: 2)
            ])

            try await library.rename(unused, to: "Tag 20")
            let renamed = Tag(id: unused.id, name: "Tag 20")
            #expect(try await library.tagUsages().last == TagUsage(tag: renamed, imageCount: 0))
            #expect(try await library.imageCount(for: renamed) == 0)
            try await library.delete(renamed, expectedCount: 0)
            #expect(try await library.tagUsages() == [TagUsage(tag: shared, imageCount: 2)])
        }
    }

    @Test func invalidDuplicateAndStaleChangesDoNotOverwriteTags() async throws {
        try await withTestDatabase { store, url in
            let library = TagLibrary(database: store)
            let image = url.appendingPathExtension("jpg")
            try await library.attach("ガラス", to: image)
            let unused = try #require(try await library.tags(for: image).first)
            try await library.detach(unused, from: image)
            try await library.attach("Photo", to: image)
            let tag = try #require(try await library.tags(for: image).first)
            let before = library.revision
            for input in [" ", "x\0y", " Photo ", "カ\u{3099}ラス"] {
                await #expect(throws: SQLiteConnection.Failure.self) {
                    try await library.rename(tag, to: input)
                }
            }
            #expect(library.revision == before)
            try await library.rename(tag, to: "photo")
            await #expect(throws: SQLiteConnection.Failure.self) {
                try await library.rename(tag, to: "旅行")
            }
            await #expect(throws: SQLiteConnection.Failure.self) {
                try await library.attach(tag.name, to: image, existingID: tag.id)
            }
            #expect(library.revision == before + 1)
            #expect(try await store.tags(for: image) == [Tag(id: tag.id, name: "photo")])
            #expect(try await store.allTags() == ["photo", "ガラス"])
        }
    }
}
