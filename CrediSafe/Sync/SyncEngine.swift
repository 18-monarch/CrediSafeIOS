import Foundation

enum SyncEngine {
    // Safety gate for iOS Beta 1. The production backend currently has no
    // platform-aware iOS evidence ruleset. We may upload evidence for integration
    // testing, but must not call the trip-completion endpoint (which can issue
    // XP/points) until server-side iOS validation is deployed and calibrated.
    static let iosRewardFinalizationEnabled = false

    static func upload(_ trip: TripDraft, token: String) async throws -> CompletionResponse {
        guard trip.classification == "ELIGIBLE" else {
            throw CrediSafeError.server("This journey did not pass the local evidence gates and will not be uploaded for rewards.")
        }
        guard trip.samples.count >= 10 else { throw CrediSafeError.insufficientEvidence }

        let api = APIClient.shared
        let metadata = TripUploadPayload(
            tripId: trip.id,
            userId: nil,
            vehicleId: trip.vehicleId,
            startedAt: trip.startedAt,
            endedAt: trip.endedAt,
            distanceM: trip.distanceM,
            durationMs: trip.durationMs,
            avgSpeedKmh: trip.avgSpeedKmh,
            maxSpeedKmh: trip.maxSpeedKmh,
            gpsQuality: trip.gpsQuality,
            sensorQuality: trip.sensorQuality,
            safetyScore: nil,
            xp: nil,
            rewardPoints: nil,
            telemetryQuality: trip.telemetryQuality,
            antiGamingFlags: trip.integrityFlags,
            engineVersion: nil,
            tripClassification: trip.classification,
            eligibilityReason: nil,
            roadZoneType: "UNKNOWN",
            roadName: nil,
            roadPlaceId: nil,
            roadSpeedLimitKmh: nil,
            roadContextConfidence: 0,
            roadContextSource: "NONE",
            zoneProfileJson: nil,
            mobilityMode: trip.mobilityMode ?? "UNKNOWN",
            mobilityConfidence: trip.mobilityConfidence ?? 0,
            mobilityReason: trip.mobilityReason,
            roadMatchRatio: 0,
            events: trip.events
        )
        let _: EmptyResponse = try await api.post("trips", body: metadata, token: token)

        if !trip.events.isEmpty {
            let _: EmptyResponse = try await api.post(
                "trips/\(trip.id)/events",
                body: trip.events,
                token: token
            )
        }

        // Preserve Beta 4.11's chunk size, stable trip ID, ordered chunk indexes,
        // raw-JSON checksum, and server-idempotent retry contract.
        let chunks = stride(from: 0, to: trip.samples.count, by: 1_000).map {
            Array(trip.samples[$0..<min($0 + 1_000, trip.samples.count)])
        }

        for (index, chunk) in chunks.enumerated() {
            let raw = try TelemetryEncoder.jsonData(chunk)
            let zipped = try TelemetryEncoder.gzip(raw)
            let payload = TelemetryChunkPayload(
                tripId: trip.id,
                chunkIndex: index,
                chunkCount: chunks.count,
                totalSampleCount: trip.samples.count,
                chunkSampleCount: chunk.count,
                firstTimestamp: chunk.first?.timestampMs ?? 0,
                lastTimestamp: chunk.last?.timestampMs ?? 0,
                sha256: TelemetryEncoder.sha256(raw),
                data: zipped.base64EncodedString()
            )
            let acknowledgement: TelemetryChunkAcknowledgement = try await api.post(
                "trips/\(trip.id)/telemetry/chunks",
                body: payload,
                token: token
            )
            guard acknowledgement.success else {
                throw CrediSafeError.server(
                    acknowledgement.message ?? "Telemetry chunk \(index + 1) was not accepted."
                )
            }
        }

        guard iosRewardFinalizationEnabled else {
            return CompletionResponse(
                success: true,
                status: "SERVER_PENDING",
                tripId: trip.id,
                authoritativeXp: nil,
                authoritativePoints: nil,
                authoritativeSafetyScore: nil,
                authoritativeDistanceM: nil,
                authoritativeDurationMs: nil,
                eligible: nil,
                eligibilityReason: "iOS Beta 1 evidence was uploaded for integration QA. Server verification and rewards remain disabled until iOS telemetry is calibrated and a platform-aware server policy is deployed.",
                totalXp: nil,
                currentLevel: nil
            )
        }

        return try await api.postEmpty("trips/\(trip.id)/complete", token: token)
    }

    @MainActor
    static func syncPending(
        token: String,
        userId: String,
        includeServerPending: Bool = false
    ) async -> [String: String] {
        var outcomes: [String: String] = [:]
        for trip in LocalTripStore.shared.pending(
            userId: userId,
            includeServerPending: includeServerPending
        ) {
            // Old drafts have no trustworthy platform provenance. Do not replay
            // them under an iOS bearer: migrated server rows retain Android as
            // their legacy source, and silently reattributing breaks the audit trail.
            guard TripPlatformPolicy.canUpload(
                sourcePlatform: trip.sourcePlatform,
                sessionPlatform: "IOS"
            ) else {
                LocalTripStore.shared.updateState(
                    id: trip.id,
                    state: "LEGACY_PLATFORM_BLOCKED",
                    error: TripPlatformPolicy.legacyReplayBlockedMessage
                )
                outcomes[trip.id] = "LEGACY_PLATFORM_BLOCKED"
                continue
            }

            let inFlightState = TripSyncStatePolicy.inFlightState(for: trip.syncState)
            do {
                LocalTripStore.shared.updateState(id: trip.id, state: inFlightState)
                let result = try await upload(trip, token: token)
                let state: String
                if result.eligible == true {
                    state = "SYNCED"
                } else if result.status == "SERVER_PENDING" {
                    state = "SERVER_PENDING"
                } else {
                    state = "SERVER_REJECTED"
                }
                LocalTripStore.shared.updateState(
                    id: trip.id,
                    state: state,
                    error: result.eligibilityReason
                )
                outcomes[trip.id] = state
            } catch {
                let failureState = TripSyncStatePolicy.failureState(for: trip.syncState)
                LocalTripStore.shared.updateState(
                    id: trip.id,
                    state: failureState,
                    error: error.localizedDescription
                )
                outcomes[trip.id] = failureState
            }
        }
        return outcomes
    }
}
