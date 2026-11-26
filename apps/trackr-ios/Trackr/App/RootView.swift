import SwiftUI
import TrackrKit

/// Switches between launch, sign-in and the signed-in shell. The shell is
/// keyed by workspace, so switching servers rebuilds it from scratch.
struct RootView: View {
    @Environment(AuthSession.self) private var auth

    var body: some View {
        ZStack {
            switch auth.phase {
            case .launching:
                ZStack {
                    CanvasBackground()
                    LogoMark(isLive: true, height: 34)
                }
                .transition(.opacity)
            case .signedOut:
                SignInView()
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            case .signedIn(let workspace):
                AppShell()
                    .environment(workspace)
                    .id(workspace.id)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(Motion.respecting(Motion.panel), value: phaseKey)
        .fontDesign(.default)
        .tint(Palette.ink)
        .task {
            // Every window runs this; only the first one restores.
            if case .launching = auth.phase { await auth.restore() }
        }
    }

    private var phaseKey: String {
        switch auth.phase {
        case .launching: "launching"
        case .signedOut: "signedOut"
        case .signedIn(let workspace): workspace.id.absoluteString
        }
    }
}
