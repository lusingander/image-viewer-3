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
        try query(sql, values) { try $0.text(0) }
    }

    struct Row {
        fileprivate let statement: OpaquePointer

        func integer(_ column: Int32) -> Int64 {
            sqlite3_column_int64(statement, column)
        }

        func text(_ column: Int32) throws -> String {
            guard let text = sqlite3_column_text(statement, column) else {
                throw Failure(message: "データベースの文字列を読み込めません。")
            }
            return String(cString: text)
        }
    }

    func query<T>(_ sql: String, _ values: [String] = [], read: (Row) throws -> T) throws -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { throw failure }
        defer { sqlite3_finalize(statement) }

        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            guard sqlite3_bind_text(statement, Int32(index + 1), value, -1, transient) == SQLITE_OK
            else { throw failure }
        }
        var rows: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                rows.append(try read(Row(statement: statement)))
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
