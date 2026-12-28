import XCTest
@testable import CrediSafe

final class CoreModelTests: XCTestCase {
    func testAppDeclaresBackgroundLocationAndSyncTaskCapabilities() throws {
        // Resolve the host app's built plist from the XCTest bundle location.
        // Read the plist file directly so the test verifies the packaged app
        // metadata rather than XCTest's filtered Bundle info dictionary.
        let testBundle = Bundle(for: CoreModelTests.self)
        let appBundleURL = testBundle.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let plistURL = appBundleURL.appendingPathComponent("Info.plist")
        let plistData = try Data(contentsOf: plistURL)
        let plist = try XCTUnwrap(
            PropertyListSerialization.propertyList(
                from: plistData,
                options: [],
                format: nil
            ) as? [String: Any]
        )

        XCTAssertEqual(plist["CFBundlePackageType"] as? String, "APPL")
        let permittedIdentifiers = plist["BGTaskSchedulerPermittedIdentifiers"] as? [String] ?? []
        let backgroundModes = plist["UIBackgroundModes"] as? [String] ?? []

        XCTAssertTrue(
            permittedIdentifiers.contains("com.credisafe.ios.sync"),
            "The packaged app must permit the registered background sync identifier."
        )
        XCTAssertTrue(
            backgroundModes.contains("location"),
            "The packaged app must declare background location for active journeys."
        )
        XCTAssertTrue(
            backgroundModes.contains("processing"),
            "The packaged app must declare processing for best-effort background sync."
        )

        // Apple requires the privacy manifest to be embedded in the app bundle,
        // not merely present in the source repository.
        let privacyManifestURL = appBundleURL.appendingPathComponent("PrivacyInfo.xcprivacy")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: privacyManifestURL.path),
            "PrivacyInfo.xcprivacy must be present in the packaged app."
        )
        let privacyData = try Data(contentsOf: privacyManifestURL)
        let privacyPlist = try XCTUnwrap(
            PropertyListSerialization.propertyList(
                from: privacyData,
                options: [],
                format: nil
            ) as? [String: Any]
        )
        let collectedTypes = try XCTUnwrap(
            privacyPlist["NSPrivacyCollectedDataTypes"] as? [[String: Any]]
        )
        XCTAssertGreaterThanOrEqual(collectedTypes.count, 6)
        XCTAssertEqual(privacyPlist["NSPrivacyTracking"] as? Bool, false)
    }
    func testAPIClientSupportsAnIsolatedStagingBaseURL() throws {
        let stagingURL = try XCTUnwrap(URL(string: "https://credisafe-staging.example.com/v1/"))
        let client = APIClient(baseURL: stagingURL)
        XCTAssertEqual(client.baseURL, stagingURL)
    }

    func testAuthRequestEncodesTrustedIOSPlatform() throws {
        let request = AuthRequest(
            deviceId: "device-1",
            email: "driver@example.com",
            password: "password123",
            name: nil,
            platform: "IOS"
        )
        let data = try JSONEncoder().encode(request)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["platform"] as? String, "IOS")
    }

    func testAccountProgressionDecodesCanonicalServerTotals() throws {
        let json = Data("""
        {
          "totalXp": 725,
          "rewardPoints": 94,
          "currentLevel": 4,
          "verifiedTripCount": 31
        }
        """.utf8)
        let progression = try JSONDecoder().decode(AccountProgression.self, from: json)
        XCTAssertEqual(progression.totalXp, 725)
        XCTAssertEqual(progression.rewardPoints, 94)
        XCTAssertEqual(progression.currentLevel, 4)
        XCTAssertEqual(progression.verifiedTripCount, 31)
    }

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
        let value = try TelemetryEncoder.gzip(Data(#"{"ok":true}"#.utf8))
        XCTAssertGreaterThan(value.count, 18)
        XCTAssertEqual(Array(value.prefix(2)), [0x1f, 0x8b])
    }

    func testTripQueueSerializationPreservesAccountAndStableId() throws {
        var trip = TripDraft(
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
        trip.userId = "owner-1"
        let restored = try JSONDecoder().decode(TripDraft.self, from: JSONEncoder().encode(trip))
        XCTAssertEqual(restored.id, trip.id)
        XCTAssertEqual(restored.userId, "owner-1")
        XCTAssertEqual(restored.syncState, "FAILED")
        XCTAssertEqual(restored.lastSyncError, "offline")
        XCTAssertNil(restored.sourcePlatform)
        XCTAssertFalse(TripPlatformPolicy.canUpload(sourcePlatform: restored.sourcePlatform, sessionPlatform: "IOS"))
    }

    func testServerTripDecodesSnakeCaseAndNumericStrings() throws {
        let json = Data("""
        {
          "id":"trip-1",
          "started_at":"2026-12-28T12:00:00.000Z",
          "ended_at":null,
          "distance_m":"1250.5",
          "duration_ms":120000,
          "avg_speed_kmh":"37.5",
          "max_speed_kmh":60,
          "safety_score":92,
          "xp":"18",
          "reward_points":9,
          "status":"VALIDATED",
          "eligibility_reason":null,
          "engine_version":"XP_RULESET_V2",
          "trip_classification":"ELIGIBLE",
          "telemetry_available":true
        }
        """.utf8)
        let trip = try JSONDecoder().decode(ServerTrip.self, from: json)
        XCTAssertEqual(trip.id, "trip-1")
        XCTAssertEqual(trip.distanceM, 1_250.5)
        XCTAssertEqual(trip.xp, 18)
        XCTAssertEqual(trip.rewardPoints, 9)
    }

    func testEligibilityBlocksLowMotionCoverageAndAllowsQualifiedEvidence() {
        let blocked = TripEligibilityPolicy.assess(
            distanceM: 1_000, durationMs: 180_000, averageSpeedKmh: 30, gpsQuality: 0.9,
            sensorQuality: 0.1, telemetryQuality: 0.6, sampleCount: 100,
            integrityFlags: [], mobilityMode: "DRIVING", mobilityConfidence: 90
        )
        XCTAssertEqual(blocked.syncState, "NOT_ELIGIBLE")

        let eligible = TripEligibilityPolicy.assess(
            distanceM: 1_000, durationMs: 180_000, averageSpeedKmh: 30, gpsQuality: 0.9,
            sensorQuality: 0.8, telemetryQuality: 0.86, sampleCount: 100,
            integrityFlags: [], mobilityMode: "DRIVING", mobilityConfidence: 90
        )
        XCTAssertEqual(eligible.syncState, "PENDING")
    }
    func testBackgroundSessionSnapshotKeepsTokenAndOwnerTogether() throws {
        let snapshot = BackgroundSessionSnapshot(
            accessToken: "access-token",
            userId: "account-123",
            expiresAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(BackgroundSessionSnapshot.self, from: data)
        XCTAssertEqual(decoded, snapshot)
        XCTAssertEqual(decoded.accessToken, "access-token")
        XCTAssertEqual(decoded.userId, "account-123")
    }

    func testPlatformProvenanceBlocksLegacyAndCrossPlatformTripReplay() {
        XCTAssertTrue(TripPlatformPolicy.canUpload(sourcePlatform: "IOS", sessionPlatform: "IOS"))
        XCTAssertFalse(TripPlatformPolicy.canUpload(sourcePlatform: nil, sessionPlatform: "IOS"))
        XCTAssertFalse(TripPlatformPolicy.canUpload(sourcePlatform: "ANDROID", sessionPlatform: "IOS"))
        XCTAssertFalse(TripPlatformPolicy.canUpload(sourcePlatform: "WEB", sessionPlatform: "IOS"))
    }

    func testServerPendingRetryRemainsExplicitAfterFailureOrInterruption() {
        XCTAssertFalse(TripSyncStatePolicy.isRetryable("SERVER_PENDING"))
        XCTAssertTrue(TripSyncStatePolicy.isRetryable("SERVER_PENDING", includeServerPending: true))
        XCTAssertEqual(TripSyncStatePolicy.inFlightState(for: "SERVER_PENDING"), "SERVER_PENDING_SYNCING")
        XCTAssertEqual(TripSyncStatePolicy.failureState(for: "SERVER_PENDING"), "SERVER_PENDING")
        XCTAssertEqual(TripSyncStatePolicy.recoveredState(for: "SERVER_PENDING_SYNCING"), "SERVER_PENDING")
        XCTAssertFalse(TripSyncStatePolicy.isRetryable("SERVER_PENDING_SYNCING", includeServerPending: true))
    }

    func testPlatformReadinessURLUsesHealthOutsideVersionedAPIPath() throws {
        let apiURL = try XCTUnwrap(URL(string: "https://staging.example.com/v1/"))
        XCTAssertEqual(
            try APIClient.platformReadinessURL(for: apiURL).absoluteString,
            "https://staging.example.com/health"
        )
    }

    func testPlatformReadinessRequiresAllServerMigrationSignals() throws {
        let readyData = Data("""
        {
          "status": "ok",
          "database": "ok",
          "authReady": true,
          "platformColumnsReady": true,
          "webAccountDataReady": true,
          "version": "2.7.0"
        }
        """.utf8)
        let ready = try JSONDecoder().decode(PlatformReadinessResponse.self, from: readyData)
        XCTAssertTrue(ready.supportsIOSPlatformSessions)

        let legacyData = Data("""
        {
          "status": "ok",
          "database": "ok",
          "authReady": true,
          "version": "2.6.0"
        }
        """.utf8)
        let legacy = try JSONDecoder().decode(PlatformReadinessResponse.self, from: legacyData)
        XCTAssertFalse(legacy.supportsIOSPlatformSessions)
    }

}
