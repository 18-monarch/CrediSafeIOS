import Foundation

struct TripEligibilityDecision {
    let classification: String
    let syncState: String
    let reason: String?
}

enum TripEligibilityPolicy {
    // Mirrors Android XP_RULESET_V2 eligibility minimums. iOS applies one
    // additional conservative motion-coverage gate until device axes are calibrated.
    static func assess(
        distanceM: Double,
        durationMs: Int64,
        averageSpeedKmh: Double,
        gpsQuality: Double,
        sensorQuality: Double,
        telemetryQuality: Double,
        sampleCount: Int,
        integrityFlags: [String],
        mobilityMode: String,
        mobilityConfidence: Int
    ) -> TripEligibilityDecision {
        let mode = mobilityMode.uppercased()
        if ["WALKING", "RUNNING", "BICYCLE"].contains(mode), mobilityConfidence >= 75 {
            return TripEligibilityDecision(
                classification: "INVALID",
                syncState: "NOT_ELIGIBLE",
                reason: "Not sent for rewards: device activity was classified as \(mode.lowercased()) with high confidence."
            )
        }
        if mode == "STILL", mobilityConfidence >= 85, averageSpeedKmh < 3.0 {
            return TripEligibilityDecision(
                classification: "INVALID",
                syncState: "NOT_ELIGIBLE",
                reason: "Not sent for rewards: the device remained still for most of the recording."
            )
        }
        if mode == "POSSIBLE_RAIL_TRANSIT", mobilityConfidence >= 70 {
            return TripEligibilityDecision(
                classification: "SUSPICIOUS",
                syncState: "NOT_ELIGIBLE",
                reason: "Not sent for rewards: device activity may represent rail or transit movement."
            )
        }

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
