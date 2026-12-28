import Foundation
import SQLite3

@MainActor
final class LocalTripStore {
    static let shared = LocalTripStore()

    private var database: OpaquePointer?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private init() {
        openDatabase()
        markInterruptedWork()
    }

    deinit {
        if let database { sqlite3_close(database) }
    }

    private var transient: sqlite3_destructor_type {
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    }

    private func openDatabase() {
        do {
            let directory = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let url = directory.appendingPathComponent("credisafe-trips.sqlite")
            guard sqlite3_open(url.path, &database) == SQLITE_OK else {
                throw CrediSafeError.storage("Could not open SQLite database.")
            }
            try execute("PRAGMA foreign_keys = ON;")
            try execute("""
                CREATE TABLE IF NOT EXISTS trips (
                    id TEXT PRIMARY KEY NOT NULL,
                    payload TEXT NOT NULL,
                    sync_state TEXT NOT NULL,
                    updated_at INTEGER NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_trips_sync_state ON trips(sync_state);
                CREATE INDEX IF NOT EXISTS idx_trips_owner ON trips(json_extract(payload, '$.userId'));
                CREATE TABLE IF NOT EXISTS trip_samples (
                    trip_id TEXT NOT NULL,
                    sample_index INTEGER NOT NULL,
                    payload TEXT NOT NULL,
                    PRIMARY KEY (trip_id, sample_index),
                    FOREIGN KEY (trip_id) REFERENCES trips(id) ON DELETE CASCADE
                );
                CREATE TABLE IF NOT EXISTS trip_events (
                    trip_id TEXT NOT NULL,
                    event_index INTEGER NOT NULL,
                    payload TEXT NOT NULL,
                    PRIMARY KEY (trip_id, event_index),
                    FOREIGN KEY (trip_id) REFERENCES trips(id) ON DELETE CASCADE
                );
                """)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: url.path
            )
        } catch {
            database = nil
        }
    }

    private func execute(_ sql: String) throws {
        guard let database else { throw CrediSafeError.storage("Database is unavailable.") }
        var errorPointer: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(database, sql, nil, nil, &errorPointer)
        guard result == SQLITE_OK else {
            let message = errorPointer.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(database))
            sqlite3_free(errorPointer)
            throw CrediSafeError.storage(message)
        }
    }

    private func bind(_ value: String, to statement: OpaquePointer, at index: Int32) {
        sqlite3_bind_text(statement, index, value, -1, transient)
    }

    private func encodedHeader(_ trip: TripDraft) throws -> String {
        var header = trip
        header.samples = []
        header.events = []
        let data = try encoder.encode(header)
        guard let text = String(data: data, encoding: .utf8) else {
            throw CrediSafeError.storage("Could not encode journey metadata.")
        }
        return text
    }

    private func saveHeader(_ trip: TripDraft) throws {
        guard let database else { throw CrediSafeError.storage("Database is unavailable.") }
        let payload = try encodedHeader(trip)
        var statement: OpaquePointer?
        let sql = """
            INSERT INTO trips(id,payload,sync_state,updated_at) VALUES(?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET
              payload=excluded.payload,
              sync_state=excluded.sync_state,
              updated_at=excluded.updated_at
            """
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw CrediSafeError.storage("Could not prepare journey metadata write.")
        }
        defer { sqlite3_finalize(statement) }
        bind(trip.id, to: statement, at: 1)
        bind(payload, to: statement, at: 2)
        bind(trip.syncState, to: statement, at: 3)
        sqlite3_bind_int64(statement, 4, Int64(Date().timeIntervalSince1970 * 1000))
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw CrediSafeError.storage(String(cString: sqlite3_errmsg(database)))
        }
    }

    func beginRecording(_ trip: TripDraft) throws {
        var recording = trip
        recording.syncState = "RECORDING"
        try saveHeader(recording)
    }

    func checkpoint(_ trip: TripDraft) throws {
        var recording = trip
        recording.syncState = "RECORDING"
        try saveHeader(recording)
    }

    func appendSample(_ sample: TelemetrySample, index: Int) throws {
        guard let database else { throw CrediSafeError.storage("Database is unavailable.") }
        let data = try encoder.encode(sample)
        guard let payload = String(data: data, encoding: .utf8) else {
            throw CrediSafeError.storage("Could not encode telemetry sample.")
        }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "INSERT OR REPLACE INTO trip_samples(trip_id,sample_index,payload) VALUES(?,?,?)",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw CrediSafeError.storage("Could not prepare telemetry write.")
        }
        defer { sqlite3_finalize(statement) }
        bind(sample.tripId, to: statement, at: 1)
        sqlite3_bind_int64(statement, 2, Int64(index))
        bind(payload, to: statement, at: 3)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw CrediSafeError.storage(String(cString: sqlite3_errmsg(database)))
        }
    }

    func appendEvent(_ event: TripEvent, tripId: String, index: Int) throws {
        guard let database else { throw CrediSafeError.storage("Database is unavailable.") }
        let data = try encoder.encode(event)
        guard let payload = String(data: data, encoding: .utf8) else {
            throw CrediSafeError.storage("Could not encode driving event.")
        }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "INSERT OR REPLACE INTO trip_events(trip_id,event_index,payload) VALUES(?,?,?)",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw CrediSafeError.storage("Could not prepare event write.")
        }
        defer { sqlite3_finalize(statement) }
        bind(tripId, to: statement, at: 1)
        sqlite3_bind_int64(statement, 2, Int64(index))
        bind(payload, to: statement, at: 3)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw CrediSafeError.storage(String(cString: sqlite3_errmsg(database)))
        }
    }

    private func deleteRows(_ table: String, tripId: String) throws {
        guard let database else { throw CrediSafeError.storage("Database is unavailable.") }
        let allowedTables = ["trip_samples", "trip_events"]
        guard allowedTables.contains(table) else { throw CrediSafeError.storage("Invalid local table.") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "DELETE FROM \(table) WHERE trip_id=?", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw CrediSafeError.storage("Could not prepare local evidence replacement.")
        }
        defer { sqlite3_finalize(statement) }
        bind(tripId, to: statement, at: 1)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw CrediSafeError.storage(String(cString: sqlite3_errmsg(database)))
        }
    }

    func save(_ trip: TripDraft) throws {
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            try saveHeader(trip)
            try deleteRows("trip_samples", tripId: trip.id)
            try deleteRows("trip_events", tripId: trip.id)
            for (index, sample) in trip.samples.enumerated() {
                try appendSample(sample, index: index)
            }
            for (index, event) in trip.events.enumerated() {
                try appendEvent(event, tripId: trip.id, index: index)
            }
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    func updateState(id: String, state: String, error: String? = nil) {
        guard var trip = load(id: id) else { return }
        trip.syncState = state
        trip.lastSyncError = error
        try? saveHeader(trip)
    }

    func load(id: String) -> TripDraft? {
        guard let database else { return nil }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT payload,sync_state FROM trips WHERE id=?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else { return nil }
        defer { sqlite3_finalize(statement) }
        bind(id, to: statement, at: 1)
        guard sqlite3_step(statement) == SQLITE_ROW,
              let raw = sqlite3_column_text(statement, 0),
              let stateRaw = sqlite3_column_text(statement, 1) else { return nil }

        guard var trip = try? decoder.decode(TripDraft.self, from: Data(String(cString: raw).utf8)) else {
            return nil
        }
        trip.syncState = String(cString: stateRaw)
        trip.samples = loadSamples(tripId: id)
        trip.events = loadEvents(tripId: id)
        return trip
    }

    private func loadSamples(tripId: String) -> [TelemetrySample] {
        guard let database else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT payload FROM trip_samples WHERE trip_id=? ORDER BY sample_index",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        bind(tripId, to: statement, at: 1)
        var values: [TelemetrySample] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let raw = sqlite3_column_text(statement, 0),
                  let value = try? decoder.decode(TelemetrySample.self, from: Data(String(cString: raw).utf8)) else {
                continue
            }
            values.append(value)
        }
        return values
    }

    private func loadEvents(tripId: String) -> [TripEvent] {
        guard let database else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT payload FROM trip_events WHERE trip_id=? ORDER BY event_index",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        bind(tripId, to: statement, at: 1)
        var values: [TripEvent] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let raw = sqlite3_column_text(statement, 0),
                  let value = try? decoder.decode(TripEvent.self, from: Data(String(cString: raw).utf8)) else {
                continue
            }
            values.append(value)
        }
        return values
    }

    func all(userId: String? = nil) -> [TripDraft] {
        guard let database else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT id FROM trips ORDER BY updated_at DESC", -1, &statement, nil) == SQLITE_OK,
              let statement else { return [] }
        var ids: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let raw = sqlite3_column_text(statement, 0) { ids.append(String(cString: raw)) }
        }
        sqlite3_finalize(statement)
        let records = ids.compactMap { load(id: $0) }
        guard let userId else { return records }
        return records.filter { $0.userId == userId }
    }

    /// Erases all local journey headers and evidence for one account after
    /// the server has confirmed account deletion. SQLite cascades samples/events.
    func deleteAll(userId: String) throws {
        guard !userId.isEmpty, let database else {
            throw CrediSafeError.storage("Local journey database is unavailable.")
        }
        var statement: OpaquePointer?
        let sql = "DELETE FROM trips WHERE json_extract(payload, '$.userId') = ?"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw CrediSafeError.storage("Could not prepare local account-data deletion.")
        }
        defer { sqlite3_finalize(statement) }
        bind(userId, to: statement, at: 1)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw CrediSafeError.storage("Could not erase local journey evidence.")
        }
    }

    func pending(userId: String, includeServerPending: Bool = false) -> [TripDraft] {
        guard !userId.isEmpty else { return [] }
        return all(userId: userId).filter {
            $0.classification == "ELIGIBLE" &&
            TripSyncStatePolicy.isRetryable($0.syncState, includeServerPending: includeServerPending)
        }
    }

    private func markInterruptedWork() {
        guard let database else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "UPDATE trips SET sync_state=CASE WHEN sync_state='RECORDING' THEN 'INTERRUPTED' WHEN sync_state='SYNCING' THEN 'FAILED' WHEN sync_state='SERVER_PENDING_SYNCING' THEN 'SERVER_PENDING' ELSE sync_state END, updated_at=? WHERE sync_state IN ('RECORDING','SYNCING','SERVER_PENDING_SYNCING')",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, now)
        sqlite3_step(statement)
    }
}
