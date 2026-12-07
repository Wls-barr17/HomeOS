import Foundation
import SQLite3

/// A value bound to or read from SQLite.
public enum SQLValue: Equatable, Sendable {
    case null, int(Int64), real(Double), text(String), blob(Data)

    public init(_ v: Any?) {
        guard let v else { self = .null; return }
        switch v {
        case let x as SQLValue: self = x
        case let x as String: self = .text(x)
        case let x as Int64: self = .int(x)
        case let x as Int: self = .int(Int64(x))
        case let x as Int32: self = .int(Int64(x))
        case let x as Bool: self = .int(x ? 1 : 0)
        case let x as Double: self = .real(x)
        case let x as Data: self = .blob(x)
        case let x as SQLRepresentable: self = .text(x.sqlText)
        default:
            // A nested Optional (e.g. String?? from generic code): unwrap it.
            let m = Mirror(reflecting: v)
            if m.displayStyle == .optional {
                self = m.children.first.map { SQLValue($0.value) } ?? .null
            } else {
                preconditionFailure("Unsupported SQLite value: \(v)")
            }
        }
    }

    public var isNull: Bool { self == .null }
    public var string: String? {
        switch self { case .text(let s): s; case .int(let i): String(i); case .real(let d): String(d); default: nil }
    }
    public var int64: Int64? {
        switch self { case .int(let i): i; case .real(let d): Int64(d); case .text(let s): Int64(s); default: nil }
    }
    /// JSON-compatible value (for the sync outbox).
    public var json: Any {
        switch self {
        case .null: NSNull(); case .int(let i): i; case .real(let d): d; case .text(let s): s; case .blob(let b): b.base64EncodedString()
        }
    }
}

/// String-backed enums stored by their raw value.
public protocol SQLRepresentable { var sqlText: String { get } }
extension SQLRepresentable where Self: RawRepresentable, Self.RawValue == String { public var sqlText: String { rawValue } }

/// One result row, read by column name.
public struct Row {
    public let columns: [String]
    public let values: [SQLValue]
    private let index: [String: Int]

    init(columns: [String], values: [SQLValue]) {
        self.columns = columns; self.values = values
        var idx: [String: Int] = [:]
        for (i, c) in columns.enumerated() { idx[c] = i }
        index = idx
    }

    public subscript(_ col: String) -> SQLValue {
        guard let i = index[col] else { preconditionFailure("No column \(col)") }
        return values[i]
    }
    public subscript(_ i: Int) -> SQLValue { values[i] }

    public func s(_ c: String) -> String { self[c].string ?? "" }
    public func sn(_ c: String) -> String? { self[c].string }
    public func l(_ c: String) -> Int64 { self[c].int64 ?? 0 }
    public func ln(_ c: String) -> Int64? { self[c].int64 }
    public func i(_ c: String) -> Int { Int(l(c)) }
    public func inn(_ c: String) -> Int? { ln(c).map { Int($0) } }
    public func b(_ c: String) -> Bool { l(c) != 0 }
    public func data(_ c: String) -> Data? { if case .blob(let d) = self[c] { return d }; return nil }
    public func e<E: RawRepresentable>(_ c: String, _ fallback: E) -> E where E.RawValue == String { E(rawValue: s(c)) ?? fallback }
    public func en<E: RawRepresentable>(_ c: String) -> E? where E.RawValue == String { sn(c).flatMap { E(rawValue: $0) } }
    /// The whole row as a JSON object.
    public var json: [String: Any] {
        var o: [String: Any] = [:]
        for (i, c) in columns.enumerated() { o[c] = values[i].json }
        return o
    }
}

public struct SQLiteError: Error, CustomStringConvertible {
    public let code: Int32, message: String, sql: String?
    public var description: String { "SQLite \(code): \(message)\(sql.map { " — \($0)" } ?? "")" }
}

/// Minimal wrapper over the SQLite C API (the iOS counterpart of Android's SQLiteOpenHelper).
/// All access goes through one serial queue, so it can be used from any thread.
public final class SQLiteDatabase {
    private var handle: OpaquePointer?
    private let queue = DispatchQueue(label: "homeos.sqlite")
    private let key = DispatchSpecificKey<Bool>()
    public let path: String

    /// `path` = ":memory:" for tests.
    public init(path: String) throws {
        self.path = path
        queue.setSpecific(key: key, value: true)
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK else {
            let msg = String(cString: sqlite3_errmsg(handle)); sqlite3_close(handle)
            throw SQLiteError(code: -1, message: msg, sql: nil)
        }
        try execute("PRAGMA foreign_keys = ON")
        try execute("PRAGMA journal_mode = WAL")
    }

    deinit { sqlite3_close(handle) }

    /// Runs `block` on the database queue (re-entrant).
    public func sync<R>(_ block: () throws -> R) rethrows -> R {
        if DispatchQueue.getSpecific(key: key) == true { return try block() }
        return try queue.sync(execute: block)
    }

    public var userVersion: Int {
        get { (try? scalar("PRAGMA user_version")).map { Int($0) } ?? 0 }
        set { try? execute("PRAGMA user_version = \(newValue)") }
    }

    public func execute(_ sql: String, _ args: [Any?] = []) throws {
        try sync {
            let stmt = try prepare(sql, args)
            defer { sqlite3_finalize(stmt) }
            let rc = sqlite3_step(stmt)
            guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw error(rc, sql) }
        }
    }

    /// Number of rows changed by the last statement.
    public var changes: Int { sync { Int(sqlite3_changes(handle)) } }

    public func query(_ sql: String, _ args: [Any?] = []) throws -> [Row] {
        try sync {
            let stmt = try prepare(sql, args)
            defer { sqlite3_finalize(stmt) }
            let count = sqlite3_column_count(stmt)
            let columns = (0..<count).map { String(cString: sqlite3_column_name(stmt, $0)) }
            var rows: [Row] = []
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_DONE { break }
                guard rc == SQLITE_ROW else { throw error(rc, sql) }
                var values: [SQLValue] = []
                values.reserveCapacity(Int(count))
                for i in 0..<count {
                    switch sqlite3_column_type(stmt, i) {
                    case SQLITE_NULL: values.append(.null)
                    case SQLITE_INTEGER: values.append(.int(sqlite3_column_int64(stmt, i)))
                    case SQLITE_FLOAT: values.append(.real(sqlite3_column_double(stmt, i)))
                    case SQLITE_BLOB:
                        let n = Int(sqlite3_column_bytes(stmt, i))
                        values.append(.blob(n == 0 ? Data() : Data(bytes: sqlite3_column_blob(stmt, i), count: n)))
                    default: values.append(.text(String(cString: sqlite3_column_text(stmt, i))))
                    }
                }
                rows.append(Row(columns: columns, values: values))
            }
            return rows
        }
    }

    public func scalar(_ sql: String, _ args: [Any?] = []) throws -> Int64 {
        try query(sql, args).first?[0].int64 ?? 0
    }

    /// Insert or update from a column → value map.
    public func insert(_ table: String, _ values: [String: Any?]) throws {
        let cols = Array(values.keys)
        try execute("INSERT INTO \(table) (\(cols.joined(separator: ", "))) VALUES (\(cols.map { _ in "?" }.joined(separator: ", ")))", cols.map { values[$0]! })
    }
    public func update(_ table: String, _ values: [String: Any?], where clause: String, _ args: [Any?]) throws -> Int {
        let cols = Array(values.keys)
        try execute("UPDATE \(table) SET \(cols.map { "\($0) = ?" }.joined(separator: ", ")) WHERE \(clause)", cols.map { values[$0]! } + args)
        return changes
    }

    private var depth = 0
    /// Nested transactions become savepoints.
    public func transaction<R>(_ block: () throws -> R) throws -> R {
        try sync {
            let name = "sp\(depth)"
            try execute(depth == 0 ? "BEGIN IMMEDIATE" : "SAVEPOINT \(name)")
            depth += 1
            do {
                let r = try block()
                depth -= 1
                try execute(depth == 0 ? "COMMIT" : "RELEASE \(name)")
                return r
            } catch {
                depth -= 1
                if depth == 0 { try? execute("ROLLBACK") } else { try? execute("ROLLBACK TO \(name)"); try? execute("RELEASE \(name)") }
                throw error
            }
        }
    }
    public var inTransaction: Bool { sync { depth > 0 } }

    private func prepare(_ sql: String, _ args: [Any?]) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else { throw error(sqlite3_errcode(handle), sql) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, arg) in args.enumerated() {
            let idx = Int32(i + 1)
            switch SQLValue(arg) {
            case .null: sqlite3_bind_null(stmt, idx)
            case .int(let v): sqlite3_bind_int64(stmt, idx, v)
            case .real(let v): sqlite3_bind_double(stmt, idx, v)
            case .text(let v): sqlite3_bind_text(stmt, idx, v, -1, transient)
            case .blob(let v): _ = v.withUnsafeBytes { sqlite3_bind_blob(stmt, idx, $0.baseAddress, Int32(v.count), transient) }
            }
        }
        return stmt
    }

    private func error(_ rc: Int32, _ sql: String?) -> SQLiteError {
        SQLiteError(code: rc, message: String(cString: sqlite3_errmsg(handle)), sql: sql)
    }
}
