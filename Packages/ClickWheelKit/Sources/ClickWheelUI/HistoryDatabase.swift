import Foundation
import SQLite3

/// Confined to HistoryStore's actor, including all statement lifetimes. The connection
/// owns its pointer so actor destruction needs no nonisolated pointer access.
final class HistoryDatabase {
    enum Value {
        case text(String), integer(Int64), real(Double), blob(Data), null
        var integer: Int64 { if case .integer(let n) = self { n } else { 0 } }
        var real: Double { if case .real(let n) = self { n } else { Double(integer) } }
        var data: Data { if case .blob(let d) = self { d } else { Data() } }
        var text: String { if case .text(let s) = self { s } else { "" } }
    }

    private let handle: OpaquePointer

    init(url: URL, create: Bool) throws {
        var pointer: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX | (create ? SQLITE_OPEN_CREATE : 0)
        let code = sqlite3_open_v2(url.path, &pointer, flags, nil)
        guard code == SQLITE_OK, let pointer else {
            if let pointer { sqlite3_close(pointer) }
            throw History.Failure.sqlite(code)
        }
        handle = pointer
        sqlite3_busy_timeout(handle, 1000)
    }

    deinit { sqlite3_close(handle) }

    @discardableResult
    func query(_ sql: String, _ values: [Value] = []) throws -> [[Value]] {
        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard prepared == SQLITE_OK, let statement else { throw History.Failure.sqlite(prepared) }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let code: Int32
            switch value {
            case .integer(let n): code = sqlite3_bind_int64(statement, index, n)
            case .real(let n): code = sqlite3_bind_double(statement, index, n)
            case .null: code = sqlite3_bind_null(statement, index)
            case .text(let s): code = sqlite3_bind_text(statement, index, s, -1, transient)
            case .blob(let data):
                code = data.withUnsafeBytes { sqlite3_bind_blob(statement, index, $0.baseAddress, Int32($0.count), transient) }
            }
            guard code == SQLITE_OK else { throw History.Failure.sqlite(code) }
        }
        var rows: [[Value]] = []
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { return rows }
            guard code == SQLITE_ROW else { throw History.Failure.sqlite(code) }
            var row: [Value] = []
            for i in 0..<sqlite3_column_count(statement) {
                switch sqlite3_column_type(statement, i) {
                case SQLITE_INTEGER: row.append(.integer(sqlite3_column_int64(statement, i)))
                case SQLITE_FLOAT: row.append(.real(sqlite3_column_double(statement, i)))
                case SQLITE_TEXT: row.append(.text(String(cString: sqlite3_column_text(statement, i))))
                case SQLITE_BLOB:
                    let size = Int(sqlite3_column_bytes(statement, i))
                    if let bytes = sqlite3_column_blob(statement, i) { row.append(.blob(Data(bytes: bytes, count: size))) }
                    else { row.append(.blob(Data())) }
                default: row.append(.null)
                }
            }
            rows.append(row)
        }
    }

    func executeScript(_ sql: String) throws {
        let code = sqlite3_exec(handle, sql, nil, nil, nil)
        guard code == SQLITE_OK else { throw History.Failure.sqlite(code) }
    }

    func encode<T: Encodable>(_ value: T) throws -> Value {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return .blob(try encoder.encode(value))
    }

    func decode<T: Decodable>(_ type: T.Type, _ value: Value) throws -> T {
        try JSONDecoder().decode(type, from: value.data)
    }
}
