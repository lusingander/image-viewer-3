import Foundation

actor AppDatabase {
    static let defaultURL = URL.applicationSupportDirectory
        .appending(path: "image-viewer-3/data.sqlite3")

    private let url: URL
    private var cachedConnection: SQLiteConnection?

    init(url: URL) {
        self.url = url
    }

    func connection() throws -> SQLiteConnection {
        if let cachedConnection { return cachedConnection }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let db = try SQLiteConnection(url: url)
        try db.transaction {
            try db.execute("""
                CREATE TABLE IF NOT EXISTS images (
                    id INTEGER PRIMARY KEY,
                    path TEXT NOT NULL UNIQUE
                )
                """)
            try db.execute("""
                CREATE TABLE IF NOT EXISTS tags (
                    id INTEGER PRIMARY KEY,
                    name TEXT NOT NULL UNIQUE CHECK (length(trim(name)) > 0)
                )
                """)
            try db.execute("""
                CREATE TABLE IF NOT EXISTS image_tags (
                    image_id INTEGER NOT NULL REFERENCES images(id) ON DELETE CASCADE,
                    tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
                    PRIMARY KEY (image_id, tag_id)
                )
                """)
            try db.execute("CREATE INDEX IF NOT EXISTS image_tags_by_tag ON image_tags(tag_id, image_id)")
            try db.execute("""
                CREATE TABLE IF NOT EXISTS recent_folders (
                    id INTEGER PRIMARY KEY,
                    path TEXT NOT NULL UNIQUE
                )
                """)
        }
        cachedConnection = db
        return db
    }
}
