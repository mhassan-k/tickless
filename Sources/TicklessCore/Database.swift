import Foundation
import SQLite3

public struct DBError: Error, CustomStringConvertible {
    public let message: String
    public var description: String { message }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// One row of a running query. Only valid inside the `map` closure of `Database.query`.
public struct Row {
    let stmt: OpaquePointer

    public func int(_ i: Int32) -> Int64 { sqlite3_column_int64(stmt, i) }
    public func optInt(_ i: Int32) -> Int64? {
        sqlite3_column_type(stmt, i) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, i)
    }
    public func double(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
    public func text(_ i: Int32) -> String {
        sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
    }
}

/// Thin wrapper over the system SQLite. Statements are prepared once and reused.
public final class Database {
    private var handle: OpaquePointer?
    private var cache: [String: OpaquePointer] = [:]

    public init(path: String) throws {
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK else {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            sqlite3_close_v2(handle)
            throw DBError(message: "Cannot open database at \(path): \(msg)")
        }
        sqlite3_busy_timeout(handle, 2000)
        try exec("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA foreign_keys=ON;")
    }

    deinit {
        for stmt in cache.values { sqlite3_finalize(stmt) }
        sqlite3_close_v2(handle)
    }

    private func lastError(_ sql: String) -> DBError {
        let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
        return DBError(message: "\(msg) — in: \(sql)")
    }

    /// Runs one or more statements that take no parameters.
    public func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(handle, sql, nil, nil, &err) != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? "unknown error"
            sqlite3_free(err)
            throw DBError(message: "\(msg) — in: \(sql)")
        }
    }

    private func statement(_ sql: String) throws -> OpaquePointer {
        if let stmt = cache[sql] { return stmt }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw lastError(sql)
        }
        cache[sql] = stmt
        return stmt
    }

    private func bind(_ stmt: OpaquePointer, _ params: [Any?], _ sql: String) throws {
        for (offset, param) in params.enumerated() {
            let i = Int32(offset + 1)
            switch param {
            case nil: sqlite3_bind_null(stmt, i)
            case let v as Int64: sqlite3_bind_int64(stmt, i, v)
            case let v as Int: sqlite3_bind_int64(stmt, i, Int64(v))
            case let v as Bool: sqlite3_bind_int64(stmt, i, v ? 1 : 0)
            case let v as Double: sqlite3_bind_double(stmt, i, v)
            case let v as String: sqlite3_bind_text(stmt, i, v, -1, SQLITE_TRANSIENT)
            default: throw DBError(message: "Unsupported parameter type at \(offset) — in: \(sql)")
            }
        }
    }

    /// Runs a write statement and returns the last inserted row id.
    @discardableResult
    public func run(_ sql: String, _ params: [Any?] = []) throws -> Int64 {
        let stmt = try statement(sql)
        defer {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
        }
        try bind(stmt, params, sql)
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw lastError(sql) }
        return sqlite3_last_insert_rowid(handle)
    }

    /// Rows changed by the most recent write.
    public var changes: Int { Int(sqlite3_changes(handle)) }

    /// Runs a read statement. `map` must not call back into the database.
    public func query<T>(_ sql: String, _ params: [Any?] = [], _ map: (Row) -> T) throws -> [T] {
        let stmt = try statement(sql)
        defer {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
        }
        try bind(stmt, params, sql)
        var out: [T] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                out.append(map(Row(stmt: stmt)))
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw lastError(sql)
            }
        }
        return out
    }

    public func transaction(_ body: () throws -> Void) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            try body()
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }
}
