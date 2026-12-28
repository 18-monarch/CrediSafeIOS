import Foundation
import SQLite3

@MainActor
final class LocalTripStore {
    static let shared = LocalTripStore()
    private var database: OpaquePointer?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private init() { openDatabase() }

    deinit {
        if let database { sqlite3_close(database) }
    }

    private func openDatabase() {
        do {
            let directory = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let path = directory.appendingPathComponent("credisafe-trips.sqlite").path
            guard sqlite3_open(path, &database) == SQLITE_OK else {
                throw CrediSafeError.storage("Could not open SQLite database.")
            }
            sqlite3_exec(database, """
                CREATE TABLE IF NOT EXISTS trips (
                    id TEXT PRIMARY KEY NOT NULL,
                    payload TEXT NOT NULL,
                    sync_state TEXT NOT NULL,
                    updated_at INTEGER NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_trips_sync_state ON trips(sync_state);
                """, nil, nil, nil)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: path
            )
        } catch {
            database = nil
        }
    }

    func save(_ trip: TripDraft) throws {
        guard let database else { throw CrediSafeError.storage("Database is unavailable.") }
        let data = try encoder.encode(trip)
        guard let json = String(data: data, encoding: .utf8) else {
            throw CrediSafeError.storage("Could not encode journey.")
        }
        var statement: OpaquePointer?
        let sql = "INSERT INTO trips(id,payload,sync_state,updated_at) VALUES(?,?,?,?) ON CONFLICT(id) DO UPDATE SET payload=excluded.payload,sync_state=excluded.sync_state,updated_at=excluded.updated_at"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw CrediSafeError.storage("Could not prepare journey write.")
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(statement, 1, trip.id, -1, transient)
        sqlite3_bind_text(statement, 2, json, -1, transient)
        sqlite3_bind_text(statement, 3, trip.syncState, -1, transient)
        sqlite3_bind_int64(statement, 4, Int64(Date().timeIntervalSince1970 * 1000))
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw CrediSafeError.storage(String(cString: sqlite3_errmsg(database)))
        }
    }

    func updateState(id: String, state: String, error: String? = nil) {
        guard let database, var trip = load(id: id) else { return }
        trip.syncState = state
        trip.lastSyncError = error
        try? save(trip)
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "UPDATE trips SET sync_state=?, updated_at=? WHERE id=?", -1, &statement, nil) == SQLITE_OK,
              let statement else { return }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(statement, 1, state, -1, transient)
        sqlite3_bind_int64(statement, 2, Int64(Date().timeIntervalSince1970 * 1000))
        sqlite3_bind_text(statement, 3, id, -1, transient)
        sqlite3_step(statement)
    }

    func load(id: String) -> TripDraft? {
        guard let database else { return nil }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT payload FROM trips WHERE id=?", -1, &statement, nil) == SQLITE_OK,
              let statement else { return nil }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(statement, 1, id, -1, transient)
        guard sqlite3_step(statement) == SQLITE_ROW,
              let raw = sqlite3_column_text(statement, 0) else { return nil }
        return try? decoder.decode(TripDraft.self, from: Data(String(cString: raw).utf8))
    }

    func all() -> [TripDraft] {
        guard let database else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT payload FROM trips ORDER BY updated_at DESC", -1, &statement, nil) == SQLITE_OK,
              let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var values: [TripDraft] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let raw = sqlite3_column_text(statement, 0) else { continue }
            if let value = try? decoder.decode(TripDraft.self, from: Data(String(cString: raw).utf8)) {
                values.append(value)
            }
        }
        return values
    }

    func pending() -> [TripDraft] {
        all().filter { ["PENDING", "FAILED", "SERVER_PENDING"].contains($0.syncState) }
    }
}
