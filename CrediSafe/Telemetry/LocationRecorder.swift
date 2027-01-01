import Foundation
import Combine
import CoreLocation
import CoreMotion

@MainActor
final class LocationRecorder: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var isRecording = false
    @Published private(set) var statusMessage = "Ready to record"
    @Published private(set) var distanceM = 0.0
    @Published private(set) var currentSpeedKmh = 0.0
    @Published private(set) var sampleCount = 0
    @Published private(set) var elapsedSeconds = 0.0

    private let locationManager = CLLocationManager()
    private let motionManager = CMMotionManager()
    private let activityManager = CMMotionActivityManager()
    private var activeId: String?
    private var activeUserId: String?
    private var startedAt: Date?
    private var previousLocation: CLLocation?
    private var currentLocation: CLLocation?
    private var samples: [TelemetrySample] = []
    private var events: [TripEvent] = []
    private var integrityFlags: [String] = []
    private var maxSpeedKmh = 0.0
    private var gpsQualityTotal = 0.0
    private var gpsQualityCount = 0
    private var lastPersistedMotionAt: Int64 = 0
    private var lastHeaderCheckpointAt: Int64 = 0
    private var trueNorthAvailable = false
    private var mobilityMode = "UNKNOWN"
    private var mobilityConfidence = 0
    private var mobilityReason: String?
    private let detector = MotionEventDetector()

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.activityType = .automotiveNavigation
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = 2
        locationManager.pausesLocationUpdatesAutomatically = false
        #if targetEnvironment(simulator)
        // Simulator-hosted unit tests do not exercise lock-screen location
        // delivery. Enabling background location without the device runtime's
        // authorization/bundle configuration triggers a CoreLocation assertion.
        locationManager.allowsBackgroundLocationUpdates = false
        #else
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true
        #endif
    }

    func start(userId: String?) throws {
        guard !isRecording else { return }
        guard let userId, !userId.isEmpty else { throw CrediSafeError.notAuthenticated }
        let status = locationManager.authorizationStatus
        guard status == .authorizedAlways || status == .authorizedWhenInUse else {
            statusMessage = "Location permission is required. Choose Allow While Using App to start."
            locationManager.requestWhenInUseAuthorization()
            throw CrediSafeError.locationPermission
        }
        guard CLLocationManager.locationServicesEnabled() else {
            throw CrediSafeError.server("Enable Location Services in iPhone Settings.")
        }

        let id = UUID().uuidString.lowercased()
        let start = Date()
        activeId = id
        activeUserId = userId
        startedAt = start
        previousLocation = nil
        currentLocation = nil
        samples = []
        events = []
        integrityFlags = []
        detector.reset()
        distanceM = 0
        currentSpeedKmh = 0
        maxSpeedKmh = 0
        gpsQualityTotal = 0
        gpsQualityCount = 0
        sampleCount = 0
        elapsedSeconds = 0
        lastPersistedMotionAt = 0
        lastHeaderCheckpointAt = Int64(start.timeIntervalSince1970 * 1000)
        mobilityMode = "UNKNOWN"
        mobilityConfidence = 0
        mobilityReason = "iOS activity classification is collecting evidence."

        let initial = makeDraft(endedAt: nil, classification: "RECORDING", state: "RECORDING")
        try LocalTripStore.shared.beginRecording(initial)

        isRecording = true
        statusMessage = "Recording · location indicator active"
        startMotion()
        startActivityRecognition()
        locationManager.startUpdatingLocation()
    }

    func stop(vehicleId: String?) -> TripDraft? {
        guard isRecording, let id = activeId, let start = startedAt else { return nil }
        locationManager.stopUpdatingLocation()
        motionManager.stopDeviceMotionUpdates()
        activityManager.stopActivityUpdates()
        let end = Date()
        isRecording = false

        let duration = max(0, Int64(end.timeIntervalSince(start) * 1000))
        let gpsQuality = gpsQualityCount > 0 ? gpsQualityTotal / Double(gpsQualityCount) : 0
        let motionCoverage = samples.filter { $0.longAcc != nil && $0.latAcc != nil }.count
        let sensorQuality = samples.isEmpty ? 0 : Double(motionCoverage) / Double(samples.count)
        let telemetryQuality = 0.6 * gpsQuality + 0.4 * sensorQuality
        let averageSpeed = duration > 0 ? distanceM * 3_600 / Double(duration) : 0
        let decision = TripEligibilityPolicy.assess(
            distanceM: distanceM,
            durationMs: duration,
            averageSpeedKmh: averageSpeed,
            gpsQuality: gpsQuality,
            sensorQuality: sensorQuality,
            telemetryQuality: telemetryQuality,
            sampleCount: samples.count,
            integrityFlags: integrityFlags,
            mobilityMode: mobilityMode,
            mobilityConfidence: mobilityConfidence
        )

        var draft = TripDraft(
            id: id,
            userId: activeUserId,
            sourcePlatform: "IOS",
            startedAt: Int64(start.timeIntervalSince1970 * 1000),
            endedAt: Int64(end.timeIntervalSince1970 * 1000),
            distanceM: distanceM,
            durationMs: duration,
            avgSpeedKmh: averageSpeed,
            maxSpeedKmh: maxSpeedKmh,
            gpsQuality: gpsQuality,
            sensorQuality: sensorQuality,
            telemetryQuality: telemetryQuality,
            vehicleId: vehicleId,
            classification: decision.classification,
            integrityFlags: integrityFlags,
            samples: samples,
            events: events,
            syncState: decision.syncState,
            lastSyncError: decision.reason,
            mobilityMode: mobilityMode,
            mobilityConfidence: mobilityConfidence,
            mobilityReason: mobilityReason
        )
        do {
            try LocalTripStore.shared.save(draft)
            statusMessage = decision.syncState == "PENDING"
                ? "Journey saved on this iPhone · awaiting server verification"
                : "Journey retained on this iPhone · not sent for rewards"
        } catch {
            let persistenceError = "Final local save failed: \(error.localizedDescription)"
            // Fail closed: AppModel must not upload an in-memory PENDING draft
            // when its final durable SQLite commit failed. Keep the last
            // checkpointed evidence locally and expose the interrupted state.
            draft.syncState = "INTERRUPTED"
            draft.lastSyncError = persistenceError
            LocalTripStore.shared.updateState(
                id: id,
                state: "INTERRUPTED",
                error: persistenceError
            )
            statusMessage = "Local evidence save failed. This journey was retained as interrupted and will not be uploaded."
        }

        activeId = nil
        activeUserId = nil
        startedAt = nil
        previousLocation = nil
        currentLocation = nil
        return draft
    }

    func cancel() {
        guard let id = activeId else { return }
        locationManager.stopUpdatingLocation()
        motionManager.stopDeviceMotionUpdates()
        activityManager.stopActivityUpdates()
        isRecording = false
        let partial = makeDraft(endedAt: nil, classification: "INTERRUPTED", state: "INTERRUPTED")
        try? LocalTripStore.shared.save(partial)
        activeId = nil
        activeUserId = nil
        startedAt = nil
        previousLocation = nil
        currentLocation = nil
        statusMessage = "Recording stopped · partial evidence retained locally"
    }

    private func makeDraft(
        endedAt: Int64?,
        classification: String,
        state: String
    ) -> TripDraft {
        let start = startedAt ?? Date()
        let duration = max(0, Int64(Date().timeIntervalSince(start) * 1000))
        let gpsQuality = gpsQualityCount > 0 ? gpsQualityTotal / Double(gpsQualityCount) : 0
        let motionCoverage = samples.filter { $0.longAcc != nil && $0.latAcc != nil }.count
        let sensorQuality = samples.isEmpty ? 0 : Double(motionCoverage) / Double(samples.count)
        let telemetryQuality = 0.6 * gpsQuality + 0.4 * sensorQuality
        let averageSpeed = duration > 0 ? distanceM * 3_600 / Double(duration) : 0
        return TripDraft(
            id: activeId ?? UUID().uuidString.lowercased(),
            userId: activeUserId,
            sourcePlatform: "IOS",
            startedAt: Int64(start.timeIntervalSince1970 * 1000),
            endedAt: endedAt,
            distanceM: distanceM,
            durationMs: duration,
            avgSpeedKmh: averageSpeed,
            maxSpeedKmh: maxSpeedKmh,
            gpsQuality: gpsQuality,
            sensorQuality: sensorQuality,
            telemetryQuality: telemetryQuality,
            vehicleId: nil,
            classification: classification,
            integrityFlags: integrityFlags,
            samples: samples,
            events: events,
            syncState: state,
            lastSyncError: nil,
            mobilityMode: mobilityMode,
            mobilityConfidence: mobilityConfidence,
            mobilityReason: mobilityReason
        )
    }

    private func failClosedForStorage(_ error: Error) {
        locationManager.stopUpdatingLocation()
        motionManager.stopDeviceMotionUpdates()
        activityManager.stopActivityUpdates()
        isRecording = false
        statusMessage = "Local evidence storage failed. Recording stopped; this journey will not be uploaded."
        activeId = nil
        activeUserId = nil
        startedAt = nil
    }

    private func persistSample(_ sample: TelemetrySample) {
        do {
            try LocalTripStore.shared.appendSample(sample, index: samples.count - 1)
            let now = sample.timestampMs
            if now - lastHeaderCheckpointAt >= 1_000 {
                lastHeaderCheckpointAt = now
                try LocalTripStore.shared.checkpoint(
                    makeDraft(endedAt: nil, classification: "RECORDING", state: "RECORDING")
                )
            }
        } catch {
            integrityFlags.append("local_storage_failure")
            failClosedForStorage(error)
        }
    }

    private func startMotion() {
        guard motionManager.isDeviceMotionAvailable else {
            statusMessage = "GPS recording active · motion sensors unavailable"
            return
        }
        let available = CMMotionManager.availableAttitudeReferenceFrames()
        trueNorthAvailable = available.contains(.xTrueNorthZVertical)
        let frame: CMAttitudeReferenceFrame = trueNorthAvailable
            ? .xTrueNorthZVertical
            : .xArbitraryCorrectedZVertical
        motionManager.deviceMotionUpdateInterval = 1.0 / 25.0
        motionManager.showsDeviceMovementDisplay = true
        motionManager.startDeviceMotionUpdates(using: frame, to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            self?.processMotion(motion)
        }
    }

    private func startActivityRecognition() {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        activityManager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let activity else { return }
            Task { @MainActor in
                self?.applyActivity(activity)
            }
        }
    }

    private func applyActivity(_ activity: CMMotionActivity) {
        guard isRecording else { return }
        let confidence: Int
        switch activity.confidence {
        case .high: confidence = 90
        case .medium: confidence = 60
        case .low: confidence = 25
        @unknown default: confidence = 0
        }
        let mode: String
        if activity.automotive { mode = "ROAD_VEHICLE" }
        else if activity.walking { mode = "WALKING" }
        else if activity.running { mode = "RUNNING" }
        else if activity.cycling { mode = "BICYCLE" }
        else if activity.stationary { mode = "STILL" }
        else { mode = "UNKNOWN" }
        mobilityMode = mode
        mobilityConfidence = confidence
        mobilityReason = "Core Motion activity classification: \(mode), confidence \(confidence)%."
    }

    private func processMotion(_ motion: CMDeviceMotion) {
        guard isRecording, let id = activeId else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let location = currentLocation
        let isFreshFix = location.map { abs(Date().timeIntervalSince($0.timestamp)) <= 5 } ?? false
        let speed = location.map { max(0, $0.speed * 3.6) } ?? 0
        let user = motion.userAcceleration
        let rate = motion.rotationRate
        let gravity = 9.80665

        let rawAx = user.x * gravity
        let rawAy = user.y * gravity
        let rawAz = user.z * gravity
        var longitudinal: Double?
        var lateral: Double?
        var vertical: Double?
        if trueNorthAvailable, let location, location.course >= 0, isFreshFix {
            let matrix = motion.attitude.rotationMatrix
            let north = matrix.m11 * user.x * gravity + matrix.m12 * user.y * gravity + matrix.m13 * user.z * gravity
            let west = matrix.m21 * user.x * gravity + matrix.m22 * user.y * gravity + matrix.m23 * user.z * gravity
            let east = -west
            let up = matrix.m31 * user.x * gravity + matrix.m32 * user.y * gravity + matrix.m33 * user.z * gravity
            let bearing = location.course * .pi / 180
            longitudinal = north * cos(bearing) + east * sin(bearing)
            lateral = -north * sin(bearing) + east * cos(bearing)
            vertical = up
        }

        let locationAccuracy = location?.horizontalAccuracy ?? 999
        let reliable = longitudinal != nil && lateral != nil && locationAccuracy <= 30 && isFreshFix
        if let longitudinal, let lateral {
            let detections = detector.observe(
                timestampMs: now,
                longitudinal: longitudinal,
                lateral: lateral,
                speedKmh: speed,
                reliable: reliable
            )
            for detection in detections {
                let kind: String
                let severity: String
                switch detection.kind {
                case .braking: kind = "HARSH_BRAKING"; severity = "MEDIUM"
                case .acceleration: kind = "HARSH_ACCELERATION"; severity = "MEDIUM"
                case .cornering: kind = "AGGRESSIVE_CORNERING"; severity = "HIGH"
                }
                let event = TripEvent(
                    timestampMs: now,
                    type: kind,
                    severity: severity,
                    confidence: detection.confidence,
                    speedKmh: speed,
                    longitudinalAccel: longitudinal,
                    lateralAccel: lateral,
                    detail: "iOS Motion Rules v2 pilot; calibration required."
                )
                events.append(event)
                do {
                    try LocalTripStore.shared.appendEvent(event, tripId: id, index: events.count - 1)
                } catch {
                    integrityFlags.append("local_storage_failure")
                    failClosedForStorage(error)
                    return
                }
            }
        } else {
            detector.resetCandidates()
        }

        guard now - lastPersistedMotionAt >= 100 else { return }
        lastPersistedMotionAt = now
        let fixTimestamp = location.map { Int64($0.timestamp.timeIntervalSince1970 * 1000) }
        let q = motion.attitude.quaternion
        let sample = TelemetrySample(
            tripId: id,
            timestampMs: max(now, (samples.last?.timestampMs ?? 0) + 1),
            locationTimestampMs: fixTimestamp,
            latitude: location?.coordinate.latitude,
            longitude: location?.coordinate.longitude,
            accuracyM: location?.horizontalAccuracy,
            speedKmh: location.map { max(0, $0.speed * 3.6) },
            bearingDeg: location.flatMap { $0.course >= 0 ? $0.course : nil },
            ax: rawAx, ay: rawAy, az: rawAz,
            gx: rate.x, gy: rate.y, gz: rate.z,
            lax: rawAx, lay: rawAy, laz: rawAz,
            rx: q.x, ry: q.y, rz: q.z, rw: q.w,
            longAcc: longitudinal, latAcc: lateral, verticalAcc: vertical,
            jerkLong: nil, jerkLat: nil
        )
        samples.append(sample)
        sampleCount = samples.count
        elapsedSeconds = Date().timeIntervalSince(startedAt ?? Date())
        persistSample(sample)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedAlways || status == .authorizedWhenInUse {
            statusMessage = "Location permission granted"
        } else if status == .denied || status == .restricted {
            statusMessage = "Location access is disabled. Change it in Settings."
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        statusMessage = "Location error: \(error.localizedDescription)"
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard isRecording else { return }
        for location in locations {
            guard location.horizontalAccuracy >= 0,
                  location.horizontalAccuracy <= 70,
                  abs(location.timestamp.timeIntervalSinceNow) <= 5 else { continue }

            if location.sourceInformation?.isSimulatedBySoftware == true {
                integrityFlags.append("mock_location_detected")
            }

            if let previous = previousLocation {
                let dt = location.timestamp.timeIntervalSince(previous.timestamp)
                let segment = previous.distance(from: location)
                if dt > 0 && dt <= 20 {
                    let impliedSpeed = segment / dt
                    if impliedSpeed <= 220.0 / 3.6 && segment <= 1_500 {
                        distanceM += segment
                    } else {
                        integrityFlags.append("suspicious_gps_jump")
                    }
                }
            }
            previousLocation = location
            currentLocation = location
            let speed = location.speed >= 0 ? location.speed * 3.6 : 0
            if speed > 220 {
                integrityFlags.append("impossible_speed_detected")
            }
            currentSpeedKmh = speed
            maxSpeedKmh = max(maxSpeedKmh, speed)

            let quality: Double
            switch location.horizontalAccuracy {
            case ...5: quality = 1.0
            case ...10: quality = 0.95
            case ...20: quality = 0.85
            case ...40: quality = 0.65
            case ...70: quality = 0.45
            default: quality = 0.2
            }
            gpsQualityTotal += quality
            gpsQualityCount += 1
            elapsedSeconds = Date().timeIntervalSince(startedAt ?? Date())
            if !motionManager.isDeviceMotionAvailable {
                appendGPSOnlySample(location)
            }
        }
    }

    private func appendGPSOnlySample(_ location: CLLocation) {
        guard let id = activeId else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let sample = TelemetrySample(
            tripId: id,
            timestampMs: max(now, (samples.last?.timestampMs ?? 0) + 1),
            locationTimestampMs: Int64(location.timestamp.timeIntervalSince1970 * 1000),
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            accuracyM: location.horizontalAccuracy,
            speedKmh: location.speed >= 0 ? location.speed * 3.6 : nil,
            bearingDeg: location.course >= 0 ? location.course : nil,
            ax: nil, ay: nil, az: nil, gx: nil, gy: nil, gz: nil,
            lax: nil, lay: nil, laz: nil, rx: nil, ry: nil, rz: nil, rw: nil,
            longAcc: nil, latAcc: nil, verticalAcc: nil, jerkLong: nil, jerkLat: nil
        )
        samples.append(sample)
        sampleCount = samples.count
        persistSample(sample)
    }
}

private final class MotionEventDetector {
    enum Kind { case braking, acceleration, cornering }
    struct Detection { let kind: Kind; let confidence: Double }

    private var smoothedLong = 0.0
    private var smoothedLateral = 0.0
    private var lastTimestamp: Int64?
    private var candidates: [String: Int64] = [:]
    private var lastConfirmed: [String: Int64] = [:]

    func reset() {
        smoothedLong = 0
        smoothedLateral = 0
        lastTimestamp = nil
        candidates.removeAll()
        lastConfirmed.removeAll()
    }

    func resetCandidates() {
        candidates.removeAll()
    }

    func observe(timestampMs: Int64, longitudinal: Double, lateral: Double, speedKmh: Double, reliable: Bool) -> [Detection] {
        guard reliable, longitudinal.isFinite, lateral.isFinite,
              let last = lastTimestamp, timestampMs > last else {
            lastTimestamp = timestampMs
            resetCandidates()
            return []
        }
        let dt = timestampMs - last
        lastTimestamp = timestampMs
        guard dt <= 500 else { resetCandidates(); return [] }
        let alpha = 1 - exp(-Double(dt) / 180.0)
        smoothedLong += alpha * (longitudinal - smoothedLong)
        smoothedLateral += alpha * (lateral - smoothedLateral)

        var results: [Detection] = []
        detect("braking", magnitude: -smoothedLong, threshold: 2.5, valid: speedKmh >= 5, kind: .braking, now: timestampMs, into: &results)
        detect("acceleration", magnitude: smoothedLong, threshold: 2.7, valid: speedKmh >= 5, kind: .acceleration, now: timestampMs, into: &results)
        detect("cornering", magnitude: abs(smoothedLateral), threshold: 3.5, valid: speedKmh >= 25, kind: .cornering, now: timestampMs, into: &results)
        return results
    }

    private func detect(
        _ key: String,
        magnitude: Double,
        threshold: Double,
        valid: Bool,
        kind: Kind,
        now: Int64,
        into results: inout [Detection]
    ) {
        if !valid || magnitude < threshold * 0.7 {
            candidates.removeValue(forKey: key)
            return
        }
        if magnitude >= threshold && candidates[key] == nil { candidates[key] = now }
        guard let since = candidates[key], now - since >= 350 else { return }
        if now - (lastConfirmed[key] ?? Int64.min / 2) >= 8_000 {
            let confidence = min(0.95, max(0.65, 0.65 + (magnitude - threshold) * 0.08))
            results.append(Detection(kind: kind, confidence: confidence))
            lastConfirmed[key] = now
        }
        candidates.removeValue(forKey: key)
    }
}
