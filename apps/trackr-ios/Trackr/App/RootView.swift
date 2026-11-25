import SwiftUI
import TrackrKit

/// Switches between launch, sign-in and the signed-in shell. The shell is
/// keyed by workspace, so switching servers rebuilds it from scratch.
struct RootView: View {
    @Environment(AuthSession.self) private var auth

    var body: some View {
        Group {
            switch auth.phase {
            case .launching:
                ProgressView()
            case .signedOut:
                SignInView()
            case .signedIn(let workspace):
                AppShell()
                    .environment(workspace)
                    .id(workspace.id)
            }
        }
        .task {
            // Every window runs this; only the first one restores.
            if case .launching = auth.phase { await auth.restore() }
        }
    }
}
