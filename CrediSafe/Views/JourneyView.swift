import SwiftUI
import MapKit

struct JourneyView: View {
    @EnvironmentObject private var model: AppModel
    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 20.5937, longitude: 78.9629),
        span: MKCoordinateSpan(latitudeDelta: 18, longitudeDelta: 18)
    )

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("JOURNEY RECORDER")
                            .font(.caption.bold()).tracking(1.4).foregroundStyle(CrediSafeTheme.accent)
                        Text(model.recorder.isRecording ? "Journey in progress" : "Ready for your next journey")
                            .font(.title.bold())
                        Text(model.recorder.statusMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                    Map(coordinateRegion: $region, interactionModes: [.pan, .zoom], showsUserLocation: model.recorder.isRecording)
                        .frame(height: 230)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        MetricCard(title: "Distance", value: String(format: "%.2f km", model.recorder.distanceM / 1_000), subtitle: "Live GPS estimate", symbol: "point.topleft.down.curvedto.point.bottomright.up")
                        MetricCard(title: "Current speed", value: String(format: "%.0f km/h", model.recorder.currentSpeedKmh), subtitle: "GPS reported", symbol: "speedometer")
                        MetricCard(title: "Duration", value: duration(model.recorder.elapsedSeconds), subtitle: "Active recording", symbol: "timer")
                        MetricCard(title: "Evidence samples", value: "\(model.recorder.sampleCount)", subtitle: "GPS / motion records", symbol: "waveform.path")
                    }
                    if model.recorder.isRecording {
                        Button(role: .destructive) {
                            Task { await model.finishJourney() }
                        } label: {
                            Label("Finish journey", systemImage: "stop.circle.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                        }
                    } else {
                        Button {
                            model.startJourney()
                        } label: {
                            Label("Start journey", systemImage: "play.circle.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(CrediSafeTheme.accent, in: RoundedRectangle(cornerRadius: 14))
                                .foregroundStyle(.black)
                        }
                    }
                    Text("Safety first: mount your iPhone securely before driving. Never handle or interact with it while the vehicle is moving.")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(14)
                        .background(CrediSafeTheme.panel, in: RoundedRectangle(cornerRadius: 14))
                }
                .padding(20)
            }
            .navigationTitle("Journey")
        }
    }

    private func duration(_ seconds: Double) -> String {
        let value = max(0, Int(seconds))
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}
