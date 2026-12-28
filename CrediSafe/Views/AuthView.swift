import SwiftUI

struct AuthView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isRegistering = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "steeringwheel")
                        .font(.system(size: 42, weight: .bold))
                        .foregroundStyle(CrediSafeTheme.accent)
                        .frame(width: 84, height: 84)
                        .background(CrediSafeTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 26))
                    Text("CrediSafe").font(.largeTitle.bold())
                    Text("Every journey. Better insight.").foregroundStyle(.secondary)
                }
                VStack(spacing: 14) {
                    if isRegistering {
                        TextField("Your name", text: $name)
                            .textContentType(.name)
                            .textInputAutocapitalization(.words)
                    }
                    TextField("Email address", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password)
                        .textContentType(isRegistering ? .newPassword : .password)
                    Button {
                        Task {
                            await model.authenticate(
                                email: email,
                                password: password,
                                name: isRegistering ? name : nil
                            )
                        }
                    } label: {
                        HStack {
                            if model.isBusy { ProgressView().tint(.black) }
                            Text(isRegistering ? "Create account" : "Sign in").fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(CrediSafeTheme.accent, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.black)
                    }
                    .disabled(model.isBusy || email.isEmpty || password.count < 8 || (isRegistering && name.isEmpty))
                    Button(isRegistering ? "Already have an account? Sign in" : "New to CrediSafe? Create account") {
                        isRegistering.toggle()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CrediSafeTheme.accent)
                }
                .textFieldStyle(.roundedBorder)
                .padding(20)
                .background(CrediSafeTheme.panel, in: RoundedRectangle(cornerRadius: 22))
                VStack(spacing: 5) {
                    Text("Your existing CrediSafe account works across platforms.")
                    Text("Verified journeys and rewards come from the CrediSafe server.")
                }
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(22)
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}
