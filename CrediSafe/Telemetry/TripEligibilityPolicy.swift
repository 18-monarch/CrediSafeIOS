import Foundation

struct TripEligibilityDecision {
    let classification: String
    let syncState: String
    let reason: String?
}

enum TripEligibilityPolicy {
    // Mirrors the conservative minimums in Android TripValidityEngine.
    // iOS additionally requires measured vehicle-axis motion coverage until the
    // Core Motion mapping has been calibrated on physical devices.
    static func assess(
        distanceM: Double,
        durationMs: Int64,
        gpsQuality: Double,
        sensorQuality: Double,
        telemetryQuality: Double,
        sampleCount: Int,
        integrityFlags: [String]
    ) -> TripEligibilityDecision {
        let suspicious = integrityFlags.contains {
            $0.hasPrefix("suspicious_gps_jump") ||
            $0.hasPrefix("mock_location") ||
            $0.hasPrefix("impossible_speed")
        }
        if suspicious {
            return TripEligibilityDecision(
                classification: "SUSPICIOUS",
                syncState: "NOT_ELIGIBLE",
                reason: "This journey is retained locally because a GPS integrity check needs review."
            )
        }

        if durationMs < 90_000 && distanceM < 200 {
            return TripEligibilityDecision(
                classification: "NOISE",
                syncState: "NOT_ELIGIBLE",
                reason: "This recording was too short to represent a meaningful vehicle journey."
            )
        }

        var reasons: [String] = []
        if distanceM < 500 { reasons.append("distance below 0.5 km") }
        if durationMs < 120_000 { reasons.append("duration below 2 minutes") }
        if gpsQuality < 0.35 { reasons.append("GPS quality below 35%") }
        if sensorQuality < 0.35 { reasons.append("calibrated motion coverage below 35%") }
        if telemetryQuality < 0.35 { reasons.append("telemetry quality below 35%") }
        if sampleCount < 10 { reasons.append("fewer than 10 evidence samples") }

        guard reasons.isEmpty else {
            return TripEligibilityDecision(
                classification: "INVALID",
                syncState: "NOT_ELIGIBLE",
                reason: "Not sent for verification: " + reasons.joined(separator: ", ") + "."
            )
        }

        return TripEligibilityDecision(
            classification: "ELIGIBLE",
            syncState: "PENDING",
            reason: nil
        )
    }
}
