import Foundation

actor TagStore {
    static let defaultURL = URL.applicationSupportDirectory
        .appending(path: "image-viewer-3/data.sqlite3")

    private let url: URL
    private var connection: SQLiteConnection?

    init(url: URL) {
        self.url = url
    }

    private func database() throws -> SQLiteConnection {
        if let connection { return connection }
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
        }
        connection = db
        return db
    }

    func allTags() throws -> [String] {
        try database().strings("SELECT name FROM tags").sorted(by: Self.byName)
    }

    func tags(for image: URL) throws -> [String] {
        try database().strings("""
            SELECT tags.name FROM images
            JOIN image_tags ON images.id = image_tags.image_id
            JOIN tags ON image_tags.tag_id = tags.id
            WHERE images.path = ?
            """, [image.path]).sorted(by: Self.byName)
    }

    static func byName(_ a: String, _ b: String) -> Bool {
        a.localizedStandardCompare(b) == .orderedAscending
    }

    static func normalizedName(_ input: String) -> String {
        input.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }

    @discardableResult
    func attach(_ input: String, to image: URL) throws -> String {
        let name = Self.normalizedName(input)
        guard !name.isEmpty, !name.utf8.contains(0) else {
            throw SQLiteConnection.Failure(message: "有効なタグ名を入力してください。")
        }
        let db = try database()
        try db.transaction {
            try db.execute("INSERT INTO images(path) VALUES (?) ON CONFLICT(path) DO NOTHING", [image.path])
            try db.execute("INSERT INTO tags(name) VALUES (?) ON CONFLICT(name) DO NOTHING", [name])
            try db.execute("""
                INSERT INTO image_tags(image_id, tag_id)
                VALUES ((SELECT id FROM images WHERE path = ?), (SELECT id FROM tags WHERE name = ?))
                ON CONFLICT(image_id, tag_id) DO NOTHING
                """, [image.path, name])
        }
        return name
    }

    func detach(_ name: String, from image: URL) throws {
        try database().execute("""
            DELETE FROM image_tags
            WHERE image_id = (SELECT id FROM images WHERE path = ?)
              AND tag_id = (SELECT id FROM tags WHERE name = ?)
            """, [image.path, name])
    }
}
