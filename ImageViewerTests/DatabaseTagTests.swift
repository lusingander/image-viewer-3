import Foundation
import Testing

@MainActor
struct DatabaseTagTests {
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

    @Test func trimsNamesRejectsInvalidInputAndPreservesCase() async throws {
        try await withTestDatabase { store, url in
            let image = url.appendingPathExtension("jpg")
            for invalid in [" \t　\n", "Photo\0graph"] {
                await #expect(throws: SQLiteConnection.Failure.self) {
                    try await store.attach(invalid, to: image)
                }
            }
            try await store.attach("　Photo\n", to: image)
            try await store.attach("Photo", to: image)
            try await store.attach("photo", to: image)
            let tags = try await store.tags(for: image)
            #expect(tags.sorted() == ["Photo", "photo"])
            #expect(try await store.allTags() == tags.sorted())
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

    @Test func rootScopeDoesNotDuplicateTheSeparator() async throws {
        try await withTestDatabase { store, _ in
            let root = URL(filePath: "/", directoryHint: .isDirectory)
            try await store.attach("A", to: root.appending(path: "a.jpg"))
            try await store.attach("B", to: root.appending(path: "folder/b.jpg"))
            #expect(try await store.tags(in: root, recursive: false) == ["A"])
            #expect(try await store.tags(in: root, recursive: true) == ["A", "B"])
        }
    }
}
