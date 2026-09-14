import Foundation
import SQLite3

enum StorageError: LocalizedError {
    case database(String)
    case conflict
    case invalid(String)
    var errorDescription: String? {
        switch self {
        case .database(let message), .invalid(let message): return message
        case .conflict:
            return
                "This chapter changed since it was opened. Your unsaved text is retained; export it before reopening."
        }
    }
}

enum SQLValue {
    case text(String)
    case integer(Int)
    case real(Double)
}

final class Database {
    private var handle: OpaquePointer?
    let url: URL

    init(url: URL, readOnly: Bool = false) throws {
        self.url = url
        let openFlags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        guard sqlite3_open_v2(url.path, &handle, openFlags | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "Cannot open database"
            sqlite3_close(handle)
            handle = nil
            throw StorageError.database(message)
        }
        sqlite3_busy_timeout(handle, 3000)
        try execute("PRAGMA foreign_keys = ON")
        if !readOnly {
            try execute("PRAGMA journal_mode = WAL")
            try execute("PRAGMA synchronous = FULL")
        }
    }

    deinit { sqlite3_close(handle) }

    func close() throws {
        guard handle != nil else { return }
        try execute("PRAGMA wal_checkpoint(TRUNCATE)")
        guard sqlite3_close(handle) == SQLITE_OK else { throw error() }
        handle = nil
    }

    func execute(_ sql: String, _ values: [SQLValue] = []) throws { _ = try query(sql, values) }

    func query(_ sql: String, _ values: [SQLValue] = []) throws -> [[String: String]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw error() }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            let parameterIndex = Int32(index + 1)
            let result: Int32
            switch value {
            case .text(let text):
                result = text.utf8CString.withUnsafeBufferPointer { buffer in
                    sqlite3_bind_text(
                        statement, parameterIndex, buffer.baseAddress, Int32(buffer.count - 1),
                        unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                }
            case .integer(let number): result = sqlite3_bind_int64(statement, parameterIndex, Int64(number))
            case .real(let number): result = sqlite3_bind_double(statement, parameterIndex, number)
            }
            guard result == SQLITE_OK else { throw error() }
        }
        var rows: [[String: String]] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { return rows }
            guard result == SQLITE_ROW else { throw error() }
            var row: [String: String] = [:]
            for index in 0..<sqlite3_column_count(statement) {
                let columnName = String(cString: sqlite3_column_name(statement, index))
                if let bytes = sqlite3_column_text(statement, index) {
                    row[columnName] = String(
                        decoding: UnsafeBufferPointer(
                            start: bytes, count: Int(sqlite3_column_bytes(statement, index))), as: UTF8.self)
                }
            }
            rows.append(row)
        }
    }

    func transaction<T>(_ operation: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try operation()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func scalar(_ sql: String, _ values: [SQLValue] = []) throws -> Int {
        let rows = try query(sql, values)
        guard rows.count == 1, let row = rows.first, row.count == 1,
            let value = row.values.first, let number = Int(value)
        else {
            throw StorageError.invalid("Expected one database integer")
        }
        return number
    }

    func verify() throws {
        guard try query("PRAGMA integrity_check").first?.values.first == "ok",
            try query("PRAGMA foreign_key_check").isEmpty
        else { throw StorageError.invalid("The backup failed database integrity checks.") }
    }

    func backup(to destination: URL) throws {
        let fileManager = FileManager.default
        guard !fileManager.fileExists(atPath: destination.path) else {
            throw StorageError.invalid("Choose a new backup filename.")
        }
        // Publish only a verified, closed copy. Failed or interrupted staging work
        // cannot be mistaken for a retained .sqlite backup.
        let stagingDirectory = destination.deletingLastPathComponent().appendingPathComponent(
            ".backup-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stagingDirectory, withIntermediateDirectories: false)
        defer { try? fileManager.removeItem(at: stagingDirectory) }
        let stagedDatabaseURL = stagingDirectory.appendingPathComponent("Library.sqlite")
        let backupDatabase = try Database(url: stagedDatabaseURL)
        guard let backup = sqlite3_backup_init(backupDatabase.handle, "main", handle, "main") else {
            throw backupDatabase.error()
        }
        let result = sqlite3_backup_step(backup, -1)
        let finishResult = sqlite3_backup_finish(backup)
        guard result == SQLITE_DONE, finishResult == SQLITE_OK else { throw backupDatabase.error() }
        try backupDatabase.verify()
        try backupDatabase.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        try backupDatabase.execute("PRAGMA journal_mode = DELETE")
        try backupDatabase.close()
        try fileManager.moveItem(at: stagedDatabaseURL, to: destination)
    }

    private func error() -> StorageError { .database(String(cString: sqlite3_errmsg(handle))) }
}
