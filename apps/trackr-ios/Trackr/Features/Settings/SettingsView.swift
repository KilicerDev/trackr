import SwiftUI
import TrackrKit

struct SettingsView: View {
    @Environment(AuthSession.self) private var auth
    @Environment(Workspace.self) private var workspace
    @State private var isAddingWorkspace = false

    var body: some View {
        NavigationStack {
            Form {
                if let user = workspace.me?.user {
                    Section("Account") {
                        LabeledContent("Name", value: user.name)
                        LabeledContent("Email", value: user.email)
                    }
                }

                Section("Workspaces") {
                    ForEach(auth.accounts) { account in
                        Button {
                            Task { await switchTo(account) }
                        } label: {
                            LabeledContent(account.label) {
                                if account.host == workspace.host {
                                    Image(systemName: "checkmark")
                                } else if !auth.hasToken(for: account.host) {
                                    Text("Signed out")
                                }
                            }
                        }
                        .tint(.primary)
                    }
                    Button("Add Workspace", systemImage: "plus") { isAddingWorkspace = true }
                }

                Section {
                    Button("Sign Out", role: .destructive) {
                        Task { await auth.signOut() }
                    }
                }
            }
            .navigationTitle("Settings")
            .shellToolbar()
        }
        .sheet(isPresented: $isAddingWorkspace) {
            SignInView()
        }
    }

    /// A workspace whose token died needs a fresh browser sign-in.
    private func switchTo(_ account: Account) async {
        if await !auth.switchTo(account.host) { isAddingWorkspace = true }
    }
}
