# iOS testing and distribution checklist

## Local build

- [ ] Install Xcode and an iOS simulator runtime on macOS.
- [ ] Install XcodeGen using brew install xcodegen.
- [ ] Run scripts/bootstrap.sh.
- [ ] Select an Apple Development team and a unique bundle identifier.
- [ ] Build for an iPhone simulator.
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

## Apple distribution

1. Enroll in the Apple Developer Program.
2. Register the App ID and configure signing in Xcode.
3. Add App Store Connect metadata and privacy disclosures.
4. Archive a Release build with a valid distribution certificate and provisioning profile.
5. Upload using Xcode or Transporter.
6. Use TestFlight internal testing first; request external beta review when ready.
7. Complete App Store review before public release.

This repository contains no Apple certificates, private keys, provisioning profiles, or signing secrets. CI performs an unsigned simulator build/test; it cannot create a distributable signed IPA without Apple's signing configuration.

## Privacy and safety

- Explain location and motion permission before triggering system prompts.
- Record only while the user has explicitly started a journey.
- Stop collection when the user finishes or cancels.
- Do not interact with the phone while driving.
- Do not present upload completion as a server-verified trip.
- Publish accurate App Store privacy labels, privacy policy and support details before external beta.
