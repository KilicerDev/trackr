import SwiftUI
import TrackrKit

/// The avatar's dropdown: who's signed in, workspaces, sign out.
struct AccountMenu: View {
    let close: () -> Void

    @Environment(AuthSession.self) private var auth
    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let user = workspace.me?.user {
                HStack(spacing: 12) {
                    Avatar(user: API.DisplayUser(name: user.name, color: workspace.tasks.users[user.id]?.color ?? ""), size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.name).font(.geist(15, .semibold)).foregroundStyle(Palette.ink)
                        Text(user.email).font(.meta).foregroundStyle(Palette.secondary).lineLimit(1)
                    }
                }
                .padding(10)
            }

            Divider().overlay(Palette.hairline).padding(.vertical, 4)
            PopupHeader(title: "Workspaces")
            WorkspaceRows(onAdd: {
                close()
                animate(Motion.panel) { shell.isAddingWorkspace = true }
            })

            Divider().overlay(Palette.hairline).padding(.vertical, 4)
            PopupRow(title: "Einstellungen") {
                Image(systemName: "gearshape").frame(width: 20)
            } action: {
                close()
                shell.open(.settings)
            }
            PopupRow(title: "Abmelden", tone: Palette.danger) {
                Image(systemName: "rectangle.portrait.and.arrow.right").foregroundStyle(Palette.danger).frame(width: 20)
            } action: {
                close()
                Task { await auth.signOut() }
            }
        }
        .padding(6)
    }
}

/// Every known server; tapping one switches to it (or signs in again when
/// its session died).
struct WorkspaceRows: View {
    let onAdd: () -> Void

    @Environment(AuthSession.self) private var auth
    @Environment(Workspace.self) private var workspace

    var body: some View {
        ForEach(auth.accounts) { account in
            let isCurrent = account.host == workspace.host
            PopupRow(title: account.label, isSelected: isCurrent) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(isCurrent ? Palette.lime : Palette.fill)
                    .frame(width: 22, height: 22)
                    .overlay(Text(String(account.label.prefix(1)).uppercased()).font(.geist(11, .bold)).foregroundStyle(Palette.ink))
            } action: {
                guard !isCurrent else { return }
                Task { if await !auth.switchTo(account.host) { onAdd() } }
            }
            .overlay(alignment: .trailing) {
                if !isCurrent, !auth.hasToken(for: account.host) {
                    Text("Abgemeldet").font(.geist(12)).foregroundStyle(Palette.tertiary).padding(.trailing, 12)
                }
            }
        }
        PopupRow(title: "Workspace hinzufügen") {
            Image(systemName: "plus").frame(width: 22)
        } action: {
            onAdd()
        }
    }
}

// MARK: - Settings

struct SettingsScreen: View {
    @Environment(AuthSession.self) private var auth
    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide
    @AppStorage(Appearance.storageKey) private var appearance: Appearance = .system

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ScreenHeader(title: "Einstellungen", subtitle: workspace.host.host() ?? "")

                if let user = workspace.me?.user {
                    card {
                        HStack(spacing: 14) {
                            Avatar(user: API.DisplayUser(name: user.name, color: workspace.tasks.users[user.id]?.color ?? ""), size: 52)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(user.name).font(.geist(19, .semibold)).foregroundStyle(Palette.ink)
                                Text(user.email).font(.body15).foregroundStyle(Palette.secondary)
                            }
                        }
                        .padding(18)
                    }
                    .staggeredAppear(0)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Workspaces").font(.label14).foregroundStyle(Palette.secondary).padding(.leading, 4)
                    card {
                        VStack(spacing: 2) {
                            WorkspaceRows(onAdd: { animate(Motion.panel) { shell.isAddingWorkspace = true } })
                        }
                        .padding(8)
                    }
                }
                .staggeredAppear(1)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Darstellung").font(.label14).foregroundStyle(Palette.secondary).padding(.leading, 4)
                    card {
                        HStack(spacing: 12) {
                            Image(systemName: appearance == .dark ? "moon" : appearance == .light ? "sun.max" : "circle.lefthalf.filled")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Palette.secondary)
                                .frame(width: 22)
                                .contentTransition(.symbolEffect(.replace))
                            Text("Erscheinungsbild").font(.body15).foregroundStyle(Palette.ink)
                            Spacer(minLength: 8)
                            SegmentedSwitch(options: Appearance.allCases, selection: $appearance, title: \.label)
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, 10)
                        .padding(.vertical, 10)
                    }
                }
                .staggeredAppear(2)

                Button {
                    Task { await auth.signOut() }
                } label: {
                    HStack {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                        Text("Abmelden")
                    }
                    .font(.geist(15, .semibold))
                    .foregroundStyle(Palette.danger)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Palette.dangerSoft.opacity(0.7), in: .rect(cornerRadius: Radius.field))
                }
                .buttonStyle(.pressSoft)
                .staggeredAppear(3)

                Text("Schrift: Geist (SIL Open Font License)")
                    .font(.meta)
                    .foregroundStyle(Palette.tertiary)
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(.horizontal, isWide ? 8 : 16)
            .padding(.bottom, dockClearance)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: .rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Palette.hairline))
    }
}

/// Big title + one quiet line under it, as on the tasks screen.
struct ScreenHeader: View {
    let title: String
    var subtitle: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.screenTitle)
                .tracking(-0.8)
                .foregroundStyle(Palette.ink)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.geist(15))
                    .foregroundStyle(Palette.secondary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - Not built yet

struct ComingSoonScreen: View {
    let section: AppSection
    @Environment(\.isWide) private var isWide
    @State private var float = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScreenHeader(title: section.title)
                .padding(.horizontal, isWide ? 8 : 16)
            Spacer()
            VStack(spacing: 14) {
                Image(systemName: section.icon)
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(Palette.limeInk)
                    .frame(width: 72, height: 72)
                    .background(Palette.lime, in: .circle)
                    .offset(y: float ? -4 : 4)
                    .animation(Motion.respecting(.easeInOut(duration: 1.8).repeatForever()), value: float)
                Text("Bekommt gerade sein neues Design")
                    .font(.geist(17, .semibold))
                    .foregroundStyle(Palette.ink)
                Text("\(section.title) folgt bald im neuen Look.")
                    .font(.body15)
                    .foregroundStyle(Palette.secondary)
            }
            .frame(maxWidth: .infinity)
            Spacer()
            Spacer()
        }
        .onAppear { float = true }
    }
}
