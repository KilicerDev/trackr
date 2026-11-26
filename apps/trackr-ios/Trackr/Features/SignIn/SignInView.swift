//
//  Server address → browser login → back via dev.kilicer.trackr://auth.
//  The web-auth session captures the callback itself, so no URL scheme has
//  to be registered in Info.plist. The card doubles as "add workspace".
//

import AuthenticationServices
import SwiftUI
import TrackrKit

/// Signed out: the card centered on the canvas.
struct SignInView: View {
    var body: some View {
        ZStack {
            CanvasBackground()
            SignInCard()
                .frame(maxWidth: 440)
                .padding(20)
        }
        .environment(OverlayCenter())
    }
}

struct SignInCard: View {
    /// Shown as a modal ("add workspace"): a close button.
    var onCancel: (() -> Void)?

    @Environment(AuthSession.self) private var auth
    @Environment(\.webAuthenticationSession) private var webAuth

    @State private var host = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var shake = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                LogoMark(isLive: isWorking, height: 28)
                Spacer()
                if let onCancel {
                    IconButton(systemImage: "xmark", size: 36, label: "Schließen", action: onCancel)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(onCancel == nil ? "Willkommen bei trackr" : "Workspace hinzufügen")
                    .font(.panelTitle)
                    .tracking(-0.5)
                    .foregroundStyle(Palette.ink)
                Text("Gib die Adresse deines Workspace ein.")
                    .font(.body15)
                    .foregroundStyle(Palette.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "globe").font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.secondary)
                    TextField("trackr.example.com", text: $host)
                        .font(.geist(16))
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .focused($focused)
                        .onSubmit(signIn)
                }
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(Palette.fill, in: .rect(cornerRadius: Radius.field))
                .overlay(RoundedRectangle(cornerRadius: Radius.field).strokeBorder(focused ? Palette.ink.opacity(0.7) : .clear, lineWidth: 1.5))
                .animation(Motion.snappy, value: focused)
                .keyframeAnimator(initialValue: 0.0, trigger: shake) { view, x in
                    view.offset(x: x)
                } keyframes: { _ in
                    KeyframeTrack {
                        SpringKeyframe(-8, duration: 0.07)
                        SpringKeyframe(8, duration: 0.07)
                        SpringKeyframe(-5, duration: 0.07)
                        SpringKeyframe(0, duration: 0.1)
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.meta)
                        .foregroundStyle(Palette.danger)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }

            InkButton(title: isWorking ? "Verbinde" : "Weiter", trailingIcon: "arrow.right", isBusy: isWorking, height: 52) {
                signIn()
            }
            .frame(maxWidth: .infinity)
            .disabled(isWorking || host.trimmingCharacters(in: .whitespaces).isEmpty)
            .opacity(host.trimmingCharacters(in: .whitespaces).isEmpty ? 0.45 : 1)
            .animation(Motion.snappy, value: host.isEmpty)

            Text("Du meldest dich im Browser an — die App speichert dein Passwort nie.")
                .font(.meta)
                .foregroundStyle(Palette.tertiary)
        }
        .padding(28)
        .background(Palette.surface, in: .rect(cornerRadius: Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(.white.opacity(0.8)))
        .floatingShadow()
        .onAppear {
            if host.isEmpty, onCancel == nil { host = auth.lastHost }
        }
    }

    private func signIn() {
        guard !isWorking, !host.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        animate { errorMessage = nil }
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
                animate { errorMessage = error.localizedDescription }
                shake += 1
            }
        }
    }
}

#Preview {
    SignInView()
        .environment(AuthSession())
}
