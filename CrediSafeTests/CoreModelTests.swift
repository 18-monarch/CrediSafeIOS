import XCTest
@testable import CrediSafe

final class CoreModelTests: XCTestCase {
    func testTelemetrySampleEncodesServerContractKeys() throws {
        let sample = TelemetrySample(
            tripId: "trip-1",
            timestampMs: 1_700_000_000_000,
            locationTimestampMs: 1_700_000_000_000,
            latitude: 22.3,
            longitude: 73.2,
            accuracyM: 4,
            speedKmh: 30,
            bearingDeg: 90,
            ax: 0, ay: 0, az: 0,
            gx: 0, gy: 0, gz: 0,
            lax: 0, lay: 0, laz: 0,
            rx: nil, ry: nil, rz: nil, rw: nil,
            longAcc: 0.1, latAcc: 0.2, verticalAcc: 0,
            jerkLong: nil, jerkLat: nil
        )
        let data = try TelemetryEncoder.jsonData([sample])
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(json.first?["timestampMs"] as? Int, 1_700_000_000_000)
        XCTAssertEqual(json.first?["locationTimestampMs"] as? Int, 1_700_000_000_000)
        XCTAssertNotNil(json.first?["longAcc"])
    }

    func testSHA256KnownValue() {
        XCTAssertEqual(
            TelemetryEncoder.sha256(Data("abc".utf8)),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    func testGzipProducesGzipHeader() throws {
        let value = try TelemetryEncoder.gzip(Data("{\\"ok\\":true}".utf8))
        XCTAssertGreaterThan(value.count, 18)
        XCTAssertEqual(Array(value.prefix(2)), [0x1f, 0x8b])
    }

    func testTripQueueSerializationPreservesStableTripIdAndState() throws {
        let trip = TripDraft(
            id: "stable-trip-id",
            startedAt: 100,
            endedAt: 200,
            distanceM: 50,
            durationMs: 100,
            avgSpeedKmh: 0,
            maxSpeedKmh: 0,
            gpsQuality: 0.9,
            sensorQuality: 0.8,
            telemetryQuality: 0.8,
            vehicleId: nil,
            classification: "ELIGIBLE",
            integrityFlags: [],
            samples: [],
            events: [],
            syncState: "FAILED",
            lastSyncError: "offline"
        )
        let restored = try JSONDecoder().decode(TripDraft.self, from: JSONEncoder().encode(trip))
        XCTAssertEqual(restored.id, trip.id)
        XCTAssertEqual(restored.syncState, "FAILED")
        XCTAssertEqual(restored.lastSyncError, "offline")
    }
}
