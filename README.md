# CrediSafe iOS

Native iPhone client for the CrediSafe mobility platform.

> The phone collects the evidence. The backend owns the truth. The website presents the truth.

This repository contains the native iOS application, built with Swift and SwiftUI. It uses the existing CrediSafe API and Neon-backed account, trip, and reward ledgers. It does not create a second rewards system or treat client measurements as verified results.

## Current status

**CrediSafe iOS Beta 1 foundation.** The native source, account integration, local journey capture, sync pipeline, UI, tests, and macOS CI definition are now in the repository. It is not yet an App Store or TestFlight release. A successful Apple-platform build, real-iPhone validation, signing, and backend telemetry calibration are still required.

## Platform ecosystem

| Repository | Responsibility |
| --- | --- |
| CrediSafe | Website and account companion |
| CrediSafeAndroid | Native Android client — Beta 4.11 reference |
| CrediSafeIOS | Native iOS client |

## Technology

- Swift 5 / SwiftUI; iOS 16.0 deployment target
- Core Location for GPS fixes and original location timestamps
- Core Motion for device motion, attitude and rotation-rate evidence
- SQLite for a durable local journey and retry queue
- Keychain for access and refresh tokens
- URLSession for authenticated API calls
- CryptoKit and zlib GZIP for SHA-256-checked telemetry chunks
- Background location during an explicitly started journey
- BackgroundTasks for best-effort synchronization recovery
- MapKit for native location presentation
- XcodeGen for a reproducible Xcode project

## Backend integration

The existing API base URL is https://credisafeandroid.onrender.com/v1/.

The app reuses the existing account session, account details, vehicle, trip metadata, event, telemetry-chunk, and trip-history endpoints. It preserves stable trip IDs and chunk indexes. The server remains the only authority for eligibility, safety decisions, XP, and reward points. The iOS client deliberately does not call the trip-completion endpoint while iOS validation is disabled; uploaded evidence remains `SERVER_PENDING`.

The iOS client declares `platform: "IOS"` at sign-in. The paired backend change in [CrediSafeAndroid PR #39](https://github.com/18-monarch/CrediSafeAndroid/pull/39) persists the platform on the refresh-session row, signs iOS access tokens for the `credisafe-mobile` audience, and continues to issue and accept the legacy `credisafe-android` audience for Android. Authenticated requests compare the token claim with the durable session platform. This backend change is still an open draft and is not deployed to the production API; the iOS client's `/health` readiness check fails closed until the additive migration and compatible backend are live.

## Build on macOS

1. Install Xcode and an iOS simulator runtime.
2. Install XcodeGen using brew install xcodegen.
3. Clone this repository and run scripts/bootstrap.sh.
4. Open CrediSafe.xcodeproj, select the CrediSafe scheme, and select an iPhone simulator or connected iPhone.
5. Set your Apple Development team under Signing & Capabilities. Use a unique bundle identifier if the default is already registered.
6. Build and run.

The project intentionally contains no signing certificates, provisioning profiles, API secrets, or user credentials.

## Important limitations and release gates

- Core Motion vehicle-axis projection requires physical-device calibration and comparison with Android evidence.
- iOS background scheduling is best-effort; there is no guaranteed periodic retry interval.
- The current iOS app records location and motion while an explicitly started journey is active. The user can stop or cancel recording.
- Journeys with too few samples, insufficient movement, low GPS quality, insufficient calibrated motion coverage, or integrity flags remain local and are not uploaded for rewards.
- A successful upload does not mean a trip is verified. The server must return its authoritative decision.
- The current Android-specific app-status endpoint is not used for iOS.
- The website /ios route remains a Safari companion until native app distribution is ready.

Before TestFlight, complete simulator tests, physical-device tests, background/lock-screen checks, offline recovery checks, platform-aware server validation, privacy disclosures, support details, Apple review, and distribution signing.

The iOS client identifies its platform during sign-in and reads lifetime XP, points, level and verified-trip count from the canonical account response. iOS reward finalization remains disabled on both client and server until physical-iPhone telemetry calibration and platform-specific server verification pass. A successful iOS build alone is not a release candidate.

See docs/ANDROID_PARITY.md and docs/TESTING_AND_DISTRIBUTION.md.
