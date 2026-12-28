import Foundation
import BackgroundTasks

final class BackgroundSyncScheduler {
    static let shared = BackgroundSyncScheduler()
    private let identifier = "com.credisafe.ios.sync"

    private init() {}

    func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let processing = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self.handle(processing)
        }
    }

    func schedule() {
        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        do { try BGTaskScheduler.shared.submit(request) } catch {
            // Scheduling is best-effort; SQLite remains the durable retry queue.
        }
    }

    private func handle(_ task: BGProcessingTask) {
        let work = Task {
            var success = false
            defer {
                task.setTaskCompleted(success: success)
                self.schedule()
            }
            do {
                guard let refreshToken = KeychainStore.load("refresh"),
                      let storedUserId = UserDefaults.standard.string(forKey: "credisafe_user_id") else {
                    return
                }
                let response: AuthResponse = try await APIClient.shared.post(
                    "auth/refresh",
                    body: RefreshRequest(deviceId: KeychainStore.deviceId, refreshToken: refreshToken)
                )
                guard response.userId == storedUserId else {
                    throw CrediSafeError.notAuthenticated
                }
                try KeychainStore.save(response.accessToken, account: "access")
                if let next = response.refreshToken {
                    try KeychainStore.save(next, account: "refresh")
                }
                UserDefaults.standard.set(
                    Date(timeIntervalSinceNow: TimeInterval(response.expiresIn)),
                    forKey: "credisafe_access_expiry"
                )
                let outcomes = await SyncEngine.syncPending(
                    token: response.accessToken,
                    userId: response.userId
                )
                success = outcomes.values.allSatisfy {
                    $0 == "SYNCED" || $0 == "SERVER_REJECTED" || $0 == "SERVER_PENDING"
                }
            } catch {
                success = false
            }
        }
        task.expirationHandler = { work.cancel() }
    }
}
