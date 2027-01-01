# iOS testing and distribution checklist

## Build configurations

The XcodeGen project defines isolated API targets:

- `Debug`: staging API only for ordinary development.
- `Beta-Test`: staging API only, with Swift testability enabled for XCTest.
- `Beta`: optimized staging API configuration; this is the TestFlight beta candidate archive configuration.
- `Release`: production API only; reserve for a production-approved App Store candidate.

The staging API URL is reserved as `https://credisafe-ios-staging.onrender.com/v1/`. Do not expose a public staging API against the current staging Neon branch until its production-derived user and journey data have been sanitized or replaced with synthetic fixtures. Do not point a TestFlight candidate at production while iOS platform migration and real-device acceptance are incomplete.

CI verifies the API URL embedded in the Beta archive and uploads an unsigned `.xcarchive` as a short-lived workflow artifact. An unsigned archive is not an IPA and cannot be installed on an iPhone or uploaded to TestFlight.

## Local build

- [ ] Install Xcode and an iOS simulator runtime on macOS.
- [ ] Install XcodeGen using brew install xcodegen.
- [ ] Run scripts/bootstrap.sh.
- [ ] Generate the project with `xcodegen generate --spec project.yml`.
- [ ] Run Debug simulator build and `Beta-Test` simulator XCTest.
- [ ] Select an Apple Development team and a unique bundle identifier for device development.
- [ ] Build and launch on a physical iPhone.

## Real-device telemetry checks

- [ ] Test location permission denied, restricted, When In Use, and permission revoked in Settings.
- [ ] Start a journey in foreground, lock the phone, unlock it, and finish the journey.
- [ ] Confirm the system background-location indicator appears during active background recording.
- [ ] Test Low Power Mode, poor GPS visibility, tunnels, and urban canyons.
- [ ] Test device motion on supported iPhone models with the phone securely mounted.
- [ ] Compare Core Motion projection and vehicle-axis values with a controlled reference profile.
- [ ] Verify at least 10 timestamped evidence samples before finalization.
- [ ] Verify no local XP or reward points are awarded.

## Offline and recovery checks

- [ ] Disable connectivity before starting and ending a test journey.
- [ ] Confirm a completed draft is written to SQLite and remains after app relaunch.
- [ ] Restore connectivity and tap Retry.
- [ ] Confirm the same trip ID, chunk indexes and checksums are reused.
- [ ] Interrupt uploads and retry chunks.
- [ ] Confirm duplicate chunk uploads are idempotent.
- [ ] Confirm validated server records update iPhone history.
- [ ] Confirm rejected server records remain visible with their server reason.
- [ ] Test account switching while pending local evidence exists.

## Staging backend safety

- [ ] Build a synthetic/anonymized staging dataset before exposing the staging branch through a public Render API.
- [ ] Deploy the staging API from the backend platform-provenance branch, not from production main.
- [ ] Confirm Render `DATABASE_URL` points to the staging Neon branch and `JWT_SECRET` is unique to staging.
- [ ] Keep staging CORS origins restricted; native iOS requests do not require browser CORS.
- [ ] Run session creation/refresh, canonical account, vehicle, trip upload, platform-isolation, iOS SERVER_PENDING/zero-ledger, reverification-block and Android regression integration tests.
- [ ] Verify production API and production Neon schema/data were not changed during staging tests.

## Apple distribution

1. Enroll in the Apple Developer Program and create the CrediSafe app record in App Store Connect.
2. Register App ID `com.credisafe.ios` and confirm the bundle identifier matches the archive.
3. Configure Apple distribution signing and the App Store provisioning profile.
4. Store signing material and App Store Connect credentials only in GitHub Actions secrets, never in the repository.
5. Archive the `Beta` configuration with signing enabled, export an App Store Connect IPA, and upload it to App Store Connect.
6. Confirm the uploaded build appears in TestFlight; complete export compliance and beta review details.
7. Start internal testing, resolve installation/runtime blockers, then request external beta review when ready.
8. Complete App Store review before any public release.

This repository contains no Apple certificates, private keys, provisioning profiles, or signing secrets. The current CI can build and preserve an unsigned Beta archive; it cannot create a distributable signed IPA or upload to TestFlight until Apple credentials are configured.

## Privacy and safety

- Explain location and motion permission before triggering system prompts.
- Record only while the user has explicitly started a journey.
- Stop collection when the user finishes or cancels.
- Do not interact with the phone while driving.
- Do not present upload completion as a server-verified trip.
- Publish accurate App Store privacy labels, privacy policy and support details before external beta.
- Keep iOS reward finalization disabled until physical-iPhone telemetry calibration and server-side iOS verification are approved.
