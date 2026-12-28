import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if model.isRestoring {
                ProgressView("Preparing CrediSafe…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !model.isAuthenticated {
                AuthView()
            } else {
                TabView {
                    DashboardView().tabItem { Label("Home", systemImage: "house.fill") }
                    JourneyView().tabItem { Label("Journey", systemImage: "location.fill") }
                    HistoryView().tabItem { Label("History", systemImage: "point.topleft.down.curvedto.point.bottomright.up") }
                    RewardsView().tabItem { Label("Rewards", systemImage: "gift.fill") }
                    AccountView().tabItem { Label("Account", systemImage: "person.crop.circle.fill") }
                }
            }
        }
        .alert("CrediSafe", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
