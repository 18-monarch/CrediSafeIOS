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
            var shouldReschedule = false
            defer {
                task.setTaskCompleted(success: success)
                if shouldReschedule { self.schedule() }
            }

            // Refresh tokens rotate server-side. Do not run a second, independent
            // refresh flow in the background: the foreground AppModel owns the
            // single-flight refresh and persists the rotated credentials.
            guard let session = KeychainStore.loadBackgroundSession(),
                  session.expiresAt.timeIntervalSinceNow > 60 else {
                return
            }

            // Background work must perform the same server-side compatibility
            // gate as foreground sign-in/sync. A legacy production API must not
            // receive iOS evidence under its Android-default behavior.
            _ = try await APIClient.shared.checkPlatformReadiness()

            shouldReschedule = true
            // Re-read the single atomic envelope before starting network work.
            // Never pair a Keychain token with a separately updated owner value.
            guard KeychainStore.loadBackgroundSession() == session else {
                return
            }

            let outcomes = await SyncEngine.syncPending(
                token: session.accessToken,
                userId: session.userId
            )
            success = outcomes.values.allSatisfy {
                $0 == "SYNCED" || $0 == "SERVER_REJECTED" || $0 == "SERVER_PENDING"
            }
        }
        task.expirationHandler = { work.cancel() }
    }
}
