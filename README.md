# CrediSafe iOS

Native iPhone companion for the CrediSafe mobility platform.

> The phone collects the evidence. The backend owns the truth. The website presents the truth.

This repository contains the **native iOS client**, built in Swift and SwiftUI. It uses the existing CrediSafe API and Neon-backed account, trip, and reward ledgers. It does not create a second rewards system or treat client-side measurements as verified results.

## Current status

**iOS Beta 1 foundation — source implementation in progress.** This is a controlled-testing build baseline, not an App Store release. Physical-device testing, Apple signing, and server-side platform telemetry validation are required before enabling production reward eligibility.

## Platform ecosystem

| Repository | Responsibility |
| --- | --- |
| [CrediSafe](https://github.com/18-monarch/CrediSafe) | Website and account companion |
| [CrediSafeAndroid](https://github.com/18-monarch/CrediSafeAndroid) | Native Android client — Beta 4.11 reference |
| CrediSafeIOS | Native iOS client |

## Technology

- Swift 5 / SwiftUI; iOS 16.0 deployment target
- Core Location for GPS fixes and location timestamps
- Core Motion for device motion, attitude and rotation-rate evidence
- SQLite for durable local journey/evidence queue
- Keychain for access/refresh tokens
- URLSession for authenticated API calls
- CryptoKit + zlib GZIP for checksummed telemetry chunks
- Background location updates during an explicitly started journey
- BackgroundTasks for best-effort queue recovery
- MapKit for native route presentation without a bundled map API key
- XcodeGen for a reproducible Xcode project

## Backend contract

The client connects to the existing production API:

`https://credisafeandroid.onrender.com/v1/`

It reuses the existing endpoints for account sessions, account details, vehicles, trip metadata, events, telemetry chunks, trip finalization, and verified trip history. The app sends stable trip IDs and idempotent chunk indexes. The server remains the only authority for eligibility, safety results, XP, and reward points.

The iOS client currently uses the existing mobile authentication endpoint and token contract. The current backend signs mobile tokens for the Android audience; this is compatible with the existing auth middleware today but should be generalized to a platform-neutral mobile audience with backward compatibility before wider iOS distribution. Android sessions must not be invalidated by that change.

## Build on macOS

1. Install Xcode and its iOS simulator runtimes.
2. Install XcodeGen: `brew install xcodegen`.
3. Clone the repository and run:

   ```bash
   ./scripts/bootstrap.sh
   ```

4. Open `CrediSafe.xcodeproj`, select the `CrediSafe` scheme and an iPhone simulator or connected iPhone.
5. Select your Apple Development team under Signing & Capabilities. Use a unique bundle identifier if the default is already registered.
6. Build and run.

The project intentionally does not contain signing certificates, provisioning profiles, API secrets, or user credentials.

## Permissions

Location is collected only after the user explicitly starts a journey. The app explains why background location is needed, shows the system's background location indicator, and stops location and motion collection when the journey ends. Motion access is used for driving telemetry. Users can deny permissions; the app must then explain which recording capabilities are unavailable.

## Important limitations

- Core Motion orientation and vehicle-axis acceleration need physical-device calibration and comparison with Android evidence before the iOS client can be considered scoring-equivalent.
- iOS background scheduling is best-effort. BackgroundTasks does not promise a fixed retry interval.
- A journey is not verified simply because it uploads successfully. The server must return its authoritative decision.
- A completed but not yet synchronized journey remains in the local SQLite queue. Do not delete app data while unsynchronized evidence remains.
- iOS app status is not yet reported through the Android-specific account app-status contract.
- The website's current `/ios` page remains a limited Safari companion until the native app is publicly distributed.

## Quality gates

Before TestFlight or App Store distribution:

- Complete Xcode simulator tests and a physical-device build.
- Test permissions, lock-screen/background location, low power mode, loss of network, force quit, reboot, app update, and storage recovery.
- Validate GPS timestamps, Core Motion axis projection, event thresholds and telemetry quality against controlled labelled journeys.
- Confirm that all test trips receive server-derived status and that retries never duplicate ledgers.
- Complete privacy disclosures, App Store metadata, support contact, Apple review and signing.
- Keep XP/reward eligibility disabled for iOS until the backend's iOS evidence contract is explicitly validated.

See `docs/ANDROID_PARITY.md` and `docs/TESTING_AND_DISTRIBUTION.md`.
