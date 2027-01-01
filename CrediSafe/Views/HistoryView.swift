import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                Section("Server journey records") {
                    if model.trips.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("No server journey records yet", systemImage: "car.side").font(.headline)
                            Text("Uploaded journeys appear here with their actual server status. Only VALIDATED journeys earn confirmed XP or reward points.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8)
                    } else {
                        ForEach(model.trips) { trip in
                            let isVerified = trip.status.uppercased() == "VALIDATED"
                            let statusLabel: String = {
                                switch trip.status.uppercased() {
                                case "VALIDATED": return "SERVER VERIFIED"
                                case "REJECTED": return "REJECTED BY SERVER"
                                case "COMPLETED", "PENDING", "SERVER_PENDING": return "AWAITING VERIFICATION"
                                default: return trip.status.replacingOccurrences(of: "_", with: " ")
                                }
                            }()
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(statusLabel).font(.caption.bold())
                                        .foregroundStyle(isVerified ? .green : .secondary)
                                    Spacer()
                                    if isVerified {
                                        Text("\(trip.xp ?? 0) XP · \(trip.rewardPoints ?? 0) points")
                                            .font(.subheadline.bold())
                                    } else {
                                        Text("No XP or points awarded")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Text(DateParser.date(trip.startedAt)).font(.headline)
                                HStack {
                                    Text(String(format: "%.2f km", (trip.distanceM ?? 0) / 1_000))
                                    Text("·")
                                    Text("\(Int((trip.durationMs ?? 0) / 1_000)) sec")
                                    Text("·")
                                    Text(trip.tripClassification ?? "—")
                                }
                                .font(.caption).foregroundStyle(.secondary)
                                if let reason = trip.eligibilityReason, !reason.isEmpty {
                                    Text(reason).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 5)
                        }
                    }
                }
                Section("On-device synchronization queue") {
                    if model.localTrips.isEmpty {
                        Text("No locally queued journeys.").foregroundStyle(.secondary)
                    } else {
                        ForEach(model.localTrips) { trip in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(trip.syncState).font(.caption.bold())
                                    Spacer()
                                    Text("\(trip.samples.count) samples").font(.caption).foregroundStyle(.secondary)
                                }
                                Text(Date(timeIntervalSince1970: Double(trip.startedAt) / 1_000)
                                    .formatted(date: .abbreviated, time: .shortened))
                                    .font(.subheadline)
                                Text("Source: \(trip.sourcePlatform ?? "Legacy / unknown")")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                if trip.syncState == "LEGACY_PLATFORM_BLOCKED" {
                                    Label("Kept on this iPhone · not replayed", systemImage: "lock.shield")
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                }
                                if trip.syncState == "SERVER_PENDING" {
                                    Label("Uploaded · awaiting iOS verification · no rewards", systemImage: "clock.badge.exclamationmark")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if let error = trip.lastSyncError {
                                    Text(error).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Journey history")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await model.retrySync() }
                    } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Retry synchronization")
                }
            }
            .refreshable { await model.reloadAccountData() }
        }
    }
}

enum DateParser {
    static func date(_ value: String) -> String {
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: value) {
            return date.formatted(date: .abbreviated, time: .shortened)
        }
        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX"
        return fallback.date(from: value)?.formatted(date: .abbreviated, time: .shortened) ?? value
    }
}
