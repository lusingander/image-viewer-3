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

    private func requireCurrent(_ tag: Tag, in db: SQLiteConnection) throws {
        guard try !db.strings("SELECT id FROM tags WHERE id = ? AND name = ?", [String(tag.id), tag.name]).isEmpty else {
            throw SQLiteConnection.Failure(message: "タグが変更または削除されました。もう一度選択してください。")
        }
    }

    func rename(_ tag: Tag, to input: String) throws -> Tag {
        guard let name = normalizedTagName(input), name != tag.name else {
            throw SQLiteConnection.Failure(message: "新しいタグ名を入力してください。")
        }
        let db = try connection()
        try db.transaction {
            try requireCurrent(tag, in: db)
            guard try db.strings("SELECT id FROM tags WHERE name = ?", [name]).isEmpty else {
                throw SQLiteConnection.Failure(message: "「\(name)」というタグはすでに存在します。")
            }
            try db.execute("UPDATE tags SET name = ? WHERE id = ?", [name, String(tag.id)])
        }
        return Tag(id: tag.id, name: name)
    }

    func tagUsages() throws -> [TagUsage] {
        // Include unused tags and count stored links without visiting the filesystem.
        try connection().query("""
            SELECT tags.id, tags.name, COUNT(image_tags.image_id)
            FROM tags LEFT JOIN image_tags ON image_tags.tag_id = tags.id
            GROUP BY tags.id
            """) { row in
                TagUsage(tag: try Self.readTag(row), imageCount: row.integer(2))
            }.sorted { Tag.byName($0.tag, $1.tag) }
    }

    func imageCount(for tag: Tag) throws -> Int64 {
        let counts = try connection().query("""
            SELECT (SELECT COUNT(*) FROM image_tags WHERE tag_id = tags.id)
            FROM tags WHERE id = ? AND name = ?
            """, [String(tag.id), tag.name]) { $0.integer(0) }
        guard let count = counts.first else {
            throw SQLiteConnection.Failure(message: "タグが変更または削除されました。もう一度選択してください。")
        }
        return count
    }

    func delete(_ tag: Tag, expectedCount: Int64) throws {
        let db = try connection()
        try db.transaction {
            // Recheck the confirmation while holding the write lock.
            guard try imageCount(for: tag) == expectedCount else {
                throw SQLiteConnection.Failure(message: "タグが付いた画像の枚数が変わりました。もう一度確認してください。")
            }
            try db.execute("DELETE FROM tags WHERE id = ?", [String(tag.id)])
        }
    }

    func attach(_ input: String, to image: URL, existingID: Tag.ID? = nil) throws {
        guard let name = normalizedTagName(input) else {
            throw SQLiteConnection.Failure(message: "有効なタグ名を入力してください。")
        }
        let db = try connection()
        try db.transaction {
            if let existingID {
                try requireCurrent(Tag(id: existingID, name: name), in: db)
            } else {
                try db.execute("INSERT INTO tags(name) VALUES (?) ON CONFLICT(name) DO NOTHING", [name])
            }
            try db.execute("INSERT INTO images(path) VALUES (?) ON CONFLICT(path) DO NOTHING", [image.path])
            try db.execute("""
                INSERT INTO image_tags(image_id, tag_id)
                VALUES ((SELECT id FROM images WHERE path = ?), (SELECT id FROM tags WHERE name = ?))
                ON CONFLICT(image_id, tag_id) DO NOTHING
                """, [image.path, name])
        }
    }

    func detach(_ tag: Tag, from image: URL) throws {
        let db = try connection()
        try db.transaction {
            try requireCurrent(tag, in: db)
            try db.execute("""
                DELETE FROM image_tags
                WHERE image_id = (SELECT id FROM images WHERE path = ?) AND tag_id = ?
                """, [image.path, String(tag.id)])
        }
    }
}
