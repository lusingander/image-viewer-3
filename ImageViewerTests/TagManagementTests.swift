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
