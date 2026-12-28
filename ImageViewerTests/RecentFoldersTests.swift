import Foundation
import Testing

@MainActor
struct RecentFoldersTests {
    @Test func reopeningMovesFolderToFrontAndKeepsOnlyFiveAcrossLaunches() async throws {
        try await withTestDatabase { database, url in
            let history = RecentFolders(database: database)
            let root = url.deletingLastPathComponent()
            let folders = ["A", "B", "C", "D", "E", "旅の写真 ' #1 %20"].map {
                root.appending(path: $0, directoryHint: .isDirectory)
            }
            #expect(try await history.entries().isEmpty)
            for folder in folders { try await history.record(folder) }
            let beforeReopen = history.revision
            try await history.record(folders[2])
            #expect(history.revision > beforeReopen)

            let reopened = RecentFolders(database: AppDatabase(url: url))
            let entries = try await reopened.entries()
            #expect(entries.map(\.url) == [2, 5, 4, 3, 1].map { folders[$0] })
            #expect(entries.allSatisfy { $0.parent == nil })
        }
    }

    @Test func removingOnePathPreservesOrderAndUpdatesDuplicateNamesAcrossLaunches() async throws {
        try await withTestDatabase { database, url in
            let history = RecentFolders(database: database)
            let folders = ["趣味/画像", "仕事/画像", "写真"].map {
                url.deletingLastPathComponent().appending(path: $0, directoryHint: .isDirectory)
            }
            for folder in folders { try await history.record(folder) }
            let revision = history.revision
            try await history.remove(folders[1])
            #expect(history.revision > revision)

            let reopened = RecentFolders(database: AppDatabase(url: url))
            let entries = try await reopened.entries()
            #expect(entries.map(\.url) == [folders[2], folders[0]])
            #expect(entries.allSatisfy { $0.parent == nil })
            try await reopened.record(folders[1])
            #expect(try await reopened.entries().map(\.url) == [folders[1], folders[2], folders[0]])
        }
    }

    @Test func duplicateNamesUseShortestDistinctParentSuffix() async throws {
        try await withTestDatabase { database, url in
            let history = RecentFolders(database: database)
            for path in ["趣味/2026/画像", "仕事/2026/画像", "仕事/2025/画像", "写真"] {
                try await history.record(url.deletingLastPathComponent().appending(path: path))
            }
            let entries = try await history.entries()
            #expect(entries.map(\.parent) == [nil, "2025", "仕事/2026", "趣味/2026"])
        }
    }

    @Test func addingAndClearingHistoryPreservesExistingTags() async throws {
        try await withTestDatabase { database, url in
            let folder = url.deletingLastPathComponent()
            let image = folder.appending(path: "a.jpg")
            try await database.attach("旅行", to: image)
            // Simulate a database created before folder history was introduced.
            try SQLiteConnection(url: url).execute("DROP TABLE recent_folders")
            let reopened = AppDatabase(url: url)
            let history = RecentFolders(database: reopened)
            let tags = TagLibrary(database: reopened)
            #expect(try await history.entries().isEmpty)
            let beforeRecord = history.revision
            try await history.record(folder)
            let revision = history.revision
            #expect(revision > beforeRecord)
            try await history.clear()
            #expect(history.revision > revision)
            #expect(try await AppDatabase(url: url).recentFolders().isEmpty)
            #expect(tags.revision == 0)
            #expect(try await tags.tags(for: image).map(\.name) == ["旅行"])
        }
    }

    @Test func failedReopenRollsBackAndDoesNotNotifyOtherWindows() async throws {
        try await withTestDatabase { database, url in
            let history = RecentFolders(database: database)
            let folder = url.deletingLastPathComponent()
            try await history.record(folder)
            try await history.record(folder.appending(path: "写真"))
            let before = try await database.recentFolders()
            let revision = history.revision
            try SQLiteConnection(url: url).execute("""
                CREATE TRIGGER fail BEFORE INSERT ON recent_folders
                BEGIN SELECT RAISE(ABORT, 'save failed'); END
                """)
            await #expect(throws: SQLiteConnection.Failure.self) {
                try await history.record(folder)
            }
            #expect(try await database.recentFolders() == before)
            #expect(history.revision == revision)
        }
    }
}
