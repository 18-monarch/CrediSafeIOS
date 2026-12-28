import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("CREDISAFE · iOS BETA 1")
                            .font(.caption.weight(.bold)).tracking(1.5)
                            .foregroundStyle(CrediSafeTheme.accent)
                        Text("Drive with insight.").font(.largeTitle.bold())
                        Text("Good to see you, \(model.account?.account.name ?? "driver").")
                            .foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        MetricCard(title: "Verified journeys", value: "\(model.verifiedTripCount)", subtitle: "Server confirmed", symbol: "checkmark.seal.fill")
                        MetricCard(title: "Lifetime XP", value: "\(model.verifiedXP)", subtitle: "Authoritative ledger", symbol: "bolt.fill")
                        MetricCard(title: "Reward points", value: "\(model.verifiedPoints)", subtitle: "Server ledger", symbol: "gift.fill")
                        MetricCard(title: "Your vehicles", value: "\(model.vehicles.count)", subtitle: "Account registry", symbol: "car.fill")
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Journey status", systemImage: "location.circle.fill").font(.headline)
                        HStack {
                            Circle().fill(model.recorder.isRecording ? .green : .gray).frame(width: 9, height: 9)
                            Text(model.recorder.isRecording ? "Recording a journey" : "Not recording").fontWeight(.semibold)
                            Spacer()
                            Text(model.recorder.isRecording ? "LIVE" : "READY")
                                .font(.caption.bold()).foregroundStyle(.secondary)
                        }
                        Text("Only journeys verified by CrediSafe's backend contribute to confirmed XP and reward points.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(18)
                    .background(CrediSafeTheme.panel, in: RoundedRectangle(cornerRadius: 18))
                    if let info = model.infoMessage {
                        Text(info).font(.footnote).foregroundStyle(.secondary)
                    }
                    Button {
                        Task { await model.reloadAccountData() }
                    } label: {
                        Label("Refresh account data", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(CrediSafeTheme.panel, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                .padding(20)
            }
            .navigationTitle("Overview")
        }
    }
}

struct RewardsView: View {
    @EnvironmentObject private var model: AppModel

    private var level: String {
        switch model.verifiedXP {
        case 5_500...: return "Legend"
        case 3_500..<5_500: return "Diamond"
        case 2_000..<3_500: return "Platinum"
        case 1_000..<2_000: return "Gold"
        case 500..<1_000: return "Silver"
        default: return "Bronze"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Your progression").font(.largeTitle.bold())
                    MetricCard(title: "Verified XP", value: "\(model.verifiedXP)", subtitle: "From server-validated journeys", symbol: "bolt.fill")
                    MetricCard(title: "Reward points", value: "\(model.verifiedPoints)", subtitle: "Server ledger balance", symbol: "gift.fill")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Current level").font(.headline)
                        Text(level).font(.title.bold()).foregroundStyle(CrediSafeTheme.accent)
                        Text("Level display follows existing CrediSafe XP tiers. Redemption and leaderboard actions are not enabled in this iOS beta.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(18)
                    .background(CrediSafeTheme.panel, in: RoundedRectangle(cornerRadius: 18))
                }
                .padding(20)
            }
            .navigationTitle("Rewards")
        }
    }
}
