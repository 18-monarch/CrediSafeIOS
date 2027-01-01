import SwiftUI

@main
struct CrediSafeApp: App {
    @StateObject private var model = AppModel()

    init() {
        // BGTaskScheduler background execution is a device feature. Registering
        // it in the hosted simulator test process is not supported consistently
        // and can terminate the app before XCTest attaches.
        #if !targetEnvironment(simulator)
        BackgroundSyncScheduler.shared.register()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .task { await model.restoreSession() }
                .tint(CrediSafeTheme.accent)
        }
    }
}
