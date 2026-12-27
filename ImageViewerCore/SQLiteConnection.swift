import Foundation
import SQLite3

// Owned by AppDatabase. Statements and their bound values never escape a synchronous call.
final class SQLiteConnection {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private let handle: OpaquePointer

    init(url: URL) throws {
        var database: OpaquePointer?
        let result = sqlite3_open(url.path, &database)
        guard result == SQLITE_OK, let database else {
            let message = String(cString: sqlite3_errmsg(database))
            sqlite3_close_v2(database)
            throw Failure(message: message)
        }
        handle = database
        try execute("PRAGMA foreign_keys = ON")
    }

    deinit { sqlite3_close_v2(handle) }

    private var failure: Failure {
        Failure(message: String(cString: sqlite3_errmsg(handle)))
    }

    func execute(_ sql: String, _ values: [String] = []) throws {
        _ = try strings(sql, values)
    }

    func strings(_ sql: String, _ values: [String] = []) throws -> [String] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { throw failure }
        defer { sqlite3_finalize(statement) }

        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            guard sqlite3_bind_text(statement, Int32(index + 1), value, -1, transient) == SQLITE_OK
            else { throw failure }
        }
        var rows: [String] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard let text = sqlite3_column_text(statement, 0) else { throw failure }
                rows.append(String(cString: text))
            case SQLITE_DONE:
                return rows
            default:
                throw failure
            }
        }
    }

    func transaction(_ changes: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try changes()
            try execute("COMMIT")
        } catch {
            let original = error
            if sqlite3_get_autocommit(handle) == 0 {
                do { try execute("ROLLBACK") }
                catch {
                    throw Failure(message: "\(original.localizedDescription)（取り消し失敗: \(error.localizedDescription)）")
                }
            }
            throw original
        }
    }
}
