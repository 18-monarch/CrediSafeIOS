import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var isRestoring = true
    @Published var isBusy = false
    @Published var accessToken: String?
    @Published var account: AccountResponse?
    @Published var trips: [ServerTrip] = []
    @Published var vehicles: [Vehicle] = []
    @Published var localTrips: [TripDraft] = []
    @Published var errorMessage: String?
    @Published var infoMessage: String?
    @Published var selectedVehicleId: String?
    let recorder = LocationRecorder()

    private var accessExpiry: Date = .distantPast
    private var platformReadinessExpiresAt: Date = .distantPast
    private var tokenRefreshTask: Task<String, Error>?
    private var sessionGeneration = 0

    /// The production API must explicitly report the migrated mobile-platform
    /// columns and shared account contract. Cache success briefly; fail closed
    /// when the health response is absent, old, or incomplete.
    private func ensurePlatformReadiness() async throws {
        if platformReadinessExpiresAt.timeIntervalSinceNow > 0 { return }
        _ = try await APIClient.shared.checkPlatformReadiness()
        platformReadinessExpiresAt = Date(timeIntervalSinceNow: 30)
    }

    var isAuthenticated: Bool { accessToken != nil }
    // Prefer backend-owned account totals; trip-list pagination is a display/history view,
    // not the authoritative lifetime ledger.
    var verifiedXP: Int {
        account?.progression?.totalXp ??
            trips.filter { $0.status == "VALIDATED" }.reduce(0) { $0 + ($1.xp ?? 0) }
    }
    var verifiedPoints: Int {
        account?.progression?.rewardPoints ??
            trips.filter { $0.status == "VALIDATED" }.reduce(0) { $0 + ($1.rewardPoints ?? 0) }
    }
    var verifiedTripCount: Int {
        account?.progression?.verifiedTripCount ??
            trips.filter { $0.status == "VALIDATED" }.count
    }
    var currentLevel: Int { account?.progression?.currentLevel ?? 1 }

    private var currentUserId: String? {
        account?.account.id ?? UserDefaults.standard.string(forKey: "credisafe_user_id")
    }

    func restoreSession() async {
        defer { isRestoring = false }
        let savedUserId = UserDefaults.standard.string(forKey: "credisafe_user_id")
        localTrips = savedUserId.map { LocalTripStore.shared.all(userId: $0) } ?? []
        guard KeychainStore.load("access") != nil || KeychainStore.load("refresh") != nil else {
            KeychainStore.delete(account: "background_session")
            return
        }
        accessToken = KeychainStore.load("access")
        accessExpiry = UserDefaults.standard.object(forKey: "credisafe_access_expiry") as? Date ?? .distantPast
        do {
            accessToken = try await validToken()
            await reloadAccountData()
            BackgroundSyncScheduler.shared.schedule()
        } catch {
            if let authError = error as? CrediSafeError,
               case .notAuthenticated = authError {
                // Only an authoritative authentication failure should erase a
                // saved session. Network errors, timeouts and server outages must
                // not sign the user out or discard their locally queued journeys.
                clearSession()
            } else {
                errorMessage = error.localizedDescription
                infoMessage = "CrediSafe could not reconnect right now. Your saved session and on-device journey queue have been retained. Check your connection and retry."
            }
        }
    }

    func authenticate(email: String, password: String, name: String?) async {
        sessionGeneration += 1
        let generation = sessionGeneration
        let previousRefreshToken = KeychainStore.load("refresh")
        tokenRefreshTask?.cancel()
        tokenRefreshTask = nil
        isBusy = true
        errorMessage = nil
        defer {
            if sessionGeneration == generation { isBusy = false }
        }
        do {
            try await ensurePlatformReadiness()
            let cleanName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let request = AuthRequest(
                deviceId: KeychainStore.deviceId,
                email: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                password: password,
                name: cleanName?.isEmpty == true ? nil : cleanName,
                platform: "IOS"
            )
            let response: AuthResponse = try await APIClient.shared.post("auth/session", body: request)
            guard sessionGeneration == generation else {
                // A sign-in response that lost the account-switch race must not
                // leave an untracked refresh session active on the server.
                if let staleRefresh = response.refreshToken {
                    let staleLogout = RefreshRequest(
                        deviceId: KeychainStore.deviceId,
                        refreshToken: staleRefresh
                    )
                    let _: EmptyResponse? = try? await APIClient.shared.post("auth/logout", body: staleLogout)
                }
                return
            }

            // Revoke the previous device session after the replacement session
            // has been created, but before publishing the new account locally.
            if let previousRefreshToken,
               previousRefreshToken != response.refreshToken {
                let body = RefreshRequest(
                    deviceId: KeychainStore.deviceId,
                    refreshToken: previousRefreshToken
                )
                let _: EmptyResponse? = try? await APIClient.shared.post("auth/logout", body: body)
            }
            guard sessionGeneration == generation else { return }

            if UserDefaults.standard.string(forKey: "credisafe_user_id") != response.userId {
                account = nil
                trips = []
                vehicles = []
                selectedVehicleId = nil
                localTrips = LocalTripStore.shared.all(userId: response.userId)
            }
            try persist(response)
            accessToken = response.accessToken
            await reloadAccountData()
            if sessionGeneration == generation {
                BackgroundSyncScheduler.shared.schedule()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func validToken() async throws -> String {
        try await ensurePlatformReadiness()
        if let accessToken, accessExpiry.timeIntervalSinceNow > 60 { return accessToken }
        if let existingRefresh = tokenRefreshTask {
            return try await existingRefresh.value
        }
        guard let refresh = KeychainStore.load("refresh") else {
            throw CrediSafeError.notAuthenticated
        }

        let generation = sessionGeneration
        let refreshTask: Task<String, Error> = Task { @MainActor [weak self] in
            guard let self else { throw CrediSafeError.notAuthenticated }
            let response: AuthResponse = try await APIClient.shared.post(
                "auth/refresh",
                body: RefreshRequest(deviceId: KeychainStore.deviceId, refreshToken: refresh)
            )
            // Logout or account switching while the request was in flight must
            // not resurrect the previous session or overwrite the new account.
            guard self.sessionGeneration == generation else {
                throw CrediSafeError.notAuthenticated
            }
            try self.persist(response)
            self.accessToken = response.accessToken
            return response.accessToken
        }
        tokenRefreshTask = refreshTask
        defer {
            if sessionGeneration == generation {
                tokenRefreshTask = nil
            }
        }
        return try await refreshTask.value
    }

    private func persist(_ response: AuthResponse) throws {
        // Persist the rotated refresh token first. If writing the access token
        // subsequently fails, the current access token can expire normally and
        // the new refresh token still allows recovery.
        if let refresh = response.refreshToken {
            try KeychainStore.save(refresh, account: "refresh")
        } else {
            // Never keep a refresh credential belonging to the previous account
            // when a replacement authentication response omits one.
            KeychainStore.delete(account: "refresh")
        }
        try KeychainStore.save(response.accessToken, account: "access")
        let expiry = Date(timeIntervalSinceNow: TimeInterval(response.expiresIn))
        UserDefaults.standard.set(expiry, forKey: "credisafe_access_expiry")
        UserDefaults.standard.set(response.userId, forKey: "credisafe_user_id")
        // This one Keychain write atomically binds the background bearer to its
        // account owner. Failure only disables background sync; it never mixes
        // a token from one account with an owner ID from another.
        do {
            try KeychainStore.saveBackgroundSession(
                BackgroundSessionSnapshot(
                    accessToken: response.accessToken,
                    userId: response.userId,
                    expiresAt: expiry
                )
            )
        } catch {
            // A stale background snapshot is more dangerous than skipping
            // background uploads. Foreground auth remains usable; background
            // work is disabled until a later successful snapshot write.
            KeychainStore.delete(account: "background_session")
        }
        accessExpiry = expiry
    }

    private func loadAllTrips(token: String) async throws -> [ServerTrip] {
        var allTrips: [ServerTrip] = []
        let pageSize = 100
        let maximumRows = 20_000
        var offset = 0

        while allTrips.count < maximumRows {
            let page: [ServerTrip] = try await APIClient.shared.get(
                "trips",
                token: token,
                query: [
                    URLQueryItem(name: "limit", value: String(pageSize)),
                    URLQueryItem(name: "offset", value: String(offset))
                ]
            )
            allTrips.append(contentsOf: page)
            if page.count < pageSize { break }
            offset += page.count
        }
        return allTrips
    }

    func reloadAccountData() async {
        let generation = sessionGeneration
        do {
            let token = try await validToken()
            guard sessionGeneration == generation else { return }
            async let accountRequest: AccountResponse = APIClient.shared.get("account/me", token: token)
            async let tripRequest = loadAllTrips(token: token)
            async let vehicleRequest: [Vehicle] = APIClient.shared.get("vehicles", token: token)
            let values = try await (accountRequest, tripRequest, vehicleRequest)
            guard sessionGeneration == generation else { return }
            guard values.0.account.id == UserDefaults.standard.string(forKey: "credisafe_user_id") else {
                throw CrediSafeError.notAuthenticated
            }
            account = values.0
            trips = values.1
            vehicles = values.2
            selectedVehicleId = vehicles.first(where: { $0.isPrimary })?.id ?? vehicles.first?.id
            localTrips = LocalTripStore.shared.all(userId: values.0.account.id)
            if let currentToken = accessToken {
                do {
                    try KeychainStore.saveBackgroundSession(
                        BackgroundSessionSnapshot(
                            accessToken: currentToken,
                            userId: values.0.account.id,
                            expiresAt: accessExpiry
                        )
                    )
                } catch {
                    KeychainStore.delete(account: "background_session")
                }
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    func startJourney() {
        errorMessage = nil
        guard let userId = currentUserId else {
            errorMessage = CrediSafeError.notAuthenticated.localizedDescription
            return
        }
        do {
            try recorder.start(userId: userId)
            selectedVehicleId = selectedVehicleId ?? vehicles.first(where: { $0.isPrimary })?.id
            infoMessage = "Journey recording started. Mount your phone safely and do not interact while driving."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func finishJourney() async {
        guard let draft = recorder.stop(vehicleId: selectedVehicleId) else { return }
        localTrips = currentUserId.map { LocalTripStore.shared.all(userId: $0) } ?? []
        guard draft.userId == currentUserId else {
            errorMessage = "The active account changed during this journey. The evidence remains bound to its original account and was not uploaded."
            return
        }
        guard draft.syncState == "PENDING" else {
            infoMessage = draft.lastSyncError ?? "This journey was retained locally and was not sent for rewards."
            return
        }
        do {
            let token = try await validToken()
            guard let userId = currentUserId else { throw CrediSafeError.notAuthenticated }
            infoMessage = "Journey saved locally. Server verification is pending."
            let outcomes = await SyncEngine.syncPending(token: token, userId: userId)
            localTrips = LocalTripStore.shared.all(userId: userId)
            if outcomes[draft.id] == "SYNCED" || outcomes[draft.id] == "SERVER_REJECTED" {
                await reloadAccountData()
            } else if outcomes[draft.id] == "SERVER_PENDING" {
                infoMessage = "Evidence uploaded. iOS Beta 1 is awaiting platform-aware server verification; no XP or rewards are issued yet."
            } else {
                infoMessage = "Journey is safely stored on this iPhone and will be retried."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func retrySync() async {
        do {
            let token = try await validToken()
            guard let userId = currentUserId else { throw CrediSafeError.notAuthenticated }
            // Only an explicit tap may replay iOS SERVER_PENDING evidence. The
            // sync engine preserves that state if this retry is interrupted.
            let outcomes = await SyncEngine.syncPending(
                token: token,
                userId: userId,
                includeServerPending: true
            )
            localTrips = LocalTripStore.shared.all(userId: userId)
            let legacyBlocked = outcomes.values.filter { $0 == "LEGACY_PLATFORM_BLOCKED" }.count
            if legacyBlocked > 0 {
                infoMessage = "\(legacyBlocked) older journey(s) cannot be replayed under the iOS session. They remain stored on this iPhone; record new journeys with the current iOS app."
            }
            await reloadAccountData()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func addVehicle(make: String, model: String, registration: String, type: String) async -> Bool {
        do {
            let token = try await validToken()
            let payload = VehicleUpsert(
                id: UUID().uuidString.lowercased(),
                make: make.trimmingCharacters(in: .whitespacesAndNewlines),
                model: model.trimmingCharacters(in: .whitespacesAndNewlines),
                registrationNumber: registration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? nil
                    : registration.trimmingCharacters(in: .whitespacesAndNewlines),
                vehicleType: type,
                isPrimary: vehicles.isEmpty
            )
            let _: Vehicle = try await APIClient.shared.post("vehicles", body: payload, token: token)
            await reloadAccountData()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Self-service account deletion is server-authoritative. The local
    /// SQLite queue is erased only after the backend transaction confirms success.
    func deleteAccount(password: String?, confirmation: String) async -> Bool {
        guard !recorder.isRecording else {
            errorMessage = "Finish the active journey before deleting this account. No evidence has been removed."
            return false
        }
        guard let userId = currentUserId, !userId.isEmpty else {
            errorMessage = CrediSafeError.notAuthenticated.localizedDescription
            return false
        }
        do {
            let token = try await validToken()
            let request = DeleteAccountRequest(
                confirmation: confirmation,
                password: password?.isEmpty == true ? nil : password
            )
            let response: DeleteAccountResponse = try await APIClient.shared.post(
                "account/delete",
                body: request,
                token: token
            )
            guard response.deleted else {
                throw CrediSafeError.server("The server did not confirm account deletion.")
            }

            // The server has committed deletion. Always clear credentials even
            // if a local SQLite file is temporarily unavailable.
            let localCleanupError: String?
            do {
                try LocalTripStore.shared.deleteAll(userId: userId)
                localCleanupError = nil
            } catch {
                localCleanupError = error.localizedDescription
            }
            clearSession()

            if let localCleanupError {
                errorMessage = "Your server account was deleted, but this iPhone could not erase its local journey cache: \(localCleanupError). Keep the app installed and contact CrediSafe support before sharing this device."
            } else {
                infoMessage = response.message
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func logout() async {
        guard !recorder.isRecording else {
            errorMessage = "Finish the active journey before signing out. Its evidence remains bound to this account."
            return
        }
        if let refresh = KeychainStore.load("refresh") {
            let body = RefreshRequest(deviceId: KeychainStore.deviceId, refreshToken: refresh)
            let _: EmptyResponse? = try? await APIClient.shared.post("auth/logout", body: body)
        }
        clearSession()
    }

    private func clearSession() {
        sessionGeneration += 1
        tokenRefreshTask?.cancel()
        tokenRefreshTask = nil
        KeychainStore.deleteAll()
        UserDefaults.standard.removeObject(forKey: "credisafe_access_expiry")
        UserDefaults.standard.removeObject(forKey: "credisafe_user_id")
        accessToken = nil
        platformReadinessExpiresAt = .distantPast
        account = nil
        trips = []
        vehicles = []
        selectedVehicleId = nil
        localTrips = []
    }
}
