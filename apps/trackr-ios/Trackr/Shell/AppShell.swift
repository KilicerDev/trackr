//
//  The signed-in shell — one declaration for every device:
//
//    • iPhone / folded iPhone Duo (compact width): tab bar
//    • iPad / unfolded iPhone Duo / Pro Max landscape (regular width):
//      sidebar (or the floating tab bar, user-toggleable)
//
//  `.sidebarAdaptable` switches live as the window resizes (iPad windowing,
//  folding), so there is deliberately no device check anywhere. Screens
//  that need two panes use NavigationSplitView, which collapses to a stack
//  on its own when the width is compact.
//

import SwiftUI
import TrackrKit

struct AppShell: View {
    @Environment(Workspace.self) private var workspace
    @SceneStorage("shell.section") private var selection: AppSection = .inbox

    var body: some View {
        TabView(selection: $selection) {
            ForEach(sections(in: .primary)) { tab(for: $0) }

            // iPadOS lists ungrouped tabs above all sections, so everything
            // after the primary tabs lives in this section.
            TabSection("Workspace") {
                ForEach(sections(in: .workspace)) { tab(for: $0) }
            }

            Tab(value: AppSection.search, role: .search) {
                SectionScreen(section: .search)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        // iPad starts with the sidebar: the top stays a single toolbar row
        // instead of tab bar + toolbar stacked. The sidebar button still
        // switches to the floating tab bar.
        .defaultAdaptableTabBarPlacement(.sidebar)
        // iPhone: the bottom tab bar shrinks while scrolling the board/list.
        .tabBarMinimizeBehavior(.onScrollDown)
        .task { await workspace.refresh() }
        .onChange(of: visibleSections) {
            if !visibleSections.contains(selection) { selection = .inbox }
        }
    }

    private func tab(for section: AppSection) -> some TabContent<AppSection> {
        Tab(section.title, systemImage: section.systemImage, value: section) {
            SectionScreen(section: section)
        }
        .badge(section == .inbox ? workspace.me?.unreadCount ?? 0 : 0)
    }

    private var visibleSections: [AppSection] {
        AppSection.allCases.filter { $0.isVisible(for: workspace.me?.capabilities.surfaces) }
    }

    private func sections(in group: AppSection.Group) -> [AppSection] {
        visibleSections.filter { $0.group == group }
    }
}

/// Maps a section to its screen. Sections without a real screen yet show
/// the placeholder — replace the case when a feature lands.
private struct SectionScreen: View {
    let section: AppSection

    var body: some View {
        switch section {
        case .tasks:
            TasksScreen()
        case .settings:
            SettingsView()
        default:
            SectionPlaceholder(section: section)
        }
    }
}

#Preview {
    // No server behind it: /me fails, so every section is visible.
    AppShell()
        .environment(AuthSession())
        .environment(Workspace(client: APIClient(baseURL: URL(string: "http://localhost")!, token: nil)))
}
