import Foundation

extension AppDatabase {
    private func scope(in folder: URL, recursive: Bool) -> (predicate: String, values: [String]) {
        let path = folder.path
        let prefix = path.hasSuffix("/") ? path : path + "/"
        // In SQLite's BINARY order, '0' immediately follows '/'. This range uses the
        // path index and treats wildcard characters in folder names literally.
        let upperBound = String(prefix.dropLast()) + "0"
        let depth = recursive ? "" : "AND instr(substr(images.path, length(?1) + 1), '/') = 0"
        return ("images.path >= ?1 AND images.path < ?2 \(depth)", [prefix, upperBound])
    }

    func tags(in folder: URL, recursive: Bool) throws -> [Tag] {
        // Stored paths can still contribute tags after a file is moved or deleted.
        let scope = scope(in: folder, recursive: recursive)
        return try connection().query("""
            SELECT DISTINCT tags.id, tags.name FROM images
            JOIN image_tags ON images.id = image_tags.image_id
            JOIN tags ON image_tags.tag_id = tags.id
            WHERE \(scope.predicate)
            """, scope.values, read: Self.readTag).sorted(by: Tag.byName)
    }

    func paths(matchingAll ids: Set<Tag.ID>, in folder: URL, recursive: Bool) throws -> Set<String> {
        guard !ids.isEmpty else { return [] }
        let scope = scope(in: folder, recursive: recursive)
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        // Each image/tag pair occurs at most once, so the count tests all selected tags.
        return try Set(connection().strings("""
            SELECT images.path FROM images
            JOIN image_tags ON images.id = image_tags.image_id
            WHERE \(scope.predicate) AND image_tags.tag_id IN (\(placeholders))
            GROUP BY images.id
            HAVING COUNT(*) = \(ids.count)
            """, scope.values + ids.map(String.init)))
    }

    func tags(for image: URL) throws -> [Tag] {
        try connection().query("""
            SELECT tags.id, tags.name FROM images
            JOIN image_tags ON images.id = image_tags.image_id
            JOIN tags ON image_tags.tag_id = tags.id
            WHERE images.path = ?
            """, [image.path], read: Self.readTag).sorted(by: Tag.byName)
    }

    private static func readTag(_ row: SQLiteConnection.Row) throws -> Tag {
        Tag(id: row.integer(0), name: try row.text(1))
    }

    func attach(_ input: String, to image: URL) throws {
        guard let name = normalizedTagName(input) else {
            throw SQLiteConnection.Failure(message: "有効なタグ名を入力してください。")
        }
        let db = try connection()
        try db.transaction {
            try db.execute("INSERT INTO images(path) VALUES (?) ON CONFLICT(path) DO NOTHING", [image.path])
            try db.execute("INSERT INTO tags(name) VALUES (?) ON CONFLICT(name) DO NOTHING", [name])
            try db.execute("""
                INSERT INTO image_tags(image_id, tag_id)
                VALUES ((SELECT id FROM images WHERE path = ?), (SELECT id FROM tags WHERE name = ?))
                ON CONFLICT(image_id, tag_id) DO NOTHING
                """, [image.path, name])
        }
    }

    func detach(_ tag: Tag, from image: URL) throws {
        try connection().execute("""
            DELETE FROM image_tags
            WHERE image_id = (SELECT id FROM images WHERE path = ?)
              AND tag_id = (SELECT id FROM tags WHERE id = ? AND name = ?)
            """, [image.path, String(tag.id), tag.name])
    }
}
