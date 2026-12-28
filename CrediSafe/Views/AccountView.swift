import SwiftUI

struct AccountView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingVehicleForm = false
    @State private var make = ""
    @State private var vehicleModel = ""
    @State private var registration = ""
    @State private var vehicleType = "car"

    var body: some View {
        NavigationStack {
            List {
                Section("Account") {
                    LabeledContent("Name", value: model.account?.account.name ?? "—")
                    LabeledContent("Email", value: model.account?.account.email ?? "—")
                    LabeledContent("Account status", value: model.account?.account.status ?? "Unknown")
                    LabeledContent("Website linked", value: model.account?.website.linked == true ? "Yes" : "No")
                }
                Section("Vehicles") {
                    ForEach(model.vehicles) { vehicle in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\(vehicle.make) \(vehicle.model)").font(.headline)
                                if vehicle.isPrimary {
                                    Text("PRIMARY").font(.caption2.bold()).foregroundStyle(CrediSafeTheme.accent)
                                }
                            }
                            Text([vehicle.registrationNumber, vehicle.vehicleType].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        showingVehicleForm = true
                    } label: {
                        Label("Add vehicle", systemImage: "plus.circle")
                    }
                }
                Section("iOS application") {
                    LabeledContent("Build", value: "CrediSafe iOS Beta 1")
                    LabeledContent("Bundle ID", value: "com.credisafe.ios")
                    Text("iOS telemetry is in controlled validation. The server remains authoritative; this beta never calculates XP or rewards locally.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    Button("Retry pending synchronization") {
                        Task { await model.retrySync() }
                    }
                    Button("Sign out", role: .destructive) {
                        Task { await model.logout() }
                    }
                }
            }
            .navigationTitle("Account")
            .sheet(isPresented: $showingVehicleForm) {
                NavigationStack {
                    Form {
                        TextField("Make", text: $make)
                        TextField("Model", text: $vehicleModel)
                        TextField("Registration number", text: $registration)
                        Picker("Vehicle type", selection: $vehicleType) {
                            Text("Car").tag("car")
                            Text("Bike").tag("bike")
                            Text("Scooter").tag("scooter")
                            Text("Other").tag("other")
                        }
                    }
                    .navigationTitle("Add vehicle")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showingVehicleForm = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                Task {
                                    await model.addVehicle(
                                        make: make, model: vehicleModel,
                                        registration: registration, type: vehicleType
                                    )
                                    make = ""
                                    vehicleModel = ""
                                    registration = ""
                                    showingVehicleForm = false
                                }
                            }
                            .disabled(make.isEmpty || vehicleModel.isEmpty)
                        }
                    }
                }
            }
        }
    }
}
