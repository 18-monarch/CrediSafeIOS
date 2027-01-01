import Foundation

struct AuthRequest: Encodable {
    let deviceId: String
    let email: String?
    let password: String?
    let name: String?
    let platform: String
}

struct RefreshRequest: Encodable {
    let deviceId: String
    let refreshToken: String
}

struct DeleteAccountRequest: Encodable {
    let confirmation: String
    let password: String?
}

struct DeleteAccountResponse: Decodable {
    let deleted: Bool
    let deletedJourneyCount: Int
    let linkedWebsiteAccountRemains: Bool
    let message: String
}

struct AuthResponse: Decodable {
    let accessToken: String
    let expiresIn: Int
    let userId: String
    let refreshToken: String?
    let refreshExpiresIn: Int?
}

struct PlatformReadinessResponse: Decodable {
    let status: String
    let database: String
    let authReady: Bool?
    let platformColumnsReady: Bool?
    let webAccountDataReady: Bool?
    let version: String?
    
    var supportsIOSPlatformSessions: Bool {
        status == "ok" &&
        database == "ok" &&
        authReady == true &&
        platformColumnsReady == true &&
        webAccountDataReady == true
    }
}

struct AccountResponse: Decodable {
    let account: AccountIdentity
    let progression: AccountProgression?
    let website: WebsiteConnection
    let checkedAt: String
}

struct AccountProgression: Decodable {
    let totalXp: Int
    let rewardPoints: Int
    let currentLevel: Int
    let verifiedTripCount: Int
}

struct AccountIdentity: Decodable {
    let id: String
    let name: String?
    let email: String?
    let accountType: String
    let status: String
    let createdAt: String?
}

struct WebsiteConnection: Decodable {
    let linked: Bool
    let linkedAt: String?
    let importedVehicleCount: Int
}

struct Vehicle: Codable, Identifiable {
    let id: String
    var make: String
    var model: String
    var registrationNumber: String?
    var vehicleType: String
    var isPrimary: Bool
    var verificationStatus: String?
    var sourcePlatform: String?
    var createdAt: String?
}

struct VehicleUpsert: Encodable {
    let id: String
    let make: String
    let model: String
    let registrationNumber: String?
    let vehicleType: String
    let isPrimary: Bool
}

struct ServerTrip: Decodable, Identifiable {
    let id: String
    let startedAt: String
    let endedAt: String?
    let distanceM: Double?
    let durationMs: Double?
    let avgSpeedKmh: Double?
    let maxSpeedKmh: Double?
    let safetyScore: Int?
    let xp: Int?
    let rewardPoints: Int?
    let status: String
    let eligibilityReason: String?
    let engineVersion: String?
    let tripClassification: String?
    let telemetryAvailable: Bool?

    enum CodingKeys: String, CodingKey {
        case id, status, xp
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case distanceM = "distance_m"
        case durationMs = "duration_ms"
        case avgSpeedKmh = "avg_speed_kmh"
        case maxSpeedKmh = "max_speed_kmh"
        case safetyScore = "safety_score"
        case rewardPoints = "reward_points"
        case eligibilityReason = "eligibility_reason"
        case engineVersion = "engine_version"
        case tripClassification = "trip_classification"
        case telemetryAvailable = "telemetry_available"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        startedAt = try values.decode(String.self, forKey: .startedAt)
        endedAt = try values.decodeIfPresent(String.self, forKey: .endedAt)
        distanceM = Self.double(values, .distanceM)
        durationMs = Self.double(values, .durationMs)
        avgSpeedKmh = Self.double(values, .avgSpeedKmh)
        maxSpeedKmh = Self.double(values, .maxSpeedKmh)
        safetyScore = Self.integer(values, .safetyScore)
        xp = Self.integer(values, .xp)
        rewardPoints = Self.integer(values, .rewardPoints)
        status = try values.decode(String.self, forKey: .status)
        eligibilityReason = try values.decodeIfPresent(String.self, forKey: .eligibilityReason)
        engineVersion = try values.decodeIfPresent(String.self, forKey: .engineVersion)
        tripClassification = try values.decodeIfPresent(String.self, forKey: .tripClassification)
        telemetryAvailable = try values.decodeIfPresent(Bool.self, forKey: .telemetryAvailable)
    }

    private static func double(
        _ values: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> Double? {
        if let number = try? values.decode(Double.self, forKey: key) { return number }
        if let text = try? values.decode(String.self, forKey: key) { return Double(text) }
        return nil
    }

    private static func integer(
        _ values: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> Int? {
        if let number = try? values.decode(Int.self, forKey: key) { return number }
        if let text = try? values.decode(String.self, forKey: key) { return Int(text) }
        if let number = try? values.decode(Double.self, forKey: key) { return Int(number) }
        return nil
    }
}

struct TelemetrySample: Codable {
    let tripId: String
    let timestampMs: Int64
    let locationTimestampMs: Int64?
    let latitude: Double?
    let longitude: Double?
    let accuracyM: Double?
    let speedKmh: Double?
    let bearingDeg: Double?
    let ax: Double?
    let ay: Double?
    let az: Double?
    let gx: Double?
    let gy: Double?
    let gz: Double?
    let lax: Double?
    let lay: Double?
    let laz: Double?
    let rx: Double?
    let ry: Double?
    let rz: Double?
    let rw: Double?
    let longAcc: Double?
    let latAcc: Double?
    let verticalAcc: Double?
    let jerkLong: Double?
    let jerkLat: Double?
}

struct TripEvent: Codable {
    let timestampMs: Int64
    let type: String
    let severity: String
    let confidence: Double
    let speedKmh: Double
    let longitudinalAccel: Double
    let lateralAccel: Double
    let detail: String?
}

enum TripPlatformPolicy {
    static let legacyReplayBlockedMessage =
        "This saved journey predates iOS platform provenance. It remains on this iPhone and will not be replayed under a different platform session. Record a new iOS journey; this local record has not been deleted."

    static func canUpload(sourcePlatform: String?, sessionPlatform: String) -> Bool {
        guard let sourcePlatform else { return false }
        return sourcePlatform.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            == sessionPlatform.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}

enum TripSyncStatePolicy {
    static func isRetryable(_ state: String, includeServerPending: Bool = false) -> Bool {
        let standard = ["PENDING", "FAILED", "SERVER_RETRY"]
        return standard.contains(state) || (includeServerPending && state == "SERVER_PENDING")
    }

    static func inFlightState(for originalState: String) -> String {
        originalState == "SERVER_PENDING" ? "SERVER_PENDING_SYNCING" : "SYNCING"
    }

    static func failureState(for originalState: String) -> String {
        originalState == "SERVER_PENDING" || originalState == "SERVER_PENDING_SYNCING"
            ? "SERVER_PENDING"
            : "FAILED"
    }

    static func recoveredState(for interruptedState: String) -> String? {
        switch interruptedState {
        case "RECORDING": return "INTERRUPTED"
        case "SYNCING": return "FAILED"
        case "SERVER_PENDING_SYNCING": return "SERVER_PENDING"
        default: return nil
        }
    }
}

struct TripDraft: Codable, Identifiable {
    let id: String
    var userId: String? = nil
    /// Origin recorded when the journey is created. Nil means a legacy draft
    /// whose platform cannot be safely inferred.
    var sourcePlatform: String? = nil
    let startedAt: Int64
    var endedAt: Int64?
    var distanceM: Double
    var durationMs: Int64
    var avgSpeedKmh: Double
    var maxSpeedKmh: Double
    var gpsQuality: Double
    var sensorQuality: Double
    var telemetryQuality: Double
    var vehicleId: String?
    var classification: String
    var integrityFlags: [String]
    var samples: [TelemetrySample]
    var events: [TripEvent]
    var syncState: String
    var lastSyncError: String?
    var mobilityMode: String? = "UNKNOWN"
    var mobilityConfidence: Int? = 0
    var mobilityReason: String? = nil
}

struct TripUploadPayload: Encodable {
    let tripId: String
    let userId: String?
    let vehicleId: String?
    let startedAt: Int64
    let endedAt: Int64?
    let distanceM: Double
    let durationMs: Int64
    let avgSpeedKmh: Double
    let maxSpeedKmh: Double
    let gpsQuality: Double
    let sensorQuality: Double
    let safetyScore: Int?
    let xp: Int?
    let rewardPoints: Int?
    let telemetryQuality: Double
    let antiGamingFlags: [String]
    let engineVersion: String?
    let tripClassification: String
    let eligibilityReason: String?
    let roadZoneType: String
    let roadName: String?
    let roadPlaceId: String?
    let roadSpeedLimitKmh: Double?
    let roadContextConfidence: Double
    let roadContextSource: String
    let zoneProfileJson: String?
    let mobilityMode: String
    let mobilityConfidence: Int
    let mobilityReason: String?
    let roadMatchRatio: Double
    let events: [TripEvent]
}

struct TelemetryChunkPayload: Encodable {
    let tripId: String
    let chunkIndex: Int
    let chunkCount: Int
    let totalSampleCount: Int
    let chunkSampleCount: Int
    let firstTimestamp: Int64
    let lastTimestamp: Int64
    let sha256: String
    let data: String
}

struct TelemetryChunkAcknowledgement: Decodable {
    let success: Bool
    let complete: Bool
    let receivedChunks: Int
    let chunkCount: Int
    let message: String?
}

struct CompletionResponse: Decodable {
    let success: Bool
    let status: String?
    let tripId: String?
    let authoritativeXp: Int?
    let authoritativePoints: Int?
    let authoritativeSafetyScore: Int?
    let authoritativeDistanceM: Double?
    let authoritativeDurationMs: Int64?
    let eligible: Bool?
    let eligibilityReason: String?
    let totalXp: Int?
    let currentLevel: Int?
}

struct APIErrorEnvelope: Decodable {
    struct APIError: Decodable {
        let code: String?
        let message: String?
    }
    let error: APIError?
}

enum CrediSafeError: LocalizedError {
    case invalidResponse
    case server(String)
    case notAuthenticated
    case insufficientEvidence
    case locationPermission
    case storage(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "The server returned an unexpected response."
        case .server(let message): return message
        case .notAuthenticated: return "Your session has expired. Please sign in again."
        case .insufficientEvidence: return "This journey needs at least 10 timestamped telemetry samples before it can be uploaded."
        case .locationPermission: return "Allow location access before starting a journey."
        case .storage(let message): return "Local journey storage failed: \(message)"
        }
    }
}
