//
//  Server address → browser login → back via dev.kilicer.trackr://auth.
//  The web-auth session captures the callback itself, so no URL scheme has
//  to be registered in Info.plist. Also used as the "add workspace" sheet.
//

import AuthenticationServices
import SwiftUI
import TrackrKit

struct SignInView: View {
    @Environment(AuthSession.self) private var auth
    @Environment(\.webAuthenticationSession) private var webAuth

    @State private var host = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 28) {
            VStack(spacing: 8) {
                Text("trackr")
                    .font(.largeTitle.bold())
                Text("Sign in to your workspace")
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                TextField("trackr.example.com", text: $host)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit(signIn)
                    .padding(12)
                    .background(.fill.tertiary, in: .rect(cornerRadius: 12))

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Button(action: signIn) {
                Text(isWorking ? "Connecting…" : "Continue")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(isWorking || host.trimmingCharacters(in: .whitespaces).isEmpty)

            Text("Your credentials are entered in the browser and never stored in the app.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        // Phone-width column, centered on iPad and unfolded Duo.
        .frame(maxWidth: 420)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { if host.isEmpty { host = auth.lastHost } }
    }

    private func signIn() {
        guard !isWorking else { return }
        errorMessage = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                let request = try await auth.prepareSignIn(host: host)
                let callback = try await webAuth.authenticate(
                    using: request.loginURL,
                    callbackURLScheme: AuthSession.callbackScheme
                )
                try await auth.completeSignIn(callbackURL: callback, request: request)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                // Closed the browser sheet — nothing to report.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

#Preview {
    SignInView()
        .environment(AuthSession())
}
