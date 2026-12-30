import SwiftUI

struct AccountView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingVehicleForm = false
    @State private var make = ""
    @State private var vehicleModel = ""
    @State private var registration = ""
    @State private var vehicleType = "car"
    @State private var showingDeleteAccount = false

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
                Section("Privacy and account") {
                    Text("You can permanently delete your CrediSafe mobile account and its server-held journeys, telemetry, vehicles and reward records.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if model.account?.website.linked == true {
                        Text("Your linked CrediSafe website login is a separate account. Deleting this mobile account disconnects the link but does not delete that separate website login.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("Delete account", role: .destructive) {
                        showingDeleteAccount = true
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
                    if model.recorder.isRecording {
                        Text("Finish the active journey before signing out so its evidence stays associated with this account.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button("Sign out", role: .destructive) {
                        Task { await model.logout() }
                    }
                    .disabled(model.recorder.isRecording)
                }
            }
            .navigationTitle("Account")
            .sheet(isPresented: $showingDeleteAccount) {
                DeleteAccountSheet(
                    requiresPassword: model.account?.account.accountType.uppercased() == "PASSWORD",
                    websiteAccountRemains: model.account?.website.linked == true
                ) { password, confirmation in
                    Task {
                        let deleted = await model.deleteAccount(
                            password: password,
                            confirmation: confirmation
                        )
                        if deleted { showingDeleteAccount = false }
                    }
                }
            }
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
                                    let saved = await model.addVehicle(
                                        make: make,
                                        model: vehicleModel,
                                        registration: registration,
                                        type: vehicleType
                                    )
                                    guard saved else { return }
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


private struct DeleteAccountSheet: View {
    let requiresPassword: Bool
    let websiteAccountRemains: Bool
    let onDelete: (String?, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirmation = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Permanently delete your mobile account", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text("This permanently deletes your CrediSafe mobile account, server-held journeys and telemetry, vehicles, and XP/reward ledger records. This action cannot be undone.")
                    if websiteAccountRemains {
                        Text("Your linked website login is separate and will remain active. Delete that website account separately.")
                            .foregroundStyle(.orange)
                    }
                    if requiresPassword {
                        SecureField("Account password", text: $password)
                            .textContentType(.password)
                    }
                    TextField("Type DELETE to confirm", text: $confirmation)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }
                Section {
                    Button(role: .destructive) {
                        onDelete(requiresPassword ? password : nil, confirmation)
                    } label: {
                        Text("Permanently delete account")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(confirmation != "DELETE" || (requiresPassword && password.isEmpty))
                }
            }
            .navigationTitle("Delete account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
