// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import GRDB
import ReaderCore

/// A value read from or bound to SQLite.
public enum SQLValue: Sendable, Equatable {
    case null
    case int(Int64)
    case double(Double)
    case text(String)

    init(_ any: Any?) {
        switch any {
        case nil: self = .null
        case let v as SQLValue: self = v
        case let v as Int: self = .int(Int64(v))
        case let v as Int64: self = .int(v)
        case let v as Int32: self = .int(Int64(v))
        case let v as Bool: self = .int(v ? 1 : 0)
        case let v as Double: self = .double(v)
        case let v as Date: self = .double(v.timeIntervalSince1970)
        case let v as String: self = .text(v)
        case let v as URL: self = .text(v.absoluteString)
        default:
            let m = Mirror(reflecting: any!)
            if m.displayStyle == .optional {
                if let child = m.children.first { self = SQLValue(child.value) } else { self = .null }
            } else {
                self = .text(String(describing: any!))
            }
        }
    }

    var databaseValue: DatabaseValue {
        switch self {
        case .null: .null
        case .int(let v): v.databaseValue
        case .double(let v): v.databaseValue
        case .text(let s): s.databaseValue
        }
    }
}

/// One result row, keyed by column name.
public struct SQLRow: Sendable {
    public let values: [String: SQLValue]

    init(_ row: GRDB.Row) {
        var d: [String: SQLValue] = [:]
        for (name, dbv) in row {
            switch dbv.storage {
            case .null: d[name] = .null
            case .int64(let v): d[name] = .int(v)
            case .double(let v): d[name] = .double(v)
            case .string(let s): d[name] = .text(s)
            case .blob: d[name] = .text("")
            }
        }
        values = d
    }

    public subscript(_ key: String) -> SQLValue? { values[key] }

    public func int(_ k: String) -> Int64? {
        switch values[k] {
        case .int(let v): return v
        case .double(let v): return Int64(v)
        case .text(let s): return Int64(s)
        default: return nil
        }
    }
    public func double(_ k: String) -> Double? {
        switch values[k] {
        case .int(let v): return Double(v)
        case .double(let v): return v
        case .text(let s): return Double(s)
        default: return nil
        }
    }
    public func string(_ k: String) -> String? {
        switch values[k] {
        case .text(let s): return s
        case .int(let v): return String(v)
        case .double(let v): return String(v)
        default: return nil
        }
    }
    public func bool(_ k: String) -> Bool { (int(k) ?? 0) != 0 }
    public func date(_ k: String) -> Date? { double(k).map(Date.init(timeIntervalSince1970:)) }
}

/// A thin SQL-first facade over GRDB. On disk it is a `DatabasePool` in WAL mode: one writer, and
/// reads that never wait for it (they see the last committed state), so a refresh writing in the
/// background never holds up the window. Calls made inside a write (a `transaction`) re-enter the
/// writer's connection so they see its own changes. In memory (tests) it's a single queue.
public final class Database: @unchecked Sendable {
    private let writer: any DatabaseWriter
    private let pool: DatabasePool?
    public let path: String

    public init(path: String) throws {
        self.path = path
        var config = Configuration()
        config.foreignKeysEnabled = true
        config.label = "Lento"
        // Smart Feed rules: whole words, patterns and matching case (see TextMatcher).
        config.prepareDatabase { db in db.add(function: Self.matchFunction) }
        if path == ":memory:" {
            writer = try DatabaseQueue(configuration: config)
            pool = nil
        } else {
            config.journalMode = .wal
            config.maximumReaderCount = 4
            config.busyMode = .timeout(5)
            let p = try DatabasePool(path: path, configuration: config)
            writer = p; pool = p
        }
    }

    static let matchFunction = DatabaseFunction("lento_match", argumentCount: 3, pure: true) { values in
        TextMatcher.sql(String.fromDatabaseValue(values[0]), String.fromDatabaseValue(values[1]) ?? "",
                        String.fromDatabaseValue(values[2]) ?? "w")
    }

    private static let writingKey = "rocks.adro.lento.db.writing"

    /// Run on the writer, marking this thread so reads made from inside go to the writer too.
    private func write<T>(_ body: (GRDB.Database) throws -> T) throws -> T {
        try writer.unsafeReentrantWrite { db in
            let d = Thread.current.threadDictionary
            let outer = d[Self.writingKey] as? Bool ?? false
            d[Self.writingKey] = true
            defer { d[Self.writingKey] = outer }
            return try body(db)
        }
    }

    private func read<T>(_ body: (GRDB.Database) throws -> T) throws -> T {
        if let pool, !(Thread.current.threadDictionary[Self.writingKey] as? Bool ?? false) {
            return try pool.unsafeReentrantRead(body)
        }
        return try write(body)
    }

    private func args(_ a: [Any?]) -> StatementArguments {
        StatementArguments(a.map { SQLValue($0).databaseValue })
    }

    @discardableResult
    public func execute(_ sql: String, _ args: Any?...) throws -> Int {
        try execute(sql, args: args)
    }

    @discardableResult
    public func execute(_ sql: String, args a: [Any?]) throws -> Int {
        // A PRAGMA or SELECT sent through execute still needs the writer (it may set state).
        try write { db in
            try db.execute(sql: sql, arguments: args(a))
            return db.changesCount
        }
    }

    public func query(_ sql: String, _ args: Any?...) throws -> [SQLRow] {
        try query(sql, args: args)
    }

    public func query(_ sql: String, args a: [Any?]) throws -> [SQLRow] {
        try read { db in
            try GRDB.Row.fetchAll(db, sql: sql, arguments: args(a)).map(SQLRow.init)
        }
    }

    public func scalarInt(_ sql: String, _ args: Any?...) throws -> Int64 {
        try read { db in
            try Int64.fetchOne(db, sql: sql, arguments: self.args(args)) ?? 0
        }
    }

    public var lastInsertID: Int64 {
        (try? write { $0.lastInsertedRowID }) ?? 0
    }

    public func transaction<T>(_ body: () throws -> T) throws -> T {
        try write { db in
            if db.isInsideTransaction { return try body() }
            var result: T?
            try db.inTransaction(.immediate) {
                result = try body()
                return .commit
            }
            return result!
        }
    }

    public var userVersion: Int {
        get { Int((try? write { try Int64.fetchOne($0, sql: "PRAGMA user_version") ?? 0 }) ?? 0) }
        set { _ = try? execute("PRAGMA user_version = \(newValue)") }
    }
}
