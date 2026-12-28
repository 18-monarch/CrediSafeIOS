import SwiftUI

@main
struct CrediSafeApp: App {
    @StateObject private var model = AppModel()

    init() {
        BackgroundSyncScheduler.shared.register()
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
