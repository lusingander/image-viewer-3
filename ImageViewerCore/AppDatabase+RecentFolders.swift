import Foundation

extension AppDatabase {
    func recentFolders() throws -> [URL] {
        try connection().strings("SELECT path FROM recent_folders ORDER BY id DESC")
            .map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    func recordRecentFolder(_ folder: URL) throws {
        let db = try connection()
        try db.transaction {
            try db.execute("DELETE FROM recent_folders WHERE path = ?", [folder.path])
            try db.execute("INSERT INTO recent_folders(path) VALUES (?)", [folder.path])
            try db.execute("""
                DELETE FROM recent_folders WHERE id NOT IN (
                    SELECT id FROM recent_folders ORDER BY id DESC LIMIT 5
                )
                """)
        }
    }

    func removeRecentFolder(_ folder: URL) throws {
        try connection().execute("DELETE FROM recent_folders WHERE path = ?", [folder.path])
    }

    func clearRecentFolders() throws {
        try connection().execute("DELETE FROM recent_folders")
    }
}
