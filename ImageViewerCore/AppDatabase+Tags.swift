import Foundation

extension AppDatabase {
    func allTags() throws -> [String] {
        try connection().strings("SELECT name FROM tags").sorted(by: Self.byName)
    }

    private func scope(in folder: URL, recursive: Bool) -> (predicate: String, values: [String]) {
        let path = folder.path
        let prefix = path.hasSuffix("/") ? path : path + "/"
        // In SQLite's BINARY order, '0' immediately follows '/'. This range uses the
        // path index and treats wildcard characters in folder names literally.
        let upperBound = String(prefix.dropLast()) + "0"
        let depth = recursive ? "" : "AND instr(substr(images.path, length(?1) + 1), '/') = 0"
        return ("images.path >= ?1 AND images.path < ?2 \(depth)", [prefix, upperBound])
    }

    func tags(in folder: URL, recursive: Bool) throws -> [String] {
        // Stored paths can still contribute tags after a file is moved or deleted.
        let scope = scope(in: folder, recursive: recursive)
        return try connection().strings("""
            SELECT DISTINCT tags.name FROM images
            JOIN image_tags ON images.id = image_tags.image_id
            JOIN tags ON image_tags.tag_id = tags.id
            WHERE \(scope.predicate)
            """, scope.values).sorted(by: Self.byName)
    }

    func paths(matchingAll names: Set<String>, in folder: URL, recursive: Bool) throws -> Set<String> {
        guard !names.isEmpty else { return [] }
        let scope = scope(in: folder, recursive: recursive)
        let placeholders = Array(repeating: "?", count: names.count).joined(separator: ",")
        // Each image/tag pair occurs at most once, so the count tests all selected tags.
        return try Set(connection().strings("""
            SELECT images.path FROM images
            JOIN image_tags ON images.id = image_tags.image_id
            JOIN tags ON image_tags.tag_id = tags.id
            WHERE \(scope.predicate) AND tags.name IN (\(placeholders))
            GROUP BY images.id
            HAVING COUNT(*) = \(names.count)
            """, scope.values + names))
    }

    func tags(for image: URL) throws -> [String] {
        try connection().strings("""
            SELECT tags.name FROM images
            JOIN image_tags ON images.id = image_tags.image_id
            JOIN tags ON image_tags.tag_id = tags.id
            WHERE images.path = ?
            """, [image.path]).sorted(by: Self.byName)
    }

    private static func byName(_ a: String, _ b: String) -> Bool {
        a.localizedStandardCompare(b) == .orderedAscending
    }

    static func normalizedTagName(_ input: String) -> String {
        input.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }

    func attach(_ input: String, to image: URL) throws {
        let name = Self.normalizedTagName(input)
        guard !name.isEmpty, !name.utf8.contains(0) else {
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

    func detach(_ name: String, from image: URL) throws {
        try connection().execute("""
            DELETE FROM image_tags
            WHERE image_id = (SELECT id FROM images WHERE path = ?)
              AND tag_id = (SELECT id FROM tags WHERE name = ?)
            """, [image.path, name])
    }
}
