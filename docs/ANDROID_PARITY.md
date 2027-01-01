# Android Beta 4.11 to iOS parity contract

This document uses Android Beta 4.11 as the functional reference. It is a parity plan, not a claim that iOS has already passed physical-device testing.

| Android Beta 4.11 | iOS implementation | Status |
| --- | --- | --- |
| Login / registration | Existing auth session and refresh endpoints with explicit `platform: IOS` | iOS client implemented; paired backend PR #39 adds a compatible iOS audience while retaining Android's existing audience; deployment and staging API verification remain open |
| Secure session storage | Keychain | Implemented |
| Account identity | account/me | Implemented |
| Canonical vehicles | GET/POST vehicles | Implemented |
| GPS collection | Core Location | Implemented; device testing required |
| Timestamped fixes | locationTimestampMs per evidence sample | Implemented |
| Motion evidence | Core Motion deviceMotion | Implemented; calibration required |
| Activity classification | Core Motion Activity | Initial non-driving suppression; physical-device validation required |
| Local durable evidence | SQLite metadata + individual sample/event rows | Implemented incrementally |
| Interrupted recording | Retained as INTERRUPTED; never automatically uploaded | Implemented |
| Account-isolated retry queue | Pending journeys filtered to their original account ID | Implemented |
| Resumable telemetry | GZIP + SHA-256 + 1,000-sample chunks | Implemented against current endpoint contract; integration test required |
| Server finalization | `trips/{id}/complete` | Backend returns `SERVER_PENDING` for iOS; iOS client intentionally does not call finalization while rewards are disabled |
| Server-owned XP / points | Read canonical account totals and verified trip data | Canonical account reads implemented; iOS XP/points remain disabled pending calibrated server verification |
| Trip history | GET trips | Implemented |
| WorkManager chain | BackgroundTasks recovery | Different OS model; best-effort only |
| Six-hour recovery backstop | BGProcessingTask earliest start | Not promised; iOS scheduling is system-controlled |
| Android app-status check-in | Existing endpoint is Android-specific | Not integrated |
| MapLibre / OpenFreeMap | Native MapKit | Initial location map; road context remains server-side |

## Shared account and platform contract

The iOS sign-in request declares `platform: "IOS"`. The backend persists this value on the refresh-session row, signs it into the access token, and verifies it against the durable session on authenticated requests. Android clients that omit the field remain `ANDROID`; existing Android sessions and trip rows are preserved as Android by additive database defaults.

Trip provenance is assigned by the API from the authenticated session, never from a client-supplied trip field. An existing trip UUID cannot be re-used under another platform.

`GET /account/me` returns canonical account progression totals (`totalXp`, `rewardPoints`, `currentLevel`, and `verifiedTripCount`). iOS displays these account totals instead of treating a paginated history list as the lifetime ledger.

This platform-provenance change does **not** enable iOS reward finalization. The backend returns `SERVER_PENDING` for iOS completion and writes no XP or reward ledger entries until a calibrated iOS verification ruleset passes release acceptance. Previously uploaded `SERVER_PENDING` journeys can be replayed by an explicit user retry using their existing trip IDs and chunk identities.

## Telemetry compatibility rules

1. Every sample uses epoch milliseconds in timestampMs.
2. Every sample containing coordinates includes the original Core Location fix time in locationTimestampMs.
3. Raw user acceleration is converted from g to m/s².
4. Vehicle-axis longAcc and latAcc are emitted only when true-north attitude and a valid GPS course are available.
5. Quaternion and raw device-axis samples are retained, but Android/iOS sensor-axis equality is not assumed.
6. The server derives reward-bearing distance, duration, safety and XP from persisted telemetry.
7. The client never sends a client-calculated XP or reward award.

## Release gates before iOS XP eligibility

- Compare iPhone and Android on the same controlled route and mounting orientation.
- Validate Core Motion rotation-matrix projection with known forward/lateral test inputs.
- Check motion sampling gaps, GPS-fix gaps, time regressions, GPS jumps, mock-location signals and battery impact.
- Complete physical-device telemetry calibration and deploy a versioned, platform-aware iOS validation ruleset only after positive, negative and spoofed-evidence tests pass.
- Run labelled positive and negative journeys; verify the server rejects insufficient or untrusted evidence.
- Keep iOS reward eligibility disabled until these gates pass.

## Paired backend release gate

The iOS client sends `platform: "IOS"` during sign-in. The paired change in [CrediSafeAndroid PR #39](https://github.com/18-monarch/CrediSafeAndroid/pull/39) stores that platform on the refresh-session row, signs iOS tokens with the `credisafe-mobile` audience, retains the `credisafe-android` audience for Android, accepts both audiences, and checks each signed platform claim against the persisted session. The old Android client remains compatible because an omitted platform continues to mean `ANDROID`.

This backend change is still an open draft and is not deployed to the production API. The iOS app must not be used against the old production contract: its health readiness check blocks sign-in and sync until the additive database migration and compatible API are deployed. Before approving the paired backend PR, add and pass staging API integration coverage for iOS sign-in/refresh, `SERVER_PENDING` completion with zero ledger writes and unchanged account totals, blocked iOS reverification, and Android finalization regression. Never merge identities by matching email.
