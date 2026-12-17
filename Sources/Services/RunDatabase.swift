import Foundation
import SQLite3

/// One connection per serialized operation. Never pass a connection across tasks.
/// The old JSON is a recovery copy; user_version, not an empty table, gates migration.
final class RunDatabase {
    enum Change {
        case load
        case insert([RunRecord])
        case remove(Set<UUID>)
        case shoe(UUID, RunningShoe?)
    }

    private let db: OpaquePointer
    private let legacy: URL
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(legacy: URL) throws {
        self.legacy = legacy
        let file = legacy.deletingPathExtension().appendingPathExtension("sqlite3")
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard status == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            throw CocoaError(.fileWriteUnknown)
        }
        db = handle
        sqlite3_busy_timeout(db, 3000)
    }

    deinit { sqlite3_close(db) }

    private func check(_ code: Int32, _ expected: Int32 = SQLITE_OK) throws {
        guard code == expected else {
            throw NSError(domain: "RunTracker.SQLite", code: Int(code), userInfo: [
                NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))
            ])
        }
    }

    private func execute(_ sql: String) throws {
        try check(sqlite3_exec(db, sql, nil, nil, nil))
    }

    private func statement<T>(_ sql: String, _ body: (OpaquePointer) throws -> T) throws -> T {
        var pointer: OpaquePointer?
        try check(sqlite3_prepare_v2(db, sql, -1, &pointer, nil))
        guard let pointer else { throw CocoaError(.fileReadCorruptFile) }
        defer { sqlite3_finalize(pointer) }
        return try body(pointer)
    }

    private func save(_ run: RunRecord, replacing: Bool = false) throws {
        guard run.isValidForImport else { throw CocoaError(.fileReadCorruptFile) }
        let bytes = try JSONEncoder().encode(run)
        guard let count = Int32(exactly: bytes.count) else { throw CocoaError(.fileWriteUnknown) }
        let sql = replacing ? "UPDATE runs SET payload=?2 WHERE id=?1" : "INSERT INTO runs(id,payload) VALUES(?1,?2)"
        try statement(sql) { stmt in
            try check(sqlite3_bind_text(stmt, 1, run.id.uuidString, -1, transient))
            try bytes.withUnsafeBytes { buffer in
                try check(sqlite3_bind_blob(stmt, 2, buffer.baseAddress, count, transient))
            }
            try check(sqlite3_step(stmt), SQLITE_DONE)
            guard sqlite3_changes(db) == 1 else { throw CocoaError(.fileWriteUnknown) }
        }
    }

    private func readAll() throws -> [RunRecord] {
        try statement("SELECT id,payload FROM runs") { stmt in
            var records = [RunRecord]()
            while true {
                let code = sqlite3_step(stmt)
                if code == SQLITE_DONE { return records }
                try check(code, SQLITE_ROW)
                guard let id = sqlite3_column_text(stmt, 0), let bytes = sqlite3_column_blob(stmt, 1)
                else { throw CocoaError(.fileReadCorruptFile) }
                let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 1)))
                let record = try JSONDecoder().decode(RunRecord.self, from: data)
                guard record.isValidForImport, record.id.uuidString == String(cString: id) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                records.append(record)
            }
        }
    }

    private func migrate() throws -> [RunRecord] {
        var old = [RunRecord]()
        do {
            old = try JSONDecoder().decode([RunRecord].self, from: Data(contentsOf: legacy))
        } catch CocoaError.fileReadNoSuchFile {
            // New installation. Other errors, including protected files, must abort.
        }
        try execute("CREATE TABLE runs(id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL)")
        for record in old { try save(record) }
        let verified = try readAll()
        guard verified.count == old.count, Set(verified.map(\.id)) == Set(old.map(\.id)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try execute("PRAGMA user_version=1")
        return verified
    }

    /// The caller supplies the last committed snapshot. Re-read only on load or retry.
    func apply(_ change: Change, snapshot: [RunRecord]?) throws -> [RunRecord] {
        try execute("BEGIN IMMEDIATE")
        var committed = false
        defer { if !committed { try? execute("ROLLBACK") } }
        let version = try statement("PRAGMA user_version") { stmt in
            try check(sqlite3_step(stmt), SQLITE_ROW)
            return sqlite3_column_int(stmt, 0)
        }
        var records: [RunRecord]
        switch version {
        case 0:
            guard snapshot == nil else { throw CocoaError(.fileReadCorruptFile) }
            records = try migrate()
        case 1:
            if let snapshot { records = snapshot } else { records = try readAll() }
        default: throw CocoaError(.fileReadCorruptFile)
        }
        switch change {
        case .load: break
        case .insert(let incoming):
            var ids = Set(records.map(\.id))
            for record in incoming {
                guard record.isValidForImport else { throw CocoaError(.fileReadCorruptFile) }
                if ids.insert(record.id).inserted {
                    try save(record)
                    records.append(record)
                }
            }
        case .remove(let ids):
            for id in ids {
                try statement("DELETE FROM runs WHERE id=?1") { stmt in
                    try check(sqlite3_bind_text(stmt, 1, id.uuidString, -1, transient))
                    try check(sqlite3_step(stmt), SQLITE_DONE)
                }
            }
            records.removeAll { ids.contains($0.id) }
        case .shoe(let id, let shoe):
            if let index = records.firstIndex(where: { $0.id == id }) {
                records[index].shoe = shoe
                try save(records[index], replacing: true)
            }
        }
        try execute("COMMIT")
        committed = true
        return records.sorted {
            $0.startedAt == $1.startedAt ? $0.id.uuidString < $1.id.uuidString : $0.startedAt > $1.startedAt
        }
    }
}
